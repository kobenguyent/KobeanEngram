import AppKit
import Combine
import Foundation
import KobeanEngramCore
import SwiftUI

public enum SidebarDestination: String, Hashable, CaseIterable, Identifiable {
    case chat
    case vault
    case importHistory
    case providers
    case settings

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .chat: return "AI Workspace"
        case .vault: return "Memory Logbook"
        case .importHistory: return "Import & Migrate"
        case .providers: return "AI Providers"
        case .settings: return "Settings & Brain"
        }
    }

    public var systemImage: String {
        switch self {
        case .chat: return "bubble.left.and.text.bubble.right"
        case .vault: return "book.pages"
        case .importHistory: return "tray.and.arrow.down"
        case .providers: return "cpu"
        case .settings: return "slider.horizontal.3"
        }
    }
}

public enum UpdateUIState: Equatable {
    case idle
    case checking
    case upToDate(version: String)
    case noReleases
    case available(release: GitHubRelease, version: SemanticVersion, asset: GitHubReleaseAsset?)
    case downloading(release: GitHubRelease, progress: Double)
    case readyToInstall(downloaded: DownloadedUpdate)
    case failed(message: String)
}

@MainActor
public final class AppState: ObservableObject {
    // Navigation & UI
    @Published public var selectedDestination: SidebarDestination = .chat
    @Published public var showRecallInspector: Bool = true
    @Published public var showUpdateSheet: Bool = false
    @Published public var statusBannerMessage: String?

    // Settings & Persistence
    @Published public var settings: AppSettings
    @Published public var providers: [AIProviderConfig]
    @Published public var probeResults: [String: LocalProviderProbeResult] = [:]
    @Published public var sessions: [ChatSession]
    @Published public var selectedSessionID: UUID?

    // Chat Streaming State
    @Published public var isGenerating: Bool = false
    @Published public var isDistilling: Bool = false
    @Published public var generationStartedAt: Date?
    @Published public var liveActivityStatus: String = ""
    @Published public var liveActivityHistory: [String] = []
    @Published public var activeRecallBundle: RecallBundle?
    @Published public var inspectedMessageRecall: [RecallHitSnapshot]?
    @Published public var chatErrorMessage: String?

    // Vault State
    @Published public var vaultDocuments: [EngramDocument] = []
    @Published public var vaultStats: VaultStats = VaultStats()
    @Published public var selectedDocumentPath: String?

    // Historical Import & Auto-Discovery State
    @Published public var discoveredArtifacts: [DiscoveredMemoryArtifact] = []
    @Published public var importedReceipts: [String: ImportedArtifactReceipt] = [:]
    @Published public var isDiscoveringHistory: Bool = false
    @Published public var isImportingHistory: Bool = false
    @Published public var importProgressFraction: Double = 0
    @Published public var importProgressText: String = ""
    @Published public var lastImportSummary: HistoricalImportSummary?

    // Updates
    @Published public var updateState: UpdateUIState = .idle

    // Services
    public private(set) var vaultStore: MarkdownVaultStore
    public let recallEngine = TemporalRecallEngine()
    public let secretStore = KeychainSecretStore.shared
    public let providerRouter = UnifiedProviderRouter()
    public let updateService = UpdateService()
    public let discoveryService = HistoricalMemoryDiscoveryService()
    public let historyExtractor = HistoricalMemoryExtractor()
    public let historyImporter = HistoricalMemoryImporter()

    private var generationTask: Task<Void, Never>?
    private var terminationObserver: NSObjectProtocol?
    private let supportDir: URL

    public init(supportDirectory: URL? = nil, launchBackgroundTasks: Bool = true) {
        let dir: URL
        if let supportDirectory {
            dir = supportDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config")
            dir = appSupport.appendingPathComponent("KobeanEngram", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.supportDir = dir

        let loadedSettings = Self.loadJSON(AppSettings.self, from: dir.appendingPathComponent("settings.json"))
            ?? AppSettings()
        var loadedProviders = Self.loadJSON([AIProviderConfig].self, from: dir.appendingPathComponent("providers.json"))
            ?? AIProviderConfig.defaultProviders()
        // Auto-migrate any newly added built-in providers (e.g. Antigravity CLI) into existing saved configs
        for builtIn in AIProviderConfig.defaultProviders() {
            if !loadedProviders.contains(where: { $0.id == builtIn.id || $0.kind == builtIn.kind }) {
                loadedProviders.append(builtIn)
            }
        }
        let loadedSessions = Self.loadJSON([ChatSession].self, from: dir.appendingPathComponent("sessions.json"))
            ?? []
        let loadedReceipts = Self.loadJSON([String: ImportedArtifactReceipt].self, from: dir.appendingPathComponent("imported-manifest.json"))
            ?? [:]

        self.settings = loadedSettings
        self.providers = loadedProviders
        self.importedReceipts = loadedReceipts
        self.vaultStore = MarkdownVaultStore(rootPath: loadedSettings.vaultPath, redactionPolicy: loadedSettings.redaction)

        if loadedSessions.isEmpty {
            let initial = ChatSession(
                title: "First Engram Session",
                workingDirectory: loadedSettings.defaultWorkingDirectory,
                activeProviderID: loadedProviders.first?.id ?? "provider-ollama"
            )
            self.sessions = [initial]
            self.selectedSessionID = initial.id
        } else {
            self.sessions = loadedSessions
            self.selectedSessionID = loadedSessions.first?.id
        }

        reloadVault()

        let router = self.providerRouter
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak router] _ in
            router?.shutdownAllSync()
        }

        if launchBackgroundTasks {
            Task {
                await refreshProviders()
                if settings.autoImportNewHistoryOnLaunch {
                    await syncNewHistoricalItems(isLaunchSync: true)
                }
                if settings.checkUpdatesOnLaunch {
                    await checkForUpdates(userInitiated: false)
                }
            }
        }
    }

    deinit {
        if let observer = terminationObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        providerRouter.shutdownAllSync()
    }

    public func shutdownBackgroundWorkersSync() {
        providerRouter.shutdownAllSync()
    }

    // MARK: - Computed Helpers

    public var currentSessionIndex: Int? {
        guard let id = selectedSessionID else { return nil }
        return sessions.firstIndex(where: { $0.id == id })
    }

    public var currentSession: ChatSession? {
        guard let idx = currentSessionIndex else { return nil }
        return sessions[idx]
    }

    public var activeProvider: AIProviderConfig? {
        if let session = currentSession,
           let matched = providers.first(where: { $0.id == session.activeProviderID }) {
            return matched
        }
        return providers.first
    }

    // MARK: - Persistence

    public func persistState() {
        vaultStore.redactionPolicy = settings.redaction
        Self.saveJSON(settings, to: supportDir.appendingPathComponent("settings.json"))
        Self.saveJSON(providers, to: supportDir.appendingPathComponent("providers.json"))
        // Redact sensitive info BEFORE persisting session history to sessions.json on disk!
        let sanitizedSessions = sessions.map { session -> ChatSession in
            var copy = session
            copy.title = SensitiveDataRedactor.redactString(copy.title, policy: settings.redaction)
            copy.messages = copy.messages.map { msg in
                var m = msg
                m.content = SensitiveDataRedactor.redactString(m.content, policy: settings.redaction)
                return m
            }
            return copy
        }
        Self.saveJSON(sanitizedSessions, to: supportDir.appendingPathComponent("sessions.json"))
        Self.saveJSON(importedReceipts, to: supportDir.appendingPathComponent("imported-manifest.json"))
    }

    private static func loadJSON<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }

    private static func saveJSON<T: Encodable>(_ value: T, to url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(value) {
            try? data.write(to: url, options: .atomic)
        }
    }

    // MARK: - Vault & Cognitive Recall

    public func reloadVault() {
        vaultStore = MarkdownVaultStore(rootPath: settings.vaultPath, redactionPolicy: settings.redaction)
        do {
            let stats = try recallEngine.rebuild(from: vaultStore)
            vaultDocuments = recallEngine.allDocuments()
            vaultStats = stats
            if selectedDocumentPath == nil || !vaultDocuments.contains(where: { $0.relativePath == selectedDocumentPath }) {
                selectedDocumentPath = vaultDocuments.first?.relativePath
            }
        } catch {
            flashStatus("Vault error: \(error.localizedDescription)")
        }
    }

    public func updateVaultPath(_ newPath: String) {
        settings.vaultPath = newPath
        persistState()
        reloadVault()
        flashStatus("Switched vault to \(newPath)")
    }

    public func saveVaultDocument(relativePath: String, content: String) {
        do {
            vaultStore.redactionPolicy = settings.redaction
            let result = try vaultStore.saveDocumentWithRedaction(relativePath: relativePath, content: content)
            reloadVault()
            _ = try? ExternalBridgeExporter.exportBridgeSnapshot(store: vaultStore, recallEngine: recallEngine)
            if result.redaction.didRedact {
                flashStatus("Saved \(relativePath) — redacted \(result.redaction.totalRedactions) sensitive item(s) (\(result.redaction.summaryDescription))")
            } else {
                flashStatus("Saved \(relativePath) & refreshed recall index")
            }
        } catch {
            flashStatus("Save failed: \(error.localizedDescription)")
        }
    }

    public func createTopicNote(title: String, initialContent: String = "") {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let bullets = initialContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? ["- Fact: Created topic note for \(trimmed)."]
            : initialContent.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        do {
            let doc = try vaultStore.upsertTopicNote(topicTitle: trimmed, bullets: bullets)
            reloadVault()
            selectedDocumentPath = doc.relativePath
            selectedDestination = .vault
            flashStatus("Created \(doc.relativePath)")
        } catch {
            flashStatus("Could not create topic: \(error.localizedDescription)")
        }
    }

    public func deleteVaultDocument(relativePath: String) {
        do {
            try vaultStore.deleteDocument(relativePath: relativePath)
            reloadVault()
            flashStatus("Deleted \(relativePath)")
        } catch {
            flashStatus("Delete failed: \(error.localizedDescription)")
        }
    }

    public func rememberCoreFact(_ text: String, kind: MemoryItemKind = .rule) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        vaultStore.redactionPolicy = settings.redaction
        let redResult = SensitiveDataRedactor.redact(trimmed, policy: settings.redaction)
        let proj = currentSession?.projectTag ?? ""
        let tags = MemoryExtractor.deriveTags(from: redResult.redactedText, projectTag: proj)
        let item = ExtractedMemoryItem(kind: kind, content: redResult.redactedText, tags: tags)
        do {
            let saved = try vaultStore.appendCoreMemoryWithRedaction(item: item)
            let merged = SensitiveDataRedactor.mergeFindings([redResult, saved.redaction])
            reloadVault()
            _ = try? ExternalBridgeExporter.exportBridgeSnapshot(store: vaultStore, recallEngine: recallEngine)
            if merged.didRedact {
                flashStatus("Pinned to MEMORY.md — redacted \(merged.totalRedactions) sensitive item(s) (\(merged.summaryDescription))")
            } else {
                flashStatus("Pinned to MEMORY.md")
            }
        } catch {
            flashStatus("Failed to save memory: \(error.localizedDescription)")
        }
    }

    public func exportExternalBridge() -> URL? {
        do {
            let url = try ExternalBridgeExporter.exportBridgeSnapshot(store: vaultStore, recallEngine: recallEngine)
            flashStatus("Exported \(url.lastPathComponent) for external CLI tools")
            return url
        } catch {
            flashStatus("Export failed: \(error.localizedDescription)")
            return nil
        }
    }

    public func openVaultInFinder() {
        try? vaultStore.ensureVaultStructure()
        NSWorkspace.shared.open(vaultStore.rootURL)
    }

    // MARK: - Historical Auto-Discovery, Locate, Extract & Import

    /// Auto-discovers all local AI histories and automatically imports ONLY new unseen items
    /// (with sensitive-data redaction & SHA-256 fingerprint deduplication).
    public func syncNewHistoricalItems(isLaunchSync: Bool = false) async {
        guard !isDiscoveringHistory, !isImportingHistory else { return }
        isDiscoveringHistory = true
        isImportingHistory = true
        importProgressFraction = 0.05
        importProgressText = isLaunchSync ? "Scanning for new AI history on launch…" : "Scanning for new AI history…"

        let store = MarkdownVaultStore(rootPath: settings.vaultPath, redactionPolicy: settings.redaction)
        let discovery = discoveryService
        let importer = historyImporter
        let policy = settings.redaction
        let existingSnapshot = importedReceipts
        let options = HistoricalImportOptions(
            reimportExisting: false,
            includeInChatSidebar: false,
            linkImportedContextsInCoreMemory: settings.autoImportLinkContextsInCoreMemory
        )

        let progressHandler: @Sendable (Int, Int, String) -> Void = { [weak self] current, total, title in
            let fraction = Double(current) / Double(max(1, total))
            Task { @MainActor [weak self] in
                self?.importProgressFraction = fraction
                self?.importProgressText = "Auto-importing \(current)/\(total): \(title)"
            }
        }

        let includeProtectedFolders = !isLaunchSync
        let (discovered, summary, updatedReceipts) = await Task.detached(priority: .utility) { () -> ([DiscoveredMemoryArtifact], HistoricalImportSummary, [String: ImportedArtifactReceipt]) in
            var receipts = existingSnapshot
            let result = importer.syncNewItemsOnLaunch(
                discoveryService: discovery,
                includeTCCProtectedFolders: includeProtectedFolders,
                into: store,
                existingReceipts: &receipts,
                redactionPolicy: policy,
                options: options,
                onProgress: progressHandler
            )
            return (result.discovered, result.summary, receipts)
        }.value

        discoveredArtifacts = discovered
        importedReceipts = updatedReceipts
        isDiscoveringHistory = false
        isImportingHistory = false
        importProgressFraction = 1.0
        importProgressText = ""

        if summary.importedCount > 0 {
            lastImportSummary = summary
            reloadVault()
            _ = try? ExternalBridgeExporter.exportBridgeSnapshot(store: vaultStore, recallEngine: recallEngine)
            persistState()

            var msg = isLaunchSync
                ? "Auto-imported \(summary.importedCount) new AI history item(s) on launch"
                : "Synced \(summary.importedCount) new AI history item(s) into memory vault"
            if summary.totalSensitiveItemsRedacted > 0 {
                msg += " · redacted \(summary.totalSensitiveItemsRedacted) sensitive item(s)"
            }
            flashStatus(msg)
        } else if !isLaunchSync {
            flashStatus("All \(discovered.count) discovered AI history item(s) are already up to date in your vault")
        }
    }

    public func runHistoricalAutoDiscovery(additionalRoots: [URL] = []) async {
        guard !isDiscoveringHistory else { return }
        isDiscoveringHistory = true
        let excludePath = settings.vaultPath
        let service = discoveryService

        let found = await Task.detached(priority: .userInitiated) {
            service.discoverAll(
                additionalWorkspaceRoots: additionalRoots,
                excludeVaultPath: excludePath
            )
        }.value

        discoveredArtifacts = found
        isDiscoveringHistory = false
        let newCount = found.filter { importedReceipts[$0.id] == nil }.count
        flashStatus("Discovered \(found.count) historical AI item(s) across your Mac (\(newCount) new)")
    }

    public func locateAndScanCustomURL(_ url: URL) async {
        let excludePath = settings.vaultPath
        let service = discoveryService

        let customFound = await Task.detached(priority: .userInitiated) {
            service.discoverCustomLocation(url: url, excludeVaultPath: excludePath)
        }.value

        guard !customFound.isEmpty else {
            flashStatus("No supported AI memory, context, or chat files found in \(url.lastPathComponent)")
            return
        }

        var mergedByID = Dictionary(uniqueKeysWithValues: discoveredArtifacts.map { ($0.id, $0) })
        for item in customFound {
            mergedByID[item.id] = item
        }
        discoveredArtifacts = mergedByID.values.sorted { $0.modifiedAt > $1.modifiedAt }
        flashStatus("Located \(customFound.count) importable item(s) from \(url.lastPathComponent)")
    }

    public func revealArtifactInFinder(_ artifact: DiscoveredMemoryArtifact) {
        let url = URL(fileURLWithPath: artifact.sourcePath)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            flashStatus("File no longer exists at \(artifact.sourcePath)")
        }
    }

    public func extractPreview(for artifact: DiscoveredMemoryArtifact) async -> Result<ExtractedHistoricalRecord, Error> {
        let extractor = historyExtractor
        let policy = settings.redaction
        return await Task.detached(priority: .userInitiated) {
            do {
                let record = try extractor.extract(artifact: artifact, redactionPolicy: policy)
                return .success(record)
            } catch {
                return .failure(error)
            }
        }.value
    }

    public func importHistoricalArtifacts(
        _ artifacts: [DiscoveredMemoryArtifact],
        options: HistoricalImportOptions
    ) async {
        guard !isImportingHistory, !artifacts.isEmpty else { return }
        isImportingHistory = true
        importProgressFraction = 0.02
        importProgressText = "Preparing import…"
        lastImportSummary = nil

        let store = MarkdownVaultStore(rootPath: settings.vaultPath, redactionPolicy: settings.redaction)
        let importer = historyImporter
        let policy = settings.redaction
        let existingSnapshot = importedReceipts

        let progressHandler: @Sendable (Int, Int, String) -> Void = { [weak self] current, total, title in
            let fraction = Double(current) / Double(max(1, total))
            Task { @MainActor [weak self] in
                self?.importProgressFraction = fraction
                self?.importProgressText = "Importing \(current)/\(total): \(title)"
            }
        }

        let (summary, updatedReceipts) = await Task.detached(priority: .userInitiated) { () -> (HistoricalImportSummary, [String: ImportedArtifactReceipt]) in
            var receipts = existingSnapshot
            let result = importer.importArtifacts(
                artifacts,
                into: store,
                existingReceipts: &receipts,
                redactionPolicy: policy,
                options: options,
                onProgress: progressHandler
            )
            return (result, receipts)
        }.value

        importedReceipts = updatedReceipts
        if options.includeInChatSidebar && !summary.importedChatSessions.isEmpty {
            sessions.insert(contentsOf: summary.importedChatSessions, at: 0)
        }
        lastImportSummary = summary
        isImportingHistory = false
        importProgressFraction = 1.0
        importProgressText = ""

        reloadVault()
        _ = try? ExternalBridgeExporter.exportBridgeSnapshot(store: vaultStore, recallEngine: recallEngine)
        persistState()

        var msg = "Imported \(summary.importedCount) item(s) into memory vault"
        if summary.totalSensitiveItemsRedacted > 0 {
            msg += " · redacted \(summary.totalSensitiveItemsRedacted) sensitive item(s)"
        }
        if summary.skippedAlreadyImportedCount > 0 {
            msg += " · skipped \(summary.skippedAlreadyImportedCount) already imported"
        }
        flashStatus(msg)
    }

    // MARK: - Providers & Discovery

    public func refreshProviders() async {
        let probed = await LocalProviderDetector.probeAll(providers: providers, secretStore: secretStore)
        self.probeResults = probed

        var updated = providers
        for idx in updated.indices {
            let id = updated[idx].id
            if let result = probed[id] {
                if !result.discoveredModels.isEmpty {
                    updated[idx].availableModels = result.discoveredModels
                    if !result.discoveredModels.contains(updated[idx].model),
                       let first = result.discoveredModels.first {
                        updated[idx].model = first
                    }
                }
                if let exe = result.resolvedExecutablePath, updated[idx].executablePath.isEmpty {
                    updated[idx].executablePath = exe
                }
            }
        }
        providers = updated

        // If the current session's active provider isn't ready yet, auto-switch to the first ready provider
        if let idx = currentSessionIndex, sessions[idx].messages.isEmpty {
            let curID = sessions[idx].activeProviderID
            if probed[curID]?.authState != .ready,
               let firstReady = providers.first(where: { probed[$0.id]?.authState == .ready }) {
                sessions[idx].activeProviderID = firstReady.id
            }
        }
        persistState()
    }

    public func updateProvider(_ provider: AIProviderConfig) {
        if let idx = providers.firstIndex(where: { $0.id == provider.id }) {
            providers[idx] = provider
        } else {
            providers.append(provider)
        }
        persistState()
        Task { await refreshProviders() }
    }

    public func addCustomProvider(name: String, kind: ProviderKind, baseURL: String, model: String, executablePath: String, customArgs: String) {
        let provider = AIProviderConfig(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? kind.displayName : name,
            kind: kind,
            baseURL: baseURL,
            model: model.isEmpty ? (kind.defaultModels.first ?? "default") : model,
            executablePath: executablePath,
            customCLIArguments: customArgs
        )
        providers.append(provider)
        persistState()
        Task { await refreshProviders() }
    }

    public func removeProvider(id: String) {
        providers.removeAll { $0.id == id }
        secretStore.deleteAPIKey(forProviderID: id)
        persistState()
    }

    public func saveAPIKey(_ key: String, forProviderID providerID: String) {
        do {
            try secretStore.saveAPIKey(key, forProviderID: providerID)
            flashStatus("API key saved securely in macOS Keychain")
            Task { await refreshProviders() }
        } catch {
            flashStatus("Keychain error: \(error.localizedDescription)")
        }
    }

    public func launchCLIAuthenticationInTerminal(for provider: AIProviderConfig) {
        let cmd = provider.kind.authTerminalCommand ?? provider.executablePath
        guard !cmd.isEmpty else { return }
        let escaped = cmd.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = """
        tell application "Terminal"
            activate
            do script "\(escaped)"
        end tell
        """
        if let appleScript = NSAppleScript(source: script) {
            var errorInfo: NSDictionary?
            appleScript.executeAndReturnError(&errorInfo)
            if errorInfo == nil {
                flashStatus("Opened Terminal to authenticate \(provider.name)")
            }
        }
    }

    // MARK: - Sessions

    public func createNewSession(workingDirectory: String? = nil) {
        // Reload vault so any external edits (Obsidian/VS Code) are immediately ready for recall in this new chat
        reloadVault()
        let preferredProvider = providers.first(where: { probeResults[$0.id]?.authState == .ready })?.id
            ?? activeProvider?.id
            ?? providers.first?.id
            ?? "provider-ollama"
        let dir = workingDirectory ?? settings.defaultWorkingDirectory
        let tag = dir.isEmpty ? "" : MarkdownVaultStore.slugifyTag(URL(fileURLWithPath: dir).lastPathComponent)
        let session = ChatSession(
            title: "New Session",
            workingDirectory: dir,
            projectTag: tag,
            activeProviderID: preferredProvider
        )
        sessions.insert(session, at: 0)
        selectedSessionID = session.id
        selectedDestination = .chat
        activeRecallBundle = nil
        inspectedMessageRecall = nil
        persistState()
    }

    public func deleteSession(id: UUID) {
        sessions.removeAll { $0.id == id }
        let router = providerRouter
        Task { await router.closeSession(id) }
        if selectedSessionID == id {
            selectedSessionID = sessions.first?.id
        }
        if sessions.isEmpty {
            createNewSession()
        } else {
            persistState()
        }
    }

    public func setSessionProvider(providerID: String) {
        guard let idx = currentSessionIndex else { return }
        sessions[idx].activeProviderID = providerID
        sessions[idx].updatedAt = Date()
        persistState()
    }

    public func setSessionWorkingDirectory(_ path: String) {
        guard let idx = currentSessionIndex else { return }
        let previousPath = sessions[idx].workingDirectory
        let sessionID = sessions[idx].id
        sessions[idx].workingDirectory = path
        if !path.isEmpty {
            sessions[idx].projectTag = MarkdownVaultStore.slugifyTag(URL(fileURLWithPath: path).lastPathComponent)
        }
        if previousPath != path {
            let router = providerRouter
            Task { await router.closeSession(sessionID) }
        }
        persistState()
    }

    public func setSessionProjectTag(_ tag: String) {
        guard let idx = currentSessionIndex else { return }
        sessions[idx].projectTag = MarkdownVaultStore.slugifyTag(tag)
        persistState()
    }

    // MARK: - Send Message & Automatic Cognitive Logbook

    public func stopGeneration() {
        generationTask?.cancel()
        generationTask = nil
        isGenerating = false
        generationStartedAt = nil
        liveActivityStatus = ""
        liveActivityHistory = []
    }

    public func sendMessage(_ rawInput: String) {
        let prompt = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !isGenerating else { return }
        guard let sessionIdx = currentSessionIndex else { return }

        chatErrorMessage = nil

        // Handle built-in slash commands locally without wasting tokens
        if prompt.lowercased().hasPrefix("/remember ") {
            let fact = String(prompt.dropFirst("/remember ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            let redFact = SensitiveDataRedactor.redact(fact, policy: settings.redaction)
            rememberCoreFact(fact, kind: .rule)
            sessions[sessionIdx].messages.append(ChatMessage(
                role: .user,
                content: SensitiveDataRedactor.redactString(prompt, policy: settings.redaction)
            ))
            sessions[sessionIdx].messages.append(ChatMessage(
                role: .assistant,
                content: "Pinned to **MEMORY.md** so every AI provider will recall this across all future sessions:\n\n> \(redFact.redactedText)",
                providerName: "KobeanEngram Vault",
                modelName: "Core Memory",
                loggedToPath: "MEMORY.md",
                redactedItemCount: redFact.totalRedactions,
                redactionSummary: redFact.didRedact ? redFact.summaryDescription : nil
            ))
            persistState()
            return
        }

        if prompt.lowercased().hasPrefix("/recall ") {
            let query = String(prompt.dropFirst("/recall ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            let bundle = recallEngine.recall(
                query: query,
                projectTag: sessions[sessionIdx].projectTag,
                config: settings.recall
            )
            activeRecallBundle = bundle
            showRecallInspector = true
            let lines = bundle.hits.isEmpty
                ? "No matching episodic or topic engrams found for `\(query)` (Core `MEMORY.md` is still active)."
                : bundle.hits.map { hit in
                    let pct = Int(hit.combinedScore * 100)
                    let via = hit.viaAssociation ? " _(associated)_" : ""
                    return "- **\(hit.chunk.relativePath)** (\(pct)%\(via)): \(MarkdownVaultStore.singleLineSummary(hit.chunk.text, maxLength: 140))"
                }.joined(separator: "\n")
            sessions[sessionIdx].messages.append(ChatMessage(role: .user, content: prompt))
            sessions[sessionIdx].messages.append(ChatMessage(
                role: .assistant,
                content: "### Recall Preview for \"\(query)\"\n\(lines)",
                providerName: "KobeanEngram Recall",
                modelName: "BM25 + Temporal Decay",
                recalledMemoryPaths: bundle.hits.map(\.chunk.relativePath),
                recalledSummary: bundle.hits.map { $0.toSnapshot() }
            ))
            persistState()
            return
        }

        if prompt.lowercased() == "/distill" {
            Task { await distillRecentLogbooks() }
            return
        }

        guard let provider = activeProvider else {
            chatErrorMessage = "No AI provider selected. Open AI Providers to configure one."
            return
        }

        // Auto-name session from first user message (redacted so secrets never become session titles)
        if sessions[sessionIdx].messages.isEmpty || sessions[sessionIdx].title == "New Session" || sessions[sessionIdx].title == "First Engram Session" {
            let safePrompt = SensitiveDataRedactor.redactString(prompt, policy: settings.redaction)
            let compact = MarkdownVaultStore.singleLineSummary(safePrompt, maxLength: 48)
            sessions[sessionIdx].title = compact
        }

        // 1. Perform Cue-Triggered Cognitive Recall across the entire Markdown Vault!
        let sessionID = sessions[sessionIdx].id
        let priorHistory = sessions[sessionIdx].messages
        let projectTag = sessions[sessionIdx].projectTag
        let workingDir = sessions[sessionIdx].workingDirectory
        let existingAntigravityConversationID = sessions[sessionIdx].antigravityConversationID
        let lastSyncedAntigravityMessageID = sessions[sessionIdx].antigravityLastSyncedMessageID
        let transcriptPath = sessions[sessionIdx].transcriptRelativePath
        let recallBundle = recallEngine.recall(
            query: prompt,
            projectTag: projectTag,
            config: settings.recall
        )
        self.activeRecallBundle = recallBundle
        self.inspectedMessageRecall = nil

        let userMsg = ChatMessage(role: .user, content: prompt)
        let assistantID = UUID()
        let placeholderAssistant = ChatMessage(
            id: assistantID,
            role: .assistant,
            content: "",
            providerID: provider.id,
            providerName: provider.name,
            modelName: provider.model,
            recalledMemoryPaths: recallBundle.hits.map(\.chunk.relativePath),
            recalledSummary: recallBundle.hits.map { $0.toSnapshot() }
        )

        sessions[sessionIdx].messages.append(userMsg)
        sessions[sessionIdx].messages.append(placeholderAssistant)
        sessions[sessionIdx].updatedAt = Date()
        persistState()

        var sysParts: [String] = []
        if !provider.systemPromptOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sysParts.append(provider.systemPromptOverride.trimmingCharacters(in: .whitespacesAndNewlines))
        } else {
            sysParts.append("You are an intelligent, helpful AI assistant inside KobeanEngram. You have persistent cross-session memory backed by the user's local Markdown logbook.")
        }
        if !recallBundle.formattedPromptBlock.isEmpty {
            sysParts.append(recallBundle.formattedPromptBlock)
        }
        let finalSystemPrompt = sysParts.joined(separator: "\n\n")
        let apiKey = secretStore.resolveAPIKey(for: provider).key

        var continuationPrompt: String?
        if provider.kind == .antigravityCLI,
           let existingCID = existingAntigravityConversationID, !existingCID.isEmpty,
           let lastSyncedID = lastSyncedAntigravityMessageID,
           let syncIdx = priorHistory.lastIndex(where: { $0.id == lastSyncedID }) {
            let previouslyRecalled = Set(
                priorHistory[...syncIdx]
                    .filter { $0.role == .assistant }
                    .flatMap(\.recalledMemoryPaths)
            )
            continuationPrompt = LocalCLIProviderClient.composeAntigravityContinuationPrompt(
                userPrompt: prompt,
                priorHistory: priorHistory,
                lastSyncedMessageID: lastSyncedID,
                recallHits: recallBundle.hits,
                sessionTranscriptPath: transcriptPath,
                previouslyRecalledPaths: previouslyRecalled
            )
        }

        let request = ProviderTurnRequest(
            provider: provider,
            apiKey: apiKey,
            systemPrompt: finalSystemPrompt,
            history: priorHistory,
            userPrompt: prompt,
            workingDirectory: workingDir,
            sessionID: sessionID,
            externalConversationID: provider.kind == .antigravityCLI ? existingAntigravityConversationID : nil,
            continuationUserPrompt: continuationPrompt
        )

        isGenerating = true
        generationStartedAt = Date()
        liveActivityStatus = "Recalled \(recallBundle.hits.count) engram(s) · Contacting \(provider.name)…"
        liveActivityHistory = []

        generationTask = Task { [weak self] in
            guard let self else { return }
            let statusCallback: @Sendable (String) -> Void = { [weak self] statusLine in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.liveActivityStatus = statusLine
                    if self.liveActivityHistory.last != statusLine {
                        self.liveActivityHistory.append(statusLine)
                        if self.liveActivityHistory.count > 12 {
                            self.liveActivityHistory.removeFirst(self.liveActivityHistory.count - 12)
                        }
                    }
                }
            }
            let conversationIDCallback: @Sendable (String) -> Void = { [weak self] cid in
                Task { @MainActor [weak self] in
                    guard let self,
                          let sIdx = self.sessions.firstIndex(where: { $0.id == sessionID }) else {
                        return
                    }
                    if self.sessions[sIdx].antigravityConversationID != cid {
                        self.sessions[sIdx].antigravityConversationID = cid
                        self.persistState()
                    }
                }
            }
            let deltaCallback: @Sendable (String) -> Void = { [weak self] delta in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.appendStreamDelta(delta, sessionID: sessionID, messageID: assistantID)
                }
            }
            do {
                let rawReply = try await self.providerRouter.streamTurn(
                    request,
                    onStatus: statusCallback,
                    onConversationID: conversationIDCallback,
                    onDelta: deltaCallback
                )

                await MainActor.run {
                    let cleanReply = MemoryExtractor.stripEngramNoteTags(from: rawReply)
                    self.finalizeAssistantTurn(
                        sessionID: sessionID,
                        messageID: assistantID,
                        userPrompt: prompt,
                        rawReply: rawReply,
                        cleanReply: cleanReply,
                        provider: provider,
                        recalledPaths: recallBundle.hits.map(\.chunk.relativePath)
                    )
                    self.isGenerating = false
                    self.generationStartedAt = nil
                    self.liveActivityStatus = ""
                    self.liveActivityHistory = []
                    self.generationTask = nil
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.isGenerating = false
                    self.generationStartedAt = nil
                    self.liveActivityStatus = ""
                    self.liveActivityHistory = []
                    self.generationTask = nil
                }
            } catch ProviderClientError.cancelled {
                await MainActor.run {
                    self.isGenerating = false
                    self.generationStartedAt = nil
                    self.liveActivityStatus = ""
                    self.liveActivityHistory = []
                    self.generationTask = nil
                }
            } catch {
                await MainActor.run {
                    self.chatErrorMessage = error.localizedDescription
                    if let sIdx = self.sessions.firstIndex(where: { $0.id == sessionID }),
                       let mIdx = self.sessions[sIdx].messages.firstIndex(where: { $0.id == assistantID }),
                       self.sessions[sIdx].messages[mIdx].content.isEmpty {
                        self.sessions[sIdx].messages[mIdx].content = "_Error: \(error.localizedDescription)_"
                    }
                    self.isGenerating = false
                    self.generationStartedAt = nil
                    self.liveActivityStatus = ""
                    self.liveActivityHistory = []
                    self.generationTask = nil
                    self.persistState()
                }
            }
        }
    }

    private func appendStreamDelta(_ delta: String, sessionID: UUID, messageID: UUID) {
        guard let sIdx = sessions.firstIndex(where: { $0.id == sessionID }),
              let mIdx = sessions[sIdx].messages.firstIndex(where: { $0.id == messageID }) else {
            return
        }
        sessions[sIdx].messages[mIdx].content += delta
    }

    private func finalizeAssistantTurn(
        sessionID: UUID,
        messageID: UUID,
        userPrompt: String,
        rawReply: String,
        cleanReply: String,
        provider: AIProviderConfig,
        recalledPaths: [String]
    ) {
        guard let sIdx = sessions.firstIndex(where: { $0.id == sessionID }),
              let mIdx = sessions[sIdx].messages.firstIndex(where: { $0.id == messageID }) else {
            return
        }

        sessions[sIdx].messages[mIdx].content = cleanReply.isEmpty ? rawReply : cleanReply
        sessions[sIdx].updatedAt = Date()
        if provider.kind == .antigravityCLI {
            sessions[sIdx].antigravityLastSyncedMessageID = messageID
        }

        if settings.recall.autoRecordLogbook {
            vaultStore.redactionPolicy = settings.redaction
            let extracted = MemoryExtractor.extractFromTurn(
                userPrompt: userPrompt,
                assistantReply: rawReply,
                projectTag: sessions[sIdx].projectTag,
                redactionPolicy: settings.redaction
            )
            do {
                let transcriptSaved = try vaultStore.saveSessionTranscriptWithRedaction(sessions[sIdx])
                sessions[sIdx].transcriptRelativePath = transcriptSaved.relativePath

                let logbookSaved = try vaultStore.appendLogbookEntryWithRedaction(
                    userPrompt: userPrompt,
                    assistantReply: cleanReply.isEmpty ? rawReply : cleanReply,
                    providerName: provider.name,
                    modelName: provider.model,
                    projectTag: sessions[sIdx].projectTag,
                    extractedItems: extracted,
                    sessionTranscriptPath: transcriptSaved.relativePath,
                    recalledPaths: recalledPaths
                )
                let mergedRedaction = SensitiveDataRedactor.mergeFindings([logbookSaved.redaction])
                sessions[sIdx].messages[mIdx].loggedToPath = logbookSaved.relativePath
                sessions[sIdx].messages[mIdx].redactedItemCount = mergedRedaction.totalRedactions
                sessions[sIdx].messages[mIdx].redactionSummary = mergedRedaction.didRedact ? mergedRedaction.summaryDescription : nil
                if mergedRedaction.didRedact {
                    flashStatus("Protected memory: redacted \(mergedRedaction.totalRedactions) sensitive item(s) (\(mergedRedaction.summaryDescription))")
                }
                reloadVault()
                _ = try? ExternalBridgeExporter.exportBridgeSnapshot(store: vaultStore, recallEngine: recallEngine)
            } catch {
                flashStatus("Logbook write warning: \(error.localizedDescription)")
            }
        }
        persistState()
    }

    // MARK: - AI Memory Consolidation ("Sleep / Distill")

    public func distillRecentLogbooks() async {
        guard !isDistilling, let provider = activeProvider else { return }
        let logbooks = vaultDocuments.filter { $0.tier == .episodic }.prefix(3)
        guard !logbooks.isEmpty else {
            flashStatus("No daily logbook entries to distill yet.")
            return
        }

        isDistilling = true
        defer { isDistilling = false }

        let excerpt = logbooks.map { doc in
            let body = MarkdownVaultStore.stripFrontmatter(doc.content)
            return "### \(doc.relativePath)\n" + String(body.suffix(3500))
        }.joined(separator: "\n\n")

        let existingTopics = vaultDocuments.filter { $0.tier == .semantic }.map(\.title)
        let prompt = MemoryExtractor.buildDistillationPrompt(
            episodicExcerpt: excerpt,
            existingTopicNames: existingTopics,
            redactionPolicy: settings.redaction
        )

        let req = ProviderTurnRequest(
            provider: provider,
            apiKey: secretStore.resolveAPIKey(for: provider).key,
            systemPrompt: "You distill raw AI conversation logbooks into clean, structured semantic Markdown knowledge notes.",
            history: [],
            userPrompt: prompt
        )

        do {
            let output = try await providerRouter.streamTurn(req) { _ in }
            let proposals = MemoryExtractor.parseDistillationOutput(output, redactionPolicy: settings.redaction)
            guard !proposals.isEmpty else {
                flashStatus("Distillation finished — no new durable topic updates needed.")
                return
            }

            var writtenTopics: [String] = []
            for proposal in proposals {
                if !proposal.bullets.isEmpty {
                    let doc = try vaultStore.upsertTopicNote(
                        topicTitle: proposal.topicTitle,
                        bullets: proposal.bullets,
                        tags: proposal.tags
                    )
                    writtenTopics.append(doc.relativePath)
                }
                for rule in proposal.coreRuleCandidates {
                    let cleaned = rule.replacingOccurrences(of: "- Rule:", with: "").trimmingCharacters(in: .whitespaces)
                    if !cleaned.isEmpty {
                        _ = try vaultStore.appendCoreMemory(item: ExtractedMemoryItem(kind: .rule, content: cleaned))
                    }
                }
            }
            reloadVault()
            _ = try? ExternalBridgeExporter.exportBridgeSnapshot(store: vaultStore, recallEngine: recallEngine)
            flashStatus("Distilled memories into \(writtenTopics.joined(separator: ", "))")
        } catch {
            flashStatus("Distillation failed: \(error.localizedDescription)")
        }
    }

    // MARK: - GitHub Releases Auto-Update

    public func checkForUpdates(userInitiated: Bool) async {
        updateState = .checking
        do {
            let outcome = try await updateService.checkForUpdate(
                repository: settings.githubRepository,
                currentVersionString: AppSettings.currentAppVersion(),
                includePrereleases: settings.includePrereleases
            )
            switch outcome {
            case .updateAvailable(let release, let latestVersion, let asset):
                updateState = .available(release: release, version: latestVersion, asset: asset)
                if userInitiated {
                    showUpdateSheet = true
                }
            case .upToDate(let current, _):
                updateState = .upToDate(version: current.description)
                if userInitiated {
                    showUpdateSheet = true
                }
            case .noReleasesPublished:
                updateState = .noReleases
                if userInitiated {
                    showUpdateSheet = true
                }
            }
        } catch {
            if userInitiated {
                updateState = .failed(message: error.localizedDescription)
                showUpdateSheet = true
            } else {
                updateState = .idle
            }
        }
    }

    public func downloadUpdate(release: GitHubRelease, asset: GitHubReleaseAsset?) async {
        updateState = .downloading(release: release, progress: 0.02)
        do {
            let downloaded = try await updateService.downloadUpdate(release: release, asset: asset) { [weak self] progress in
                Task { @MainActor in
                    self?.updateState = .downloading(release: release, progress: progress)
                }
            }
            updateState = .readyToInstall(downloaded: downloaded)
        } catch {
            updateState = .failed(message: error.localizedDescription)
        }
    }

    /// Launches the detached updater helper script and terminates KobeanEngram so the new version replaces and relaunches cleanly.
    public func installDownloadedUpdateAndQuit(_ downloaded: DownloadedUpdate) {
        do {
            let plan = UpdateInstaller.makeDefaultPlan(downloadedAssetURL: downloaded.localFileURL)
            try UpdateInstaller.launchDetachedInstaller(plan: plan)
            persistState()
            shutdownBackgroundWorkersSync()

            // Dismiss modal update sheet before terminating so AppKit never blocks NSApp.terminate(nil).
            showUpdateSheet = false
            for win in NSApp.windows {
                for sheet in win.sheets {
                    win.endSheet(sheet, returnCode: .cancel)
                    sheet.orderOut(nil)
                }
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                for win in NSApp.windows {
                    for sheet in win.sheets {
                        win.endSheet(sheet, returnCode: .cancel)
                        sheet.orderOut(nil)
                    }
                    win.orderOut(nil)
                }
                NSApp.terminate(nil)
            }
            // Failsafe: state is already persisted and background workers shut down, so guarantee exit for the updater.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                exit(0)
            }
        } catch {
            updateState = .failed(message: error.localizedDescription)
        }
    }

    public func flashStatus(_ message: String) {
        statusBannerMessage = message
        Task {
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            if self.statusBannerMessage == message {
                self.statusBannerMessage = nil
            }
        }
    }
}
