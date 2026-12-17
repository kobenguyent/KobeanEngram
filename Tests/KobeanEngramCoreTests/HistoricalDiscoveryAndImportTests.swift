import Foundation
import SQLite3
import Testing
@testable import KobeanEngramCore

@Suite("Historical Memory Auto-Discovery, Extraction & Redacted Import")
struct HistoricalDiscoveryAndImportTests {

    private func write(_ content: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.write(to: url, atomically: true, encoding: .utf8)
    }

    private func createFakeOpenCodeDB(at dbURL: URL, secret: String) throws {
        try FileManager.default.createDirectory(at: dbURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var db: OpaquePointer?
        #expect(sqlite3_open(dbURL.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }

        let sql = """
        CREATE TABLE session (id TEXT PRIMARY KEY, title TEXT, directory TEXT, time_created INTEGER, time_updated INTEGER);
        CREATE TABLE message (id TEXT PRIMARY KEY, session_id TEXT, time_created INTEGER, data TEXT);
        CREATE TABLE part (id TEXT PRIMARY KEY, message_id TEXT, session_id TEXT, time_created INTEGER, data TEXT);
        INSERT INTO session VALUES ('sess-oc-1', 'Migrate Payments API', '/Users/dev/Payments', 1765000000000, 1765000100000);
        INSERT INTO message VALUES ('m1', 'sess-oc-1', 1765000001000, '{"role":"user"}');
        INSERT INTO message VALUES ('m2', 'sess-oc-1', 1765000005000, '{"role":"assistant","model":{"modelID":"qwen3-coder"}}');
        INSERT INTO part VALUES ('p1', 'm1', 'sess-oc-1', 1765000001000, '{"type":"text","text":"Always retry idempotent Stripe webhooks. Key: \(secret)"}');
        INSERT INTO part VALUES ('p2', 'm2', 'sess-oc-1', 1765000005000, '{"type":"text","text":"Decision: Added exponential backoff for Stripe webhooks."}');
        """
        #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
    }

    @Test("Auto-discovers, extracts, redacts, and idempotently imports multi-provider historical memory")
    func autoDiscoverExtractRedactAndImportAllSources() throws {
        let fakeHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("KobeanEngramFakeHome-\(UUID().uuidString)", isDirectory: true)
        let vaultDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("KobeanEngramImportVault-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: fakeHome)
            try? FileManager.default.removeItem(at: vaultDir)
        }

        let syntheticSecret = "sk-" + "proj-" + "HistoricalLeakGuard1234567890abcdef"
        let syntheticEmail = "dev-history@private-org.io"

        // 1. Gemini CLI global + JSONL chat
        try write("# Gemini Rules\n- Always write idiomatic Swift 6.\n", to: fakeHome.appendingPathComponent(".gemini/GEMINI.md"))
        let geminiJSONL = """
        {"sessionId":"g1","startTime":"2026-11-10T10:00:00Z","lastUpdated":"2026-11-10T10:05:00Z"}
        {"id":"u1","timestamp":"2026-11-10T10:01:00Z","type":"user","content":[{"text":"I prefer SwiftPM builds without Xcodeproj. Secret: \(syntheticSecret)"}]}
        {"id":"a1","timestamp":"2026-11-10T10:02:00Z","type":"gemini","content":[{"text":"Decision: Configured Package.swift for macOS 14."}]}
        """
        try write(geminiJSONL, to: fakeHome.appendingPathComponent(".gemini/tmp/kobeanrest/chats/session-2026-11-10.jsonl"))

        // 2. Antigravity CLI transcript + artifact
        let agyTranscript = """
        {"step_index":0,"type":"USER_INPUT","created_at":"2026-11-12T08:00:00Z","content":"Remember that our release workflow builds universal binaries. Contact \(syntheticEmail)"}
        {"step_index":1,"type":"PLANNER_RESPONSE","created_at":"2026-11-12T08:01:00Z","response":"Fix: Updated release.yml to build arm64 + x86_64."}
        """
        try write(agyTranscript, to: fakeHome.appendingPathComponent(".gemini/antigravity-cli/brain/abcd1234-0000/.system_generated/logs/transcript.jsonl"))
        try write("# Implementation Plan\n- Decision: Use ad-hoc signing for local installs.\n", to: fakeHome.appendingPathComponent(".gemini/antigravity-cli/brain/abcd1234-0000/plan.md"))

        // 3. GitHub Copilot CLI instructions + events.jsonl
        try write("Always keep PRs small and tested.", to: fakeHome.appendingPathComponent(".copilot/copilot-instructions.md"))
        let copilotEvents = """
        {"type":"session.start","timestamp":"2026-11-14T09:00:00Z","data":{"sessionId":"c1","context":{"cwd":"/Users/dev/App"}}}
        {"type":"user.message","timestamp":"2026-11-14T09:01:00Z","data":{"content":"Fix the Keychain crash on macOS 14"}}
        {"type":"assistant.message","timestamp":"2026-11-14T09:02:00Z","data":{"content":"Fix: Delete existing SecItem before calling SecItemAdd."}}
        """
        try write(copilotEvents, to: fakeHome.appendingPathComponent(".copilot/session-state/11112222-3333/events.jsonl"))

        // 4. OpenCode SQLite DB + AGENTS.md
        try write("# OpenCode Agents\n- Prefer pure Foundation over third-party libs.", to: fakeHome.appendingPathComponent(".config/opencode/AGENTS.md"))
        try createFakeOpenCodeDB(at: fakeHome.appendingPathComponent(".local/share/opencode/opencode.db"), secret: syntheticSecret)

        // 5. Claude Code + Codex + LM Studio + Aider + Workspace Context
        try write("Use structured concurrency.", to: fakeHome.appendingPathComponent(".claude/CLAUDE.md"))
        let claudeJSONL = """
        {"type":"user","timestamp":"2026-11-15T12:00:00Z","cwd":"/Users/dev/Demo","message":{"content":"Let's use BM25 plus exponential temporal decay."}}
        {"type":"assistant","timestamp":"2026-11-15T12:01:00Z","message":{"model":"claude-sonnet-4-5","content":[{"type":"text","text":"Decision: Implemented Okapi BM25 with half-life decay."}]}}
        """
        try write(claudeJSONL, to: fakeHome.appendingPathComponent(".claude/projects/-Users-dev-Demo/sess1.jsonl"))

        let codexJSONL = """
        {"timestamp":"2026-11-16T12:00:00Z","payload":{"role":"user","content":[{"type":"input_text","text":"Add SHA256SUMS verification"}]}}
        {"timestamp":"2026-11-16T12:01:00Z","payload":{"role":"assistant","content":[{"type":"output_text","text":"Decision: Verified SHA-256 via CryptoKit."}]}}
        """
        try write(codexJSONL, to: fakeHome.appendingPathComponent(".codex/sessions/2026/11/16/rollout-1.jsonl"))

        let lmsJSON = """
        {
          "name": "Local Ollama Tuning",
          "createdAt": 1764000000000,
          "lastUsedModel": {"identifier": "gemma4"},
          "messages": [
            {"currentlySelected": 0, "versions": [{"role": "user", "content": [{"type": "text", "text": "I prefer local Gemma4 for offline coding."}]}]},
            {"currentlySelected": 0, "versions": [{"role": "assistant", "content": [{"type": "text", "text": "Great choice for Apple Silicon!"}]}]}
          ]
        }
        """
        try write(lmsJSON, to: fakeHome.appendingPathComponent(".lmstudio/conversations/1764000000000.conversation.json"))

        let aiderMD = """
        # aider chat started at 2026-11-18 14:30:00
        #### Refactor the parser to handle streaming lines
        Done! Refactored parser cleanly.
        """
        try write(aiderMD, to: fakeHome.appendingPathComponent(".aider.chat.history.md"))

        try write("# DemoApp Rules\n- Never break backward compatibility of settings.json.", to: fakeHome.appendingPathComponent("Projects/DemoApp/CLAUDE.md"))

        // Run Auto-Discovery
        let discovery = HistoricalMemoryDiscoveryService()
        let artifacts = discovery.discoverAll(homeURL: fakeHome, excludeVaultPath: vaultDir.path)

        let discoveredSources = Set(artifacts.map(\.source))
        #expect(discoveredSources.contains(.geminiCLI))
        #expect(discoveredSources.contains(.antigravityCLI))
        #expect(discoveredSources.contains(.copilotCLI))
        #expect(discoveredSources.contains(.openCodeCLI))
        #expect(discoveredSources.contains(.claudeCode))
        #expect(discoveredSources.contains(.codexCLI))
        #expect(discoveredSources.contains(.lmStudio))
        #expect(discoveredSources.contains(.aider))
        #expect(discoveredSources.contains(.workspaceContext))

        // Import all discovered artifacts into fresh vault
        let store = MarkdownVaultStore(rootURL: vaultDir)
        let importer = HistoricalMemoryImporter()
        var receipts: [String: ImportedArtifactReceipt] = [:]

        let summary = importer.importArtifacts(
            artifacts,
            into: store,
            existingReceipts: &receipts,
            redactionPolicy: RedactionPolicy(),
            options: HistoricalImportOptions(reimportExisting: false, includeInChatSidebar: true)
        )

        #expect(summary.failedCount == 0)
        #expect(summary.importedCount == artifacts.count)
        #expect(summary.topicsWritten >= 5)
        #expect(summary.sessionsWritten >= 7)
        #expect(summary.logbookEntriesWritten >= 7)
        #expect(summary.totalSensitiveItemsRedacted >= 3)
        #expect(receipts.count == artifacts.count)

        // Second pass must be idempotent (0 new imports, all skipped)
        let secondPass = importer.importArtifacts(
            artifacts,
            into: store,
            existingReceipts: &receipts,
            redactionPolicy: RedactionPolicy(),
            options: HistoricalImportOptions(reimportExisting: false)
        )
        #expect(secondPass.importedCount == 0)
        #expect(secondPass.skippedAlreadyImportedCount == artifacts.count)

        // Verify ZERO secrets leaked anywhere in the imported vault
        let enumerator = FileManager.default.enumerator(at: vaultDir, includingPropertiesForKeys: [.isRegularFileKey])!
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "md" {
            let content = try String(contentsOf: fileURL, encoding: .utf8)
            #expect(!content.contains(syntheticSecret), "Secret leaked into \(fileURL.lastPathComponent)")
            #expect(!content.contains(syntheticEmail), "Email leaked into \(fileURL.lastPathComponent)")
        }

        // Verify imported historical memories are immediately recallable via BM25 + Temporal Recall!
        let engine = TemporalRecallEngine()
        _ = try engine.rebuild(from: store)
        let recalled = engine.recall(query: "Stripe webhooks exponential backoff")
        #expect(!recalled.hits.isEmpty)
        #expect(recalled.formattedPromptBlock.contains("Stripe webhooks"))
    }

    @Test("Custom location scanner detects and extracts ChatGPT and Claude.ai conversations.json exports")
    func customLocationChatGPTAndClaudeWebExports() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("KobeanEngramExports-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let chatGPTJSON = """
        [
          {
            "id": "conv-gpt-1",
            "title": "SwiftUI Performance Tips",
            "update_time": 1765000000,
            "mapping": {
              "n1": {"message": {"author": {"role": "user"}, "create_time": 1765000001, "content": {"parts": ["How do I avoid SwiftUI list lag?"]}}},
              "n2": {"message": {"author": {"role": "assistant"}, "create_time": 1765000005, "metadata": {"model_slug": "gpt-4o"}, "content": {"parts": ["Decision: Use LazyVStack and lightweight Identifiable rows."]}}}
            }
          }
        ]
        """
        let gptFile = tmp.appendingPathComponent("chatgpt-conversations.json")
        try write(chatGPTJSON, to: gptFile)

        let claudeJSON = """
        [
          {
            "uuid": "conv-cl-1",
            "name": "macOS Keychain Auth",
            "chat_messages": [
              {"sender": "human", "created_at": "2026-12-01T10:00:00Z", "text": "Always store API keys in macOS Keychain."},
              {"sender": "assistant", "created_at": "2026-12-01T10:01:00Z", "text": "Agreed! Using SecItemAdd with kSecClassGenericPassword."}
            ]
          }
        ]
        """
        let claudeFile = tmp.appendingPathComponent("claude-conversations.json")
        try write(claudeJSON, to: claudeFile)

        let discovery = HistoricalMemoryDiscoveryService()
        let extractor = HistoricalMemoryExtractor()

        let gptArtifacts = discovery.discoverCustomLocation(url: gptFile)
        #expect(gptArtifacts.count == 1)
        #expect(gptArtifacts[0].source == .chatGPTExport)
        let gptRecord = try extractor.extract(artifact: gptArtifacts[0])
        #expect(gptRecord.turns.count == 2)
        #expect(gptRecord.turns[1].content.contains("LazyVStack"))

        let claudeArtifacts = discovery.discoverCustomLocation(url: claudeFile)
        #expect(claudeArtifacts.count == 1)
        #expect(claudeArtifacts[0].source == .claudeExport)
        let claudeRecord = try extractor.extract(artifact: claudeArtifacts[0])
        #expect(claudeRecord.turns.count == 2)
        #expect(claudeRecord.turns[1].content.contains("SecItemAdd"))
    }

    @Test("Incremental syncNewItemsOnLaunch imports Ollama Desktop DB & only new unseen items on subsequent launches")
    func incrementalLaunchAutoImportAndOllamaDesktop() throws {
        let fakeHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("KobeanEngramLaunchSyncHome-\(UUID().uuidString)", isDirectory: true)
        let vaultDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("KobeanEngramLaunchSyncVault-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: fakeHome)
            try? FileManager.default.removeItem(at: vaultDir)
        }

        // Create fake Ollama Desktop db.sqlite
        let ollamaDB = fakeHome.appendingPathComponent("Library/Application Support/Ollama/db.sqlite")
        try FileManager.default.createDirectory(at: ollamaDB.deletingLastPathComponent(), withIntermediateDirectories: true)
        var db: OpaquePointer?
        #expect(sqlite3_open(ollamaDB.path, &db) == SQLITE_OK)
        let fakeSecret = "sk-" + "proj-" + "OllamaDesktopSecretTest9876543210"
        let sql = """
        CREATE TABLE chats (id TEXT PRIMARY KEY, title TEXT, created_at TEXT);
        CREATE TABLE messages (id TEXT PRIMARY KEY, chat_id TEXT, role TEXT, content TEXT, model_name TEXT, created_at TEXT);
        INSERT INTO chats VALUES ('ol-chat-1', 'Offline Swift Refactor', '2026-12-10T09:00:00Z');
        INSERT INTO messages VALUES ('om1', 'ol-chat-1', 'user', 'Always use async/await in SwiftUI views. Token: \(fakeSecret)', 'gemma4', '2026-12-10T09:00:01Z');
        INSERT INTO messages VALUES ('om2', 'ol-chat-1', 'assistant', 'Decision: Replaced completion callbacks with async/await.', 'gemma4', '2026-12-10T09:00:05Z');
        """
        #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)

        // Add initial Gemini global file
        try write("# Initial Gemini Rule\n- Prefer pure SwiftPM.", to: fakeHome.appendingPathComponent(".gemini/GEMINI.md"))

        let store = MarkdownVaultStore(rootURL: vaultDir)
        let importer = HistoricalMemoryImporter()
        var receipts: [String: ImportedArtifactReceipt] = [:]

        // Launch #1: imports both Ollama Desktop chat + Gemini file
        let launch1 = importer.syncNewItemsOnLaunch(
            homeURL: fakeHome,
            into: store,
            existingReceipts: &receipts,
            redactionPolicy: RedactionPolicy()
        )
        #expect(launch1.discovered.contains(where: { $0.source == .ollamaDesktop }))
        #expect(launch1.summary.importedCount == 2)
        #expect(launch1.summary.totalSensitiveItemsRedacted >= 1)
        #expect(receipts.count == 2)

        // Launch #2 (no new items): skips both, imports 0
        let launch2 = importer.syncNewItemsOnLaunch(
            homeURL: fakeHome,
            into: store,
            existingReceipts: &receipts,
            redactionPolicy: RedactionPolicy()
        )
        #expect(launch2.summary.importedCount == 0)
        #expect(launch2.summary.skippedAlreadyImportedCount == 2)

        // Launch #3: a brand-new Copilot CLI session appears on disk -> imports ONLY that 1 new item
        let copilotEvents = """
        {"type":"session.start","timestamp":"2026-12-14T11:00:00Z","data":{"sessionId":"new-cop","context":{"cwd":"/Users/dev/NewApp"}}}
        {"type":"user.message","timestamp":"2026-12-14T11:01:00Z","data":{"content":"Add Metal shader caching for waveform rendering"}}
        {"type":"assistant.message","timestamp":"2026-12-14T11:02:00Z","data":{"content":"Decision: Enabled Metal binary archive caching for waveform shaders."}}
        """
        try write(copilotEvents, to: fakeHome.appendingPathComponent(".copilot/session-state/new-cop-1234/events.jsonl"))

        let launch3 = importer.syncNewItemsOnLaunch(
            homeURL: fakeHome,
            into: store,
            existingReceipts: &receipts,
            redactionPolicy: RedactionPolicy()
        )
        #expect(launch3.summary.importedCount == 1)
        #expect(receipts.count == 3)

        // Ensure secret from Ollama DB never leaked on disk AND new Copilot session is immediately recallable
        let engine = TemporalRecallEngine()
        _ = try engine.rebuild(from: store)
        let recall = engine.recall(query: "Metal binary archive waveform shaders")
        #expect(recall.formattedPromptBlock.contains("waveform shaders"))

        let enumerator = FileManager.default.enumerator(at: vaultDir, includingPropertiesForKeys: [.isRegularFileKey])!
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "md" {
            let text = try String(contentsOf: fileURL, encoding: .utf8)
            #expect(!text.contains(fakeSecret))
        }
    }

    @Test("Launch sync skips macOS TCC-protected folders (Desktop/Documents/Downloads) while manual discovery includes them")
    func launchSyncSkipsTCCProtectedFolders() throws {
        let fakeHome = FileManager.default.temporaryDirectory
            .resolvingSymlinksInPath()
            .appendingPathComponent("KobeanEngramTCCHome-\(UUID().uuidString)", isDirectory: true)
        let vaultDir = FileManager.default.temporaryDirectory
            .resolvingSymlinksInPath()
            .appendingPathComponent("KobeanEngramTCCVault-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: fakeHome)
            try? FileManager.default.removeItem(at: vaultDir)
        }

        // TCC-protected folder items
        let desktopProject = fakeHome.appendingPathComponent("Desktop/projects/SecretApp/CLAUDE.md")
        let documentsProject = fakeHome.appendingPathComponent("Documents/WorkRepo/GEMINI.md")
        let downloadsDir = fakeHome.appendingPathComponent("Downloads")
        try write("# Desktop App Rule\n- Do not prompt on launch.", to: desktopProject)
        try write("# Documents App Rule\n- Do not prompt on launch.", to: documentsProject)

        // Non-TCC folder items (dot-dirs + ~/Projects)
        let geminiGlobal = fakeHome.appendingPathComponent(".gemini/GEMINI.md")
        let safeProject = fakeHome.appendingPathComponent("Projects/SafeApp/AGENTS.md")
        try write("# Global Gemini\n- Safe non-TCC folder.", to: geminiGlobal)
        try write("# SafeApp Rules\n- Safe non-TCC workspace.", to: safeProject)

        // Verify TCC path classification helper
        #expect(HistoricalMemoryDiscoveryService.isTCCProtectedFolder(desktopProject, homeURL: fakeHome))
        #expect(HistoricalMemoryDiscoveryService.isTCCProtectedFolder(documentsProject, homeURL: fakeHome))
        #expect(HistoricalMemoryDiscoveryService.isTCCProtectedFolder(downloadsDir, homeURL: fakeHome))
        #expect(!HistoricalMemoryDiscoveryService.isTCCProtectedFolder(geminiGlobal, homeURL: fakeHome))
        #expect(!HistoricalMemoryDiscoveryService.isTCCProtectedFolder(safeProject, homeURL: fakeHome))

        let discovery = HistoricalMemoryDiscoveryService()
        let store = MarkdownVaultStore(rootURL: vaultDir)
        let importer = HistoricalMemoryImporter()
        var receipts: [String: ImportedArtifactReceipt] = [:]

        func normalize(_ path: String) -> String {
            path.hasPrefix("/private/var/") ? String(path.dropFirst("/private".count)) : path
        }

        // Automatic launch sync (default includeTCCProtectedFolders: false) skips Desktop & Documents
        let launchResult = importer.syncNewItemsOnLaunch(
            discoveryService: discovery,
            homeURL: fakeHome,
            additionalWorkspaceRoots: [fakeHome.appendingPathComponent("Documents/WorkRepo")],
            into: store,
            existingReceipts: &receipts
        )
        let launchPaths = Set(launchResult.discovered.map { normalize($0.sourcePath) })
        #expect(!launchPaths.contains(normalize(desktopProject.path)))
        #expect(!launchPaths.contains(normalize(documentsProject.path)))
        #expect(launchPaths.contains(normalize(geminiGlobal.path)))
        #expect(launchPaths.contains(normalize(safeProject.path)))
        #expect(launchResult.summary.importedCount == 2)

        // Manual auto-discovery (includeTCCProtectedFolders: true) still discovers Desktop/projects
        let manualFound = discovery.discoverAll(
            homeURL: fakeHome,
            additionalWorkspaceRoots: [fakeHome.appendingPathComponent("Documents/WorkRepo")],
            excludeVaultPath: vaultDir.path,
            includeTCCProtectedFolders: true
        )
        let manualPaths = Set(manualFound.map { normalize($0.sourcePath) })
        #expect(manualPaths.contains(normalize(desktopProject.path)))
        #expect(manualPaths.contains(normalize(documentsProject.path)))
    }
}
