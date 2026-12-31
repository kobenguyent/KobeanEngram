import Foundation

/// Runs locally authenticated AI CLI providers (`gemini`, `claude`, `codex`, `copilot`, `opencode`, or custom CLI)
/// right from KobeanEngram, streaming stdout into the chat UI while injecting the recalled Markdown logbook context.
public struct LocalCLIProviderClient: Sendable {
    public let antigravityPool: AntigravitySessionPool

    public init(antigravityPool: AntigravitySessionPool = AntigravitySessionPool()) {
        self.antigravityPool = antigravityPool
    }

    public enum AntigravityStreamEvent: Equatable, Sendable {
        case conversationID(String)
        case status(String)
        case textDelta(String)
        case finalResponse(String)
        case turnError(String)
    }

    public struct AntigravityParsedLine: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case initEvent(conversationID: String?)
            case stepUpdate(conversationID: String?)
            case result(
                conversationID: String?,
                status: String,
                response: String?,
                error: String?,
                durationSeconds: Double?
            )
            case other
        }

        public let kind: Kind
        public let events: [AntigravityStreamEvent]

        public init(kind: Kind, events: [AntigravityStreamEvent]) {
            self.kind = kind
            self.events = events
        }
    }

    private struct AntigravityUserInputMessage: Encodable {
        struct MessageBody: Encodable {
            let content: String
        }
        let event = "user"
        let message: MessageBody
    }

    public struct CLIInvocation: Equatable, Sendable {
        public let executablePath: String
        public let arguments: [String]
        public let stdinPayload: String?
        public let extraEnvironment: [String: String]
        public let usesAntigravityStreamJSON: Bool

        public init(
            executablePath: String,
            arguments: [String],
            stdinPayload: String?,
            extraEnvironment: [String: String] = [:],
            usesAntigravityStreamJSON: Bool = false
        ) {
            self.executablePath = executablePath
            self.arguments = arguments
            self.stdinPayload = stdinPayload
            self.extraEnvironment = extraEnvironment
            self.usesAntigravityStreamJSON = usesAntigravityStreamJSON
        }
    }

    /// Composes the exact CLI arguments, optional stdin payload, and environment variables for each local CLI tool,
    /// honoring per-provider `ProviderHarnessOptions` (execution mode, reasoning effort, agent profile, extra dirs, flags & env).
    public static func buildInvocation(
        provider: AIProviderConfig,
        executablePath: String,
        combinedPrompt: String,
        userPrompt: String,
        conversationID: String? = nil
    ) -> CLIInvocation {
        let model = provider.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasExplicitModel = !model.isEmpty && model.lowercased() != "default"
        let trimmedCID = conversationID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let validCID = (trimmedCID?.isEmpty == false) ? trimmedCID : nil
        let harness = provider.harness
        let extraArgs = splitShellArgs(harness.extraCLIArguments.trimmingCharacters(in: .whitespacesAndNewlines))
        let extraEnv = harness.environmentVariables
        let trimmedAgent = harness.agentName.trimmingCharacters(in: .whitespacesAndNewlines)
        let addDirs = harness.additionalDirectories
            .map { NSString(string: $0.trimmingCharacters(in: .whitespacesAndNewlines)).expandingTildeInPath }
            .filter { !$0.isEmpty }

        switch provider.kind {
        case .geminiCLI:
            // Pass `--skip-trust` + `GEMINI_CLI_TRUST_WORKSPACE=true` by default so headless GUI launches never fail with exit code 55.
            // `gemini -p "<prompt>"` appends to stdin if provided; piping memory+history via stdin avoids argv limits.
            var args: [String] = []
            if harness.skipWorkspaceTrust {
                args.append("--skip-trust")
            }
            if harness.sandboxEnabled {
                args.append("--sandbox")
            }
            switch harness.executionMode {
            case .harnessDefault: break
            case .plan: args.append(contentsOf: ["--approval-mode", "plan"])
            case .acceptEdits, .auto: args.append(contentsOf: ["--approval-mode", "auto_edit"])
            case .fullAccess: args.append(contentsOf: ["--approval-mode", "yolo"])
            }
            args.append(contentsOf: ["-o", "text"])
            if hasExplicitModel {
                args.append(contentsOf: ["-m", model])
            }
            args.append(contentsOf: extraArgs)
            args.append(contentsOf: ["-p", userPrompt])

            var env = extraEnv
            if harness.skipWorkspaceTrust {
                env["GEMINI_CLI_TRUST_WORKSPACE"] = "true"
            }
            let stdinContext = combinedPrompt == userPrompt ? nil : combinedPrompt
            return CLIInvocation(
                executablePath: executablePath,
                arguments: args,
                stdinPayload: stdinContext,
                extraEnvironment: env
            )

        case .antigravityCLI:
            // Use `--output-format stream-json` so KobeanEngram streams live tool steps & token deltas in real time!
            var args: [String] = ["--output-format", "stream-json"]
            if harness.disableSlashCommands {
                args.append("--disable-slash-commands")
            }
            args.append(contentsOf: antigravityHarnessFlags(from: harness, includeTimeout: true))
            if hasExplicitModel {
                args.append(contentsOf: ["--model", model])
            }
            if let validCID {
                args.append(contentsOf: ["--conversation", validCID])
            }
            args.append(contentsOf: extraArgs)
            args.append(contentsOf: ["-p", combinedPrompt])
            return CLIInvocation(
                executablePath: executablePath,
                arguments: args,
                stdinPayload: nil,
                extraEnvironment: extraEnv,
                usesAntigravityStreamJSON: true
            )

        case .claudeCLI:
            var args: [String] = ["-p"]
            if hasExplicitModel {
                args.append(contentsOf: ["--model", model])
            }
            switch harness.executionMode {
            case .harnessDefault: break
            case .plan: args.append(contentsOf: ["--permission-mode", "plan"])
            case .acceptEdits: args.append(contentsOf: ["--permission-mode", "acceptEdits"])
            case .auto: args.append(contentsOf: ["--permission-mode", "dontAsk"])
            case .fullAccess: args.append(contentsOf: ["--permission-mode", "bypassPermissions"])
            }
            switch harness.reasoningEffort {
            case .harnessDefault, .none: break
            case .low: args.append(contentsOf: ["--effort", "low"])
            case .medium: args.append(contentsOf: ["--effort", "medium"])
            case .high, .xhigh: args.append(contentsOf: ["--effort", "high"])
            case .max: args.append(contentsOf: ["--effort", "max"])
            }
            for dir in addDirs {
                args.append(contentsOf: ["--add-dir", dir])
            }
            args.append(contentsOf: extraArgs)
            return CLIInvocation(
                executablePath: executablePath,
                arguments: args,
                stdinPayload: combinedPrompt,
                extraEnvironment: extraEnv
            )

        case .codexCLI:
            var args: [String] = ["exec"]
            if hasExplicitModel {
                args.append(contentsOf: ["-m", model])
            }
            switch harness.executionMode {
            case .harnessDefault: break
            case .plan: args.append(contentsOf: ["--sandbox", "read-only"])
            case .acceptEdits: args.append(contentsOf: ["--sandbox", "workspace-write"])
            case .auto: args.append("--full-auto")
            case .fullAccess: args.append(contentsOf: ["--sandbox", "danger-full-access"])
            }
            switch harness.reasoningEffort {
            case .harnessDefault, .none: break
            case .low: args.append(contentsOf: ["-c", "model_reasoning_effort=low"])
            case .medium: args.append(contentsOf: ["-c", "model_reasoning_effort=medium"])
            case .high, .xhigh, .max: args.append(contentsOf: ["-c", "model_reasoning_effort=high"])
            }
            args.append(contentsOf: extraArgs)
            args.append(combinedPrompt)
            return CLIInvocation(
                executablePath: executablePath,
                arguments: args,
                stdinPayload: nil,
                extraEnvironment: extraEnv
            )

        case .copilotCLI:
            var args: [String] = []
            if hasExplicitModel {
                args.append(contentsOf: ["--model", model])
            }
            switch harness.executionMode {
            case .harnessDefault, .plan: break
            case .acceptEdits: args.append("--allow-all-tools")
            case .auto: args.append(contentsOf: ["--allow-all-tools", "--autopilot"])
            case .fullAccess: args.append(contentsOf: ["--allow-all", "--no-ask-user"])
            }
            if !trimmedAgent.isEmpty {
                args.append(contentsOf: ["--agent", trimmedAgent])
            }
            for dir in addDirs {
                args.append(contentsOf: ["--add-dir", dir])
            }
            args.append(contentsOf: extraArgs)
            args.append(contentsOf: ["-p", combinedPrompt])
            return CLIInvocation(
                executablePath: executablePath,
                arguments: args,
                stdinPayload: nil,
                extraEnvironment: extraEnv
            )

        case .openCodeCLI:
            var args: [String] = ["run"]
            if hasExplicitModel {
                args.append(contentsOf: ["-m", model])
            }
            switch harness.reasoningEffort {
            case .harnessDefault: break
            case .none: args.append(contentsOf: ["--variant", "minimal"])
            case .low: args.append(contentsOf: ["--variant", "low"])
            case .medium: args.append(contentsOf: ["--variant", "medium"])
            case .high: args.append(contentsOf: ["--variant", "high"])
            case .xhigh: args.append(contentsOf: ["--variant", "xhigh"])
            case .max: args.append(contentsOf: ["--variant", "max"])
            }
            if !trimmedAgent.isEmpty {
                args.append(contentsOf: ["--agent", trimmedAgent])
            }
            args.append(contentsOf: extraArgs)
            args.append(combinedPrompt)
            return CLIInvocation(
                executablePath: executablePath,
                arguments: args,
                stdinPayload: nil,
                extraEnvironment: extraEnv
            )

        case .customCLI:
            let template = provider.customCLIArguments.trimmingCharacters(in: .whitespacesAndNewlines)
            if template.isEmpty {
                return CLIInvocation(
                    executablePath: executablePath,
                    arguments: extraArgs,
                    stdinPayload: combinedPrompt,
                    extraEnvironment: extraEnv
                )
            }
            let rawTokens = splitShellArgs(template).map { token in
                hasExplicitModel ? token.replacingOccurrences(of: "{model}", with: model) : token
            }
            if template.contains("{prompt}") {
                let args = rawTokens.map { $0.replacingOccurrences(of: "{prompt}", with: combinedPrompt) } + extraArgs
                return CLIInvocation(
                    executablePath: executablePath,
                    arguments: args,
                    stdinPayload: nil,
                    extraEnvironment: extraEnv
                )
            } else {
                return CLIInvocation(
                    executablePath: executablePath,
                    arguments: rawTokens + extraArgs,
                    stdinPayload: combinedPrompt,
                    extraEnvironment: extraEnv
                )
            }

        default:
            return CLIInvocation(
                executablePath: executablePath,
                arguments: extraArgs + [combinedPrompt],
                stdinPayload: nil,
                extraEnvironment: extraEnv
            )
        }
    }

    private static func antigravityHarnessFlags(
        from harness: ProviderHarnessOptions,
        includeTimeout: Bool
    ) -> [String] {
        var flags: [String] = []
        switch harness.executionMode {
        case .harnessDefault: break
        case .plan: flags.append(contentsOf: ["--mode", "plan"])
        case .acceptEdits: flags.append(contentsOf: ["--mode", "accept-edits"])
        case .auto: flags.append(contentsOf: ["--mode", "auto"])
        case .fullAccess: flags.append(contentsOf: ["--mode", "auto", "--dangerously-skip-permissions"])
        }
        if harness.reasoningEffort != .harnessDefault {
            flags.append(contentsOf: ["--effort", harness.reasoningEffort.rawValue])
        }
        let agent = harness.agentName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !agent.isEmpty {
            flags.append(contentsOf: ["--agent", agent])
        }
        for dir in harness.additionalDirectories {
            let trimmed = dir.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                flags.append(contentsOf: ["--add-dir", NSString(string: trimmed).expandingTildeInPath])
            }
        }
        if includeTimeout, let timeout = harness.timeoutSeconds, timeout > 0 {
            flags.append(contentsOf: ["--print-timeout", "\(timeout)s"])
        }
        return flags
    }

    /// Builds CLI arguments for a long-lived bidirectional `agy --input-format stream-json --output-format stream-json` worker.
    public static func buildAntigravityPersistentArguments(
        provider: AIProviderConfig,
        conversationID: String? = nil
    ) -> [String] {
        let harness = provider.harness
        var args: [String] = [
            "--input-format", "stream-json",
            "--output-format", "stream-json"
        ]
        if harness.disableSlashCommands {
            args.append("--disable-slash-commands")
        }
        args.append(contentsOf: antigravityHarnessFlags(from: harness, includeTimeout: false))
        let model = provider.model.trimmingCharacters(in: .whitespacesAndNewlines)
        if !model.isEmpty && model.lowercased() != "default" {
            args.append(contentsOf: ["--model", model])
        }
        if let cid = conversationID?.trimmingCharacters(in: .whitespacesAndNewlines), !cid.isEmpty {
            args.append(contentsOf: ["--conversation", cid])
        }
        let extra = splitShellArgs(harness.extraCLIArguments.trimmingCharacters(in: .whitespacesAndNewlines))
        args.append(contentsOf: extra)
        return args
    }

    /// Produces a human-readable shell preview of the exact CLI command that will be executed for `provider`.
    public static func commandPreview(for provider: AIProviderConfig) -> String {
        let exe = provider.executablePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (provider.kind.defaultExecutableName?.isEmpty == false ? provider.kind.defaultExecutableName! : "<executable>")
            : provider.executablePath.trimmingCharacters(in: .whitespacesAndNewlines)

        let args: [String]
        let env: [String: String]
        let usesStdin: Bool

        if provider.kind == .antigravityCLI && provider.harness.usePersistentSession {
            args = buildAntigravityPersistentArguments(provider: provider, conversationID: nil)
            env = provider.harness.environmentVariables
            usesStdin = true
        } else {
            let inv = buildInvocation(
                provider: provider,
                executablePath: exe,
                combinedPrompt: "<prompt>",
                userPrompt: "<prompt>"
            )
            args = inv.arguments
            env = inv.extraEnvironment
            usesStdin = inv.stdinPayload != nil
        }

        func quoteIfNeeded(_ token: String) -> String {
            if token.contains(" ") || token.contains("\"") || token.contains("$") || token.contains("'") {
                return "\"\(token.replacingOccurrences(of: "\"", with: "\\\""))\""
            }
            return token
        }

        var parts: [String] = []
        for (k, v) in env.sorted(by: { $0.key < $1.key }) where !k.isEmpty {
            parts.append("\(k)=\(quoteIfNeeded(v))")
        }
        parts.append(quoteIfNeeded(exe))
        parts.append(contentsOf: args.map(quoteIfNeeded))
        var preview = parts.joined(separator: " ")
        if usesStdin {
            preview += provider.kind == .antigravityCLI && provider.harness.usePersistentSession
                ? "  # bidirectional NDJSON stdin/stdout"
                : "  < <memory+prompt>"
        }
        return preview
    }

    /// Encodes one NDJSON user turn line for `agy --input-format stream-json`.
    public static func encodeAntigravityUserTurnLine(_ content: String) -> Data? {
        let encoder = JSONEncoder()
        guard var data = try? encoder.encode(AntigravityUserInputMessage(message: .init(content: content))) else {
            return nil
        }
        data.append(0x0A)
        return data
    }

    public func closeSession(_ sessionID: UUID) async {
        await antigravityPool.closeSession(sessionID)
    }

    public func shutdownAll() async {
        await antigravityPool.shutdownAll()
    }

    public func shutdownAllSync() {
        antigravityPool.shutdownAllSync()
    }

    public func updateAntigravityPoolLimits(idleTimeoutSeconds: TimeInterval, maxIdleWorkers: Int) async {
        await antigravityPool.updateLimits(
            idleTimeoutSeconds: idleTimeoutSeconds,
            maxIdleWorkers: maxIdleWorkers
        )
    }

    public func stream(
        request: ProviderTurnRequest,
        onStatus: (@Sendable (String) -> Void)? = nil,
        onDelta: @escaping @Sendable (String) -> Void,
        onConversationID: (@Sendable (String) -> Void)? = nil
    ) async throws -> String {
        guard let exe = LocalProviderDetector.findExecutable(
            named: request.provider.kind.defaultExecutableName ?? "",
            explicitPath: request.provider.executablePath
        ) else {
            throw ProviderClientError.missingExecutable(request.provider.name)
        }

        let combinedPrompt = Self.composePromptWithMemoryAndHistory(request: request)

        // Chat sessions using Antigravity CLI run through a persistent bidirectional stream-json worker pool
        // (unless disabled via `harness.usePersistentSession = false`) with `--conversation <id>` persistence.
        // Ephemeral calls (sessionID == nil, e.g. memory distillation) remain one-shot and stateless.
        if request.provider.kind == .antigravityCLI,
           request.provider.harness.usePersistentSession,
           let sessionID = request.sessionID {
            return try await antigravityPool.runTurn(
                sessionID: sessionID,
                provider: request.provider,
                executablePath: exe,
                workingDirectory: request.workingDirectory,
                savedConversationID: request.externalConversationID,
                bootstrapPrompt: combinedPrompt,
                continuationPrompt: request.continuationUserPrompt,
                onStatus: onStatus,
                onDelta: onDelta,
                onConversationID: onConversationID
            )
        }

        let invocation = Self.buildInvocation(
            provider: request.provider,
            executablePath: exe,
            combinedPrompt: combinedPrompt,
            userPrompt: request.userPrompt,
            conversationID: request.externalConversationID
        )

        onStatus?("Launching \(request.provider.name)…")

        return try await withTaskCancellationHandler {
            try await runStreamingProcess(
                invocation: invocation,
                workingDirectory: request.workingDirectory,
                onStatus: onStatus,
                onDelta: onDelta,
                onConversationID: onConversationID
            )
        } onCancel: {
            // Cancellation terminates inside runStreamingProcess via Task cancellation check
        }
    }

    /// Composes a minimal continuation prompt for an already-established Antigravity CLI conversation.
    /// Avoids re-sending standing core memory or history Antigravity already holds natively, while bridging:
    /// 1. Intervening turns from other providers (or local `/remember` / `/recall` commands) since Antigravity's last reply
    /// 2. Newly cue-triggered vault engrams not previously injected during earlier Antigravity turns in this session
    public static func composeAntigravityContinuationPrompt(
        userPrompt: String,
        priorHistory: [ChatMessage],
        lastSyncedMessageID: UUID?,
        recallHits: [RecallHit],
        sessionTranscriptPath: String? = nil,
        previouslyRecalledPaths: Set<String> = []
    ) -> String {
        var sections: [String] = []

        if let lastSyncedMessageID,
           let syncIdx = priorHistory.lastIndex(where: { $0.id == lastSyncedMessageID }) {
            let intervening = priorHistory[(syncIdx + 1)...]
                .filter { $0.role == .user || $0.role == .assistant }
                .suffix(8)
            if !intervening.isEmpty {
                var conv = ["=== INTERVENING SESSION MESSAGES (OTHER PROVIDERS) ==="]
                for msg in intervening {
                    let speaker = msg.role == .user ? "User" : (msg.providerName ?? "Assistant")
                    conv.append("\(speaker): \(msg.content)")
                }
                conv.append("=== END INTERVENING SESSION MESSAGES ===")
                sections.append(conv.joined(separator: "\n"))
            }
        }

        let normalizedTranscript = sessionTranscriptPath?.trimmingCharacters(in: .whitespacesAndNewlines)
        var seenHitPaths: Set<String> = []
        let newHits = recallHits.filter { hit in
            let rel = hit.chunk.relativePath
            if let normalizedTranscript, !normalizedTranscript.isEmpty, rel == normalizedTranscript {
                return false
            }
            if previouslyRecalledPaths.contains(rel) {
                return false
            }
            return seenHitPaths.insert(rel).inserted
        }.prefix(3)

        if !newHits.isEmpty {
            var lines = ["=== NEWLY RECALLED VAULT ENGRAMS (CUE-TRIGGERED) ==="]
            for hit in newHits {
                let day = MarkdownVaultStore.dayFormatter.string(from: hit.chunk.timestamp)
                let via = hit.viaAssociation ? " [associated]" : ""
                let heading = hit.chunk.sectionHeading.isEmpty ? "" : " › \(hit.chunk.sectionHeading)"
                lines.append("### [\(hit.chunk.relativePath)\(heading)] (\(day)\(via))")
                lines.append(hit.chunk.text.trimmingCharacters(in: .whitespacesAndNewlines))
                lines.append("")
            }
            lines.append("=== END NEWLY RECALLED VAULT ENGRAMS ===")
            sections.append(lines.joined(separator: "\n"))
        }

        if sections.isEmpty {
            return userPrompt
        }

        sections.append("User Request:\n\(userPrompt)")
        return sections.joined(separator: "\n\n")
    }

    public static func composePromptWithMemoryAndHistory(request: ProviderTurnRequest) -> String {
        var sections: [String] = []
        if !request.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sections.append(request.systemPrompt)
        }

        let historyLimit = max(0, request.provider.harness.historyTurnLimit ?? 8)
        let recentTurns = historyLimit > 0
            ? Array(request.history.filter { $0.role == .user || $0.role == .assistant }.suffix(historyLimit))
            : []
        if !recentTurns.isEmpty {
            var conv = ["=== RECENT SESSION CONTEXT ==="]
            for msg in recentTurns {
                let speaker = msg.role == .user ? "User" : (msg.providerName ?? "Assistant")
                conv.append("\(speaker): \(msg.content)")
            }
            conv.append("=== END RECENT SESSION CONTEXT ===")
            sections.append(conv.joined(separator: "\n"))
        }

        if request.provider.kind == .geminiCLI {
            // Gemini appends `-p <userPrompt>` after stdin, so stdin carries memory + recent history only
            return sections.isEmpty ? request.userPrompt : sections.joined(separator: "\n\n")
        }

        sections.append("User Request:\n\(request.userPrompt)")
        return sections.joined(separator: "\n\n")
    }

    private func runStreamingProcess(
        invocation: CLIInvocation,
        workingDirectory: String,
        onStatus: (@Sendable (String) -> Void)?,
        onDelta: @escaping @Sendable (String) -> Void,
        onConversationID: (@Sendable (String) -> Void)? = nil
    ) async throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: invocation.executablePath)
        process.arguments = invocation.arguments
        var env = LocalProviderDetector.enhancedEnvironment()
        env["NO_COLOR"] = "1"
        for (k, v) in invocation.extraEnvironment {
            env[k] = v
        }
        process.environment = env

        // Avoid macOS .app default cwd `/` (which CLIs like Gemini CLI treat as untrusted!)
        if !workingDirectory.isEmpty,
           FileManager.default.fileExists(atPath: workingDirectory) {
            process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory, isDirectory: true)
        } else {
            process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        }

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        let stdinPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        process.standardInput = stdinPipe

        final class PipeAccumulator: @unchecked Sendable {
            private let lock = NSLock()
            private var stdoutData = Data()
            private var stderrData = Data()
            private var lineBuffer = ""
            private var parsedStreamText = ""
            private var finalResultFallback: String?
            private var streamError: String?
            private var notifiedConversationID: String?

            func appendRawStdout(_ data: Data) {
                lock.lock()
                stdoutData.append(data)
                lock.unlock()
            }

            func consumeStreamJSONChunk(_ text: String) -> [String] {
                lock.lock()
                defer { lock.unlock() }
                lineBuffer += text
                var completeLines: [String] = []
                while let nl = lineBuffer.firstIndex(of: "\n") {
                    let line = String(lineBuffer[..<nl])
                    lineBuffer = String(lineBuffer[lineBuffer.index(after: nl)...])
                    completeLines.append(line)
                }
                return completeLines
            }

            func drainRemainingLine() -> String? {
                lock.lock()
                defer { lock.unlock() }
                let rem = lineBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                lineBuffer = ""
                return rem.isEmpty ? nil : rem
            }

            func appendParsedDelta(_ delta: String) {
                lock.lock()
                parsedStreamText += delta
                lock.unlock()
            }

            func setFinalResultFallback(_ response: String) {
                lock.lock()
                finalResultFallback = response
                lock.unlock()
            }

            func setStreamError(_ message: String) {
                lock.lock()
                streamError = message
                lock.unlock()
            }

            func shouldNotifyConversationID(_ cid: String) -> Bool {
                lock.lock()
                defer { lock.unlock() }
                guard !cid.isEmpty, cid != notifiedConversationID else { return false }
                notifiedConversationID = cid
                return true
            }

            func appendStderr(_ data: Data) {
                lock.lock()
                stderrData.append(data)
                lock.unlock()
            }

            func snapshot(usesStreamJSON: Bool) -> (stdout: String, stderr: String) {
                lock.lock()
                defer { lock.unlock() }
                let rawErr = String(data: stderrData, encoding: .utf8) ?? ""
                let errStr = rawErr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? (streamError ?? "")
                    : rawErr
                if usesStreamJSON {
                    let streamed = parsedStreamText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !streamed.isEmpty {
                        return (streamed, errStr)
                    }
                    if let fallback = finalResultFallback?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !fallback.isEmpty {
                        return (fallback, errStr)
                    }
                    if streamError != nil {
                        return ("", errStr)
                    }
                }
                return (String(data: stdoutData, encoding: .utf8) ?? "", errStr)
            }
        }

        let accumulator = PipeAccumulator()
        let isStreamJSON = invocation.usesAntigravityStreamJSON

        let handleStreamJSONLine: @Sendable (String) -> Void = { line in
            let events = Self.parseAntigravityStreamJSONLine(line)
            for event in events {
                switch event {
                case .conversationID(let cid):
                    if accumulator.shouldNotifyConversationID(cid) {
                        onConversationID?(cid)
                    }
                case .status(let msg):
                    onStatus?(msg)
                case .textDelta(let delta):
                    accumulator.appendParsedDelta(delta)
                    onDelta(delta)
                case .finalResponse(let resp):
                    accumulator.setFinalResultFallback(resp)
                case .turnError(let message):
                    accumulator.setStreamError(message)
                }
            }
        }

        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            accumulator.appendRawStdout(chunk)
            guard let text = String(data: chunk, encoding: .utf8), !text.isEmpty else { return }

            if isStreamJSON {
                for line in accumulator.consumeStreamJSONChunk(text) {
                    handleStreamJSONLine(line)
                }
            } else {
                let cleaned = Self.stripANSIEscapes(text)
                if !cleaned.isEmpty {
                    onDelta(cleaned)
                }
            }
        }

        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            accumulator.appendStderr(chunk)
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
                process.terminationHandler = { proc in
                    stdoutPipe.fileHandleForReading.readabilityHandler = nil
                    stderrPipe.fileHandleForReading.readabilityHandler = nil

                    let tailOut = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                    let tailErr = stderrPipe.fileHandleForReading.readDataToEndOfFile()

                    if !tailOut.isEmpty {
                        accumulator.appendRawStdout(tailOut)
                        if let text = String(data: tailOut, encoding: .utf8), !text.isEmpty {
                            if isStreamJSON {
                                for line in accumulator.consumeStreamJSONChunk(text) {
                                    handleStreamJSONLine(line)
                                }
                            } else {
                                let cleaned = Self.stripANSIEscapes(text)
                                if !cleaned.isEmpty {
                                    onDelta(cleaned)
                                }
                            }
                        }
                    }
                    if isStreamJSON, let rem = accumulator.drainRemainingLine() {
                        handleStreamJSONLine(rem)
                    }
                    if !tailErr.isEmpty {
                        accumulator.appendStderr(tailErr)
                    }

                    let (rawOut, rawErr) = accumulator.snapshot(usesStreamJSON: isStreamJSON)
                    let finalOut = Self.stripANSIEscapes(rawOut).trimmingCharacters(in: .whitespacesAndNewlines)
                    let finalErr = Self.stripANSIEscapes(rawErr).trimmingCharacters(in: .whitespacesAndNewlines)

                    if Task.isCancelled {
                        continuation.resume(throwing: ProviderClientError.cancelled)
                    } else if proc.terminationStatus == 0 || !finalOut.isEmpty {
                        continuation.resume(returning: finalOut)
                    } else {
                        continuation.resume(throwing: ProviderClientError.processError(
                            proc.terminationStatus,
                            finalErr.isEmpty ? "No output returned from CLI." : finalErr
                        ))
                    }
                }

                do {
                    try process.run()
                    if let payload = invocation.stdinPayload, let data = payload.data(using: .utf8) {
                        stdinPipe.fileHandleForWriting.write(data)
                    }
                    try? stdinPipe.fileHandleForWriting.close()
                } catch {
                    stdoutPipe.fileHandleForReading.readabilityHandler = nil
                    stderrPipe.fileHandleForReading.readabilityHandler = nil
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            if process.isRunning {
                process.terminate()
            }
        }
    }

    /// Parses one NDJSON line emitted by `agy --output-format stream-json`.
    public static func parseAntigravityStreamJSONLine(_ rawLine: String) -> [AntigravityStreamEvent] {
        parseAntigravityRawLine(rawLine).events
    }

    /// Parses one NDJSON line emitted by `agy --output-format stream-json`, preserving both the structured
    /// event kind (for persistent session workers) and UI-facing stream events.
    public static func parseAntigravityRawLine(_ rawLine: String) -> AntigravityParsedLine {
        let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"),
              let data = trimmed.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let event = obj["event"] as? String else {
            return AntigravityParsedLine(kind: .other, events: [])
        }

        func extractConversationID(from nested: [String: Any]?) -> String? {
            let raw = (nested?["conversation_id"] as? String) ?? (obj["conversation_id"] as? String)
            let cleaned = raw?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (cleaned?.isEmpty == false) ? cleaned : nil
        }

        switch event {
        case "init":
            let cid = extractConversationID(from: obj["init"] as? [String: Any])
            var out: [AntigravityStreamEvent] = []
            if let cid {
                out.append(.conversationID(cid))
            }
            out.append(.status("Connected to Antigravity agent…"))
            return AntigravityParsedLine(kind: .initEvent(conversationID: cid), events: out)

        case "step_update":
            guard let su = obj["step_update"] as? [String: Any] else {
                return AntigravityParsedLine(kind: .other, events: [])
            }
            let cid = extractConversationID(from: su)
            let stepIdx = su["step_index"] as? Int ?? 0
            let state = (su["state"] as? String ?? "").uppercased()
            let stepType = (su["step_type"] as? String ?? "").lowercased()

            var out: [AntigravityStreamEvent] = []
            if let delta = su["text_delta"] as? String, !delta.isEmpty {
                out.append(.textDelta(delta))
            }

            if stepType == "tool" {
                let toolName = (su["tool_name"] as? String) ?? "tool"
                let detail = summarizeToolTarget(toolName: toolName, toolInfo: su["tool_info"] as? [String: Any])
                if state == "ACTIVE" {
                    out.append(.status("Step \(stepIdx) · Running \(toolName)\(detail)…"))
                } else if state == "DONE" {
                    let dur = (su["duration_seconds"] as? Double).map { String(format: " (%.1fs)", $0) } ?? ""
                    out.append(.status("✓ Step \(stepIdx) · \(toolName)\(detail)\(dur)"))
                }
            } else if stepType == "agent_response" && state == "DONE" && out.isEmpty {
                out.append(.status("Step \(stepIdx) · Planning next action…"))
            }
            return AntigravityParsedLine(kind: .stepUpdate(conversationID: cid), events: out)

        case "result":
            guard let res = obj["result"] as? [String: Any] else {
                return AntigravityParsedLine(kind: .other, events: [])
            }
            let cid = extractConversationID(from: res)
            let status = (res["status"] as? String ?? "").uppercased()
            let resp = res["response"] as? String
            let errMsg = res["error"] as? String
            let dur = res["duration_seconds"] as? Double

            var out: [AntigravityStreamEvent] = []
            if let cid {
                out.append(.conversationID(cid))
            }
            let trimmedErr = errMsg?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if status == "ERROR" || !trimmedErr.isEmpty {
                out.append(.turnError(trimmedErr.isEmpty ? "Antigravity returned an error." : trimmedErr))
            } else if let resp, !resp.isEmpty {
                out.append(.finalResponse(resp))
            }
            if let dur {
                out.append(.status(String(format: "Completed in %.1fs", dur)))
            }
            return AntigravityParsedLine(
                kind: .result(
                    conversationID: cid,
                    status: status,
                    response: resp,
                    error: errMsg,
                    durationSeconds: dur
                ),
                events: out
            )

        default:
            return AntigravityParsedLine(kind: .other, events: [])
        }
    }

    private static func summarizeToolTarget(toolName: String, toolInfo: [String: Any]?) -> String {
        guard let params = toolInfo?["parameters"] as? [String: Any] else { return "" }
        for key in ["Path", "path", "toolSummary", "ToolName", "CommandLine", "query"] {
            if let val = params[key] as? String, !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let compact: String
                if key.lowercased() == "path" {
                    compact = URL(fileURLWithPath: val).lastPathComponent
                } else {
                    compact = val.count > 44 ? String(val.prefix(43)) + "…" : val
                }
                return " (\(compact))"
            }
        }
        return ""
    }

    public static func stripANSIEscapes(_ text: String) -> String {
        guard text.contains("\u{001B}") else { return text }
        return text.replacingOccurrences(
            of: #"\x1B\[[0-9;?]*[ -/]*[@-~]"#,
            with: "",
            options: .regularExpression
        )
    }

    public static func splitShellArgs(_ input: String) -> [String] {
        var args: [String] = []
        var current = ""
        var quote: Character?
        for ch in input {
            if let q = quote {
                if ch == q {
                    quote = nil
                } else {
                    current.append(ch)
                }
            } else if ch == "\"" || ch == "'" {
                quote = ch
            } else if ch.isWhitespace {
                if !current.isEmpty {
                    args.append(current)
                    current = ""
                }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty {
            args.append(current)
        }
        return args
    }
}
