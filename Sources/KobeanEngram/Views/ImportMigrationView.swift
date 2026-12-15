import AppKit
import KobeanEngramCore
import SwiftUI
import UniformTypeIdentifiers

public struct ImportMigrationView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var colorScheme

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
            Rectangle()
                .fill(EngramTheme.subtleBorder(colorScheme))
                .frame(height: 1)

            sourceFilterStrip
            Rectangle()
                .fill(EngramTheme.subtleBorder(colorScheme))
                .frame(height: 1)

            HSplitView {
                discoveredListPane
                    .frame(minWidth: 360, idealWidth: 440, maxWidth: 560)
                previewPane
                    .frame(minWidth: 390)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle()
                .fill(EngramTheme.subtleBorder(colorScheme))
                .frame(height: 1)

            bottomImportBar
        }
        .background(EngramTheme.canvasBackground(colorScheme))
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

    // MARK: - Top Hero Action Bar

    private var topActionBar: some View {
        let total = appState.discoveredArtifacts.count
        let newCount = appState.discoveredArtifacts.filter { appState.importedReceipts[$0.id] == nil }.count
        let importedCount = total - newCount

        return HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(EngramTheme.brandViolet.opacity(0.16))
                    .frame(width: 40, height: 40)
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(EngramTheme.brandViolet)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("Import & Migrate AI History")
                        .font(.system(size: 16, weight: .bold))
                    EngramPill("\(total) found", tint: EngramTheme.brandSapphire, fontSize: 10)
                    if newCount > 0 {
                        EngramPill("\(newCount) new", dotColor: EngramTheme.brandViolet, tint: EngramTheme.brandViolet, fontSize: 10)
                    }
                    if importedCount > 0 {
                        EngramPill("\(importedCount) imported", icon: "checkmark", tint: EngramTheme.emerald, fontSize: 10)
                    }
                }
                Text("Auto-discover saved memories, project rules (CLAUDE.md, GEMINI.md, AGENTS.md), and local chats — scrubbed by Redaction Shield before writing.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 10)

            HStack(spacing: 8) {
                Button {
                    locateCustomFileOrFolder()
                } label: {
                    Label("Locate…", systemImage: "folder.badge.plus")
                }
                .buttonStyle(EngramSecondaryButtonStyle(compact: true))
                .help("Scan any custom directory or import ChatGPT / Claude.ai conversations.json, JSONL transcripts, or Markdown files")

                Button {
                    Task {
                        await appState.syncNewHistoricalItems(isLaunchSync: false)
                        selectAllNewVisible()
                    }
                } label: {
                    HStack(spacing: 5) {
                        if appState.isDiscoveringHistory || appState.isImportingHistory {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                        Text("Sync New")
                    }
                }
                .buttonStyle(EngramSecondaryButtonStyle(compact: true))
                .disabled(appState.isDiscoveringHistory || appState.isImportingHistory)
                .help("Auto-discover and immediately import only new unseen items (redacted)")

                Button {
                    Task {
                        await appState.runHistoricalAutoDiscovery()
                        selectAllNewVisible()
                    }
                } label: {
                    HStack(spacing: 5) {
                        if appState.isDiscoveringHistory {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "sparkle.magnifyingglass")
                        }
                        Text("Auto-Discover")
                    }
                }
                .buttonStyle(EngramPrimaryButtonStyle(compact: true))
                .disabled(appState.isDiscoveringHistory || appState.isImportingHistory)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
        .background(EngramTheme.secondarySurface(colorScheme))
    }

    // MARK: - Filter Strip

    private var sourceFilterStrip: some View {
        HStack(spacing: 10) {
            EngramSearchField("Filter by title, path, or #project…", text: $searchText)
                .frame(width: 248)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    EngramFilterPill(
                        title: "All",
                        count: appState.discoveredArtifacts.count,
                        accent: EngramTheme.brandSapphire,
                        isSelected: selectedSourceFilter == nil
                    ) {
                        selectedSourceFilter = nil
                    }

                    ForEach(discoveredSourcesWithCounts, id: \.0) { source, count in
                        EngramFilterPill(
                            title: source.displayName,
                            icon: source.iconSystemName,
                            count: count,
                            accent: source.brandColor,
                            isSelected: selectedSourceFilter == source
                        ) {
                            selectedSourceFilter = source
                        }
                    }
                }
            }

            Menu {
                Button("All Types") { selectedKindFilter = nil }
                Divider()
                ForEach(DiscoveredArtifactKind.allCases, id: \.self) { kind in
                    Button(kind.displayName) { selectedKindFilter = kind }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.system(size: 11.5))
                        .foregroundStyle(selectedKindFilter != nil ? EngramTheme.brandViolet : .secondary)
                    Text(selectedKindFilter?.displayName ?? "All Types")
                        .font(.system(size: 11.5, weight: .medium))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(EngramTheme.elevatedSurface(colorScheme), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(EngramTheme.subtleBorder(colorScheme), lineWidth: 1))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(EngramTheme.canvasBackground(colorScheme))
    }

    // MARK: - Discovered Items List

    private var discoveredListPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("\(filteredArtifacts.count) shown · \(selectedArtifactIDs.count) selected")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()

                quickSelectButton("Select New") { selectAllNewVisible() }
                quickSelectButton("All") {
                    for item in filteredArtifacts { selectedArtifactIDs.insert(item.id) }
                }
                quickSelectButton("Clear") { selectedArtifactIDs.removeAll() }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(EngramTheme.secondarySurface(colorScheme))

            Rectangle()
                .fill(EngramTheme.subtleBorder(colorScheme))
                .frame(height: 1)

            if appState.isDiscoveringHistory {
                VStack(spacing: 14) {
                    ProgressView()
                        .controlSize(.regular)
                    VStack(spacing: 4) {
                        Text("Scanning Local AI History")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Checking CLI sessions, SQLite databases, Ollama Desktop, and project context files…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 290)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredArtifacts.isEmpty {
                EngramEmptyState(
                    icon: "tray",
                    title: "No Matching Artifacts",
                    subtitle: "Click Auto-Discover or Locate… to scan another project folder or ChatGPT / Claude export.",
                    accent: EngramTheme.brandViolet
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(filteredArtifacts) { artifact in
                            DiscoveredArtifactRow(
                                artifact: artifact,
                                isSelected: selectedArtifactIDs.contains(artifact.id),
                                isPreviewed: previewArtifactID == artifact.id,
                                isImported: appState.importedReceipts[artifact.id] != nil,
                                onToggleSelect: {
                                    if selectedArtifactIDs.contains(artifact.id) {
                                        selectedArtifactIDs.remove(artifact.id)
                                    } else {
                                        selectedArtifactIDs.insert(artifact.id)
                                    }
                                },
                                onPreview: {
                                    previewArtifactID = artifact.id
                                },
                                onReveal: {
                                    appState.revealArtifactInFinder(artifact)
                                }
                            )
                        }
                    }
                    .padding(10)
                }
            }
        }
        .background(EngramTheme.sidebarBackground(colorScheme))
    }

    private func quickSelectButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(EngramTheme.brandSapphire)
            .buttonStyle(.plain)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(EngramTheme.brandSapphire.opacity(0.10), in: Capsule())
    }

    // MARK: - Right Extraction & Redaction Preview Pane

    private var previewPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let artifact = previewArtifact {
                HStack(spacing: 11) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(artifact.source.brandColor.opacity(0.16))
                            .frame(width: 34, height: 34)
                        Image(systemName: artifact.source.iconSystemName)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(artifact.source.brandColor)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(artifact.title)
                            .font(.system(size: 14.5, weight: .bold))
                            .lineLimit(1)
                        Text(artifact.sourcePath)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer(minLength: 8)

                    Button {
                        appState.revealArtifactInFinder(artifact)
                    } label: {
                        Label("Reveal in Finder", systemImage: "arrow.up.forward.square")
                    }
                    .buttonStyle(EngramSecondaryButtonStyle(compact: true))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(EngramTheme.secondarySurface(colorScheme))

                Rectangle()
                    .fill(EngramTheme.subtleBorder(colorScheme))
                    .frame(height: 1)

                if isLoadingPreview {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("Extracting & running Redaction Shield preview…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let err = previewError {
                    EngramEmptyState(
                        icon: "exclamationmark.triangle.fill",
                        title: "Preview Unavailable",
                        subtitle: err,
                        accent: EngramTheme.warmAmber
                    )
                } else if let record = previewRecord {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            // Redaction Shield Status Card
                            HStack(spacing: 10) {
                                ZStack {
                                    Circle()
                                        .fill((record.redaction.didRedact ? EngramTheme.synapticCyan : EngramTheme.emerald).opacity(0.18))
                                        .frame(width: 30, height: 30)
                                    Image(systemName: "lock.shield.fill")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(record.redaction.didRedact ? EngramTheme.synapticCyan : EngramTheme.emerald)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(record.redaction.didRedact ? "Sensitive Data Scrubbed Automatically" : "Redaction Shield Clear")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(record.redaction.didRedact ? EngramTheme.synapticCyan : EngramTheme.emerald)
                                    Text(
                                        record.redaction.didRedact
                                            ? "Will redact \(record.redaction.totalRedactions) item(s) (\(record.redaction.summaryDescription)) before saving."
                                            : "No exposed secrets, tokens, or PII detected in this artifact."
                                    )
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill((record.redaction.didRedact ? EngramTheme.synapticCyan : EngramTheme.emerald).opacity(colorScheme == .dark ? 0.12 : 0.08))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder((record.redaction.didRedact ? EngramTheme.synapticCyan : EngramTheme.emerald).opacity(0.30), lineWidth: 1)
                            )

                            // Already Imported Banner
                            if let receipt = appState.importedReceipts[artifact.id] {
                                EngramCard(cornerRadius: 11, padding: 12, accentBorder: EngramTheme.emerald.opacity(0.35)) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack(spacing: 6) {
                                            Image(systemName: "checkmark.seal.fill")
                                                .foregroundStyle(EngramTheme.emerald)
                                            Text("Imported on \(receipt.importedAt.formatted(date: .abbreviated, time: .shortened))")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(EngramTheme.emerald)
                                        }
                                        ForEach(receipt.writtenVaultPaths, id: \.self) { path in
                                            Button {
                                                appState.selectedDocumentPath = path
                                                appState.selectedDestination = .vault
                                            } label: {
                                                HStack(spacing: 5) {
                                                    Image(systemName: "doc.text")
                                                        .font(.system(size: 10.5))
                                                    Text("Open \(path)")
                                                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                                    Image(systemName: "arrow.right")
                                                        .font(.system(size: 10))
                                                }
                                                .foregroundStyle(EngramTheme.brandSapphire)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }

                            // Extracted Durable Memories
                            if !record.extractedItems.isEmpty {
                                EngramCard(cornerRadius: 12, padding: 14) {
                                    VStack(alignment: .leading, spacing: 9) {
                                        HStack {
                                            Label("Extracted Durable Engrams", systemImage: "sparkles")
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .foregroundStyle(EngramTheme.brandViolet)
                                            Spacer()
                                            EngramPill("\(record.extractedItems.count)", tint: EngramTheme.brandViolet, fontSize: 10)
                                        }
                                        VStack(alignment: .leading, spacing: 5) {
                                            ForEach(record.extractedItems) { item in
                                                HStack(alignment: .top, spacing: 7) {
                                                    Circle()
                                                        .fill(EngramTheme.brandViolet.opacity(0.75))
                                                        .frame(width: 5, height: 5)
                                                        .padding(.top, 5)
                                                    Text(item.formattedBullet)
                                                        .font(.system(size: 12))
                                                        .textSelection(.enabled)
                                                }
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }

                            // Conversation Turns or Document Preview
                            if record.isConversational {
                                HStack {
                                    Text("EXTRACTED CONVERSATION TURNS (REDACTED)")
                                        .font(.system(size: 10, weight: .bold))
                                        .tracking(0.8)
                                        .foregroundStyle(.tertiary)
                                    Spacer()
                                    EngramPill("\(record.turns.count) turns", tint: EngramTheme.brandSapphire, fontSize: 10)
                                }

                                ForEach(record.turns.prefix(20)) { turn in
                                    let isUser = turn.role == .user
                                    EngramCard(
                                        cornerRadius: 11,
                                        padding: 12,
                                        accentBorder: isUser ? EngramTheme.brandSapphire.opacity(0.28) : nil
                                    ) {
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack {
                                                Text(isUser ? "You" : (turn.modelName ?? artifact.source.displayName))
                                                    .font(.system(size: 11.5, weight: .semibold))
                                                    .foregroundStyle(isUser ? EngramTheme.brandSapphire : artifact.source.brandColor)
                                                Spacer()
                                                Text(turn.timestamp, style: .time)
                                                    .font(.system(size: 10).monospacedDigit())
                                                    .foregroundStyle(.tertiary)
                                            }
                                            let previewText = turn.content.count > 750
                                                ? String(turn.content.prefix(750)) + "…"
                                                : turn.content
                                            EngramMarkdownView(previewText, baseFontSize: 12.5)
                                        }
                                    }
                                }

                                if record.turns.count > 20 {
                                    Text("…and \(record.turns.count - 20) additional turn(s) included in full import.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } else {
                                Text("DOCUMENT CONTENT (REDACTED PREVIEW)")
                                    .font(.system(size: 10, weight: .bold))
                                    .tracking(0.8)
                                    .foregroundStyle(.tertiary)

                                EngramCard(cornerRadius: 12, padding: 16) {
                                    let bodyPreview = record.rawDocumentBody.count > 4000
                                        ? String(record.rawDocumentBody.prefix(4000)) + "\n…(truncated in preview)"
                                        : record.rawDocumentBody
                                    EngramMarkdownView(bodyPreview, baseFontSize: 12.5)
                                }
                            }
                        }
                        .padding(16)
                    }
                }
            } else {
                EngramEmptyState(
                    icon: "doc.text.magnifyingglass",
                    title: "Preview Before Importing",
                    subtitle: "Select any discovered chat session, saved memory, or context file to inspect extracted engrams and redaction status.",
                    accent: EngramTheme.brandViolet
                )
            }
        }
        .background(EngramTheme.canvasBackground(colorScheme))
    }

    // MARK: - Bottom Import Dock

    private var bottomImportBar: some View {
        VStack(spacing: 10) {
            if appState.isImportingHistory {
                HStack(spacing: 12) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(EngramTheme.recessedSurface(colorScheme))
                            Capsule()
                                .fill(EngramTheme.horizontalBrandGradient)
                                .frame(width: max(8, geo.size.width * appState.importProgressFraction))
                        }
                    }
                    .frame(width: 220, height: 7)

                    Text(appState.importProgressText)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                }
            } else if let summary = appState.lastImportSummary {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(EngramTheme.emerald)
                    Text("Imported \(summary.importedCount) item(s): \(summary.topicsWritten) topic(s), \(summary.sessionsWritten) session(s), \(summary.logbookEntriesWritten) logbook entry(ies) · Redacted \(summary.totalSensitiveItemsRedacted) secret(s).")
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                    Spacer()
                    Button {
                        appState.selectedDestination = .vault
                    } label: {
                        HStack(spacing: 4) {
                            Text("Inspect in Vault")
                            Image(systemName: "arrow.right")
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(EngramTheme.brandSapphire)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(EngramTheme.emerald.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    importOptionToggles
                    Spacer(minLength: 10)
                    importSelectedButton
                }

                VStack(alignment: .leading, spacing: 8) {
                    importOptionToggles
                    HStack {
                        Spacer()
                        importSelectedButton
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(EngramTheme.secondarySurface(colorScheme))
    }

    private var importOptionToggles: some View {
        HStack(spacing: 12) {
            Toggle("Auto-import on launch", isOn: Binding(
                get: { appState.settings.autoImportNewHistoryOnLaunch },
                set: { appState.settings.autoImportNewHistoryOnLaunch = $0; appState.persistState() }
            ))
            .toggleStyle(.checkbox)
            .font(.system(size: 11.5, weight: .medium))

            Toggle("Add to sidebar", isOn: $includeInChatSidebar)
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5))

            Toggle("Link in MEMORY.md", isOn: $linkContextsInCoreMemory)
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5))

            Toggle("Re-import existing", isOn: $reimportExisting)
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5))
        }
    }

    private var importSelectedButton: some View {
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
        .buttonStyle(EngramPrimaryButtonStyle())
        .disabled(selectedArtifactIDs.isEmpty || appState.isImportingHistory || appState.isDiscoveringHistory)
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
}

// MARK: - Discovered Artifact Row

private struct DiscoveredArtifactRow: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    let artifact: DiscoveredMemoryArtifact
    let isSelected: Bool
    let isPreviewed: Bool
    let isImported: Bool
    let onToggleSelect: () -> Void
    let onPreview: () -> Void
    let onReveal: () -> Void

    var body: some View {
        let accent = artifact.source.brandColor

        HStack(alignment: .top, spacing: 9) {
            Button(action: onToggleSelect) {
                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isSelected ? EngramTheme.brandSapphire : .secondary.opacity(0.65))
            }
            .buttonStyle(.plain)
            .padding(.top, 2)

            Button(action: onPreview) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Image(systemName: artifact.source.iconSystemName)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(accent)
                        Text(artifact.title)
                            .font(.system(size: 12.5, weight: isPreviewed ? .semibold : .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if isImported {
                            EngramPill("Imported", icon: "checkmark", tint: EngramTheme.emerald, fontSize: 9.5)
                        }
                    }

                    HStack(spacing: 6) {
                        Text(artifact.source.displayName)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(accent.opacity(0.13), in: Capsule())

                        Text(artifact.kind.displayName)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)

                        if !artifact.projectTag.isEmpty {
                            Text("#\(artifact.projectTag)")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(EngramTheme.brandSapphire)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)

                        Text(artifact.modifiedAt, style: .date)
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }

                    Text(artifact.sourcePath)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isHovered {
                Button(action: onReveal) {
                    Image(systemName: "folder")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(5)
                        .background(EngramTheme.hoverFill(colorScheme), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Locate in Finder")
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    isPreviewed
                        ? EngramTheme.elevatedSurface(colorScheme)
                        : (isHovered ? EngramTheme.hoverFill(colorScheme) : Color.clear)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isPreviewed ? accent.opacity(0.42) : Color.clear,
                    lineWidth: 1
                )
        )
        .shadow(color: isPreviewed ? EngramTheme.cardShadow(colorScheme) : .clear, radius: 4, y: 1)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.13), value: isHovered)
    }
}
