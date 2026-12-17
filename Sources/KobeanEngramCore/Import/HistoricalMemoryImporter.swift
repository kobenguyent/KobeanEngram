import Foundation

public struct HistoricalImportOptions: Equatable, Sendable {
    /// If false, skips artifacts whose deterministic fingerprint is already in the imported manifest.
    public var reimportExisting: Bool
    /// If true, returns `ChatSession` copies for imported conversational sessions so they can be added to the Workspace sidebar.
    public var includeInChatSidebar: Bool
    /// If true, appends concise topic signposts for imported global/project context files to MEMORY.md.
    public var linkImportedContextsInCoreMemory: Bool

    public init(
        reimportExisting: Bool = false,
        includeInChatSidebar: Bool = false,
        linkImportedContextsInCoreMemory: Bool = false
    ) {
        self.reimportExisting = reimportExisting
        self.includeInChatSidebar = includeInChatSidebar
        self.linkImportedContextsInCoreMemory = linkImportedContextsInCoreMemory
    }
}

/// Persists extracted, redacted historical AI memories, contexts, and chat sessions into
/// KobeanEngram's Markdown vault (`topics/`, `logbook/YYYY-MM-DD.md`, `sessions/`) with
/// deterministic idempotency via a manifest ledger.
public final class HistoricalMemoryImporter: @unchecked Sendable {
    private let extractor = HistoricalMemoryExtractor()

    public init() {}

    /// Filters discovered artifacts down to items not yet recorded in `existingReceipts`.
    public func filterNewArtifacts(
        from discovered: [DiscoveredMemoryArtifact],
        existingReceipts: [String: ImportedArtifactReceipt]
    ) -> [DiscoveredMemoryArtifact] {
        discovered.filter { existingReceipts[$0.id] == nil }
    }

    /// Convenience helper for "Auto-import new items on launch": discovers local AI sources
    /// (skipping macOS TCC-protected folders like ~/Desktop by default so startup never triggers
    /// repeated folder permission dialogs), selects ONLY unseen items not yet in `existingReceipts`,
    /// redacts & imports them idempotently.
    public func syncNewItemsOnLaunch(
        discoveryService: HistoricalMemoryDiscoveryService = HistoricalMemoryDiscoveryService(),
        homeURL: URL = FileManager.default.homeDirectoryForCurrentUser,
        additionalWorkspaceRoots: [URL] = [],
        includeTCCProtectedFolders: Bool = false,
        into store: MarkdownVaultStore,
        existingReceipts: inout [String: ImportedArtifactReceipt],
        redactionPolicy: RedactionPolicy = RedactionPolicy(),
        options: HistoricalImportOptions = HistoricalImportOptions(reimportExisting: false, includeInChatSidebar: false),
        onProgress: (@Sendable (Int, Int, String) -> Void)? = nil
    ) -> (discovered: [DiscoveredMemoryArtifact], summary: HistoricalImportSummary) {
        let allDiscovered = discoveryService.discoverAll(
            homeURL: homeURL,
            additionalWorkspaceRoots: additionalWorkspaceRoots,
            excludeVaultPath: store.rootURL.path,
            includeTCCProtectedFolders: includeTCCProtectedFolders
        )
        let newItems = filterNewArtifacts(from: allDiscovered, existingReceipts: existingReceipts)
        guard !newItems.isEmpty else {
            return (allDiscovered, HistoricalImportSummary(skippedAlreadyImportedCount: allDiscovered.count))
        }
        let summary = importArtifacts(
            newItems,
            into: store,
            existingReceipts: &existingReceipts,
            redactionPolicy: redactionPolicy,
            options: options,
            onProgress: onProgress
        )
        return (allDiscovered, summary)
    }

    public func importArtifacts(
        _ artifacts: [DiscoveredMemoryArtifact],
        into store: MarkdownVaultStore,
        existingReceipts: inout [String: ImportedArtifactReceipt],
        redactionPolicy: RedactionPolicy = RedactionPolicy(),
        options: HistoricalImportOptions = HistoricalImportOptions(),
        onProgress: (@Sendable (Int, Int, String) -> Void)? = nil
    ) -> HistoricalImportSummary {
        store.redactionPolicy = redactionPolicy
        var summary = HistoricalImportSummary()

        for (idx, artifact) in artifacts.enumerated() {
            onProgress?(idx + 1, artifacts.count, artifact.title)

            if !options.reimportExisting, existingReceipts[artifact.id] != nil {
                summary.skippedAlreadyImportedCount += 1
                continue
            }

            do {
                let record = try extractor.extract(artifact: artifact, redactionPolicy: redactionPolicy)
                var writtenPaths: [String] = []
                var totalRedacted = record.redaction.totalRedactions

                if record.isConversational {
                    // 1. Write full redacted Markdown session transcript preserving historical timestamps
                    let dayStr = MarkdownVaultStore.dayFormatter.string(from: record.updatedAt)
                    let shortFP = String(artifact.id.prefix(10))
                    let transcriptRel = "sessions/imported-\(dayStr)-\(artifact.source.shortTag)-\(shortFP).md"

                    let chatMessages = record.turns.map { turn in
                        ChatMessage(
                            role: turn.role,
                            content: turn.content,
                            timestamp: turn.timestamp,
                            providerName: artifact.source.displayName,
                            modelName: turn.modelName ?? artifact.source.shortTag
                        )
                    }

                    let session = ChatSession(
                        title: record.title,
                        createdAt: record.createdAt,
                        updatedAt: record.updatedAt,
                        workingDirectory: record.workingDirectory,
                        projectTag: artifact.projectTag,
                        activeProviderID: "provider-ollama",
                        messages: chatMessages,
                        transcriptRelativePath: transcriptRel
                    )

                    let savedTranscript = try store.saveSessionTranscriptWithRedaction(session)
                    writtenPaths.append(savedTranscript.relativePath)
                    totalRedacted += savedTranscript.redaction.totalRedactions
                    summary.sessionsWritten += 1

                    // 2. Write concise episodic entry into the historical date's logbook (`logbook/YYYY-MM-DD.md`)
                    let firstUserAsk = record.turns.first(where: { $0.role == .user })?.content ?? record.title
                    let lastAssistantOutcome = record.turns.last(where: { $0.role == .assistant })?.content
                        ?? "Imported \(record.turns.count) historical turns from \(artifact.source.displayName)."
                    let modelLabel = record.turns.compactMap(\.modelName).first ?? artifact.source.shortTag

                    let savedLogbook = try store.appendLogbookEntryWithRedaction(
                        userPrompt: "[Imported · \(artifact.source.displayName)] \(firstUserAsk)",
                        assistantReply: lastAssistantOutcome,
                        providerName: artifact.source.displayName,
                        modelName: modelLabel,
                        projectTag: artifact.projectTag.isEmpty ? artifact.source.shortTag : artifact.projectTag,
                        extractedItems: record.extractedItems,
                        sessionTranscriptPath: savedTranscript.relativePath,
                        recalledPaths: [],
                        date: record.updatedAt
                    )
                    writtenPaths.append(savedLogbook.relativePath)
                    totalRedacted += savedLogbook.redaction.totalRedactions
                    summary.logbookEntriesWritten += 1

                    if options.includeInChatSidebar {
                        summary.importedChatSessions.append(session)
                    }
                } else {
                    // Saved Memory or Project Context / Rules -> Semantic Topic Note (`topics/imported-...md`)
                    let slugBase = MarkdownVaultStore.slugifyTag("\(artifact.source.shortTag)-\(artifact.projectTag.isEmpty ? record.title : "\(artifact.projectTag)-\(URL(fileURLWithPath: artifact.sourcePath).deletingPathExtension().lastPathComponent)")")
                    let shortFP = String(artifact.id.prefix(6))
                    let safeSlug = slugBase.isEmpty ? "imported-note-\(shortFP)" : "\(slugBase)-\(shortFP)"
                    let relPath = "topics/imported-\(safeSlug).md"
                    let dayStr = MarkdownVaultStore.dayFormatter.string(from: record.updatedAt)

                    var tags = Set<String>(["imported", artifact.source.shortTag])
                    if !artifact.projectTag.isEmpty { tags.insert(artifact.projectTag) }
                    for item in record.extractedItems {
                        for t in item.tags { tags.insert(t) }
                    }

                    let cleanedBody = MarkdownVaultStore.stripFrontmatter(record.rawDocumentBody)
                    let safeSourceDisplay = SensitiveDataRedactor.redactString(artifact.sourcePath, policy: redactionPolicy)

                    let markdown = """
                    ---
                    title: \(record.title.replacingOccurrences(of: "\n", with: " "))
                    date: \(dayStr)
                    pinned: false
                    tags: [\(tags.sorted().joined(separator: ", "))]
                    ---

                    # \(record.title)

                    > Imported from **\(artifact.source.displayName)** (`\(safeSourceDisplay)`) on \(MarkdownVaultStore.dayFormatter.string(from: Date()))

                    \(cleanedBody)
                    """

                    let savedDoc = try store.saveDocumentWithRedaction(relativePath: relPath, content: markdown)
                    writtenPaths.append(savedDoc.document.relativePath)
                    totalRedacted += savedDoc.redaction.totalRedactions
                    summary.topicsWritten += 1

                    if options.linkImportedContextsInCoreMemory {
                        let stem = URL(fileURLWithPath: relPath).deletingPathExtension().lastPathComponent
                        let signpost = ExtractedMemoryItem(
                            kind: .fact,
                            content: "Imported \(artifact.source.displayName) context: [[\(stem)]] (\(record.title))",
                            tags: [artifact.source.shortTag, artifact.projectTag].filter { !$0.isEmpty }
                        )
                        _ = try? store.appendCoreMemoryWithRedaction(item: signpost)
                    }
                }

                let receipt = ImportedArtifactReceipt(
                    artifactID: artifact.id,
                    source: artifact.source,
                    sourcePath: artifact.sourcePath,
                    importedAt: Date(),
                    writtenVaultPaths: writtenPaths,
                    redactedItemCount: totalRedacted
                )
                existingReceipts[artifact.id] = receipt
                summary.importedCount += 1
                summary.totalSensitiveItemsRedacted += totalRedacted
            } catch {
                summary.failedCount += 1
                summary.errors.append("\(artifact.title): \(error.localizedDescription)")
            }
        }

        return summary
    }
}
