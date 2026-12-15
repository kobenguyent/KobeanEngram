import AppKit
import KobeanEngramCore
import SwiftUI

public struct ChatWorkspaceView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    @State private var composerText: String = ""
    @State private var showQuickRememberSheet: Bool = false
    @State private var quickRememberText: String = ""
    @State private var quickRememberKind: MemoryItemKind = .rule
    @FocusState private var isComposerFocused: Bool

    public init() {}

    public var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                topContextBar
                Rectangle()
                    .fill(EngramTheme.subtleBorder(colorScheme))
                    .frame(height: 1)

                messageTranscript

                if let err = appState.chatErrorMessage {
                    errorBanner(err)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 8)
                }

                composerDock
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(EngramTheme.canvasBackground(colorScheme))

            if appState.showRecallInspector {
                Rectangle()
                    .fill(EngramTheme.subtleBorder(colorScheme))
                    .frame(width: 1)
                RecallInspectorView()
                    .frame(width: 316)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .sheet(isPresented: $showQuickRememberSheet) {
            quickRememberModal
        }
    }

    // MARK: - Top Context Bar

    private var topContextBar: some View {
        HStack(spacing: 10) {
            // Provider Switcher Pill
            Menu {
                ForEach(appState.providers) { provider in
                    let state = appState.probeResults[provider.id]?.authState ?? .checking
                    Button {
                        appState.setSessionProvider(providerID: provider.id)
                    } label: {
                        HStack {
                            Text("\(provider.name) · \(provider.model)")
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
                let active = appState.activeProvider
                let state = active.flatMap { appState.probeResults[$0.id]?.authState } ?? .checking
                let brandColor = active?.kind.brandColor ?? EngramTheme.brandSapphire

                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(brandColor.opacity(0.16))
                            .frame(width: 22, height: 22)
                        Image(systemName: active?.kind.iconSystemName ?? "cpu")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(brandColor)
                    }

                    VStack(alignment: .leading, spacing: 0.5) {
                        HStack(spacing: 5) {
                            Text(active?.name ?? "Select Provider")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.primary)
                            Circle()
                                .fill(state.themeColor)
                                .frame(width: 6.5, height: 6.5)
                        }
                        if let model = active?.model, !model.isEmpty {
                            Text(model)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5.5)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(EngramTheme.elevatedSurface(colorScheme))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(EngramTheme.subtleBorder(colorScheme), lineWidth: 1)
                )
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            // Workspace / Project Folder Pill
            Button {
                chooseWorkingDirectory()
            } label: {
                let dir = appState.currentSession?.workingDirectory ?? ""
                let hasDir = !dir.isEmpty
                HStack(spacing: 6) {
                    Image(systemName: hasDir ? "folder.fill" : "folder.badge.plus")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(hasDir ? EngramTheme.warmAmber : .secondary)
                    Text(hasDir ? URL(fileURLWithPath: dir).lastPathComponent : "Attach Workspace")
                        .font(.system(size: 12, weight: hasDir ? .semibold : .medium))
                        .foregroundStyle(hasDir ? .primary : .secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(EngramTheme.elevatedSurface(colorScheme))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            hasDir ? EngramTheme.warmAmber.opacity(0.32) : EngramTheme.subtleBorder(colorScheme),
                            lineWidth: 1
                        )
                )
            }
            .buttonStyle(.plain)
            .help(
                (appState.currentSession?.workingDirectory.isEmpty == false)
                    ? "Workspace: \(appState.currentSession?.workingDirectory ?? "") (click to change)"
                    : "Attach a project folder (sets working directory for local CLIs & tags logbook entries)"
            )

            Spacer(minLength: 8)

            // Memory Recall Toggle Pill
            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    appState.settings.recall.recallEnabled.toggle()
                    appState.persistState()
                }
            } label: {
                let enabled = appState.settings.recall.recallEnabled
                HStack(spacing: 5.5) {
                    Circle()
                        .fill(enabled ? EngramTheme.emerald : Color.secondary.opacity(0.45))
                        .frame(width: 6, height: 6)
                    Image(systemName: "brain")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(enabled ? "Memory On" : "Memory Off")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(enabled ? EngramTheme.brandSapphire : .secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(
                            enabled
                                ? EngramTheme.brandSapphire.opacity(colorScheme == .dark ? 0.20 : 0.12)
                                : EngramTheme.elevatedSurface(colorScheme)
                        )
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            enabled ? EngramTheme.brandSapphire.opacity(0.40) : EngramTheme.subtleBorder(colorScheme),
                            lineWidth: 1
                        )
                )
            }
            .buttonStyle(.plain)
            .help("Automatically inject relevant memories from your Markdown logbook before each prompt")

            // Quick Remember & Distill Actions (responsive: full labels when roomy, sleek icon buttons when narrow)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Button {
                        showQuickRememberSheet = true
                    } label: {
                        Label("Remember", systemImage: "pin.fill")
                    }
                    .buttonStyle(EngramSecondaryButtonStyle(compact: true))
                    .help("Pin a durable fact, rule, or decision into MEMORY.md")

                    Button {
                        Task { await appState.distillRecentLogbooks() }
                    } label: {
                        HStack(spacing: 5) {
                            if appState.isDistilling {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "sparkles")
                                    .foregroundStyle(EngramTheme.brandViolet)
                            }
                            Text(appState.isDistilling ? "Distilling…" : "Distill")
                        }
                    }
                    .buttonStyle(EngramSecondaryButtonStyle(compact: true))
                    .disabled(appState.isDistilling)
                    .help("Consolidate recent daily logbooks into clean semantic topic notes (topics/*.md)")
                }

                HStack(spacing: 4) {
                    EngramIconButton("pin.fill", activeColor: EngramTheme.warmAmber, help: "Pin a durable fact, rule, or decision into MEMORY.md") {
                        showQuickRememberSheet = true
                    }
                    if appState.isDistilling {
                        ProgressView().controlSize(.small).frame(width: 28, height: 28)
                    } else {
                        EngramIconButton("sparkles", activeColor: EngramTheme.brandViolet, help: "Distill recent daily logbooks into topic notes") {
                            Task { await appState.distillRecentLogbooks() }
                        }
                    }
                }
            }

            // Toggle Recall Inspector
            EngramIconButton(
                "sidebar.right",
                isActive: appState.showRecallInspector,
                activeColor: EngramTheme.brandSapphire,
                help: "Toggle Recall Inspector (⌘\\)"
            ) {
                withAnimation(.easeInOut(duration: 0.18)) {
                    appState.showRecallInspector.toggle()
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(EngramTheme.secondarySurface(colorScheme).opacity(0.85))
    }

    // MARK: - Message Stream

    private var messageTranscript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .center, spacing: 18) {
                    if let session = appState.currentSession, !session.messages.isEmpty {
                        ForEach(session.messages) { msg in
                            ChatMessageCard(
                                message: msg,
                                provider: appState.providers.first(where: { $0.id == msg.providerID }),
                                isStreaming: appState.isGenerating && msg.id == session.messages.last?.id,
                                liveActivityStatus: appState.liveActivityStatus,
                                liveActivityHistory: appState.liveActivityHistory,
                                generationStartedAt: appState.generationStartedAt,
                                onInspectRecall: {
                                    appState.inspectedMessageRecall = msg.recalledSummary
                                    withAnimation(.easeInOut(duration: 0.18)) {
                                        appState.showRecallInspector = true
                                    }
                                },
                                onOpenLogbook: { path in
                                    appState.selectedDocumentPath = path
                                    appState.selectedDestination = .vault
                                },
                                onOpenWikilink: { target in
                                    appState.openWikilink(target)
                                },
                                onCopied: {
                                    appState.flashStatus("Copied message to clipboard")
                                }
                            )
                            .frame(maxWidth: 840)
                            .id(msg.id)
                        }
                    } else {
                        emptyWelcomeView
                            .frame(maxWidth: 780)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: appState.currentSession?.messages.last?.content) { _, _ in
                if let lastID = appState.currentSession?.messages.last?.id {
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
            .onChange(of: appState.currentSession?.messages.count) { _, _ in
                if let lastID = appState.currentSession?.messages.last?.id {
                    withAnimation(.easeOut(duration: 0.18)) {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
        }
    }

    // MARK: - Editorial Empty Welcome Hero

    private var emptyWelcomeView: some View {
        let readyProviders = appState.probeResults.values.filter { $0.authState == .ready }.count

        return VStack(spacing: 26) {
            // Hero Emblem + Display Copy
            VStack(spacing: 14) {
                EngramBrandMark(size: 58, showGlow: true)
                    .padding(.top, 18)

                VStack(spacing: 7) {
                    Text("One Persistent Brain. Every AI Provider.")
                        .font(.system(size: 25, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)

                    Text("Every conversation distills into your plain-text Markdown vault. Switch seamlessly between Ollama, Antigravity, Gemini, Claude, and OpenAI — they all share your memory.")
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                        .frame(maxWidth: 580)
                }

                // Live Vault Pulse Strip
                HStack(spacing: 8) {
                    EngramPill(
                        "\(appState.vaultStats.totalDocuments) Markdown notes",
                        icon: "book.pages.fill",
                        tint: EngramTheme.emerald
                    )
                    EngramPill(
                        "\(appState.vaultStats.totalChunksIndexed) indexed engrams",
                        icon: "brain.head.profile",
                        tint: EngramTheme.brandSapphire
                    )
                    EngramPill(
                        "\(readyProviders) provider\(readyProviders == 1 ? "" : "s") ready",
                        dotColor: readyProviders > 0 ? EngramTheme.emerald : EngramTheme.warmAmber,
                        tint: readyProviders > 0 ? EngramTheme.synapticCyan : EngramTheme.warmAmber
                    )
                }
                .padding(.top, 2)
            }

            // Interactive Capability Showcase Cards (adaptive grid for narrow & wide windows)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 205), spacing: 12)], spacing: 12) {
                WelcomeFeatureCard(
                    icon: "sparkle.magnifyingglass",
                    accent: EngramTheme.brandSapphire,
                    title: "Cue-Triggered Recall",
                    detail: "BM25 search + exponential temporal decay + [[wikilink]] spread activation.",
                    actionLabel: "Tune Engine"
                ) {
                    appState.selectedDestination = .settings
                }

                WelcomeFeatureCard(
                    icon: "book.closed.fill",
                    accent: EngramTheme.emerald,
                    title: "Plain-Text Vault",
                    detail: "Open MEMORY.md, daily logbooks, and semantic topics in Obsidian or here.",
                    actionLabel: "Open Vault"
                ) {
                    appState.selectedDestination = .vault
                }

                WelcomeFeatureCard(
                    icon: "tray.and.arrow.down.fill",
                    accent: EngramTheme.brandViolet,
                    title: "Import Past History",
                    detail: "Auto-discover & redact local chats from Claude, Gemini, Copilot & Ollama.",
                    actionLabel: "Discover Now"
                ) {
                    appState.selectedDestination = .importHistory
                }
            }

            // Starter Prompts & Commands Grid
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("QUICK STARTS & SLASH COMMANDS")
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.tertiary)
                    Spacer()
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 10)], spacing: 10) {
                    StarterPromptTile(
                        icon: "pin.fill",
                        accent: EngramTheme.warmAmber,
                        label: "Pin a standing rule",
                        prompt: "/remember Prefer idiomatic SwiftUI with clean, modular views and zero external dependencies"
                    ) { text in
                        composerText = text
                        isComposerFocused = true
                    }

                    StarterPromptTile(
                        icon: "magnifyingglass",
                        accent: EngramTheme.brandSapphire,
                        label: "Test memory recall",
                        prompt: "/recall recent architectural decisions and project notes"
                    ) { text in
                        composerText = text
                        isComposerFocused = true
                    }

                    StarterPromptTile(
                        icon: "sparkles",
                        accent: EngramTheme.brandViolet,
                        label: "Consolidate logbooks",
                        prompt: "/distill"
                    ) { text in
                        composerText = text
                        isComposerFocused = true
                    }

                    StarterPromptTile(
                        icon: "arrow.triangle.branch",
                        accent: EngramTheme.emerald,
                        label: "Resume with full context",
                        prompt: "Summarize what I worked on most recently from my memory vault and suggest next steps."
                    ) { text in
                        composerText = text
                        isComposerFocused = true
                    }
                }
            }
        }
        .padding(.vertical, 10)
    }

    // MARK: - Error Banner

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(EngramTheme.warmAmber.opacity(0.18))
                    .frame(width: 26, height: 26)
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(EngramTheme.warmAmber)
            }
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
                .lineLimit(3)
            Spacer()
            Button("Configure Providers") {
                appState.selectedDestination = .providers
            }
            .buttonStyle(EngramSecondaryButtonStyle(compact: true))
            Button {
                appState.chatErrorMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .padding(4)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(EngramTheme.warmAmber.opacity(colorScheme == .dark ? 0.14 : 0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(EngramTheme.warmAmber.opacity(0.35), lineWidth: 1)
        )
        .frame(maxWidth: 840)
    }

    // MARK: - Floating Composer Dock

    private var composerDock: some View {
        let trimmedEmpty = composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(spacing: 0) {
            VStack(spacing: 8) {
                // Input TextEditor
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $composerText)
                        .font(.system(size: 13.5))
                        .scrollContentBackground(.hidden)
                        .focused($isComposerFocused)
                        .frame(minHeight: 42, maxHeight: 136)
                        .padding(.horizontal, 4)
                        .padding(.top, 2)

                    if composerText.isEmpty {
                        Text("Ask \(appState.activeProvider?.name ?? "any AI provider")… or type /remember, /recall, /distill")
                            .font(.system(size: 13.5))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 9)
                            .padding(.top, 3)
                            .allowsHitTesting(false)
                    }
                }

                // Bottom Composer Toolbar
                HStack(spacing: 8) {
                    // Quick Slash Pills
                    HStack(spacing: 5) {
                        composerSlashChip("/remember", icon: "pin") {
                            composerText = "/remember "
                            isComposerFocused = true
                        }
                        composerSlashChip("/recall", icon: "magnifyingglass") {
                            composerText = "/recall "
                            isComposerFocused = true
                        }
                        composerSlashChip("/distill", icon: "sparkles") {
                            appState.sendMessage("/distill")
                        }
                    }

                    Spacer(minLength: 6)

                    // Compact Status Indicators
                    HStack(spacing: 8) {
                        if let tag = appState.currentSession?.projectTag, !tag.isEmpty {
                            EngramPill("#\(tag)", tint: EngramTheme.brandSapphire, fontSize: 10)
                        }

                        Label(
                            appState.settings.recall.autoRecordLogbook ? "Logging" : "Paused",
                            systemImage: appState.settings.recall.autoRecordLogbook ? "book.pages.fill" : "pause.circle"
                        )
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(appState.settings.recall.autoRecordLogbook ? EngramTheme.emerald : .secondary)
                        .help("Vault path: \(appState.settings.vaultPath)")

                        Label(
                            "Shield",
                            systemImage: appState.settings.redaction.enabled ? "lock.shield.fill" : "lock.slash"
                        )
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(appState.settings.redaction.enabled ? EngramTheme.synapticCyan : .secondary)
                        .help(appState.settings.redaction.enabled ? "Automatic secret & PII redaction ON" : "Redaction OFF")
                    }

                    // Send / Stop Action Button
                    if appState.isGenerating {
                        Button {
                            appState.stopGeneration()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "stop.fill")
                                    .font(.system(size: 10, weight: .bold))
                                Text("Stop")
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(EngramTheme.coralRed, in: Capsule())
                            .shadow(color: EngramTheme.coralRed.opacity(0.35), radius: 6, y: 2)
                        }
                        .buttonStyle(.plain)
                        .help("Stop generating")
                    } else {
                        Button {
                            sendCurrentPrompt()
                        } label: {
                            HStack(spacing: 5) {
                                Text("Send")
                                    .font(.system(size: 11.5, weight: .semibold))
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 11, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(
                                        trimmedEmpty
                                            ? LinearGradient(colors: [Color.secondary.opacity(0.38)], startPoint: .leading, endPoint: .trailing)
                                            : EngramTheme.horizontalBrandGradient
                                    )
                            )
                            .shadow(color: trimmedEmpty ? .clear : EngramTheme.brandIndigo.opacity(0.34), radius: 6, y: 2)
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(trimmedEmpty)
                        .help("Send prompt (⌘⏎)")
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 10)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(EngramTheme.elevatedSurface(colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        isComposerFocused
                            ? EngramTheme.brandSapphire.opacity(0.60)
                            : EngramTheme.strongBorder(colorScheme),
                        lineWidth: isComposerFocused ? 1.5 : 1
                    )
            )
            .shadow(
                color: isComposerFocused
                    ? EngramTheme.brandSapphire.opacity(colorScheme == .dark ? 0.22 : 0.14)
                    : EngramTheme.cardShadow(colorScheme),
                radius: isComposerFocused ? 14 : 10,
                y: 4
            )
            .frame(maxWidth: 840)
            .animation(.easeOut(duration: 0.16), value: isComposerFocused)

            HStack(spacing: 6) {
                Text("⌘⏎ to send")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.tertiary)
                Text("·")
                    .foregroundStyle(.quaternary)
                Text("Markdown Vault: \(URL(fileURLWithPath: appState.settings.vaultPath).lastPathComponent)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
            .padding(.top, 6)
        }
        .padding(.horizontal, 22)
        .padding(.top, 4)
        .padding(.bottom, 14)
    }

    private func composerSlashChip(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7.5)
            .padding(.vertical, 4)
            .background(EngramTheme.recessedSurface(colorScheme), in: Capsule())
            .overlay(Capsule().strokeBorder(EngramTheme.subtleBorder(colorScheme), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Quick Remember Modal

    private var quickRememberModal: some View {
        let selectableKinds: [MemoryItemKind] = [.rule, .decision, .preference, .fact, .fix]

        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(EngramTheme.warmAmber.opacity(0.16))
                        .frame(width: 40, height: 40)
                    Image(systemName: "pin.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(EngramTheme.warmAmber)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Pin Durable Engram to MEMORY.md")
                        .font(.system(size: 15.5, weight: .bold))
                    Text("Pinned memories never decay and are shared across every AI provider.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            // Kind Selector Pills
            VStack(alignment: .leading, spacing: 6) {
                Text("ENGRAM TYPE")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(.tertiary)
                HStack(spacing: 6) {
                    ForEach(selectableKinds, id: \.self) { kind in
                        EngramFilterPill(
                            title: kind.rawValue,
                            icon: kind.themeIcon,
                            accent: kind.themeColor,
                            isSelected: quickRememberKind == kind
                        ) {
                            quickRememberKind = kind
                        }
                    }
                }
            }

            TextEditor(text: $quickRememberText)
                .font(.system(size: 13.5))
                .scrollContentBackground(.hidden)
                .frame(height: 110)
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(EngramTheme.recessedSurface(colorScheme))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(EngramTheme.strongBorder(colorScheme), lineWidth: 1)
                )

            HStack {
                Spacer()
                Button("Cancel") {
                    showQuickRememberSheet = false
                }
                .buttonStyle(EngramSecondaryButtonStyle())

                Button {
                    appState.rememberCoreFact(quickRememberText, kind: quickRememberKind)
                    quickRememberText = ""
                    showQuickRememberSheet = false
                } label: {
                    Label("Pin to Core Memory", systemImage: "pin.fill")
                }
                .buttonStyle(EngramPrimaryButtonStyle())
                .disabled(quickRememberText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 500)
        .background(EngramTheme.canvasBackground(colorScheme))
    }

    // MARK: - Actions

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
}

// MARK: - Chat Message Card

private struct ChatMessageCard: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    @State private var copiedRecently = false

    let message: ChatMessage
    let provider: AIProviderConfig?
    let isStreaming: Bool
    let liveActivityStatus: String
    let liveActivityHistory: [String]
    let generationStartedAt: Date?
    let onInspectRecall: () -> Void
    let onOpenLogbook: (String) -> Void
    let onOpenWikilink: (String) -> Void
    let onCopied: () -> Void

    var body: some View {
        let isUser = message.role == .user
        if isUser {
            userMessageView
        } else {
            assistantMessageView
        }
    }

    private var userMessageView: some View {
        HStack {
            Spacer(minLength: 90)
            VStack(alignment: .trailing, spacing: 5) {
                HStack(spacing: 8) {
                    if isHovered {
                        Button {
                            copyMessage()
                        } label: {
                            Image(systemName: copiedRecently ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(copiedRecently ? EngramTheme.emerald : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Copy prompt")
                    }
                    Text(message.timestamp, style: .time)
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.tertiary)
                    Text("You")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }

                Text(message.content)
                    .font(.system(size: 13.5))
                    .lineSpacing(3)
                    .foregroundStyle(.white)
                    .textSelection(.enabled)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.19, green: 0.41, blue: 0.92),
                                        Color(red: 0.36, green: 0.27, blue: 0.88)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75)
                    )
                    .shadow(color: EngramTheme.brandIndigo.opacity(0.24), radius: 8, y: 3)
            }
            .onHover { isHovered = $0 }
        }
    }

    private var assistantMessageView: some View {
        let accent = provider?.kind.brandColor ?? EngramTheme.brandSapphire

        return VStack(alignment: .leading, spacing: 10) {
            // Assistant Header
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(accent.opacity(0.16))
                        .frame(width: 26, height: 26)
                    Image(systemName: provider?.kind.iconSystemName ?? "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accent)
                }

                Text(message.providerName ?? "Assistant")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)

                if let model = message.modelName, !model.isEmpty {
                    Text(model)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(EngramTheme.recessedSurface(colorScheme), in: Capsule())
                        .overlay(Capsule().strokeBorder(EngramTheme.subtleBorder(colorScheme), lineWidth: 0.75))
                }

                Text(message.timestamp, style: .time)
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.tertiary)

                Spacer()

                if !message.content.isEmpty {
                    Button {
                        copyMessage()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: copiedRecently ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10.5, weight: .semibold))
                            if copiedRecently {
                                Text("Copied")
                                    .font(.system(size: 10.5, weight: .medium))
                            }
                        }
                        .foregroundStyle(copiedRecently ? EngramTheme.emerald : .secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(
                            (copiedRecently ? EngramTheme.emerald.opacity(0.14) : (isHovered ? EngramTheme.hoverFill(colorScheme) : Color.clear)),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .opacity(isHovered || copiedRecently ? 1 : 0.45)
                    .help("Copy response")
                }
            }

            // Content or Live Synaptic Progress
            if message.content.isEmpty && isStreaming {
                liveProgressCard
            } else {
                if isStreaming && !liveActivityStatus.isEmpty {
                    HStack(spacing: 8) {
                        EngramPulsingDot(color: EngramTheme.synapticCyan, size: 6.5)
                        Text(liveActivityStatus)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        elapsedTimerBadge
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(EngramTheme.brandSapphire.opacity(0.09), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                EngramMarkdownView(message.content, baseFontSize: 13.5, onWikilinkTap: onOpenWikilink)
            }

            // Memory Provenance Footer
            if !message.recalledSummary.isEmpty || message.loggedToPath != nil || message.redactedItemCount > 0 {
                Rectangle()
                    .fill(EngramTheme.subtleBorder(colorScheme))
                    .frame(height: 1)
                    .padding(.top, 2)

                HStack(spacing: 7) {
                    if !message.recalledSummary.isEmpty {
                        Button(action: onInspectRecall) {
                            EngramPill(
                                "Recalled \(message.recalledSummary.count) engram\(message.recalledSummary.count == 1 ? "" : "s")",
                                icon: "brain",
                                tint: EngramTheme.brandSapphire,
                                fontSize: 10.5
                            )
                        }
                        .buttonStyle(.plain)
                        .help("Inspect recalled memories in sidebar")
                    }

                    if let logPath = message.loggedToPath {
                        Button {
                            onOpenLogbook(logPath)
                        } label: {
                            EngramPill(
                                "Logged → \(logPath)",
                                icon: "book.pages.fill",
                                tint: EngramTheme.emerald,
                                fontSize: 10.5
                            )
                        }
                        .buttonStyle(.plain)
                        .help("Open daily logbook entry in Vault")
                    }

                    if message.redactedItemCount > 0 {
                        EngramPill(
                            "Redacted \(message.redactedItemCount)",
                            icon: "lock.shield.fill",
                            tint: EngramTheme.synapticCyan,
                            fontSize: 10.5
                        )
                        .help("Redacted before saving to memory: \(message.redactionSummary ?? "sensitive info")")
                    }

                    Spacer()
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(EngramTheme.elevatedSurface(colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(
                    isStreaming
                        ? EngramTheme.brandSapphire.opacity(0.38)
                        : EngramTheme.subtleBorder(colorScheme),
                    lineWidth: 1
                )
        )
        .shadow(color: EngramTheme.cardShadow(colorScheme), radius: 8, y: 3)
        .onHover { isHovered = $0 }
    }

    private var liveProgressCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                EngramPulsingDot(color: EngramTheme.synapticCyan, size: 7)
                Text(liveActivityStatus.isEmpty ? "Recalling Markdown vault & thinking…" : liveActivityStatus)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Spacer()
                elapsedTimerBadge
            }

            if !liveActivityHistory.isEmpty {
                VStack(alignment: .leading, spacing: 3.5) {
                    ForEach(Array(liveActivityHistory.suffix(5).enumerated()), id: \.offset) { idx, line in
                        HStack(spacing: 6) {
                            Image(systemName: idx == min(4, liveActivityHistory.count - 1) ? "chevron.right" : "checkmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(idx == min(4, liveActivityHistory.count - 1) ? EngramTheme.synapticCyan : EngramTheme.emerald)
                                .frame(width: 11)
                            Text(line)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(EngramTheme.codeSurface(colorScheme))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(EngramTheme.subtleBorder(colorScheme), lineWidth: 1)
                )
            }
        }
    }

    private var elapsedTimerBadge: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = Int(max(0, context.date.timeIntervalSince(generationStartedAt ?? context.date)))
            let mins = elapsed / 60
            let secs = elapsed % 60
            Text(String(format: "%02d:%02d", mins, secs))
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(EngramTheme.brandSapphire)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(EngramTheme.brandSapphire.opacity(0.13), in: Capsule())
        }
    }

    private func copyMessage() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(message.content, forType: .string)
        onCopied()
        withAnimation(.easeOut(duration: 0.14)) {
            copiedRecently = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            withAnimation(.easeOut(duration: 0.2)) {
                copiedRecently = false
            }
        }
    }
}

// MARK: - Welcome Subcomponents

private struct WelcomeFeatureCard: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    let icon: String
    let accent: Color
    let title: String
    let detail: String
    let actionLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(accent.opacity(0.15))
                            .frame(width: 34, height: 34)
                        Image(systemName: icon)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(accent)
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isHovered ? accent : Color.secondary.opacity(0.45))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 2)

                Text(actionLabel)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accent)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 142, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(EngramTheme.elevatedSurface(colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isHovered ? accent.opacity(0.45) : EngramTheme.subtleBorder(colorScheme),
                        lineWidth: 1
                    )
            )
            .shadow(
                color: isHovered ? accent.opacity(colorScheme == .dark ? 0.16 : 0.10) : EngramTheme.cardShadow(colorScheme),
                radius: isHovered ? 12 : 6,
                y: isHovered ? 4 : 2
            )
            .offset(y: isHovered ? -1.5 : 0)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.16), value: isHovered)
    }
}

private struct StarterPromptTile: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    let icon: String
    let accent: Color
    let label: String
    let prompt: String
    let onTap: (String) -> Void

    var body: some View {
        Button {
            onTap(prompt)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(accent.opacity(0.14))
                        .frame(width: 26, height: 26)
                    Image(systemName: icon)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(accent)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(label)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(prompt)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(
                        isHovered
                            ? EngramTheme.elevatedSurface(colorScheme)
                            : EngramTheme.secondarySurface(colorScheme)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isHovered ? accent.opacity(0.42) : EngramTheme.subtleBorder(colorScheme),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}
