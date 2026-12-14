import Foundation

/// Exports a compact, always-up-to-date snapshot (`ENGRAM_CONTEXT.md`) inside the vault
/// so external CLI tools (Claude Code, Gemini CLI, Codex, Cursor, Aider) can also reference
/// the same unified memory logbook when used outside KobeanEngram.
public enum ExternalBridgeExporter {
    public static func exportBridgeSnapshot(
        store: MarkdownVaultStore,
        recallEngine: TemporalRecallEngine,
        now: Date = Date()
    ) throws -> URL {
        try store.ensureVaultStructure()
        let docs = recallEngine.allDocuments()
        let core = docs.filter { $0.tier == .core }
        let topics = docs.filter { $0.tier == .semantic }.prefix(12)
        let recentLogs = docs.filter { $0.tier == .episodic }.prefix(3)

        var out: [String] = [
            "# KobeanEngram — Unified Local AI Memory Snapshot",
            "",
            "_Generated \(MarkdownVaultStore.isoFormatter.string(from: now)) from `\(store.rootURL.path)`_",
            "",
            "This file summarizes persistent cross-provider memories stored in KobeanEngram's Markdown vault.",
            ""
        ]

        if !core.isEmpty {
            out.append("## Core Memory & Preferences")
            for doc in core {
                out.append("### \(doc.relativePath)")
                out.append(MarkdownVaultStore.stripFrontmatter(doc.content).trimmingCharacters(in: .whitespacesAndNewlines))
                out.append("")
            }
        }

        if !topics.isEmpty {
            out.append("## Semantic Topic Index")
            for topic in topics {
                let tagStr = topic.tags.isEmpty ? "" : " (" + topic.tags.map { "#\($0)" }.joined(separator: " ") + ")"
                out.append("- `\(topic.relativePath)` — **\(topic.title)**\(tagStr)")
            }
            out.append("")
        }

        if !recentLogs.isEmpty {
            out.append("## Latest Episodic Logbooks")
            for log in recentLogs {
                out.append("### \(log.relativePath)")
                let body = MarkdownVaultStore.stripFrontmatter(log.content).trimmingCharacters(in: .whitespacesAndNewlines)
                let tail = body.count > 1600 ? "…\n" + String(body.suffix(1600)) : body
                out.append(tail)
                out.append("")
            }
        }

        let targetURL = store.rootURL.appendingPathComponent("ENGRAM_CONTEXT.md")
        let sanitized = SensitiveDataRedactor.redactString(out.joined(separator: "\n"), policy: store.redactionPolicy)
        try sanitized.write(to: targetURL, atomically: true, encoding: .utf8)
        return targetURL
    }
}
