import KobeanEngramCore
import SwiftUI

public struct ProvidersView: View {
    @EnvironmentObject private var appState: AppState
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
                .frame(minWidth: 280, idealWidth: 320, maxWidth: 380)
            providerDetailColumn
                .frame(minWidth: 460)
        }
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

    private var providerListColumn: some View {
        VStack(spacing: 0) {
            HStack {
                Text("AI Providers")
                    .font(.headline)
                Spacer()
                Button {
                    showAddCustomSheet = true
                } label: {
                    Image(systemName: "plus")
                }
                .help("Add Custom OpenAI-Compatible API or Local CLI Provider")

                Button {
                    Task { await appState.refreshProviders() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Re-scan Local CLIs, Ollama Models & Keychain Auth")
            }
            .padding(12)

            Divider()

            List {
                Section("Local Machine (CLI & Ollama)") {
                    ForEach(appState.providers.filter { $0.kind.isCLI || $0.kind == .ollama }) { provider in
                        providerRow(provider)
                    }
                }

                Section("Cloud & Custom APIs") {
                    ForEach(appState.providers.filter { !$0.kind.isCLI && $0.kind != .ollama }) { provider in
                        providerRow(provider)
                    }
                }
            }
        }
    }

    private func providerRow(_ provider: AIProviderConfig) -> some View {
        let probe = appState.probeResults[provider.id]
        let state = probe?.authState ?? .checking
        let selected = selectedProviderID == provider.id
        return Button {
            selectedProviderID = provider.id
        } label: {
            HStack(spacing: 10) {
                Image(systemName: provider.kind.iconSystemName)
                    .frame(width: 20)
                    .foregroundStyle(selected ? Color.accentColor : .secondary)

                VStack(alignment: .leading, spacing: 2) {
                    Text(provider.name)
                        .font(.callout.weight(selected ? .semibold : .regular))
                    Text(provider.model)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                HStack(spacing: 4) {
                    Circle()
                        .fill(statusColor(state))
                        .frame(width: 7, height: 7)
                    Text(state.label)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(selected ? Color.accentColor.opacity(0.14) : Color.clear)
    }

    private var providerDetailColumn: some View {
        ScrollView {
            if let provider = selectedProvider {
                let probe = appState.probeResults[provider.id]
                let resolvedKey = appState.secretStore.resolveAPIKey(for: provider)

                VStack(alignment: .leading, spacing: 18) {
                    // Header
                    HStack(alignment: .center, spacing: 12) {
                        Image(systemName: provider.kind.iconSystemName)
                            .font(.system(size: 28))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 44, height: 44)
                            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))

                        VStack(alignment: .leading, spacing: 3) {
                            Text(provider.name)
                                .font(.title2.bold())
                            Text(probe?.detail ?? provider.kind.displayName)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button("Use in Active Chat") {
                            appState.setSessionProvider(providerID: provider.id)
                            appState.selectedDestination = .chat
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    Divider()

                    // Authentication Section
                    GroupBox {
                        VStack(alignment: .leading, spacing: 12) {
                            if provider.kind.isCLI {
                                Text("Local CLI Authentication")
                                    .font(.callout.weight(.semibold))
                                Text("KobeanEngram runs your locally authenticated CLI (`\(provider.kind.defaultExecutableName ?? "custom")`) directly in the background and automatically injects recalled Markdown logbook context.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                HStack {
                                    TextField("Executable path (auto-detected if blank)", text: bindingFor(provider, \.executablePath))
                                        .textFieldStyle(.roundedBorder)
                                    if provider.kind.authTerminalCommand != nil {
                                        Button("Authenticate in Terminal") {
                                            appState.launchCLIAuthenticationInTerminal(for: provider)
                                        }
                                        .buttonStyle(.bordered)
                                    }
                                }

                                if provider.kind == .customCLI {
                                    TextField("CLI arguments (use {prompt} or omit to pass via stdin)", text: bindingFor(provider, \.customCLIArguments))
                                        .textFieldStyle(.roundedBorder)
                                }
                            } else if provider.kind == .ollama {
                                Text("Local Ollama Server (No API Key Needed)")
                                    .font(.callout.weight(.semibold))
                                TextField("Ollama Base URL", text: bindingFor(provider, \.baseURL))
                                    .textFieldStyle(.roundedBorder)
                                Text("All locally pulled models (`ollama list`) are auto-discovered and share the same KobeanEngram memory vault.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                HStack {
                                    Text("API Key Authentication (macOS Keychain)")
                                        .font(.callout.weight(.semibold))
                                    Spacer()
                                    Text("Source: \(resolvedKey.source.rawValue)")
                                        .font(.caption)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2)
                                        .background(
                                            (resolvedKey.source == .none ? Color.orange : Color.green).opacity(0.16),
                                            in: Capsule()
                                        )
                                }

                                HStack(spacing: 8) {
                                    SecureField("Paste API key (stored in macOS Keychain)", text: $apiKeyInput)
                                        .textFieldStyle(.roundedBorder)
                                    Button("Save Key") {
                                        appState.saveAPIKey(apiKeyInput, forProviderID: provider.id)
                                    }
                                    .buttonStyle(.borderedProminent)

                                    if resolvedKey.source == .keychain {
                                        Button("Clear") {
                                            apiKeyInput = ""
                                            appState.saveAPIKey("", forProviderID: provider.id)
                                        }
                                        .buttonStyle(.bordered)
                                    }
                                }

                                if let envHint = provider.kind.environmentVariableNames.first {
                                    Text("Tip: You can also export `\(envHint)` in your environment, or store your key securely here in Keychain.")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }

                                TextField("API Base URL", text: bindingFor(provider, \.baseURL))
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                        .padding(6)
                    }

                    // Model & System Prompt Section
                    GroupBox {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Model & Behavior")
                                .font(.callout.weight(.semibold))

                            HStack(spacing: 10) {
                                if !provider.availableModels.isEmpty {
                                    Picker("Preset", selection: bindingFor(provider, \.model)) {
                                        ForEach(Array(Set(provider.availableModels + [provider.model])).sorted(), id: \.self) { m in
                                            Text(m).tag(m)
                                        }
                                    }
                                    .frame(maxWidth: 280)
                                }
                                TextField("Or type any model ID", text: bindingFor(provider, \.model))
                                    .textFieldStyle(.roundedBorder)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Optional System Prompt Prefix (prepended before recalled memory logbook)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextEditor(text: bindingFor(provider, \.systemPromptOverride))
                                    .font(.callout)
                                    .frame(height: 70)
                                    .padding(4)
                                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                        .padding(6)
                    }

                    // Connection Test & Delete
                    HStack(spacing: 12) {
                        Button {
                            runConnectionTest(for: provider)
                        } label: {
                            if isTestingConnection {
                                ProgressView().controlSize(.small)
                            } else {
                                Label("Test Connection", systemImage: "bolt.horizontal.circle")
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(isTestingConnection)

                        if let msg = connectionTestMessage {
                            Text(msg)
                                .font(.caption)
                                .foregroundStyle(msg.hasPrefix("Failed") ? .red : .green)
                                .lineLimit(2)
                        }

                        Spacer()

                        if !provider.id.hasPrefix("provider-") {
                            Button("Remove Provider", role: .destructive) {
                                appState.removeProvider(id: provider.id)
                                selectedProviderID = appState.providers.first?.id
                            }
                        }
                    }
                }
                .padding(20)
            } else {
                Text("Select an AI provider to configure authentication and models.")
                    .foregroundStyle(.secondary)
                    .padding(40)
            }
        }
    }

    private var addCustomProviderSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add Custom AI Provider")
                .font(.headline)

            Picker("Type", selection: $customKind) {
                Text("Custom OpenAI-Compatible API (LM Studio, Groq, DeepSeek, vLLM)").tag(ProviderKind.customOpenAI)
                Text("Custom Local CLI Tool").tag(ProviderKind.customCLI)
                Text("Ollama Server (Custom Host)").tag(ProviderKind.ollama)
            }

            TextField("Display Name (e.g. DeepSeek, LM Studio, My CLI)", text: $customName)
                .textFieldStyle(.roundedBorder)

            if customKind == .customCLI {
                TextField("Executable Path (e.g. /opt/homebrew/bin/llm)", text: $customExePath)
                    .textFieldStyle(.roundedBorder)
                TextField("Arguments template (e.g. -p \"{prompt}\" or leave empty for stdin)", text: $customCLIArgs)
                    .textFieldStyle(.roundedBorder)
            } else {
                TextField("Base URL (e.g. http://127.0.0.1:1234/v1)", text: $customBaseURL)
                    .textFieldStyle(.roundedBorder)
                TextField("Model ID (e.g. deepseek-chat)", text: $customModel)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Spacer()
                Button("Cancel") { showAddCustomSheet = false }
                Button("Add Provider") {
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
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 480)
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

    private func statusColor(_ state: ProviderAuthState) -> Color {
        switch state {
        case .ready: return .green
        case .needsAuth: return .orange
        case .unavailable: return .red
        case .checking: return .gray
        }
    }
}
