import AppKit
import KobeanEngramCore
import SwiftUI

public struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var bridgeStatusMessage: String?

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Settings & Cognitive Memory Engine")
                    .font(.title2.bold())

                // 1. Vault Location
                GroupBox("Markdown Logbook Vault (Plain Text Source of Truth)") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            TextField("Vault Path", text: Binding(
                                get: { appState.settings.vaultPath },
                                set: { appState.updateVaultPath($0) }
                            ))
                            .textFieldStyle(.roundedBorder)

                            Button("Choose Folder…") {
                                chooseVaultFolder()
                            }

                            Button("Open in Finder") {
                                appState.openVaultInFinder()
                            }
                        }

                        Text("All memories live as plain human-readable Markdown (`MEMORY.md`, `USER.md`, `logbook/YYYY-MM-DD.md`, `topics/*.md`, `sessions/*.md`). You can git-version or open this vault in Obsidian/VS Code.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(6)
                }

                // 2. Cognitive Recall Tuning
                GroupBox("Cognitive Recall Hyperparameters (BM25 + Exponential Temporal Decay)") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Automatically record every turn to daily logbook (`logbook/YYYY-MM-DD.md`)", isOn: Binding(
                            get: { appState.settings.recall.autoRecordLogbook },
                            set: { appState.settings.recall.autoRecordLogbook = $0; appState.persistState() }
                        ))

                        Toggle("Include Today + Yesterday episodic continuity", isOn: Binding(
                            get: { appState.settings.recall.includeRecentContinuity },
                            set: { appState.settings.recall.includeRecentContinuity = $0; appState.persistState() }
                        ))

                        Toggle("Enable 1-hop `[[wikilink]]` & `#tag` associative spread activation", isOn: Binding(
                            get: { appState.settings.recall.enableAssociativeSpread },
                            set: { appState.settings.recall.enableAssociativeSpread = $0; appState.persistState() }
                        ))

                        Divider()

                        sliderRow(
                            title: "Injected Memory Token Budget",
                            valueText: "\(appState.settings.recall.tokenBudget) tokens",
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
                            value: Binding(
                                get: { Double(appState.settings.recall.maxHits) },
                                set: { appState.settings.recall.maxHits = Int($0); appState.persistState() }
                            ),
                            range: 2...12,
                            step: 1
                        )
                    }
                    .padding(6)
                }

                // 3. External CLI Bridge
                GroupBox("External Terminal AI Tool Bridge") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Export a compact `ENGRAM_CONTEXT.md` inside your vault so external CLI tools (`claude`, `gemini`, `codex`, `aider`, `opencode`) can also read your persistent KobeanEngram memory if you run them from Terminal.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        HStack(spacing: 10) {
                            Button("Export ENGRAM_CONTEXT.md Now") {
                                if let url = appState.exportExternalBridge() {
                                    bridgeStatusMessage = "Written to \(url.path)"
                                }
                            }
                            .buttonStyle(.borderedProminent)

                            Button("Copy Shell Reference Snippet") {
                                let snippet = "cat \"\(appState.settings.vaultPath)/ENGRAM_CONTEXT.md\""
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(snippet, forType: .string)
                                bridgeStatusMessage = "Copied shell snippet to clipboard."
                            }
                            .buttonStyle(.bordered)
                        }

                        if let msg = bridgeStatusMessage {
                            Text(msg)
                                .font(.caption)
                                .foregroundStyle(.green)
                        }
                    }
                    .padding(6)
                }

                // 4. GitHub Releases Auto-Update
                GroupBox("GitHub Releases & Auto-Update") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("GitHub Repository")
                                .frame(width: 140, alignment: .leading)
                            TextField("owner/repo", text: Binding(
                                get: { appState.settings.githubRepository },
                                set: { appState.settings.githubRepository = $0; appState.persistState() }
                            ))
                            .textFieldStyle(.roundedBorder)
                        }

                        Toggle("Automatically check GitHub Releases on launch", isOn: Binding(
                            get: { appState.settings.checkUpdatesOnLaunch },
                            set: { appState.settings.checkUpdatesOnLaunch = $0; appState.persistState() }
                        ))

                        Toggle("Include pre-release builds", isOn: Binding(
                            get: { appState.settings.includePrereleases },
                            set: { appState.settings.includePrereleases = $0; appState.persistState() }
                        ))

                        HStack {
                            Text("Installed Version: v\(AppSettings.currentAppVersion()) (build \(AppSettings.currentBuildNumber()))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Check for Updates Now") {
                                appState.showUpdateSheet = true
                                Task { await appState.checkForUpdates(userInitiated: true) }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(6)
                }
            }
            .padding(22)
            .frame(maxWidth: 820, alignment: .leading)
        }
    }

    private func sliderRow(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.callout)
                Spacer()
                Text(valueText)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(Color.accentColor)
            }
            Slider(value: value, in: range, step: step)
        }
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
}
