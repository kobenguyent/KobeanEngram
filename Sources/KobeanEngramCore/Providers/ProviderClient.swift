import Foundation

public struct ProviderTurnRequest: Sendable {
    public var provider: AIProviderConfig
    public var apiKey: String?
    public var systemPrompt: String
    public var history: [ChatMessage]
    public var userPrompt: String
    public var workingDirectory: String
    /// Optional chat session ID used to bind persistent CLI worker processes (e.g. Antigravity CLI).
    /// Leave `nil` for ephemeral background tasks such as distillation or connection tests.
    public var sessionID: UUID?
    /// Optional provider-native conversation ID (e.g. Antigravity CLI `--conversation <id>`).
    public var externalConversationID: String?
    /// Optional compact continuation prompt used when continuing an existing provider-native conversation.
    /// If resuming fails (e.g. deleted conversation), the client falls back to the full bootstrap prompt.
    public var continuationUserPrompt: String?

    public init(
        provider: AIProviderConfig,
        apiKey: String?,
        systemPrompt: String,
        history: [ChatMessage],
        userPrompt: String,
        workingDirectory: String = "",
        sessionID: UUID? = nil,
        externalConversationID: String? = nil,
        continuationUserPrompt: String? = nil
    ) {
        self.provider = provider
        self.apiKey = apiKey
        self.systemPrompt = systemPrompt
        self.history = history
        self.userPrompt = userPrompt
        self.workingDirectory = workingDirectory
        self.sessionID = sessionID
        self.externalConversationID = externalConversationID
        self.continuationUserPrompt = continuationUserPrompt
    }
}

public enum ProviderClientError: LocalizedError, Sendable {
    case missingAPIKey(String)
    case invalidBaseURL(String)
    case missingExecutable(String)
    case httpError(Int, String)
    case processError(Int32, String)
    case invalidResponse(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey(let name):
            return "\(name) requires an API key. Add it in Providers → Authenticate."
        case .invalidBaseURL(let url):
            return "Invalid provider base URL: \(url)"
        case .missingExecutable(let name):
            return "Local CLI executable not found for \(name)."
        case .httpError(let code, let body):
            let clipped = body.count > 280 ? String(body.prefix(280)) + "…" : body
            return "Provider HTTP \(code): \(clipped)"
        case .processError(let code, let stderr):
            let clipped = stderr.count > 280 ? String(stderr.prefix(280)) + "…" : stderr
            return "CLI exited with code \(code): \(clipped)"
        case .invalidResponse(let detail):
            return "Unexpected provider response: \(detail)"
        case .cancelled:
            return "Generation cancelled."
        }
    }
}

/// Routes chat requests to any supported API or Local CLI provider, yielding streamed text deltas.
public final class UnifiedProviderRouter: @unchecked Sendable {
    private let openAIClient = OpenAICompatibleClient()
    private let anthropicClient = AnthropicClient()
    private let geminiClient = GeminiAPIClient()
    private let ollamaClient = OllamaClient()
    public let cliClient: LocalCLIProviderClient

    public init(cliClient: LocalCLIProviderClient = LocalCLIProviderClient()) {
        self.cliClient = cliClient
    }

    deinit {
        cliClient.shutdownAllSync()
    }

    public func closeSession(_ sessionID: UUID) async {
        await cliClient.closeSession(sessionID)
    }

    public func shutdownAll() async {
        await cliClient.shutdownAll()
    }

    public func shutdownAllSync() {
        cliClient.shutdownAllSync()
    }

    public func updateAntigravityPoolLimits(idleTimeoutMinutes: Int, maxIdleWorkers: Int) async {
        await cliClient.updateAntigravityPoolLimits(
            idleTimeoutSeconds: TimeInterval(max(1, idleTimeoutMinutes) * 60),
            maxIdleWorkers: max(1, maxIdleWorkers)
        )
    }

    public func streamTurn(
        _ request: ProviderTurnRequest,
        onStatus: (@Sendable (String) -> Void)? = nil,
        onConversationID: (@Sendable (String) -> Void)? = nil,
        onDelta: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        switch request.provider.kind {
        case .openAI, .openRouter, .customOpenAI:
            return try await openAIClient.stream(request: request, onDelta: onDelta)
        case .anthropic:
            return try await anthropicClient.stream(request: request, onDelta: onDelta)
        case .geminiAPI:
            return try await geminiClient.stream(request: request, onDelta: onDelta)
        case .ollama:
            return try await ollamaClient.stream(request: request, onDelta: onDelta)
        case .claudeCLI, .geminiCLI, .antigravityCLI, .codexCLI, .copilotCLI, .openCodeCLI, .customCLI:
            return try await cliClient.stream(
                request: request,
                onStatus: onStatus,
                onDelta: onDelta,
                onConversationID: onConversationID
            )
        }
    }

    public func testConnection(
        provider: AIProviderConfig,
        apiKey: String?
    ) async throws -> String {
        switch provider.kind {
        case .ollama:
            let models = try await OllamaClient.fetchInstalledModels(baseURL: provider.baseURL)
            return "Connected to Ollama (\(models.count) local model\(models.count == 1 ? "" : "s"))."
        case .claudeCLI, .geminiCLI, .antigravityCLI, .codexCLI, .copilotCLI, .openCodeCLI, .customCLI:
            let exe = LocalProviderDetector.findExecutable(
                named: provider.kind.defaultExecutableName ?? "",
                explicitPath: provider.executablePath
            )
            guard let exe else {
                throw ProviderClientError.missingExecutable(provider.name)
            }
            return "Local CLI ready at \(exe)."
        default:
            let req = ProviderTurnRequest(
                provider: provider,
                apiKey: apiKey,
                systemPrompt: "You are a connectivity test. Reply with exactly: OK",
                history: [],
                userPrompt: "Ping"
            )
            let reply = try await streamTurn(req) { _ in }
            let clean = reply.trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.isEmpty ? "Connected (empty response)." : "Connected — replied: \(String(clean.prefix(60)))"
        }
    }
}
