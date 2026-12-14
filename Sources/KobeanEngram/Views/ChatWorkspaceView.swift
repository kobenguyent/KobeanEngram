import AppKit
import KobeanEngramCore
import SwiftUI

public struct ChatWorkspaceView: View {
    @EnvironmentObject private var appState: AppState
    @State private var composerText: String = ""
    @State private var showQuickRememberSheet: Bool = false
    @State private var quickRememberText: String = ""

    public init() {}

    public var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                topContextBar
                Divider()
                messageTranscript
                if let err = appState.chatErrorMessage {
                    errorBanner(err)
                }
                Divider()
                composerArea
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if appState.showRecallInspector {
                Divider()
                RecallInspectorView()
                    .frame(width: 310)
            }
        }
        .sheet(isPresented: $showQuickRememberSheet) {
            quickRememberModal
        }
    }

    // MARK: - Top Context Bar

    private var topContextBar: some View {
        HStack(spacing: 10) {
            // Provider Switcher
            Menu {
                ForEach(appState.providers) { provider in
                    let state = appState.probeResults[provider.id]?.authState ?? .checking
                    Button {
                        appState.setSessionProvider(providerID: provider.id)
                    } label: {
                        HStack {
                            Text("\(provider.name) (\(provider.model))")
                            Spacer()
                            Text(state.label)
                        }
                    }
                }
                Divider()
                Button("Manage & Authenticate Providers…") {
                    appState.selectedDestination = .providers
                }
            } label: {
                HStack(spacing: 6) {
                    let active = appState.activeProvider
                    let state = active.flatMap { appState.probeResults[$0.id]?.authState } ?? .checking
                    Circle()
                        .fill(statusColor(state))
                        .frame(width: 8, height: 8)
                    Image(systemName: active?.kind.iconSystemName ?? "cpu")
                        .font(.caption)
                    Text(active?.name ?? "Select Provider")
                        .fontWeight(.semibold)
                    if let model = active?.model, !model.isEmpty {
                        Text("· \(model)")
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            // Workspace / Project Folder Button
            Button {
                chooseWorkingDirectory()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "folder")
                        .font(.caption)
                    if let dir = appState.currentSession?.workingDirectory, !dir.isEmpty {
                        Text(URL(fileURLWithPath: dir).lastPathComponent)
                            .lineLimit(1)
                    } else {
                        Text("Workspace")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.callout)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .help("Attach a project folder (sets working directory for local CLIs & tags logbook entries)")

            Spacer()

            // Memory Recall Toggle Pill
            Toggle(isOn: Binding(
                get: { appState.settings.recall.recallEnabled },
                set: {
                    appState.settings.recall.recallEnabled = $0
                    appState.persistState()
                }
            )) {
                Label("Memory", systemImage: "brain")
                    .font(.callout)
            }
            .toggleStyle(.button)
            .controlSize(.small)
            .help("Automatically inject relevant memories from your Markdown logbook before each prompt")

            // Pin Memory Quick Action
            Button {
                showQuickRememberSheet = true
            } label: {
                Label("Remember", systemImage: "pin")
                    .font(.callout)
            }
            .controlSize(.small)
            .help("Pin a durable fact or rule into MEMORY.md")

            // Distill Logbooks ("Sleep Cycle")
            Button {
                Task { await appState.distillRecentLogbooks() }
            } label: {
                if appState.isDistilling {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Distill", systemImage: "sparkles.rectangle.stack")
                        .font(.callout)
                }
            }
            .controlSize(.small)
            .disabled(appState.isDistilling)
            .help("Consolidate recent daily logbooks into clean semantic topic notes (topics/*.md)")

            // Toggle Recall Inspector
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    appState.showRecallInspector.toggle()
                }
            } label: {
                Image(systemName: "sidebar.right")
            }
            .buttonStyle(.borderless)
            .help("Toggle Recall Inspector")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Message List

    private var messageTranscript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if let session = appState.currentSession, !session.messages.isEmpty {
                        ForEach(session.messages) { msg in
                            messageRow(msg)
                                .id(msg.id)
                        }
                    } else {
                        emptyWelcomeView
                    }
                }
                .padding(18)
            }
            .onChange(of: appState.currentSession?.messages.last?.content) { _, _ in
                if let lastID = appState.currentSession?.messages.last?.id {
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
        }
    }

    private var emptyWelcomeView: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer(minLength: 36)
            HStack(spacing: 12) {
                Image(systemName: "brain.head.profile")
                    .font(.system(size: 36))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Persistent AI Memory Across Every Provider")
                        .font(.title2.bold())
                    Text("Every conversation writes structured memories to your plain-text Markdown logbook (`~/KobeanEngramVault`). Switch between Ollama, Gemini, Claude, OpenAI, or local CLIs — they all remember your past.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 12) {
                quickFeatureCard(
                    icon: "magnifyingglass.circle.fill",
                    title: "Cue-Triggered Recall",
                    detail: "BM25 lexical search + exponential temporal decay + [[wikilink]] spread activation."
                )
                quickFeatureCard(
                    icon: "book.closed.fill",
                    title: "Plain-Text Logbook",
                    detail: "Human-readable MEMORY.md, daily logbook/YYYY-MM-DD.md, and semantic topics/*.md."
                )
                quickFeatureCard(
                    icon: "terminal.fill",
                    title: "All Local AI Providers",
                    detail: "Auto-detects local Ollama & authenticated CLIs (gemini, copilot, claude, codex, opencode) + API keys."
                )
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Try Slash Commands or Starter Prompts")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    starterChip("/remember I build native macOS SwiftUI apps with SwiftPM and no Apple Developer account")
                    starterChip("/recall kobean-engram")
                }
            }
        }
        .frame(maxWidth: 820, alignment: .leading)
        .padding(.vertical, 20)
    }

    private func quickFeatureCard(icon: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
            Text(title)
                .font(.callout.weight(.semibold))
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
    }

    private func starterChip(_ prompt: String) -> some View {
        Button {
            composerText = prompt
        } label: {
            Text(prompt)
                .font(.caption)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.accentColor.opacity(0.10), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func messageRow(_ msg: ChatMessage) -> some View {
        let isUser = msg.role == .user
        return VStack(alignment: isUser ? .trailing : .leading, spacing: 6) {
            HStack(spacing: 8) {
                if isUser { Spacer() }
                Text(isUser ? "You" : (msg.providerName ?? "Assistant"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isUser ? Color.accentColor : .primary)
                if let model = msg.modelName, !model.isEmpty, !isUser {
                    Text(model)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.14), in: Capsule())
                        .foregroundStyle(.secondary)
                }
                Text(msg.timestamp, style: .time)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                if !isUser { Spacer() }
            }

            VStack(alignment: .leading, spacing: 8) {
                let isActiveStreamingMessage = appState.isGenerating && msg.id == appState.currentSession?.messages.last?.id
                if msg.content.isEmpty && isActiveStreamingMessage {
                    liveProgressView
                } else {
                    if isActiveStreamingMessage && !appState.liveActivityStatus.isEmpty {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text(appState.liveActivityStatus)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            elapsedTimerBadge
                        }
                    }
                    Text(LocalizedStringKey(msg.content))
                        .textSelection(.enabled)
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if !isUser && (!msg.recalledSummary.isEmpty || msg.loggedToPath != nil) {
                    HStack(spacing: 8) {
                        if !msg.recalledSummary.isEmpty {
                            Button {
                                appState.inspectedMessageRecall = msg.recalledSummary
                                appState.showRecallInspector = true
                            } label: {
                                Label(
                                    "Recalled \(msg.recalledSummary.count) engram\(msg.recalledSummary.count == 1 ? "" : "s")",
                                    systemImage: "brain"
                                )
                                .font(.caption2)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.13), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        if let logPath = msg.loggedToPath {
                            Button {
                                appState.selectedDocumentPath = logPath
                                appState.selectedDestination = .vault
                            } label: {
                                Label("Logged → \(logPath)", systemImage: "book.pages")
                                    .font(.caption2)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.green.opacity(0.13), in: Capsule())
                                    .foregroundStyle(.green)
                            }
                            .buttonStyle(.plain)
                        }

                        if msg.redactedItemCount > 0 {
                            Label(
                                "Redacted \(msg.redactedItemCount)",
                                systemImage: "lock.shield.fill"
                            )
                            .font(.caption2)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.teal.opacity(0.15), in: Capsule())
                            .foregroundStyle(.teal)
                            .help("Redacted before saving to memory: \(msg.redactionSummary ?? "sensitive info")")
                        }

                        Spacer()

                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(msg.content, forType: .string)
                            appState.flashStatus("Copied response")
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Copy message")
                    }
                    .padding(.top, 2)
                }
            }
            .padding(12)
            .background(
                isUser
                    ? Color.accentColor.opacity(0.13)
                    : Color(nsColor: .controlBackgroundColor),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .frame(maxWidth: 780, alignment: isUser ? .trailing : .leading)
        }
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
    }

    private var liveProgressView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(appState.liveActivityStatus.isEmpty ? "Thinking with recalled logbook context…" : appState.liveActivityStatus)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Spacer()
                elapsedTimerBadge
            }

            if !appState.liveActivityHistory.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(appState.liveActivityHistory.suffix(4).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .padding(7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .textBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    private var elapsedTimerBadge: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = Int(max(0, context.date.timeIntervalSince(appState.generationStartedAt ?? context.date)))
            let mins = elapsed / 60
            let secs = elapsed % 60
            Text(String(format: "%02d:%02d", mins, secs))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.secondary.opacity(0.12), in: Capsule())
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.caption)
                .lineLimit(3)
            Spacer()
            Button("Configure Providers") {
                appState.selectedDestination = .providers
            }
            .controlSize(.small)
            Button {
                appState.chatErrorMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12))
    }

    // MARK: - Composer

    private var composerArea: some View {
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 10) {
                TextEditor(text: $composerText)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 48, maxHeight: 130)
                    .padding(8)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
                    )
                    .overlay(alignment: .topLeading) {
                        if composerText.isEmpty {
                            Text("Ask any AI provider… (Tip: /remember <fact>, /recall <query>, /distill)")
                                .font(.body)
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 10)
                                .allowsHitTesting(false)
                        }
                    }

                if appState.isGenerating {
                    Button {
                        appState.stopGeneration()
                    } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 26))
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                    .help("Stop generating")
                } else {
                    Button {
                        sendCurrentPrompt()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 26))
                            .foregroundStyle(composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.secondary : Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("Send (⌘⏎)")
                }
            }

            HStack {
                Text("⌘⏎ to send · Auto-logging \(appState.settings.recall.autoRecordLogbook ? "ON" : "OFF") · Redaction \(appState.settings.redaction.enabled ? "ON" : "OFF") → \(appState.settings.vaultPath)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if let tag = appState.currentSession?.projectTag, !tag.isEmpty {
                    Text("#\(tag)")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var quickRememberModal: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Pin Durable Memory to MEMORY.md")
                .font(.headline)
            Text("Pinned engrams never decay and are unconditionally shared with every AI provider across all sessions.")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextEditor(text: $quickRememberText)
                .font(.body)
                .frame(height: 100)
                .padding(6)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Spacer()
                Button("Cancel") {
                    showQuickRememberSheet = false
                }
                Button("Pin to Core Memory") {
                    appState.rememberCoreFact(quickRememberText, kind: .rule)
                    quickRememberText = ""
                    showQuickRememberSheet = false
                }
                .buttonStyle(.borderedProminent)
                .disabled(quickRememberText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 460)
    }

    private func sendCurrentPrompt() {
        let text = composerText
        composerText = ""
        appState.sendMessage(text)
    }

    private func chooseWorkingDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Select Workspace Folder"
        if panel.runModal() == .OK, let url = panel.url {
            appState.setSessionWorkingDirectory(url.path)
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
