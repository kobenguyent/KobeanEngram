import Foundation
import SQLite3

/// Auto-discovers pre-existing AI memories, project context/rule files, CLI sessions,
/// and chat histories across macOS (Gemini CLI, Antigravity CLI, GitHub Copilot CLI,
/// OpenCode SQLite DB, Claude Code, Codex CLI, LM Studio, Aider, Workspace Contexts,
/// and manually located folders or ChatGPT/Claude export files).
public struct HistoricalMemoryDiscoveryService: Sendable {

    public static let contextFileNames: Set<String> = [
        "CLAUDE.md",
        "GEMINI.md",
        "AGENTS.md",
        "MEMORY.md",
        "QODER.md",
        "CODEBUDDY.md",
        ".cursorrules",
        ".windsurfrules",
        "copilot-instructions.md"
    ]

    public init() {}

    /// Returns true if `url` resides inside a macOS TCC-protected user folder
    /// (`~/Desktop`, `~/Documents`, or `~/Downloads`), which triggers a macOS permission dialog
    /// on first access (and repeatedly on ad-hoc signed builds).
    public static func isTCCProtectedFolder(
        _ url: URL,
        homeURL: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Bool {
        let stdPath = url.standardizedFileURL.path.lowercased()
        let homePath = homeURL.standardizedFileURL.path.lowercased()
        let protectedRelatives = ["desktop", "documents", "downloads"]
        for rel in protectedRelatives {
            let prefix = homePath.hasSuffix("/") ? "\(homePath)\(rel)" : "\(homePath)/\(rel)"
            if stdPath == prefix || stdPath.hasPrefix(prefix + "/") {
                return true
            }
        }
        return false
    }

    public func defaultWorkspaceScanRoots(
        homeURL: URL = FileManager.default.homeDirectoryForCurrentUser,
        includeTCCProtectedFolders: Bool = true
    ) -> [URL] {
        // Check includeTCCProtectedFolders BEFORE calling FileManager.fileExists so macOS
        // never receives a stat() inside ~/Desktop during silent background launch syncs.
        let candidates = includeTCCProtectedFolders
            ? [
                "Desktop/projects",
                "Desktop/Projects",
                "Projects",
                "Developer",
                "Code",
                "Workspace",
                "repos"
            ]
            : [
                "Projects",
                "Developer",
                "Code",
                "Workspace",
                "repos"
            ]
        var seen = Set<String>()
        var roots: [URL] = []
        let fm = FileManager.default
        for rel in candidates {
            let url = homeURL.appendingPathComponent(rel, isDirectory: true).standardizedFileURL
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                let lower = url.path.lowercased()
                if seen.insert(lower).inserted {
                    roots.append(url)
                }
            }
        }
        return roots
    }

    /// Performs a comprehensive read-only auto-discovery across known local AI tool directories
    /// plus workspace project roots.
    public func discoverAll(
        homeURL: URL = FileManager.default.homeDirectoryForCurrentUser,
        additionalWorkspaceRoots: [URL] = [],
        excludeVaultPath: String? = nil,
        includeTCCProtectedFolders: Bool = true
    ) -> [DiscoveredMemoryArtifact] {
        var found: [DiscoveredMemoryArtifact] = []

        found.append(contentsOf: discoverGeminiCLI(homeURL: homeURL))
        found.append(contentsOf: discoverAntigravityCLI(homeURL: homeURL))
        found.append(contentsOf: discoverCopilotCLI(homeURL: homeURL))
        found.append(contentsOf: discoverOpenCode(homeURL: homeURL))
        found.append(contentsOf: discoverClaudeCode(homeURL: homeURL))
        found.append(contentsOf: discoverCodexCLI(homeURL: homeURL))
        found.append(contentsOf: discoverLMStudio(homeURL: homeURL))
        found.append(contentsOf: discoverOllamaDesktop(homeURL: homeURL))
        found.append(contentsOf: discoverAider(homeURL: homeURL))

        var scanRoots = defaultWorkspaceScanRoots(
            homeURL: homeURL,
            includeTCCProtectedFolders: includeTCCProtectedFolders
        )
        for extra in additionalWorkspaceRoots {
            let std = extra.standardizedFileURL
            if !includeTCCProtectedFolders && Self.isTCCProtectedFolder(std, homeURL: homeURL) {
                continue
            }
            if !scanRoots.contains(where: { $0.path.lowercased() == std.path.lowercased() }) {
                scanRoots.append(std)
            }
        }

        for root in scanRoots {
            found.append(contentsOf: discoverWorkspaceContexts(in: root, excludeVaultPath: excludeVaultPath))
        }

        // Deduplicate by artifact fingerprint and sort newest first
        var uniqueByID: [String: DiscoveredMemoryArtifact] = [:]
        for item in found {
            uniqueByID[item.id] = item
        }
        return uniqueByID.values.sorted { $0.modifiedAt > $1.modifiedAt }
    }

    /// Manually locates and classifies a user-chosen file or directory (supports ChatGPT/Claude exports,
    /// `.jsonl` transcripts, `.md`/`.txt` memories, SQLite OpenCode DBs, or project folders).
    public func discoverCustomLocation(
        url: URL,
        excludeVaultPath: String? = nil
    ) -> [DiscoveredMemoryArtifact] {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return [] }

        if isDir.boolValue {
            var results = discoverWorkspaceContexts(in: url, excludeVaultPath: excludeVaultPath)
            // Also scan direct chat/json/jsonl files inside the chosen folder
            if let items = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey], options: [.skipsHiddenFiles]) {
                for file in items {
                    let ext = file.pathExtension.lowercased()
                    if ext == "json" || ext == "jsonl" || ext == "md" || ext == "txt" {
                        results.append(contentsOf: classifySingleFile(file))
                    }
                }
            }
            var unique: [String: DiscoveredMemoryArtifact] = [:]
            for r in results { unique[r.id] = r }
            return unique.values.sorted { $0.modifiedAt > $1.modifiedAt }
        } else {
            return classifySingleFile(url)
        }
    }

    // MARK: - Per-Provider Discovery

    private func discoverGeminiCLI(homeURL: URL) -> [DiscoveredMemoryArtifact] {
        var results: [DiscoveredMemoryArtifact] = []
        let fm = FileManager.default
        let geminiDir = homeURL.appendingPathComponent(".gemini", isDirectory: true)

        let globalMD = geminiDir.appendingPathComponent("GEMINI.md")
        if let meta = fileMeta(globalMD), meta.size > 0 {
            results.append(DiscoveredMemoryArtifact(
                source: .geminiCLI,
                kind: .contextRules,
                title: "Gemini Global Instructions (GEMINI.md)",
                projectTag: "gemini-global",
                sourcePath: globalMD.path,
                fileSizeBytes: meta.size,
                modifiedAt: meta.modifiedAt,
                detail: "~/.gemini/GEMINI.md"
            ))
        }

        let tmpDir = geminiDir.appendingPathComponent("tmp", isDirectory: true)
        guard let projectDirs = try? fm.contentsOfDirectory(at: tmpDir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return results
        }

        for projURL in projectDirs {
            let chatsDir = projURL.appendingPathComponent("chats", isDirectory: true)
            guard let chatFiles = try? fm.contentsOfDirectory(at: chatsDir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey], options: [.skipsHiddenFiles]) else {
                continue
            }
            let projectName = projURL.lastPathComponent
            for file in chatFiles {
                let ext = file.pathExtension.lowercased()
                guard ext == "jsonl" || ext == "json" else { continue }
                guard let meta = fileMeta(file), meta.size > 20 else { continue }
                let stem = file.deletingPathExtension().lastPathComponent
                results.append(DiscoveredMemoryArtifact(
                    source: .geminiCLI,
                    kind: .chatSession,
                    title: "Gemini Session (\(projectName)) — \(stem)",
                    projectTag: projectName,
                    sourcePath: file.path,
                    fileSizeBytes: meta.size,
                    modifiedAt: meta.modifiedAt,
                    detail: "Gemini CLI chat in \(projectName)"
                ))
            }
        }
        return results
    }

    private func discoverAntigravityCLI(homeURL: URL) -> [DiscoveredMemoryArtifact] {
        var results: [DiscoveredMemoryArtifact] = []
        let fm = FileManager.default
        let brainDir = homeURL.appendingPathComponent(".gemini/antigravity-cli/brain", isDirectory: true)
        guard let convDirs = try? fm.contentsOfDirectory(at: brainDir, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey], options: [.skipsHiddenFiles]) else {
            return results
        }

        for convURL in convDirs {
            let shortID = String(convURL.lastPathComponent.prefix(8))
            let transcriptURL = convURL
                .appendingPathComponent(".system_generated/logs/transcript.jsonl")
            if let meta = fileMeta(transcriptURL), meta.size > 40 {
                results.append(DiscoveredMemoryArtifact(
                    source: .antigravityCLI,
                    kind: .chatSession,
                    title: "Antigravity Session (\(shortID))",
                    projectTag: "antigravity",
                    sourcePath: transcriptURL.path,
                    fileSizeBytes: meta.size,
                    modifiedAt: meta.modifiedAt,
                    detail: "Antigravity CLI transcript"
                ))
            }

            // Also discover saved markdown artifacts (implementation plans, reports, notes) inside the brain dir
            if let entries = try? fm.contentsOfDirectory(at: convURL, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey], options: [.skipsHiddenFiles]) {
                for md in entries where md.pathExtension.lowercased() == "md" {
                    guard let meta = fileMeta(md), meta.size > 40 else { continue }
                    results.append(DiscoveredMemoryArtifact(
                        source: .antigravityCLI,
                        kind: .savedMemory,
                        title: "Antigravity Artifact: \(md.deletingPathExtension().lastPathComponent) (\(shortID))",
                        projectTag: "antigravity",
                        sourcePath: md.path,
                        fileSizeBytes: meta.size,
                        modifiedAt: meta.modifiedAt,
                        detail: "Saved Markdown artifact"
                    ))
                }
            }
        }
        return results
    }

    private func discoverCopilotCLI(homeURL: URL) -> [DiscoveredMemoryArtifact] {
        var results: [DiscoveredMemoryArtifact] = []
        let fm = FileManager.default
        let copilotDir = homeURL.appendingPathComponent(".copilot", isDirectory: true)

        let instr = copilotDir.appendingPathComponent("copilot-instructions.md")
        if let meta = fileMeta(instr), meta.size > 0 {
            results.append(DiscoveredMemoryArtifact(
                source: .copilotCLI,
                kind: .contextRules,
                title: "Copilot Global Instructions",
                projectTag: "copilot-global",
                sourcePath: instr.path,
                fileSizeBytes: meta.size,
                modifiedAt: meta.modifiedAt,
                detail: "~/.copilot/copilot-instructions.md"
            ))
        }

        let sessionsDir = copilotDir.appendingPathComponent("session-state", isDirectory: true)
        guard let sessionDirs = try? fm.contentsOfDirectory(at: sessionsDir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return results
        }
        for sDir in sessionDirs {
            let eventsURL = sDir.appendingPathComponent("events.jsonl")
            guard let meta = fileMeta(eventsURL), meta.size > 40 else { continue }
            let shortID = String(sDir.lastPathComponent.prefix(8))
            results.append(DiscoveredMemoryArtifact(
                source: .copilotCLI,
                kind: .chatSession,
                title: "Copilot CLI Session (\(shortID))",
                projectTag: "copilot",
                sourcePath: eventsURL.path,
                fileSizeBytes: meta.size,
                modifiedAt: meta.modifiedAt,
                detail: "GitHub Copilot CLI events.jsonl"
            ))
        }
        return results
    }

    private func discoverOpenCode(homeURL: URL) -> [DiscoveredMemoryArtifact] {
        var results: [DiscoveredMemoryArtifact] = []
        let agentsMD = homeURL.appendingPathComponent(".config/opencode/AGENTS.md")
        if let meta = fileMeta(agentsMD), meta.size > 0 {
            results.append(DiscoveredMemoryArtifact(
                source: .openCodeCLI,
                kind: .contextRules,
                title: "OpenCode Global Agents Rules (AGENTS.md)",
                projectTag: "opencode-global",
                sourcePath: agentsMD.path,
                fileSizeBytes: meta.size,
                modifiedAt: meta.modifiedAt,
                detail: "~/.config/opencode/AGENTS.md"
            ))
        }

        let dbURL = homeURL.appendingPathComponent(".local/share/opencode/opencode.db")
        if FileManager.default.fileExists(atPath: dbURL.path) {
            results.append(contentsOf: discoverOpenCodeSQLiteSessions(dbURL: dbURL))
        }
        return results
    }

    public func discoverOpenCodeSQLiteSessions(dbURL: URL) -> [DiscoveredMemoryArtifact] {
        var db: OpaquePointer?
        let openFlags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(dbURL.path, &db, openFlags, nil) == SQLITE_OK, let db else {
            return []
        }
        defer { sqlite3_close(db) }

        var results: [DiscoveredMemoryArtifact] = []
        let sql = """
        SELECT s.id, COALESCE(s.title, ''), COALESCE(s.directory, ''), COALESCE(s.time_updated, s.time_created, 0),
               (SELECT COUNT(*) FROM message m WHERE m.session_id = s.id) as msg_count
        FROM session s
        ORDER BY COALESCE(s.time_updated, s.time_created, 0) DESC
        LIMIT 200;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return []
        }
        defer { sqlite3_finalize(stmt) }

        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let idPtr = sqlite3_column_text(stmt, 0) else { continue }
            let sessionID = String(cString: idPtr)
            let rawTitle = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
            let directory = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
            let rawTime = sqlite3_column_int64(stmt, 3)
            let msgCount = Int(sqlite3_column_int(stmt, 4))
            guard msgCount > 0 else { continue }

            let updatedAt = Self.dateFromEpoch(rawTime)
            let projectName = directory.isEmpty ? "opencode" : URL(fileURLWithPath: directory).lastPathComponent
            let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "OpenCode Session (\(String(sessionID.prefix(8))))"
                : rawTitle

            results.append(DiscoveredMemoryArtifact(
                source: .openCodeCLI,
                kind: .chatSession,
                title: title,
                projectTag: projectName,
                sourcePath: dbURL.path,
                recordIdentifier: sessionID,
                fileSizeBytes: msgCount * 320,
                modifiedAt: updatedAt,
                detail: "\(msgCount) messages · \(directory.isEmpty ? "OpenCode DB" : directory)"
            ))
        }
        return results
    }

    private func discoverClaudeCode(homeURL: URL) -> [DiscoveredMemoryArtifact] {
        var results: [DiscoveredMemoryArtifact] = []
        let fm = FileManager.default
        let claudeDir = homeURL.appendingPathComponent(".claude", isDirectory: true)

        let globalMD = claudeDir.appendingPathComponent("CLAUDE.md")
        if let meta = fileMeta(globalMD), meta.size > 0 {
            results.append(DiscoveredMemoryArtifact(
                source: .claudeCode,
                kind: .contextRules,
                title: "Claude Code Global Rules (CLAUDE.md)",
                projectTag: "claude-global",
                sourcePath: globalMD.path,
                fileSizeBytes: meta.size,
                modifiedAt: meta.modifiedAt,
                detail: "~/.claude/CLAUDE.md"
            ))
        }

        let projectsDir = claudeDir.appendingPathComponent("projects", isDirectory: true)
        guard let projDirs = try? fm.contentsOfDirectory(at: projectsDir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return results
        }

        for projURL in projDirs {
            let projName = projURL.lastPathComponent
                .split(separator: "-").last.map(String.init) ?? projURL.lastPathComponent

            // Auto-saved Claude memory markdown files under memory/
            let memDir = projURL.appendingPathComponent("memory", isDirectory: true)
            if let memFiles = try? fm.contentsOfDirectory(at: memDir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey], options: [.skipsHiddenFiles]) {
                for f in memFiles where f.pathExtension.lowercased() == "md" {
                    guard let meta = fileMeta(f), meta.size > 0 else { continue }
                    results.append(DiscoveredMemoryArtifact(
                        source: .claudeCode,
                        kind: .savedMemory,
                        title: "Claude Memory (\(projName)): \(f.deletingPathExtension().lastPathComponent)",
                        projectTag: projName,
                        sourcePath: f.path,
                        fileSizeBytes: meta.size,
                        modifiedAt: meta.modifiedAt,
                        detail: "Claude Code project memory"
                    ))
                }
            }

            // Claude Code JSONL transcripts
            if let entries = try? fm.contentsOfDirectory(at: projURL, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey], options: [.skipsHiddenFiles]) {
                for f in entries where f.pathExtension.lowercased() == "jsonl" {
                    guard let meta = fileMeta(f), meta.size > 60 else { continue }
                    let shortID = String(f.deletingPathExtension().lastPathComponent.prefix(8))
                    results.append(DiscoveredMemoryArtifact(
                        source: .claudeCode,
                        kind: .chatSession,
                        title: "Claude Code Session (\(projName)) — \(shortID)",
                        projectTag: projName,
                        sourcePath: f.path,
                        fileSizeBytes: meta.size,
                        modifiedAt: meta.modifiedAt,
                        detail: "Claude Code JSONL session"
                    ))
                }
            }
        }
        return results
    }

    private func discoverCodexCLI(homeURL: URL) -> [DiscoveredMemoryArtifact] {
        var results: [DiscoveredMemoryArtifact] = []
        let fm = FileManager.default
        let codexDir = homeURL.appendingPathComponent(".codex", isDirectory: true)

        let agentsMD = codexDir.appendingPathComponent("AGENTS.md")
        if let meta = fileMeta(agentsMD), meta.size > 0 {
            results.append(DiscoveredMemoryArtifact(
                source: .codexCLI,
                kind: .contextRules,
                title: "Codex Global Instructions (AGENTS.md)",
                projectTag: "codex-global",
                sourcePath: agentsMD.path,
                fileSizeBytes: meta.size,
                modifiedAt: meta.modifiedAt,
                detail: "~/.codex/AGENTS.md"
            ))
        }

        let sessionsDir = codexDir.appendingPathComponent("sessions", isDirectory: true)
        guard let enumerator = fm.enumerator(
            at: sessionsDir,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return results
        }
        for case let fileURL as URL in enumerator {
            guard fileURL.pathExtension.lowercased() == "jsonl" else { continue }
            guard let meta = fileMeta(fileURL), meta.size > 60 else { continue }
            results.append(DiscoveredMemoryArtifact(
                source: .codexCLI,
                kind: .chatSession,
                title: "Codex Session — \(fileURL.deletingPathExtension().lastPathComponent)",
                projectTag: "codex",
                sourcePath: fileURL.path,
                fileSizeBytes: meta.size,
                modifiedAt: meta.modifiedAt,
                detail: "Codex CLI rollout transcript"
            ))
        }
        return results
    }

    private func discoverLMStudio(homeURL: URL) -> [DiscoveredMemoryArtifact] {
        var results: [DiscoveredMemoryArtifact] = []
        let fm = FileManager.default
        let convDir = homeURL.appendingPathComponent(".lmstudio/conversations", isDirectory: true)
        guard let files = try? fm.contentsOfDirectory(at: convDir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey], options: [.skipsHiddenFiles]) else {
            return results
        }
        for file in files where file.lastPathComponent.hasSuffix(".conversation.json") {
            guard let meta = fileMeta(file), meta.size > 40 else { continue }
            var title = "LM Studio Chat (\(file.deletingPathExtension().lastPathComponent))"
            if let data = try? Data(contentsOf: file),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let name = json["name"] as? String, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                title = "LM Studio: \(name)"
            }
            results.append(DiscoveredMemoryArtifact(
                source: .lmStudio,
                kind: .chatSession,
                title: title,
                projectTag: "lmstudio",
                sourcePath: file.path,
                fileSizeBytes: meta.size,
                modifiedAt: meta.modifiedAt,
                detail: "LM Studio local conversation"
            ))
        }
        return results
    }

    private func discoverOllamaDesktop(homeURL: URL) -> [DiscoveredMemoryArtifact] {
        let dbURL = homeURL.appendingPathComponent("Library/Application Support/Ollama/db.sqlite")
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return [] }
        return discoverOllamaSQLiteChats(dbURL: dbURL)
    }

    public func discoverOllamaSQLiteChats(dbURL: URL) -> [DiscoveredMemoryArtifact] {
        var db: OpaquePointer?
        let openFlags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(dbURL.path, &db, openFlags, nil) == SQLITE_OK, let db else {
            return []
        }
        defer { sqlite3_close(db) }

        var results: [DiscoveredMemoryArtifact] = []
        let sql = """
        SELECT c.id, COALESCE(c.title, ''), COALESCE(c.created_at, ''),
               (SELECT COUNT(*) FROM messages m WHERE m.chat_id = c.id) as msg_count
        FROM chats c
        ORDER BY c.created_at DESC
        LIMIT 200;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return []
        }
        defer { sqlite3_finalize(stmt) }

        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let idPtr = sqlite3_column_text(stmt, 0) else { continue }
            let chatID = String(cString: idPtr)
            let rawTitle = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
            let createdStr = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
            let msgCount = Int(sqlite3_column_int(stmt, 3))
            guard msgCount > 0 else { continue }

            let createdAt = Self.parseFlexibleDate(createdStr) ?? Date()
            let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Ollama Chat (\(String(chatID.prefix(8))))"
                : "Ollama: \(rawTitle)"

            results.append(DiscoveredMemoryArtifact(
                source: .ollamaDesktop,
                kind: .chatSession,
                title: title,
                projectTag: "ollama",
                sourcePath: dbURL.path,
                recordIdentifier: chatID,
                fileSizeBytes: msgCount * 280,
                modifiedAt: createdAt,
                detail: "\(msgCount) messages · Ollama Desktop DB"
            ))
        }
        return results
    }

    private func discoverAider(homeURL: URL) -> [DiscoveredMemoryArtifact] {
        var results: [DiscoveredMemoryArtifact] = []
        let globalHistory = homeURL.appendingPathComponent(".aider.chat.history.md")
        if let meta = fileMeta(globalHistory), meta.size > 20 {
            results.append(DiscoveredMemoryArtifact(
                source: .aider,
                kind: .chatHistory,
                title: "Aider Global Chat History",
                projectTag: "aider",
                sourcePath: globalHistory.path,
                fileSizeBytes: meta.size,
                modifiedAt: meta.modifiedAt,
                detail: "~/.aider.chat.history.md"
            ))
        }
        return results
    }

    public func discoverWorkspaceContexts(
        in rootURL: URL,
        excludeVaultPath: String? = nil
    ) -> [DiscoveredMemoryArtifact] {
        let fm = FileManager.default
        let ignoredDirs: Set<String> = [
            ".git", "node_modules", ".build", "build", "target", "dist", "out",
            "DerivedData", "Pods", ".venv", "venv", "__pycache__", ".idea"
        ]
        let normalizedExclude = excludeVaultPath.map { URL(fileURLWithPath: $0).standardizedFileURL.path }

        var results: [DiscoveredMemoryArtifact] = []

        func scan(dir: URL, depth: Int) {
            let stdPath = dir.standardizedFileURL.path
            if let excl = normalizedExclude, stdPath.hasPrefix(excl) { return }
            guard let entries = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .fileSizeKey, .contentModificationDateKey],
                options: []
            ) else { return }

            let projectName = dir.lastPathComponent
            for entry in entries {
                let name = entry.lastPathComponent
                let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
                if values?.isDirectory == true {
                    if name == ".github" && depth <= 2 {
                        let copilotInstr = entry.appendingPathComponent("copilot-instructions.md")
                        if let meta = fileMeta(copilotInstr), meta.size > 10 {
                            results.append(DiscoveredMemoryArtifact(
                                source: .workspaceContext,
                                kind: .contextRules,
                                title: "\(projectName) — .github/copilot-instructions.md",
                                projectTag: projectName,
                                sourcePath: copilotInstr.path,
                                fileSizeBytes: meta.size,
                                modifiedAt: meta.modifiedAt,
                                detail: "Project Copilot instructions"
                            ))
                        }
                    } else if depth < 2 && !ignoredDirs.contains(name) && !name.hasPrefix(".") {
                        scan(dir: entry, depth: depth + 1)
                    }
                    continue
                }

                guard values?.isRegularFile == true else { continue }
                if name == ".aider.chat.history.md", let meta = fileMeta(entry), meta.size > 20 {
                    results.append(DiscoveredMemoryArtifact(
                        source: .aider,
                        kind: .chatHistory,
                        title: "\(projectName) — Aider Chat History",
                        projectTag: projectName,
                        sourcePath: entry.path,
                        fileSizeBytes: meta.size,
                        modifiedAt: meta.modifiedAt,
                        detail: "Project Aider chat history"
                    ))
                } else if Self.contextFileNames.contains(name), let meta = fileMeta(entry), meta.size > 10 {
                    let kind: DiscoveredArtifactKind = name.uppercased() == "MEMORY.MD" ? .savedMemory : .contextRules
                    results.append(DiscoveredMemoryArtifact(
                        source: .workspaceContext,
                        kind: kind,
                        title: "\(projectName) — \(name)",
                        projectTag: projectName,
                        sourcePath: entry.path,
                        fileSizeBytes: meta.size,
                        modifiedAt: meta.modifiedAt,
                        detail: "Project AI context & memory file"
                    ))
                }
            }
        }

        scan(dir: rootURL, depth: 0)
        return results
    }

    // MARK: - Single File Auto-Classification (Manual Locate / Export Files)

    private func classifySingleFile(_ url: URL) -> [DiscoveredMemoryArtifact] {
        guard let meta = fileMeta(url), meta.size > 0 else { return [] }
        let name = url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        let parentName = url.deletingLastPathComponent().lastPathComponent

        if name == "opencode.db" || ext == "db" {
            let sessions = discoverOpenCodeSQLiteSessions(dbURL: url)
            if !sessions.isEmpty { return sessions }
        }

        if ext == "json" {
            if let data = try? Data(contentsOf: url),
               let parsed = try? JSONSerialization.jsonObject(with: data) {
                // ChatGPT or Claude.ai `conversations.json` array export!
                if let array = parsed as? [[String: Any]] {
                    var exportArtifacts: [DiscoveredMemoryArtifact] = []
                    for (idx, item) in array.prefix(200).enumerated() {
                        if item["mapping"] is [String: Any] {
                            let title = (item["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                            let updated = (item["update_time"] as? Double).map { Date(timeIntervalSince1970: $0) } ?? meta.modifiedAt
                            let convID = (item["id"] as? String) ?? "idx-\(idx)"
                            exportArtifacts.append(DiscoveredMemoryArtifact(
                                source: .chatGPTExport,
                                kind: .chatSession,
                                title: (title?.isEmpty == false ? title! : "ChatGPT Conversation #\(idx + 1)"),
                                projectTag: "chatgpt",
                                sourcePath: url.path,
                                recordIdentifier: convID,
                                fileSizeBytes: meta.size / max(1, array.count),
                                modifiedAt: updated,
                                detail: "ChatGPT conversations.json export"
                            ))
                        } else if item["chat_messages"] is [[String: Any]] {
                            let title = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                            let convID = (item["uuid"] as? String) ?? "idx-\(idx)"
                            exportArtifacts.append(DiscoveredMemoryArtifact(
                                source: .claudeExport,
                                kind: .chatSession,
                                title: (title?.isEmpty == false ? title! : "Claude.ai Conversation #\(idx + 1)"),
                                projectTag: "claude-web",
                                sourcePath: url.path,
                                recordIdentifier: convID,
                                fileSizeBytes: meta.size / max(1, array.count),
                                modifiedAt: meta.modifiedAt,
                                detail: "Claude.ai conversations.json export"
                            ))
                        }
                    }
                    if !exportArtifacts.isEmpty { return exportArtifacts }
                } else if let dict = parsed as? [String: Any] {
                    if dict["messages"] is [[String: Any]] {
                        let isLMS = url.lastPathComponent.hasSuffix(".conversation.json") || dict["lastUsedModel"] != nil
                        let title = (dict["name"] as? String) ?? url.deletingPathExtension().lastPathComponent
                        return [DiscoveredMemoryArtifact(
                            source: isLMS ? .lmStudio : .geminiCLI,
                            kind: .chatSession,
                            title: title,
                            projectTag: parentName,
                            sourcePath: url.path,
                            fileSizeBytes: meta.size,
                            modifiedAt: meta.modifiedAt,
                            detail: isLMS ? "LM Studio conversation" : "JSON chat session"
                        )]
                    }
                }
            }
        }

        if ext == "jsonl" {
            let source = detectJSONLSource(url: url)
            return [DiscoveredMemoryArtifact(
                source: source,
                kind: .chatSession,
                title: "\(source.displayName) — \(url.deletingPathExtension().lastPathComponent)",
                projectTag: parentName,
                sourcePath: url.path,
                fileSizeBytes: meta.size,
                modifiedAt: meta.modifiedAt,
                detail: "JSONL conversation transcript"
            )]
        }

        if ext == "md" || ext == "txt" || name.hasPrefix(".") {
            let isAider = name.contains("aider") && name.contains("history")
            return [DiscoveredMemoryArtifact(
                source: isAider ? .aider : .customFile,
                kind: isAider ? .chatHistory : .savedMemory,
                title: "\(parentName) — \(name)",
                projectTag: parentName,
                sourcePath: url.path,
                fileSizeBytes: meta.size,
                modifiedAt: meta.modifiedAt,
                detail: "Markdown / text memory or context"
            )]
        }

        return []
    }

    private func detectJSONLSource(url: URL) -> LegacyAISource {
        let lower = url.path.lowercased()
        if lower.contains("/.gemini/antigravity-cli/") { return .antigravityCLI }
        if lower.contains("/.gemini/") { return .geminiCLI }
        if lower.contains("/.copilot/") { return .copilotCLI }
        if lower.contains("/.claude/") { return .claudeCode }
        if lower.contains("/.codex/") { return .codexCLI }
        return .customFile
    }

    private func fileMeta(_ url: URL) -> (size: Int, modifiedAt: Date)? {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]),
              values.isRegularFile == true else {
            return nil
        }
        return (values.fileSize ?? 0, values.contentModificationDate ?? Date())
    }

    public static func dateFromEpoch(_ raw: Int64) -> Date {
        guard raw > 0 else { return Date() }
        // Handle milliseconds vs seconds
        let seconds = raw > 10_000_000_000 ? Double(raw) / 1000.0 : Double(raw)
        return Date(timeIntervalSince1970: seconds)
    }

    public static func parseFlexibleDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let epoch = Int64(trimmed) {
            return dateFromEpoch(epoch)
        }
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = isoFrac.date(from: trimmed) { return d }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: trimmed) { return d }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return df.date(from: trimmed)
    }
}
