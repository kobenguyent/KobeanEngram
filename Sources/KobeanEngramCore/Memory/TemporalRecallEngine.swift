import Foundation

/// Cognitive Recall Engine combining:
/// 1. Core Memory Orientation (`MEMORY.md` + `USER.md`)
/// 2. Working Continuity ("Today + Yesterday" episodic logbook entries)
/// 3. Cue-Triggered BM25 + Exponential Temporal Decay + Importance Boost
/// 4. 1-Hop Associative Spread Activation via `[[wikilinks]]` and shared `#tags`
/// 5. Token-budgeted context assembly with explicit provenance citations
public final class TemporalRecallEngine: @unchecked Sendable {
    private var documents: [EngramDocument] = []
    private var chunks: [EngramChunk] = []
    private var index: BM25Index = BM25Index(chunks: [])
    private let lock = NSLock()

    public init() {}

    public func rebuild(from store: MarkdownVaultStore) throws -> VaultStats {
        let loaded = try store.loadAllDocuments()
        let chunked = store.chunkDocuments(loaded)
        let newIndex = BM25Index(chunks: chunked)

        lock.lock()
        self.documents = loaded
        self.chunks = chunked
        self.index = newIndex
        lock.unlock()

        return stats()
    }

    public func rebuild(documents: [EngramDocument]) -> VaultStats {
        var allChunks: [EngramChunk] = []
        for doc in documents {
            allChunks.append(contentsOf: MarkdownVaultStore.splitDocumentIntoChunks(doc))
        }
        let newIndex = BM25Index(chunks: allChunks)

        lock.lock()
        self.documents = documents
        self.chunks = allChunks
        self.index = newIndex
        lock.unlock()

        return stats()
    }

    public func allDocuments() -> [EngramDocument] {
        lock.lock()
        defer { lock.unlock() }
        return documents
    }

    public func stats() -> VaultStats {
        lock.lock()
        defer { lock.unlock() }
        return VaultStats(
            totalDocuments: documents.count,
            coreCount: documents.filter { $0.tier == .core }.count,
            topicCount: documents.filter { $0.tier == .semantic }.count,
            logbookCount: documents.filter { $0.tier == .episodic }.count,
            sessionCount: documents.filter { $0.tier == .session }.count,
            totalChunksIndexed: chunks.count,
            totalBytes: documents.reduce(0) { $0 + $1.byteSize },
            lastUpdated: documents.map(\.updatedAt).max()
        )
    }

    /// Computes exponential temporal decay in (0, 1] based on document tier half-life.
    /// Pinned documents never decay (recency = 1.0).
    public static func temporalRecency(
        timestamp: Date,
        now: Date,
        tier: MemoryTier,
        pinned: Bool,
        config: RecallConfiguration
    ) -> Double {
        if pinned || tier == .core {
            return 1.0
        }
        let ageDays = max(0.0, now.timeIntervalSince(timestamp) / 86_400.0)
        let halfLife: Double
        switch tier {
        case .core: halfLife = 3650.0
        case .semantic: halfLife = max(1.0, config.semanticHalfLifeDays)
        case .episodic: halfLife = max(1.0, config.episodicHalfLifeDays)
        case .session: halfLife = max(1.0, config.episodicHalfLifeDays * 0.5)
        }
        let lambda = log(2.0) / halfLife
        return exp(-lambda * ageDays)
    }

    /// Performs cue-triggered recall for a user query and assembles a token-budgeted context block.
    public func recall(
        query: String,
        projectTag: String = "",
        config: RecallConfiguration = RecallConfiguration(),
        now: Date = Date()
    ) -> RecallBundle {
        lock.lock()
        let snapshotDocs = self.documents
        let snapshotChunks = self.chunks
        let snapshotIndex = self.index
        lock.unlock()

        let budget = max(300, config.tokenBudget)
        guard config.recallEnabled else {
            return RecallBundle(
                query: query,
                coreMemoryText: "",
                recentLogbookText: "",
                hits: [],
                formattedPromptBlock: "",
                estimatedTokens: 0,
                tokenBudget: budget
            )
        }

        // 1. Tier 1: Curated Core Memory (MEMORY.md + USER.md) — capped at 30% of budget
        let coreTokenCap = max(250, Int(Double(budget) * 0.30))
        let coreDocs = snapshotDocs.filter { $0.tier == .core }
        let coreText = assembleCoreMemory(coreDocs, maxTokens: coreTokenCap)

        // 2. Tier 2: Working Continuity (today + yesterday logbook tail) — capped at 20% of budget
        let recentTokenCap = max(200, Int(Double(budget) * 0.20))
        let recentText = config.includeRecentContinuity
            ? assembleRecentLogbook(snapshotDocs, now: now, maxTokens: recentTokenCap)
            : ""

        // 3. Cue-Triggered BM25 + Temporal Decay + Importance Scoring
        let normalizedProject = MarkdownVaultStore.slugifyTag(projectTag)
        let rawMatches = snapshotIndex.search(query: query, limit: max(20, config.maxHits * 4))
            .filter { $0.chunk.tier != .core } // Core memory is already always loaded

        let maxRawBM25 = rawMatches.map(\.score).max() ?? 1.0
        let w = min(0.7, max(0.0, config.recencyWeight))

        var scoredHits: [RecallHit] = rawMatches.map { match in
            let normBM25 = maxRawBM25 > 0 ? (match.score / maxRawBM25) : 0
            let recency = Self.temporalRecency(
                timestamp: match.chunk.timestamp,
                now: now,
                tier: match.chunk.tier,
                pinned: match.chunk.pinned,
                config: config
            )
            var combined = ((1.0 - w) * normBM25 + w * recency)
            combined *= match.chunk.tier.tierPriorityBoost
            combined *= match.chunk.typedImportanceBoost
            if !normalizedProject.isEmpty && match.chunk.tags.contains(normalizedProject) {
                combined *= 1.25
            }
            return RecallHit(
                chunk: match.chunk,
                bm25Score: match.score,
                normalizedBM25: normBM25,
                recencyScore: recency,
                combinedScore: combined,
                viaAssociation: false
            )
        }

        scoredHits.sort { $0.combinedScore > $1.combinedScore }

        // 4. 1-Hop Associative Spread Activation via [[wikilinks]] & strong #tags
        if config.enableAssociativeSpread, !scoredHits.isEmpty {
            let seeds = Array(scoredHits.prefix(3))
            let existingChunkIDs = Set(scoredHits.map(\.chunk.id))
            var activatedLinks = Set<String>()
            var activatedTags = Set<String>()
            let genericTags: Set<String> = ["logbook", "episodic", "session", "core", "index", "profile", "preferences"]

            for seed in seeds {
                for link in seed.chunk.wikilinks {
                    activatedLinks.insert(link.lowercased())
                }
                for tag in seed.chunk.tags where !genericTags.contains(tag) {
                    activatedTags.insert(tag)
                }
            }

            var associativeHits: [RecallHit] = []
            for chunk in snapshotChunks where chunk.tier != .core && !existingChunkIDs.contains(chunk.id) {
                let docStem = URL(fileURLWithPath: chunk.relativePath)
                    .deletingPathExtension().lastPathComponent.lowercased()
                let titleSlug = MarkdownVaultStore.slugifyTag(chunk.documentTitle)

                let directLinkMatch = activatedLinks.contains(docStem)
                    || activatedLinks.contains(titleSlug)
                    || activatedLinks.contains(chunk.relativePath.lowercased())
                let sharedTagCount = chunk.tags.filter { activatedTags.contains($0) }.count

                guard directLinkMatch || sharedTagCount >= 2 else { continue }

                let recency = Self.temporalRecency(
                    timestamp: chunk.timestamp,
                    now: now,
                    tier: chunk.tier,
                    pinned: chunk.pinned,
                    config: config
                )
                let seedStrength = seeds.first?.combinedScore ?? 0.5
                let assocStrength = directLinkMatch ? 0.62 : min(0.45, Double(sharedTagCount) * 0.18)
                let combined = seedStrength * assocStrength * (0.65 + 0.35 * recency) * chunk.tier.tierPriorityBoost

                associativeHits.append(RecallHit(
                    chunk: chunk,
                    bm25Score: 0,
                    normalizedBM25: 0,
                    recencyScore: recency,
                    combinedScore: combined,
                    viaAssociation: true
                ))
            }

            associativeHits.sort { $0.combinedScore > $1.combinedScore }
            scoredHits.append(contentsOf: associativeHits.prefix(2))
            scoredHits.sort { $0.combinedScore > $1.combinedScore }
        }

        // 5. Budget-capped selection of top hits
        let usedTokensSoFar = estimateTokens(coreText) + estimateTokens(recentText) + 120
        var remainingTokens = max(200, budget - usedTokensSoFar)
        var selectedHits: [RecallHit] = []

        for hit in scoredHits {
            if selectedHits.count >= config.maxHits { break }
            let cost = hit.chunk.estimatedTokens + 24
            if cost <= remainingTokens || selectedHits.isEmpty {
                selectedHits.append(hit)
                remainingTokens = max(0, remainingTokens - cost)
            }
        }

        let formatted = formatPromptBlock(
            coreText: coreText,
            recentText: recentText,
            hits: selectedHits
        )

        return RecallBundle(
            query: query,
            coreMemoryText: coreText,
            recentLogbookText: recentText,
            hits: selectedHits,
            formattedPromptBlock: formatted,
            estimatedTokens: estimateTokens(formatted),
            tokenBudget: budget
        )
    }

    // MARK: - Formatting

    private func assembleCoreMemory(_ coreDocs: [EngramDocument], maxTokens: Int) -> String {
        guard !coreDocs.isEmpty else { return "" }
        let ordered = coreDocs.sorted { lhs, rhs in
            if lhs.relativePath.lowercased() == "user.md" { return true }
            if rhs.relativePath.lowercased() == "user.md" { return false }
            return lhs.relativePath < rhs.relativePath
        }
        var parts: [String] = []
        var used = 0
        for doc in ordered {
            let body = MarkdownVaultStore.stripFrontmatter(doc.content)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { continue }
            let section = "### [\(doc.relativePath)]\n\(truncateToTokens(body, maxTokens: max(80, maxTokens - used)))"
            used += estimateTokens(section)
            parts.append(section)
            if used >= maxTokens { break }
        }
        return parts.joined(separator: "\n\n")
    }

    private func assembleRecentLogbook(_ docs: [EngramDocument], now: Date, maxTokens: Int) -> String {
        let today = MarkdownVaultStore.dayFormatter.string(from: now)
        let yesterdayDate = Calendar.current.date(byAdding: .day, value: -1, to: now) ?? now
        let yesterday = MarkdownVaultStore.dayFormatter.string(from: yesterdayDate)

        var selectedDocs: [EngramDocument] = []
        for path in ["logbook/\(today).md", "logbook/\(yesterday).md"] {
            if let doc = docs.first(where: { $0.relativePath == path }) {
                selectedDocs.append(doc)
            }
        }

        // Fallback: if neither today nor yesterday has entries, pull the 2 most recent logbook files
        // so starting a brand-new chat after a break still carries continuity with recent work!
        if selectedDocs.isEmpty {
            let latestEpisodic = docs
                .filter { $0.tier == .episodic }
                .sorted { $0.updatedAt > $1.updatedAt }
                .prefix(2)
            selectedDocs.append(contentsOf: latestEpisodic)
        }

        var sections: [String] = []
        var used = 0

        for doc in selectedDocs {
            let body = MarkdownVaultStore.stripFrontmatter(doc.content)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { continue }
            // Keep the tail (most recent entries) of each recent logbook
            let allowed = max(80, maxTokens - used)
            let tail = tailToTokens(body, maxTokens: allowed)
            sections.append("### [\(doc.relativePath)]\n\(tail)")
            used += estimateTokens(tail)
            if used >= maxTokens { break }
        }
        return sections.joined(separator: "\n\n")
    }

    private func formatPromptBlock(
        coreText: String,
        recentText: String,
        hits: [RecallHit]
    ) -> String {
        if coreText.isEmpty && recentText.isEmpty && hits.isEmpty {
            return ""
        }

        var lines: [String] = [
            "=== KOBEAN ENGRAM — PERSISTENT MEMORY LOGBOOK ===",
            "You have access to the user's persistent cross-provider memory vault (plain Markdown logbooks & topic notes).",
            "Use these recalled memories naturally for continuity, respect standing rules/preferences, and prioritize newer decisions if two notes conflict.",
            "If you discover a durable user preference, architectural decision, or bug fix worth remembering permanently, you may optionally emit a concise line formatted as:",
            "<engram_note type=\"Decision|Fact|Preference|Fix|Rule\" tags=\"tag1,tag2\">Concise takeaway</engram_note>",
            ""
        ]

        if !coreText.isEmpty {
            lines.append("## Core Standing Memory")
            lines.append(coreText)
            lines.append("")
        }

        if !hits.isEmpty {
            lines.append("## Recalled Related Engrams (Cue-Triggered)")
            for hit in hits {
                let day = MarkdownVaultStore.dayFormatter.string(from: hit.chunk.timestamp)
                let via = hit.viaAssociation ? " [associated]" : ""
                let heading = hit.chunk.sectionHeading.isEmpty ? "" : " › \(hit.chunk.sectionHeading)"
                lines.append("### [\(hit.chunk.relativePath)\(heading)] (\(day)\(via))")
                lines.append(hit.chunk.text.trimmingCharacters(in: .whitespacesAndNewlines))
                lines.append("")
            }
        }

        if !recentText.isEmpty {
            lines.append("## Recent Episodic Continuity (Today / Yesterday)")
            lines.append(recentText)
            lines.append("")
        }

        lines.append("=== END KOBEAN ENGRAM MEMORY ===")
        return lines.joined(separator: "\n")
    }

    private func estimateTokens(_ text: String) -> Int {
        max(0, text.count / 4)
    }

    private func truncateToTokens(_ text: String, maxTokens: Int) -> String {
        let maxChars = max(120, maxTokens * 4)
        guard text.count > maxChars else { return text }
        return String(text.prefix(maxChars)) + "\n…(truncated)"
    }

    private func tailToTokens(_ text: String, maxTokens: Int) -> String {
        let maxChars = max(120, maxTokens * 4)
        guard text.count > maxChars else { return text }
        return "…(earlier entries omitted)\n" + String(text.suffix(maxChars))
    }
}
