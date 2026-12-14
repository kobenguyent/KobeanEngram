import Foundation
import Testing
@testable import KobeanEngramCore

@Suite("Markdown Vault and Memory Extractor")
struct MarkdownVaultAndExtractorTests {

    private func makeTempStore() throws -> (URL, MarkdownVaultStore) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("KobeanEngramTests-\(UUID().uuidString)", isDirectory: true)
        let store = MarkdownVaultStore(rootURL: dir)
        try store.ensureVaultStructure()
        return (dir, store)
    }

    @Test("Vault bootstrap creates core files and rejects path traversal")
    func vaultBootstrapAndPathSafety() throws {
        let (dir, store) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let docs = try store.loadAllDocuments()
        #expect(docs.contains(where: { $0.relativePath == "MEMORY.md" && $0.tier == .core }))
        #expect(docs.contains(where: { $0.relativePath == "USER.md" && $0.tier == .core }))
        #expect(docs.contains(where: { $0.relativePath == "topics/getting-started.md" && $0.tier == .semantic }))

        #expect(throws: Error.self) {
            _ = try store.resolvedURL(forRelativePath: "../outside.md")
        }
        #expect(throws: Error.self) {
            _ = try store.resolvedURL(forRelativePath: "/etc/passwd")
        }
    }

    @Test("Logbook append, topic upsert, recall rebuild, and external bridge export")
    func logbookAppendTopicUpsertAndBridgeExport() throws {
        let (dir, store) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let extracted = MemoryExtractor.extractFromTurn(
            userPrompt: "I prefer SwiftPM over Xcodeproj for native macOS tools. Always keep zero external dependencies.",
            assistantReply: """
            Got it! Using pure SwiftPM.
            <engram_note type="Decision" tags="swiftpm,macos">Use pure SwiftPM with zero third-party dependencies</engram_note>
            """,
            projectTag: "KobeanEngram"
        )

        #expect(extracted.contains(where: { $0.kind == .decision && $0.content.contains("SwiftPM") }))
        #expect(extracted.contains(where: { $0.kind == .preference || $0.kind == .rule }))

        let logPath = try store.appendLogbookEntry(
            userPrompt: "I prefer SwiftPM over Xcodeproj.",
            assistantReply: "Got it! Using pure SwiftPM.",
            providerName: "Claude",
            modelName: "claude-sonnet-4-5",
            projectTag: "KobeanEngram",
            extractedItems: extracted,
            sessionTranscriptPath: "sessions/test.md",
            recalledPaths: ["MEMORY.md"]
        )
        #expect(logPath.hasPrefix("logbook/"))

        let topic = try store.upsertTopicNote(
            topicTitle: "Swift Build Conventions",
            bullets: ["- Rule: Keep Package.swift dependency-free."],
            tags: ["swift", "build"]
        )
        #expect(topic.relativePath == "topics/swift-build-conventions.md")

        let engine = TemporalRecallEngine()
        let stats = try engine.rebuild(from: store)
        #expect(stats.logbookCount >= 1)
        #expect(stats.topicCount >= 2)

        let bridgeURL = try ExternalBridgeExporter.exportBridgeSnapshot(store: store, recallEngine: engine)
        let bridgeContent = try String(contentsOf: bridgeURL, encoding: .utf8)
        #expect(bridgeContent.contains("KobeanEngram — Unified Local AI Memory Snapshot"))
        #expect(bridgeContent.contains("Swift Build Conventions"))
    }

    @Test("Engram note tag stripping and distillation parser")
    func engramNoteStrippingAndDistillationParser() {
        let raw = "Hello world!\n<engram_note type=\"Fix\" tags=\"ci\">Fixed macos-15 runner flag</engram_note>\nDone."
        let stripped = MemoryExtractor.stripEngramNoteTags(from: raw)
        #expect(!stripped.contains("<engram_note"))
        #expect(stripped.contains("Hello world!"))
        #expect(stripped.contains("Done."))

        let llmOutput = """
        TOPIC: macOS Code Signing
        TAGS: macos, codesign, release
        - Decision: Use ad-hoc codesign by default when no Developer ID is present.
        - Fix: Run xattr -cr after unzipping GitHub Release builds.

        CORE_RULES:
        - Rule: Never require a paid Apple Developer account for local testing.
        """
        let proposals = MemoryExtractor.parseDistillationOutput(llmOutput)
        #expect(proposals.count == 1)
        #expect(proposals[0].topicTitle == "macOS Code Signing")
        #expect(proposals[0].tags == ["macos", "codesign", "release"])
        #expect(proposals[0].bullets.count == 2)
        #expect(proposals[0].coreRuleCandidates.count == 1)
    }
}
