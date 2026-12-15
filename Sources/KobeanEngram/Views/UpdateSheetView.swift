import AppKit
import KobeanEngramCore
import SwiftUI

public struct UpdateSheetView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Branded Update Header
            HStack(spacing: 14) {
                EngramBrandMark(size: 46, showGlow: true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("KobeanEngram Software Update")
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                    HStack(spacing: 6) {
                        EngramPill("v\(AppSettings.currentAppVersion())", tint: EngramTheme.brandSapphire, fontSize: 10)
                        Text(appState.settings.githubRepository)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }

            Rectangle()
                .fill(EngramTheme.subtleBorder(colorScheme))
                .frame(height: 1)

            contentForState

            Rectangle()
                .fill(EngramTheme.subtleBorder(colorScheme))
                .frame(height: 1)

            HStack {
                Button {
                    Task { await appState.checkForUpdates(userInitiated: true) }
                } label: {
                    Label("Check Again", systemImage: "arrow.clockwise")
                }
                .buttonStyle(EngramSecondaryButtonStyle())
                .disabled(isBusy)

                Spacer()

                Button("Close") {
                    dismiss()
                }
                .buttonStyle(EngramSecondaryButtonStyle())
            }
        }
        .padding(22)
        .frame(width: 540)
        .background(EngramTheme.canvasBackground(colorScheme))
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
            EngramCard(cornerRadius: 12, padding: 18) {
                HStack(spacing: 12) {
                    ProgressView()
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Checking GitHub Releases…")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("Looking up latest release metadata for \(appState.settings.githubRepository)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }

        case .upToDate(let version):
            EngramCard(cornerRadius: 12, padding: 18, accentBorder: EngramTheme.emerald.opacity(0.35)) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(EngramTheme.emerald.opacity(0.16))
                            .frame(width: 38, height: 38)
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 19))
                            .foregroundStyle(EngramTheme.emerald)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("You're up to date!")
                            .font(.system(size: 14.5, weight: .bold))
                        Text("KobeanEngram v\(version) is the latest published release.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }

        case .noReleases:
            EngramCard(cornerRadius: 12, padding: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No GitHub Releases Found Yet")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Push to main or run make release to publish signed macOS artifacts via GitHub Actions.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

        case .available(let release, let version, let asset):
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    EngramPill("New Release v\(version.description)", icon: "sparkles", tint: EngramTheme.brandViolet, fontSize: 11)
                    Spacer()
                    if let asset {
                        Text("\(asset.name) · \(ByteCountFormatter.string(fromByteCount: Int64(asset.size), countStyle: .file))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }

                if let body = release.body, !body.isEmpty {
                    ScrollView {
                        EngramMarkdownView(body, baseFontSize: 12.5)
                            .padding(14)
                    }
                    .frame(maxHeight: 200)
                    .background(EngramTheme.elevatedSurface(colorScheme), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(EngramTheme.subtleBorder(colorScheme), lineWidth: 1))
                }

                HStack(spacing: 10) {
                    Button {
                        Task { await appState.downloadUpdate(release: release, asset: asset) }
                    } label: {
                        Label("Download Update", systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(EngramPrimaryButtonStyle())
                    .disabled(asset == nil)

                    Button {
                        NSWorkspace.shared.open(release.htmlURL)
                    } label: {
                        Label("View on GitHub", systemImage: "arrow.up.right.square")
                    }
                    .buttonStyle(EngramSecondaryButtonStyle())
                }
            }

        case .downloading(let release, let progress):
            EngramCard(cornerRadius: 12, padding: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Downloading \(release.tagName)…")
                            .font(.system(size: 14, weight: .semibold))
                        Spacer()
                        Text("\(Int(progress * 100))%")
                            .font(.system(size: 12, weight: .bold).monospacedDigit())
                            .foregroundStyle(EngramTheme.brandSapphire)
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(EngramTheme.recessedSurface(colorScheme))
                            Capsule()
                                .fill(EngramTheme.horizontalBrandGradient)
                                .frame(width: max(8, geo.size.width * progress))
                        }
                    }
                    .frame(height: 8)

                    Text("Verifying SHA-256 checksum automatically upon completion.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

        case .readyToInstall(let downloaded):
            EngramCard(cornerRadius: 12, padding: 16, accentBorder: EngramTheme.emerald.opacity(0.38)) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        ZStack {
                            Circle()
                                .fill(EngramTheme.emerald.opacity(0.16))
                                .frame(width: 34, height: 34)
                            Image(systemName: "checkmark.shield.fill")
                                .font(.system(size: 17))
                                .foregroundStyle(EngramTheme.emerald)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ready to Install \(downloaded.release.tagName)")
                                .font(.system(size: 14, weight: .bold))
                            Text(
                                downloaded.checksumVerified
                                    ? "SHA-256 verified: \(downloaded.sha256Hex.prefix(16))…"
                                    : "Downloaded: \(downloaded.asset.name)"
                            )
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                        }
                    }

                    Text("Installing will close KobeanEngram, replace the app bundle cleanly, strip Gatekeeper quarantine flags, and relaunch automatically.")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    Button {
                        appState.installDownloadedUpdateAndQuit(downloaded)
                    } label: {
                        Label("Install Update & Relaunch", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                    }
                    .buttonStyle(EngramPrimaryButtonStyle())
                }
            }

        case .failed(let message):
            EngramCard(cornerRadius: 12, padding: 16, accentBorder: EngramTheme.warmAmber.opacity(0.38)) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(EngramTheme.warmAmber)
                        Text("Update Check / Install Failed")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
