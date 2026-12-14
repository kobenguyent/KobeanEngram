import AppKit
import KobeanEngramCore
import SwiftUI
import UniformTypeIdentifiers

public struct ImportMigrationView: View {
    @EnvironmentObject private var appState: AppState

    @State private var selectedSourceFilter: LegacyAISource? = nil
    @State private var selectedKindFilter: DiscoveredArtifactKind? = nil
    @State private var searchText: String = ""
    @State private var selectedArtifactIDs: Set<String> = []
    @State private var previewArtifactID: String?
    @State private var previewRecord: ExtractedHistoricalRecord?
    @State private var previewError: String?
    @State private var isLoadingPreview: Bool = false

    @State private var includeInChatSidebar: Bool = false
    @State private var reimportExisting: Bool = false
    @State private var linkContextsInCoreMemory: Bool = false

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            topActionBar
            Divider()
            sourceFilterStrip
            Divider()

            HSplitView {
                discoveredListPane
                    .frame(minWidth: 360, idealWidth: 440, maxWidth: 560)
                previewPane
                    .frame(minWidth: 380)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            bottomImportBar
        }
        .onAppear {
            if appState.discoveredArtifacts.isEmpty && !appState.isDiscoveringHistory {
                Task {
                    await appState.runHistoricalAutoDiscovery()
                    selectAllNewVisible()
                }
            }
        }
        .onChange(of: previewArtifactID) { _, newID in
            loadPreview(for: newID)
        }
    }

    // MARK: - Top Bar

    private var topActionBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Import & Migrate Pre-Existing AI Memory")
                    .font(.headline)
                Text("Auto-discover saved memories, project contexts (`CLAUDE.md`, `GEMINI.md`, `AGENTS.md`), and historical chats across your Mac — redacted before saving.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer()

            Button {
                locateCustomFileOrFolder()
            } label: {
                Label("Locate Folder / Export…", systemImage: "folder.badge.plus")
            }
            .buttonStyle(.bordered)
            .help("Scan any custom directory or import ChatGPT / Claude.ai conversations.json, JSONL transcripts, or Markdown files")

            Button {
                Task {
                    await appState.syncNewHistoricalItems(isLaunchSync: false)
                    selectAllNewVisible()
                }
            } label: {
                if appState.isDiscoveringHistory || appState.isImportingHistory {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Sync New Now", systemImage: "arrow.triangle.2.circlepath")
                }
            }
            .buttonStyle(.bordered)
            .disabled(appState.isDiscoveringHistory || appState.isImportingHistory)
            .help("Auto-discover and immediately import only new unseen items (redacted)")

            Button {
                Task {
                    await appState.runHistoricalAutoDiscovery()
                    selectAllNewVisible()
                }
            } label: {
                if appState.isDiscoveringHistory {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Auto-Discover", systemImage: "sparkle.magnifyingglass")
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(appState.isDiscoveringHistory || appState.isImportingHistory)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Filter Strip

    private var sourceFilterStrip: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Filter by title, path, or #project…", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(width: 240)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    sourceChip(title: "All (\(appState.discoveredArtifacts.count))", source: nil)
                    ForEach(discoveredSourcesWithCounts, id: \.0) { source, count in
                        sourceChip(title: "\(source.displayName) (\(count))", source: source)
                    }
                }
            }

            Spacer()

            Picker("Kind", selection: $selectedKindFilter) {
                Text("All Types").tag(DiscoveredArtifactKind?.none)
                ForEach(DiscoveredArtifactKind.allCases, id: \.self) { kind in
                    Text(kind.displayName).tag(DiscoveredArtifactKind?.some(kind))
                }
            }
            .frame(width: 145)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    // MARK: - Discovered Items List

    private var discoveredListPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("\(filteredArtifacts.count) found · \(selectedArtifactIDs.count) selected")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Select All New") {
                    selectAllNewVisible()
                }
                .font(.caption)
                .buttonStyle(.borderless)

                Button("Select All") {
                    for item in filteredArtifacts { selectedArtifactIDs.insert(item.id) }
                }
                .font(.caption)
                .buttonStyle(.borderless)

                Button("None") {
                    selectedArtifactIDs.removeAll()
                }
                .font(.caption)
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)

            Divider()

            if appState.isDiscoveringHistory {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Scanning local AI tools, SQLite session databases, and project workspaces…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredArtifacts.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "tray")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("No matching historical AI artifacts found.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text("Click Auto-Discover or Locate Folder / Export… to scan another folder or ChatGPT/Claude export.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 280)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filteredArtifacts) { artifact in
                    artifactRow(artifact)
                }
            }
        }
    }

    private func artifactRow(_ artifact: DiscoveredMemoryArtifact) -> some View {
        let isSelected = selectedArtifactIDs.contains(artifact.id)
        let isPreviewed = previewArtifactID == artifact.id
        let isImported = appState.importedReceipts[artifact.id] != nil

        return HStack(alignment: .top, spacing: 8) {
            Button {
                if isSelected {
                    selectedArtifactIDs.remove(artifact.id)
                } else {
                    selectedArtifactIDs.insert(artifact.id)
                }
            } label: {
                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .font(.body)
            }
            .buttonStyle(.plain)
            .padding(.top, 2)

            Button {
                previewArtifactID = artifact.id
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Image(systemName: artifact.source.iconSystemName)
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                        Text(artifact.title)
                            .font(.callout.weight(isPreviewed ? .semibold : .regular))
                            .lineLimit(1)
                        Spacer()
                        if isImported {
                            Label("Imported", systemImage: "checkmark.circle.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.green.opacity(0.16), in: Capsule())
                                .foregroundStyle(.green)
                        }
                    }

                    HStack(spacing: 6) {
                        Text(artifact.source.displayName)
                            .font(.caption2)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.14), in: Capsule())
                        Text(artifact.kind.displayName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        if !artifact.projectTag.isEmpty {
                            Text("#\(artifact.projectTag)")
                                .font(.caption2)
                                .foregroundStyle(Color.accentColor)
                        }
                        Spacer()
                        Text(artifact.modifiedAt, style: .date)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }

                    Text(artifact.sourcePath)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                appState.revealArtifactInFinder(artifact)
            } label: {
                Image(systemName: "folder")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Locate in Finder")
            .padding(.top, 2)
        }
        .padding(.vertical, 3)
        .listRowBackground(isPreviewed ? Color.accentColor.opacity(0.13) : Color.clear)
    }

    // MARK: - Right Extraction & Redaction Preview Pane

    private var previewPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let artifact = previewArtifact {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(artifact.title)
                            .font(.headline)
                            .lineLimit(2)
                        Text(artifact.sourcePath)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button {
                        appState.revealArtifactInFinder(artifact)
                    } label: {
                        Label("Locate in Finder", systemImage: "arrow.up.forward.square")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(12)

                Divider()

                if isLoadingPreview {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Extracting & redacting preview…")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let err = previewError {
                    VStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.title2)
                            .foregroundStyle(.orange)
                        Text(err)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let record = previewRecord {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            // Redaction Shield Status
                            HStack(spacing: 8) {
                                Image(systemName: "lock.shield.fill")
                                    .foregroundStyle(record.redaction.didRedact ? .teal : .green)
                                Text(record.redaction.didRedact
                                     ? "Auto-Redaction active: will scrub \(record.redaction.totalRedactions) sensitive item(s) (\(record.redaction.summaryDescription)) before persisting."
                                     : "Auto-Redaction active: no sensitive secrets or PII detected in this item.")
                                    .font(.caption)
                                    .foregroundStyle(record.redaction.didRedact ? .teal : .secondary)
                            }
                            .padding(9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background((record.redaction.didRedact ? Color.teal : Color.green).opacity(0.10), in: RoundedRectangle(cornerRadius: 8))

                            if let receipt = appState.importedReceipts[artifact.id] {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Already Imported on \(receipt.importedAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.green)
                                    ForEach(receipt.writtenVaultPaths, id: \.self) { path in
                                        Button("Open \(path) in Vault →") {
                                            appState.selectedDocumentPath = path
                                            appState.selectedDestination = .vault
                                        }
                                        .font(.caption)
                                        .buttonStyle(.link)
                                    }
                                }
                                .padding(9)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                            }

                            if !record.extractedItems.isEmpty {
                                GroupBox("Extracted Durable Memories (\(record.extractedItems.count))") {
                                    VStack(alignment: .leading, spacing: 5) {
                                        ForEach(record.extractedItems) { item in
                                            Text(item.formattedBullet)
                                                .font(.caption)
                                                .textSelection(.enabled)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(4)
                                }
                            }

                            if record.isConversational {
                                Text("Extracted Conversation Turns (\(record.turns.count)) — Redacted Preview")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                ForEach(record.turns.prefix(20)) { turn in
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(turn.role == .user ? "User" : (turn.modelName ?? artifact.source.displayName))
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(turn.role == .user ? Color.accentColor : .primary)
                                            Spacer()
                                            Text(turn.timestamp, style: .time)
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                        }
                                        Text(turn.content.count > 700 ? String(turn.content.prefix(700)) + "…" : turn.content)
                                            .font(.callout)
                                            .textSelection(.enabled)
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                                }
                                if record.turns.count > 20 {
                                    Text("…and \(record.turns.count - 20) additional turn(s) included in full import.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } else {
                                Text("Document Content (Redacted Preview)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Text(record.rawDocumentBody.count > 4000 ? String(record.rawDocumentBody.prefix(4000)) + "\n…(truncated in preview)" : record.rawDocumentBody)
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                        .padding(14)
                    }
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("Select a discovered memory, context file, or chat session to preview extracted & redacted content before importing.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 320)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - Bottom Import Bar

    private var bottomImportBar: some View {
        VStack(spacing: 8) {
            if appState.isImportingHistory {
                HStack(spacing: 10) {
                    ProgressView(value: appState.importProgressFraction)
                        .frame(width: 220)
                    Text(appState.importProgressText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                }
            } else if let summary = appState.lastImportSummary {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                    Text("Imported \(summary.importedCount) item(s): \(summary.topicsWritten) topic note(s), \(summary.sessionsWritten) session transcript(s), \(summary.logbookEntriesWritten) logbook entry(ies). Redacted \(summary.totalSensitiveItemsRedacted) sensitive item(s).")
                        .font(.caption)
                    Spacer()
                    Button("Inspect in Vault →") {
                        appState.selectedDestination = .vault
                    }
                    .font(.caption)
                    .buttonStyle(.link)
                }
            }

            HStack(spacing: 14) {
                Toggle("Auto-import new on launch", isOn: Binding(
                    get: { appState.settings.autoImportNewHistoryOnLaunch },
                    set: { appState.settings.autoImportNewHistoryOnLaunch = $0; appState.persistState() }
                ))
                .font(.caption.weight(.medium))
                Toggle("Add chats to sidebar", isOn: $includeInChatSidebar)
                    .font(.caption)
                Toggle("Link contexts in MEMORY.md", isOn: $linkContextsInCoreMemory)
                    .font(.caption)
                Toggle("Re-import already imported", isOn: $reimportExisting)
                    .font(.caption)

                Spacer()

                Button {
                    let chosen = appState.discoveredArtifacts.filter { selectedArtifactIDs.contains($0.id) }
                    let opts = HistoricalImportOptions(
                        reimportExisting: reimportExisting,
                        includeInChatSidebar: includeInChatSidebar,
                        linkImportedContextsInCoreMemory: linkContextsInCoreMemory
                    )
                    Task {
                        await appState.importHistoricalArtifacts(chosen, options: opts)
                    }
                } label: {
                    Label(
                        "Extract & Import Selected (\(selectedArtifactIDs.count))",
                        systemImage: "tray.and.arrow.down.fill"
                    )
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedArtifactIDs.isEmpty || appState.isImportingHistory || appState.isDiscoveringHistory)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Helpers

    private var discoveredSourcesWithCounts: [(LegacyAISource, Int)] {
        var map: [LegacyAISource: Int] = [:]
        for item in appState.discoveredArtifacts {
            map[item.source, default: 0] += 1
        }
        return LegacyAISource.allCases.compactMap { src in
            guard let count = map[src], count > 0 else { return nil }
            return (src, count)
        }
    }

    private var filteredArtifacts: [DiscoveredMemoryArtifact] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return appState.discoveredArtifacts.filter { item in
            if let s = selectedSourceFilter, item.source != s { return false }
            if let k = selectedKindFilter, item.kind != k { return false }
            if !q.isEmpty {
                return item.title.lowercased().contains(q)
                    || item.sourcePath.lowercased().contains(q)
                    || item.projectTag.lowercased().contains(q)
                    || item.source.displayName.lowercased().contains(q)
            }
            return true
        }
    }

    private var previewArtifact: DiscoveredMemoryArtifact? {
        guard let id = previewArtifactID else { return nil }
        return appState.discoveredArtifacts.first(where: { $0.id == id })
    }

    private func selectAllNewVisible() {
        selectedArtifactIDs = Set(
            filteredArtifacts
                .filter { appState.importedReceipts[$0.id] == nil }
                .map(\.id)
        )
        if previewArtifactID == nil {
            previewArtifactID = filteredArtifacts.first?.id
        }
    }

    private func loadPreview(for id: String?) {
        guard let id, let artifact = appState.discoveredArtifacts.first(where: { $0.id == id }) else {
            previewRecord = nil
            previewError = nil
            return
        }
        isLoadingPreview = true
        previewError = nil
        Task {
            let result = await appState.extractPreview(for: artifact)
            guard previewArtifactID == id else { return }
            isLoadingPreview = false
            switch result {
            case .success(let record):
                previewRecord = record
            case .failure(let error):
                previewRecord = nil
                previewError = error.localizedDescription
            }
        }
    }

    private func locateCustomFileOrFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Scan / Locate"
        panel.message = "Select a project folder, ChatGPT/Claude conversations.json export, JSONL transcript, SQLite DB, or Markdown memory file."
        if panel.runModal() == .OK {
            let urls = panel.urls
            Task {
                for url in urls {
                    await appState.locateAndScanCustomURL(url)
                }
                selectAllNewVisible()
            }
        }
    }

    private func sourceChip(title: String, source: LegacyAISource?) -> some View {
        let selected = selectedSourceFilter == source
        return Button(title) {
            selectedSourceFilter = source
        }
        .font(.caption)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(selected ? Color.accentColor.opacity(0.20) : Color(nsColor: .controlBackgroundColor), in: Capsule())
        .foregroundStyle(selected ? Color.accentColor : .primary)
        .buttonStyle(.plain)
    }
}
