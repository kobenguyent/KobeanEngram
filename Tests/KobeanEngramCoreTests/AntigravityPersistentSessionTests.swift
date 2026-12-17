import Foundation
import Testing
@testable import KobeanEngramCore

@Suite("Antigravity Persistent Sessions and Worker Pool")
struct AntigravityPersistentSessionTests {

    private final class LockedBox<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var value: T

        init(_ value: T) {
            self.value = value
        }

        func withLock<R>(_ body: (inout T) -> R) -> R {
            lock.lock()
            defer { lock.unlock() }
            return body(&value)
        }
    }

    /// Creates a fast, deterministic mock `agy` executable in a temporary directory that speaks the exact
    /// `agy --input-format stream-json --output-format stream-json` NDJSON protocol (and one-shot `-p` mode).
    private func makeMockAgyExecutable(in tempDir: URL) throws -> URL {
        let scriptURL = tempDir.appendingPathComponent("mock-agy.py")
        let script = """
        #!/usr/bin/env python3
        import json, os, sys, time, uuid

        args = sys.argv[1:]
        def flag_value(name):
            if name in args:
                idx = args.index(name)
                if idx + 1 < len(args):
                    return args[idx + 1]
            return ""

        conv_arg = flag_value("--conversation")
        model_arg = flag_value("--model")
        prompt_arg = flag_value("-p")
        input_fmt = flag_value("--input-format")
        cwd = os.getcwd()
        pid = os.getpid()

        # Simulate deleted / unknown conversation ID just like real `agy`
        if conv_arg == "deleted-conv-999":
            sys.stderr.write(f'error: conversation "{conv_arg}" not found\\n')
            sys.stderr.flush()
            err_evt = {
                "event": "result",
                "result": {
                    "conversation_id": conv_arg,
                    "status": "ERROR",
                    "response": "",
                    "error": f'conversation "{conv_arg}" not found',
                    "duration_seconds": 0.001,
                    "num_turns": 0,
                }
            }
            sys.stdout.write(json.dumps(err_evt) + "\\n")
            sys.stdout.flush()
            sys.exit(1)

        cid = conv_arg if conv_arg else f"conv-{uuid.uuid4().hex[:8]}"

        def emit_json(obj):
            sys.stdout.write(json.dumps(obj, ensure_ascii=False) + "\\n")
            sys.stdout.flush()

        # Emit init once on process boot
        emit_json({
            "event": "init",
            "conversation_id": cid,
            "init": {"cwd": cwd, "model": model_arg}
        })

        # One-shot `-p` mode (used by ephemeral tasks like distillation)
        if prompt_arg and input_fmt != "stream-json":
            reply = f"ONESHOT|pid={pid}|cid={cid}|prompt={prompt_arg}"
            emit_json({
                "event": "step_update",
                "step_update": {
                    "conversation_id": cid,
                    "step_index": 1,
                    "state": "ACTIVE",
                    "step_type": "agent_response",
                    "text_delta": reply
                }
            })
            emit_json({
                "event": "result",
                "result": {
                    "conversation_id": cid,
                    "status": "SUCCESS",
                    "response": reply,
                    "duration_seconds": 0.05,
                    "num_turns": 1
                }
            })
            sys.exit(0)

        # Persistent `--input-format stream-json` loop
        turn_num = 0
        for raw_line in sys.stdin:
            raw_line = raw_line.strip()
            if not raw_line:
                continue
            turn_num += 1
            msg = json.loads(raw_line)
            content = msg.get("message", {}).get("content", "")

            if "SLOW_TURN" in content:
                emit_json({
                    "event": "step_update",
                    "step_update": {
                        "conversation_id": cid,
                        "step_index": turn_num,
                        "state": "ACTIVE",
                        "step_type": "tool",
                        "tool_name": "run_command",
                        "tool_info": {"parameters": {"toolSummary": "Waiting for cancel"}}
                    }
                })
                time.sleep(15.0)

            if "UTF8_SPLIT_TEST" in content:
                # Write a line containing multi-byte UTF-8 characters split mid-character across flushes
                payload = json.dumps({
                    "event": "step_update",
                    "step_update": {
                        "conversation_id": cid,
                        "step_index": turn_num,
                        "state": "ACTIVE",
                        "step_type": "agent_response",
                        "text_delta": "🚀 Café 日本語"
                    }
                }, ensure_ascii=False).encode("utf-8") + b"\\n"
                mid = payload.find("🚀".encode("utf-8")) + 2
                os.write(1, payload[:mid])
                time.sleep(0.02)
                os.write(1, payload[mid:])
                emit_json({
                    "event": "result",
                    "result": {
                        "conversation_id": cid,
                        "status": "SUCCESS",
                        "response": "🚀 Café 日本語",
                        "duration_seconds": 0.05,
                        "num_turns": turn_num
                    }
                })
                continue

            reply_meta = json.dumps({
                "pid": pid,
                "turn": turn_num,
                "cid": cid,
                "resumed_arg": conv_arg,
                "model": model_arg,
                "cwd": os.path.realpath(cwd),
                "prompt": content
            }, ensure_ascii=False)

            emit_json({
                "event": "step_update",
                "step_update": {
                    "conversation_id": cid,
                    "step_index": turn_num,
                    "state": "ACTIVE",
                    "step_type": "agent_response",
                    "text_delta": reply_meta
                }
            })
            emit_json({
                "event": "result",
                "result": {
                    "conversation_id": cid,
                    "status": "SUCCESS",
                    "response": reply_meta,
                    "duration_seconds": 0.05,
                    "num_turns": turn_num
                }
            })
        """
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        return scriptURL
    }

    private func decodeMeta(_ jsonString: String) throws -> [String: Any] {
        let data = try #require(jsonString.data(using: .utf8))
        let obj = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return obj
    }

    @Test("Stream-JSON parser extracts conversation IDs, errors, and persistent CLI arguments")
    func streamJSONParsingAndArguments() {
        let initLine = #"{"event":"init","conversation_id":"conv-abc-123","init":{"cwd":"/Users/dev"}}"#
        let parsedInit = LocalCLIProviderClient.parseAntigravityRawLine(initLine)
        #expect(parsedInit.kind == .initEvent(conversationID: "conv-abc-123"))
        #expect(parsedInit.events == [.conversationID("conv-abc-123"), .status("Connected to Antigravity agent…")])

        let errorResultLine = #"{"event":"result","result":{"conversation_id":"conv-missing","status":"ERROR","response":"","error":"conversation \"conv-missing\" not found"}}"#
        let parsedErr = LocalCLIProviderClient.parseAntigravityRawLine(errorResultLine)
        #expect(parsedErr.events.contains(.conversationID("conv-missing")))
        #expect(parsedErr.events.contains(.turnError(#"conversation "conv-missing" not found"#)))

        let provider = AIProviderConfig(name: "Antigravity CLI", kind: .antigravityCLI, model: "gemini-4-neon-high")
        let persistentArgs = LocalCLIProviderClient.buildAntigravityPersistentArguments(
            provider: provider,
            conversationID: "conv-abc-123"
        )
        #expect(persistentArgs == [
            "--input-format", "stream-json",
            "--output-format", "stream-json",
            "--disable-slash-commands",
            "--model", "gemini-4-neon-high",
            "--conversation", "conv-abc-123"
        ])

        let oneShotWithConv = LocalCLIProviderClient.buildInvocation(
            provider: provider,
            executablePath: "/usr/local/bin/agy",
            combinedPrompt: "PROMPT",
            userPrompt: "Hi",
            conversationID: "conv-abc-123"
        )
        #expect(oneShotWithConv.arguments == [
            "--output-format", "stream-json",
            "--disable-slash-commands",
            "--model", "gemini-4-neon-high",
            "--conversation", "conv-abc-123",
            "-p", "PROMPT"
        ])

        let encoded = LocalCLIProviderClient.encodeAntigravityUserTurnLine("Line 1\nLine 2")
        #expect(encoded != nil)
        if let encoded, let str = String(data: encoded, encoding: .utf8) {
            #expect(str.hasSuffix("\n"))
            let withoutTrailingNL = String(str.dropLast())
            #expect(!withoutTrailingNL.contains("\n"))
            let obj = try? JSONSerialization.jsonObject(with: Data(withoutTrailingNL.utf8)) as? [String: Any]
            #expect(obj?["event"] as? String == "user")
            let msg = obj?["message"] as? [String: Any]
            #expect(msg?["content"] as? String == "Line 1\nLine 2")
        }
    }

    @Test("ChatSession decodes legacy JSON cleanly and persists Antigravity conversation metadata")
    func chatSessionCodableCompatibility() throws {
        let legacyJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "title": "Legacy Session",
          "createdAt": "2026-12-16T10:00:00Z",
          "updatedAt": "2026-12-16T10:05:00Z",
          "workingDirectory": "/tmp",
          "projectTag": "demo",
          "activeProviderID": "provider-antigravity-cli",
          "messages": []
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decodedLegacy = try decoder.decode(ChatSession.self, from: Data(legacyJSON.utf8))
        #expect(decodedLegacy.antigravityConversationID == nil)
        #expect(decodedLegacy.antigravityLastSyncedMessageID == nil)

        var session = decodedLegacy
        let syncedID = UUID()
        session.antigravityConversationID = "conv-persisted-42"
        session.antigravityLastSyncedMessageID = syncedID

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let roundTripData = try encoder.encode(session)
        let roundTripped = try decoder.decode(ChatSession.self, from: roundTripData)
        #expect(roundTripped.antigravityConversationID == "conv-persisted-42")
        #expect(roundTripped.antigravityLastSyncedMessageID == syncedID)
    }

    @Test("Continuation prompt stays minimal when synced and bridges intervening providers and new engrams")
    func continuationPromptComposition() {
        let m1 = ChatMessage(role: .user, content: "Initial question")
        let m2 = ChatMessage(role: .assistant, content: "Antigravity answer", providerName: "Antigravity CLI")

        let currentTranscriptHit = RecallHit(
            chunk: EngramChunk(
                id: "c1",
                relativePath: "sessions/current-session.md",
                documentTitle: "Current Session",
                sectionHeading: "Turn 1",
                tier: .session,
                text: "Echo of current session",
                tags: [],
                wikilinks: [],
                pinned: false,
                timestamp: Date()
            ),
            bm25Score: 1,
            normalizedBM25: 1,
            recencyScore: 1,
            combinedScore: 0.9
        )
        let alreadySeenTopicHit = RecallHit(
            chunk: EngramChunk(
                id: "c2",
                relativePath: "topics/teamora.md",
                documentTitle: "Teamora",
                sectionHeading: "Domains",
                tier: .semantic,
                text: "Already sent on turn 1",
                tags: ["teamora"],
                wikilinks: [],
                pinned: false,
                timestamp: Date()
            ),
            bm25Score: 0.8,
            normalizedBM25: 0.8,
            recencyScore: 1,
            combinedScore: 0.8
        )

        // Fully synced with no intervening messages and no unseen engrams -> bare user prompt
        let minimal = LocalCLIProviderClient.composeAntigravityContinuationPrompt(
            userPrompt: "Now run the tests",
            priorHistory: [m1, m2],
            lastSyncedMessageID: m2.id,
            recallHits: [currentTranscriptHit, alreadySeenTopicHit],
            sessionTranscriptPath: "sessions/current-session.md",
            previouslyRecalledPaths: ["topics/teamora.md"]
        )
        #expect(minimal == "Now run the tests")

        // Now add an intervening Claude turn and a newly cue-recalled topic
        let m3 = ChatMessage(role: .user, content: "Ask Claude about Ceptra")
        let m4 = ChatMessage(role: .assistant, content: "Claude suggested SwiftData", providerName: "Claude Code CLI")
        let newTopicHit = RecallHit(
            chunk: EngramChunk(
                id: "c3",
                relativePath: "topics/ceptra.md",
                documentTitle: "Ceptra",
                sectionHeading: "Storage",
                tier: .semantic,
                text: "Ceptra uses SQLite FTS5 for local history.",
                tags: ["ceptra"],
                wikilinks: [],
                pinned: false,
                timestamp: Date()
            ),
            bm25Score: 0.9,
            normalizedBM25: 0.9,
            recencyScore: 1,
            combinedScore: 0.85
        )

        let bridged = LocalCLIProviderClient.composeAntigravityContinuationPrompt(
            userPrompt: "Apply that in Ceptra",
            priorHistory: [m1, m2, m3, m4],
            lastSyncedMessageID: m2.id,
            recallHits: [currentTranscriptHit, alreadySeenTopicHit, newTopicHit],
            sessionTranscriptPath: "sessions/current-session.md",
            previouslyRecalledPaths: ["topics/teamora.md"]
        )
        #expect(bridged.contains("INTERVENING SESSION MESSAGES"))
        #expect(bridged.contains("Claude Code CLI: Claude suggested SwiftData"))
        #expect(!bridged.contains("Initial question"))
        #expect(bridged.contains("topics/ceptra.md"))
        #expect(!bridged.contains("topics/teamora.md"))
        #expect(!bridged.contains("sessions/current-session.md"))
        #expect(bridged.contains("User Request:\nApply that in Ceptra"))
    }

    @Test("Persistent pool reuses one worker PID across turns and streams multi-byte UTF-8 safely")
    func persistentPoolReusesWorkerAcrossTurns() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("agy-pool-reuse-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mockAgy = try makeMockAgyExecutable(in: tempDir)
        let pool = AntigravitySessionPool(idleTimeoutSeconds: 60, maxIdleWorkers: 4)
        let client = LocalCLIProviderClient(antigravityPool: pool)
        defer { client.shutdownAllSync() }

        let sessionID = UUID()
        let provider = AIProviderConfig(
            id: "provider-antigravity-cli",
            name: "Antigravity CLI",
            kind: .antigravityCLI,
            model: "gemini-4-neon-high",
            executablePath: mockAgy.path
        )

        let capturedCIDs = LockedBox<[String]>([])
        let req1 = ProviderTurnRequest(
            provider: provider,
            apiKey: nil,
            systemPrompt: "STANDING MEMORY BLOCK",
            history: [],
            userPrompt: "First turn",
            workingDirectory: tempDir.path,
            sessionID: sessionID
        )
        let out1 = try await client.stream(
            request: req1,
            onDelta: { _ in },
            onConversationID: { cid in capturedCIDs.withLock { $0.append(cid) } }
        )
        let meta1 = try decodeMeta(out1)
        let pid1 = try #require(meta1["pid"] as? Int)
        let cid1 = try #require(meta1["cid"] as? String)
        #expect(meta1["turn"] as? Int == 1)
        #expect((meta1["prompt"] as? String)?.contains("STANDING MEMORY BLOCK") == true)
        #expect(capturedCIDs.withLock { $0 } == [cid1])
        #expect(await pool.activeWorkerCount() == 1)

        // Turn 2 on the same session should reuse the exact same warm PID and send only continuationPrompt
        let req2 = ProviderTurnRequest(
            provider: provider,
            apiKey: nil,
            systemPrompt: "STANDING MEMORY BLOCK",
            history: [],
            userPrompt: "Second turn",
            workingDirectory: tempDir.path,
            sessionID: sessionID,
            externalConversationID: cid1,
            continuationUserPrompt: "Compact follow-up turn 2"
        )
        let out2 = try await client.stream(
            request: req2,
            onDelta: { _ in },
            onConversationID: { cid in capturedCIDs.withLock { $0.append(cid) } }
        )
        let meta2 = try decodeMeta(out2)
        #expect(meta2["pid"] as? Int == pid1)
        #expect(meta2["turn"] as? Int == 2)
        #expect(meta2["cid"] as? String == cid1)
        #expect(meta2["prompt"] as? String == "Compact follow-up turn 2")

        // Turn 3 tests UTF-8 multi-byte character split across stdout chunks on the same warm worker
        let streamedChunks = LockedBox<String>("")
        let req3 = ProviderTurnRequest(
            provider: provider,
            apiKey: nil,
            systemPrompt: "STANDING MEMORY BLOCK",
            history: [],
            userPrompt: "UTF8_SPLIT_TEST",
            workingDirectory: tempDir.path,
            sessionID: sessionID,
            externalConversationID: cid1,
            continuationUserPrompt: "UTF8_SPLIT_TEST"
        )
        let out3 = try await client.stream(
            request: req3,
            onDelta: { delta in streamedChunks.withLock { $0 += delta } }
        )
        #expect(out3 == "🚀 Café 日本語")
        #expect(streamedChunks.withLock { $0 } == "🚀 Café 日本語")

        await client.shutdownAll()
    }

    @Test("Pool respawns with --conversation when model or workingDirectory changes")
    func poolRespawnsOnModelAndCwdChange() async throws {
        let baseDir = FileManager.default.temporaryDirectory.appendingPathComponent("agy-pool-respawn-\(UUID().uuidString)", isDirectory: true)
        let dirA = baseDir.appendingPathComponent("projA", isDirectory: true)
        let dirB = baseDir.appendingPathComponent("projB", isDirectory: true)
        try FileManager.default.createDirectory(at: dirA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dirB, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: baseDir) }

        let mockAgy = try makeMockAgyExecutable(in: baseDir)
        let pool = AntigravitySessionPool(idleTimeoutSeconds: 60, maxIdleWorkers: 4)
        let client = LocalCLIProviderClient(antigravityPool: pool)
        defer { client.shutdownAllSync() }

        let sessionID = UUID()
        var provider = AIProviderConfig(
            id: "provider-antigravity-cli",
            name: "Antigravity CLI",
            kind: .antigravityCLI,
            model: "gemini-4-neon-high",
            executablePath: mockAgy.path
        )

        let out1 = try await client.stream(
            request: ProviderTurnRequest(
                provider: provider,
                apiKey: nil,
                systemPrompt: "SYS",
                history: [],
                userPrompt: "Turn 1",
                workingDirectory: dirA.path,
                sessionID: sessionID
            ),
            onDelta: { _ in }
        )
        let meta1 = try decodeMeta(out1)
        let pid1 = try #require(meta1["pid"] as? Int)
        let cid = try #require(meta1["cid"] as? String)

        // Change model -> must respawn with new PID AND `--conversation <cid>`
        provider.model = "claude-opus-5-5-high"
        let out2 = try await client.stream(
            request: ProviderTurnRequest(
                provider: provider,
                apiKey: nil,
                systemPrompt: "SYS",
                history: [],
                userPrompt: "Turn 2",
                workingDirectory: dirA.path,
                sessionID: sessionID,
                externalConversationID: cid,
                continuationUserPrompt: "Turn 2 compact"
            ),
            onDelta: { _ in }
        )
        let meta2 = try decodeMeta(out2)
        let pid2 = try #require(meta2["pid"] as? Int)
        #expect(pid2 != pid1)
        #expect(meta2["resumed_arg"] as? String == cid)
        #expect(meta2["model"] as? String == "claude-opus-5-5-high")
        #expect(meta2["prompt"] as? String == "Turn 2 compact")

        // Change workingDirectory -> must respawn with new PID in dirB AND `--conversation <cid>`
        let out3 = try await client.stream(
            request: ProviderTurnRequest(
                provider: provider,
                apiKey: nil,
                systemPrompt: "SYS",
                history: [],
                userPrompt: "Turn 3",
                workingDirectory: dirB.path,
                sessionID: sessionID,
                externalConversationID: cid,
                continuationUserPrompt: "Turn 3 compact"
            ),
            onDelta: { _ in }
        )
        let meta3 = try decodeMeta(out3)
        let pid3 = try #require(meta3["pid"] as? Int)
        #expect(pid3 != pid2)
        #expect(meta3["resumed_arg"] as? String == cid)
        let reportedCwd = try #require(meta3["cwd"] as? String)
        #expect(URL(fileURLWithPath: reportedCwd).resolvingSymlinksInPath().path == dirB.resolvingSymlinksInPath().path)

        await client.shutdownAll()
    }

    @Test("Deleted or stale conversation ID automatically falls back to fresh session with full bootstrap prompt")
    func staleConversationFallsBackToBootstrap() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("agy-pool-fallback-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mockAgy = try makeMockAgyExecutable(in: tempDir)
        let pool = AntigravitySessionPool(idleTimeoutSeconds: 60, maxIdleWorkers: 4)
        let client = LocalCLIProviderClient(antigravityPool: pool)
        defer { client.shutdownAllSync() }

        let provider = AIProviderConfig(
            id: "provider-antigravity-cli",
            name: "Antigravity CLI",
            kind: .antigravityCLI,
            model: "default",
            executablePath: mockAgy.path
        )

        let reportedCID = LockedBox<String?>(nil)
        let out = try await client.stream(
            request: ProviderTurnRequest(
                provider: provider,
                apiKey: nil,
                systemPrompt: "FULL_MEMORY_BOOTSTRAP_MARKER",
                history: [],
                userPrompt: "Resume please",
                workingDirectory: tempDir.path,
                sessionID: UUID(),
                externalConversationID: "deleted-conv-999",
                continuationUserPrompt: "COMPACT_CONTINUATION_ONLY"
            ),
            onDelta: { _ in },
            onConversationID: { cid in reportedCID.withLock { $0 = cid } }
        )

        let meta = try decodeMeta(out)
        let freshCID = try #require(meta["cid"] as? String)
        #expect(freshCID != "deleted-conv-999")
        #expect(meta["resumed_arg"] as? String == "")
        #expect((meta["prompt"] as? String)?.contains("FULL_MEMORY_BOOTSTRAP_MARKER") == true)
        #expect(reportedCID.withLock { $0 } == freshCID)

        await client.shutdownAll()
    }

    @Test("Idle timeout reaps inactive worker and next turn respawns seamlessly with --conversation")
    func idleTimeoutEvictionAndResume() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("agy-pool-idle-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mockAgy = try makeMockAgyExecutable(in: tempDir)
        let pool = AntigravitySessionPool(idleTimeoutSeconds: 0.25, maxIdleWorkers: 4)
        let client = LocalCLIProviderClient(antigravityPool: pool)
        defer { client.shutdownAllSync() }

        let sessionID = UUID()
        let provider = AIProviderConfig(
            id: "provider-antigravity-cli",
            name: "Antigravity CLI",
            kind: .antigravityCLI,
            model: "default",
            executablePath: mockAgy.path
        )

        let out1 = try await client.stream(
            request: ProviderTurnRequest(
                provider: provider,
                apiKey: nil,
                systemPrompt: "SYS",
                history: [],
                userPrompt: "Hello",
                workingDirectory: tempDir.path,
                sessionID: sessionID
            ),
            onDelta: { _ in }
        )
        let meta1 = try decodeMeta(out1)
        let pid1 = try #require(meta1["pid"] as? Int)
        let cid = try #require(meta1["cid"] as? String)
        #expect(await pool.activeWorkerCount() == 1)

        // Wait past idle timeout so reaper closes stdin and removes worker
        try await Task.sleep(nanoseconds: 650_000_000)
        #expect(await pool.activeWorkerCount() == 0)

        // Next turn respawns a new PID with `--conversation <cid>`
        let out2 = try await client.stream(
            request: ProviderTurnRequest(
                provider: provider,
                apiKey: nil,
                systemPrompt: "SYS",
                history: [],
                userPrompt: "Still here?",
                workingDirectory: tempDir.path,
                sessionID: sessionID,
                externalConversationID: cid,
                continuationUserPrompt: "Still here?"
            ),
            onDelta: { _ in }
        )
        let meta2 = try decodeMeta(out2)
        let pid2 = try #require(meta2["pid"] as? Int)
        #expect(pid2 != pid1)
        #expect(meta2["resumed_arg"] as? String == cid)

        await client.shutdownAll()
    }

    @Test("Cancelling an active turn terminates the worker and allows next turn to resume conversation")
    func cancellationTerminatesWorkerAndResumesNextTurn() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("agy-pool-cancel-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mockAgy = try makeMockAgyExecutable(in: tempDir)
        let pool = AntigravitySessionPool(idleTimeoutSeconds: 60, maxIdleWorkers: 4)
        let client = LocalCLIProviderClient(antigravityPool: pool)
        defer { client.shutdownAllSync() }

        let sessionID = UUID()
        let provider = AIProviderConfig(
            id: "provider-antigravity-cli",
            name: "Antigravity CLI",
            kind: .antigravityCLI,
            model: "default",
            executablePath: mockAgy.path
        )

        let capturedCID = LockedBox<String?>(nil)
        let slowTask = Task<String, Error> {
            try await client.stream(
                request: ProviderTurnRequest(
                    provider: provider,
                    apiKey: nil,
                    systemPrompt: "SYS",
                    history: [],
                    userPrompt: "SLOW_TURN",
                    workingDirectory: tempDir.path,
                    sessionID: sessionID
                ),
                onDelta: { _ in },
                onConversationID: { cid in capturedCID.withLock { $0 = cid } }
            )
        }

        // Wait until init emitted the conversation ID and worker is running
        for _ in 0..<40 {
            if capturedCID.withLock({ $0 }) != nil {
                break
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let savedCID = try #require(capturedCID.withLock { $0 })
        slowTask.cancel()

        do {
            _ = try await slowTask.value
            Issue.record("Expected cancelled turn to throw")
        } catch ProviderClientError.cancelled {
            // Expected
        } catch is CancellationError {
            // Also acceptable
        }

        try await Task.sleep(nanoseconds: 150_000_000)
        #expect(await pool.activeWorkerCount() == 0)

        // Follow-up turn respawns cleanly with `--conversation <savedCID>`
        let out2 = try await client.stream(
            request: ProviderTurnRequest(
                provider: provider,
                apiKey: nil,
                systemPrompt: "SYS",
                history: [],
                userPrompt: "After cancel",
                workingDirectory: tempDir.path,
                sessionID: sessionID,
                externalConversationID: savedCID
            ),
            onDelta: { _ in }
        )
        let meta2 = try decodeMeta(out2)
        #expect(meta2["resumed_arg"] as? String == savedCID)

        await client.shutdownAll()
    }

    @Test("Pool enforces maxIdleWorkers LRU cap and keeps ephemeral sessionID==nil calls out of pool")
    func lruCapAndEphemeralIsolation() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("agy-pool-lru-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mockAgy = try makeMockAgyExecutable(in: tempDir)
        let pool = AntigravitySessionPool(idleTimeoutSeconds: 60, maxIdleWorkers: 2)
        let client = LocalCLIProviderClient(antigravityPool: pool)
        defer { client.shutdownAllSync() }

        let provider = AIProviderConfig(
            id: "provider-antigravity-cli",
            name: "Antigravity CLI",
            kind: .antigravityCLI,
            model: "default",
            executablePath: mockAgy.path
        )

        // Ephemeral call (sessionID == nil, like /distill) uses one-shot mode and does not create a pool worker
        let ephemeralOut = try await client.stream(
            request: ProviderTurnRequest(
                provider: provider,
                apiKey: nil,
                systemPrompt: "Distill",
                history: [],
                userPrompt: "Summarize",
                workingDirectory: tempDir.path,
                sessionID: nil
            ),
            onDelta: { _ in }
        )
        #expect(ephemeralOut.hasPrefix("ONESHOT|"))
        #expect(await pool.activeWorkerCount() == 0)

        // Spawn 3 distinct sessions with maxIdleWorkers == 2 -> oldest session A should be evicted
        let sA = UUID()
        let sB = UUID()
        let sC = UUID()
        for sid in [sA, sB, sC] {
            _ = try await client.stream(
                request: ProviderTurnRequest(
                    provider: provider,
                    apiKey: nil,
                    systemPrompt: "SYS",
                    history: [],
                    userPrompt: "Hi",
                    workingDirectory: tempDir.path,
                    sessionID: sid
                ),
                onDelta: { _ in }
            )
        }

        try await Task.sleep(nanoseconds: 150_000_000)
        #expect(await pool.activeWorkerCount() == 2)
        #expect(await pool.workerPID(for: sA) == nil)
        #expect(await pool.workerPID(for: sB) != nil)
        #expect(await pool.workerPID(for: sC) != nil)

        client.shutdownAllSync()
        try await Task.sleep(nanoseconds: 150_000_000)
        #expect(await pool.activeWorkerCount() == 0)
    }

    @Test("Pool transparently recovers and resumes with --conversation if an idle worker crashes externally")
    func deadIdleWorkerTransparentRecovery() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("agy-pool-crash-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mockAgy = try makeMockAgyExecutable(in: tempDir)
        let pool = AntigravitySessionPool(idleTimeoutSeconds: 60, maxIdleWorkers: 4)
        let client = LocalCLIProviderClient(antigravityPool: pool)
        defer { client.shutdownAllSync() }

        let sessionID = UUID()
        let provider = AIProviderConfig(
            id: "provider-antigravity-cli",
            name: "Antigravity CLI",
            kind: .antigravityCLI,
            model: "default",
            executablePath: mockAgy.path
        )

        let out1 = try await client.stream(
            request: ProviderTurnRequest(
                provider: provider,
                apiKey: nil,
                systemPrompt: "SYS",
                history: [],
                userPrompt: "Before crash",
                workingDirectory: tempDir.path,
                sessionID: sessionID
            ),
            onDelta: { _ in }
        )
        let meta1 = try decodeMeta(out1)
        let pid1 = try #require(meta1["pid"] as? Int)
        let cid = try #require(meta1["cid"] as? String)

        // Simulate external crash (SIGKILL) of the idle worker subprocess
        _ = kill(Int32(pid1), SIGKILL)
        try await Task.sleep(nanoseconds: 150_000_000)

        // Next turn should transparently respawn with `--conversation <cid>` and succeed
        let out2 = try await client.stream(
            request: ProviderTurnRequest(
                provider: provider,
                apiKey: nil,
                systemPrompt: "SYS",
                history: [],
                userPrompt: "After crash",
                workingDirectory: tempDir.path,
                sessionID: sessionID,
                externalConversationID: cid,
                continuationUserPrompt: "After crash"
            ),
            onDelta: { _ in }
        )
        let meta2 = try decodeMeta(out2)
        let pid2 = try #require(meta2["pid"] as? Int)
        #expect(pid2 != pid1)
        #expect(meta2["resumed_arg"] as? String == cid)
        #expect(meta2["prompt"] as? String == "After crash")

        await client.shutdownAll()
    }
}
