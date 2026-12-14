import Foundation
import SQLite3

public enum HistoricalExtractionError: LocalizedError, Sendable {
    case unreadableFile(String)
    case unsupportedOrEmpty(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableFile(let path):
            return "Unable to read historical memory file at \(path)."
        case .unsupportedOrEmpty(let title):
            return "No extractable conversation or memory content found in \(title)."
        }
    }
}

/// Extracts structured, redacted historical conversations, saved memories, and context rules
/// from every supported pre-existing AI tool on macOS.
public struct HistoricalMemoryExtractor: Sendable {
    public init() {}

    public func extract(
        artifact: DiscoveredMemoryArtifact,
        redactionPolicy: RedactionPolicy = RedactionPolicy()
    ) throws -> ExtractedHistoricalRecord {
        switch artifact.kind {
        case .savedMemory, .contextRules:
            return try extractMarkdownOrText(artifact: artifact, redactionPolicy: redactionPolicy)
        case .chatSession, .chatHistory:
            switch artifact.source {
            case .geminiCLI:
                return try extractGeminiSession(artifact: artifact, redactionPolicy: redactionPolicy)
            case .antigravityCLI:
                return try extractAntigravityTranscript(artifact: artifact, redactionPolicy: redactionPolicy)
            case .copilotCLI:
                return try extractCopilotSession(artifact: artifact, redactionPolicy: redactionPolicy)
            case .openCodeCLI:
                return try extractOpenCodeSession(artifact: artifact, redactionPolicy: redactionPolicy)
            case .claudeCode:
                return try extractClaudeCodeSession(artifact: artifact, redactionPolicy: redactionPolicy)
            case .codexCLI:
                return try extractCodexSession(artifact: artifact, redactionPolicy: redactionPolicy)
            case .lmStudio:
                return try extractLMStudioSession(artifact: artifact, redactionPolicy: redactionPolicy)
            case .ollamaDesktop:
                return try extractOllamaDesktopSession(artifact: artifact, redactionPolicy: redactionPolicy)
            case .aider:
                return try extractAiderHistory(artifact: artifact, redactionPolicy: redactionPolicy)
            case .chatGPTExport:
                return try extractChatGPTExport(artifact: artifact, redactionPolicy: redactionPolicy)
            case .claudeExport:
                return try extractClaudeWebExport(artifact: artifact, redactionPolicy: redactionPolicy)
            case .workspaceContext, .customFile:
                if artifact.sourcePath.lowercased().hasSuffix(".jsonl") {
                    return try extractGenericJSONL(artifact: artifact, redactionPolicy: redactionPolicy)
                }
                return try extractMarkdownOrText(artifact: artifact, redactionPolicy: redactionPolicy)
            }
        }
    }

    // MARK: - Markdown / Rules / Saved Memory

    private func extractMarkdownOrText(
        artifact: DiscoveredMemoryArtifact,
        redactionPolicy: RedactionPolicy
    ) throws -> ExtractedHistoricalRecord {
        guard let raw = try? String(contentsOfFile: artifact.sourcePath, encoding: .utf8) else {
            throw HistoricalExtractionError.unreadableFile(artifact.sourcePath)
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw HistoricalExtractionError.unsupportedOrEmpty(artifact.title)
        }

        let redBody = SensitiveDataRedactor.redact(trimmed, policy: redactionPolicy)
        let redTitle = SensitiveDataRedactor.redact(artifact.title, policy: redactionPolicy)
        let merged = SensitiveDataRedactor.mergeFindings([redTitle, redBody])

        let extracted = MemoryExtractor.extractFromTurn(
            userPrompt: redBody.redactedText,
            assistantReply: "",
            projectTag: artifact.projectTag,
            redactionPolicy: redactionPolicy
        )

        return ExtractedHistoricalRecord(
            artifact: artifact,
            title: redTitle.redactedText,
            createdAt: artifact.modifiedAt,
            updatedAt: artifact.modifiedAt,
            workingDirectory: URL(fileURLWithPath: artifact.sourcePath).deletingLastPathComponent().path,
            turns: [],
            rawDocumentBody: redBody.redactedText,
            extractedItems: extracted,
            redaction: merged
        )
    }

    // MARK: - Gemini CLI (.jsonl & .json)

    private func extractGeminiSession(
        artifact: DiscoveredMemoryArtifact,
        redactionPolicy: RedactionPolicy
    ) throws -> ExtractedHistoricalRecord {
        guard let raw = try? String(contentsOfFile: artifact.sourcePath, encoding: .utf8) else {
            throw HistoricalExtractionError.unreadableFile(artifact.sourcePath)
        }
        var rawTurns: [HistoricalTurn] = []
        var earliestDate = artifact.modifiedAt
        var latestDate = artifact.modifiedAt

        if artifact.sourcePath.lowercased().hasSuffix(".json"),
           let data = raw.data(using: .utf8),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let messages = root["messages"] as? [[String: Any]] {
            for msg in messages {
                if let turn = parseGeminiMessageObject(msg, fallbackDate: artifact.modifiedAt) {
                    rawTurns.append(turn)
                }
            }
        } else {
            // JSONL format: may have `$set.messages` snapshots AND incremental message lines
            var seenMessageIDs = Set<String>()
            for line in raw.components(separatedBy: .newlines) where !line.trimmingCharacters(in: .whitespaces).isEmpty {
                guard let data = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }

                if let start = obj["startTime"] as? String, let d = parseISO(start) {
                    earliestDate = min(earliestDate, d)
                }
                if let upd = obj["lastUpdated"] as? String, let d = parseISO(upd) {
                    latestDate = max(latestDate, d)
                }

                if let setDict = obj["$set"] as? [String: Any],
                   let messages = setDict["messages"] as? [[String: Any]] {
                    for msg in messages {
                        let msgID = msg["id"] as? String
                        if let id = msgID, !seenMessageIDs.insert(id).inserted { continue }
                        if let turn = parseGeminiMessageObject(msg, fallbackDate: latestDate) {
                            rawTurns.append(turn)
                        }
                    }
                    continue
                }

                let msgID = obj["id"] as? String
                if let turn = parseGeminiMessageObject(obj, fallbackDate: latestDate) {
                    if let id = msgID, !seenMessageIDs.insert(id).inserted { continue }
                    rawTurns.append(turn)
                }
            }
        }

        return try finalizeConversationalRecord(
            artifact: artifact,
            title: artifact.title,
            rawTurns: rawTurns,
            createdAt: earliestDate,
            updatedAt: latestDate,
            workingDirectory: "",
            redactionPolicy: redactionPolicy
        )
    }

    private func parseGeminiMessageObject(_ obj: [String: Any], fallbackDate: Date) -> HistoricalTurn? {
        let rawRole = ((obj["type"] as? String) ?? (obj["role"] as? String) ?? "").lowercased()
        let role: ChatRole
        switch rawRole {
        case "user", "human":
            role = .user
        case "gemini", "assistant", "model":
            role = .assistant
        default:
            return nil
        }

        let text = extractTextContent(from: obj["content"] ?? obj["parts"] ?? obj["text"])
        guard !text.isEmpty else { return nil }
        let ts = (obj["timestamp"] as? String).flatMap(parseISO) ?? fallbackDate
        let model = obj["model"] as? String
        return HistoricalTurn(role: role, content: text, timestamp: ts, modelName: model)
    }

    // MARK: - Antigravity CLI (transcript.jsonl)

    private func extractAntigravityTranscript(
        artifact: DiscoveredMemoryArtifact,
        redactionPolicy: RedactionPolicy
    ) throws -> ExtractedHistoricalRecord {
        guard let raw = try? String(contentsOfFile: artifact.sourcePath, encoding: .utf8) else {
            throw HistoricalExtractionError.unreadableFile(artifact.sourcePath)
        }
        var rawTurns: [HistoricalTurn] = []
        var earliest = artifact.modifiedAt
        var latest = artifact.modifiedAt

        for line in raw.components(separatedBy: .newlines) where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            let type = ((obj["type"] as? String) ?? (obj["role"] as? String) ?? "").uppercased()
            let ts = (obj["created_at"] as? String).flatMap(parseISO) ?? artifact.modifiedAt
            earliest = min(earliest, ts)
            latest = max(latest, ts)

            if type == "USER_INPUT" {
                let text = extractTextContent(from: obj["content"] ?? obj["text"])
                if !text.isEmpty {
                    rawTurns.append(HistoricalTurn(role: .user, content: text, timestamp: ts))
                }
            } else if type == "PLANNER_RESPONSE" {
                let text = extractTextContent(from: obj["response"] ?? obj["content"] ?? obj["text"])
                if !text.isEmpty {
                    rawTurns.append(HistoricalTurn(role: .assistant, content: text, timestamp: ts, modelName: "antigravity"))
                }
            }
        }

        let title = deriveTitleFromTurns(rawTurns, fallback: artifact.title, prefix: "Antigravity")
        return try finalizeConversationalRecord(
            artifact: artifact,
            title: title,
            rawTurns: rawTurns,
            createdAt: earliest,
            updatedAt: latest,
            workingDirectory: "",
            redactionPolicy: redactionPolicy
        )
    }

    // MARK: - GitHub Copilot CLI (events.jsonl)

    private func extractCopilotSession(
        artifact: DiscoveredMemoryArtifact,
        redactionPolicy: RedactionPolicy
    ) throws -> ExtractedHistoricalRecord {
        guard let raw = try? String(contentsOfFile: artifact.sourcePath, encoding: .utf8) else {
            throw HistoricalExtractionError.unreadableFile(artifact.sourcePath)
        }
        var rawTurns: [HistoricalTurn] = []
        var earliest = artifact.modifiedAt
        var latest = artifact.modifiedAt
        var cwd = ""

        for line in raw.components(separatedBy: .newlines) where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = obj["type"] as? String,
                  let payload = obj["data"] as? [String: Any] else { continue }

            let ts = (obj["timestamp"] as? String).flatMap(parseISO) ?? artifact.modifiedAt
            earliest = min(earliest, ts)
            latest = max(latest, ts)

            switch type {
            case "session.start":
                if let ctx = payload["context"] as? [String: Any], let c = ctx["cwd"] as? String {
                    cwd = c
                }
            case "user.message":
                let text = extractTextContent(from: payload["content"])
                if !text.isEmpty {
                    rawTurns.append(HistoricalTurn(role: .user, content: text, timestamp: ts))
                }
            case "assistant.message":
                let text = extractTextContent(from: payload["content"])
                if !text.isEmpty {
                    rawTurns.append(HistoricalTurn(role: .assistant, content: text, timestamp: ts, modelName: "copilot"))
                }
            default:
                continue
            }
        }

        let title = deriveTitleFromTurns(rawTurns, fallback: artifact.title, prefix: "Copilot")
        return try finalizeConversationalRecord(
            artifact: artifact,
            title: title,
            rawTurns: rawTurns,
            createdAt: earliest,
            updatedAt: latest,
            workingDirectory: cwd,
            redactionPolicy: redactionPolicy
        )
    }

    // MARK: - OpenCode SQLite DB (read-only)

    private func extractOpenCodeSession(
        artifact: DiscoveredMemoryArtifact,
        redactionPolicy: RedactionPolicy
    ) throws -> ExtractedHistoricalRecord {
        guard let sessionID = artifact.recordIdentifier, !sessionID.isEmpty else {
            throw HistoricalExtractionError.unsupportedOrEmpty(artifact.title)
        }

        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(artifact.sourcePath, &db, flags, nil) == SQLITE_OK, let db else {
            throw HistoricalExtractionError.unreadableFile(artifact.sourcePath)
        }
        defer { sqlite3_close(db) }

        var sessionTitle = artifact.title
        var cwd = ""
        var createdAt = artifact.modifiedAt
        var updatedAt = artifact.modifiedAt

        do {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT COALESCE(title,''), COALESCE(directory,''), COALESCE(time_created,0), COALESCE(time_updated,0) FROM session WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK, let stmt {
                defer { sqlite3_finalize(stmt) }
                sqlite3_bind_text(stmt, 1, (sessionID as NSString).utf8String, -1, nil)
                if sqlite3_step(stmt) == SQLITE_ROW {
                    let t = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
                    if !t.isEmpty { sessionTitle = t }
                    cwd = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
                    let cEpoch = sqlite3_column_int64(stmt, 2)
                    let uEpoch = sqlite3_column_int64(stmt, 3)
                    if cEpoch > 0 { createdAt = HistoricalMemoryDiscoveryService.dateFromEpoch(cEpoch) }
                    if uEpoch > 0 { updatedAt = HistoricalMemoryDiscoveryService.dateFromEpoch(uEpoch) }
                }
            }
        }

        // Load parts grouped by message_id
        var partsByMessageID: [String: [String]] = [:]
        do {
            var stmt: OpaquePointer?
            let sql = "SELECT message_id, data FROM part WHERE session_id = ? ORDER BY time_created ASC, rowid ASC;"
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt {
                defer { sqlite3_finalize(stmt) }
                sqlite3_bind_text(stmt, 1, (sessionID as NSString).utf8String, -1, nil)
                while sqlite3_step(stmt) == SQLITE_ROW {
                    guard let mPtr = sqlite3_column_text(stmt, 0),
                          let dPtr = sqlite3_column_text(stmt, 1) else { continue }
                    let msgID = String(cString: mPtr)
                    let rawJSON = String(cString: dPtr)
                    if let data = rawJSON.data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       (obj["type"] as? String) == "text",
                       let txt = obj["text"] as? String,
                       !txt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        partsByMessageID[msgID, default: []].append(txt)
                    }
                }
            }
        }

        // Load messages in chronological order
        var rawTurns: [HistoricalTurn] = []
        do {
            var stmt: OpaquePointer?
            let sql = "SELECT id, time_created, data FROM message WHERE session_id = ? ORDER BY time_created ASC, rowid ASC;"
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt {
                defer { sqlite3_finalize(stmt) }
                sqlite3_bind_text(stmt, 1, (sessionID as NSString).utf8String, -1, nil)
                while sqlite3_step(stmt) == SQLITE_ROW {
                    guard let idPtr = sqlite3_column_text(stmt, 0),
                          let dPtr = sqlite3_column_text(stmt, 2) else { continue }
                    let msgID = String(cString: idPtr)
                    let ts = HistoricalMemoryDiscoveryService.dateFromEpoch(sqlite3_column_int64(stmt, 1))
                    let rawJSON = String(cString: dPtr)
                    guard let data = rawJSON.data(using: .utf8),
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }

                    let roleStr = (obj["role"] as? String)?.lowercased() ?? ""
                    let role: ChatRole
                    if roleStr == "user" { role = .user }
                    else if roleStr == "assistant" { role = .assistant }
                    else { continue }

                    let modelDict = obj["model"] as? [String: Any]
                    let modelID = modelDict?["modelID"] as? String
                    let combinedText = (partsByMessageID[msgID] ?? []).joined(separator: "\n\n")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !combinedText.isEmpty else { continue }

                    rawTurns.append(HistoricalTurn(role: role, content: combinedText, timestamp: ts, modelName: modelID))
                }
            }
        }

        return try finalizeConversationalRecord(
            artifact: artifact,
            title: sessionTitle,
            rawTurns: rawTurns,
            createdAt: createdAt,
            updatedAt: updatedAt,
            workingDirectory: cwd,
            redactionPolicy: redactionPolicy
        )
    }

    // MARK: - Claude Code CLI (.jsonl)

    private func extractClaudeCodeSession(
        artifact: DiscoveredMemoryArtifact,
        redactionPolicy: RedactionPolicy
    ) throws -> ExtractedHistoricalRecord {
        guard let raw = try? String(contentsOfFile: artifact.sourcePath, encoding: .utf8) else {
            throw HistoricalExtractionError.unreadableFile(artifact.sourcePath)
        }
        var rawTurns: [HistoricalTurn] = []
        var earliest = artifact.modifiedAt
        var latest = artifact.modifiedAt
        var cwd = ""

        for line in raw.components(separatedBy: .newlines) where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            if cwd.isEmpty, let c = obj["cwd"] as? String { cwd = c }
            let ts = (obj["timestamp"] as? String).flatMap(parseISO) ?? artifact.modifiedAt
            earliest = min(earliest, ts)
            latest = max(latest, ts)

            let topType = (obj["type"] as? String)?.lowercased() ?? ""
            guard topType == "user" || topType == "assistant" else { continue }
            let msgObj = obj["message"] as? [String: Any] ?? obj
            let text = extractTextContent(from: msgObj["content"] ?? obj["content"])
            guard !text.isEmpty else { continue }
            let model = msgObj["model"] as? String
            rawTurns.append(HistoricalTurn(
                role: topType == "user" ? .user : .assistant,
                content: text,
                timestamp: ts,
                modelName: model
            ))
        }

        let title = deriveTitleFromTurns(rawTurns, fallback: artifact.title, prefix: "Claude Code")
        return try finalizeConversationalRecord(
            artifact: artifact,
            title: title,
            rawTurns: rawTurns,
            createdAt: earliest,
            updatedAt: latest,
            workingDirectory: cwd,
            redactionPolicy: redactionPolicy
        )
    }

    // MARK: - Codex CLI (rollout-*.jsonl)

    private func extractCodexSession(
        artifact: DiscoveredMemoryArtifact,
        redactionPolicy: RedactionPolicy
    ) throws -> ExtractedHistoricalRecord {
        guard let raw = try? String(contentsOfFile: artifact.sourcePath, encoding: .utf8) else {
            throw HistoricalExtractionError.unreadableFile(artifact.sourcePath)
        }
        var rawTurns: [HistoricalTurn] = []
        var earliest = artifact.modifiedAt
        var latest = artifact.modifiedAt
        var cwd = ""

        for line in raw.components(separatedBy: .newlines) where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }

            let ts = (obj["timestamp"] as? String).flatMap(parseISO) ?? artifact.modifiedAt
            earliest = min(earliest, ts)
            latest = max(latest, ts)

            let payload = (obj["payload"] as? [String: Any]) ?? obj
            if cwd.isEmpty, let c = payload["cwd"] as? String { cwd = c }

            let roleStr = (payload["role"] as? String)?.lowercased() ?? ""
            guard roleStr == "user" || roleStr == "assistant" else { continue }
            let text = extractTextContent(from: payload["content"] ?? payload["message"])
            guard !text.isEmpty else { continue }
            rawTurns.append(HistoricalTurn(
                role: roleStr == "user" ? .user : .assistant,
                content: text,
                timestamp: ts,
                modelName: "codex"
            ))
        }

        let title = deriveTitleFromTurns(rawTurns, fallback: artifact.title, prefix: "Codex")
        return try finalizeConversationalRecord(
            artifact: artifact,
            title: title,
            rawTurns: rawTurns,
            createdAt: earliest,
            updatedAt: latest,
            workingDirectory: cwd,
            redactionPolicy: redactionPolicy
        )
    }

    // MARK: - LM Studio (*.conversation.json)

    private func extractLMStudioSession(
        artifact: DiscoveredMemoryArtifact,
        redactionPolicy: RedactionPolicy
    ) throws -> ExtractedHistoricalRecord {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: artifact.sourcePath)),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HistoricalExtractionError.unreadableFile(artifact.sourcePath)
        }

        let name = (root["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = (name?.isEmpty == false ? name! : artifact.title)
        let createdAt: Date
        if let rawCreated = root["createdAt"] as? Double {
            createdAt = HistoricalMemoryDiscoveryService.dateFromEpoch(Int64(rawCreated))
        } else {
            createdAt = artifact.modifiedAt
        }
        let model = (root["lastUsedModel"] as? [String: Any])?["identifier"] as? String

        var rawTurns: [HistoricalTurn] = []
        if let messages = root["messages"] as? [[String: Any]] {
            for msg in messages {
                let versions = msg["versions"] as? [[String: Any]] ?? []
                let selectedIdx = msg["currentlySelected"] as? Int ?? 0
                let active = (selectedIdx >= 0 && selectedIdx < versions.count) ? versions[selectedIdx] : versions.first
                guard let active else { continue }
                let roleStr = (active["role"] as? String)?.lowercased() ?? ""
                guard roleStr == "user" || roleStr == "assistant" else { continue }

                // LM Studio versions can hold `content` directly or `steps[].content`
                var text = extractTextContent(from: active["content"])
                if text.isEmpty, let steps = active["steps"] as? [[String: Any]] {
                    let parts = steps.compactMap { step -> String? in
                        let t = extractTextContent(from: step["content"])
                        return t.isEmpty ? nil : t
                    }
                    text = parts.joined(separator: "\n")
                }
                guard !text.isEmpty else { continue }
                rawTurns.append(HistoricalTurn(role: roleStr == "user" ? .user : .assistant, content: text, timestamp: createdAt, modelName: model))
            }
        }

        return try finalizeConversationalRecord(
            artifact: artifact,
            title: title,
            rawTurns: rawTurns,
            createdAt: createdAt,
            updatedAt: artifact.modifiedAt,
            workingDirectory: "",
            redactionPolicy: redactionPolicy
        )
    }

    // MARK: - Ollama Desktop SQLite DB (read-only)

    private func extractOllamaDesktopSession(
        artifact: DiscoveredMemoryArtifact,
        redactionPolicy: RedactionPolicy
    ) throws -> ExtractedHistoricalRecord {
        guard let chatID = artifact.recordIdentifier, !chatID.isEmpty else {
            throw HistoricalExtractionError.unsupportedOrEmpty(artifact.title)
        }

        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(artifact.sourcePath, &db, flags, nil) == SQLITE_OK, let db else {
            throw HistoricalExtractionError.unreadableFile(artifact.sourcePath)
        }
        defer { sqlite3_close(db) }

        var rawTurns: [HistoricalTurn] = []
        let sql = """
        SELECT COALESCE(role, ''), COALESCE(content, ''), COALESCE(model_name, ''), COALESCE(created_at, '')
        FROM messages
        WHERE chat_id = ?
        ORDER BY created_at ASC, rowid ASC;
        """
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt {
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, (chatID as NSString).utf8String, -1, nil)
            while sqlite3_step(stmt) == SQLITE_ROW {
                let roleStr = sqlite3_column_text(stmt, 0).map { String(cString: $0) }?.lowercased() ?? ""
                let content = sqlite3_column_text(stmt, 1).map { String(cString: $0) }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let model = sqlite3_column_text(stmt, 2).map { String(cString: $0) }
                let createdStr = sqlite3_column_text(stmt, 3).map { String(cString: $0) } ?? ""
                guard !content.isEmpty, roleStr == "user" || roleStr == "assistant" else { continue }
                let ts = HistoricalMemoryDiscoveryService.parseFlexibleDate(createdStr) ?? artifact.modifiedAt
                rawTurns.append(HistoricalTurn(
                    role: roleStr == "user" ? .user : .assistant,
                    content: content,
                    timestamp: ts,
                    modelName: (model?.isEmpty == false ? model : "ollama")
                ))
            }
        }

        return try finalizeConversationalRecord(
            artifact: artifact,
            title: artifact.title,
            rawTurns: rawTurns,
            createdAt: rawTurns.first?.timestamp ?? artifact.modifiedAt,
            updatedAt: rawTurns.last?.timestamp ?? artifact.modifiedAt,
            workingDirectory: "",
            redactionPolicy: redactionPolicy
        )
    }

    // MARK: - Aider (.aider.chat.history.md)

    private func extractAiderHistory(
        artifact: DiscoveredMemoryArtifact,
        redactionPolicy: RedactionPolicy
    ) throws -> ExtractedHistoricalRecord {
        guard let raw = try? String(contentsOfFile: artifact.sourcePath, encoding: .utf8) else {
            throw HistoricalExtractionError.unreadableFile(artifact.sourcePath)
        }
        var rawTurns: [HistoricalTurn] = []
        var currentRole: ChatRole? = nil
        var buffer: [String] = []
        var currentDate = artifact.modifiedAt

        func flush() {
            guard let role = currentRole else { return }
            let joined = buffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                rawTurns.append(HistoricalTurn(role: role, content: joined, timestamp: currentDate, modelName: "aider"))
            }
            buffer.removeAll()
        }

        for line in raw.components(separatedBy: .newlines) {
            if line.hasPrefix("# aider chat started at ") {
                flush()
                currentRole = nil
                let datePart = String(line.dropFirst("# aider chat started at ".count)).trimmingCharacters(in: .whitespaces)
                if let d = Self.aiderDateFormatter.date(from: datePart) {
                    currentDate = d
                }
            } else if line.hasPrefix("#### ") {
                let text = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if currentRole != .user {
                    flush()
                    currentRole = .user
                }
                if !text.isEmpty { buffer.append(text) }
            } else if line.hasPrefix("> ") && currentRole == nil {
                continue
            } else {
                if currentRole == .user && !line.trimmingCharacters(in: .whitespaces).isEmpty {
                    flush()
                    currentRole = .assistant
                }
                if currentRole == .assistant {
                    buffer.append(line)
                }
            }
        }
        flush()

        if rawTurns.isEmpty {
            return try extractMarkdownOrText(artifact: artifact, redactionPolicy: redactionPolicy)
        }

        return try finalizeConversationalRecord(
            artifact: artifact,
            title: artifact.title,
            rawTurns: rawTurns,
            createdAt: rawTurns.first?.timestamp ?? artifact.modifiedAt,
            updatedAt: rawTurns.last?.timestamp ?? artifact.modifiedAt,
            workingDirectory: URL(fileURLWithPath: artifact.sourcePath).deletingLastPathComponent().path,
            redactionPolicy: redactionPolicy
        )
    }

    // MARK: - ChatGPT & Claude.ai Export (`conversations.json`)

    private func extractChatGPTExport(
        artifact: DiscoveredMemoryArtifact,
        redactionPolicy: RedactionPolicy
    ) throws -> ExtractedHistoricalRecord {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: artifact.sourcePath)),
              let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw HistoricalExtractionError.unreadableFile(artifact.sourcePath)
        }

        let target: [String: Any]?
        if let recID = artifact.recordIdentifier {
            if recID.hasPrefix("idx-"), let idx = Int(recID.dropFirst(4)), idx < array.count {
                target = array[idx]
            } else {
                target = array.first { ($0["id"] as? String) == recID }
            }
        } else {
            target = array.first
        }
        guard let conv = target, let mapping = conv["mapping"] as? [String: Any] else {
            throw HistoricalExtractionError.unsupportedOrEmpty(artifact.title)
        }

        let title = (conv["title"] as? String) ?? artifact.title
        var rawTurns: [HistoricalTurn] = []

        for (_, nodeVal) in mapping {
            guard let node = nodeVal as? [String: Any],
                  let msg = node["message"] as? [String: Any],
                  let author = msg["author"] as? [String: Any],
                  let roleStr = (author["role"] as? String)?.lowercased(),
                  roleStr == "user" || roleStr == "assistant",
                  let content = msg["content"] as? [String: Any] else { continue }

            let parts = (content["parts"] as? [Any])?.compactMap { $0 as? String } ?? []
            let joined = parts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !joined.isEmpty else { continue }
            let ts = (msg["create_time"] as? Double).map { Date(timeIntervalSince1970: $0) } ?? artifact.modifiedAt
            let model = (msg["metadata"] as? [String: Any])?["model_slug"] as? String
            rawTurns.append(HistoricalTurn(role: roleStr == "user" ? .user : .assistant, content: joined, timestamp: ts, modelName: model))
        }

        rawTurns.sort { $0.timestamp < $1.timestamp }
        return try finalizeConversationalRecord(
            artifact: artifact,
            title: title,
            rawTurns: rawTurns,
            createdAt: rawTurns.first?.timestamp ?? artifact.modifiedAt,
            updatedAt: rawTurns.last?.timestamp ?? artifact.modifiedAt,
            workingDirectory: "",
            redactionPolicy: redactionPolicy
        )
    }

    private func extractClaudeWebExport(
        artifact: DiscoveredMemoryArtifact,
        redactionPolicy: RedactionPolicy
    ) throws -> ExtractedHistoricalRecord {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: artifact.sourcePath)),
              let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw HistoricalExtractionError.unreadableFile(artifact.sourcePath)
        }

        let target: [String: Any]?
        if let recID = artifact.recordIdentifier {
            if recID.hasPrefix("idx-"), let idx = Int(recID.dropFirst(4)), idx < array.count {
                target = array[idx]
            } else {
                target = array.first { ($0["uuid"] as? String) == recID }
            }
        } else {
            target = array.first
        }
        guard let conv = target, let messages = conv["chat_messages"] as? [[String: Any]] else {
            throw HistoricalExtractionError.unsupportedOrEmpty(artifact.title)
        }

        let title = (conv["name"] as? String) ?? artifact.title
        var rawTurns: [HistoricalTurn] = []
        for msg in messages {
            let sender = (msg["sender"] as? String)?.lowercased() ?? ""
            guard sender == "human" || sender == "user" || sender == "assistant" else { continue }
            let text = extractTextContent(from: msg["text"] ?? msg["content"])
            guard !text.isEmpty else { continue }
            let ts = (msg["created_at"] as? String).flatMap(parseISO) ?? artifact.modifiedAt
            rawTurns.append(HistoricalTurn(
                role: (sender == "human" || sender == "user") ? .user : .assistant,
                content: text,
                timestamp: ts,
                modelName: "claude"
            ))
        }

        return try finalizeConversationalRecord(
            artifact: artifact,
            title: title,
            rawTurns: rawTurns,
            createdAt: rawTurns.first?.timestamp ?? artifact.modifiedAt,
            updatedAt: rawTurns.last?.timestamp ?? artifact.modifiedAt,
            workingDirectory: "",
            redactionPolicy: redactionPolicy
        )
    }

    // MARK: - Generic JSONL fallback

    private func extractGenericJSONL(
        artifact: DiscoveredMemoryArtifact,
        redactionPolicy: RedactionPolicy
    ) throws -> ExtractedHistoricalRecord {
        guard let raw = try? String(contentsOfFile: artifact.sourcePath, encoding: .utf8) else {
            throw HistoricalExtractionError.unreadableFile(artifact.sourcePath)
        }
        var rawTurns: [HistoricalTurn] = []
        for line in raw.components(separatedBy: .newlines) where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            let roleStr = ((obj["role"] as? String) ?? (obj["type"] as? String) ?? "").lowercased()
            let role: ChatRole
            if roleStr == "user" || roleStr == "human" { role = .user }
            else if roleStr == "assistant" || roleStr == "model" || roleStr == "ai" { role = .assistant }
            else { continue }
            let text = extractTextContent(from: obj["content"] ?? obj["text"] ?? obj["message"])
            guard !text.isEmpty else { continue }
            rawTurns.append(HistoricalTurn(role: role, content: text, timestamp: artifact.modifiedAt))
        }
        return try finalizeConversationalRecord(
            artifact: artifact,
            title: artifact.title,
            rawTurns: rawTurns,
            createdAt: artifact.modifiedAt,
            updatedAt: artifact.modifiedAt,
            workingDirectory: "",
            redactionPolicy: redactionPolicy
        )
    }

    // MARK: - Redaction & Durable Extraction Pipeline

    private func finalizeConversationalRecord(
        artifact: DiscoveredMemoryArtifact,
        title: String,
        rawTurns: [HistoricalTurn],
        createdAt: Date,
        updatedAt: Date,
        workingDirectory: String,
        redactionPolicy: RedactionPolicy
    ) throws -> ExtractedHistoricalRecord {
        guard !rawTurns.isEmpty else {
            throw HistoricalExtractionError.unsupportedOrEmpty(artifact.title)
        }

        var redactionReports: [RedactionResult] = []
        let safeTitleRes = SensitiveDataRedactor.redact(title, policy: redactionPolicy)
        redactionReports.append(safeTitleRes)

        var safeTurns: [HistoricalTurn] = []
        safeTurns.reserveCapacity(rawTurns.count)
        for turn in rawTurns {
            let red = SensitiveDataRedactor.redact(turn.content, policy: redactionPolicy)
            redactionReports.append(red)
            safeTurns.append(HistoricalTurn(
                id: turn.id,
                role: turn.role,
                content: red.redactedText,
                timestamp: turn.timestamp,
                modelName: turn.modelName
            ))
        }

        // Extract durable memories (Decision / Preference / Rule / Fix / Fact / Todo) across redacted turn pairs
        var durableItems: [ExtractedMemoryItem] = []
        var seenKeys = Set<String>()
        var idx = 0
        while idx < safeTurns.count {
            let cur = safeTurns[idx]
            if cur.role == .user {
                let nextReply = (idx + 1 < safeTurns.count && safeTurns[idx + 1].role == .assistant)
                    ? safeTurns[idx + 1].content : ""
                let extracted = MemoryExtractor.extractFromTurn(
                    userPrompt: cur.content,
                    assistantReply: nextReply,
                    projectTag: artifact.projectTag,
                    redactionPolicy: redactionPolicy
                )
                for item in extracted {
                    let k = "\(item.kind.rawValue):\(item.content.lowercased())"
                    if seenKeys.insert(k).inserted {
                        durableItems.append(item)
                    }
                }
                idx += nextReply.isEmpty ? 1 : 2
            } else {
                idx += 1
            }
            if durableItems.count >= 12 { break }
        }

        return ExtractedHistoricalRecord(
            artifact: artifact,
            title: safeTitleRes.redactedText,
            createdAt: createdAt,
            updatedAt: updatedAt,
            workingDirectory: workingDirectory,
            turns: safeTurns,
            rawDocumentBody: "",
            extractedItems: durableItems,
            redaction: SensitiveDataRedactor.mergeFindings(redactionReports)
        )
    }

    // MARK: - Helpers

    private func extractTextContent(from raw: Any?) -> String {
        guard let raw else { return "" }
        if let str = raw as? String {
            return str.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let array = raw as? [Any] {
            var parts: [String] = []
            for item in array {
                if let s = item as? String {
                    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { parts.append(t) }
                } else if let dict = item as? [String: Any] {
                    if let type = (dict["type"] as? String)?.lowercased(),
                       type != "text" && type != "input_text" && type != "output_text" && !type.isEmpty {
                        continue
                    }
                    if let t = dict["text"] as? String, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        parts.append(t.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                }
            }
            return parts.joined(separator: "\n")
        }
        if let dict = raw as? [String: Any] {
            if let t = dict["text"] as? String { return t.trimmingCharacters(in: .whitespacesAndNewlines) }
            if let c = dict["content"] { return extractTextContent(from: c) }
        }
        return ""
    }

    private func deriveTitleFromTurns(_ turns: [HistoricalTurn], fallback: String, prefix: String) -> String {
        if let firstUser = turns.first(where: { $0.role == .user }) {
            let summary = MarkdownVaultStore.singleLineSummary(firstUser.content, maxLength: 56)
            if !summary.isEmpty {
                return "\(prefix): \(summary)"
            }
        }
        return fallback
    }

    private func parseISO(_ raw: String) -> Date? {
        if let d = Self.isoFractional.date(from: raw) { return d }
        return Self.isoStandard.date(from: raw)
    }

    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoStandard: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let aiderDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()
}
