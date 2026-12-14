import Foundation

public struct DistillationProposal: Equatable, Sendable {
    public var topicTitle: String
    public var tags: [String]
    public var bullets: [String]
    public var coreRuleCandidates: [String]

    public init(
        topicTitle: String,
        tags: [String] = [],
        bullets: [String] = [],
        coreRuleCandidates: [String] = []
    ) {
        self.topicTitle = topicTitle
        self.tags = tags
        self.bullets = bullets
        self.coreRuleCandidates = coreRuleCandidates
    }
}

/// Extracts durable structured memory items (`Decision:`, `Preference:`, `Fix:`, `Rule:`, `Fact:`, `Todo:`)
/// offline using deterministic heuristics + explicit `<engram_note>` markers, AND supports
/// AI-powered "Sleep / Distill" consolidation from episodic logbooks into semantic topic notes.
public enum MemoryExtractor {

    /// Strips `<engram_note ...>...</engram_note>` tags from assistant replies so the visible chat stays crisp,
    /// while capturing those structured notes for the logbook!
    public static func stripEngramNoteTags(from reply: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: "<engram_note[^>]*>.*?</engram_note>\\s*",
            options: [.dotMatchesLineSeparators, .caseInsensitive]
        ) else {
            return reply
        }
        let range = NSRange(reply.startIndex..<reply.endIndex, in: reply)
        return regex.stringByReplacingMatches(in: reply, range: range, withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Extracts durable memories from a completed user/assistant turn without requiring an extra LLM call.
    /// Sensitive info is automatically redacted BEFORE extraction so secrets never enter bullets or tags.
    public static func extractFromTurn(
        userPrompt: String,
        assistantReply: String,
        projectTag: String = "",
        redactionPolicy: RedactionPolicy = RedactionPolicy()
    ) -> [ExtractedMemoryItem] {
        let safeUserPrompt = SensitiveDataRedactor.redactString(userPrompt, policy: redactionPolicy)
        let safeAssistantReply = SensitiveDataRedactor.redactString(assistantReply, policy: redactionPolicy)

        var items: [ExtractedMemoryItem] = []
        var seen = Set<String>()

        func appendUnique(_ item: ExtractedMemoryItem) {
            let key = "\(item.kind.rawValue):\(item.content.lowercased())"
            guard !item.content.isEmpty, !seen.contains(key) else { return }
            seen.insert(key)
            items.append(item)
        }

        // 1. Explicit <engram_note type="..." tags="...">...</engram_note> emitted by the AI
        for note in parseExplicitEngramNotes(from: safeAssistantReply, redactionPolicy: redactionPolicy) {
            appendUnique(note)
        }

        // 2. Deterministic preference / rule / decision extraction from the user's prompt
        let userSentences = splitIntoCandidateLines(safeUserPrompt)
        let baseTags = deriveTags(from: safeUserPrompt + " " + safeAssistantReply, projectTag: projectTag)

        for sentence in userSentences {
            let lower = sentence.lowercased()
            if matchesAny(lower, prefixesOrSubstrings: [
                "always ", "never ", "from now on", "remember that", "please remember",
                "my rule is", "make sure to always"
            ]) {
                appendUnique(ExtractedMemoryItem(kind: .rule, content: cleanBullet(sentence), tags: baseTags))
            } else if matchesAny(lower, prefixesOrSubstrings: [
                "i prefer ", "we prefer ", "i like using", "i use ", "my stack is", "my setup is", "i don't have "
            ]) {
                appendUnique(ExtractedMemoryItem(kind: .preference, content: cleanBullet(sentence), tags: baseTags))
            } else if matchesAny(lower, prefixesOrSubstrings: [
                "let's use ", "we decided ", "i decided ", "switch to ", "we're going with ", "architecture:"
            ]) {
                appendUnique(ExtractedMemoryItem(kind: .decision, content: cleanBullet(sentence), tags: baseTags))
            }
        }

        // 3. Deterministic fix / decision / todo extraction from the assistant's reply
        let cleanReply = stripEngramNoteTags(from: safeAssistantReply)
        let replyLines = splitIntoCandidateLines(cleanReply)
        for line in replyLines {
            let lower = line.lowercased()
            if matchesAny(lower, prefixesOrSubstrings: [
                "decision:", "decided to ", "root cause:", "fixed by ", "fix:", "resolved by ", "solution:"
            ]) {
                let kind: MemoryItemKind = (lower.contains("fix") || lower.contains("root cause") || lower.contains("resolved"))
                    ? .fix : .decision
                appendUnique(ExtractedMemoryItem(kind: kind, content: cleanBullet(line), tags: baseTags))
            } else if matchesAny(lower, prefixesOrSubstrings: ["todo:", "next step:", "follow-up:"]) {
                appendUnique(ExtractedMemoryItem(kind: .todo, content: cleanBullet(line), tags: baseTags))
            }
            if items.count >= 6 { break }
        }

        // 4. Keep concise cap so daily logbook stays scannable
        return Array(items.prefix(6))
    }

    /// Parses explicit `<engram_note type="Decision" tags="swift,ui">...</engram_note>` markers.
    public static func parseExplicitEngramNotes(
        from text: String,
        redactionPolicy: RedactionPolicy = RedactionPolicy()
    ) -> [ExtractedMemoryItem] {
        let safeText = SensitiveDataRedactor.redactString(text, policy: redactionPolicy)
        guard let regex = try? NSRegularExpression(
            pattern: "<engram_note\\s*([^>]*)>(.*?)</engram_note>",
            options: [.dotMatchesLineSeparators, .caseInsensitive]
        ) else {
            return []
        }

        let range = NSRange(safeText.startIndex..<safeText.endIndex, in: safeText)
        var results: [ExtractedMemoryItem] = []

        for match in regex.matches(in: safeText, range: range) {
            guard let attrRange = Range(match.range(at: 1), in: safeText),
                  let bodyRange = Range(match.range(at: 2), in: safeText) else { continue }

            let attrs = String(safeText[attrRange])
            let body = cleanBullet(String(safeText[bodyRange]))
            guard !body.isEmpty else { continue }

            let typeValue = extractAttribute("type", from: attrs)?.lowercased() ?? "fact"
            let kind: MemoryItemKind
            switch typeValue {
            case "decision": kind = .decision
            case "preference": kind = .preference
            case "rule": kind = .rule
            case "fix": kind = .fix
            case "todo": kind = .todo
            case "note": kind = .note
            default: kind = .fact
            }

            let rawTags = extractAttribute("tags", from: attrs) ?? ""
            let tags = rawTags
                .split(separator: ",")
                .map { MarkdownVaultStore.slugifyTag(String($0)) }
                .filter { !$0.isEmpty }

            results.append(ExtractedMemoryItem(kind: kind, content: body, tags: tags))
        }
        return results
    }

    // MARK: - AI Consolidation ("Sleep / Distill")

    /// Builds a prompt instructing any active AI provider to distill recent episodic logbook entries
    /// into structured semantic topic notes (`topics/*.md`) and core rules (`MEMORY.md`).
    public static func buildDistillationPrompt(
        episodicExcerpt: String,
        existingTopicNames: [String],
        redactionPolicy: RedactionPolicy = RedactionPolicy()
    ) -> String {
        let safeExcerpt = SensitiveDataRedactor.redactString(episodicExcerpt, policy: redactionPolicy)
        let topicsList = existingTopicNames.isEmpty ? "(none yet)" : existingTopicNames.joined(separator: ", ")
        return """
        You are the memory consolidation module of KobeanEngram.
        Review the episodic daily logbook below and distill ONLY durable, reusable knowledge into clean semantic topic notes.
        Skip transient chatter and NEVER include passwords, API keys, tokens, or personal data. If newer entries override older ones, keep only the newest truth.

        Existing topic files: \(topicsList)

        Respond STRICTLY in this Markdown format (you may output 1 to 3 topics):

        TOPIC: <Concise Topic Title>
        TAGS: <comma, separated, lowercase, tags>
        - Decision: <durable architectural or workflow decision>
        - Fact: <verified technical fact or context>
        - Fix: <reusable bug fix or troubleshooting lesson>
        - Preference: <user preference>

        CORE_RULES:
        - Rule: <optional standing cross-project rule for MEMORY.md, or leave empty>

        === EPISODIC LOGBOOK ===
        \(safeExcerpt)
        """
    }

    /// Parses the LLM distillation output into structured `DistillationProposal`s ready to write to `topics/*.md`.
    public static func parseDistillationOutput(
        _ output: String,
        redactionPolicy: RedactionPolicy = RedactionPolicy()
    ) -> [DistillationProposal] {
        let safeOutput = SensitiveDataRedactor.redactString(output, policy: redactionPolicy)
        let lines = safeOutput.components(separatedBy: .newlines)
        var proposals: [DistillationProposal] = []
        var currentTitle: String?
        var currentTags: [String] = []
        var currentBullets: [String] = []
        var coreRules: [String] = []
        var inCoreRules = false

        func flushCurrent() {
            if let title = currentTitle, !title.isEmpty, !currentBullets.isEmpty {
                proposals.append(DistillationProposal(
                    topicTitle: title,
                    tags: currentTags,
                    bullets: currentBullets,
                    coreRuleCandidates: []
                ))
            }
            currentTitle = nil
            currentTags = []
            currentBullets = []
        }

        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            if line.uppercased().hasPrefix("CORE_RULES:") {
                flushCurrent()
                inCoreRules = true
                continue
            }

            if line.uppercased().hasPrefix("TOPIC:") {
                inCoreRules = false
                flushCurrent()
                currentTitle = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                continue
            }

            if line.uppercased().hasPrefix("TAGS:") && !inCoreRules {
                let rawTags = String(line.dropFirst(5))
                currentTags = rawTags
                    .split(separator: ",")
                    .map { MarkdownVaultStore.slugifyTag(String($0)) }
                    .filter { !$0.isEmpty }
                continue
            }

            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                let normalized = "- " + line.dropFirst(2).trimmingCharacters(in: .whitespaces)
                if inCoreRules {
                    coreRules.append(normalized)
                } else if currentTitle != nil {
                    currentBullets.append(normalized)
                }
            }
        }
        flushCurrent()

        if !coreRules.isEmpty {
            if proposals.isEmpty {
                proposals.append(DistillationProposal(
                    topicTitle: "Core Rules",
                    tags: ["core"],
                    bullets: [],
                    coreRuleCandidates: coreRules
                ))
            } else {
                proposals[0].coreRuleCandidates = coreRules
            }
        }

        return proposals
    }

    // MARK: - Helpers

    private static func extractAttribute(_ name: String, from attrs: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: "\(name)\\s*=\\s*\"([^\"]*)\"",
            options: [.caseInsensitive]
        ) else {
            return nil
        }
        let range = NSRange(attrs.startIndex..<attrs.endIndex, in: attrs)
        guard let match = regex.firstMatch(in: attrs, range: range),
              let r = Range(match.range(at: 1), in: attrs) else {
            return nil
        }
        return String(attrs[r])
    }

    private static func splitIntoCandidateLines(_ text: String) -> [String] {
        var results: [String] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 12, !trimmed.hasPrefix("```") else { continue }
            let sentences = trimmed.components(separatedBy: ". ")
            for s in sentences {
                let cleaned = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if cleaned.count >= 12 {
                    results.append(cleaned)
                }
            }
        }
        return results
    }

    private static func matchesAny(_ lower: String, prefixesOrSubstrings: [String]) -> Bool {
        for needle in prefixesOrSubstrings {
            if lower.contains(needle) { return true }
        }
        return false
    }

    private static func cleanBullet(_ raw: String) -> String {
        var s = raw
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix("-") || s.hasPrefix("*") || s.hasPrefix("•") {
            s = String(s.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        for kind in MemoryItemKind.allCases {
            let prefix = "\(kind.rawValue):"
            if s.lowercased().hasPrefix(prefix.lowercased()) {
                s = String(s.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                break
            }
        }
        if s.count > 220 {
            s = String(s.prefix(219)) + "…"
        }
        return s
    }

    public static func deriveTags(from text: String, projectTag: String) -> [String] {
        var tags = Set<String>()
        let proj = MarkdownVaultStore.slugifyTag(projectTag)
        if !proj.isEmpty { tags.insert(proj) }

        for explicit in MarkdownVaultStore.extractHashtags(from: text) {
            tags.insert(explicit)
        }

        let lower = text.lowercased()
        let techKeywords: [(String, String)] = [
            ("swiftui", "swiftui"),
            ("swift", "swift"),
            ("macos", "macos"),
            ("ios", "ios"),
            ("xcode", "xcode"),
            ("github actions", "github-actions"),
            ("docker", "docker"),
            ("postgres", "postgres"),
            ("sqlite", "sqlite"),
            ("typescript", "typescript"),
            ("python", "python"),
            ("rust", "rust"),
            ("ollama", "ollama"),
            ("claude", "claude"),
            ("gemini", "gemini"),
            ("openai", "openai"),
            ("keychain", "keychain"),
            ("codesign", "codesign")
        ]
        for (needle, tag) in techKeywords where lower.contains(needle) {
            tags.insert(tag)
        }

        return Array(tags.sorted().prefix(4))
    }
}
