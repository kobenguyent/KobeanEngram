import Foundation

public enum ProviderKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case openAI = "openai"
    case anthropic = "anthropic"
    case geminiAPI = "gemini_api"
    case ollama = "ollama"
    case openRouter = "openrouter"
    case customOpenAI = "custom_openai"
    case claudeCLI = "claude_cli"
    case geminiCLI = "gemini_cli"
    case antigravityCLI = "antigravity_cli"
    case codexCLI = "codex_cli"
    case copilotCLI = "copilot_cli"
    case openCodeCLI = "opencode_cli"
    case customCLI = "custom_cli"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .openAI: return "OpenAI API"
        case .anthropic: return "Anthropic Claude API"
        case .geminiAPI: return "Google Gemini API"
        case .ollama: return "Ollama (Local)"
        case .openRouter: return "OpenRouter"
        case .customOpenAI: return "Custom OpenAI-Compatible"
        case .claudeCLI: return "Claude Code CLI"
        case .geminiCLI: return "Gemini CLI"
        case .antigravityCLI: return "Antigravity CLI"
        case .codexCLI: return "Codex CLI"
        case .copilotCLI: return "GitHub Copilot CLI"
        case .openCodeCLI: return "OpenCode CLI"
        case .customCLI: return "Custom Local CLI"
        }
    }

    public var shortBadge: String {
        switch self {
        case .openAI: return "OpenAI"
        case .anthropic: return "Claude"
        case .geminiAPI: return "Gemini"
        case .ollama: return "Ollama"
        case .openRouter: return "OpenRouter"
        case .customOpenAI: return "Custom API"
        case .claudeCLI: return "Claude CLI"
        case .geminiCLI: return "Gemini CLI"
        case .antigravityCLI: return "Antigravity"
        case .codexCLI: return "Codex CLI"
        case .copilotCLI: return "Copilot CLI"
        case .openCodeCLI: return "OpenCode"
        case .customCLI: return "CLI"
        }
    }

    public var isCLI: Bool {
        switch self {
        case .claudeCLI, .geminiCLI, .antigravityCLI, .codexCLI, .copilotCLI, .openCodeCLI, .customCLI:
            return true
        default:
            return false
        }
    }

    public var requiresAPIKey: Bool {
        switch self {
        case .openAI, .anthropic, .geminiAPI, .openRouter:
            return true
        case .customOpenAI:
            return false
        case .ollama, .claudeCLI, .geminiCLI, .antigravityCLI, .codexCLI, .copilotCLI, .openCodeCLI, .customCLI:
            return false
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .openAI: return "https://api.openai.com/v1"
        case .anthropic: return "https://api.anthropic.com/v1"
        case .geminiAPI: return "https://generativelanguage.googleapis.com/v1beta"
        case .ollama: return "http://127.0.0.1:11434"
        case .openRouter: return "https://openrouter.ai/api/v1"
        case .customOpenAI: return "http://127.0.0.1:1234/v1"
        default: return ""
        }
    }

    public var defaultModels: [String] {
        switch self {
        case .openAI:
            return ["gpt-4.1", "gpt-4.1-mini", "gpt-4o", "o3-mini"]
        case .anthropic:
            return ["claude-sonnet-4-5", "claude-opus-4-1", "claude-3-7-sonnet-latest", "claude-3-5-haiku-latest"]
        case .geminiAPI:
            return ["gemini-2.5-pro", "gemini-2.5-flash", "gemini-2.0-flash"]
        case .ollama:
            return ["gemma4:latest", "qwen3-coder:latest", "llama3.2:latest"]
        case .openRouter:
            return ["anthropic/claude-sonnet-4", "openai/gpt-4.1", "google/gemini-2.5-pro"]
        case .customOpenAI:
            return ["default"]
        case .claudeCLI:
            return ["default", "sonnet", "opus"]
        case .geminiCLI:
            return ["default", "gemini-2.5-pro", "gemini-2.5-flash"]
        case .antigravityCLI:
            return ["default", "gemini-4-neon-high", "gemini-4-neon-xhigh", "gemini-4-carbon-medium", "claude-opus-5-5-high", "claude-sonnet-5-5-medium"]
        case .codexCLI:
            return ["default", "gpt-5.3-codex", "gpt-5.2-codex", "o4-mini", "gpt-4.1"]
        case .copilotCLI:
            return ["default", "claude-sonnet-4.6", "claude-opus-4.6", "gpt-5.3-codex", "gpt-5.2", "gemini-3-pro-preview", "gpt-4.1"]
        case .openCodeCLI:
            return ["default"]
        case .customCLI:
            return ["default"]
        }
    }

    public var defaultExecutableName: String? {
        switch self {
        case .claudeCLI: return "claude"
        case .geminiCLI: return "gemini"
        case .antigravityCLI: return "agy"
        case .codexCLI: return "codex"
        case .copilotCLI: return "copilot"
        case .openCodeCLI: return "opencode"
        case .customCLI: return ""
        default: return nil
        }
    }

    public var environmentVariableNames: [String] {
        switch self {
        case .openAI: return ["OPENAI_API_KEY"]
        case .anthropic: return ["ANTHROPIC_API_KEY"]
        case .geminiAPI: return ["GEMINI_API_KEY", "GOOGLE_API_KEY"]
        case .openRouter: return ["OPENROUTER_API_KEY"]
        case .customOpenAI: return ["CUSTOM_OPENAI_API_KEY"]
        default: return []
        }
    }

    public var authTerminalCommand: String? {
        switch self {
        case .claudeCLI: return "claude"
        case .geminiCLI: return "gemini"
        case .antigravityCLI: return "agy login"
        case .codexCLI: return "codex login"
        case .copilotCLI: return "copilot"
        case .openCodeCLI: return "opencode auth"
        default: return nil
        }
    }

    public var iconSystemName: String {
        switch self {
        case .openAI: return "sparkles"
        case .anthropic: return "brain.head.profile"
        case .geminiAPI: return "wand.and.stars"
        case .ollama: return "desktopcomputer"
        case .openRouter: return "point.3.connected.trianglepath.dotted"
        case .customOpenAI: return "server.rack"
        case .antigravityCLI: return "sparkles"
        case .claudeCLI, .geminiCLI, .codexCLI, .copilotCLI, .openCodeCLI, .customCLI:
            return "terminal"
        }
    }
}

public enum ProviderAuthState: String, Codable, Sendable, Equatable {
    case ready
    case needsAuth
    case unavailable
    case checking

    public var label: String {
        switch self {
        case .ready: return "Ready"
        case .needsAuth: return "Needs Auth"
        case .unavailable: return "Not Installed"
        case .checking: return "Checking…"
        }
    }
}

public struct AIProviderConfig: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var kind: ProviderKind
    public var baseURL: String
    public var model: String
    public var availableModels: [String]
    public var executablePath: String
    /// Used by `.customCLI`; supports `{prompt}` and `{model}` placeholders, or pipes prompt via stdin if omitted.
    public var customCLIArguments: String
    public var isEnabled: Bool
    public var systemPromptOverride: String
    /// Fine-grained CLI harness execution flags & API generation parameters.
    public var harness: ProviderHarnessOptions

    public init(
        id: String = UUID().uuidString,
        name: String,
        kind: ProviderKind,
        baseURL: String? = nil,
        model: String? = nil,
        availableModels: [String]? = nil,
        executablePath: String = "",
        customCLIArguments: String = "",
        isEnabled: Bool = true,
        systemPromptOverride: String = "",
        harness: ProviderHarnessOptions = ProviderHarnessOptions()
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.baseURL = baseURL ?? kind.defaultBaseURL
        let models = availableModels ?? kind.defaultModels
        self.availableModels = models
        self.model = model ?? models.first ?? "default"
        self.executablePath = executablePath
        self.customCLIArguments = customCLIArguments
        self.isEnabled = isEnabled
        self.systemPromptOverride = systemPromptOverride
        self.harness = harness
    }

    enum CodingKeys: String, CodingKey {
        case id, name, kind, baseURL, model, availableModels
        case executablePath, customCLIArguments, isEnabled, systemPromptOverride
        case harness
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedKind = try c.decode(ProviderKind.self, forKey: .kind)
        self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? decodedKind.displayName
        self.kind = decodedKind
        self.baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? decodedKind.defaultBaseURL
        let models = try c.decodeIfPresent([String].self, forKey: .availableModels) ?? decodedKind.defaultModels
        self.availableModels = models
        self.model = try c.decodeIfPresent(String.self, forKey: .model) ?? models.first ?? "default"
        self.executablePath = try c.decodeIfPresent(String.self, forKey: .executablePath) ?? ""
        self.customCLIArguments = try c.decodeIfPresent(String.self, forKey: .customCLIArguments) ?? ""
        self.isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.systemPromptOverride = try c.decodeIfPresent(String.self, forKey: .systemPromptOverride) ?? ""
        self.harness = try c.decodeIfPresent(ProviderHarnessOptions.self, forKey: .harness) ?? ProviderHarnessOptions()
    }

    /// Returns a copy with optional session or preset overrides applied cleanly without mutating the base provider.
    public func applying(
        preset: HarnessPreset? = nil,
        modelOverride: String? = nil,
        executionModeOverride: HarnessExecutionMode? = nil,
        reasoningEffortOverride: ReasoningEffort? = nil
    ) -> AIProviderConfig {
        var copy = self
        if let preset, preset.providerID == self.id {
            let trimmedPresetModel = preset.model.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedPresetModel.isEmpty {
                copy.model = trimmedPresetModel
            }
            copy.harness = preset.harness
            let trimmedPrompt = preset.systemPromptOverride.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedPrompt.isEmpty {
                copy.systemPromptOverride = trimmedPrompt
            }
        }
        if let modelOverride {
            let trimmed = modelOverride.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                copy.model = trimmed
            }
        }
        if let executionModeOverride {
            copy.harness.executionMode = executionModeOverride
        }
        if let reasoningEffortOverride {
            copy.harness.reasoningEffort = reasoningEffortOverride
        }
        return copy
    }

    public static func defaultProviders() -> [AIProviderConfig] {
        [
            AIProviderConfig(id: "provider-ollama", name: "Ollama Local", kind: .ollama),
            AIProviderConfig(id: "provider-openai", name: "OpenAI", kind: .openAI),
            AIProviderConfig(id: "provider-anthropic", name: "Anthropic Claude", kind: .anthropic),
            AIProviderConfig(id: "provider-gemini-api", name: "Google Gemini API", kind: .geminiAPI),
            AIProviderConfig(id: "provider-openrouter", name: "OpenRouter", kind: .openRouter),
            AIProviderConfig(id: "provider-antigravity-cli", name: "Antigravity CLI", kind: .antigravityCLI),
            AIProviderConfig(id: "provider-gemini-cli", name: "Gemini CLI", kind: .geminiCLI),
            AIProviderConfig(id: "provider-claude-cli", name: "Claude Code CLI", kind: .claudeCLI),
            AIProviderConfig(id: "provider-codex-cli", name: "Codex CLI", kind: .codexCLI),
            AIProviderConfig(id: "provider-copilot-cli", name: "GitHub Copilot CLI", kind: .copilotCLI),
            AIProviderConfig(id: "provider-opencode-cli", name: "OpenCode CLI", kind: .openCodeCLI)
        ]
    }
}

public enum ChatRole: String, Codable, Sendable {
    case system
    case user
    case assistant
}

public struct ChatMessage: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var role: ChatRole
    public var content: String
    public var timestamp: Date
    public var providerID: String?
    public var providerName: String?
    public var modelName: String?
    public var recalledMemoryPaths: [String]
    public var recalledSummary: [RecallHitSnapshot]
    public var loggedToPath: String?
    public var redactedItemCount: Int
    public var redactionSummary: String?

    public init(
        id: UUID = UUID(),
        role: ChatRole,
        content: String,
        timestamp: Date = Date(),
        providerID: String? = nil,
        providerName: String? = nil,
        modelName: String? = nil,
        recalledMemoryPaths: [String] = [],
        recalledSummary: [RecallHitSnapshot] = [],
        loggedToPath: String? = nil,
        redactedItemCount: Int = 0,
        redactionSummary: String? = nil
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.timestamp = timestamp
        self.providerID = providerID
        self.providerName = providerName
        self.modelName = modelName
        self.recalledMemoryPaths = recalledMemoryPaths
        self.recalledSummary = recalledSummary
        self.loggedToPath = loggedToPath
        self.redactedItemCount = redactedItemCount
        self.redactionSummary = redactionSummary
    }

    enum CodingKeys: String, CodingKey {
        case id, role, content, timestamp, providerID, providerName, modelName
        case recalledMemoryPaths, recalledSummary, loggedToPath
        case redactedItemCount, redactionSummary
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.role = try c.decode(ChatRole.self, forKey: .role)
        self.content = try c.decode(String.self, forKey: .content)
        self.timestamp = try c.decode(Date.self, forKey: .timestamp)
        self.providerID = try c.decodeIfPresent(String.self, forKey: .providerID)
        self.providerName = try c.decodeIfPresent(String.self, forKey: .providerName)
        self.modelName = try c.decodeIfPresent(String.self, forKey: .modelName)
        self.recalledMemoryPaths = try c.decodeIfPresent([String].self, forKey: .recalledMemoryPaths) ?? []
        self.recalledSummary = try c.decodeIfPresent([RecallHitSnapshot].self, forKey: .recalledSummary) ?? []
        self.loggedToPath = try c.decodeIfPresent(String.self, forKey: .loggedToPath)
        self.redactedItemCount = try c.decodeIfPresent(Int.self, forKey: .redactedItemCount) ?? 0
        self.redactionSummary = try c.decodeIfPresent(String.self, forKey: .redactionSummary)
    }
}

public struct RecallHitSnapshot: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var relativePath: String
    public var tier: MemoryTier
    public var combinedScore: Double
    public var bm25Score: Double
    public var recencyScore: Double
    public var viaAssociation: Bool
    public var excerpt: String

    public init(
        id: String = UUID().uuidString,
        title: String,
        relativePath: String,
        tier: MemoryTier,
        combinedScore: Double,
        bm25Score: Double,
        recencyScore: Double,
        viaAssociation: Bool = false,
        excerpt: String
    ) {
        self.id = id
        self.title = title
        self.relativePath = relativePath
        self.tier = tier
        self.combinedScore = combinedScore
        self.bm25Score = bm25Score
        self.recencyScore = recencyScore
        self.viaAssociation = viaAssociation
        self.excerpt = excerpt
    }
}

public struct ChatSession: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var createdAt: Date
    public var updatedAt: Date
    public var workingDirectory: String
    public var projectTag: String
    public var activeProviderID: String
    public var messages: [ChatMessage]
    public var transcriptRelativePath: String?
    /// Persisted Antigravity CLI conversation ID (`--conversation <id>`) so sessions keep agent context across turns and app restarts.
    public var antigravityConversationID: String?
    /// ID of the most recent assistant message produced by Antigravity CLI in this session, used to detect intervening turns from other providers.
    public var antigravityLastSyncedMessageID: UUID?
    /// Optional per-session LLM model override (keeps multiple sessions on different models on the same harness).
    public var activeModelOverride: String?
    /// Optional applied HarnessPreset ID for this session.
    public var activePresetID: String?
    /// Optional per-session execution mode override.
    public var sessionExecutionModeOverride: HarnessExecutionMode?
    /// Optional per-session reasoning effort override.
    public var sessionReasoningEffortOverride: ReasoningEffort?

    public init(
        id: UUID = UUID(),
        title: String = "New Session",
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        workingDirectory: String = "",
        projectTag: String = "",
        activeProviderID: String = "provider-ollama",
        messages: [ChatMessage] = [],
        transcriptRelativePath: String? = nil,
        antigravityConversationID: String? = nil,
        antigravityLastSyncedMessageID: UUID? = nil,
        activeModelOverride: String? = nil,
        activePresetID: String? = nil,
        sessionExecutionModeOverride: HarnessExecutionMode? = nil,
        sessionReasoningEffortOverride: ReasoningEffort? = nil
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.workingDirectory = workingDirectory
        self.projectTag = projectTag
        self.activeProviderID = activeProviderID
        self.messages = messages
        self.transcriptRelativePath = transcriptRelativePath
        self.antigravityConversationID = antigravityConversationID
        self.antigravityLastSyncedMessageID = antigravityLastSyncedMessageID
        self.activeModelOverride = activeModelOverride
        self.activePresetID = activePresetID
        self.sessionExecutionModeOverride = sessionExecutionModeOverride
        self.sessionReasoningEffortOverride = sessionReasoningEffortOverride
    }

    enum CodingKeys: String, CodingKey {
        case id, title, createdAt, updatedAt, workingDirectory, projectTag
        case activeProviderID, messages, transcriptRelativePath
        case antigravityConversationID, antigravityLastSyncedMessageID
        case activeModelOverride, activePresetID
        case sessionExecutionModeOverride, sessionReasoningEffortOverride
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.title = try c.decode(String.self, forKey: .title)
        self.createdAt = try c.decode(Date.self, forKey: .createdAt)
        self.updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        self.workingDirectory = try c.decode(String.self, forKey: .workingDirectory)
        self.projectTag = try c.decode(String.self, forKey: .projectTag)
        self.activeProviderID = try c.decode(String.self, forKey: .activeProviderID)
        self.messages = try c.decode([ChatMessage].self, forKey: .messages)
        self.transcriptRelativePath = try c.decodeIfPresent(String.self, forKey: .transcriptRelativePath)
        self.antigravityConversationID = try c.decodeIfPresent(String.self, forKey: .antigravityConversationID)
        self.antigravityLastSyncedMessageID = try c.decodeIfPresent(UUID.self, forKey: .antigravityLastSyncedMessageID)
        self.activeModelOverride = try c.decodeIfPresent(String.self, forKey: .activeModelOverride)
        self.activePresetID = try c.decodeIfPresent(String.self, forKey: .activePresetID)
        self.sessionExecutionModeOverride = try c.decodeIfPresent(HarnessExecutionMode.self, forKey: .sessionExecutionModeOverride)
        self.sessionReasoningEffortOverride = try c.decodeIfPresent(ReasoningEffort.self, forKey: .sessionReasoningEffortOverride)
    }
}
