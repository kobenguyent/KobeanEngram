import CryptoKit
import Foundation

public enum LegacyAISource: String, Codable, CaseIterable, Identifiable, Sendable {
    case geminiCLI = "gemini_cli"
    case antigravityCLI = "antigravity_cli"
    case copilotCLI = "copilot_cli"
    case openCodeCLI = "opencode_cli"
    case claudeCode = "claude_code"
    case codexCLI = "codex_cli"
    case lmStudio = "lm_studio"
    case ollamaDesktop = "ollama_desktop"
    case aider = "aider"
    case workspaceContext = "workspace_context"
    case chatGPTExport = "chatgpt_export"
    case claudeExport = "claude_export"
    case customFile = "custom_file"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .geminiCLI: return "Gemini CLI"
        case .antigravityCLI: return "Antigravity CLI"
        case .copilotCLI: return "GitHub Copilot CLI"
        case .openCodeCLI: return "OpenCode CLI"
        case .claudeCode: return "Claude Code"
        case .codexCLI: return "Codex CLI"
        case .lmStudio: return "LM Studio"
        case .ollamaDesktop: return "Ollama Desktop"
        case .aider: return "Aider"
        case .workspaceContext: return "Workspace Context"
        case .chatGPTExport: return "ChatGPT Export"
        case .claudeExport: return "Claude.ai Export"
        case .customFile: return "Custom File"
        }
    }

    public var iconSystemName: String {
        switch self {
        case .geminiCLI: return "wand.and.stars"
        case .antigravityCLI: return "sparkles"
        case .copilotCLI: return "chevron.left.forwardslash.chevron.right"
        case .openCodeCLI: return "terminal"
        case .claudeCode: return "brain.head.profile"
        case .codexCLI: return "curlybraces"
        case .lmStudio, .ollamaDesktop: return "desktopcomputer"
        case .aider: return "hammer"
        case .workspaceContext: return "doc.text.magnifyingglass"
        case .chatGPTExport, .claudeExport: return "archivebox"
        case .customFile: return "doc.badge.plus"
        }
    }

    public var shortTag: String {
        switch self {
        case .geminiCLI: return "gemini"
        case .antigravityCLI: return "antigravity"
        case .copilotCLI: return "copilot"
        case .openCodeCLI: return "opencode"
        case .claudeCode: return "claude"
        case .codexCLI: return "codex"
        case .lmStudio: return "lmstudio"
        case .ollamaDesktop: return "ollama"
        case .aider: return "aider"
        case .workspaceContext: return "context"
        case .chatGPTExport: return "chatgpt"
        case .claudeExport: return "claude-web"
        case .customFile: return "imported"
        }
    }
}

public enum DiscoveredArtifactKind: String, Codable, CaseIterable, Sendable {
    case savedMemory = "saved_memory"
    case contextRules = "context_rules"
    case chatSession = "chat_session"
    case chatHistory = "chat_history"

    public var displayName: String {
        switch self {
        case .savedMemory: return "Saved Memory"
        case .contextRules: return "Context / Rules"
        case .chatSession: return "Chat Session"
        case .chatHistory: return "Chat History"
        }
    }
}

public struct DiscoveredMemoryArtifact: Identifiable, Codable, Equatable, Hashable, Sendable {
    /// Deterministic SHA-256 fingerprint of source path + optional record identifier (for idempotent imports)
    public let id: String
    public let source: LegacyAISource
    public let kind: DiscoveredArtifactKind
    public let title: String
    public let projectTag: String
    public let sourcePath: String
    /// Optional sub-record ID (e.g. SQLite session row ID or conversation index inside an export file)
    public let recordIdentifier: String?
    public let fileSizeBytes: Int
    public let modifiedAt: Date
    public let detail: String

    public init(
        source: LegacyAISource,
        kind: DiscoveredArtifactKind,
        title: String,
        projectTag: String = "",
        sourcePath: String,
        recordIdentifier: String? = nil,
        fileSizeBytes: Int = 0,
        modifiedAt: Date = Date(),
        detail: String = ""
    ) {
        self.id = Self.fingerprint(sourcePath: sourcePath, recordIdentifier: recordIdentifier)
        self.source = source
        self.kind = kind
        self.title = title
        self.projectTag = MarkdownVaultStore.slugifyTag(projectTag)
        self.sourcePath = sourcePath
        self.recordIdentifier = recordIdentifier
        self.fileSizeBytes = fileSizeBytes
        self.modifiedAt = modifiedAt
        self.detail = detail
    }

    public static func fingerprint(sourcePath: String, recordIdentifier: String?) -> String {
        let raw = recordIdentifier.map { "\(sourcePath)#\($0)" } ?? sourcePath
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}

public struct HistoricalTurn: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let role: ChatRole
    public let content: String
    public let timestamp: Date
    public let modelName: String?

    public init(
        id: UUID = UUID(),
        role: ChatRole,
        content: String,
        timestamp: Date = Date(),
        modelName: String? = nil
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.timestamp = timestamp
        self.modelName = modelName
    }
}

public struct ExtractedHistoricalRecord: Equatable, Sendable {
    public let artifact: DiscoveredMemoryArtifact
    public let title: String
    public let createdAt: Date
    public let updatedAt: Date
    public let workingDirectory: String
    public let turns: [HistoricalTurn]
    public let rawDocumentBody: String
    public let extractedItems: [ExtractedMemoryItem]
    public let redaction: RedactionResult

    public var isConversational: Bool {
        !turns.isEmpty
    }

    public init(
        artifact: DiscoveredMemoryArtifact,
        title: String,
        createdAt: Date,
        updatedAt: Date,
        workingDirectory: String = "",
        turns: [HistoricalTurn] = [],
        rawDocumentBody: String = "",
        extractedItems: [ExtractedMemoryItem] = [],
        redaction: RedactionResult = RedactionResult(redactedText: "", totalRedactions: 0, findings: [])
    ) {
        self.artifact = artifact
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.workingDirectory = workingDirectory
        self.turns = turns
        self.rawDocumentBody = rawDocumentBody
        self.extractedItems = extractedItems
        self.redaction = redaction
    }
}

public struct ImportedArtifactReceipt: Codable, Equatable, Sendable {
    public let artifactID: String
    public let source: LegacyAISource
    public let sourcePath: String
    public let importedAt: Date
    public let writtenVaultPaths: [String]
    public let redactedItemCount: Int

    public init(
        artifactID: String,
        source: LegacyAISource,
        sourcePath: String,
        importedAt: Date = Date(),
        writtenVaultPaths: [String],
        redactedItemCount: Int
    ) {
        self.artifactID = artifactID
        self.source = source
        self.sourcePath = sourcePath
        self.importedAt = importedAt
        self.writtenVaultPaths = writtenVaultPaths
        self.redactedItemCount = redactedItemCount
    }
}

public struct HistoricalImportSummary: Equatable, Sendable {
    public var importedCount: Int
    public var skippedAlreadyImportedCount: Int
    public var failedCount: Int
    public var topicsWritten: Int
    public var sessionsWritten: Int
    public var logbookEntriesWritten: Int
    public var totalSensitiveItemsRedacted: Int
    public var importedChatSessions: [ChatSession]
    public var errors: [String]

    public init(
        importedCount: Int = 0,
        skippedAlreadyImportedCount: Int = 0,
        failedCount: Int = 0,
        topicsWritten: Int = 0,
        sessionsWritten: Int = 0,
        logbookEntriesWritten: Int = 0,
        totalSensitiveItemsRedacted: Int = 0,
        importedChatSessions: [ChatSession] = [],
        errors: [String] = []
    ) {
        self.importedCount = importedCount
        self.skippedAlreadyImportedCount = skippedAlreadyImportedCount
        self.failedCount = failedCount
        self.topicsWritten = topicsWritten
        self.sessionsWritten = sessionsWritten
        self.logbookEntriesWritten = logbookEntriesWritten
        self.totalSensitiveItemsRedacted = totalSensitiveItemsRedacted
        self.importedChatSessions = importedChatSessions
        self.errors = errors
    }
}
