import KobeanEngramCore
import SwiftUI

public struct ProvidersView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedProviderID: String?
    @State private var apiKeyInput: String = ""
    @State private var connectionTestMessage: String?
    @State private var isTestingConnection: Bool = false
    @State private var showAddCustomSheet: Bool = false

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
                .frame(minWidth: 480)
        }
        .background(EngramTheme.canvasBackground(colorScheme))
        .onAppear {
            if selectedProviderID == nil {
                selectedProviderID = appState.activeProvider?.id ?? appState.providers.first?.id
            }
            loadSelectedKey()
        }
        .onChange(of: selectedProviderID) { _, _ in
            connectionTestMessage = nil
            loadSelectedKey()
        }
        .sheet(isPresented: $showAddCustomSheet) {
            addCustomProviderSheet
        }
    }

    // MARK: - Left Provider List Column

    private var providerListColumn: some View {
        let readyCount = appState.probeResults.values.filter { $0.authState == .ready }.count
        let localProviders = appState.providers.filter { $0.kind.isCLI || $0.kind == .ollama }
        let cloudProviders = appState.providers.filter { !$0.kind.isCLI && $0.kind != .ollama }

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
                    Text("AI Providers")
                        .font(.system(size: 14, weight: .bold))
                    Text("\(readyCount) of \(appState.providers.count) ready")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                EngramIconButton("plus", activeColor: EngramTheme.brandSapphire, help: "Add Custom API or Local CLI Provider") {
                    showAddCustomSheet = true
                }

                EngramIconButton("arrow.clockwise", help: "Re-scan Local CLIs, Ollama Models & Keychain Auth") {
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
                        Text("LOCAL MACHINE (CLI & OLLAMA)")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 6)

                        ForEach(localProviders) { provider in
                            ProviderRowCard(
                                provider: provider,
                                state: appState.probeResults[provider.id]?.authState ?? .checking,
                                isSelected: selectedProviderID == provider.id,
                                isActiveInChat: appState.activeProvider?.id == provider.id
                            ) {
                                selectedProviderID = provider.id
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text("CLOUD & CUSTOM APIS")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 6)

                        ForEach(cloudProviders) { provider in
                            ProviderRowCard(
                                provider: provider,
                                state: appState.probeResults[provider.id]?.authState ?? .checking,
                                isSelected: selectedProviderID == provider.id,
                                isActiveInChat: appState.activeProvider?.id == provider.id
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

    // MARK: - Right Provider Detail Column

    private var providerDetailColumn: some View {
        ScrollView {
            if let provider = selectedProvider {
                let probe = appState.probeResults[provider.id]
                let state = probe?.authState ?? .checking
                let resolvedKey = appState.secretStore.resolveAPIKey(for: provider)
                let brandColor = provider.kind.brandColor

                VStack(alignment: .leading, spacing: 18) {
                    // Hero Provider Header Card
                    EngramCard(cornerRadius: 16, padding: 18, accentBorder: brandColor.opacity(0.32)) {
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
                                HStack(spacing: 8) {
                                    Text(provider.name)
                                        .font(.system(size: 19, weight: .bold, design: .rounded))
                                    EngramPill(state.label, dotColor: state.themeColor, tint: state.themeColor, fontSize: 10.5)
                                    if appState.activeProvider?.id == provider.id {
                                        EngramPill("Active in Chat", icon: "checkmark.circle.fill", tint: EngramTheme.brandSapphire, fontSize: 10.5)
                                    }
                                }

                                Text(probe?.detail ?? provider.kind.displayName)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(.secondary)
                            }

                            Spacer(minLength: 10)

                            Button {
                                appState.setSessionProvider(providerID: provider.id)
                                appState.selectedDestination = .chat
                            } label: {
                                Label("Use in Chat", systemImage: "bubble.left.and.text.bubble.right.fill")
                            }
                            .buttonStyle(EngramPrimaryButtonStyle())
                        }
                    }

                    // Authentication Card
                    EngramCard(cornerRadius: 14, padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            if provider.kind.isCLI {
                                EngramSectionHeader(
                                    icon: "terminal.fill",
                                    iconColor: brandColor,
                                    title: "Local CLI Authentication",
                                    subtitle: "Runs `\(provider.kind.defaultExecutableName ?? "custom")` locally and injects your recalled Markdown memory."
                                )

                                HStack(spacing: 8) {
                                    styledTextField("Executable path (auto-detected if blank)", text: bindingFor(provider, \.executablePath))

                                    if provider.kind.authTerminalCommand != nil {
                                        Button {
                                            appState.launchCLIAuthenticationInTerminal(for: provider)
                                        } label: {
                                            Label("Authenticate in Terminal", systemImage: "apple.terminal")
                                        }
                                        .buttonStyle(EngramSecondaryButtonStyle())
                                    }
                                }

                                if provider.kind == .customCLI {
                                    styledTextField("CLI arguments (use {prompt} or leave empty for stdin)", text: bindingFor(provider, \.customCLIArguments))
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
                                    subtitle: "Stored locally in your macOS Keychain — never written to your Markdown vault."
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

                    // Model & Behavior Card
                    EngramCard(cornerRadius: 14, padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            EngramSectionHeader(
                                icon: "slider.horizontal.3",
                                iconColor: EngramTheme.brandSapphire,
                                title: "Model & System Behavior",
                                subtitle: "Choose a detected model preset or enter any custom model ID."
                            )

                            let allPresets = Array(Set(provider.availableModels + (provider.model.isEmpty ? [] : [provider.model]))).sorted()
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
                                Text("MODEL IDENTIFIER")
                                    .font(.system(size: 10, weight: .bold))
                                    .tracking(0.8)
                                    .foregroundStyle(.tertiary)
                                styledTextField("Type any model ID…", text: bindingFor(provider, \.model))
                            }

                            VStack(alignment: .leading, spacing: 5) {
                                Text("OPTIONAL SYSTEM PROMPT PREFIX")
                                    .font(.system(size: 10, weight: .bold))
                                    .tracking(0.8)
                                    .foregroundStyle(.tertiary)
                                TextEditor(text: bindingFor(provider, \.systemPromptOverride))
                                    .font(.system(size: 12.5))
                                    .scrollContentBackground(.hidden)
                                    .frame(height: 82)
                                    .padding(10)
                                    .background(EngramTheme.recessedSurface(colorScheme), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(EngramTheme.strongBorder(colorScheme), lineWidth: 1))
                            }
                        }
                    }

                    // Connection Diagnostics & Remove Bar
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
                .frame(maxWidth: 860, alignment: .leading)
            } else {
                EngramEmptyState(
                    icon: "cpu",
                    title: "Select an AI Provider",
                    subtitle: "Choose a local CLI, Ollama host, or cloud API provider to configure authentication and models.",
                    accent: EngramTheme.synapticCyan
                )
            }
        }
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
                    Text("Add Custom AI Provider")
                        .font(.system(size: 15.5, weight: .bold))
                    Text("Connect LM Studio, Groq, DeepSeek, vLLM, or any custom CLI.")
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
                styledTextField("Arguments template (e.g. -p \"{prompt}\" or leave empty for stdin)", text: $customCLIArgs)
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
                    Label("Add Provider", systemImage: "plus")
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
                appState.updateProvider(updated)
            }
        )
    }

    private func loadSelectedKey() {
        guard let provider = selectedProvider else {
            apiKeyInput = ""
            return
        }
        apiKeyInput = appState.secretStore.loadKeychainKey(forProviderID: provider.id) ?? ""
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
    let action: () -> Void

    var body: some View {
        let brandColor = provider.kind.brandColor

        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(brandColor.opacity(isSelected ? 0.22 : 0.14))
                        .frame(width: 32, height: 32)
                    Image(systemName: provider.kind.iconSystemName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(brandColor)
                }

                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 5) {
                        Text(provider.name)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if isActiveInChat {
                            Image(systemName: "star.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(EngramTheme.warmAmber)
                        }
                    }

                    Text(provider.model)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                EngramPill(state.label, dotColor: state.themeColor, tint: state.themeColor, fontSize: 9.5)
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
