import KobeanEngramCore
import SwiftUI

public struct RootView: View {
    @EnvironmentObject private var appState: AppState

    public init() {}

    public var body: some View {
        NavigationSplitView {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 220, ideal: 255, max: 320)
        } detail: {
            VStack(spacing: 0) {
                if case .available(let release, let version, _) = appState.updateState {
                    updateAvailableBanner(release: release, version: version)
                }

                if let banner = appState.statusBannerMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(banner)
                            .font(.callout)
                        Spacer()
                        Button {
                            appState.statusBannerMessage = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.accentColor.opacity(0.10))
                    Divider()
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
        }
        .sheet(isPresented: $appState.showUpdateSheet) {
            UpdateSheetView()
                .environmentObject(appState)
        }
    }

    private var sidebarContent: some View {
        VStack(spacing: 0) {
            // Brand Header
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.24, green: 0.48, blue: 0.96), Color(red: 0.48, green: 0.28, blue: 0.92)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 32, height: 32)
                    Image(systemName: "brain.filled.head.profile")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("KobeanEngram")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                    Text("\(appState.vaultStats.totalDocuments) notes · \(appState.vaultStats.totalChunksIndexed) engrams")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 10)

            List {
                Section("Workspace") {
                    ForEach(SidebarDestination.allCases) { dest in
                        Button {
                            appState.selectedDestination = dest
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: dest.systemImage)
                                    .frame(width: 18)
                                    .foregroundStyle(appState.selectedDestination == dest ? Color.accentColor : .secondary)
                                Text(dest.title)
                                    .fontWeight(appState.selectedDestination == dest ? .semibold : .regular)
                                Spacer()
                                if dest == .providers {
                                    let readyCount = appState.probeResults.values.filter { $0.authState == .ready }.count
                                    if readyCount > 0 {
                                        Text("\(readyCount)")
                                            .font(.caption2.monospacedDigit())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.green.opacity(0.18), in: Capsule())
                                            .foregroundStyle(.green)
                                    }
                                } else if dest == .vault {
                                    Text("\(appState.vaultStats.logbookCount + appState.vaultStats.topicCount)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                } else if dest == .importHistory {
                                    let newCount = appState.discoveredArtifacts.filter { appState.importedReceipts[$0.id] == nil }.count
                                    if newCount > 0 {
                                        Text("\(newCount)")
                                            .font(.caption2.monospacedDigit())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.18), in: Capsule())
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                            }
                            .padding(.vertical, 3)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(
                            appState.selectedDestination == dest
                                ? Color.accentColor.opacity(0.14)
                                : Color.clear
                        )
                    }
                }

                Section {
                    ForEach(appState.sessions) { session in
                        HStack(spacing: 6) {
                            Button {
                                appState.selectedSessionID = session.id
                                appState.selectedDestination = .chat
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(session.title)
                                        .font(.callout)
                                        .lineLimit(1)
                                        .fontWeight(appState.selectedSessionID == session.id && appState.selectedDestination == .chat ? .semibold : .regular)
                                    HStack(spacing: 5) {
                                        if let p = appState.providers.first(where: { $0.id == session.activeProviderID }) {
                                            Text(p.kind.shortBadge)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        if !session.projectTag.isEmpty {
                                            Text("#\(session.projectTag)")
                                                .font(.caption2)
                                                .foregroundStyle(Color.accentColor)
                                        }
                                        Spacer()
                                        Text("\(session.messages.count)")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .contextMenu {
                            Button("Delete Session", role: .destructive) {
                                appState.deleteSession(id: session.id)
                            }
                        }
                        .listRowBackground(
                            appState.selectedSessionID == session.id && appState.selectedDestination == .chat
                                ? Color.accentColor.opacity(0.12)
                                : Color.clear
                        )
                    }
                } header: {
                    HStack {
                        Text("Sessions")
                        Spacer()
                        Button {
                            appState.createNewSession()
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                        .help("New AI Session (⌘N)")
                    }
                }
            }
            .listStyle(.sidebar)

            Divider()

            // Footer Version + Check Updates button
            HStack(spacing: 8) {
                Text("v\(AppSettings.currentAppVersion())")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    appState.showUpdateSheet = true
                    Task { await appState.checkForUpdates(userInitiated: true) }
                } label: {
                    Label("Updates", systemImage: "arrow.down.circle")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
        }
    }

    private func updateAvailableBanner(release: GitHubRelease, version: SemanticVersion) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundStyle(.white)
            Text("KobeanEngram v\(version.description) is available on GitHub Releases!")
                .font(.callout.weight(.medium))
                .foregroundStyle(.white)
            Spacer()
            Button("Download & Update") {
                appState.showUpdateSheet = true
            }
            .buttonStyle(.borderedProminent)
            .tint(.white.opacity(0.24))
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            LinearGradient(
                colors: [Color(red: 0.20, green: 0.44, blue: 0.90), Color(red: 0.44, green: 0.25, blue: 0.86)],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
    }
}
