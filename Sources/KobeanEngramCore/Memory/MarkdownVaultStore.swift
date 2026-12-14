import Foundation

public enum VaultError: LocalizedError, Sendable {
    case invalidRelativePath(String)
    case readFailed(String, String)
    case writeFailed(String, String)

    public var errorDescription: String? {
        switch self {
        case .invalidRelativePath(let path):
            return "Invalid vault path: \(path)"
        case .readFailed(let path, let reason):
            return "Failed to read \(path): \(reason)"
        case .writeFailed(let path, let reason):
            return "Failed to write \(path): \(reason)"
        }
    }
}

/// File-first Markdown vault manager.
/// Every memory lives as plain human-readable Markdown on disk so users and external tools
/// can inspect, edit, grep, or git-version their AI brain directly.
public final class MarkdownVaultStore: @unchecked Sendable {
    public let rootURL: URL
    public var redactionPolicy: RedactionPolicy
    private let fileManager: FileManager
    private let queue = DispatchQueue(label: "com.kobenguyent.KobeanEngram.vault", qos: .userInitiated)

    public init(
        rootURL: URL,
        redactionPolicy: RedactionPolicy = RedactionPolicy(),
        fileManager: FileManager = .default
    ) {
        self.rootURL = rootURL
        self.redactionPolicy = redactionPolicy
        self.fileManager = fileManager
    }

    public convenience init(rootPath: String, redactionPolicy: RedactionPolicy = RedactionPolicy()) {
        self.init(rootURL: URL(fileURLWithPath: rootPath, isDirectory: true), redactionPolicy: redactionPolicy)
    }

    // MARK: - Bootstrap

    public func ensureVaultStructure() throws {
        try queue.sync {
            let subdirs = ["logbook", "topics", "sessions"]
            try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
            for dir in subdirs {
                let url = rootURL.appendingPathComponent(dir, isDirectory: true)
                try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
            }

            let memoryURL = rootURL.appendingPathComponent("MEMORY.md")
            if !fileManager.fileExists(atPath: memoryURL.path) {
                let template = """
                ---
                title: Core Memory
                pinned: true
                tags: [core, index]
                ---

                # Core Memory (MEMORY.md)

                Standing facts, rules, and decisions shared across **every** AI provider and session.
                Use `/remember <fact>` in chat or edit this file directly.

                ## Standing Rules & Preferences
                - Rule: Prioritize clear, idiomatic, production-ready solutions and recall relevant past decisions before suggesting changes.

                ## Active Topics Index
                - [[getting-started]] — How KobeanEngram organizes episodic logbooks and semantic topic memory.
                """
                try template.write(to: memoryURL, atomically: true, encoding: .utf8)
            }

            let userURL = rootURL.appendingPathComponent("USER.md")
            if !fileManager.fileExists(atPath: userURL.path) {
                let template = """
                ---
                title: User Profile
                pinned: true
                tags: [profile, preferences]
                ---

                # User Profile (USER.md)

                - Preference: Role — iOS / macOS developer working locally on MacBook Pro.
                - Preference: Communication — concise, practical, engineering-first explanations.
                """
                try template.write(to: userURL, atomically: true, encoding: .utf8)
            }

            let starterTopicURL = rootURL.appendingPathComponent("topics/getting-started.md")
            if !fileManager.fileExists(atPath: starterTopicURL.path) {
                let starter = """
                ---
                title: Getting Started with KobeanEngram
                pinned: false
                tags: [kobean-engram, memory, logbook]
                ---

                # Getting Started with KobeanEngram

                - Fact: KobeanEngram stores all AI memory as plain Markdown files inside this vault so every AI provider (OpenAI, Anthropic, Gemini, Ollama, local CLIs) shares one persistent brain.
                - Fact: Daily conversations are automatically recorded into `logbook/YYYY-MM-DD.md` (episodic memory) and can be distilled into `topics/*.md` (semantic memory).
                - Fact: Cue-triggered recall combines BM25 lexical matching, exponential temporal decay, typed importance weighting, and `[[wikilink]]` associative spreading.
                """
                try starter.write(to: starterTopicURL, atomically: true, encoding: .utf8)
            }
        }
    }

    // MARK: - Path Safety

    public func resolvedURL(forRelativePath relativePath: String) throws -> URL {
        let cleaned = relativePath
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\", with: "/")
        guard !cleaned.isEmpty,
              !cleaned.hasPrefix("/"),
              !cleaned.contains("..") else {
            throw VaultError.invalidRelativePath(relativePath)
        }
        let target = rootURL.appendingPathComponent(cleaned).standardizedFileURL
        let rootStd = rootURL.standardizedFileURL
        guard target.path.hasPrefix(rootStd.path) else {
            throw VaultError.invalidRelativePath(relativePath)
        }
        return target
    }

    // MARK: - CRUD

    public func loadAllDocuments() throws -> [EngramDocument] {
        try ensureVaultStructure()
        return queue.sync {
            var docs: [EngramDocument] = []
            guard let enumerator = fileManager.enumerator(
                at: rootURL,
                includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) else {
                return docs
            }

            let rootPath = rootURL.standardizedFileURL.path
            for case let fileURL as URL in enumerator {
                guard fileURL.pathExtension.lowercased() == "md" else { continue }
                let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey])
                guard values?.isRegularFile == true else { continue }

                let stdPath = fileURL.standardizedFileURL.path
                let relPath = stdPath.hasPrefix(rootPath + "/")
                    ? String(stdPath.dropFirst(rootPath.count + 1))
                    : fileURL.lastPathComponent

                guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }
                let tier = Self.classifyTier(relativePath: relPath)
                let meta = Self.parseMetadata(content: content, relativePath: relPath)
                let modDate = meta.frontmatterDate ?? values?.contentModificationDate ?? Date()
                let byteSize = values?.fileSize ?? content.utf8.count

                docs.append(EngramDocument(
                    relativePath: relPath,
                    title: meta.title,
                    tier: tier,
                    content: content,
                    tags: meta.tags,
                    wikilinks: meta.wikilinks,
                    pinned: meta.pinned || tier == .core,
                    updatedAt: modDate,
                    byteSize: byteSize
                ))
            }

            return docs.sorted { lhs, rhs in
                if lhs.tier != rhs.tier {
                    return Self.tierSortOrder(lhs.tier) < Self.tierSortOrder(rhs.tier)
                }
                return lhs.updatedAt > rhs.updatedAt
            }
        }
    }

    public func readDocument(relativePath: String) throws -> EngramDocument {
        let url = try resolvedURL(forRelativePath: relativePath)
        return try queue.sync {
            do {
                let content = try String(contentsOf: url, encoding: .utf8)
                let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                let tier = Self.classifyTier(relativePath: relativePath)
                let meta = Self.parseMetadata(content: content, relativePath: relativePath)
                return EngramDocument(
                    relativePath: relativePath,
                    title: meta.title,
                    tier: tier,
                    content: content,
                    tags: meta.tags,
                    wikilinks: meta.wikilinks,
                    pinned: meta.pinned || tier == .core,
                    updatedAt: meta.frontmatterDate ?? values?.contentModificationDate ?? Date(),
                    byteSize: values?.fileSize ?? content.utf8.count
                )
            } catch {
                throw VaultError.readFailed(relativePath, error.localizedDescription)
            }
        }
    }

    @discardableResult
    public func saveDocument(relativePath: String, content: String) throws -> EngramDocument {
        try saveDocumentWithRedaction(relativePath: relativePath, content: content).document
    }

    /// Redacts sensitive secrets & PII according to `redactionPolicy` BEFORE persisting to disk.
    public func saveDocumentWithRedaction(
        relativePath: String,
        content: String
    ) throws -> (document: EngramDocument, redaction: RedactionResult) {
        try ensureVaultStructure()
        let url = try resolvedURL(forRelativePath: relativePath)
        let redacted = SensitiveDataRedactor.redact(content, policy: redactionPolicy)
        try queue.sync {
            do {
                try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try redacted.redactedText.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                throw VaultError.writeFailed(relativePath, error.localizedDescription)
            }
        }
        let doc = try readDocument(relativePath: relativePath)
        return (doc, redacted)
    }

    public func deleteDocument(relativePath: String) throws {
        let url = try resolvedURL(forRelativePath: relativePath)
        try queue.sync {
            if fileManager.fileExists(atPath: url.path) {
                try fileManager.removeItem(at: url)
            }
        }
    }

    // MARK: - High-Level Cognitive Writes

    /// Appends a pinned memory item directly into MEMORY.md (`/remember <fact>`), redacting sensitive info first.
    @discardableResult
    public func appendCoreMemory(
        item: ExtractedMemoryItem,
        date: Date = Date()
    ) throws -> EngramDocument {
        try appendCoreMemoryWithRedaction(item: item, date: date).document
    }

    public func appendCoreMemoryWithRedaction(
        item: ExtractedMemoryItem,
        date: Date = Date()
    ) throws -> (document: EngramDocument, redaction: RedactionResult) {
        try ensureVaultStructure()
        let rel = "MEMORY.md"
        var existing = (try? readDocument(relativePath: rel).content) ?? "# Core Memory (MEMORY.md)\n"
        let redContent = SensitiveDataRedactor.redact(item.content, policy: redactionPolicy)
        let safeItem = ExtractedMemoryItem(
            id: item.id,
            kind: item.kind,
            content: redContent.redactedText,
            tags: item.tags.filter { !SensitiveDataRedactor.redact($0, policy: redactionPolicy).didRedact },
            wikilinks: item.wikilinks
        )
        let stamp = Self.dayFormatter.string(from: date)
        let line = "\(safeItem.formattedBullet) _(pinned \(stamp))_"
        if !existing.hasSuffix("\n") {
            existing += "\n"
        }
        if !existing.contains("## Pinned Engrams") {
            existing += "\n## Pinned Engrams\n"
        }
        existing += "\(line)\n"
        let saved = try saveDocumentWithRedaction(relativePath: rel, content: existing)
        return (saved.document, SensitiveDataRedactor.mergeFindings([redContent, saved.redaction]))
    }

    /// Appends a structured episodic turn entry to `logbook/YYYY-MM-DD.md`, redacting sensitive info before persistence.
    @discardableResult
    public func appendLogbookEntry(
        userPrompt: String,
        assistantReply: String,
        providerName: String,
        modelName: String,
        projectTag: String,
        extractedItems: [ExtractedMemoryItem],
        sessionTranscriptPath: String?,
        recalledPaths: [String],
        date: Date = Date()
    ) throws -> String {
        try appendLogbookEntryWithRedaction(
            userPrompt: userPrompt,
            assistantReply: assistantReply,
            providerName: providerName,
            modelName: modelName,
            projectTag: projectTag,
            extractedItems: extractedItems,
            sessionTranscriptPath: sessionTranscriptPath,
            recalledPaths: recalledPaths,
            date: date
        ).relativePath
    }

    public func appendLogbookEntryWithRedaction(
        userPrompt: String,
        assistantReply: String,
        providerName: String,
        modelName: String,
        projectTag: String,
        extractedItems: [ExtractedMemoryItem],
        sessionTranscriptPath: String?,
        recalledPaths: [String],
        date: Date = Date()
    ) throws -> (relativePath: String, redaction: RedactionResult) {
        try ensureVaultStructure()
        let dayString = Self.dayFormatter.string(from: date)
        let timeString = Self.timeFormatter.string(from: date)
        let relPath = "logbook/\(dayString).md"
        let url = try resolvedURL(forRelativePath: relPath)

        var existing: String
        if fileManager.fileExists(atPath: url.path),
           let loaded = try? String(contentsOf: url, encoding: .utf8) {
            existing = loaded
        } else {
            existing = """
            ---
            title: Logbook \(dayString)
            date: \(dayString)
            tags: [logbook, episodic]
            ---

            # Daily AI Logbook — \(dayString)

            """
        }

        // Redact raw prompt, reply, and extracted bullets BEFORE summarizing/truncating so partial secrets never survive truncation!
        let redPrompt = SensitiveDataRedactor.redact(userPrompt, policy: redactionPolicy)
        let redReply = SensitiveDataRedactor.redact(assistantReply, policy: redactionPolicy)
        var redactionReports: [RedactionResult] = [redPrompt, redReply]

        let cleanPrompt = Self.singleLineSummary(redPrompt.redactedText, maxLength: 180)
        let cleanReply = Self.singleLineSummary(redReply.redactedText, maxLength: 320)
        let normalizedProject = Self.slugifyTag(SensitiveDataRedactor.redactString(projectTag, policy: redactionPolicy))

        var safeItems: [ExtractedMemoryItem] = []
        var allTags = Set<String>()
        if !normalizedProject.isEmpty {
            allTags.insert(normalizedProject)
        }
        allTags.insert(Self.slugifyTag(providerName))
        for item in extractedItems {
            let redItem = SensitiveDataRedactor.redact(item.content, policy: redactionPolicy)
            redactionReports.append(redItem)
            let safeTags = item.tags.compactMap { rawTag -> String? in
                guard !SensitiveDataRedactor.redact(rawTag, policy: redactionPolicy).didRedact else { return nil }
                let s = Self.slugifyTag(rawTag)
                return s.isEmpty ? nil : s
            }
            for t in safeTags { allTags.insert(t) }
            safeItems.append(ExtractedMemoryItem(
                id: item.id,
                kind: item.kind,
                content: redItem.redactedText,
                tags: safeTags,
                wikilinks: item.wikilinks
            ))
        }
        let sortedTags = allTags.filter { !$0.isEmpty }.sorted()
        let tagLine = sortedTags.isEmpty ? "" : sortedTags.map { "#\($0)" }.joined(separator: " ")

        var entry = "\n## \(timeString) — \(providerName) (\(modelName))\n"
        if !tagLine.isEmpty {
            entry += "- Tags: \(tagLine)\n"
        }
        if let transcript = sessionTranscriptPath, !transcript.isEmpty {
            entry += "- Transcript: [[\(transcript)]]\n"
        }
        if !recalledPaths.isEmpty {
            let uniqueRecalled = Array(NSOrderedSet(array: recalledPaths)) as? [String] ?? recalledPaths
            entry += "- Recalled: \(uniqueRecalled.prefix(5).joined(separator: ", "))\n"
        }
        entry += "- Ask: \(cleanPrompt)\n"
        entry += "- Outcome: \(cleanReply)\n"
        for item in safeItems {
            entry += "\(item.formattedBullet)\n"
        }

        existing += entry
        let saved = try saveDocumentWithRedaction(relativePath: relPath, content: existing)
        redactionReports.append(saved.redaction)
        return (relPath, SensitiveDataRedactor.mergeFindings(redactionReports))
    }

    /// Saves or updates a readable full Markdown transcript for a session under `sessions/`, redacting all sensitive info.
    @discardableResult
    public func saveSessionTranscript(_ session: ChatSession) throws -> String {
        try saveSessionTranscriptWithRedaction(session).relativePath
    }

    public func saveSessionTranscriptWithRedaction(_ session: ChatSession) throws -> (relativePath: String, redaction: RedactionResult) {
        try ensureVaultStructure()
        let relPath: String
        if let existing = session.transcriptRelativePath, !existing.isEmpty {
            relPath = existing
        } else {
            let stamp = Self.sessionStampFormatter.string(from: session.createdAt)
            let shortID = String(session.id.uuidString.prefix(8)).lowercased()
            relPath = "sessions/\(stamp)-\(shortID).md"
        }

        let dayStr = Self.dayFormatter.string(from: session.updatedAt)
        var tags = ["session"]
        let proj = Self.slugifyTag(session.projectTag)
        if !proj.isEmpty { tags.append(proj) }

        let safeTitle = SensitiveDataRedactor.redactString(
            session.title.replacingOccurrences(of: "\n", with: " "),
            policy: redactionPolicy
        )

        var md = """
        ---
        title: \(safeTitle)
        date: \(dayStr)
        tags: [\(tags.joined(separator: ", "))]
        ---

        # \(safeTitle)

        - Created: \(Self.isoFormatter.string(from: session.createdAt))
        - Updated: \(Self.isoFormatter.string(from: session.updatedAt))
        """
        if !session.workingDirectory.isEmpty {
            md += "\n- Workspace: `\(session.workingDirectory)`"
        }
        md += "\n\n---\n"

        for msg in session.messages {
            let t = Self.timeFormatter.string(from: msg.timestamp)
            switch msg.role {
            case .user:
                md += "\n### User (\(t))\n\n\(msg.content)\n"
            case .assistant:
                let who = [msg.providerName, msg.modelName].compactMap { $0 }.joined(separator: " / ")
                let header = who.isEmpty ? "Assistant (\(t))" : "\(who) (\(t))"
                md += "\n### \(header)\n\n\(msg.content)\n"
            case .system:
                continue
            }
        }

        let saved = try saveDocumentWithRedaction(relativePath: relPath, content: md)
        return (relPath, saved.redaction)
    }

    /// Creates or appends distilled semantic items into `topics/<slug>.md`, redacting sensitive info first.
    @discardableResult
    public func upsertTopicNote(
        topicTitle: String,
        bullets: [String],
        tags: [String] = [],
        pinned: Bool = false,
        date: Date = Date()
    ) throws -> EngramDocument {
        try ensureVaultStructure()
        let safeTitle = SensitiveDataRedactor.redactString(topicTitle, policy: redactionPolicy)
        let safeBullets = bullets.map { SensitiveDataRedactor.redactString($0, policy: redactionPolicy) }
        let safeTags = tags.filter { !SensitiveDataRedactor.redact($0, policy: redactionPolicy).didRedact }
        let slug = Self.slugifyTag(safeTitle)
        let safeSlug = slug.isEmpty ? "general-notes" : slug
        let relPath = "topics/\(safeSlug).md"
        let dayStr = Self.dayFormatter.string(from: date)

        if let existing = try? readDocument(relativePath: relPath) {
            var updated = existing.content
            if !updated.hasSuffix("\n") { updated += "\n" }
            let existingLines = Set(updated.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) })
            let fresh = safeBullets.filter { !existingLines.contains($0.trimmingCharacters(in: .whitespaces)) }
            if !fresh.isEmpty {
                updated += "\n## Consolidated \(dayStr)\n"
                for bullet in fresh {
                    let normalized = bullet.hasPrefix("- ") ? bullet : "- \(bullet)"
                    updated += "\(normalized)\n"
                }
            }
            return try saveDocument(relativePath: relPath, content: updated)
        } else {
            let cleanTags = Array(Set([safeSlug] + safeTags.map(Self.slugifyTag).filter { !$0.isEmpty })).sorted()
            var body = """
            ---
            title: \(safeTitle)
            date: \(dayStr)
            pinned: \(pinned ? "true" : "false")
            tags: [\(cleanTags.joined(separator: ", "))]
            ---

            # \(safeTitle)

            """
            for bullet in safeBullets {
                let normalized = bullet.hasPrefix("- ") ? bullet : "- \(bullet)"
                body += "\(normalized)\n"
            }
            return try saveDocument(relativePath: relPath, content: body)
        }
    }

    // MARK: - Chunking for Retrieval

    public func chunkDocuments(_ documents: [EngramDocument]) -> [EngramChunk] {
        var chunks: [EngramChunk] = []
        for doc in documents {
            chunks.append(contentsOf: Self.splitDocumentIntoChunks(doc))
        }
        return chunks
    }

    public static func splitDocumentIntoChunks(_ doc: EngramDocument) -> [EngramChunk] {
        let stripped = stripFrontmatter(doc.content)
        let lines = stripped.components(separatedBy: .newlines)

        var currentHeading = ""
        var buffer: [String] = []
        var sectionIndex = 0
        var results: [EngramChunk] = []

        func flushSection() {
            let joined = buffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !joined.isEmpty else { return }

            // Split very long sections (~1400 chars) on paragraph boundaries so BM25 stays focused
            let subBlocks = splitLongBlock(joined, maxChars: 1400)
            for (subIdx, block) in subBlocks.enumerated() {
                let chunkTags = Array(Set(doc.tags + extractHashtags(from: block))).sorted()
                let chunkLinks = Array(Set(doc.wikilinks + extractWikilinks(from: block))).sorted()
                let importance = computeTypedImportanceBoost(text: block)
                let chunkID = "\(doc.relativePath)#\(sectionIndex).\(subIdx)"
                results.append(EngramChunk(
                    id: chunkID,
                    relativePath: doc.relativePath,
                    documentTitle: doc.title,
                    sectionHeading: currentHeading,
                    tier: doc.tier,
                    text: block,
                    tags: chunkTags,
                    wikilinks: chunkLinks,
                    pinned: doc.pinned,
                    timestamp: doc.updatedAt,
                    typedImportanceBoost: importance
                ))
            }
            sectionIndex += 1
            buffer.removeAll()
        }

        for line in lines {
            if line.hasPrefix("## ") || line.hasPrefix("### ") {
                flushSection()
                currentHeading = line
                    .replacingOccurrences(of: "### ", with: "")
                    .replacingOccurrences(of: "## ", with: "")
                    .trimmingCharacters(in: .whitespaces)
            } else {
                buffer.append(line)
            }
        }
        flushSection()
        return results
    }

    private static func splitLongBlock(_ text: String, maxChars: Int) -> [String] {
        guard text.count > maxChars else { return [text] }
        let paragraphs = text.components(separatedBy: "\n\n")
        var out: [String] = []
        var current = ""
        for p in paragraphs {
            if !current.isEmpty && (current.count + p.count + 2) > maxChars {
                out.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                current = p
            } else {
                current = current.isEmpty ? p : current + "\n\n" + p
            }
        }
        if !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            out.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return out
    }

    private static func computeTypedImportanceBoost(text: String) -> Double {
        var boost = 1.0
        for kind in MemoryItemKind.allCases {
            if text.contains("- \(kind.rawValue):") || text.contains("\(kind.rawValue):") {
                boost = max(boost, kind.importanceWeight)
            }
        }
        return boost
    }

    // MARK: - Metadata Parsing Helpers

    public struct ParsedMetadata {
        public var title: String
        public var tags: [String]
        public var wikilinks: [String]
        public var pinned: Bool
        public var frontmatterDate: Date?
    }

    public static func classifyTier(relativePath: String) -> MemoryTier {
        let lower = relativePath.lowercased()
        if lower == "memory.md" || lower == "user.md" {
            return .core
        }
        if lower.hasPrefix("topics/") {
            return .semantic
        }
        if lower.hasPrefix("logbook/") {
            return .episodic
        }
        if lower.hasPrefix("sessions/") {
            return .session
        }
        return .semantic
    }

    private static func tierSortOrder(_ tier: MemoryTier) -> Int {
        switch tier {
        case .core: return 0
        case .episodic: return 1
        case .semantic: return 2
        case .session: return 3
        }
    }

    public static func stripFrontmatter(_ content: String) -> String {
        guard content.hasPrefix("---\n") || content.hasPrefix("---\r\n") else { return content }
        let lines = content.components(separatedBy: .newlines)
        for idx in 1..<lines.count {
            if lines[idx].trimmingCharacters(in: .whitespaces) == "---" {
                return lines[(idx + 1)...].joined(separator: "\n")
            }
        }
        return content
    }

    public static func parseMetadata(content: String, relativePath: String) -> ParsedMetadata {
        var title = URL(fileURLWithPath: relativePath).deletingPathExtension().lastPathComponent
        var tags = Set<String>()
        var pinned = false
        var fmDate: Date?

        let lines = content.components(separatedBy: .newlines)
        var bodyStartIndex = 0

        if lines.first?.trimmingCharacters(in: .whitespaces) == "---" {
            for idx in 1..<lines.count {
                let raw = lines[idx].trimmingCharacters(in: .whitespaces)
                if raw == "---" {
                    bodyStartIndex = idx + 1
                    break
                }
                if let colon = raw.firstIndex(of: ":") {
                    let key = String(raw[..<colon]).trimmingCharacters(in: .whitespaces).lowercased()
                    let val = String(raw[raw.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                    switch key {
                    case "title":
                        let cleaned = val.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                        if !cleaned.isEmpty { title = cleaned }
                    case "pinned":
                        pinned = (val.lowercased() == "true" || val == "1" || val.lowercased() == "yes")
                    case "tags":
                        let inner = val.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                        for t in inner.split(separator: ",") {
                            let s = slugifyTag(String(t))
                            if !s.isEmpty { tags.insert(s) }
                        }
                    case "date", "updated":
                        let cleaned = val.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                        if let d = dayFormatter.date(from: cleaned) {
                            fmDate = d
                        }
                    default:
                        break
                    }
                }
            }
        }

        // Also infer date from logbook/YYYY-MM-DD.md filename if not set in frontmatter
        if fmDate == nil {
            let base = URL(fileURLWithPath: relativePath).deletingPathExtension().lastPathComponent
            if base.count >= 10 {
                let prefix = String(base.prefix(10))
                if let d = dayFormatter.date(from: prefix) {
                    fmDate = d
                }
            }
        }

        // Fall back to first `# Heading` if title was only filename
        if title == URL(fileURLWithPath: relativePath).deletingPathExtension().lastPathComponent {
            for line in lines.dropFirst(bodyStartIndex) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("# ") {
                    title = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                    break
                }
            }
        }

        for t in extractHashtags(from: content) {
            tags.insert(t)
        }
        let wikilinks = extractWikilinks(from: content)

        return ParsedMetadata(
            title: title,
            tags: tags.sorted(),
            wikilinks: wikilinks,
            pinned: pinned,
            frontmatterDate: fmDate
        )
    }

    public static func extractHashtags(from text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: "(?:^|\\s)#([A-Za-z][A-Za-z0-9_-]{1,39})") else {
            return []
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        var results = Set<String>()
        for match in regex.matches(in: text, range: range) {
            if let r = Range(match.range(at: 1), in: text) {
                results.insert(text[r].lowercased())
            }
        }
        return results.sorted()
    }

    public static func extractWikilinks(from text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: "\\[\\[([^\\]|]+)(?:\\|[^\\]]+)?\\]\\]") else {
            return []
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        var results = Set<String>()
        for match in regex.matches(in: text, range: range) {
            if let r = Range(match.range(at: 1), in: text) {
                let link = text[r].trimmingCharacters(in: .whitespacesAndNewlines)
                if !link.isEmpty { results.insert(link.lowercased()) }
            }
        }
        return results.sorted()
    }

    public static func slugifyTag(_ raw: String) -> String {
        let lower = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        var out = ""
        var prevDash = false
        for scalar in lower.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                out.unicodeScalars.append(scalar)
                prevDash = false
            } else if !prevDash && !out.isEmpty {
                out.append("-")
                prevDash = true
            }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return String(out.prefix(40))
    }

    public static func singleLineSummary(_ text: String, maxLength: Int) -> String {
        let collapsed = text
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard collapsed.count > maxLength else { return collapsed }
        return String(collapsed.prefix(maxLength - 1)) + "…"
    }

    public static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    public static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    public static let sessionStampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HHmm"
        return f
    }()

    public static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
}
