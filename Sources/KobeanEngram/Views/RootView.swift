import KobeanEngramCore
import SwiftUI

public struct RootView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    @State private var sessionSearch: String = ""
    @State private var showSessionSearch: Bool = false

    public init() {}

    public var body: some View {
        NavigationSplitView {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 244, ideal: 268, max: 320)
        } detail: {
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    if case .available(let release, let version, _) = appState.updateState {
                        updateAvailableBanner(release: release, version: version)
                    }

                    Group {
                        switch appState.selectedDestination {
                        case .chat:
                            ChatWorkspaceView()
                        case .vault:
                            VaultExplorerView()
                        case .importHistory:
                            ImportMigrationView()
                        case .providers:
                            ProvidersView()
                        case .settings:
                            SettingsView()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(EngramTheme.canvasBackground(colorScheme))

                if let banner = appState.statusBannerMessage {
                    floatingStatusToast(banner)
                        .padding(.bottom, 18)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .zIndex(50)
                }
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.84), value: appState.statusBannerMessage)
        }
        .tint(EngramTheme.brandSapphire)
        .sheet(isPresented: $appState.showUpdateSheet) {
            UpdateSheetView()
                .environmentObject(appState)
        }
    }

    // MARK: - Sidebar

    private var sidebarContent: some View {
        VStack(spacing: 0) {
            // Brand Header
            HStack(spacing: 11) {
                EngramBrandMark(size: 36, showGlow: true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("KobeanEngram")
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                    HStack(spacing: 4) {
                        Circle()
                            .fill(EngramTheme.emerald)
                            .frame(width: 5.5, height: 5.5)
                        Text("\(appState.vaultStats.totalDocuments) notes · \(appState.vaultStats.totalChunksIndexed) engrams")
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 12)

            // Primary New Session CTA
            Button {
                appState.createNewSession()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                    Text("New AI Session")
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Text("⌘N")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(EngramPrimaryButtonStyle())
            .padding(.horizontal, 12)
            .padding(.bottom, 14)

            // Scrollable Navigation + Sessions
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Workspace Destinations
                    VStack(alignment: .leading, spacing: 3) {
                        sidebarSectionLabel("WORKSPACE")
                            .padding(.horizontal, 14)
                            .padding(.bottom, 2)

                        ForEach(SidebarDestination.allCases) { dest in
                            SidebarNavRow(
                                destination: dest,
                                isSelected: appState.selectedDestination == dest,
                                badge: badgeForDestination(dest),
                                accentColor: accentForDestination(dest)
                            ) {
                                withAnimation(.easeOut(duration: 0.14)) {
                                    appState.selectedDestination = dest
                                }
                            }
                        }
                    }

                    // Sessions Section
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            sidebarSectionLabel("RECENT SESSIONS")
                            Spacer()
                            if appState.sessions.count > 3 || showSessionSearch {
                                Button {
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        showSessionSearch.toggle()
                                        if !showSessionSearch { sessionSearch = "" }
                                    }
                                } label: {
                                    Image(systemName: "magnifyingglass")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(showSessionSearch ? EngramTheme.brandSapphire : .secondary)
                                }
                                .buttonStyle(.plain)
                                .help("Filter sessions")
                            }
                            Text("\(appState.sessions.count)")
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 2)

                        if showSessionSearch {
                            EngramSearchField("Filter sessions…", text: $sessionSearch)
                                .padding(.horizontal, 12)
                                .padding(.bottom, 4)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        if filteredSessions.isEmpty {
                            Text("No matching sessions")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                        } else {
                            ForEach(filteredSessions) { session in
                                let provider = appState.providers.first(where: { $0.id == session.activeProviderID })
                                SidebarSessionRow(
                                    session: session,
                                    provider: provider,
                                    isSelected: appState.selectedSessionID == session.id && appState.selectedDestination == .chat,
                                    onSelect: {
                                        appState.selectedSessionID = session.id
                                        appState.selectedDestination = .chat
                                    },
                                    onDelete: {
                                        appState.deleteSession(id: session.id)
                                    }
                                )
                            }
                        }
                    }
                }
                .padding(.bottom, 16)
            }

            Rectangle()
                .fill(EngramTheme.subtleBorder(colorScheme))
                .frame(height: 1)

            // Footer Bar
            sidebarFooter
        }
        .background(EngramTheme.sidebarBackground(colorScheme))
    }

    private var sidebarFooter: some View {
        let hasUpdate: Bool = {
            if case .available = appState.updateState { return true }
            return false
        }()

        return HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(appState.settings.redaction.enabled ? EngramTheme.emerald : .secondary)
                Text("v\(AppSettings.currentAppVersion())")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .help(appState.settings.redaction.enabled ? "Auto-redaction shield active" : "Auto-redaction disabled")

            Spacer()

            Button {
                appState.showUpdateSheet = true
                Task { await appState.checkForUpdates(userInitiated: true) }
            } label: {
                HStack(spacing: 5) {
                    if hasUpdate {
                        Circle()
                            .fill(EngramTheme.synapticCyan)
                            .frame(width: 6, height: 6)
                    }
                    Image(systemName: hasUpdate ? "sparkles" : "arrow.down.circle")
                        .font(.system(size: 11, weight: .semibold))
                    Text(hasUpdate ? "Update" : "Updates")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(hasUpdate ? EngramTheme.brandSapphire : .secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    hasUpdate ? EngramTheme.brandSapphire.opacity(0.14) : Color.clear,
                    in: Capsule()
                )
            }
            .buttonStyle(.plain)
            .help("Check for Updates (⇧⌘U)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // MARK: - Banners & Floating Toast

    private func updateAvailableBanner(release: GitHubRelease, version: SemanticVersion) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
            Text("KobeanEngram v\(version.description) is ready on GitHub Releases")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)
            Spacer()
            Button {
                appState.showUpdateSheet = true
            } label: {
                Text("Download & Update")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(Color.white.opacity(0.22), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.32), lineWidth: 0.75))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(EngramTheme.horizontalBrandGradient)
    }

    private func floatingStatusToast(_ message: String) -> some View {
        HStack(spacing: 9) {
            ZStack {
                Circle()
                    .fill(EngramTheme.emerald.opacity(0.18))
                    .frame(width: 22, height: 22)
                Image(systemName: "checkmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(EngramTheme.emerald)
            }

            Text(message)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(2)

            Button {
                appState.statusBannerMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .padding(4)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 10)
        .padding(.trailing, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(EngramTheme.strongBorder(colorScheme), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.14), radius: 14, y: 6)
        .frame(maxWidth: 540)
    }

    // MARK: - Helpers

    private var filteredSessions: [ChatSession] {
        let q = sessionSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return appState.sessions }
        return appState.sessions.filter {
            $0.title.lowercased().contains(q)
                || $0.projectTag.lowercased().contains(q)
        }
    }

    private func sidebarSectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(.tertiary)
    }

    private func accentForDestination(_ dest: SidebarDestination) -> Color {
        switch dest {
        case .chat:          return EngramTheme.brandSapphire
        case .vault:         return EngramTheme.emerald
        case .importHistory: return EngramTheme.brandViolet
        case .providers:     return EngramTheme.synapticCyan
        case .settings:      return EngramTheme.warmAmber
        }
    }

    private func badgeForDestination(_ dest: SidebarDestination) -> (text: String, tint: Color)? {
        switch dest {
        case .providers:
            let readyCount = appState.probeResults.values.filter { $0.authState == .ready }.count
            return readyCount > 0 ? ("\(readyCount)", EngramTheme.emerald) : nil
        case .vault:
            let count = appState.vaultStats.logbookCount + appState.vaultStats.topicCount
            return count > 0 ? ("\(count)", .secondary) : nil
        case .importHistory:
            let newCount = appState.discoveredArtifacts.filter { appState.importedReceipts[$0.id] == nil }.count
            return newCount > 0 ? ("\(newCount)", EngramTheme.brandViolet) : nil
        default:
            return nil
        }
    }
}

// MARK: - Sidebar Navigation Row

private struct SidebarNavRow: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    let destination: SidebarDestination
    let isSelected: Bool
    let badge: (text: String, tint: Color)?
    let accentColor: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isSelected ? accentColor.opacity(0.18) : (isHovered ? EngramTheme.hoverFill(colorScheme) : Color.clear))
                        .frame(width: 26, height: 26)
                    Image(systemName: destination.systemImage)
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? accentColor : .secondary)
                }

                Text(destination.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.84))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let badge {
                    Text(badge.text)
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(badge.tint)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(badge.tint.opacity(0.14), in: Capsule())
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        isSelected
                            ? EngramTheme.elevatedSurface(colorScheme)
                            : (isHovered ? EngramTheme.hoverFill(colorScheme) : Color.clear)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(
                        isSelected ? accentColor.opacity(0.28) : Color.clear,
                        lineWidth: 1
                    )
            )
            .overlay(alignment: .leading) {
                if isSelected {
                    Capsule()
                        .fill(accentColor)
                        .frame(width: 3, height: 16)
                        .padding(.leading, 1)
                }
            }
            .shadow(color: isSelected ? EngramTheme.cardShadow(colorScheme) : .clear, radius: 4, y: 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}

// MARK: - Sidebar Session Row

private struct SidebarSessionRow: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    let session: ChatSession
    let provider: AIProviderConfig?
    let isSelected: Bool
    let onSelect: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onSelect) {
                VStack(alignment: .leading, spacing: 3.5) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(provider?.kind.brandColor ?? EngramTheme.brandSapphire)
                            .frame(width: 6.5, height: 6.5)
                        Text(session.title)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.86))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                    }

                    HStack(spacing: 5) {
                        if let provider {
                            let modelText = session.activeModelOverride ?? provider.model
                            Text("\(provider.kind.shortBadge)\(modelText.isEmpty || modelText == "default" ? "" : " · \(modelText)")")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if !session.projectTag.isEmpty {
                            Text("#\(session.projectTag)")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(EngramTheme.brandSapphire)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if !isHovered {
                            Text(EngramFormatters.shortRelative(session.updatedAt))
                                .font(.system(size: 9.5).monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.leading, 12.5)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isHovered {
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .padding(4)
                        .background(EngramTheme.hoverFill(colorScheme), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Delete Session")
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6.5)
        .background(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .fill(
                    isSelected
                        ? EngramTheme.selectionFill(colorScheme)
                        : (isHovered ? EngramTheme.hoverFill(colorScheme) : Color.clear)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .strokeBorder(
                    isSelected ? EngramTheme.brandSapphire.opacity(0.28) : Color.clear,
                    lineWidth: 1
                )
        )
        .padding(.horizontal, 10)
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("Delete Session", role: .destructive, action: onDelete)
        }
        .animation(.easeOut(duration: 0.12), value: isHovered)
    }
}
