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

    /// Composes the exact CLI arguments, optional stdin payload, and environment variables for each local CLI tool.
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

        switch provider.kind {
        case .geminiCLI:
            // Pass `--skip-trust` + `GEMINI_CLI_TRUST_WORKSPACE=true` so headless GUI launches never fail with exit code 55.
            // `gemini -p "<prompt>"` appends to stdin if provided; piping memory+history via stdin avoids argv limits.
            var args: [String] = ["--skip-trust", "-o", "text"]
            if hasExplicitModel {
                args.append(contentsOf: ["-m", model])
            }
            args.append(contentsOf: ["-p", userPrompt])
            let stdinContext = combinedPrompt == userPrompt ? nil : combinedPrompt
            return CLIInvocation(
                executablePath: executablePath,
                arguments: args,
                stdinPayload: stdinContext,
                extraEnvironment: ["GEMINI_CLI_TRUST_WORKSPACE": "true"]
            )

        case .antigravityCLI:
            // Use `--output-format stream-json` so KobeanEngram streams live tool steps & token deltas in real time!
            var args: [String] = ["--output-format", "stream-json", "--disable-slash-commands"]
            if hasExplicitModel {
                args.append(contentsOf: ["--model", model])
            }
            if let validCID {
                args.append(contentsOf: ["--conversation", validCID])
            }
            args.append(contentsOf: ["-p", combinedPrompt])
            return CLIInvocation(
                executablePath: executablePath,
                arguments: args,
                stdinPayload: nil,
                usesAntigravityStreamJSON: true
            )

        case .claudeCLI:
            var args: [String] = ["-p"]
            if hasExplicitModel {
                args.append(contentsOf: ["--model", model])
            }
            return CLIInvocation(executablePath: executablePath, arguments: args, stdinPayload: combinedPrompt)

        case .codexCLI:
            var args: [String] = ["exec"]
            if hasExplicitModel {
                args.append(contentsOf: ["-m", model])
            }
            args.append(combinedPrompt)
            return CLIInvocation(executablePath: executablePath, arguments: args, stdinPayload: nil)

        case .copilotCLI:
            return CLIInvocation(
                executablePath: executablePath,
                arguments: ["-p", combinedPrompt],
                stdinPayload: nil
            )

        case .openCodeCLI:
            return CLIInvocation(
                executablePath: executablePath,
                arguments: ["run", combinedPrompt],
                stdinPayload: nil
            )

        case .customCLI:
            let template = provider.customCLIArguments.trimmingCharacters(in: .whitespacesAndNewlines)
            if template.isEmpty {
                return CLIInvocation(executablePath: executablePath, arguments: [], stdinPayload: combinedPrompt)
            }
            let rawTokens = splitShellArgs(template)
            if template.contains("{prompt}") {
                let args = rawTokens.map { $0.replacingOccurrences(of: "{prompt}", with: combinedPrompt) }
                return CLIInvocation(executablePath: executablePath, arguments: args, stdinPayload: nil)
            } else {
                return CLIInvocation(executablePath: executablePath, arguments: rawTokens, stdinPayload: combinedPrompt)
            }

        default:
            return CLIInvocation(executablePath: executablePath, arguments: [combinedPrompt], stdinPayload: nil)
        }
    }

    /// Builds CLI arguments for a long-lived bidirectional `agy --input-format stream-json --output-format stream-json` worker.
    public static func buildAntigravityPersistentArguments(
        provider: AIProviderConfig,
        conversationID: String? = nil
    ) -> [String] {
        var args: [String] = [
            "--input-format", "stream-json",
            "--output-format", "stream-json",
            "--disable-slash-commands"
        ]
        let model = provider.model.trimmingCharacters(in: .whitespacesAndNewlines)
        if !model.isEmpty && model.lowercased() != "default" {
            args.append(contentsOf: ["--model", model])
        }
        if let cid = conversationID?.trimmingCharacters(in: .whitespacesAndNewlines), !cid.isEmpty {
            args.append(contentsOf: ["--conversation", cid])
        }
        return args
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
        // with `--conversation <id>` persistence across restarts, model/cwd switches, and idle reaping.
        // Ephemeral calls (sessionID == nil, e.g. memory distillation) remain one-shot and stateless.
        if request.provider.kind == .antigravityCLI, let sessionID = request.sessionID {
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

        let recentTurns = request.history.suffix(8).filter { $0.role == .user || $0.role == .assistant }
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
