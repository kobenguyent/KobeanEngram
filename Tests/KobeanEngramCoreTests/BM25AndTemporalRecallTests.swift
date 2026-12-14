import Foundation
import Testing
@testable import KobeanEngramCore

@Suite("BM25 and Temporal Recall Engine")
struct BM25AndTemporalRecallTests {

    @Test("Technical tokenizer splits camelCase, snake_case, and kebab-case")
    func technicalTokenizerSplitsIdentifiers() {
        let tokens = BM25Index.tokenize("TemporalRecallEngine failed in sync_vault_items with auth-token-expired")
        #expect(tokens.contains("temporal"))
        #expect(tokens.contains("recall"))
        #expect(tokens.contains("engine"))
        #expect(tokens.contains("sync"))
        #expect(tokens.contains("vault"))
        #expect(tokens.contains("token"))
    }

    @Test("Exponential temporal decay favors recent decisions over stale logs while pinned notes never decay")
    func temporalDecayFavorsRecentAndRespectsPinned() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let twoDaysAgo = now.addingTimeInterval(-2 * 86_400)
        let sixtyDaysAgo = now.addingTimeInterval(-60 * 86_400)

        let staleLog = EngramDocument(
            relativePath: "logbook/2026-10-01.md",
            title: "Logbook Old",
            tier: .episodic,
            content: """
            ## 10:00:00 — OpenAI
            - Decision: Deploy staging database on PostgreSQL 15 cluster.
            """,
            tags: ["postgres", "database"],
            updatedAt: sixtyDaysAgo
        )

        let freshLog = EngramDocument(
            relativePath: "logbook/2026-12-12.md",
            title: "Logbook Recent",
            tier: .episodic,
            content: """
            ## 15:00:00 — Claude
            - Decision: Migrated staging database to PostgreSQL 17 cluster.
            """,
            tags: ["postgres", "database"],
            updatedAt: twoDaysAgo
        )

        let pinnedTopic = EngramDocument(
            relativePath: "topics/database-policy.md",
            title: "Database Policy",
            tier: .semantic,
            content: "- Rule: Always run automated backups before PostgreSQL cluster upgrades.",
            tags: ["postgres", "database"],
            pinned: true,
            updatedAt: sixtyDaysAgo
        )

        let engine = TemporalRecallEngine()
        _ = engine.rebuild(documents: [staleLog, freshLog, pinnedTopic])

        let config = RecallConfiguration(
            tokenBudget: 2400,
            recencyWeight: 0.35,
            episodicHalfLifeDays: 14.0,
            semanticHalfLifeDays: 90.0,
            maxHits: 5,
            includeRecentContinuity: false,
            enableAssociativeSpread: false
        )

        let bundle = engine.recall(query: "PostgreSQL staging database cluster", config: config, now: now)
        #expect(bundle.hits.count == 3)

        let staleIdx = bundle.hits.firstIndex(where: { $0.chunk.relativePath == "logbook/2026-10-01.md" })
        let freshIdx = bundle.hits.firstIndex(where: { $0.chunk.relativePath == "logbook/2026-12-12.md" })
        #expect(staleIdx != nil)
        #expect(freshIdx != nil)
        if let f = freshIdx, let s = staleIdx {
            #expect(f < s)
        }

        let pinnedHit = bundle.hits.first(where: { $0.chunk.relativePath == "topics/database-policy.md" })
        #expect(pinnedHit != nil)
        #expect(abs((pinnedHit?.recencyScore ?? 0) - 1.0) < 0.0001)
    }

    @Test("1-hop [[wikilink]] associative spread activation recalls connected topic notes")
    func associativeSpreadActivationPullsWikilinkedTopic() {
        let now = Date()
        let seedLog = EngramDocument(
            relativePath: "logbook/2026-12-14.md",
            title: "Logbook Today",
            tier: .episodic,
            content: "- Fix: Resolved codesign ad-hoc issue in [[release-pipeline]] for macOS packaging.",
            tags: ["macos", "codesign"],
            wikilinks: ["release-pipeline"],
            updatedAt: now
        )

        let linkedTopic = EngramDocument(
            relativePath: "topics/release-pipeline.md",
            title: "Release Pipeline",
            tier: .semantic,
            content: "- Rule: Always upload Universal DMG, ZIP, and SHA256SUMS.txt to GitHub Releases.",
            tags: ["github-actions", "ci"],
            updatedAt: now
        )

        let engine = TemporalRecallEngine()
        _ = engine.rebuild(documents: [seedLog, linkedTopic])

        let bundle = engine.recall(
            query: "codesign ad-hoc packaging",
            config: RecallConfiguration(includeRecentContinuity: false, enableAssociativeSpread: true),
            now: now
        )

        #expect(bundle.hits.contains(where: { $0.chunk.relativePath == "logbook/2026-12-14.md" && !$0.viaAssociation }))
        #expect(bundle.hits.contains(where: { $0.chunk.relativePath == "topics/release-pipeline.md" && $0.viaAssociation }))
        #expect(bundle.formattedPromptBlock.contains("SHA256SUMS.txt"))
    }

    @Test("Recent continuity falls back to latest logbook when today and yesterday have no entries")
    func recentContinuityFallsBackToLatestLogbook() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let fiveDaysAgo = now.addingTimeInterval(-5 * 86_400)
        let olderLog = EngramDocument(
            relativePath: "logbook/2026-12-09.md",
            title: "Logbook Older",
            tier: .episodic,
            content: "- Decision: Switched audio renderer to Metal pipeline.",
            updatedAt: fiveDaysAgo
        )
        let engine = TemporalRecallEngine()
        _ = engine.rebuild(documents: [olderLog])

        let bundle = engine.recall(
            query: "continue where we left off",
            config: RecallConfiguration(includeRecentContinuity: true),
            now: now
        )
        #expect(bundle.recentLogbookText.contains("Metal pipeline"))
        #expect(bundle.formattedPromptBlock.contains("logbook/2026-12-09.md"))
    }
}
