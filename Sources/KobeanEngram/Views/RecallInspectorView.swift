import KobeanEngramCore
import SwiftUI

public struct RecallInspectorView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    @State private var showRawPrompt: Bool = false

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Inspector Header
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(EngramTheme.brandViolet.opacity(0.15))
                        .frame(width: 24, height: 24)
                    Image(systemName: "brain.head.profile")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(EngramTheme.brandViolet)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Cognitive Recall")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(appState.inspectedMessageRecall != nil ? "Historical snapshot" : "Live memory pipeline")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if appState.inspectedMessageRecall != nil {
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) {
                            appState.inspectedMessageRecall = nil
                        }
                    } label: {
                        EngramPill("Live", dotColor: EngramTheme.emerald, tint: EngramTheme.emerald, fontSize: 10)
                    }
                    .buttonStyle(.plain)
                    .help("Return to live recall inspector")
                }

                EngramIconButton("xmark", help: "Hide Recall Inspector") {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        appState.showRecallInspector = false
                    }
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background(EngramTheme.secondarySurface(colorScheme))

            Rectangle()
                .fill(EngramTheme.subtleBorder(colorScheme))
                .frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    if let snapshots = appState.inspectedMessageRecall {
                        HStack {
                            Text("RECALLED FOR MESSAGE")
                                .font(.system(size: 10, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(.tertiary)
                            Spacer()
                            EngramPill("\(snapshots.count)", tint: EngramTheme.brandSapphire, fontSize: 10)
                        }

                        ForEach(snapshots) { hit in
                            RecallHitCard(hit: hit) {
                                appState.selectedDocumentPath = hit.relativePath
                                appState.selectedDestination = .vault
                            }
                        }
                    } else if let bundle = appState.activeRecallBundle {
                        budgetMeterCard(bundle)

                        if !bundle.coreMemoryText.isEmpty {
                            Button {
                                appState.openWikilink("MEMORY")
                            } label: {
                                HStack(spacing: 8) {
                                    ZStack {
                                        Circle()
                                            .fill(EngramTheme.warmAmber.opacity(0.18))
                                            .frame(width: 24, height: 24)
                                        Image(systemName: "pin.fill")
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(EngramTheme.warmAmber)
                                    }
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("Core Memory Active")
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(.primary)
                                        Text("MEMORY.md + USER.md injected")
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(EngramTheme.warmAmber)
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(EngramTheme.warmAmber.opacity(colorScheme == .dark ? 0.13 : 0.09))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(EngramTheme.warmAmber.opacity(0.28), lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }

                        if bundle.hits.isEmpty {
                            EngramCard(cornerRadius: 11, padding: 12) {
                                HStack(alignment: .top, spacing: 9) {
                                    Image(systemName: "sparkles")
                                        .foregroundStyle(EngramTheme.brandSapphire)
                                        .font(.system(size: 13))
                                    Text("No cue-specific past notes matched this prompt yet. Core memory and today's continuity log remain active.")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                        .lineSpacing(2)
                                }
                            }
                        } else {
                            HStack {
                                Text("CUE-TRIGGERED ENGRAMS")
                                    .font(.system(size: 10, weight: .bold))
                                    .tracking(0.8)
                                    .foregroundStyle(.tertiary)
                                Spacer()
                                EngramPill("\(bundle.hits.count)", tint: EngramTheme.brandSapphire, fontSize: 10)
                            }
                            .padding(.top, 2)

                            ForEach(bundle.hits) { hit in
                                RecallHitCard(hit: hit.toSnapshot()) {
                                    appState.selectedDocumentPath = hit.chunk.relativePath
                                    appState.selectedDestination = .vault
                                }
                            }
                        }

                        if !bundle.formattedPromptBlock.isEmpty {
                            DisclosureGroup(isExpanded: $showRawPrompt) {
                                Text(bundle.formattedPromptBlock)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(EngramTheme.codeSurface(colorScheme))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(EngramTheme.subtleBorder(colorScheme), lineWidth: 1)
                                    )
                                    .padding(.top, 6)
                            } label: {
                                Label("Injected Prompt Block", systemImage: "chevron.left.forwardslash.chevron.right")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.top, 4)
                        }
                    } else {
                        idleBrainOverview
                    }
                }
                .padding(13)
            }
        }
        .background(EngramTheme.sidebarBackground(colorScheme))
    }

    // MARK: - Budget Meter Card

    private func budgetMeterCard(_ bundle: RecallBundle) -> some View {
        let ratio = min(1.0, Double(bundle.estimatedTokens) / Double(max(1, bundle.tokenBudget)))
        let pct = Int((ratio * 100).rounded())

        return EngramCard(cornerRadius: 12, padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Context Budget")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text("\(pct)%")
                        .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(ratio > 0.88 ? EngramTheme.warmAmber : EngramTheme.brandSapphire)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(EngramTheme.recessedSurface(colorScheme))
                        Capsule()
                            .fill(
                                ratio > 0.88
                                    ? LinearGradient(colors: [EngramTheme.warmAmber, EngramTheme.coralRed], startPoint: .leading, endPoint: .trailing)
                                    : EngramTheme.horizontalBrandGradient
                            )
                            .frame(width: max(6, geo.size.width * ratio))
                    }
                }
                .frame(height: 7)

                HStack {
                    Text("~\(bundle.estimatedTokens) tokens injected")
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("cap \(bundle.tokenBudget)")
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    // MARK: - Idle Brain Overview

    private var idleBrainOverview: some View {
        VStack(alignment: .leading, spacing: 14) {
            EngramCard(cornerRadius: 12, padding: 13) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 7) {
                        EngramPulsingDot(color: EngramTheme.emerald, size: 6)
                        Text("Cognitive Recall Ready")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    Text("Send a message to see live BM25 relevance, exponential temporal decay, and [[wikilink]] associative spread in real time.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineSpacing(2.5)
                }
            }

            // 2x2 Vault Stats Grid
            Text("VAULT MEMORY SNAPSHOT")
                .font(.system(size: 10, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(.tertiary)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                statTile(label: "Core", value: "\(appState.vaultStats.coreCount)", icon: "pin.fill", color: EngramTheme.warmAmber)
                statTile(label: "Logbooks", value: "\(appState.vaultStats.logbookCount)", icon: "calendar", color: EngramTheme.emerald)
                statTile(label: "Topics", value: "\(appState.vaultStats.topicCount)", icon: "sparkles", color: EngramTheme.brandSapphire)
                statTile(label: "Chunks", value: "\(appState.vaultStats.totalChunksIndexed)", icon: "square.stack.3d.up.fill", color: EngramTheme.brandViolet)
            }

            // Recall Pipeline Mini Diagram
            EngramCard(cornerRadius: 12, padding: 12) {
                VStack(alignment: .leading, spacing: 9) {
                    Text("HOW RECALL WORKS")
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.tertiary)

                    pipelineStep(num: "1", title: "Lexical Cue Match", subtitle: "BM25 index scores your prompt against chunks", color: EngramTheme.brandSapphire)
                    pipelineStep(num: "2", title: "Temporal Decay", subtitle: "Recent logbooks stay sharp; topics endure longer", color: EngramTheme.emerald)
                    pipelineStep(num: "3", title: "Associative Spread", subtitle: "1-hop [[wikilink]] & #tag notes pull related context", color: EngramTheme.brandViolet)
                }
            }
        }
    }

    private func statTile(label: String, value: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(color)
                Spacer()
            }
            Text(value)
                .font(.system(size: 19, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.primary)
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(EngramTheme.elevatedSurface(colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(EngramTheme.subtleBorder(colorScheme), lineWidth: 1)
        )
    }

    private func pipelineStep(num: String, title: String, subtitle: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(num)
                .font(.system(size: 10, weight: .bold).monospacedDigit())
                .foregroundStyle(color)
                .frame(width: 18, height: 18)
                .background(color.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Recall Hit Card

private struct RecallHitCard: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    let hit: RecallHitSnapshot
    let action: () -> Void

    var body: some View {
        let tierColor = hit.tier.themeColor

        Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    EngramPill(hit.tier.displayName, tint: tierColor, fontSize: 9.5)

                    if hit.viaAssociation {
                        EngramPill("Linked", icon: "link", tint: EngramTheme.brandViolet, fontSize: 9.5)
                    }

                    Spacer()

                    Text(String(format: "%.2f", hit.combinedScore))
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundStyle(EngramTheme.brandSapphire)
                }

                Text(hit.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Text(hit.relativePath)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(hit.excerpt)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)

                // Dual Relevance & Recency Micro-Bars
                HStack(spacing: 12) {
                    scoreBar("BM25", value: hit.bm25Score, color: EngramTheme.brandSapphire)
                    scoreBar("Recency", value: hit.recencyScore, color: EngramTheme.emerald)
                }
                .padding(.top, 2)
            }
            .padding(.leading, 13)
            .padding(.trailing, 11)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(EngramTheme.elevatedSurface(colorScheme))
            )
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(tierColor)
                    .frame(width: 3)
                    .padding(.vertical, 9)
                    .padding(.leading, 4)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isHovered ? tierColor.opacity(0.45) : EngramTheme.subtleBorder(colorScheme),
                        lineWidth: 1
                    )
            )
            .shadow(color: EngramTheme.cardShadow(colorScheme), radius: isHovered ? 8 : 4, y: 2)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isHovered)
    }

    private func scoreBar(_ label: String, value: Double, color: Color) -> some View {
        let clamped = min(1.0, max(0.0, value))
        return HStack(spacing: 5) {
            Text(label)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.tertiary)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(EngramTheme.recessedSurface(colorScheme))
                    Capsule()
                        .fill(color)
                        .frame(width: max(3, geo.size.width * clamped))
                }
            }
            .frame(width: 44, height: 4.5)
        }
    }
}
