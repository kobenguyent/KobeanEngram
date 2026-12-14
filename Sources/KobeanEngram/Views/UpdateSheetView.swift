import AppKit
import KobeanEngramCore
import SwiftUI

public struct UpdateSheetView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.app.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("KobeanEngram Software Update")
                        .font(.title3.bold())
                    Text("Current version: v\(AppSettings.currentAppVersion()) · Repo: \(appState.settings.githubRepository)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Divider()

            contentForState

            Divider()

            HStack {
                Button("Check Again") {
                    Task { await appState.checkForUpdates(userInitiated: true) }
                }
                .disabled(isBusy)

                Spacer()

                Button("Close") {
                    dismiss()
                }
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private var isBusy: Bool {
        switch appState.updateState {
        case .checking, .downloading: return true
        default: return false
        }
    }

    @ViewBuilder
    private var contentForState: some View {
        switch appState.updateState {
        case .idle, .checking:
            HStack(spacing: 10) {
                ProgressView()
                Text("Checking GitHub Releases for \(appState.settings.githubRepository)…")
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 16)

        case .upToDate(let version):
            HStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.title2)
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("You're up to date!")
                        .font(.headline)
                    Text("KobeanEngram v\(version) is the latest published release.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 12)

        case .noReleases:
            VStack(alignment: .leading, spacing: 6) {
                Text("No GitHub Releases Found Yet")
                    .font(.headline)
                Text("Push to `main` or run `make release` to trigger the automatic GitHub Release workflow and publish downloadable macOS artifacts.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 10)

        case .available(let release, let version, let asset):
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("New Release Available: v\(version.description)")
                        .font(.headline)
                    Spacer()
                    if let asset {
                        Text("\(asset.name) (\(ByteCountFormatter.string(fromByteCount: Int64(asset.size), countStyle: .file)))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if let body = release.body, !body.isEmpty {
                    ScrollView {
                        Text(LocalizedStringKey(body))
                            .font(.callout)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 180)
                    .padding(10)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                }

                HStack(spacing: 10) {
                    Button("Download Update") {
                        Task { await appState.downloadUpdate(release: release, asset: asset) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(asset == nil)

                    Button("View on GitHub") {
                        NSWorkspace.shared.open(release.htmlURL)
                    }
                    .buttonStyle(.bordered)
                }
            }

        case .downloading(let release, let progress):
            VStack(alignment: .leading, spacing: 8) {
                Text("Downloading \(release.tagName)…")
                    .font(.headline)
                ProgressView(value: progress)
                Text("\(Int(progress * 100))% complete — verifying SHA-256 checksum on completion")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 10)

        case .readyToInstall(let downloaded):
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.title2)
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Ready to Install \(downloaded.release.tagName)")
                            .font(.headline)
                        Text(downloaded.checksumVerified
                             ? "SHA-256 verified: \(downloaded.sha256Hex.prefix(16))…"
                             : "Downloaded: \(downloaded.asset.name)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Text("Clicking below will close the current KobeanEngram app, replace the installed bundle with the new version, strip Gatekeeper quarantine flags, and relaunch automatically.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                Button {
                    appState.installDownloadedUpdateAndQuit(downloaded)
                } label: {
                    Label("Close App & Install Update Now", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                }
                .buttonStyle(.borderedProminent)
            }

        case .failed(let message):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("Update Check / Install Failed")
                        .font(.headline)
                }
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            .padding(.vertical, 8)
        }
    }
}
