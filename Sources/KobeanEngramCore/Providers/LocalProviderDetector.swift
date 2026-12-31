import Foundation

public struct LocalProviderProbeResult: Equatable, Sendable {
    public var providerID: String
    public var authState: ProviderAuthState
    public var resolvedExecutablePath: String?
    public var discoveredModels: [String]
    public var detail: String

    public init(
        providerID: String,
        authState: ProviderAuthState,
        resolvedExecutablePath: String? = nil,
        discoveredModels: [String] = [],
        detail: String
    ) {
        self.providerID = providerID
        self.authState = authState
        self.resolvedExecutablePath = resolvedExecutablePath
        self.discoveredModels = discoveredModels
        self.detail = detail
    }
}

/// Discovers locally installed AI CLI tools and local model servers (e.g. Ollama) on macOS,
/// including binaries installed via Homebrew, npm/nvm, pipx/uv, or `~/.local/bin` even when
/// launched from Finder/Spotlight where GUI apps receive a minimal `$PATH`.
public enum LocalProviderDetector {

    public static func standardSearchDirectories(
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> [String] {
        var dirs: [String] = [
            "/opt/homebrew/bin",
            "/opt/homebrew/sbin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "\(homeDirectory)/.local/bin",
            "\(homeDirectory)/.npm-global/bin",
            "\(homeDirectory)/.cargo/bin",
            "\(homeDirectory)/.volta/bin",
            "\(homeDirectory)/.asdf/shims",
            "\(homeDirectory)/.bun/bin"
        ]

        // Include active nvm node binary directories if present
        let nvmDir = "\(homeDirectory)/.nvm/versions/node"
        if let versions = try? FileManager.default.contentsOfDirectory(atPath: nvmDir) {
            for v in versions.sorted().reversed() {
                dirs.append("\(nvmDir)/\(v)/bin")
            }
        }

        if let envPath = ProcessInfo.processInfo.environment["PATH"] {
            for p in envPath.split(separator: ":").map(String.init) where !p.isEmpty {
                if !dirs.contains(p) {
                    dirs.append(p)
                }
            }
        }
        return dirs
    }

    public static func enhancedEnvironment(
        base: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: String] {
        var env = base
        let dirs = standardSearchDirectories()
        env["PATH"] = dirs.joined(separator: ":")
        if env["HOME"] == nil {
            env["HOME"] = FileManager.default.homeDirectoryForCurrentUser.path
        }
        return env
    }

    public static func findExecutable(
        named name: String,
        explicitPath: String = "",
        fileManager: FileManager = .default
    ) -> String? {
        let trimmedExplicit = explicitPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedExplicit.isEmpty {
            let expanded = NSString(string: trimmedExplicit).expandingTildeInPath
            if fileManager.isExecutableFile(atPath: expanded) {
                return expanded
            }
        }

        guard !name.isEmpty else { return nil }
        for dir in standardSearchDirectories() {
            let candidate = URL(fileURLWithPath: dir).appendingPathComponent(name).path
            if fileManager.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    /// Probes all configured providers concurrently to determine installation, auth readiness, and discovered models.
    public static func probeAll(
        providers: [AIProviderConfig],
        secretStore: KeychainSecretStore = .shared
    ) async -> [String: LocalProviderProbeResult] {
        await withTaskGroup(of: (String, LocalProviderProbeResult).self, returning: [String: LocalProviderProbeResult].self) { group in
            for provider in providers {
                group.addTask {
                    let result = await probe(provider: provider, secretStore: secretStore)
                    return (provider.id, result)
                }
            }
            var results: [String: LocalProviderProbeResult] = [:]
            for await (id, res) in group {
                results[id] = res
            }
            return results
        }
    }

    /// Actively fetches available models for any supported CLI or API harness (Ollama, Antigravity, OpenCode, Copilot, OpenAI/OpenRouter/Custom, Anthropic, Gemini API).
    public static func discoverModels(
        for provider: AIProviderConfig,
        secretStore: KeychainSecretStore = .shared
    ) async -> [String] {
        switch provider.kind {
        case .ollama:
            return (try? await OllamaClient.fetchInstalledModels(
                baseURL: provider.baseURL,
                customHeaders: provider.harness.customHeaders
            )) ?? []

        case .antigravityCLI:
            guard let exe = findExecutable(named: provider.kind.defaultExecutableName ?? "", explicitPath: provider.executablePath) else {
                return []
            }
            return await discoverAntigravityModels(executablePath: exe)

        case .openCodeCLI:
            guard let exe = findExecutable(named: provider.kind.defaultExecutableName ?? "", explicitPath: provider.executablePath) else {
                return []
            }
            return await discoverOpenCodeModels(executablePath: exe)

        case .copilotCLI:
            guard let exe = findExecutable(named: provider.kind.defaultExecutableName ?? "", explicitPath: provider.executablePath) else {
                return []
            }
            return await discoverCopilotModels(executablePath: exe)

        case .openAI, .openRouter, .customOpenAI:
            let key = secretStore.resolveAPIKey(for: provider).key
            if provider.kind.requiresAPIKey && (key == nil || key?.isEmpty == true) {
                return []
            }
            return (try? await OpenAICompatibleClient.fetchAvailableModels(
                baseURL: provider.baseURL,
                apiKey: key,
                customHeaders: provider.harness.customHeaders
            )) ?? []

        case .anthropic:
            guard let key = secretStore.resolveAPIKey(for: provider).key, !key.isEmpty else {
                return []
            }
            return (try? await AnthropicClient.fetchAvailableModels(
                baseURL: provider.baseURL,
                apiKey: key,
                customHeaders: provider.harness.customHeaders
            )) ?? []

        case .geminiAPI:
            guard let key = secretStore.resolveAPIKey(for: provider).key, !key.isEmpty else {
                return []
            }
            return (try? await GeminiAPIClient.fetchAvailableModels(
                baseURL: provider.baseURL,
                apiKey: key,
                customHeaders: provider.harness.customHeaders
            )) ?? []

        default:
            return []
        }
    }

    public static func probe(
        provider: AIProviderConfig,
        secretStore: KeychainSecretStore = .shared
    ) async -> LocalProviderProbeResult {
        switch provider.kind {
        case .ollama:
            do {
                let models = try await OllamaClient.fetchInstalledModels(
                    baseURL: provider.baseURL,
                    customHeaders: provider.harness.customHeaders
                )
                if models.isEmpty {
                    return LocalProviderProbeResult(
                        providerID: provider.id,
                        authState: .needsAuth,
                        discoveredModels: [],
                        detail: "Ollama is running, but no models are pulled yet (run `ollama pull gemma4`)."
                    )
                }
                return LocalProviderProbeResult(
                    providerID: provider.id,
                    authState: .ready,
                    discoveredModels: models,
                    detail: "Local Ollama running (\(models.count) model\(models.count == 1 ? "" : "s") available)"
                )
            } catch {
                let cliPath = findExecutable(named: "ollama")
                let detail = cliPath != nil
                    ? "Ollama installed at \(cliPath!), start with `ollama serve`"
                    : "Ollama not reachable at \(provider.baseURL)"
                return LocalProviderProbeResult(
                    providerID: provider.id,
                    authState: .unavailable,
                    resolvedExecutablePath: cliPath,
                    discoveredModels: [],
                    detail: detail
                )
            }

        case .openAI, .anthropic, .geminiAPI, .openRouter:
            let resolved = secretStore.resolveAPIKey(for: provider)
            if resolved.key != nil {
                return LocalProviderProbeResult(
                    providerID: provider.id,
                    authState: .ready,
                    detail: "Authenticated (\(resolved.source.rawValue))"
                )
            }
            return LocalProviderProbeResult(
                providerID: provider.id,
                authState: .needsAuth,
                detail: "Add API key in Keychain or set \(provider.kind.environmentVariableNames.first ?? "API_KEY")"
            )

        case .customOpenAI:
            let resolved = secretStore.resolveAPIKey(for: provider)
            let hasURL = !provider.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let discovered = hasURL
                ? ((try? await OpenAICompatibleClient.fetchAvailableModels(
                    baseURL: provider.baseURL,
                    apiKey: resolved.key,
                    customHeaders: provider.harness.customHeaders
                )) ?? [])
                : []
            let suffix = discovered.isEmpty ? "" : " · \(discovered.count) model\(discovered.count == 1 ? "" : "s")"
            return LocalProviderProbeResult(
                providerID: provider.id,
                authState: hasURL ? .ready : .needsAuth,
                discoveredModels: discovered,
                detail: hasURL
                    ? (resolved.key != nil ? "Endpoint ready (API key configured)\(suffix)" : "Endpoint ready (no key)\(suffix)")
                    : "Configure OpenAI-compatible base URL"
            )

        case .claudeCLI, .geminiCLI, .antigravityCLI, .codexCLI, .copilotCLI, .openCodeCLI, .customCLI:
            let exeName = provider.kind.defaultExecutableName ?? ""
            guard let found = findExecutable(named: exeName, explicitPath: provider.executablePath) else {
                return LocalProviderProbeResult(
                    providerID: provider.id,
                    authState: .unavailable,
                    detail: exeName.isEmpty
                        ? "Set executable path for custom CLI"
                        : "CLI `\(exeName)` not found in PATH"
                )
            }
            let authHint = detectLocalCLIAuthHint(kind: provider.kind)
            var discoveredModels: [String] = []
            switch provider.kind {
            case .antigravityCLI:
                discoveredModels = await discoverAntigravityModels(executablePath: found)
            case .openCodeCLI:
                discoveredModels = await discoverOpenCodeModels(executablePath: found)
            case .copilotCLI:
                discoveredModels = await discoverCopilotModels(executablePath: found)
            default:
                break
            }
            return LocalProviderProbeResult(
                providerID: provider.id,
                authState: .ready,
                resolvedExecutablePath: found,
                discoveredModels: discoveredModels,
                detail: "Detected at \(found)\(authHint)"
            )
        }
    }

    // MARK: - CLI Model Discovery Parsers

    public static func parseAntigravityModelsOutput(_ text: String) -> [String] {
        var models = ["default"]
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  !trimmed.lowercased().hasPrefix("fetching"),
                  let firstCol = trimmed.split(separator: "\t").first else { continue }
            let id = String(firstCol).trimmingCharacters(in: .whitespaces)
            if !id.isEmpty && !models.contains(id) {
                models.append(id)
            }
        }
        return models.count > 1 ? models : []
    }

    public static func parseOpenCodeModelsOutput(_ text: String) -> [String] {
        var models = ["default"]
        for line in text.components(separatedBy: .newlines) {
            let trimmed = LocalCLIProviderClient.stripANSIEscapes(line)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  !trimmed.contains(" "),
                  trimmed.contains("/") else { continue }
            if !models.contains(trimmed) {
                models.append(trimmed)
            }
        }
        return models.count > 1 ? models : []
    }

    public static func parseCopilotHelpModels(_ helpText: String) -> [String] {
        let lines = helpText.components(separatedBy: .newlines)
        guard let startIdx = lines.firstIndex(where: { $0.contains("--model") }) else {
            return []
        }
        var block = ""
        for idx in startIdx..<min(lines.count, startIdx + 20) {
            let line = lines[idx]
            if idx > startIdx && line.trimmingCharacters(in: .whitespaces).hasPrefix("--") {
                break
            }
            block += " " + line
            if line.contains(")") {
                break
            }
        }
        guard let choicesRange = block.range(of: "choices:") else {
            return []
        }
        let tail = String(block[choicesRange.upperBound...])
        let endIdx = tail.firstIndex(of: ")") ?? tail.endIndex
        let slice = String(tail[..<endIdx])

        let regex = try? NSRegularExpression(pattern: #""([^"]+)""#)
        let nsRange = NSRange(slice.startIndex..<slice.endIndex, in: slice)
        let matches = regex?.matches(in: slice, range: nsRange) ?? []

        var models = ["default"]
        for match in matches {
            guard match.numberOfRanges > 1,
                  let range = Range(match.range(at: 1), in: slice) else { continue }
            let id = String(slice[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !id.isEmpty && !models.contains(id) {
                models.append(id)
            }
        }
        return models.count > 1 ? models : []
    }

    private static func runQuickCLICapture(executablePath: String, arguments: [String]) async -> String? {
        await Task.detached(priority: .utility) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: executablePath)
            proc.arguments = arguments
            var env = enhancedEnvironment()
            env["NO_COLOR"] = "1"
            proc.environment = env
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = FileHandle.nullDevice
            proc.standardInput = FileHandle.nullDevice
            do {
                try proc.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                guard proc.terminationStatus == 0 else { return nil }
                return String(data: data, encoding: .utf8)
            } catch {
                return nil
            }
        }.value
    }

    private static func discoverAntigravityModels(executablePath: String) async -> [String] {
        guard let text = await runQuickCLICapture(executablePath: executablePath, arguments: ["models"]) else {
            return []
        }
        return parseAntigravityModelsOutput(text)
    }

    private static func discoverOpenCodeModels(executablePath: String) async -> [String] {
        guard let text = await runQuickCLICapture(executablePath: executablePath, arguments: ["models"]) else {
            return []
        }
        return parseOpenCodeModelsOutput(text)
    }

    private static func discoverCopilotModels(executablePath: String) async -> [String] {
        guard let text = await runQuickCLICapture(executablePath: executablePath, arguments: ["--help"]) else {
            return []
        }
        return parseCopilotHelpModels(text)
    }

    private static func detectLocalCLIAuthHint(kind: ProviderKind) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let fm = FileManager.default
        switch kind {
        case .geminiCLI:
            return fm.fileExists(atPath: "\(home)/.gemini") ? " (profile found)" : ""
        case .antigravityCLI:
            return fm.fileExists(atPath: "\(home)/.gemini/antigravity-cli") ? " (profile found)" : ""
        case .claudeCLI:
            return fm.fileExists(atPath: "\(home)/.claude") ? " (profile found)" : ""
        case .codexCLI:
            return fm.fileExists(atPath: "\(home)/.codex") ? " (profile found)" : ""
        case .copilotCLI:
            return fm.fileExists(atPath: "\(home)/.copilot") ? " (profile found)" : ""
        case .openCodeCLI:
            return fm.fileExists(atPath: "\(home)/.config/opencode") ? " (profile found)" : ""
        default:
            return ""
        }
    }
}
