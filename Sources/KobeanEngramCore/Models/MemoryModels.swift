import Foundation

public enum MemoryTier: String, Codable, CaseIterable, Sendable {
    case core = "core"           // MEMORY.md & USER.md
    case semantic = "semantic"   // topics/*.md
    case episodic = "episodic"   // logbook/YYYY-MM-DD.md
    case session = "session"     // sessions/*.md

    public var displayName: String {
        switch self {
        case .core: return "Core Memory"
        case .semantic: return "Topic Knowledge"
        case .episodic: return "Daily Logbook"
        case .session: return "Session Transcript"
        }
    }

    public var folderName: String? {
        switch self {
        case .core: return nil
        case .semantic: return "topics"
        case .episodic: return "logbook"
        case .session: return "sessions"
        }
    }

    public var defaultHalfLifeDays: Double {
        switch self {
        case .core: return 3650.0      // Essentially permanent
        case .semantic: return 90.0    // Slow decay for distilled knowledge
        case .episodic: return 14.0    // Faster decay for chronological logs
        case .session: return 7.0      // Steep decay for raw transcripts
        }
    }

    public var tierPriorityBoost: Double {
        switch self {
        case .core: return 1.35
        case .semantic: return 1.25
        case .episodic: return 1.05
        case .session: return 0.85
        }
    }
}

public enum MemoryItemKind: String, Codable, CaseIterable, Sendable {
    case decision = "Decision"
    case fact = "Fact"
    case preference = "Preference"
    case rule = "Rule"
    case fix = "Fix"
    case todo = "Todo"
    case note = "Note"

    public var importanceWeight: Double {
        switch self {
        case .rule: return 1.4
        case .preference: return 1.35
        case .decision: return 1.3
        case .fix: return 1.25
        case .fact: return 1.15
        case .todo: return 1.1
        case .note: return 1.0
        }
    }
}

public struct ExtractedMemoryItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var kind: MemoryItemKind
    public var content: String
    public var tags: [String]
    public var wikilinks: [String]

    public init(
        id: UUID = UUID(),
        kind: MemoryItemKind,
        content: String,
        tags: [String] = [],
        wikilinks: [String] = []
    ) {
        self.id = id
        self.kind = kind
        self.content = content
        self.tags = tags
        self.wikilinks = wikilinks
    }

    public var formattedBullet: String {
        let tagSuffix = tags.isEmpty ? "" : " " + tags.map { "#\($0)" }.joined(separator: " ")
        return "- \(kind.rawValue): \(content)\(tagSuffix)"
    }
}

public struct EngramDocument: Identifiable, Codable, Equatable, Sendable {
    public var id: String { relativePath }
    public var relativePath: String
    public var title: String
    public var tier: MemoryTier
    public var content: String
    public var tags: [String]
    public var wikilinks: [String]
    public var pinned: Bool
    public var updatedAt: Date
    public var byteSize: Int

    public init(
        relativePath: String,
        title: String,
        tier: MemoryTier,
        content: String,
        tags: [String] = [],
        wikilinks: [String] = [],
        pinned: Bool = false,
        updatedAt: Date = Date(),
        byteSize: Int? = nil
    ) {
        self.relativePath = relativePath
        self.title = title
        self.tier = tier
        self.content = content
        self.tags = tags
        self.wikilinks = wikilinks
        self.pinned = pinned
        self.updatedAt = updatedAt
        self.byteSize = byteSize ?? content.utf8.count
    }

    public var estimatedTokens: Int {
        max(1, content.count / 4)
    }
}

public struct EngramChunk: Identifiable, Equatable, Sendable {
    public var id: String
    public var relativePath: String
    public var documentTitle: String
    public var sectionHeading: String
    public var tier: MemoryTier
    public var text: String
    public var tags: [String]
    public var wikilinks: [String]
    public var pinned: Bool
    public var timestamp: Date
    public var typedImportanceBoost: Double

    public init(
        id: String,
        relativePath: String,
        documentTitle: String,
        sectionHeading: String,
        tier: MemoryTier,
        text: String,
        tags: [String],
        wikilinks: [String],
        pinned: Bool,
        timestamp: Date,
        typedImportanceBoost: Double = 1.0
    ) {
        self.id = id
        self.relativePath = relativePath
        self.documentTitle = documentTitle
        self.sectionHeading = sectionHeading
        self.tier = tier
        self.text = text
        self.tags = tags
        self.wikilinks = wikilinks
        self.pinned = pinned
        self.timestamp = timestamp
        self.typedImportanceBoost = typedImportanceBoost
    }

    public var estimatedTokens: Int {
        max(1, text.count / 4)
    }
}

public struct RecallHit: Identifiable, Equatable, Sendable {
    public var id: String { chunk.id }
    public var chunk: EngramChunk
    public var bm25Score: Double
    public var normalizedBM25: Double
    public var recencyScore: Double
    public var combinedScore: Double
    public var viaAssociation: Bool

    public init(
        chunk: EngramChunk,
        bm25Score: Double,
        normalizedBM25: Double,
        recencyScore: Double,
        combinedScore: Double,
        viaAssociation: Bool = false
    ) {
        self.chunk = chunk
        self.bm25Score = bm25Score
        self.normalizedBM25 = normalizedBM25
        self.recencyScore = recencyScore
        self.combinedScore = combinedScore
        self.viaAssociation = viaAssociation
    }

    public func toSnapshot() -> RecallHitSnapshot {
        let trimmed = chunk.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let excerpt = trimmed.count > 220 ? String(trimmed.prefix(220)) + "…" : trimmed
        let title = chunk.sectionHeading.isEmpty
            ? chunk.documentTitle
            : "\(chunk.documentTitle) › \(chunk.sectionHeading)"
        return RecallHitSnapshot(
            id: chunk.id,
            title: title,
            relativePath: chunk.relativePath,
            tier: chunk.tier,
            combinedScore: combinedScore,
            bm25Score: normalizedBM25,
            recencyScore: recencyScore,
            viaAssociation: viaAssociation,
            excerpt: excerpt
        )
    }
}

public struct RecallBundle: Equatable, Sendable {
    public var query: String
    public var coreMemoryText: String
    public var recentLogbookText: String
    public var hits: [RecallHit]
    public var formattedPromptBlock: String
    public var estimatedTokens: Int
    public var tokenBudget: Int

    public init(
        query: String,
        coreMemoryText: String,
        recentLogbookText: String,
        hits: [RecallHit],
        formattedPromptBlock: String,
        estimatedTokens: Int,
        tokenBudget: Int
    ) {
        self.query = query
        self.coreMemoryText = coreMemoryText
        self.recentLogbookText = recentLogbookText
        self.hits = hits
        self.formattedPromptBlock = formattedPromptBlock
        self.estimatedTokens = estimatedTokens
        self.tokenBudget = tokenBudget
    }
}

public struct RecallConfiguration: Codable, Equatable, Sendable {
    /// Total token budget injected as recalled memory per prompt
    public var tokenBudget: Int
    /// Weight of temporal recency in [0.0, 0.7]; relevance weight is (1 - recencyWeight)
    public var recencyWeight: Double
    /// Half-life in days for episodic daily logbooks
    public var episodicHalfLifeDays: Double
    /// Half-life in days for distilled semantic topic notes
    public var semanticHalfLifeDays: Double
    /// Maximum cue-triggered memory hits to inject
    public var maxHits: Int
    /// Whether to include today's + yesterday's episodic summary unconditionally
    public var includeRecentContinuity: Bool
    /// Whether to perform 1-hop [[wikilink]] and #tag associative spreading activation
    public var enableAssociativeSpread: Bool
    /// Whether to auto-record every completed turn to logbook/YYYY-MM-DD.md
    public var autoRecordLogbook: Bool
    /// Whether recall is enabled during chat
    public var recallEnabled: Bool

    public init(
        tokenBudget: Int = 2400,
        recencyWeight: Double = 0.28,
        episodicHalfLifeDays: Double = 14.0,
        semanticHalfLifeDays: Double = 90.0,
        maxHits: Int = 6,
        includeRecentContinuity: Bool = true,
        enableAssociativeSpread: Bool = true,
        autoRecordLogbook: Bool = true,
        recallEnabled: Bool = true
    ) {
        self.tokenBudget = tokenBudget
        self.recencyWeight = recencyWeight
        self.episodicHalfLifeDays = episodicHalfLifeDays
        self.semanticHalfLifeDays = semanticHalfLifeDays
        self.maxHits = maxHits
        self.includeRecentContinuity = includeRecentContinuity
        self.enableAssociativeSpread = enableAssociativeSpread
        self.autoRecordLogbook = autoRecordLogbook
        self.recallEnabled = recallEnabled
    }
}

public struct VaultStats: Equatable, Sendable {
    public var totalDocuments: Int
    public var coreCount: Int
    public var topicCount: Int
    public var logbookCount: Int
    public var sessionCount: Int
    public var totalChunksIndexed: Int
    public var totalBytes: Int
    public var lastUpdated: Date?

    public init(
        totalDocuments: Int = 0,
        coreCount: Int = 0,
        topicCount: Int = 0,
        logbookCount: Int = 0,
        sessionCount: Int = 0,
        totalChunksIndexed: Int = 0,
        totalBytes: Int = 0,
        lastUpdated: Date? = nil
    ) {
        self.totalDocuments = totalDocuments
        self.coreCount = coreCount
        self.topicCount = topicCount
        self.logbookCount = logbookCount
        self.sessionCount = sessionCount
        self.totalChunksIndexed = totalChunksIndexed
        self.totalBytes = totalBytes
        self.lastUpdated = lastUpdated
    }
}
