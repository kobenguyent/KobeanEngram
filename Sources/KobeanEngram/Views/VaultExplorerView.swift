import KobeanEngramCore
import SwiftUI

public struct VaultExplorerView: View {
    private enum EditorMode: String, CaseIterable, Identifiable {
        case preview = "Preview"
        case split = "Split"
        case edit = "Edit"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .preview: return "eye"
            case .split:   return "rectangle.split.2x1"
            case .edit:    return "pencil"
            }
        }
    }

    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedTierFilter: MemoryTier? = nil
    @State private var searchQuery: String = ""
    @State private var editorContent: String = ""
    @State private var isDirty: Bool = false
    @State private var editorMode: EditorMode = .preview
    @State private var showNewTopicSheet: Bool = false
    @State private var newTopicTitle: String = ""
    @State private var newTopicBody: String = ""
    @State private var simulatedRecallHits: [RecallHit] = []

    public init() {}

    public var body: some View {
        HSplitView {
            leftListColumn
                .frame(minWidth: 288, idealWidth: 332, maxWidth: 420)
            rightEditorColumn
                .frame(minWidth: 480)
        }
        .background(EngramTheme.canvasBackground(colorScheme))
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
            VStack(spacing: 11) {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(EngramTheme.emerald.opacity(0.15))
                            .frame(width: 28, height: 28)
                        Image(systemName: "book.pages.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(EngramTheme.emerald)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Memory Vault")
                            .font(.system(size: 14, weight: .bold))
                        Text("\(appState.vaultStats.totalDocuments) Markdown files")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    EngramIconButton("plus", activeColor: EngramTheme.emerald, help: "New Semantic Topic Note") {
                        showNewTopicSheet = true
                    }

                    EngramIconButton("arrow.clockwise", help: "Reload Markdown Files from Disk") {
                        appState.reloadVault()
                        loadSelectedDocumentIntoEditor()
                    }

                    EngramIconButton("folder", help: "Open Vault Folder in Finder") {
                        appState.openVaultInFinder()
                    }
                }

                // Live BM25 + Temporal Decay Simulator Search Bar
                EngramSearchField("Simulate cognitive recall…", text: $searchQuery)
                    .onChange(of: searchQuery) { _, newValue in
                        runRecallSimulation(query: newValue)
                    }

                // Tier Filter Pills
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        EngramFilterPill(
                            title: "All",
                            count: appState.vaultDocuments.count,
                            accent: EngramTheme.brandSapphire,
                            isSelected: selectedTierFilter == nil
                        ) { selectedTierFilter = nil }

                        EngramFilterPill(
                            title: "Core",
                            icon: MemoryTier.core.themeIcon,
                            count: appState.vaultStats.coreCount,
                            accent: MemoryTier.core.themeColor,
                            isSelected: selectedTierFilter == .core
                        ) { selectedTierFilter = .core }

                        EngramFilterPill(
                            title: "Logbook",
                            icon: MemoryTier.episodic.themeIcon,
                            count: appState.vaultStats.logbookCount,
                            accent: MemoryTier.episodic.themeColor,
                            isSelected: selectedTierFilter == .episodic
                        ) { selectedTierFilter = .episodic }

                        EngramFilterPill(
                            title: "Topics",
                            icon: MemoryTier.semantic.themeIcon,
                            count: appState.vaultStats.topicCount,
                            accent: MemoryTier.semantic.themeColor,
                            isSelected: selectedTierFilter == .semantic
                        ) { selectedTierFilter = .semantic }

                        EngramFilterPill(
                            title: "Sessions",
                            icon: MemoryTier.session.themeIcon,
                            count: appState.vaultStats.sessionCount,
                            accent: MemoryTier.session.themeColor,
                            isSelected: selectedTierFilter == .session
                        ) { selectedTierFilter = .session }
                    }
                }
            }
            .padding(14)
            .background(EngramTheme.secondarySurface(colorScheme))

            Rectangle()
                .fill(EngramTheme.subtleBorder(colorScheme))
                .frame(height: 1)

            ScrollView {
                LazyVStack(spacing: 6) {
                    if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        HStack {
                            Text("RECALL RANKING (BM25 + DECAY)")
                                .font(.system(size: 10, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(.tertiary)
                            Spacer()
                            EngramPill("\(simulatedRecallHits.count) hits", tint: EngramTheme.brandSapphire, fontSize: 9.5)
                        }
                        .padding(.horizontal, 4)
                        .padding(.top, 2)
                        .padding(.bottom, 4)

                        if simulatedRecallHits.isEmpty {
                            EngramEmptyState(
                                icon: "magnifyingglass",
                                title: "No Matching Engrams",
                                subtitle: "Try another keyword or concept to simulate cue-triggered recall."
                            )
                            .padding(.top, 24)
                        } else {
                            ForEach(simulatedRecallHits) { hit in
                                VaultRecallResultRow(
                                    hit: hit,
                                    isSelected: appState.selectedDocumentPath == hit.chunk.relativePath
                                ) {
                                    appState.selectedDocumentPath = hit.chunk.relativePath
                                }
                            }
                        }
                    } else if filteredDocuments.isEmpty {
                        EngramEmptyState(
                            icon: "book.closed",
                            title: "No Notes in This Tier",
                            subtitle: "Create a semantic topic note or start a conversation to build your logbook.",
                            accent: EngramTheme.emerald
                        )
                        .padding(.top, 28)
                    } else {
                        ForEach(filteredDocuments) { doc in
                            VaultDocumentRow(
                                doc: doc,
                                isSelected: appState.selectedDocumentPath == doc.relativePath,
                                onSelect: {
                                    appState.selectedDocumentPath = doc.relativePath
                                },
                                onDelete: doc.tier != .core ? {
                                    appState.deleteVaultDocument(relativePath: doc.relativePath)
                                } : nil
                            )
                        }
                    }
                }
                .padding(10)
            }
            .background(EngramTheme.sidebarBackground(colorScheme))
        }
    }

    // MARK: - Right Markdown Preview & Editor

    private var rightEditorColumn: some View {
        VStack(spacing: 0) {
            if let doc = selectedDocument {
                // Rich Document Header
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(doc.tier.themeColor.opacity(0.15))
                                .frame(width: 34, height: 34)
                            Image(systemName: doc.tier.themeIcon)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(doc.tier.themeColor)
                        }

                        VStack(alignment: .leading, spacing: 2.5) {
                            HStack(spacing: 7) {
                                Text(doc.title)
                                    .font(.system(size: 15.5, weight: .bold))
                                    .lineLimit(1)
                                if doc.pinned {
                                    EngramPill("Pinned", icon: "pin.fill", tint: EngramTheme.warmAmber, fontSize: 9.5)
                                }
                                if isDirty {
                                    EngramPill("Unsaved", dotColor: EngramTheme.warmAmber, tint: EngramTheme.warmAmber, fontSize: 9.5)
                                }
                            }

                            HStack(spacing: 8) {
                                Text(doc.relativePath)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text("·")
                                    .foregroundStyle(.tertiary)
                                Text(doc.tier.displayName)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(doc.tier.themeColor)
                                Text("·")
                                    .foregroundStyle(.tertiary)
                                Text("~\(doc.estimatedTokens) tok")
                                    .font(.system(size: 11).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Text("·")
                                    .foregroundStyle(.tertiary)
                                Text(EngramFormatters.shortRelative(doc.updatedAt))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.tertiary)
                            }
                        }

                        Spacer(minLength: 8)

                        // Preview / Split / Edit Segmented Mode Switcher
                        HStack(spacing: 2) {
                            ForEach(EditorMode.allCases) { mode in
                                Button {
                                    withAnimation(.easeOut(duration: 0.14)) {
                                        editorMode = mode
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: mode.icon)
                                            .font(.system(size: 10.5, weight: .semibold))
                                        Text(mode.rawValue)
                                            .font(.system(size: 11, weight: editorMode == mode ? .semibold : .medium))
                                    }
                                    .foregroundStyle(editorMode == mode ? .primary : .secondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(editorMode == mode ? EngramTheme.elevatedSurface(colorScheme) : Color.clear)
                                    )
                                    .shadow(color: editorMode == mode ? EngramTheme.cardShadow(colorScheme) : .clear, radius: 3, y: 1)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(EngramTheme.recessedSurface(colorScheme))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(EngramTheme.subtleBorder(colorScheme), lineWidth: 1)
                        )

                        if isDirty {
                            Button("Revert") {
                                loadSelectedDocumentIntoEditor()
                            }
                            .buttonStyle(EngramSecondaryButtonStyle(compact: true))
                        }

                        Button {
                            appState.saveVaultDocument(relativePath: doc.relativePath, content: editorContent)
                            loadSelectedDocumentIntoEditor()
                        } label: {
                            Label("Save", systemImage: "checkmark")
                        }
                        .buttonStyle(EngramPrimaryButtonStyle(compact: true))
                        .disabled(!isDirty)
                        .keyboardShortcut("s", modifiers: .command)
                    }

                    // Tags & Wikilinks Metadata Strip
                    if !doc.tags.isEmpty || !doc.wikilinks.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(doc.tags.prefix(8), id: \.self) { tag in
                                    Button {
                                        searchQuery = tag
                                    } label: {
                                        EngramPill("#\(tag)", tint: EngramTheme.brandSapphire, fontSize: 10)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Simulate recall for #\(tag)")
                                }

                                ForEach(doc.wikilinks.prefix(6), id: \.self) { link in
                                    Button {
                                        appState.openWikilink(link)
                                    } label: {
                                        EngramPill(link, icon: "link", tint: EngramTheme.brandViolet, fontSize: 10)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Jump to [[\(link)]]")
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(EngramTheme.secondarySurface(colorScheme))

                Rectangle()
                    .fill(EngramTheme.subtleBorder(colorScheme))
                    .frame(height: 1)

                // Content Body based on Mode
                Group {
                    switch editorMode {
                    case .preview:
                        renderedPreviewPane
                    case .edit:
                        rawEditorPane(for: doc)
                    case .split:
                        HSplitView {
                            rawEditorPane(for: doc)
                                .frame(minWidth: 260)
                            renderedPreviewPane
                                .frame(minWidth: 260)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                EngramEmptyState(
                    icon: "doc.richtext",
                    title: "Select a Markdown Note",
                    subtitle: "Choose a core memory, daily logbook, or semantic topic from the vault to preview or edit.",
                    accent: EngramTheme.emerald
                )
            }
        }
        .background(EngramTheme.canvasBackground(colorScheme))
    }

    private var renderedPreviewPane: some View {
        ScrollView {
            EngramCard(cornerRadius: 14, padding: 24) {
                EngramMarkdownView(editorContent, baseFontSize: 13.5) { target in
                    appState.openWikilink(target)
                }
            }
            .frame(maxWidth: 820)
            .padding(22)
            .frame(maxWidth: .infinity)
        }
    }

    private func rawEditorPane(for doc: EngramDocument) -> some View {
        TextEditor(text: $editorContent)
            .font(.system(size: 13, design: .monospaced))
            .lineSpacing(4)
            .scrollContentBackground(.hidden)
            .padding(18)
            .background(EngramTheme.codeSurface(colorScheme))
            .onChange(of: editorContent) { _, newValue in
                isDirty = (newValue != doc.content)
            }
    }

    // MARK: - New Topic Modal

    private var newTopicModal: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(EngramTheme.brandSapphire.opacity(0.15))
                        .frame(width: 40, height: 40)
                    Image(systemName: "sparkles")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(EngramTheme.brandSapphire)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("New Semantic Topic Note")
                        .font(.system(size: 15.5, weight: .bold))
                    Text("Stored as Markdown in topics/*.md with long half-life durability.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("TOPIC TITLE")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(.tertiary)
                TextField("e.g. SwiftUI Architecture, Backend Auth", text: $newTopicTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(EngramTheme.recessedSurface(colorScheme), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(EngramTheme.strongBorder(colorScheme), lineWidth: 1))
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("INITIAL NOTES (OPTIONAL)")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(.tertiary)
                TextEditor(text: $newTopicBody)
                    .font(.system(size: 12.5, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .frame(height: 120)
                    .padding(10)
                    .background(EngramTheme.recessedSurface(colorScheme), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(EngramTheme.strongBorder(colorScheme), lineWidth: 1))
            }

            HStack {
                Spacer()
                Button("Cancel") { showNewTopicSheet = false }
                    .buttonStyle(EngramSecondaryButtonStyle())
                Button {
                    appState.createTopicNote(title: newTopicTitle, initialContent: newTopicBody)
                    newTopicTitle = ""
                    newTopicBody = ""
                    showNewTopicSheet = false
                } label: {
                    Label("Create Topic", systemImage: "plus")
                }
                .buttonStyle(EngramPrimaryButtonStyle())
                .disabled(newTopicTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 480)
        .background(EngramTheme.canvasBackground(colorScheme))
    }

    // MARK: - Helpers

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
}

// MARK: - Vault Document & Recall Rows

private struct VaultDocumentRow: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    let doc: EngramDocument
    let isSelected: Bool
    let onSelect: () -> Void
    let onDelete: (() -> Void)?

    var body: some View {
        let color = doc.tier.themeColor

        Button(action: onSelect) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(color.opacity(isSelected ? 0.20 : 0.12))
                        .frame(width: 30, height: 30)
                    Image(systemName: doc.tier.themeIcon)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(color)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(doc.title)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if doc.pinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9.5))
                                .foregroundStyle(EngramTheme.warmAmber)
                        }
                    }

                    HStack(spacing: 6) {
                        Text(doc.relativePath)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 4)
                        Text("~\(doc.estimatedTokens)t")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8.5)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        isSelected
                            ? EngramTheme.elevatedSurface(colorScheme)
                            : (isHovered ? EngramTheme.hoverFill(colorScheme) : Color.clear)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected ? color.opacity(0.40) : Color.clear,
                        lineWidth: 1
                    )
            )
            .overlay(alignment: .leading) {
                if isSelected {
                    Capsule()
                        .fill(color)
                        .frame(width: 3, height: 20)
                        .padding(.leading, 2)
                }
            }
            .shadow(color: isSelected ? EngramTheme.cardShadow(colorScheme) : .clear, radius: 4, y: 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .contextMenu {
            if let onDelete {
                Button("Delete File", role: .destructive, action: onDelete)
            }
        }
        .animation(.easeOut(duration: 0.13), value: isHovered)
    }
}

private struct VaultRecallResultRow: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    let hit: RecallHit
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    EngramPill(hit.chunk.tier.displayName, tint: hit.chunk.tier.themeColor, fontSize: 9.5)
                    Text(hit.chunk.documentTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer()
                    Text(String(format: "%.2f", hit.combinedScore))
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundStyle(EngramTheme.brandSapphire)
                }

                Text(hit.chunk.relativePath)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)

                Text(MarkdownVaultStore.singleLineSummary(hit.chunk.text, maxLength: 100))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        isSelected
                            ? EngramTheme.selectionFill(colorScheme)
                            : (isHovered ? EngramTheme.elevatedSurface(colorScheme) : EngramTheme.elevatedSurface(colorScheme).opacity(0.72))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected ? EngramTheme.brandSapphire.opacity(0.45) : EngramTheme.subtleBorder(colorScheme),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.13), value: isHovered)
    }
}
