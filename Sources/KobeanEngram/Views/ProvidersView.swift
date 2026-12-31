import AppKit
import KobeanEngramCore
import SwiftUI

public struct ProvidersView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedProviderID: String?
    @State private var apiKeyInput: String = ""
    @State private var customModelDraft: String = ""
    @State private var envVarsDraft: String = ""
    @State private var customHeadersDraft: String = ""
    @State private var maxTokensDraft: String = ""
    @State private var historyTurnsDraft: String = ""
    @State private var timeoutSecondsDraft: String = ""
    @State private var connectionTestMessage: String?
    @State private var isTestingConnection: Bool = false
    @State private var isLoadingDrafts: Bool = false
    @State private var showAddCustomSheet: Bool = false
    @State private var showSavePresetSheet: Bool = false

    // Save Preset Sheet fields
    @State private var presetNameDraft: String = ""
    @State private var presetSubtitleDraft: String = ""

    // Add Custom Provider Sheet fields
    @State private var customName: String = ""
    @State private var customKind: ProviderKind = .customOpenAI
    @State private var customBaseURL: String = "http://127.0.0.1:1234/v1"
    @State private var customModel: String = "default"
    @State private var customExePath: String = ""
    @State private var customCLIArgs: String = ""

    public init() {}

    public var body: some View {
        HSplitView {
            providerListColumn
                .frame(minWidth: 296, idealWidth: 336, maxWidth: 400)
            providerDetailColumn
                .frame(minWidth: 500)
        }
        .background(EngramTheme.canvasBackground(colorScheme))
        .onAppear {
            if selectedProviderID == nil {
                selectedProviderID = appState.activeBaseProvider?.id ?? appState.providers.first?.id
            }
            loadSelectedDrafts()
        }
        .onChange(of: selectedProviderID) { _, _ in
            connectionTestMessage = nil
            loadSelectedDrafts()
        }
        .sheet(isPresented: $showAddCustomSheet) {
            addCustomProviderSheet
        }
        .sheet(isPresented: $showSavePresetSheet) {
            savePresetSheet
        }
    }

    // MARK: - Left Provider List Column

    private var providerListColumn: some View {
        let readyCount = appState.probeResults.values.filter { $0.authState == .ready }.count
        let localProviders = appState.providers.filter { $0.kind.isCLI || $0.kind == .ollama }
        let cloudProviders = appState.providers.filter { !$0.kind.isCLI && $0.kind != .ollama }
        let defaultHarnessID = appState.settings.harnessDefaults.defaultProviderID

        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(EngramTheme.synapticCyan.opacity(0.16))
                        .frame(width: 28, height: 28)
                    Image(systemName: "cpu")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(EngramTheme.synapticCyan)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Harnesses & LLMs")
                        .font(.system(size: 14, weight: .bold))
                    Text("\(readyCount) of \(appState.providers.count) ready")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                EngramIconButton("plus", activeColor: EngramTheme.brandSapphire, help: "Add Custom API or Local CLI Harness") {
                    showAddCustomSheet = true
                }

                EngramIconButton("arrow.clockwise", help: "Re-scan Local CLIs, Models & Keychain Auth") {
                    Task { await appState.refreshProviders() }
                }
            }
            .padding(14)
            .background(EngramTheme.secondarySurface(colorScheme))

            Rectangle()
                .fill(EngramTheme.subtleBorder(colorScheme))
                .frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("LOCAL HARNESSES (CLI & OLLAMA)")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 6)

                        ForEach(localProviders) { provider in
                            ProviderRowCard(
                                provider: provider,
                                state: appState.probeResults[provider.id]?.authState ?? .checking,
                                isSelected: selectedProviderID == provider.id,
                                isActiveInChat: appState.activeBaseProvider?.id == provider.id,
                                isDefaultHarness: defaultHarnessID == provider.id
                            ) {
                                selectedProviderID = provider.id
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text("CLOUD & CUSTOM LLM APIS")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 6)

                        ForEach(cloudProviders) { provider in
                            ProviderRowCard(
                                provider: provider,
                                state: appState.probeResults[provider.id]?.authState ?? .checking,
                                isSelected: selectedProviderID == provider.id,
                                isActiveInChat: appState.activeBaseProvider?.id == provider.id,
                                isDefaultHarness: defaultHarnessID == provider.id
                            ) {
                                selectedProviderID = provider.id
                            }
                        }
                    }
                }
                .padding(11)
            }
            .background(EngramTheme.sidebarBackground(colorScheme))
        }
    }

    // MARK: - Right Provider & Harness Detail Column

    private var providerDetailColumn: some View {
        ScrollView {
            if let provider = selectedProvider {
                let probe = appState.probeResults[provider.id]
                let state = probe?.authState ?? .checking
                let resolvedKey = appState.secretStore.resolveAPIKey(for: provider)
                let brandColor = provider.kind.brandColor
                let isDefaultHarness = appState.settings.harnessDefaults.defaultProviderID == provider.id
                let isRefreshingModels = appState.refreshingModelProviderIDs.contains(provider.id)

                VStack(alignment: .leading, spacing: 18) {
                    // 1. Hero Provider Header Card
                    EngramCard(cornerRadius: 16, padding: 18, accentBorder: brandColor.opacity(0.32)) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .center, spacing: 14) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [brandColor.opacity(0.24), brandColor.opacity(0.11)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 52, height: 52)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                .strokeBorder(brandColor.opacity(0.35), lineWidth: 1)
                                        )
                                    Image(systemName: provider.kind.iconSystemName)
                                        .font(.system(size: 23, weight: .semibold))
                                        .foregroundStyle(brandColor)
                                }

                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 7) {
                                        Text(provider.name)
                                            .font(.system(size: 19, weight: .bold, design: .rounded))
                                        EngramPill(state.label, dotColor: state.themeColor, tint: state.themeColor, fontSize: 10.5)
                                        if isDefaultHarness {
                                            EngramPill("Default", icon: "star.fill", tint: EngramTheme.warmAmber, fontSize: 10.5)
                                        }
                                        if appState.activeBaseProvider?.id == provider.id {
                                            EngramPill("Active in Chat", icon: "checkmark.circle.fill", tint: EngramTheme.brandSapphire, fontSize: 10.5)
                                        }
                                        if !provider.isEnabled {
                                            EngramPill("Disabled", tint: .secondary, fontSize: 10.5)
                                        }
                                    }

                                    Text(probe?.detail ?? provider.kind.displayName)
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(.secondary)
                                }

                                Spacer(minLength: 10)
                            }

                            HStack(spacing: 9) {
                                Button {
                                    appState.setSessionProvider(providerID: provider.id)
                                    appState.selectedDestination = .chat
                                } label: {
                                    Label("Use in Chat", systemImage: "bubble.left.and.text.bubble.right.fill")
                                }
                                .buttonStyle(EngramPrimaryButtonStyle(compact: true))

                                Button {
                                    appState.setDefaultHarness(
                                        providerID: isDefaultHarness ? "" : provider.id,
                                        modelOverride: ""
                                    )
                                } label: {
                                    Label(
                                        isDefaultHarness ? "Default Harness" : "Set as Default",
                                        systemImage: isDefaultHarness ? "star.fill" : "star"
                                    )
                                }
                                .buttonStyle(EngramSecondaryButtonStyle(compact: true))

                                Button {
                                    presetNameDraft = "\(provider.name) (\(provider.model))"
                                    presetSubtitleDraft = provider.harness.summaryBadges(for: provider.kind).joined(separator: " · ")
                                    showSavePresetSheet = true
                                } label: {
                                    Label("Save Preset…", systemImage: "bookmark.fill")
                                }
                                .buttonStyle(EngramSecondaryButtonStyle(compact: true))

                                Spacer()

                                Toggle("Enabled", isOn: boolBinding(for: provider, \.isEnabled))
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                    .font(.system(size: 12, weight: .medium))
                            }
                        }
                    }

                    // 2. Authentication & Binary / Endpoint Card
                    EngramCard(cornerRadius: 14, padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            if provider.kind.isCLI {
                                EngramSectionHeader(
                                    icon: "terminal.fill",
                                    iconColor: brandColor,
                                    title: "Local CLI Executable & Auth",
                                    subtitle: "Runs `\(provider.kind.defaultExecutableName ?? "custom")` locally and injects your recalled Markdown memory."
                                )

                                HStack(spacing: 8) {
                                    styledTextField("Executable path (auto-detected if blank)", text: bindingFor(provider, \.executablePath))

                                    Button("Browse…") {
                                        chooseExecutable(for: provider)
                                    }
                                    .buttonStyle(EngramSecondaryButtonStyle(compact: true))

                                    if provider.kind.authTerminalCommand != nil {
                                        Button {
                                            appState.launchCLIAuthenticationInTerminal(for: provider)
                                        } label: {
                                            Label("Auth in Terminal", systemImage: "apple.terminal")
                                        }
                                        .buttonStyle(EngramSecondaryButtonStyle(compact: true))
                                    }
                                }

                                if provider.kind == .customCLI {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text("CUSTOM CLI ARGUMENT TEMPLATE (SUPPORTS {prompt} AND {model})")
                                            .font(.system(size: 10, weight: .bold))
                                            .tracking(0.8)
                                            .foregroundStyle(.tertiary)
                                        styledTextField("e.g. --model {model} -p \"{prompt}\" (leave empty for stdin)", text: bindingFor(provider, \.customCLIArguments))
                                    }
                                }
                            } else if provider.kind == .ollama {
                                EngramSectionHeader(
                                    icon: "desktopcomputer",
                                    iconColor: brandColor,
                                    title: "Local Ollama Server",
                                    subtitle: "No API key required — locally pulled models (`ollama list`) are auto-discovered."
                                )

                                styledTextField("Ollama Base URL", text: bindingFor(provider, \.baseURL))
                            } else {
                                EngramSectionHeader(
                                    icon: "key.fill",
                                    iconColor: EngramTheme.warmAmber,
                                    title: "API Key Authentication (macOS Keychain)",
                                    subtitle: "Stored locally in your macOS Keychain — never written to your vault or config.json."
                                ) {
                                    EngramPill(
                                        "Source: \(resolvedKey.source.rawValue)",
                                        dotColor: resolvedKey.source == .none ? EngramTheme.warmAmber : EngramTheme.emerald,
                                        tint: resolvedKey.source == .none ? EngramTheme.warmAmber : EngramTheme.emerald
                                    )
                                }

                                HStack(spacing: 8) {
                                    SecureField("Paste API key…", text: $apiKeyInput)
                                        .textFieldStyle(.plain)
                                        .font(.system(size: 13))
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 8)
                                        .background(EngramTheme.recessedSurface(colorScheme), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(EngramTheme.strongBorder(colorScheme), lineWidth: 1))

                                    Button("Save Key") {
                                        appState.saveAPIKey(apiKeyInput, forProviderID: provider.id)
                                    }
                                    .buttonStyle(EngramPrimaryButtonStyle())

                                    if resolvedKey.source == .keychain {
                                        Button("Clear") {
                                            apiKeyInput = ""
                                            appState.saveAPIKey("", forProviderID: provider.id)
                                        }
                                        .buttonStyle(EngramSecondaryButtonStyle())
                                    }
                                }

                                if let envHint = provider.kind.environmentVariableNames.first {
                                    Text("Tip: You can also export `\(envHint)` in your shell environment.")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }

                                VStack(alignment: .leading, spacing: 5) {
                                    Text("API BASE URL")
                                        .font(.system(size: 10, weight: .bold))
                                        .tracking(0.8)
                                        .foregroundStyle(.tertiary)
                                    styledTextField("https://api.openai.com/v1", text: bindingFor(provider, \.baseURL))
                                }
                            }
                        }
                    }

                    // 3. LLM Model Selection Card
                    EngramCard(cornerRadius: 14, padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            EngramSectionHeader(
                                icon: "sparkles",
                                iconColor: EngramTheme.brandViolet,
                                title: "Choose LLM Model",
                                subtitle: "Select a discovered model, fetch live models, or pin any custom model ID."
                            ) {
                                if provider.kind.supportsModelDiscovery {
                                    Button {
                                        Task { await appState.refreshModels(for: provider.id) }
                                    } label: {
                                        HStack(spacing: 5) {
                                            if isRefreshingModels {
                                                ProgressView().controlSize(.mini)
                                            } else {
                                                Image(systemName: "arrow.clockwise")
                                            }
                                            Text(isRefreshingModels ? "Fetching…" : "Fetch Models")
                                        }
                                    }
                                    .buttonStyle(EngramSecondaryButtonStyle(compact: true))
                                    .disabled(isRefreshingModels)
                                }
                            }

                            let allPresets = appState.availableModels(for: provider)
                            if !allPresets.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(allPresets, id: \.self) { m in
                                            EngramFilterPill(
                                                title: m,
                                                accent: brandColor,
                                                isSelected: provider.model == m
                                            ) {
                                                var updated = provider
                                                updated.model = m
                                                appState.updateProvider(updated)
                                            }
                                        }
                                    }
                                }
                            }

                            VStack(alignment: .leading, spacing: 5) {
                                Text("ACTIVE MODEL IDENTIFIER")
                                    .font(.system(size: 10, weight: .bold))
                                    .tracking(0.8)
                                    .foregroundStyle(.tertiary)
                                HStack(spacing: 8) {
                                    styledTextField("Type any model ID…", text: bindingFor(provider, \.model))
                                        .font(.system(size: 13, design: .monospaced))

                                    Button("Pin Preset") {
                                        appState.addCustomModel(provider.model, toProviderID: provider.id, selectNow: true)
                                    }
                                    .buttonStyle(EngramSecondaryButtonStyle(compact: true))
                                    .disabled(provider.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || provider.availableModels.contains(provider.model))
                                }
                            }

                            VStack(alignment: .leading, spacing: 5) {
                                Text("ADD CUSTOM MODEL PRESET")
                                    .font(.system(size: 10, weight: .bold))
                                    .tracking(0.8)
                                    .foregroundStyle(.tertiary)
                                HStack(spacing: 8) {
                                    styledTextField("e.g. claude-opus-4-6, gemini-2.5-flash, qwen3-coder:30b", text: $customModelDraft)
                                    Button("Add & Select") {
                                        appState.addCustomModel(customModelDraft, toProviderID: provider.id, selectNow: true)
                                        customModelDraft = ""
                                    }
                                    .buttonStyle(EngramSecondaryButtonStyle(compact: true))
                                    .disabled(customModelDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                }
                            }
                        }
                    }

                    // 4. Harness Adjustments Card (CLI Execution Flags or API Generation Tuning)
                    harnessAdjustmentsCard(for: provider)

                    // 5. System Prompt Prefix Card
                    EngramCard(cornerRadius: 14, padding: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            EngramSectionHeader(
                                icon: "text.alignleft",
                                iconColor: EngramTheme.brandSapphire,
                                title: "System Prompt Prefix",
                                subtitle: "Optional standing persona or harness instructions prepended before recalled memory."
                            )

                            TextEditor(text: bindingFor(provider, \.systemPromptOverride))
                                .font(.system(size: 12.5))
                                .scrollContentBackground(.hidden)
                                .frame(height: 82)
                                .padding(10)
                                .background(EngramTheme.recessedSurface(colorScheme), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(EngramTheme.strongBorder(colorScheme), lineWidth: 1))
                        }
                    }

                    // 6. Connection Diagnostics & Remove Bar
                    EngramCard(cornerRadius: 13, padding: 14) {
                        HStack(spacing: 12) {
                            Button {
                                runConnectionTest(for: provider)
                            } label: {
                                HStack(spacing: 6) {
                                    if isTestingConnection {
                                        ProgressView().controlSize(.mini)
                                    } else {
                                        Image(systemName: "bolt.horizontal.circle.fill")
                                            .foregroundStyle(EngramTheme.brandSapphire)
                                    }
                                    Text(isTestingConnection ? "Testing…" : "Test Connection")
                                }
                            }
                            .buttonStyle(EngramSecondaryButtonStyle())
                            .disabled(isTestingConnection)

                            if let msg = connectionTestMessage {
                                let failed = msg.hasPrefix("Failed")
                                HStack(spacing: 6) {
                                    Image(systemName: failed ? "xmark.circle.fill" : "checkmark.circle.fill")
                                        .foregroundStyle(failed ? EngramTheme.coralRed : EngramTheme.emerald)
                                    Text(msg)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(failed ? EngramTheme.coralRed : EngramTheme.emerald)
                                        .lineLimit(2)
                                }
                            }

                            Spacer()

                            if !provider.id.hasPrefix("provider-") {
                                Button(role: .destructive) {
                                    appState.removeProvider(id: provider.id)
                                    selectedProviderID = appState.providers.first?.id
                                } label: {
                                    Label("Remove", systemImage: "trash")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(EngramTheme.coralRed)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(EngramTheme.coralRed.opacity(0.11), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(22)
                .frame(maxWidth: 880, alignment: .leading)
            } else {
                EngramEmptyState(
                    icon: "cpu",
                    title: "Select an AI Harness",
                    subtitle: "Choose a local CLI agent harness, Ollama host, or cloud LLM API to configure models, flags, and authentication.",
                    accent: EngramTheme.synapticCyan
                )
            }
        }
        .background(EngramTheme.canvasBackground(colorScheme))
    }

    // MARK: - Harness Adjustments Card

    private func harnessAdjustmentsCard(for provider: AIProviderConfig) -> some View {
        let badges = provider.harness.summaryBadges(for: provider.kind)

        return EngramCard(cornerRadius: 14, padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                EngramSectionHeader(
                    icon: "slider.horizontal.3",
                    iconColor: EngramTheme.synapticCyan,
                    title: provider.kind.isCLI ? "CLI Harness Configuration" : "API & LLM Generation Tuning",
                    subtitle: provider.kind.isCLI
                        ? "Adjust execution permissions, reasoning effort, agent profile, extra CLI flags, and environment variables."
                        : "Tune temperature, output tokens, context turn window, timeout, and custom HTTP headers."
                ) {
                    if provider.harness.hasCustomAdjustments {
                        Button("Reset Defaults") {
                            appState.resetProviderHarnessOptions(providerID: provider.id)
                            loadSelectedDrafts()
                        }
                        .buttonStyle(EngramSecondaryButtonStyle(compact: true))
                    }
                }

                if !badges.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(badges, id: \.self) { b in
                                EngramPill(b, tint: EngramTheme.synapticCyan, fontSize: 10)
                            }
                        }
                    }
                }

                // Execution Mode + Reasoning Effort Pickers
                if provider.kind.supportsExecutionMode || provider.kind.supportsReasoningEffort {
                    HStack(alignment: .top, spacing: 12) {
                        if provider.kind.supportsExecutionMode {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("EXECUTION / APPROVAL MODE")
                                    .font(.system(size: 10, weight: .bold))
                                    .tracking(0.8)
                                    .foregroundStyle(.tertiary)
                                Picker("", selection: harnessBinding(for: provider, \.executionMode)) {
                                    ForEach(HarnessExecutionMode.allCases) { mode in
                                        Text(mode.displayName).tag(mode)
                                    }
                                }
                                .labelsHidden()
                                Text(provider.harness.executionMode.summary)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        if provider.kind.supportsReasoningEffort {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("REASONING EFFORT")
                                    .font(.system(size: 10, weight: .bold))
                                    .tracking(0.8)
                                    .foregroundStyle(.tertiary)
                                Picker("", selection: harnessBinding(for: provider, \.reasoningEffort)) {
                                    ForEach(ReasoningEffort.allCases) { level in
                                        Text(level.displayName).tag(level)
                                    }
                                }
                                .labelsHidden()
                                Text(provider.kind.isCLI
                                     ? "Passed via CLI effort/variant flag when non-default."
                                     : "Sent as `reasoning_effort` for o-series / GPT-5 / OpenRouter.")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }

                // CLI-Specific Options
                if provider.kind.isCLI {
                    if provider.kind.supportsAgentProfile {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("AGENT PROFILE (--agent)")
                                .font(.system(size: 10, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(.tertiary)
                            styledTextField("Optional custom agent name (leave empty for default)", text: harnessBinding(for: provider, \.agentName))
                        }
                    }

                    if provider.kind == .antigravityCLI {
                        VStack(spacing: 8) {
                            compactToggleRow(
                                title: "Persistent bidirectional worker pool",
                                subtitle: "Keeps a warm `agy --input-format stream-json` process per session to skip cold starts.",
                                isOn: harnessBinding(for: provider, \.usePersistentSession)
                            )
                            compactToggleRow(
                                title: "Disable CLI slash-command expansion (--disable-slash-commands)",
                                subtitle: "Prevents KobeanEngram slash prompts from colliding with Antigravity built-in commands.",
                                isOn: harnessBinding(for: provider, \.disableSlashCommands)
                            )
                        }
                    }

                    if provider.kind == .geminiCLI {
                        VStack(spacing: 8) {
                            compactToggleRow(
                                title: "Skip workspace trust prompt (--skip-trust)",
                                subtitle: "Prevents headless macOS GUI runs from failing on untrusted workspace checks.",
                                isOn: harnessBinding(for: provider, \.skipWorkspaceTrust)
                            )
                            compactToggleRow(
                                title: "Run inside Gemini sandbox (--sandbox)",
                                subtitle: "Isolates shell & file operations in Gemini CLI's sandbox container.",
                                isOn: harnessBinding(for: provider, \.sandboxEnabled)
                            )
                        }
                    }

                    if provider.kind.supportsAdditionalDirectories {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("ADDITIONAL WORKSPACE DIRECTORIES (--add-dir)")
                                    .font(.system(size: 10, weight: .bold))
                                    .tracking(0.8)
                                    .foregroundStyle(.tertiary)
                                Spacer()
                                Button {
                                    addWorkspaceDirectory(for: provider)
                                } label: {
                                    Label("Add Folder…", systemImage: "folder.badge.plus")
                                }
                                .buttonStyle(EngramSecondaryButtonStyle(compact: true))
                            }

                            if provider.harness.additionalDirectories.isEmpty {
                                Text("None configured — only the active session's workspace folder is attached.")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            } else {
                                VStack(spacing: 5) {
                                    ForEach(provider.harness.additionalDirectories, id: \.self) { dir in
                                        HStack(spacing: 8) {
                                            Image(systemName: "folder.fill")
                                                .font(.system(size: 11))
                                                .foregroundStyle(EngramTheme.warmAmber)
                                            Text(dir)
                                                .font(.system(size: 11.5, design: .monospaced))
                                                .lineLimit(1)
                                            Spacer()
                                            Button {
                                                var updated = provider
                                                updated.harness.additionalDirectories.removeAll { $0 == dir }
                                                appState.updateProvider(updated)
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .foregroundStyle(.secondary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(EngramTheme.recessedSurface(colorScheme), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    }
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text("EXTRA CLI FLAGS (APPENDED TO EVERY INVOCATION)")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(.tertiary)
                        styledTextField("e.g. --no-server --add-dir ~/shared-docs", text: harnessBinding(for: provider, \.extraCLIArguments))
                            .font(.system(size: 12.5, design: .monospaced))
                    }

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("HISTORY TURNS INJECTED")
                                .font(.system(size: 10, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(.tertiary)
                            styledTextField("Default (8)", text: $historyTurnsDraft)
                                .onChange(of: historyTurnsDraft) { _, val in
                                    applyOptionalInt(val, for: provider, keyPath: \.historyTurnLimit)
                                }
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            Text("TIMEOUT (SECONDS)")
                                .font(.system(size: 10, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(.tertiary)
                            styledTextField("Default (no limit)", text: $timeoutSecondsDraft)
                                .onChange(of: timeoutSecondsDraft) { _, val in
                                    applyOptionalInt(val, for: provider, keyPath: \.timeoutSeconds)
                                }
                        }
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("CUSTOM ENVIRONMENT VARIABLES (ONE KEY=VALUE PER LINE)")
                                .font(.system(size: 10, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(.tertiary)
                            Spacer()
                            Button("Apply Env") {
                                var updated = provider
                                updated.harness.environmentVariables = ProviderHarnessOptions.parseKeyValueLines(envVarsDraft, separator: "=")
                                appState.updateProvider(updated)
                                appState.flashStatus("Saved \(updated.harness.environmentVariables.count) env var(s) for \(provider.name)")
                            }
                            .buttonStyle(EngramSecondaryButtonStyle(compact: true))
                        }
                        TextEditor(text: $envVarsDraft)
                            .font(.system(size: 12, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .frame(height: 62)
                            .padding(8)
                            .background(EngramTheme.recessedSurface(colorScheme), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(EngramTheme.strongBorder(colorScheme), lineWidth: 1))
                    }

                    // Live CLI Command Preview
                    let preview = LocalCLIProviderClient.commandPreview(for: provider)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("LIVE COMMAND PREVIEW")
                                .font(.system(size: 10, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(.tertiary)
                            Spacer()
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(preview, forType: .string)
                                appState.flashStatus("Copied CLI command preview")
                            } label: {
                                Label("Copy", systemImage: "doc.on.doc")
                            }
                            .buttonStyle(EngramSecondaryButtonStyle(compact: true))
                        }
                        Text(preview)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.primary.opacity(0.9))
                            .textSelection(.enabled)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(EngramTheme.codeSurface(colorScheme), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(EngramTheme.subtleBorder(colorScheme), lineWidth: 1))
                    }
                } else {
                    // API & Ollama Generation Controls
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Toggle("Custom Temperature", isOn: Binding(
                                    get: { provider.harness.temperature != nil },
                                    set: { enabled in
                                        var updated = provider
                                        updated.harness.temperature = enabled ? 0.7 : nil
                                        appState.updateProvider(updated)
                                    }
                                ))
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .font(.system(size: 12.5, weight: .medium))

                                Spacer()

                                if let temp = provider.harness.temperature {
                                    Text(String(format: "%.2f", temp))
                                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(EngramTheme.synapticCyan)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2)
                                        .background(EngramTheme.synapticCyan.opacity(0.14), in: Capsule())
                                } else {
                                    Text("Model Default")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                            }

                            if let temp = provider.harness.temperature {
                                Slider(
                                    value: Binding(
                                        get: { temp },
                                        set: { newVal in
                                            var updated = provider
                                            updated.harness.temperature = (newVal * 20).rounded() / 20
                                            appState.updateProvider(updated)
                                        }
                                    ),
                                    in: 0.0...(provider.kind == .anthropic ? 1.0 : 2.0),
                                    step: 0.05
                                )
                                .tint(EngramTheme.synapticCyan)
                            }
                        }
                        .padding(11)
                        .background(EngramTheme.recessedSurface(colorScheme).opacity(0.75), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("MAX OUTPUT TOKENS")
                                    .font(.system(size: 10, weight: .bold))
                                    .tracking(0.8)
                                    .foregroundStyle(.tertiary)
                                styledTextField(provider.kind == .anthropic ? "Default (4096)" : "Model default", text: $maxTokensDraft)
                                    .onChange(of: maxTokensDraft) { _, val in
                                        applyOptionalInt(val, for: provider, keyPath: \.maxTokens)
                                    }
                            }

                            VStack(alignment: .leading, spacing: 5) {
                                Text("HISTORY TURNS")
                                    .font(.system(size: 10, weight: .bold))
                                    .tracking(0.8)
                                    .foregroundStyle(.tertiary)
                                styledTextField("Default (16)", text: $historyTurnsDraft)
                                    .onChange(of: historyTurnsDraft) { _, val in
                                        applyOptionalInt(val, for: provider, keyPath: \.historyTurnLimit)
                                    }
                            }

                            VStack(alignment: .leading, spacing: 5) {
                                Text("TIMEOUT (SEC)")
                                    .font(.system(size: 10, weight: .bold))
                                    .tracking(0.8)
                                    .foregroundStyle(.tertiary)
                                styledTextField(provider.kind == .ollama ? "Default (240)" : "Default (180)", text: $timeoutSecondsDraft)
                                    .onChange(of: timeoutSecondsDraft) { _, val in
                                        applyOptionalInt(val, for: provider, keyPath: \.timeoutSeconds)
                                    }
                            }
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text("CUSTOM HTTP HEADERS (ONE Header: Value PER LINE)")
                                    .font(.system(size: 10, weight: .bold))
                                    .tracking(0.8)
                                    .foregroundStyle(.tertiary)
                                Spacer()
                                Button("Apply Headers") {
                                    var updated = provider
                                    updated.harness.customHeaders = ProviderHarnessOptions.parseKeyValueLines(customHeadersDraft, separator: ":")
                                    appState.updateProvider(updated)
                                    appState.flashStatus("Saved \(updated.harness.customHeaders.count) header(s) for \(provider.name)")
                                }
                                .buttonStyle(EngramSecondaryButtonStyle(compact: true))
                            }
                            TextEditor(text: $customHeadersDraft)
                                .font(.system(size: 12, design: .monospaced))
                                .scrollContentBackground(.hidden)
                                .frame(height: 62)
                                .padding(8)
                                .background(EngramTheme.recessedSurface(colorScheme), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(EngramTheme.strongBorder(colorScheme), lineWidth: 1))
                        }
                    }
                }
            }
        }
    }

    // MARK: - Save Preset Sheet

    private var savePresetSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(EngramTheme.brandSapphire.opacity(0.16))
                        .frame(width: 38, height: 38)
                    Image(systemName: "bookmark.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(EngramTheme.brandSapphire)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Save Harness & LLM Preset")
                        .font(.system(size: 15, weight: .bold))
                    Text("Switch back to this exact harness, model, and flag setup in one click from Chat.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            styledTextField("Preset Name (e.g. Deep Refactor · XHigh)", text: $presetNameDraft)
            styledTextField("Short Subtitle (optional)", text: $presetSubtitleDraft)

            HStack {
                Spacer()
                Button("Cancel") { showSavePresetSheet = false }
                    .buttonStyle(EngramSecondaryButtonStyle())
                Button("Save Preset") {
                    if let provider = selectedProvider {
                        let preset = HarnessPreset(
                            name: presetNameDraft.trimmingCharacters(in: .whitespacesAndNewlines),
                            subtitle: presetSubtitleDraft.trimmingCharacters(in: .whitespacesAndNewlines),
                            providerID: provider.id,
                            model: provider.model,
                            harness: provider.harness,
                            systemPromptOverride: provider.systemPromptOverride,
                            iconSystemName: provider.kind.iconSystemName
                        )
                        appState.savePreset(preset)
                    }
                    showSavePresetSheet = false
                }
                .buttonStyle(EngramPrimaryButtonStyle())
                .disabled(presetNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
        .background(EngramTheme.canvasBackground(colorScheme))
    }

    // MARK: - Add Custom Provider Sheet

    private var addCustomProviderSheet: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(EngramTheme.synapticCyan.opacity(0.16))
                        .frame(width: 40, height: 40)
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(EngramTheme.synapticCyan)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add Custom Harness / Provider")
                        .font(.system(size: 15.5, weight: .bold))
                    Text("Connect LM Studio, Groq, DeepSeek, vLLM, or any custom CLI harness.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Picker("Provider Type", selection: $customKind) {
                Text("OpenAI-Compatible API (LM Studio, Groq, DeepSeek, vLLM)").tag(ProviderKind.customOpenAI)
                Text("Custom Local CLI Tool").tag(ProviderKind.customCLI)
                Text("Ollama Server (Custom Host)").tag(ProviderKind.ollama)
            }

            styledTextField("Display Name (e.g. DeepSeek, LM Studio, My CLI)", text: $customName)

            if customKind == .customCLI {
                styledTextField("Executable Path (e.g. /opt/homebrew/bin/llm)", text: $customExePath)
                styledTextField("Arguments template (e.g. -m {model} -p \"{prompt}\" or blank for stdin)", text: $customCLIArgs)
            } else {
                styledTextField("Base URL (e.g. http://127.0.0.1:1234/v1)", text: $customBaseURL)
                styledTextField("Model ID (e.g. deepseek-chat)", text: $customModel)
            }

            HStack {
                Spacer()
                Button("Cancel") { showAddCustomSheet = false }
                    .buttonStyle(EngramSecondaryButtonStyle())
                Button {
                    appState.addCustomProvider(
                        name: customName,
                        kind: customKind,
                        baseURL: customBaseURL,
                        model: customModel,
                        executablePath: customExePath,
                        customArgs: customCLIArgs
                    )
                    customName = ""
                    showAddCustomSheet = false
                } label: {
                    Label("Add Harness", systemImage: "plus")
                }
                .buttonStyle(EngramPrimaryButtonStyle())
                .disabled(customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 500)
        .background(EngramTheme.canvasBackground(colorScheme))
    }

    // MARK: - Helpers

    private func compactToggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(EngramTheme.recessedSurface(colorScheme).opacity(0.75))
        )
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

    private var selectedProvider: AIProviderConfig? {
        guard let id = selectedProviderID else { return nil }
        return appState.providers.first(where: { $0.id == id })
    }

    private func bindingFor(_ provider: AIProviderConfig, _ keyPath: WritableKeyPath<AIProviderConfig, String>) -> Binding<String> {
        Binding(
            get: {
                appState.providers.first(where: { $0.id == provider.id })?[keyPath: keyPath] ?? provider[keyPath: keyPath]
            },
            set: { newValue in
                guard var updated = appState.providers.first(where: { $0.id == provider.id }) else { return }
                updated[keyPath: keyPath] = newValue
                appState.updateProvider(updated, reprobe: false)
            }
        )
    }

    private func boolBinding(for provider: AIProviderConfig, _ keyPath: WritableKeyPath<AIProviderConfig, Bool>) -> Binding<Bool> {
        Binding(
            get: {
                appState.providers.first(where: { $0.id == provider.id })?[keyPath: keyPath] ?? provider[keyPath: keyPath]
            },
            set: { newValue in
                guard var updated = appState.providers.first(where: { $0.id == provider.id }) else { return }
                updated[keyPath: keyPath] = newValue
                appState.updateProvider(updated, reprobe: false)
            }
        )
    }

    private func harnessBinding<T>(for provider: AIProviderConfig, _ keyPath: WritableKeyPath<ProviderHarnessOptions, T>) -> Binding<T> {
        Binding(
            get: {
                appState.providers.first(where: { $0.id == provider.id })?.harness[keyPath: keyPath] ?? provider.harness[keyPath: keyPath]
            },
            set: { newValue in
                guard var updated = appState.providers.first(where: { $0.id == provider.id }) else { return }
                updated.harness[keyPath: keyPath] = newValue
                appState.updateProvider(updated, reprobe: false)
            }
        )
    }

    private func applyOptionalInt(
        _ raw: String,
        for provider: AIProviderConfig,
        keyPath: WritableKeyPath<ProviderHarnessOptions, Int?>
    ) {
        guard !isLoadingDrafts else { return }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var updated = appState.providers.first(where: { $0.id == provider.id }) else { return }
        if trimmed.isEmpty {
            if updated.harness[keyPath: keyPath] != nil {
                updated.harness[keyPath: keyPath] = nil
                appState.updateProvider(updated, reprobe: false)
            }
        } else if let parsed = Int(trimmed), parsed >= 0 {
            if updated.harness[keyPath: keyPath] != parsed {
                updated.harness[keyPath: keyPath] = parsed
                appState.updateProvider(updated, reprobe: false)
            }
        }
    }

    private func chooseExecutable(for provider: AIProviderConfig) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Select CLI Binary"
        if panel.runModal() == .OK, let url = panel.url {
            var updated = provider
            updated.executablePath = url.path
            appState.updateProvider(updated, reprobe: true)
        }
    }

    private func addWorkspaceDirectory(for provider: AIProviderConfig) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Add Workspace Directory"
        if panel.runModal() == .OK, let url = panel.url {
            var updated = provider
            if !updated.harness.additionalDirectories.contains(url.path) {
                updated.harness.additionalDirectories.append(url.path)
                appState.updateProvider(updated, reprobe: false)
            }
        }
    }

    private func loadSelectedDrafts() {
        isLoadingDrafts = true
        defer { isLoadingDrafts = false }
        guard let provider = selectedProvider else {
            apiKeyInput = ""
            envVarsDraft = ""
            customHeadersDraft = ""
            maxTokensDraft = ""
            historyTurnsDraft = ""
            timeoutSecondsDraft = ""
            return
        }
        apiKeyInput = appState.secretStore.loadKeychainKey(forProviderID: provider.id) ?? ""
        envVarsDraft = ProviderHarnessOptions.formatKeyValueLines(provider.harness.environmentVariables, separator: "=")
        customHeadersDraft = ProviderHarnessOptions.formatKeyValueLines(provider.harness.customHeaders, separator: ": ")
        maxTokensDraft = provider.harness.maxTokens.map(String.init) ?? ""
        historyTurnsDraft = provider.harness.historyTurnLimit.map(String.init) ?? ""
        timeoutSecondsDraft = provider.harness.timeoutSeconds.map(String.init) ?? ""
    }

    private func runConnectionTest(for provider: AIProviderConfig) {
        isTestingConnection = true
        connectionTestMessage = nil
        let key = appState.secretStore.resolveAPIKey(for: provider).key
        Task {
            do {
                let result = try await appState.providerRouter.testConnection(provider: provider, apiKey: key)
                connectionTestMessage = result
                await appState.refreshProviders()
            } catch {
                connectionTestMessage = "Failed: \(error.localizedDescription)"
            }
            isTestingConnection = false
        }
    }
}

// MARK: - Provider List Row Card

private struct ProviderRowCard: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    let provider: AIProviderConfig
    let state: ProviderAuthState
    let isSelected: Bool
    let isActiveInChat: Bool
    let isDefaultHarness: Bool
    let action: () -> Void

    var body: some View {
        let brandColor = provider.kind.brandColor
        let badges = provider.harness.summaryBadges(for: provider.kind)

        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(brandColor.opacity(isSelected ? 0.22 : 0.14))
                        .frame(width: 32, height: 32)
                    Image(systemName: provider.kind.iconSystemName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(provider.isEnabled ? brandColor : .secondary)
                }

                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 5) {
                        Text(provider.name)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(provider.isEnabled ? .primary : .secondary)
                            .lineLimit(1)
                        if isDefaultHarness {
                            Image(systemName: "star.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(EngramTheme.warmAmber)
                                .help("Default Harness")
                        } else if isActiveInChat {
                            Circle()
                                .fill(EngramTheme.brandSapphire)
                                .frame(width: 5.5, height: 5.5)
                        }
                    }

                    HStack(spacing: 4) {
                        Text(provider.model)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if let firstBadge = badges.first {
                            Text("· \(firstBadge)")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(EngramTheme.synapticCyan)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 4)

                EngramPill(
                    provider.isEnabled ? state.label : "Off",
                    dotColor: provider.isEnabled ? state.themeColor : .secondary,
                    tint: provider.isEnabled ? state.themeColor : .secondary,
                    fontSize: 9.5
                )
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8.5)
            .opacity(provider.isEnabled ? 1.0 : 0.65)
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
                        isSelected ? brandColor.opacity(0.42) : Color.clear,
                        lineWidth: 1
                    )
            )
            .overlay(alignment: .leading) {
                if isSelected {
                    Capsule()
                        .fill(brandColor)
                        .frame(width: 3, height: 20)
                        .padding(.leading, 2)
                }
            }
            .shadow(color: isSelected ? EngramTheme.cardShadow(colorScheme) : .clear, radius: 4, y: 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.13), value: isHovered)
    }
}
