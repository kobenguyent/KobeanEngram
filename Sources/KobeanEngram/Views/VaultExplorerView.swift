import KobeanEngramCore
import SwiftUI

public struct VaultExplorerView: View {
    @EnvironmentObject private var appState: AppState
    @State private var selectedTierFilter: MemoryTier? = nil
    @State private var searchQuery: String = ""
    @State private var editorContent: String = ""
    @State private var isDirty: Bool = false
    @State private var showNewTopicSheet: Bool = false
    @State private var newTopicTitle: String = ""
    @State private var newTopicBody: String = ""
    @State private var simulatedRecallHits: [RecallHit] = []

    public init() {}

    public var body: some View {
        HSplitView {
            leftListColumn
                .frame(minWidth: 270, idealWidth: 310, maxWidth: 400)
            rightEditorColumn
                .frame(minWidth: 460)
        }
        .onAppear {
            loadSelectedDocumentIntoEditor()
        }
        .onChange(of: appState.selectedDocumentPath) { _, _ in
            loadSelectedDocumentIntoEditor()
        }
        .sheet(isPresented: $showNewTopicSheet) {
            newTopicModal
        }
    }

    // MARK: - Left Vault List + Live Recall Simulator

    private var leftListColumn: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack {
                    Text("Memory Vault")
                        .font(.headline)
                    Spacer()
                    Button {
                        showNewTopicSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .help("New Semantic Topic Note")

                    Button {
                        appState.reloadVault()
                        loadSelectedDocumentIntoEditor()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Reload Markdown Files from Disk")

                    Button {
                        appState.openVaultInFinder()
                    } label: {
                        Image(systemName: "folder")
                    }
                    .help("Open Vault Folder in Finder")
                }

                // Live BM25 + Temporal Decay Simulator Search Bar
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Simulate cognitive recall…", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .onChange(of: searchQuery) { _, newValue in
                            runRecallSimulation(query: newValue)
                        }
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                            simulatedRecallHits = []
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(7)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))

                // Tier Filter Pills
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        filterPill(title: "All", tier: nil)
                        filterPill(title: "Core", tier: .core)
                        filterPill(title: "Logbook", tier: .episodic)
                        filterPill(title: "Topics", tier: .semantic)
                        filterPill(title: "Sessions", tier: .session)
                    }
                }
            }
            .padding(12)

            Divider()

            if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                List {
                    Section("Recall Ranking (BM25 + Decay)") {
                        if simulatedRecallHits.isEmpty {
                            Text("No matching engrams for \"\(searchQuery)\".")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(simulatedRecallHits) { hit in
                                Button {
                                    appState.selectedDocumentPath = hit.chunk.relativePath
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack {
                                            Text(hit.chunk.documentTitle)
                                                .font(.callout.weight(.semibold))
                                                .lineLimit(1)
                                            Spacer()
                                            Text(String(format: "%.2f", hit.combinedScore))
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(Color.accentColor)
                                        }
                                        Text(hit.chunk.relativePath)
                                            .font(.system(.caption2, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                        Text(MarkdownVaultStore.singleLineSummary(hit.chunk.text, maxLength: 90))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                    .padding(.vertical, 2)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            } else {
                List(filteredDocuments) { doc in
                    Button {
                        appState.selectedDocumentPath = doc.relativePath
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Image(systemName: iconForTier(doc.tier))
                                    .font(.caption)
                                    .foregroundStyle(colorForTier(doc.tier))
                                Text(doc.title)
                                    .font(.callout.weight(appState.selectedDocumentPath == doc.relativePath ? .semibold : .regular))
                                    .lineLimit(1)
                                Spacer()
                                if doc.pinned {
                                    Image(systemName: "pin.fill")
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                }
                            }
                            HStack {
                                Text(doc.relativePath)
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Spacer()
                                Text("~\(doc.estimatedTokens)t")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(
                        appState.selectedDocumentPath == doc.relativePath
                            ? Color.accentColor.opacity(0.14)
                            : Color.clear
                    )
                    .contextMenu {
                        if doc.tier != .core {
                            Button("Delete File", role: .destructive) {
                                appState.deleteVaultDocument(relativePath: doc.relativePath)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Right Markdown Editor

    private var rightEditorColumn: some View {
        VStack(spacing: 0) {
            if let doc = selectedDocument {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(doc.title)
                            .font(.headline)
                        HStack(spacing: 8) {
                            Text(doc.relativePath)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Text("· \(doc.tier.displayName)")
                                .font(.caption)
                                .foregroundStyle(colorForTier(doc.tier))
                            if !doc.tags.isEmpty {
                                Text(doc.tags.prefix(5).map { "#\($0)" }.joined(separator: " "))
                                    .font(.caption2)
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                    Spacer()

                    if isDirty {
                        Button("Revert") {
                            loadSelectedDocumentIntoEditor()
                        }
                        .controlSize(.small)
                    }

                    Button {
                        appState.saveVaultDocument(relativePath: doc.relativePath, content: editorContent)
                        loadSelectedDocumentIntoEditor()
                    } label: {
                        Label("Save", systemImage: "checkmark.circle")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(!isDirty)
                    .keyboardShortcut("s", modifiers: .command)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                Divider()

                TextEditor(text: $editorContent)
                    .font(.system(.body, design: .monospaced))
                    .padding(12)
                    .onChange(of: editorContent) { _, newValue in
                        isDirty = (newValue != doc.content)
                    }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "doc.text")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("Select a Markdown logbook or topic note to inspect or edit.")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var newTopicModal: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New Semantic Topic Note")
                .font(.headline)
            TextField("Topic title (e.g. SwiftUI Architecture, Backend Auth)", text: $newTopicTitle)
                .textFieldStyle(.roundedBorder)
            Text("Initial Notes (optional — one fact/decision per line)")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextEditor(text: $newTopicBody)
                .font(.system(.body, design: .monospaced))
                .frame(height: 110)
                .padding(4)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Spacer()
                Button("Cancel") { showNewTopicSheet = false }
                Button("Create Topic") {
                    appState.createTopicNote(title: newTopicTitle, initialContent: newTopicBody)
                    newTopicTitle = ""
                    newTopicBody = ""
                    showNewTopicSheet = false
                }
                .buttonStyle(.borderedProminent)
                .disabled(newTopicTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 440)
    }

    private var filteredDocuments: [EngramDocument] {
        guard let filter = selectedTierFilter else { return appState.vaultDocuments }
        return appState.vaultDocuments.filter { $0.tier == filter }
    }

    private var selectedDocument: EngramDocument? {
        guard let path = appState.selectedDocumentPath else { return nil }
        return appState.vaultDocuments.first(where: { $0.relativePath == path })
    }

    private func loadSelectedDocumentIntoEditor() {
        if let doc = selectedDocument {
            editorContent = doc.content
            isDirty = false
        }
    }

    private func runRecallSimulation(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            simulatedRecallHits = []
            return
        }
        let bundle = appState.recallEngine.recall(query: trimmed, config: appState.settings.recall)
        simulatedRecallHits = bundle.hits
    }

    private func filterPill(title: String, tier: MemoryTier?) -> some View {
        let selected = selectedTierFilter == tier
        return Button(title) {
            selectedTierFilter = tier
        }
        .font(.caption)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(selected ? Color.accentColor.opacity(0.20) : Color(nsColor: .controlBackgroundColor), in: Capsule())
        .foregroundStyle(selected ? Color.accentColor : .primary)
        .buttonStyle(.plain)
    }

    private func iconForTier(_ tier: MemoryTier) -> String {
        switch tier {
        case .core: return "star.circle.fill"
        case .episodic: return "calendar"
        case .semantic: return "lightbulb.fill"
        case .session: return "bubble.left.and.bubble.right"
        }
    }

    private func colorForTier(_ tier: MemoryTier) -> Color {
        switch tier {
        case .core: return .orange
        case .episodic: return .green
        case .semantic: return .blue
        case .session: return .secondary
        }
    }
}
