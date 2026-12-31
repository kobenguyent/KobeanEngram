import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// Configuration signature that determines whether an existing warm Antigravity CLI worker
/// can be reused for a chat session or must be respawned (e.g. after model or cwd change).
public struct AntigravityWorkerConfig: Equatable, Sendable {
    public let executablePath: String
    public let model: String
    public let workingDirectory: String
    public var conversationID: String?
    public let harnessSignature: String

    public init(
        executablePath: String,
        model: String,
        workingDirectory: String,
        conversationID: String? = nil,
        harnessSignature: String = ""
    ) {
        self.executablePath = executablePath
        self.model = Self.normalizeModel(model)
        self.workingDirectory = Self.resolveWorkingDirectory(workingDirectory)
        let trimmedCID = conversationID?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.conversationID = (trimmedCID?.isEmpty == false) ? trimmedCID : nil
        self.harnessSignature = harnessSignature
    }

    public static func normalizeModel(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.lowercased() == "default" {
            return ""
        }
        return trimmed
    }

    public static func resolveWorkingDirectory(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, FileManager.default.fileExists(atPath: trimmed) {
            return URL(fileURLWithPath: trimmed, isDirectory: true).standardizedFileURL.path
        }
        return FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
    }

    /// Returns true if a live worker spawned with `live` can serve a request with `self` without respawning.
    public func matchesLiveWorker(_ live: AntigravityWorkerConfig) -> Bool {
        guard executablePath == live.executablePath,
              model == live.model,
              workingDirectory == live.workingDirectory,
              harnessSignature == live.harnessSignature else {
            return false
        }
        if let requestedCID = conversationID, !requestedCID.isEmpty {
            return live.conversationID == requestedCID
        }
        return true
    }
}

/// Internal lifecycle errors used by `AntigravitySessionPool` to trigger automatic recovery.
enum AntigravityWorkerError: Error, Sendable {
    case conversationNotFound(String)
    case workerClosedBeforeTurnStart(String)
    case initTimeout
}

/// Thread-safe registry of live persistent `agy` worker processes so app termination (`applicationWillTerminate`)
/// can synchronously terminate all child processes without waiting on async actor hops.
final class AntigravityProcessRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var liveWorkers: [ObjectIdentifier: AntigravityWorkerProcess] = [:]

    func register(_ worker: AntigravityWorkerProcess) {
        lock.lock()
        liveWorkers[ObjectIdentifier(worker)] = worker
        lock.unlock()
    }

    func unregister(_ worker: AntigravityWorkerProcess) {
        lock.lock()
        liveWorkers.removeValue(forKey: ObjectIdentifier(worker))
        lock.unlock()
    }

    func terminateAllSync() {
        lock.lock()
        let workers = Array(liveWorkers.values)
        liveWorkers.removeAll()
        lock.unlock()

        for worker in workers {
            worker.terminateImmediately()
        }
    }
}

/// Manages one long-lived `agy --input-format stream-json --output-format stream-json` subprocess.
/// Thread-safe via `NSLock`; guarantees every continuation is resumed at most once and splits
/// NDJSON lines on raw UTF-8 newline bytes (`0x0A`) so multi-byte characters never corrupt across chunks.
final class AntigravityWorkerProcess: @unchecked Sendable {
    private struct ActiveTurn {
        let startedAt: Date
        let onStatus: (@Sendable (String) -> Void)?
        let onDelta: @Sendable (String) -> Void
        let onConversationID: (@Sendable (String) -> Void)?
        var streamedText: String = ""
        var continuation: CheckedContinuation<String, Error>?
    }

    private let lock = NSLock()
    private let streamQueue = DispatchQueue(label: "com.kobeanengram.antigravity.worker.stream")
    private let process: Process
    private let stdinPipe = Pipe()
    private let stdoutPipe = Pipe()
    private let stderrPipe = Pipe()
    private weak var registry: AntigravityProcessRegistry?

    private var stdoutLineBuffer = Data()
    private var stderrData = Data()
    private var lastNonJSONLine: String = ""
    private var lastErrorMessage: String?

    private var _conversationID: String?
    private var _notifiedConversationID: String?
    private var _didReceiveInit = false
    private var _isAlive = false
    private var _stdinClosed = false
    private var _wasCancelled = false

    private var initContinuation: CheckedContinuation<String?, Error>?
    private var initOnStatus: (@Sendable (String) -> Void)?
    private var initOnConversationID: (@Sendable (String) -> Void)?
    private var activeTurn: ActiveTurn?

    let config: AntigravityWorkerConfig

    var processIdentifier: Int32 {
        process.processIdentifier
    }

    var conversationID: String? {
        lock.lock()
        defer { lock.unlock() }
        return _conversationID
    }

    var isRunning: Bool {
        lock.lock()
        let alive = _isAlive
        lock.unlock()
        return alive && process.isRunning
    }

    init(
        config: AntigravityWorkerConfig,
        arguments: [String],
        environment: [String: String],
        registry: AntigravityProcessRegistry
    ) {
        self.config = config
        self._conversationID = config.conversationID
        self.registry = registry

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: config.executablePath)
        proc.arguments = arguments
        proc.environment = environment
        proc.currentDirectoryURL = URL(fileURLWithPath: config.workingDirectory, isDirectory: true)
        proc.standardInput = stdinPipe
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe
        self.process = proc

        #if canImport(Darwin)
        // Prevent SIGPIPE from terminating the host macOS app if the worker exits unexpectedly before a write.
        _ = fcntl(stdinPipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        #endif
    }

    func startAndWaitForInit(
        timeoutSeconds: TimeInterval,
        onStatus: (@Sendable (String) -> Void)?,
        onConversationID: (@Sendable (String) -> Void)?
    ) async throws -> String? {
        if Task.isCancelled {
            throw ProviderClientError.cancelled
        }

        stdoutPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            guard let self else {
                handle.readabilityHandler = nil
                return
            }
            self.streamQueue.sync {
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                    return
                }
                self.ingestStdoutChunk(chunk)
            }
        }

        stderrPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            self?.ingestStderrChunk(chunk)
        }

        process.terminationHandler = { [weak self] proc in
            guard let self else { return }
            self.streamQueue.async {
                self.handleProcessTermination(exitCode: proc.terminationStatus)
            }
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String?, Error>) in
                lock.lock()
                if _wasCancelled {
                    lock.unlock()
                    continuation.resume(throwing: ProviderClientError.cancelled)
                    return
                }
                self.initContinuation = continuation
                self.initOnStatus = onStatus
                self.initOnConversationID = onConversationID
                lock.unlock()

                do {
                    try process.run()
                    lock.lock()
                    _isAlive = true
                    lock.unlock()
                    registry?.register(self)

                    if timeoutSeconds > 0 {
                        let deadline = DispatchTime.now() + timeoutSeconds
                        DispatchQueue.global(qos: .utility).asyncAfter(deadline: deadline) { [weak self] in
                            self?.handleInitTimeout()
                        }
                    }
                } catch {
                    stdoutPipe.fileHandleForReading.readabilityHandler = nil
                    stderrPipe.fileHandleForReading.readabilityHandler = nil
                    let cont = takeInitContinuation()
                    cont?.resume(throwing: error)
                }
            }
        } onCancel: { [weak self] in
            self?.cancelAndTerminate()
        }
    }

    func sendTurn(
        promptContent: String,
        onStatus: (@Sendable (String) -> Void)?,
        onDelta: @escaping @Sendable (String) -> Void,
        onConversationID: (@Sendable (String) -> Void)?
    ) async throws -> String {
        if Task.isCancelled {
            throw ProviderClientError.cancelled
        }

        guard let lineData = LocalCLIProviderClient.encodeAntigravityUserTurnLine(promptContent) else {
            throw ProviderClientError.invalidResponse("Failed to encode Antigravity stream-json user message.")
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
                lock.lock()
                if _wasCancelled {
                    lock.unlock()
                    continuation.resume(throwing: ProviderClientError.cancelled)
                    return
                }
                guard _isAlive && process.isRunning && !_stdinClosed else {
                    lock.unlock()
                    continuation.resume(throwing: AntigravityWorkerError.workerClosedBeforeTurnStart("Antigravity worker is no longer running."))
                    return
                }
                self.activeTurn = ActiveTurn(
                    startedAt: Date(),
                    onStatus: onStatus,
                    onDelta: onDelta,
                    onConversationID: onConversationID,
                    streamedText: "",
                    continuation: continuation
                )
                lock.unlock()

                do {
                    try stdinPipe.fileHandleForWriting.write(contentsOf: lineData)
                } catch {
                    let cont = takeActiveTurnContinuation()
                    cont?.resume(throwing: AntigravityWorkerError.workerClosedBeforeTurnStart(error.localizedDescription))
                }
            }
        } onCancel: { [weak self] in
            self?.cancelAndTerminate()
        }
    }

    /// Gracefully closes stdin (allowing `agy` to flush state and exit with status 0),
    /// escalating to SIGTERM / SIGKILL only if the process fails to exit promptly.
    func closeGracefully() {
        closeStdinHandleIfNeeded()

        guard process.isRunning else { return }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self, self.process.isRunning else { return }
            self.terminateImmediately()
        }
    }

    func cancelAndTerminate() {
        lock.lock()
        _wasCancelled = true
        let initCont = initContinuation
        initContinuation = nil
        initOnStatus = nil
        initOnConversationID = nil
        let turnCont = activeTurn?.continuation
        activeTurn = nil
        lock.unlock()

        terminateImmediately()

        initCont?.resume(throwing: ProviderClientError.cancelled)
        turnCont?.resume(throwing: ProviderClientError.cancelled)
    }

    func terminateImmediately() {
        closeStdinHandleIfNeeded()

        lock.lock()
        _isAlive = false
        lock.unlock()

        if process.isRunning {
            let pid = process.processIdentifier
            process.terminate()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2.0) { [weak self] in
                guard let self, self.process.isRunning, pid > 0 else { return }
                #if canImport(Darwin)
                _ = kill(pid, SIGKILL)
                #endif
            }
        }
    }

    // MARK: - Stream Ingestion

    private func ingestStdoutChunk(_ data: Data) {
        let lines = appendAndExtractLines(data)
        for line in lines {
            processStdoutLine(line)
        }
    }

    private func ingestStderrChunk(_ data: Data) {
        lock.lock()
        stderrData.append(data)
        lock.unlock()
    }

    private func appendAndExtractLines(_ data: Data) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        stdoutLineBuffer.append(data)
        return extractCompleteLinesLocked()
    }

    private func extractCompleteLinesLocked() -> [String] {
        var lines: [String] = []
        while let nlIndex = stdoutLineBuffer.firstIndex(of: 0x0A) {
            let lineData = stdoutLineBuffer.subdata(in: stdoutLineBuffer.startIndex..<nlIndex)
            stdoutLineBuffer.removeSubrange(stdoutLineBuffer.startIndex...nlIndex)
            if let str = String(data: lineData, encoding: .utf8) {
                lines.append(str)
            } else {
                lines.append(String(decoding: lineData, as: UTF8.self))
            }
        }
        return lines
    }

    private func drainRemainingLine() -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard !stdoutLineBuffer.isEmpty else { return nil }
        let rem = String(decoding: stdoutLineBuffer, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        stdoutLineBuffer.removeAll()
        return rem.isEmpty ? nil : rem
    }

    private func processStdoutLine(_ rawLine: String) {
        let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let parsed = LocalCLIProviderClient.parseAntigravityRawLine(trimmed)
        switch parsed.kind {
        case .other:
            lock.lock()
            lastNonJSONLine = trimmed
            lock.unlock()
            return

        case .initEvent(let cid):
            lock.lock()
            _didReceiveInit = true
            if let cid, !cid.isEmpty {
                _conversationID = cid
            }
            let effectiveCID = _conversationID
            let shouldNotifyCID: Bool
            if let effectiveCID, !effectiveCID.isEmpty, effectiveCID != _notifiedConversationID {
                _notifiedConversationID = effectiveCID
                shouldNotifyCID = true
            } else {
                shouldNotifyCID = false
            }
            let initCont = initContinuation
            initContinuation = nil
            let onStatus = initOnStatus
            let onCID = initOnConversationID
            initOnStatus = nil
            initOnConversationID = nil
            lock.unlock()

            if shouldNotifyCID, let effectiveCID {
                onCID?(effectiveCID)
            }
            onStatus?("Connected to Antigravity agent…")
            initCont?.resume(returning: effectiveCID)

        case .stepUpdate(let cid):
            lock.lock()
            if let cid, !cid.isEmpty, _conversationID == nil {
                _conversationID = cid
            }
            let shouldNotifyCID: Bool
            if let cid, !cid.isEmpty, cid != _notifiedConversationID, activeTurn != nil {
                _notifiedConversationID = cid
                shouldNotifyCID = true
            } else {
                shouldNotifyCID = false
            }
            let turnOnStatus = activeTurn?.onStatus
            let turnOnDelta = activeTurn?.onDelta
            let turnOnCID = activeTurn?.onConversationID
            var streamedAddition = ""
            for ev in parsed.events {
                if case .textDelta(let delta) = ev {
                    streamedAddition += delta
                }
            }
            if !streamedAddition.isEmpty {
                activeTurn?.streamedText += streamedAddition
            }
            lock.unlock()

            if shouldNotifyCID, let cid {
                turnOnCID?(cid)
            }
            for ev in parsed.events {
                switch ev {
                case .status(let msg):
                    turnOnStatus?(msg)
                case .textDelta(let delta):
                    turnOnDelta?(delta)
                case .conversationID, .finalResponse, .turnError:
                    break
                }
            }

        case .result(let cid, let status, let response, let errorMsg, _):
            lock.lock()
            if let cid, !cid.isEmpty {
                _conversationID = cid
            }
            if let errorMsg, !errorMsg.isEmpty {
                lastErrorMessage = errorMsg
            }

            // Case 1: Result arrived during startup (e.g. `--conversation <id>` not found).
            if let initCont = initContinuation {
                initContinuation = nil
                initOnStatus = nil
                initOnConversationID = nil
                lock.unlock()

                let detail = errorMsg ?? response ?? "Antigravity exited during initialization."
                if Self.isConversationNotFoundMessage(detail) {
                    initCont.resume(throwing: AntigravityWorkerError.conversationNotFound(detail))
                } else {
                    initCont.resume(throwing: ProviderClientError.processError(1, detail))
                }
                return
            }

            // Case 2: Result completes the active turn.
            guard let turn = activeTurn else {
                lock.unlock()
                return
            }
            activeTurn = nil
            let shouldNotifyCID: Bool
            if let cid, !cid.isEmpty, cid != _notifiedConversationID {
                _notifiedConversationID = cid
                shouldNotifyCID = true
            } else {
                shouldNotifyCID = false
            }
            lock.unlock()

            if shouldNotifyCID, let cid {
                turn.onConversationID?(cid)
            }

            let elapsed = max(0.1, Date().timeIntervalSince(turn.startedAt))
            let trimmedError = errorMsg?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let isError = status == "ERROR" || !trimmedError.isEmpty

            let streamedClean = LocalCLIProviderClient.stripANSIEscapes(turn.streamedText)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let fallbackClean = LocalCLIProviderClient.stripANSIEscapes(response ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if isError && streamedClean.isEmpty && fallbackClean.isEmpty {
                let message = trimmedError.isEmpty ? "Antigravity returned an error." : trimmedError
                if Self.isConversationNotFoundMessage(message) {
                    turn.continuation?.resume(throwing: AntigravityWorkerError.conversationNotFound(message))
                } else {
                    turn.continuation?.resume(throwing: ProviderClientError.processError(1, message))
                }
                return
            }

            let finalOut: String
            if !streamedClean.isEmpty {
                finalOut = streamedClean
            } else {
                finalOut = fallbackClean
                if !fallbackClean.isEmpty {
                    turn.onDelta(fallbackClean)
                }
            }

            turn.onStatus?(String(format: "Completed in %.1fs", elapsed))
            turn.continuation?.resume(returning: finalOut)
        }
    }

    private func handleInitTimeout() {
        lock.lock()
        guard let initCont = initContinuation else {
            lock.unlock()
            return
        }
        initContinuation = nil
        initOnStatus = nil
        initOnConversationID = nil
        lock.unlock()

        terminateImmediately()
        initCont.resume(throwing: AntigravityWorkerError.initTimeout)
    }

    private func handleProcessTermination(exitCode: Int32) {
        stdoutPipe.fileHandleForReading.readabilityHandler = nil
        stderrPipe.fileHandleForReading.readabilityHandler = nil
        registry?.unregister(self)

        // Drain any trailing bytes emitted right before exit.
        let tailOut = (try? stdoutPipe.fileHandleForReading.readToEnd()) ?? Data()
        if !tailOut.isEmpty {
            ingestStdoutChunk(tailOut)
        }
        if let rem = drainRemainingLine() {
            processStdoutLine(rem)
        }

        let tailErr = (try? stderrPipe.fileHandleForReading.readToEnd()) ?? Data()
        if !tailErr.isEmpty {
            ingestStderrChunk(tailErr)
        }

        lock.lock()
        _isAlive = false
        let wasCancelled = _wasCancelled
        let errText = LocalCLIProviderClient.stripANSIEscapes(String(decoding: stderrData, as: UTF8.self))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedErr = lastErrorMessage?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let nonJSON = lastNonJSONLine.trimmingCharacters(in: .whitespacesAndNewlines)

        let initCont = initContinuation
        initContinuation = nil
        initOnStatus = nil
        initOnConversationID = nil

        let pendingTurn = activeTurn
        activeTurn = nil
        lock.unlock()

        let bestDetail = [parsedErr, errText, nonJSON].first(where: { !$0.isEmpty }) ?? "Antigravity process exited unexpectedly (code \(exitCode))."

        if let initCont {
            if wasCancelled {
                initCont.resume(throwing: ProviderClientError.cancelled)
            } else if Self.isConversationNotFoundMessage(bestDetail) {
                initCont.resume(throwing: AntigravityWorkerError.conversationNotFound(bestDetail))
            } else {
                initCont.resume(throwing: ProviderClientError.processError(exitCode, bestDetail))
            }
        }

        if let pendingTurn {
            let streamedClean = LocalCLIProviderClient.stripANSIEscapes(pendingTurn.streamedText)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if wasCancelled {
                pendingTurn.continuation?.resume(throwing: ProviderClientError.cancelled)
            } else if exitCode == 0 && !streamedClean.isEmpty {
                pendingTurn.continuation?.resume(returning: streamedClean)
            } else if streamedClean.isEmpty {
                pendingTurn.continuation?.resume(throwing: AntigravityWorkerError.workerClosedBeforeTurnStart(bestDetail))
            } else {
                pendingTurn.continuation?.resume(throwing: ProviderClientError.processError(exitCode, bestDetail))
            }
        }
    }

    private func takeInitContinuation() -> CheckedContinuation<String?, Error>? {
        lock.lock()
        defer { lock.unlock() }
        let cont = initContinuation
        initContinuation = nil
        initOnStatus = nil
        initOnConversationID = nil
        return cont
    }

    private func takeActiveTurnContinuation() -> CheckedContinuation<String, Error>? {
        lock.lock()
        defer { lock.unlock() }
        let cont = activeTurn?.continuation
        activeTurn = nil
        return cont
    }

    private func closeStdinHandleIfNeeded() {
        lock.lock()
        let alreadyClosed = _stdinClosed
        _stdinClosed = true
        lock.unlock()

        if !alreadyClosed {
            try? stdinPipe.fileHandleForWriting.close()
        }
    }

    static func isConversationNotFoundMessage(_ message: String) -> Bool {
        let lower = message.lowercased()
        return lower.contains("conversation") && (
            lower.contains("not found")
            || lower.contains("does not exist")
            || lower.contains("no such")
        )
    }
}

/// Manages persistent `--input-format stream-json --output-format stream-json` Antigravity CLI workers,
/// keyed by KobeanEngram `ChatSession.id`.
///
/// Features:
/// - Reuses warm `agy` processes across turns (eliminating per-turn `init` & MCP server cold starts)
/// - Automatically respawns with `--conversation <id>` on model, workingDirectory, or executable change
/// - Automatically falls back to a fresh conversation + full bootstrap prompt if a saved conversation ID was deleted externally
/// - Automatically retries once if a warm worker died while idle before accepting the next turn
/// - Reaps idle workers after `idleTimeoutSeconds` and enforces a `maxIdleWorkers` LRU cap
/// - Synchronously terminates all live workers on app quit via `shutdownAllSync()`
public actor AntigravitySessionPool {
    private struct WorkerEntry {
        var worker: AntigravityWorkerProcess
        var config: AntigravityWorkerConfig
        var isBusy: Bool
        var lastUsedAt: Date
        var idleTask: Task<Void, Never>?
    }

    public private(set) var idleTimeoutSeconds: TimeInterval
    public private(set) var maxIdleWorkers: Int
    public let initTimeoutSeconds: TimeInterval

    private var entries: [UUID: WorkerEntry] = [:]
    private var sessionWaiters: [UUID: [CheckedContinuation<Void, Never>]] = [:]
    private let processRegistry = AntigravityProcessRegistry()

    public init(
        idleTimeoutSeconds: TimeInterval = 15 * 60,
        maxIdleWorkers: Int = 4,
        initTimeoutSeconds: TimeInterval = 45
    ) {
        self.idleTimeoutSeconds = idleTimeoutSeconds
        self.maxIdleWorkers = max(1, maxIdleWorkers)
        self.initTimeoutSeconds = initTimeoutSeconds
    }

    /// Dynamically updates worker pool idle timeout and max idle worker limits from Settings.
    public func updateLimits(idleTimeoutSeconds: TimeInterval, maxIdleWorkers: Int) {
        self.idleTimeoutSeconds = max(30, idleTimeoutSeconds)
        self.maxIdleWorkers = max(1, maxIdleWorkers)
        evictExcessIdleWorkers()
    }

    deinit {
        processRegistry.terminateAllSync()
    }

    /// Synchronously terminates all live worker processes (safe to call from `applicationWillTerminate`).
    public nonisolated func shutdownAllSync() {
        processRegistry.terminateAllSync()
    }

    /// Number of currently live workers tracked in the pool (primarily for diagnostics and tests).
    public func activeWorkerCount() -> Int {
        entries.values.filter { $0.worker.isRunning }.count
    }

    /// Returns the PID of the warm worker for `sessionID`, if one is currently alive.
    public func workerPID(for sessionID: UUID) -> Int32? {
        guard let entry = entries[sessionID], entry.worker.isRunning else { return nil }
        return entry.worker.processIdentifier
    }

    /// Gracefully closes and removes any persistent worker bound to `sessionID`.
    public func closeSession(_ sessionID: UUID) {
        guard let entry = entries.removeValue(forKey: sessionID) else { return }
        entry.idleTask?.cancel()
        if entry.isBusy {
            entry.worker.cancelAndTerminate()
        } else {
            entry.worker.closeGracefully()
        }
    }

    /// Gracefully closes all workers in the pool.
    public func shutdownAll() {
        let all = entries
        entries.removeAll()
        for (_, entry) in all {
            entry.idleTask?.cancel()
            if entry.isBusy {
                entry.worker.cancelAndTerminate()
            } else {
                entry.worker.closeGracefully()
            }
        }
    }

    /// Runs a chat turn for `sessionID`, reusing a warm persistent worker when compatible or spawning one
    /// with `--conversation <id>` when resuming an existing conversation.
    public func runTurn(
        sessionID: UUID,
        provider: AIProviderConfig,
        executablePath: String,
        workingDirectory: String,
        savedConversationID: String?,
        bootstrapPrompt: String,
        continuationPrompt: String?,
        onStatus: (@Sendable (String) -> Void)? = nil,
        onDelta: @escaping @Sendable (String) -> Void,
        onConversationID: (@Sendable (String) -> Void)? = nil
    ) async throws -> String {
        // Serialize concurrent turns for the same session so stdin/stdout never interleave.
        while entries[sessionID]?.isBusy == true {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                sessionWaiters[sessionID, default: []].append(cont)
            }
            if Task.isCancelled {
                throw ProviderClientError.cancelled
            }
        }

        let requestedConfig = AntigravityWorkerConfig(
            executablePath: executablePath,
            model: provider.model,
            workingDirectory: workingDirectory,
            conversationID: savedConversationID,
            harnessSignature: provider.harness.cliLaunchSignature
        )

        var didAttemptBrokenPipeRetry = false
        var didAttemptStaleConversationFallback = false
        var activeConfig = requestedConfig

        while true {
            if Task.isCancelled {
                throw ProviderClientError.cancelled
            }

            let worker: AntigravityWorkerProcess
            let reusedWarmWorker: Bool

            if var existing = entries[sessionID],
               existing.worker.isRunning,
               activeConfig.matchesLiveWorker(existing.config) {
                existing.idleTask?.cancel()
                existing.idleTask = nil
                existing.isBusy = true
                existing.lastUsedAt = Date()
                entries[sessionID] = existing
                worker = existing.worker
                reusedWarmWorker = true
                onStatus?("Continuing \(provider.name) session…")
            } else {
                if let stale = entries.removeValue(forKey: sessionID) {
                    stale.idleTask?.cancel()
                    stale.worker.closeGracefully()
                }
                evictExcessIdleWorkers()

                let isResuming = activeConfig.conversationID != nil
                onStatus?(isResuming ? "Resuming \(provider.name) conversation…" : "Launching \(provider.name)…")

                let spawned = makeWorker(provider: provider, config: activeConfig)
                entries[sessionID] = WorkerEntry(
                    worker: spawned,
                    config: activeConfig,
                    isBusy: true,
                    lastUsedAt: Date(),
                    idleTask: nil
                )

                do {
                    let capturedCID = try await spawned.startAndWaitForInit(
                        timeoutSeconds: initTimeoutSeconds,
                        onStatus: onStatus,
                        onConversationID: onConversationID
                    )
                    if var entry = entries[sessionID], entry.worker === spawned {
                        if let capturedCID, !capturedCID.isEmpty {
                            entry.config.conversationID = capturedCID
                            activeConfig.conversationID = capturedCID
                        }
                        entries[sessionID] = entry
                    }
                    worker = spawned
                    reusedWarmWorker = false
                } catch AntigravityWorkerError.conversationNotFound {
                    cleanupDeadWorker(spawned, sessionID: sessionID)
                    if activeConfig.conversationID != nil && !didAttemptStaleConversationFallback {
                        didAttemptStaleConversationFallback = true
                        activeConfig.conversationID = nil
                        onStatus?("Saved Antigravity conversation not found — starting fresh session…")
                        continue
                    }
                    resumeNextWaiter(for: sessionID)
                    throw ProviderClientError.processError(1, "Antigravity conversation not found.")
                } catch AntigravityWorkerError.initTimeout {
                    cleanupDeadWorker(spawned, sessionID: sessionID)
                    resumeNextWaiter(for: sessionID)
                    throw ProviderClientError.processError(1, "Timed out waiting for Antigravity CLI to initialize.")
                } catch {
                    cleanupDeadWorker(spawned, sessionID: sessionID)
                    resumeNextWaiter(for: sessionID)
                    throw error
                }
            }

            // Decide whether to send the compact continuation prompt or full bootstrap prompt.
            let canUseContinuation = !didAttemptStaleConversationFallback
                && (reusedWarmWorker || activeConfig.conversationID != nil)
                && continuationPrompt != nil
                && !(continuationPrompt?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            let promptToSend = canUseContinuation ? (continuationPrompt ?? bootstrapPrompt) : bootstrapPrompt

            do {
                let output = try await worker.sendTurn(
                    promptContent: promptToSend,
                    onStatus: onStatus,
                    onDelta: onDelta,
                    onConversationID: onConversationID
                )

                markTurnFinished(worker: worker, sessionID: sessionID)
                resumeNextWaiter(for: sessionID)
                return output
            } catch AntigravityWorkerError.workerClosedBeforeTurnStart(let detail) {
                cleanupDeadWorker(worker, sessionID: sessionID)
                // If a warm worker died while idle (or before producing output), respawn with `--conversation` once.
                if reusedWarmWorker && !didAttemptBrokenPipeRetry {
                    didAttemptBrokenPipeRetry = true
                    if let knownCID = worker.conversationID, !knownCID.isEmpty {
                        activeConfig.conversationID = knownCID
                    }
                    onStatus?("Reconnecting \(provider.name) session…")
                    continue
                }
                resumeNextWaiter(for: sessionID)
                throw ProviderClientError.processError(1, detail)
            } catch AntigravityWorkerError.conversationNotFound(let detail) {
                cleanupDeadWorker(worker, sessionID: sessionID)
                if activeConfig.conversationID != nil && !didAttemptStaleConversationFallback {
                    didAttemptStaleConversationFallback = true
                    activeConfig.conversationID = nil
                    onStatus?("Saved Antigravity conversation not found — starting fresh session…")
                    continue
                }
                resumeNextWaiter(for: sessionID)
                throw ProviderClientError.processError(1, detail)
            } catch {
                cleanupDeadWorker(worker, sessionID: sessionID)
                resumeNextWaiter(for: sessionID)
                throw error
            }
        }
    }

    // MARK: - Internal Helpers

    private func makeWorker(
        provider: AIProviderConfig,
        config: AntigravityWorkerConfig
    ) -> AntigravityWorkerProcess {
        let args = LocalCLIProviderClient.buildAntigravityPersistentArguments(
            provider: provider,
            conversationID: config.conversationID
        )
        var env = LocalProviderDetector.enhancedEnvironment()
        env["NO_COLOR"] = "1"
        for (k, v) in provider.harness.environmentVariables where !k.isEmpty {
            env[k] = v
        }
        return AntigravityWorkerProcess(
            config: config,
            arguments: args,
            environment: env,
            registry: processRegistry
        )
    }

    private func markTurnFinished(worker: AntigravityWorkerProcess, sessionID: UUID) {
        guard var entry = entries[sessionID], entry.worker === worker else { return }
        if !worker.isRunning {
            entries.removeValue(forKey: sessionID)
            return
        }
        entry.isBusy = false
        entry.lastUsedAt = Date()
        if let cid = worker.conversationID, !cid.isEmpty {
            entry.config.conversationID = cid
        }
        entry.idleTask?.cancel()
        if idleTimeoutSeconds > 0 {
            let timeoutNS = UInt64(max(0.05, idleTimeoutSeconds) * 1_000_000_000)
            entry.idleTask = Task { [weak self, weak worker] in
                try? await Task.sleep(nanoseconds: timeoutNS)
                guard !Task.isCancelled, let self, let worker else { return }
                await self.reapIfIdle(sessionID: sessionID, expectedWorker: worker)
            }
        }
        entries[sessionID] = entry
    }

    private func reapIfIdle(sessionID: UUID, expectedWorker: AntigravityWorkerProcess) {
        guard let entry = entries[sessionID],
              entry.worker === expectedWorker,
              !entry.isBusy else {
            return
        }
        entries.removeValue(forKey: sessionID)
        entry.worker.closeGracefully()
    }

    private func cleanupDeadWorker(_ worker: AntigravityWorkerProcess, sessionID: UUID) {
        worker.terminateImmediately()
        if let entry = entries[sessionID], entry.worker === worker {
            entry.idleTask?.cancel()
            entries.removeValue(forKey: sessionID)
        }
    }

    private func evictExcessIdleWorkers() {
        let idleEntries = entries
            .filter { !$0.value.isBusy }
            .sorted { $0.value.lastUsedAt < $1.value.lastUsedAt }

        // Keep at most (maxIdleWorkers - 1) existing idle workers before spawning a new one.
        let allowedExistingIdle = max(0, maxIdleWorkers - 1)
        guard idleEntries.count > allowedExistingIdle else { return }

        let overflow = idleEntries.count - allowedExistingIdle
        for (sid, entry) in idleEntries.prefix(overflow) {
            entry.idleTask?.cancel()
            entries.removeValue(forKey: sid)
            entry.worker.closeGracefully()
        }
    }

    private func resumeNextWaiter(for sessionID: UUID) {
        guard var queue = sessionWaiters[sessionID], !queue.isEmpty else {
            sessionWaiters.removeValue(forKey: sessionID)
            return
        }
        let next = queue.removeFirst()
        if queue.isEmpty {
            sessionWaiters.removeValue(forKey: sessionID)
        } else {
            sessionWaiters[sessionID] = queue
        }
        next.resume()
    }
}
