import AppKit
import KobeanEngramCore
import SwiftUI
import UniformTypeIdentifiers

public struct SettingsView: View {
    private enum SettingsTab: String, CaseIterable, Identifiable {
        case all = "All"
        case harness = "Harness & LLM"
        case vault = "Vault"
        case privacy = "Privacy Shield"
        case recall = "Recall Engine"
        case sync = "Sync & Bridge"
        case updates = "Updates"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .all:     return "square.grid.2x2"
            case .harness: return "cpu.fill"
            case .vault:   return "book.pages.fill"
            case .privacy: return "lock.shield.fill"
            case .recall:  return "brain.head.profile"
            case .sync:    return "arrow.triangle.2.circlepath"
            case .updates: return "arrow.down.circle.fill"
            }
        }

        var accent: Color {
            switch self {
            case .all:     return EngramTheme.brandSapphire
            case .harness: return EngramTheme.synapticCyan
            case .vault:   return EngramTheme.emerald
            case .privacy: return EngramTheme.synapticCyan
            case .recall:  return EngramTheme.brandViolet
            case .sync:    return EngramTheme.brandIndigo
            case .updates: return EngramTheme.warmAmber
            }
        }
    }

    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    @State private var activeTab: SettingsTab = .all
    @State private var bridgeStatusMessage: String?
    @State private var redactionSampleInput: String = ""
    @State private var customTermsDraft: String = ""
    @State private var showConfigJSONPreview: Bool = false
    @State private var showPresetEditorSheet: Bool = false
    @State private var editingPresetID: String?
    @State private var presetNameDraft: String = ""
    @State private var presetSubtitleDraft: String = ""
    @State private var presetProviderIDDraft: String = ""
    @State private var presetModelDraft: String = "default"
    @State private var presetModeDraft: HarnessExecutionMode = .harnessDefault
    @State private var presetEffortDraft: ReasoningEffort = .harnessDefault
    @State private var presetExtraArgsDraft: String = ""

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            settingsHeader
            Rectangle()
                .fill(EngramTheme.subtleBorder(colorScheme))
                .frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if shows(.harness) {
                        harnessRoutingCard
                        harnessPresetsCard
                        portableConfigCard
                    }
                    if shows(.vault) {
                        vaultCard
                    }
                    if shows(.privacy) {
                        privacyCard
                    }
                    if shows(.recall) {
                        recallEngineCard
                    }
                    if shows(.sync) {
                        historicalSyncCard
                        externalBridgeCard
                    }
                    if shows(.updates) {
                        updatesCard
                    }
                }
                .padding(24)
                .frame(maxWidth: 860, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .background(EngramTheme.canvasBackground(colorScheme))
        .onAppear {
            customTermsDraft = appState.settings.redaction.customBlockedTerms.joined(separator: ", ")
        }
        .sheet(isPresented: $showPresetEditorSheet) {
            presetEditorSheet
        }
    }

    private func shows(_ tab: SettingsTab) -> Bool {
        activeTab == .all || activeTab == tab
    }

    // MARK: - Top Header & Category Pills

    private var settingsHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(EngramTheme.warmAmber.opacity(0.16))
                        .frame(width: 40, height: 40)
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(EngramTheme.warmAmber)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Settings & Cognitive Brain")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                    Text("Configure harnesses, default LLMs, portable config.json, your Markdown vault, redaction shield, and recall curves.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(SettingsTab.allCases) { tab in
                        EngramFilterPill(
                            title: tab.rawValue,
                            icon: tab.icon,
                            accent: tab.accent,
                            isSelected: activeTab == tab
                        ) {
                            withAnimation(.easeOut(duration: 0.16)) {
                                activeTab = tab
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background(EngramTheme.secondarySurface(colorScheme))
    }

    // MARK: - 0. Harness, Default LLM & Portable Config Cards

    private var harnessRoutingCard: some View {
        let defaultHarnessID = appState.settings.harnessDefaults.defaultProviderID
        let defaultProvider = appState.providers.first(where: { $0.id == defaultHarnessID })
        let defaultModels = defaultProvider.map { appState.availableModels(for: $0) } ?? []

        let distillHarnessID = appState.settings.harnessDefaults.distillationProviderID
        let distillProvider = appState.providers.first(where: { $0.id == distillHarnessID })
        let distillModels = distillProvider.map { appState.availableModels(for: $0) } ?? []

        return EngramCard(cornerRadius: 15, padding: 18) {
            VStack(alignment: .leading, spacing: 15) {
                EngramSectionHeader(
                    icon: "cpu.fill",
                    iconColor: EngramTheme.synapticCyan,
                    title: "Default Harness & LLM Selection",
                    subtitle: "Choose which harness and LLM new sessions start with, plus a dedicated LLM for `/distill` memory consolidation."
                ) {
                    Button {
                        appState.selectedDestination = .providers
                    } label: {
                        Label("Tune Harnesses", systemImage: "slider.horizontal.3")
                    }
                    .buttonStyle(EngramSecondaryButtonStyle(compact: true))
                }

                // Default Chat Session Harness + Model
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("DEFAULT HARNESS FOR NEW SESSIONS")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(.tertiary)
                        Picker("", selection: Binding(
                            get: { appState.settings.harnessDefaults.defaultProviderID },
                            set: { newID in
                                appState.settings.harnessDefaults.defaultProviderID = newID
                                appState.settings.harnessDefaults.defaultModelOverride = ""
                                appState.persistState()
                            }
                        )) {
                            Text("Auto-pick first ready harness").tag("")
                            Divider()
                            ForEach(appState.providers) { provider in
                                let ready = appState.probeResults[provider.id]?.authState == .ready
                                Text("\(provider.name)\(ready ? "" : " (not ready)")").tag(provider.id)
                            }
                        }
                        .labelsHidden()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 5) {
                        Text("DEFAULT LLM MODEL")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(.tertiary)
                        if !defaultModels.isEmpty {
                            Picker("", selection: Binding(
                                get: { appState.settings.harnessDefaults.defaultModelOverride },
                                set: { newModel in
                                    appState.settings.harnessDefaults.defaultModelOverride = newModel
                                    appState.persistState()
                                }
                            )) {
                                Text("Use harness model (\(defaultProvider?.model ?? "default"))").tag("")
                                Divider()
                                ForEach(defaultModels, id: \.self) { m in
                                    Text(m).tag(m)
                                }
                            }
                            .labelsHidden()
                        } else {
                            styledTextField("Use harness default model", text: Binding(
                                get: { appState.settings.harnessDefaults.defaultModelOverride },
                                set: {
                                    appState.settings.harnessDefaults.defaultModelOverride = $0
                                    appState.persistState()
                                }
                            ))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // Memory Distillation Harness + Model
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("MEMORY DISTILLATION (/distill) HARNESS")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(.tertiary)
                        Picker("", selection: Binding(
                            get: { appState.settings.harnessDefaults.distillationProviderID },
                            set: { newID in
                                appState.settings.harnessDefaults.distillationProviderID = newID
                                appState.settings.harnessDefaults.distillationModelOverride = ""
                                appState.persistState()
                            }
                        )) {
                            Text("Same as active chat harness").tag("")
                            Divider()
                            ForEach(appState.providers) { provider in
                                Text(provider.name).tag(provider.id)
                            }
                        }
                        .labelsHidden()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 5) {
                        Text("DISTILLATION LLM MODEL")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(.tertiary)
                        if !distillModels.isEmpty {
                            Picker("", selection: Binding(
                                get: { appState.settings.harnessDefaults.distillationModelOverride },
                                set: { newModel in
                                    appState.settings.harnessDefaults.distillationModelOverride = newModel
                                    appState.persistState()
                                }
                            )) {
                                Text("Use harness model (\(distillProvider?.model ?? "default"))").tag("")
                                Divider()
                                ForEach(distillModels, id: \.self) { m in
                                    Text(m).tag(m)
                                }
                            }
                            .labelsHidden()
                        } else {
                            styledTextField("Optional model override for /distill", text: Binding(
                                get: { appState.settings.harnessDefaults.distillationModelOverride },
                                set: {
                                    appState.settings.harnessDefaults.distillationModelOverride = $0
                                    appState.persistState()
                                }
                            ))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Rectangle()
                    .fill(EngramTheme.subtleBorder(colorScheme))
                    .frame(height: 1)

                // Default Workspace Directory
                VStack(alignment: .leading, spacing: 5) {
                    Text("DEFAULT WORKSPACE DIRECTORY FOR CLI HARNESSES")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.tertiary)
                    HStack(spacing: 8) {
                        styledTextField("Optional default working directory (empty uses Home)", text: Binding(
                            get: { appState.settings.defaultWorkingDirectory },
                            set: {
                                appState.settings.defaultWorkingDirectory = $0
                                appState.persistState()
                            }
                        ))
                        Button("Choose Folder…") {
                            chooseDefaultWorkingDirectory()
                        }
                        .buttonStyle(EngramSecondaryButtonStyle())
                    }
                }

                // Persistent Antigravity Worker Pool Tuning
                VStack(spacing: 12) {
                    sliderRow(
                        title: "Persistent CLI Worker Idle Timeout",
                        valueText: "\(appState.settings.harnessDefaults.antigravityIdleTimeoutMinutes) min",
                        accent: EngramTheme.synapticCyan,
                        value: Binding(
                            get: { Double(appState.settings.harnessDefaults.antigravityIdleTimeoutMinutes) },
                            set: {
                                appState.settings.harnessDefaults.antigravityIdleTimeoutMinutes = Int($0)
                                appState.persistState()
                            }
                        ),
                        range: 1...60,
                        step: 1
                    )

                    sliderRow(
                        title: "Max Warm Idle CLI Workers",
                        valueText: "\(appState.settings.harnessDefaults.antigravityMaxIdleWorkers) workers",
                        accent: EngramTheme.brandSapphire,
                        value: Binding(
                            get: { Double(appState.settings.harnessDefaults.antigravityMaxIdleWorkers) },
                            set: {
                                appState.settings.harnessDefaults.antigravityMaxIdleWorkers = Int($0)
                                appState.persistState()
                            }
                        ),
                        range: 1...10,
                        step: 1
                    )
                }
            }
        }
    }

    private var harnessPresetsCard: some View {
        let presets = appState.settings.harnessDefaults.presets

        return EngramCard(cornerRadius: 15, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                EngramSectionHeader(
                    icon: "bookmark.fill",
                    iconColor: EngramTheme.brandViolet,
                    title: "Harness & LLM Presets",
                    subtitle: "One-click profiles combining a harness, LLM model, execution mode, reasoning effort, and CLI flags."
                ) {
                    Button {
                        openPresetEditor(for: nil)
                    } label: {
                        Label("New Preset", systemImage: "plus")
                    }
                    .buttonStyle(EngramPrimaryButtonStyle(compact: true))
                }

                if presets.isEmpty {
                    Text("No presets configured yet. Click **New Preset** or save any configured harness from **AI Providers**.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 8) {
                        ForEach(presets) { preset in
                            let provider = appState.providers.first(where: { $0.id == preset.providerID })
                            let badges = provider.map { preset.harness.summaryBadges(for: $0.kind) } ?? []
                            HStack(spacing: 11) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill((provider?.kind.brandColor ?? EngramTheme.brandViolet).opacity(0.16))
                                        .frame(width: 34, height: 34)
                                    Image(systemName: preset.iconSystemName)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(provider?.kind.brandColor ?? EngramTheme.brandViolet)
                                }

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(preset.name)
                                            .font(.system(size: 13, weight: .semibold))
                                        EngramPill(provider?.name ?? preset.providerID, tint: provider?.kind.brandColor ?? .secondary, fontSize: 9.5)
                                        EngramPill(preset.model, tint: EngramTheme.brandViolet, fontSize: 9.5)
                                    }
                                    HStack(spacing: 5) {
                                        if !preset.subtitle.isEmpty {
                                            Text(preset.subtitle)
                                                .font(.system(size: 11))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        ForEach(badges.prefix(3), id: \.self) { badge in
                                            Text("· \(badge)")
                                                .font(.system(size: 10.5, weight: .medium))
                                                .foregroundStyle(EngramTheme.synapticCyan)
                                        }
                                    }
                                }

                                Spacer()

                                Button("Use") {
                                    appState.applyPreset(preset)
                                    appState.selectedDestination = .chat
                                }
                                .buttonStyle(EngramPrimaryButtonStyle(compact: true))

                                Button("Edit") {
                                    openPresetEditor(for: preset)
                                }
                                .buttonStyle(EngramSecondaryButtonStyle(compact: true))

                                Button(role: .destructive) {
                                    appState.deletePreset(id: preset.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(EngramTheme.coralRed)
                                        .padding(6)
                                        .background(EngramTheme.coralRed.opacity(0.10), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .help("Delete Preset")
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(EngramTheme.recessedSurface(colorScheme).opacity(0.75))
                            )
                        }
                    }
                }
            }
        }
    }

    private var portableConfigCard: some View {
        let resolvedPath = appState.settings.harnessDefaults.resolvedConfigFilePath

        return EngramCard(cornerRadius: 15, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                EngramSectionHeader(
                    icon: "doc.badge.gearshape.fill",
                    iconColor: EngramTheme.brandSapphire,
                    title: "Portable Configuration File (config.json)",
                    subtitle: "Edit harnesses, LLMs, flags, and presets directly in JSON or version-control them. API keys stay strictly in macOS Keychain."
                ) {
                    EngramPill(
                        appState.settings.harnessDefaults.autoSyncExternalConfigFile ? "Auto-Synced" : "Manual",
                        dotColor: appState.settings.harnessDefaults.autoSyncExternalConfigFile ? EngramTheme.emerald : .secondary,
                        tint: appState.settings.harnessDefaults.autoSyncExternalConfigFile ? EngramTheme.emerald : .secondary
                    )
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("CONFIG FILE PATH")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.tertiary)
                    HStack(spacing: 8) {
                        styledTextField(HarnessRoutingConfiguration.defaultConfigFilePath(), text: Binding(
                            get: { appState.settings.harnessDefaults.configFilePath },
                            set: {
                                appState.settings.harnessDefaults.configFilePath = $0
                                appState.persistState()
                            }
                        ))
                        .font(.system(size: 12, design: .monospaced))

                        Button("Use Vault") {
                            let vaultConfig = URL(fileURLWithPath: appState.settings.vaultPath, isDirectory: true)
                                .appendingPathComponent("engram.config.json")
                                .path
                            appState.settings.harnessDefaults.configFilePath = vaultConfig
                            appState.persistState()
                            appState.flashStatus("Config path set inside Markdown vault")
                        }
                        .buttonStyle(EngramSecondaryButtonStyle(compact: true))
                        .help("Store engram.config.json inside your Git-versioned Markdown vault")

                        Button("Default") {
                            appState.settings.harnessDefaults.configFilePath = ""
                            appState.persistState()
                        }
                        .buttonStyle(EngramSecondaryButtonStyle(compact: true))
                    }
                    Text("Resolved: `\(resolvedPath)`")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }

                settingToggleRow(
                    title: "Auto-sync config.json with in-app changes",
                    subtitle: "Writes updates automatically and reloads external edits on launch (zero secrets written).",
                    isOn: Binding(
                        get: { appState.settings.harnessDefaults.autoSyncExternalConfigFile },
                        set: {
                            appState.settings.harnessDefaults.autoSyncExternalConfigFile = $0
                            appState.persistState()
                        }
                    )
                )

                HStack(spacing: 8) {
                    Button {
                        appState.openConfigFileInEditor()
                    } label: {
                        Label("Open in Editor", systemImage: "square.and.pencil")
                    }
                    .buttonStyle(EngramPrimaryButtonStyle(compact: true))

                    Button {
                        appState.reloadExternalConfigFile()
                    } label: {
                        Label("Reload File", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(EngramSecondaryButtonStyle(compact: true))

                    Button {
                        appState.revealConfigFileInFinder()
                    } label: {
                        Label("Finder", systemImage: "folder")
                    }
                    .buttonStyle(EngramSecondaryButtonStyle(compact: true))

                    Button {
                        exportConfigPanel()
                    } label: {
                        Label("Export…", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(EngramSecondaryButtonStyle(compact: true))

                    Button {
                        importConfigPanel()
                    } label: {
                        Label("Import…", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(EngramSecondaryButtonStyle(compact: true))

                    Spacer()

                    Button(showConfigJSONPreview ? "Hide JSON" : "Preview JSON") {
                        withAnimation(.easeOut(duration: 0.16)) {
                            showConfigJSONPreview.toggle()
                        }
                    }
                    .buttonStyle(EngramSecondaryButtonStyle(compact: true))
                }

                if let syncMsg = appState.lastConfigSyncMessage {
                    Text(syncMsg)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(syncMsg.contains("failed") || syncMsg.contains("Failed") ? EngramTheme.coralRed : EngramTheme.emerald)
                }

                if showConfigJSONPreview {
                    let doc = EngramConfigFileStore.makeDocument(settings: appState.settings, providers: appState.providers)
                    let pretty = (try? EngramConfigFileStore.encodePrettyJSON(doc))
                        .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                    ScrollView {
                        Text(pretty)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                    }
                    .frame(maxHeight: 240)
                    .background(EngramTheme.codeSurface(colorScheme), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(EngramTheme.subtleBorder(colorScheme), lineWidth: 1))
                }
            }
        }
    }

    private var presetEditorSheet: some View {
        let targetProvider = appState.providers.first(where: { $0.id == presetProviderIDDraft })
        let models = targetProvider.map { appState.availableModels(for: $0) } ?? []

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(EngramTheme.brandViolet.opacity(0.16))
                        .frame(width: 38, height: 38)
                    Image(systemName: "bookmark.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(EngramTheme.brandViolet)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(editingPresetID == nil ? "Create Harness & LLM Preset" : "Edit Harness & LLM Preset")
                        .font(.system(size: 15, weight: .bold))
                    Text("Bind a harness, LLM model, execution mode, reasoning effort, and extra flags into a 1-click preset.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            styledTextField("Preset Name (e.g. Fast Gemini Review)", text: $presetNameDraft)
            styledTextField("Subtitle (optional)", text: $presetSubtitleDraft)

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("HARNESS")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.tertiary)
                    Picker("", selection: $presetProviderIDDraft) {
                        ForEach(appState.providers) { p in
                            Text(p.name).tag(p.id)
                        }
                    }
                    .labelsHidden()
                    .onChange(of: presetProviderIDDraft) { _, newID in
                        if let p = appState.providers.first(where: { $0.id == newID }),
                           !appState.availableModels(for: p).contains(presetModelDraft) {
                            presetModelDraft = p.model
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 4) {
                    Text("LLM MODEL")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.tertiary)
                    styledTextField("Model ID", text: $presetModelDraft)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !models.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(models, id: \.self) { m in
                            EngramFilterPill(title: m, accent: EngramTheme.brandViolet, isSelected: presetModelDraft == m) {
                                presetModelDraft = m
                            }
                        }
                    }
                }
            }

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("EXECUTION MODE")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.tertiary)
                    Picker("", selection: $presetModeDraft) {
                        ForEach(HarnessExecutionMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 4) {
                    Text("REASONING EFFORT")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.tertiary)
                    Picker("", selection: $presetEffortDraft) {
                        ForEach(ReasoningEffort.allCases) { level in
                            Text(level.displayName).tag(level)
                        }
                    }
                    .labelsHidden()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("EXTRA CLI FLAGS (OPTIONAL)")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.tertiary)
                styledTextField("e.g. --no-server", text: $presetExtraArgsDraft)
                    .font(.system(size: 12, design: .monospaced))
            }

            HStack {
                Spacer()
                Button("Cancel") { showPresetEditorSheet = false }
                    .buttonStyle(EngramSecondaryButtonStyle())
                Button("Save Preset") {
                    let existing = editingPresetID.flatMap { eid in
                        appState.settings.harnessDefaults.presets.first(where: { $0.id == eid })
                    }
                    var harness = existing?.harness ?? (targetProvider?.harness ?? ProviderHarnessOptions())
                    harness.executionMode = presetModeDraft
                    harness.reasoningEffort = presetEffortDraft
                    harness.extraCLIArguments = presetExtraArgsDraft
                    let preset = HarnessPreset(
                        id: editingPresetID ?? UUID().uuidString,
                        name: presetNameDraft.trimmingCharacters(in: .whitespacesAndNewlines),
                        subtitle: presetSubtitleDraft.trimmingCharacters(in: .whitespacesAndNewlines),
                        providerID: presetProviderIDDraft,
                        model: presetModelDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "default" : presetModelDraft.trimmingCharacters(in: .whitespacesAndNewlines),
                        harness: harness,
                        systemPromptOverride: existing?.systemPromptOverride ?? "",
                        iconSystemName: targetProvider?.kind.iconSystemName ?? "bolt.circle.fill"
                    )
                    appState.savePreset(preset)
                    showPresetEditorSheet = false
                }
                .buttonStyle(EngramPrimaryButtonStyle())
                .disabled(presetNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || presetProviderIDDraft.isEmpty)
            }
        }
        .padding(22)
        .frame(width: 520)
        .background(EngramTheme.canvasBackground(colorScheme))
    }

    // MARK: - 1. Vault Card

    private var vaultCard: some View {
        EngramCard(cornerRadius: 15, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                EngramSectionHeader(
                    icon: "book.pages.fill",
                    iconColor: EngramTheme.emerald,
                    title: "Markdown Logbook Vault",
                    subtitle: "Plain-text source of truth — git-version it or open directly in Obsidian / VS Code."
                )

                HStack(spacing: 8) {
                    styledTextField("Vault Path", text: Binding(
                        get: { appState.settings.vaultPath },
                        set: { appState.updateVaultPath($0) }
                    ))

                    Button("Choose Folder…") {
                        chooseVaultFolder()
                    }
                    .buttonStyle(EngramSecondaryButtonStyle())

                    Button {
                        appState.openVaultInFinder()
                    } label: {
                        Label("Finder", systemImage: "folder")
                    }
                    .buttonStyle(EngramSecondaryButtonStyle())
                }

                HStack(spacing: 7) {
                    EngramPill("MEMORY.md", tint: EngramTheme.warmAmber, fontSize: 10)
                    EngramPill("USER.md", tint: EngramTheme.warmAmber, fontSize: 10)
                    EngramPill("logbook/YYYY-MM-DD.md", tint: EngramTheme.emerald, fontSize: 10)
                    EngramPill("topics/*.md", tint: EngramTheme.brandSapphire, fontSize: 10)
                    EngramPill("sessions/*.md", tint: EngramTheme.brandViolet, fontSize: 10)
                }
            }
        }
    }

    // MARK: - 2. Privacy & Redaction Shield Card

    private var privacyCard: some View {
        EngramCard(cornerRadius: 15, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                EngramSectionHeader(
                    icon: "lock.shield.fill",
                    iconColor: EngramTheme.synapticCyan,
                    title: "Privacy & Automatic Redaction Shield",
                    subtitle: "Scrubs API keys, tokens, credentials, and personal data before anything touches disk."
                ) {
                    EngramPill(
                        appState.settings.redaction.enabled ? "Active" : "Paused",
                        dotColor: appState.settings.redaction.enabled ? EngramTheme.emerald : .secondary,
                        tint: appState.settings.redaction.enabled ? EngramTheme.emerald : .secondary
                    )
                }

                VStack(spacing: 10) {
                    settingToggleRow(
                        title: "Automatically redact sensitive info before persisting",
                        subtitle: "Applies across live chats, quick memories, and historical imports.",
                        isOn: Binding(
                            get: { appState.settings.redaction.enabled },
                            set: { appState.settings.redaction.enabled = $0; appState.persistState() }
                        )
                    )

                    settingToggleRow(
                        title: "Secrets & Credentials",
                        subtitle: "API keys, GitHub/AWS/Slack/Stripe tokens, PEM keys, JWTs, Auth headers & DB passwords.",
                        isOn: Binding(
                            get: { appState.settings.redaction.redactSecretsAndCredentials },
                            set: { appState.settings.redaction.redactSecretsAndCredentials = $0; appState.persistState() }
                        ),
                        disabled: !appState.settings.redaction.enabled
                    )

                    settingToggleRow(
                        title: "Personal Data & PII",
                        subtitle: "Credit cards (Luhn-verified), SSNs, email addresses, and phone numbers.",
                        isOn: Binding(
                            get: { appState.settings.redaction.redactPII },
                            set: { appState.settings.redaction.redactPII = $0; appState.persistState() }
                        ),
                        disabled: !appState.settings.redaction.enabled
                    )
                }

                Rectangle()
                    .fill(EngramTheme.subtleBorder(colorScheme))
                    .frame(height: 1)

                VStack(alignment: .leading, spacing: 6) {
                    Text("CUSTOM BLOCKED TERMS (COMMA-SEPARATED)")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.tertiary)

                    HStack(spacing: 8) {
                        styledTextField("e.g. ProjectPhoenix, acme-prod-secret", text: $customTermsDraft)
                            .disabled(!appState.settings.redaction.enabled)

                        Button("Apply") {
                            let terms = customTermsDraft
                                .split(separator: ",")
                                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                                .filter { $0.count >= 3 }
                            appState.settings.redaction.customBlockedTerms = terms
                            appState.persistState()
                            appState.flashStatus("Updated custom redaction terms (\(terms.count))")
                        }
                        .buttonStyle(EngramSecondaryButtonStyle())
                        .disabled(!appState.settings.redaction.enabled)
                    }
                }

                // Live Redaction Sandbox
                VStack(alignment: .leading, spacing: 8) {
                    Text("LIVE REDACTION SANDBOX (NEVER SAVED TO DISK)")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.tertiary)

                    styledTextField("Paste sample text with a key, password, or email to verify redaction…", text: $redactionSampleInput)

                    if !redactionSampleInput.isEmpty {
                        let preview = SensitiveDataRedactor.redact(redactionSampleInput, policy: appState.settings.redaction)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(preview.redactedText)
                                .font(.system(size: 12, design: .monospaced))
                                .textSelection(.enabled)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(EngramTheme.codeSurface(colorScheme), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(EngramTheme.subtleBorder(colorScheme), lineWidth: 1))

                            HStack(spacing: 6) {
                                Image(systemName: preview.didRedact ? "checkmark.shield.fill" : "info.circle")
                                    .foregroundStyle(preview.didRedact ? EngramTheme.synapticCyan : .secondary)
                                Text(
                                    preview.didRedact
                                        ? "Protected: scrubbed \(preview.totalRedactions) item(s) — \(preview.summaryDescription)"
                                        : "No sensitive patterns detected in sample."
                                )
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(preview.didRedact ? EngramTheme.synapticCyan : .secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 3. Cognitive Recall Engine + Live Decay Chart

    private var recallEngineCard: some View {
        EngramCard(cornerRadius: 15, padding: 18) {
            VStack(alignment: .leading, spacing: 16) {
                EngramSectionHeader(
                    icon: "brain.head.profile",
                    iconColor: EngramTheme.brandViolet,
                    title: "Cognitive Recall Engine",
                    subtitle: "Tune BM25 lexical scoring, exponential temporal decay, and associative spreading."
                )

                VStack(spacing: 10) {
                    settingToggleRow(
                        title: "Auto-record every turn to daily logbook",
                        subtitle: "Appends concise episodic takeaways to logbook/YYYY-MM-DD.md automatically.",
                        isOn: Binding(
                            get: { appState.settings.recall.autoRecordLogbook },
                            set: { appState.settings.recall.autoRecordLogbook = $0; appState.persistState() }
                        )
                    )

                    settingToggleRow(
                        title: "Today + Yesterday episodic continuity",
                        subtitle: "Keeps your immediate working context warm across new sessions.",
                        isOn: Binding(
                            get: { appState.settings.recall.includeRecentContinuity },
                            set: { appState.settings.recall.includeRecentContinuity = $0; appState.persistState() }
                        )
                    )

                    settingToggleRow(
                        title: "1-hop [[wikilink]] & #tag associative spread",
                        subtitle: "Pulls strongly connected topic notes alongside direct cue matches.",
                        isOn: Binding(
                            get: { appState.settings.recall.enableAssociativeSpread },
                            set: { appState.settings.recall.enableAssociativeSpread = $0; appState.persistState() }
                        )
                    )
                }

                // Live Temporal Decay Visualization
                TemporalDecayChartView(
                    episodicHalfLifeDays: appState.settings.recall.episodicHalfLifeDays,
                    semanticHalfLifeDays: appState.settings.recall.semanticHalfLifeDays
                )

                VStack(spacing: 14) {
                    sliderRow(
                        title: "Injected Memory Token Budget",
                        valueText: "\(appState.settings.recall.tokenBudget) tok",
                        accent: EngramTheme.brandSapphire,
                        value: Binding(
                            get: { Double(appState.settings.recall.tokenBudget) },
                            set: { appState.settings.recall.tokenBudget = Int($0); appState.persistState() }
                        ),
                        range: 600...6000,
                        step: 200
                    )

                    sliderRow(
                        title: "Temporal Recency Weight (vs BM25 Relevance)",
                        valueText: String(format: "%.0f%% recency", appState.settings.recall.recencyWeight * 100),
                        accent: EngramTheme.brandViolet,
                        value: Binding(
                            get: { appState.settings.recall.recencyWeight },
                            set: { appState.settings.recall.recencyWeight = $0; appState.persistState() }
                        ),
                        range: 0.0...0.65,
                        step: 0.05
                    )

                    sliderRow(
                        title: "Episodic Logbook Half-Life",
                        valueText: "\(Int(appState.settings.recall.episodicHalfLifeDays)) days",
                        accent: EngramTheme.emerald,
                        value: Binding(
                            get: { appState.settings.recall.episodicHalfLifeDays },
                            set: { appState.settings.recall.episodicHalfLifeDays = $0; appState.persistState() }
                        ),
                        range: 3...90,
                        step: 1
                    )

                    sliderRow(
                        title: "Semantic Topic Half-Life",
                        valueText: "\(Int(appState.settings.recall.semanticHalfLifeDays)) days",
                        accent: EngramTheme.brandSapphire,
                        value: Binding(
                            get: { appState.settings.recall.semanticHalfLifeDays },
                            set: { appState.settings.recall.semanticHalfLifeDays = $0; appState.persistState() }
                        ),
                        range: 14...365,
                        step: 7
                    )

                    sliderRow(
                        title: "Max Cue-Triggered Hits per Turn",
                        valueText: "\(appState.settings.recall.maxHits) chunks",
                        accent: EngramTheme.synapticCyan,
                        value: Binding(
                            get: { Double(appState.settings.recall.maxHits) },
                            set: { appState.settings.recall.maxHits = Int($0); appState.persistState() }
                        ),
                        range: 2...12,
                        step: 1
                    )
                }
            }
        }
    }

    // MARK: - 4. Historical Sync Card

    private var historicalSyncCard: some View {
        EngramCard(cornerRadius: 15, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                EngramSectionHeader(
                    icon: "arrow.triangle.2.circlepath",
                    iconColor: EngramTheme.brandSapphire,
                    title: "Historical AI Memory Sync",
                    subtitle: "Deduplicated by SHA-256 fingerprint and scrubbed before persisting to your vault."
                ) {
                    EngramPill("\(appState.importedReceipts.count) imported", icon: "checkmark", tint: EngramTheme.emerald)
                }

                VStack(spacing: 10) {
                    settingToggleRow(
                        title: "Auto-discover & import new local AI history on launch",
                        subtitle: "Scans Gemini CLI, Antigravity, Copilot, OpenCode, Claude Code, Codex, LM Studio, Ollama & Aider.",
                        isOn: Binding(
                            get: { appState.settings.autoImportNewHistoryOnLaunch },
                            set: { appState.settings.autoImportNewHistoryOnLaunch = $0; appState.persistState() }
                        )
                    )

                    settingToggleRow(
                        title: "Add signposts for imported contexts in MEMORY.md",
                        subtitle: "Automatically links imported CLAUDE.md / GEMINI.md / AGENTS.md rules into your core index.",
                        isOn: Binding(
                            get: { appState.settings.autoImportLinkContextsInCoreMemory },
                            set: { appState.settings.autoImportLinkContextsInCoreMemory = $0; appState.persistState() }
                        ),
                        disabled: !appState.settings.autoImportNewHistoryOnLaunch
                    )
                }

                HStack(spacing: 10) {
                    Button {
                        Task { await appState.syncNewHistoricalItems(isLaunchSync: false) }
                    } label: {
                        HStack(spacing: 6) {
                            if appState.isImportingHistory || appState.isDiscoveringHistory {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                            }
                            Text("Sync New Items Now")
                        }
                    }
                    .buttonStyle(EngramPrimaryButtonStyle())
                    .disabled(appState.isImportingHistory || appState.isDiscoveringHistory)

                    Button("Open Import Workspace") {
                        appState.selectedDestination = .importHistory
                    }
                    .buttonStyle(EngramSecondaryButtonStyle())
                }
            }
        }
    }

    // MARK: - 5. External CLI Bridge Card

    private var externalBridgeCard: some View {
        let snippet = "cat \"\(appState.settings.vaultPath)/ENGRAM_CONTEXT.md\""

        return EngramCard(cornerRadius: 15, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                EngramSectionHeader(
                    icon: "terminal.fill",
                    iconColor: EngramTheme.brandIndigo,
                    title: "External Terminal AI Bridge",
                    subtitle: "Export a compact ENGRAM_CONTEXT.md snapshot so external CLI tools share your memory."
                )

                Text(snippet)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.primary.opacity(0.9))
                    .textSelection(.enabled)
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(EngramTheme.codeSurface(colorScheme), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(EngramTheme.subtleBorder(colorScheme), lineWidth: 1))

                HStack(spacing: 10) {
                    Button {
                        if let url = appState.exportExternalBridge() {
                            bridgeStatusMessage = "Written to \(url.path)"
                        }
                    } label: {
                        Label("Export ENGRAM_CONTEXT.md", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(EngramPrimaryButtonStyle())

                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(snippet, forType: .string)
                        bridgeStatusMessage = "Copied shell snippet to clipboard."
                    } label: {
                        Label("Copy Shell Snippet", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(EngramSecondaryButtonStyle())

                    if let msg = bridgeStatusMessage {
                        Text(msg)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(EngramTheme.emerald)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    // MARK: - 6. Updates Card

    private var updatesCard: some View {
        EngramCard(cornerRadius: 15, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                EngramSectionHeader(
                    icon: "arrow.down.circle.fill",
                    iconColor: EngramTheme.warmAmber,
                    title: "GitHub Releases & Auto-Update",
                    subtitle: "Downloads SHA-256 verified macOS bundles directly from GitHub Releases."
                ) {
                    EngramPill(
                        "v\(AppSettings.currentAppVersion()) (\(AppSettings.currentBuildNumber()))",
                        tint: EngramTheme.warmAmber
                    )
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("GITHUB REPOSITORY")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.tertiary)
                    styledTextField("owner/repo", text: Binding(
                        get: { appState.settings.githubRepository },
                        set: { appState.settings.githubRepository = $0; appState.persistState() }
                    ))
                }

                VStack(spacing: 10) {
                    settingToggleRow(
                        title: "Automatically check GitHub Releases on launch",
                        subtitle: "Notifies you discreetly with a banner whenever a newer build is available.",
                        isOn: Binding(
                            get: { appState.settings.checkUpdatesOnLaunch },
                            set: { appState.settings.checkUpdatesOnLaunch = $0; appState.persistState() }
                        )
                    )

                    settingToggleRow(
                        title: "Include pre-release builds",
                        subtitle: "Opt into beta tags and early preview builds.",
                        isOn: Binding(
                            get: { appState.settings.includePrereleases },
                            set: { appState.settings.includePrereleases = $0; appState.persistState() }
                        )
                    )
                }

                HStack {
                    Spacer()
                    Button {
                        appState.showUpdateSheet = true
                        Task { await appState.checkForUpdates(userInitiated: true) }
                    } label: {
                        Label("Check for Updates Now", systemImage: "sparkles")
                    }
                    .buttonStyle(EngramPrimaryButtonStyle())
                }
            }
        }
    }

    // MARK: - Reusable Setting Controls

    private func settingToggleRow(
        title: String,
        subtitle: String,
        isOn: Binding<Bool>,
        disabled: Bool = false
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(disabled ? .secondary : .primary)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 12)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(disabled)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(EngramTheme.recessedSurface(colorScheme).opacity(0.75))
        )
        .opacity(disabled ? 0.62 : 1.0)
    }

    private func sliderRow(
        title: String,
        valueText: String,
        accent: Color,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                Spacer()
                Text(valueText)
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(accent.opacity(0.13), in: Capsule())
            }
            Slider(value: value, in: range, step: step)
                .tint(accent)
        }
    }

    private func styledTextField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(EngramTheme.recessedSurface(colorScheme), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(EngramTheme.strongBorder(colorScheme), lineWidth: 1))
    }

    private func chooseVaultFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Select Vault Folder"
        if panel.runModal() == .OK, let url = panel.url {
            appState.updateVaultPath(url.path)
        }
    }

    private func chooseDefaultWorkingDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        panel.prompt = "Select Default Workspace"
        if panel.runModal() == .OK, let url = panel.url {
            appState.settings.defaultWorkingDirectory = url.path
            appState.persistState()
        }
    }

    private func exportConfigPanel() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "kobeanengram-config.json"
        panel.prompt = "Export Config"
        if panel.runModal() == .OK, let url = panel.url {
            appState.exportConfigFile(to: url)
        }
    }

    private func importConfigPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Import Config"
        if panel.runModal() == .OK, let url = panel.url {
            appState.importConfigFile(from: url)
        }
    }

    private func openPresetEditor(for preset: HarnessPreset?) {
        if let preset {
            editingPresetID = preset.id
            presetNameDraft = preset.name
            presetSubtitleDraft = preset.subtitle
            presetProviderIDDraft = preset.providerID
            presetModelDraft = preset.model
            presetModeDraft = preset.harness.executionMode
            presetEffortDraft = preset.harness.reasoningEffort
            presetExtraArgsDraft = preset.harness.extraCLIArguments
        } else {
            editingPresetID = nil
            let base = appState.activeBaseProvider ?? appState.providers.first
            presetNameDraft = ""
            presetSubtitleDraft = ""
            presetProviderIDDraft = base?.id ?? ""
            presetModelDraft = base?.model ?? "default"
            presetModeDraft = .harnessDefault
            presetEffortDraft = .harnessDefault
            presetExtraArgsDraft = ""
        }
        showPresetEditorSheet = true
    }
}

// MARK: - Live Temporal Decay Curve Visualization

private struct TemporalDecayChartView: View {
    @Environment(\.colorScheme) private var colorScheme
    let episodicHalfLifeDays: Double
    let semanticHalfLifeDays: Double

    private let horizonDays: Double = 120

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("LIVE MEMORY RETENTION CURVE (120 DAYS)")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(.tertiary)
                Spacer()
                legendItem(label: "Core (Pinned)", color: EngramTheme.warmAmber, dashed: true)
                legendItem(label: "Topics (\(Int(semanticHalfLifeDays))d)", color: EngramTheme.brandSapphire, dashed: false)
                legendItem(label: "Logbooks (\(Int(episodicHalfLifeDays))d)", color: EngramTheme.emerald, dashed: false)
            }

            ZStack {
                Canvas { ctx, size in
                    let leftPad: CGFloat = 34
                    let rightPad: CGFloat = 10
                    let topPad: CGFloat = 10
                    let bottomPad: CGFloat = 20
                    let plotW = max(10, size.width - leftPad - rightPad)
                    let plotH = max(10, size.height - topPad - bottomPad)

                    let gridColor = colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.08)

                    // Horizontal grid lines (100%, 50%, 0%)
                    for pct in [1.0, 0.5, 0.0] {
                        let y = topPad + plotH * (1 - pct)
                        var line = Path()
                        line.move(to: CGPoint(x: leftPad, y: y))
                        line.addLine(to: CGPoint(x: leftPad + plotW, y: y))
                        ctx.stroke(line, with: .color(gridColor), style: StrokeStyle(lineWidth: 1, dash: pct == 0.5 ? [3, 3] : []))
                    }

                    // Core pinned retention line (100%)
                    var coreLine = Path()
                    coreLine.move(to: CGPoint(x: leftPad, y: topPad))
                    coreLine.addLine(to: CGPoint(x: leftPad + plotW, y: topPad))
                    ctx.stroke(
                        coreLine,
                        with: .color(EngramTheme.warmAmber.opacity(0.8)),
                        style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                    )

                    // Helper to build exponential decay path + soft area fill
                    func drawDecayCurve(halfLife: Double, color: Color) {
                        let steps = 80
                        var strokePath = Path()
                        var fillPath = Path()
                        fillPath.move(to: CGPoint(x: leftPad, y: topPad + plotH))

                        for step in 0...steps {
                            let frac = Double(step) / Double(steps)
                            let day = frac * horizonDays
                            let retention = pow(0.5, day / max(1.0, halfLife))
                            let x = leftPad + CGFloat(frac) * plotW
                            let y = topPad + CGFloat(1.0 - retention) * plotH
                            if step == 0 {
                                strokePath.move(to: CGPoint(x: x, y: y))
                            } else {
                                strokePath.addLine(to: CGPoint(x: x, y: y))
                            }
                            fillPath.addLine(to: CGPoint(x: x, y: y))
                        }

                        fillPath.addLine(to: CGPoint(x: leftPad + plotW, y: topPad + plotH))
                        fillPath.closeSubpath()

                        ctx.fill(
                            fillPath,
                            with: .linearGradient(
                                Gradient(colors: [color.opacity(0.20), color.opacity(0.01)]),
                                startPoint: CGPoint(x: 0, y: topPad),
                                endPoint: CGPoint(x: 0, y: topPad + plotH)
                            )
                        )
                        ctx.stroke(strokePath, with: .color(color), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))

                        // Mark the 50% half-life point if within 120d window
                        if halfLife <= horizonDays {
                            let hx = leftPad + CGFloat(halfLife / horizonDays) * plotW
                            let hy = topPad + plotH * 0.5
                            let dotRect = CGRect(x: hx - 3.5, y: hy - 3.5, width: 7, height: 7)
                            ctx.fill(Path(ellipseIn: dotRect), with: .color(color))
                            ctx.stroke(Path(ellipseIn: dotRect.insetBy(dx: -1, dy: -1)), with: .color(.white.opacity(0.85)), lineWidth: 1.2)
                        }
                    }

                    drawDecayCurve(halfLife: semanticHalfLifeDays, color: EngramTheme.brandSapphire)
                    drawDecayCurve(halfLife: episodicHalfLifeDays, color: EngramTheme.emerald)
                }

                // Axis Labels Overlay
                VStack {
                    HStack {
                        Text("100%")
                        Spacer()
                    }
                    Spacer()
                    HStack {
                        Text("50%")
                        Spacer()
                    }
                    Spacer()
                    HStack {
                        Text("0%")
                        Spacer()
                    }
                }
                .font(.system(size: 9, weight: .medium).monospacedDigit())
                .foregroundStyle(.tertiary)
                .padding(.top, 4)
                .padding(.bottom, 16)

                VStack {
                    Spacer()
                    HStack {
                        Text("Today")
                        Spacer()
                        Text("30d")
                        Spacer()
                        Text("60d")
                        Spacer()
                        Text("90d")
                        Spacer()
                        Text("120d")
                    }
                    .font(.system(size: 9, weight: .medium).monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 32)
                    .padding(.trailing, 4)
                }
            }
            .frame(height: 122)
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(EngramTheme.recessedSurface(colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(EngramTheme.subtleBorder(colorScheme), lineWidth: 1)
        )
    }

    private func legendItem(label: String, color: Color, dashed: Bool) -> some View {
        HStack(spacing: 5) {
            if dashed {
                Rectangle()
                    .stroke(color, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                    .frame(width: 12, height: 1.5)
            } else {
                Capsule()
                    .fill(color)
                    .frame(width: 12, height: 3)
            }
            Text(label)
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}
