import KobeanEngramCore
import SwiftUI

public struct RecallInspectorView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showRawPrompt: Bool = false

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("Recall Inspector", systemImage: "brain")
                    .font(.callout.weight(.semibold))
                Spacer()
                if appState.inspectedMessageRecall != nil {
                    Button("Live") {
                        appState.inspectedMessageRecall = nil
                    }
                    .font(.caption2)
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let snapshots = appState.inspectedMessageRecall {
                        Text("Recalled on selected message (\(snapshots.count))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(snapshots) { hit in
                            hitCard(hit)
                        }
                    } else if let bundle = appState.activeRecallBundle {
                        budgetMeter(bundle)

                        if !bundle.coreMemoryText.isEmpty {
                            HStack(spacing: 6) {
                                Image(systemName: "pin.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                                Text("Core MEMORY.md + USER.md loaded")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                        }

                        if bundle.hits.isEmpty {
                            Text("No cue-specific past notes matched this query yet. Core memory and today's continuity log remain active.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Cue-Triggered Engrams (\(bundle.hits.count))")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ForEach(bundle.hits) { hit in
                                hitCard(hit.toSnapshot())
                            }
                        }

                        if !bundle.formattedPromptBlock.isEmpty {
                            DisclosureGroup("Injected Prompt Block", isExpanded: $showRawPrompt) {
                                Text(bundle.formattedPromptBlock)
                                    .font(.system(.caption2, design: .monospaced))
                                    .textSelection(.enabled)
                                    .padding(8)
                                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                            }
                            .font(.caption.weight(.semibold))
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Cognitive Recall Ready")
                                .font(.callout.weight(.semibold))
                            Text("When you send a prompt, KobeanEngram searches your Markdown vault using BM25 + Exponential Temporal Decay + [[wikilink]] spread activation and displays every recalled memory here.")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            Divider()
                            statRow("Core Notes", value: "\(appState.vaultStats.coreCount)")
                            statRow("Daily Logbooks", value: "\(appState.vaultStats.logbookCount)")
                            statRow("Topic Notes", value: "\(appState.vaultStats.topicCount)")
                            statRow("Indexed Chunks", value: "\(appState.vaultStats.totalChunksIndexed)")
                        }
                        .padding(.top, 8)
                    }
                }
                .padding(12)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func budgetMeter(_ bundle: RecallBundle) -> some View {
        let ratio = min(1.0, Double(bundle.estimatedTokens) / Double(max(1, bundle.tokenBudget)))
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Context Budget")
                    .font(.caption.weight(.medium))
                Spacer()
                Text("~\(bundle.estimatedTokens) / \(bundle.tokenBudget) tok")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: ratio)
                .tint(ratio > 0.9 ? .orange : .accentColor)
        }
        .padding(8)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
    }

    private func hitCard(_ hit: RecallHitSnapshot) -> some View {
        Button {
            appState.selectedDocumentPath = hit.relativePath
            appState.selectedDestination = .vault
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Text(hit.tier.displayName)
                        .font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(tierColor(hit.tier).opacity(0.18), in: Capsule())
                        .foregroundStyle(tierColor(hit.tier))
                    if hit.viaAssociation {
                        Text("Linked")
                            .font(.system(size: 9, weight: .semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.purple.opacity(0.18), in: Capsule())
                            .foregroundStyle(.purple)
                    }
                    Spacer()
                    Text(String(format: "%.2f", hit.combinedScore))
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                Text(hit.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(2)
                    .foregroundStyle(.primary)

                Text(hit.relativePath)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Text(hit.excerpt)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)

                HStack(spacing: 8) {
                    miniMetric("BM25", value: hit.bm25Score)
                    miniMetric("Recency", value: hit.recencyScore)
                }
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
    }

    private func miniMetric(_ label: String, value: Double) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
            ProgressView(value: min(1.0, max(0.0, value)))
                .frame(width: 44)
        }
    }

    private func statRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.caption.monospacedDigit().weight(.semibold))
        }
    }

    private func tierColor(_ tier: MemoryTier) -> Color {
        switch tier {
        case .core: return .orange
        case .semantic: return .blue
        case .episodic: return .green
        case .session: return .gray
        }
    }
}
