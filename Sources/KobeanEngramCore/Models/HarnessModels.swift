import Foundation

/// Unified execution / approval posture mapped onto each CLI agent harness's native flags.
public enum HarnessExecutionMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case harnessDefault = "default"
    case plan = "plan"
    case acceptEdits = "accept_edits"
    case auto = "auto"
    case fullAccess = "full_access"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .harnessDefault: return "Harness Default"
        case .plan: return "Plan / Read-Only"
        case .acceptEdits: return "Accept Edits"
        case .auto: return "Auto"
        case .fullAccess: return "Full Access (YOLO)"
        }
    }

    public var shortBadge: String {
        switch self {
        case .harnessDefault: return "Default"
        case .plan: return "Plan"
        case .acceptEdits: return "Accept Edits"
        case .auto: return "Auto"
        case .fullAccess: return "Full Access"
        }
    }

    public var summary: String {
        switch self {
        case .harnessDefault: return "Use the CLI harness's own default approval configuration."
        case .plan: return "Read-only analysis and planning without mutating workspace files."
        case .acceptEdits: return "Auto-approve file edits while prompting or gating shell commands."
        case .auto: return "Autonomous agent execution within workspace permissions."
        case .fullAccess: return "Auto-approve all tool calls and permissions without prompts."
        }
    }

    public var iconSystemName: String {
        switch self {
        case .harnessDefault: return "slider.horizontal.3"
        case .plan: return "eye"
        case .acceptEdits: return "pencil.and.outline"
        case .auto: return "bolt.fill"
        case .fullAccess: return "flame.fill"
        }
    }

    public static func parse(_ raw: String) -> HarnessExecutionMode? {
        let normalized = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: " ", with: "_")
        switch normalized {
        case "default", "harness_default", "reset", "none":
            return .harnessDefault
        case "plan", "readonly", "read_only":
            return .plan
        case "accept_edits", "acceptedits", "auto_edit", "autoedit", "edits":
            return .acceptEdits
        case "auto", "autopilot", "full_auto":
            return .auto
        case "full", "full_access", "yolo", "bypass", "danger":
            return .fullAccess
        default:
            return nil
        }
    }
}

/// Reasoning / thinking effort mapped onto CLIs (`--effort`, `--variant`, `-c model_reasoning_effort=...`)
/// and reasoning-capable API models (`reasoning_effort`).
public enum ReasoningEffort: String, Codable, CaseIterable, Identifiable, Sendable {
    case harnessDefault = "default"
    case none = "none"
    case low = "low"
    case medium = "medium"
    case high = "high"
    case xhigh = "xhigh"
    case max = "max"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .harnessDefault: return "Harness Default"
        case .none: return "None"
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        case .xhigh: return "XHigh"
        case .max: return "Max"
        }
    }

    public var shortBadge: String {
        switch self {
        case .harnessDefault: return "Default"
        case .none: return "None"
        case .low: return "Low"
        case .medium: return "Med"
        case .high: return "High"
        case .xhigh: return "XHigh"
        case .max: return "Max"
        }
    }

    public static func parse(_ raw: String) -> ReasoningEffort? {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "default", "reset": return .harnessDefault
        case "none", "off", "minimal": return ReasoningEffort.none
        case "low": return .low
        case "med", "medium": return .medium
        case "high": return .high
        case "xhigh", "extra-high", "extra_high": return .xhigh
        case "max": return .max
        default: return nil
        }
    }
}

/// Fine-grained runtime & execution adjustments for a CLI agent harness or API LLM provider.
/// Defaults preserve KobeanEngram's out-of-the-box behavior verbatim.
public struct ProviderHarnessOptions: Codable, Equatable, Sendable {
    // CLI & Agent Harness Controls
    public var executionMode: HarnessExecutionMode
    public var reasoningEffort: ReasoningEffort
    public var agentName: String
    public var additionalDirectories: [String]
    public var extraCLIArguments: String
    public var environmentVariables: [String: String]
    public var disableSlashCommands: Bool
    public var usePersistentSession: Bool
    public var sandboxEnabled: Bool
    public var skipWorkspaceTrust: Bool

    // Context & Generation Tuning (CLI + API)
    public var historyTurnLimit: Int?
    public var temperature: Double?
    public var maxTokens: Int?
    public var timeoutSeconds: Int?
    public var customHeaders: [String: String]

    public init(
        executionMode: HarnessExecutionMode = .harnessDefault,
        reasoningEffort: ReasoningEffort = .harnessDefault,
        agentName: String = "",
        additionalDirectories: [String] = [],
        extraCLIArguments: String = "",
        environmentVariables: [String: String] = [:],
        disableSlashCommands: Bool = true,
        usePersistentSession: Bool = true,
        sandboxEnabled: Bool = false,
        skipWorkspaceTrust: Bool = true,
        historyTurnLimit: Int? = nil,
        temperature: Double? = nil,
        maxTokens: Int? = nil,
        timeoutSeconds: Int? = nil,
        customHeaders: [String: String] = [:]
    ) {
        self.executionMode = executionMode
        self.reasoningEffort = reasoningEffort
        self.agentName = agentName
        self.additionalDirectories = additionalDirectories
        self.extraCLIArguments = extraCLIArguments
        self.environmentVariables = environmentVariables
        self.disableSlashCommands = disableSlashCommands
        self.usePersistentSession = usePersistentSession
        self.sandboxEnabled = sandboxEnabled
        self.skipWorkspaceTrust = skipWorkspaceTrust
        self.historyTurnLimit = historyTurnLimit
        self.temperature = temperature
        self.maxTokens = maxTokens
        self.timeoutSeconds = timeoutSeconds
        self.customHeaders = customHeaders
    }

    enum CodingKeys: String, CodingKey {
        case executionMode
        case reasoningEffort
        case agentName
        case additionalDirectories
        case extraCLIArguments
        case environmentVariables
        case disableSlashCommands
        case usePersistentSession
        case sandboxEnabled
        case skipWorkspaceTrust
        case historyTurnLimit
        case temperature
        case maxTokens
        case timeoutSeconds
        case customHeaders
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.executionMode = try c.decodeIfPresent(HarnessExecutionMode.self, forKey: .executionMode) ?? .harnessDefault
        self.reasoningEffort = try c.decodeIfPresent(ReasoningEffort.self, forKey: .reasoningEffort) ?? .harnessDefault
        self.agentName = try c.decodeIfPresent(String.self, forKey: .agentName) ?? ""
        self.additionalDirectories = try c.decodeIfPresent([String].self, forKey: .additionalDirectories) ?? []
        self.extraCLIArguments = try c.decodeIfPresent(String.self, forKey: .extraCLIArguments) ?? ""
        self.environmentVariables = try c.decodeIfPresent([String: String].self, forKey: .environmentVariables) ?? [:]
        self.disableSlashCommands = try c.decodeIfPresent(Bool.self, forKey: .disableSlashCommands) ?? true
        self.usePersistentSession = try c.decodeIfPresent(Bool.self, forKey: .usePersistentSession) ?? true
        self.sandboxEnabled = try c.decodeIfPresent(Bool.self, forKey: .sandboxEnabled) ?? false
        self.skipWorkspaceTrust = try c.decodeIfPresent(Bool.self, forKey: .skipWorkspaceTrust) ?? true
        self.historyTurnLimit = try c.decodeIfPresent(Int.self, forKey: .historyTurnLimit)
        self.temperature = try c.decodeIfPresent(Double.self, forKey: .temperature)
        self.maxTokens = try c.decodeIfPresent(Int.self, forKey: .maxTokens)
        self.timeoutSeconds = try c.decodeIfPresent(Int.self, forKey: .timeoutSeconds)
        self.customHeaders = try c.decodeIfPresent([String: String].self, forKey: .customHeaders) ?? [:]
    }

    public var hasCustomAdjustments: Bool {
        self != ProviderHarnessOptions()
    }

    /// Short human-readable summary pills describing active non-default adjustments.
    public func summaryBadges(for kind: ProviderKind) -> [String] {
        var badges: [String] = []
        if kind.supportsExecutionMode && executionMode != .harnessDefault {
            badges.append(executionMode.shortBadge)
        }
        if kind.supportsReasoningEffort && reasoningEffort != .harnessDefault {
            badges.append("Effort: \(reasoningEffort.shortBadge)")
        }
        if kind.supportsAgentProfile && !agentName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            badges.append("Agent: \(agentName.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        if kind == .antigravityCLI && !usePersistentSession {
            badges.append("One-Shot")
        }
        if kind == .geminiCLI && sandboxEnabled {
            badges.append("Sandbox")
        }
        if kind.supportsAPIGenerationParams, let temperature {
            badges.append(String(format: "Temp %.2g", temperature))
        }
        if kind.supportsAPIGenerationParams, let maxTokens, maxTokens > 0 {
            badges.append("Max \(maxTokens)")
        }
        if kind.isCLI && !extraCLIArguments.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            badges.append("+CLI Flags")
        }
        if kind.isCLI && !environmentVariables.isEmpty {
            badges.append("+\(environmentVariables.count) Env")
        }
        if kind.supportsAPIGenerationParams && !customHeaders.isEmpty {
            badges.append("+\(customHeaders.count) Header\(customHeaders.count == 1 ? "" : "s")")
        }
        return badges
    }

    /// Stable canonical signature for process pool reuse checks (e.g. Antigravity persistent workers).
    public var cliLaunchSignature: String {
        let sortedEnv = environmentVariables
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: "\u{1F}")
        let dirs = additionalDirectories
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\u{1F}")
        return [
            executionMode.rawValue,
            reasoningEffort.rawValue,
            agentName.trimmingCharacters(in: .whitespacesAndNewlines),
            dirs,
            extraCLIArguments.trimmingCharacters(in: .whitespacesAndNewlines),
            sortedEnv,
            disableSlashCommands ? "1" : "0",
            usePersistentSession ? "1" : "0",
            sandboxEnabled ? "1" : "0",
            skipWorkspaceTrust ? "1" : "0",
            timeoutSeconds.map(String.init) ?? ""
        ].joined(separator: "|")
    }

    /// Parses multi-line `KEY=VALUE` (or `Header: Value`) text into a dictionary.
    public static func parseKeyValueLines(_ text: String, separator: Character) -> [String: String] {
        var result: [String: String] = [:]
        for rawLine in text.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#"),
                  let sepIdx = trimmed.firstIndex(of: separator) else {
                continue
            }
            let key = String(trimmed[..<sepIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
            let value = String(trimmed[trimmed.index(after: sepIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty {
                result[key] = value
            }
        }
        return result
    }

    /// Formats a dictionary into sorted multi-line `KEY=VALUE` (or `Header: Value`) text.
    public static func formatKeyValueLines(_ dict: [String: String], separator: String) -> String {
        dict.sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
            .map { "\($0.key)\(separator)\($0.value)" }
            .joined(separator: "\n")
    }
}

/// Named reusable Harness + LLM configuration profile (switchable in 1 click from Chat or Settings).
public struct HarnessPreset: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var subtitle: String
    public var providerID: String
    public var model: String
    public var harness: ProviderHarnessOptions
    public var systemPromptOverride: String
    public var iconSystemName: String

    public init(
        id: String = UUID().uuidString,
        name: String,
        subtitle: String = "",
        providerID: String,
        model: String = "default",
        harness: ProviderHarnessOptions = ProviderHarnessOptions(),
        systemPromptOverride: String = "",
        iconSystemName: String = "bolt.circle.fill"
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.providerID = providerID
        self.model = model
        self.harness = harness
        self.systemPromptOverride = systemPromptOverride
        self.iconSystemName = iconSystemName
    }

    enum CodingKeys: String, CodingKey {
        case id, name, subtitle, providerID, model, harness, systemPromptOverride, iconSystemName
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.name = try c.decode(String.self, forKey: .name)
        self.subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        self.providerID = try c.decode(String.self, forKey: .providerID)
        self.model = try c.decodeIfPresent(String.self, forKey: .model) ?? "default"
        self.harness = try c.decodeIfPresent(ProviderHarnessOptions.self, forKey: .harness) ?? ProviderHarnessOptions()
        self.systemPromptOverride = try c.decodeIfPresent(String.self, forKey: .systemPromptOverride) ?? ""
        self.iconSystemName = try c.decodeIfPresent(String.self, forKey: .iconSystemName) ?? "bolt.circle.fill"
    }

    public static func defaultPresets() -> [HarnessPreset] {
        [
            HarnessPreset(
                id: "preset-coding-agent",
                name: "Deep Coding Agent",
                subtitle: "Antigravity CLI · Accept Edits · High reasoning effort",
                providerID: "provider-antigravity-cli",
                model: "gemini-4-neon-high",
                harness: ProviderHarnessOptions(
                    executionMode: .acceptEdits,
                    reasoningEffort: .high
                ),
                iconSystemName: "hammer.fill"
            ),
            HarnessPreset(
                id: "preset-plan-review",
                name: "Read-Only Plan & Review",
                subtitle: "Antigravity CLI · Plan mode · High reasoning effort",
                providerID: "provider-antigravity-cli",
                model: "gemini-4-neon-high",
                harness: ProviderHarnessOptions(
                    executionMode: .plan,
                    reasoningEffort: .high
                ),
                iconSystemName: "eye.fill"
            ),
            HarnessPreset(
                id: "preset-local-private",
                name: "Fast Local (Ollama)",
                subtitle: "Offline local LLM with crisp, deterministic temperature",
                providerID: "provider-ollama",
                model: "gemma4:latest",
                harness: ProviderHarnessOptions(
                    temperature: 0.3
                ),
                iconSystemName: "desktopcomputer"
            )
        ]
    }
}

/// App-wide harness & LLM routing defaults, persistent worker pool limits, presets, and external JSON config sync.
public struct HarnessRoutingConfiguration: Codable, Equatable, Sendable {
    /// Preferred provider/harness ID for new sessions. Empty = auto-pick first enabled & ready provider.
    public var defaultProviderID: String
    /// Optional model override for new sessions using `defaultProviderID`. Empty = use that provider's configured model.
    public var defaultModelOverride: String
    /// Optional dedicated provider/harness ID for `/distill` memory consolidation. Empty = use active session's provider.
    public var distillationProviderID: String
    /// Optional model override for `/distill`. Empty = use distillation provider's configured model.
    public var distillationModelOverride: String
    /// Idle timeout (minutes) before persistent Antigravity CLI workers are gracefully reaped.
    public var antigravityIdleTimeoutMinutes: Int
    /// Maximum warm idle Antigravity CLI workers kept alive across sessions.
    public var antigravityMaxIdleWorkers: Int
    /// Optional path to portable JSON configuration file (empty defaults to `~/.config/kobeanengram/config.json`).
    public var configFilePath: String
    /// Automatically sync non-secret harness/LLM settings with the external JSON config file.
    public var autoSyncExternalConfigFile: Bool
    /// Saved reusable Harness + LLM presets.
    public var presets: [HarnessPreset]

    public init(
        defaultProviderID: String = "",
        defaultModelOverride: String = "",
        distillationProviderID: String = "",
        distillationModelOverride: String = "",
        antigravityIdleTimeoutMinutes: Int = 15,
        antigravityMaxIdleWorkers: Int = 4,
        configFilePath: String = "",
        autoSyncExternalConfigFile: Bool = true,
        presets: [HarnessPreset] = HarnessPreset.defaultPresets()
    ) {
        self.defaultProviderID = defaultProviderID
        self.defaultModelOverride = defaultModelOverride
        self.distillationProviderID = distillationProviderID
        self.distillationModelOverride = distillationModelOverride
        self.antigravityIdleTimeoutMinutes = max(1, antigravityIdleTimeoutMinutes)
        self.antigravityMaxIdleWorkers = max(1, antigravityMaxIdleWorkers)
        self.configFilePath = configFilePath
        self.autoSyncExternalConfigFile = autoSyncExternalConfigFile
        self.presets = presets
    }

    enum CodingKeys: String, CodingKey {
        case defaultProviderID
        case defaultModelOverride
        case distillationProviderID
        case distillationModelOverride
        case antigravityIdleTimeoutMinutes
        case antigravityMaxIdleWorkers
        case configFilePath
        case autoSyncExternalConfigFile
        case presets
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.defaultProviderID = try c.decodeIfPresent(String.self, forKey: .defaultProviderID) ?? ""
        self.defaultModelOverride = try c.decodeIfPresent(String.self, forKey: .defaultModelOverride) ?? ""
        self.distillationProviderID = try c.decodeIfPresent(String.self, forKey: .distillationProviderID) ?? ""
        self.distillationModelOverride = try c.decodeIfPresent(String.self, forKey: .distillationModelOverride) ?? ""
        self.antigravityIdleTimeoutMinutes = max(1, try c.decodeIfPresent(Int.self, forKey: .antigravityIdleTimeoutMinutes) ?? 15)
        self.antigravityMaxIdleWorkers = max(1, try c.decodeIfPresent(Int.self, forKey: .antigravityMaxIdleWorkers) ?? 4)
        self.configFilePath = try c.decodeIfPresent(String.self, forKey: .configFilePath) ?? ""
        self.autoSyncExternalConfigFile = try c.decodeIfPresent(Bool.self, forKey: .autoSyncExternalConfigFile) ?? true
        self.presets = try c.decodeIfPresent([HarnessPreset].self, forKey: .presets) ?? HarnessPreset.defaultPresets()
    }

    public static func defaultConfigFilePath(
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> String {
        URL(fileURLWithPath: homeDirectory, isDirectory: true)
            .appendingPathComponent(".config", isDirectory: true)
            .appendingPathComponent("kobeanengram", isDirectory: true)
            .appendingPathComponent("config.json")
            .path
    }

    public var resolvedConfigFilePath: String {
        let trimmed = configFilePath.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return Self.defaultConfigFilePath()
        }
        return NSString(string: trimmed).expandingTildeInPath
    }
}

public extension ProviderKind {
    var supportsExecutionMode: Bool {
        switch self {
        case .antigravityCLI, .geminiCLI, .claudeCLI, .codexCLI, .copilotCLI:
            return true
        default:
            return false
        }
    }

    var supportsReasoningEffort: Bool {
        switch self {
        case .antigravityCLI, .claudeCLI, .codexCLI, .openCodeCLI, .openAI, .openRouter, .customOpenAI:
            return true
        default:
            return false
        }
    }

    var supportsAgentProfile: Bool {
        switch self {
        case .antigravityCLI, .copilotCLI, .openCodeCLI:
            return true
        default:
            return false
        }
    }

    var supportsAdditionalDirectories: Bool {
        switch self {
        case .antigravityCLI, .claudeCLI, .copilotCLI:
            return true
        default:
            return false
        }
    }

    var supportsPersistentSession: Bool {
        self == .antigravityCLI
    }

    var supportsAPIGenerationParams: Bool {
        !isCLI
    }

    var supportsModelDiscovery: Bool {
        switch self {
        case .ollama, .antigravityCLI, .openCodeCLI, .copilotCLI, .openAI, .openRouter, .customOpenAI, .anthropic, .geminiAPI:
            return true
        default:
            return false
        }
    }
}
