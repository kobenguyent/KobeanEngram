import Foundation

/// Portable, human-editable JSON configuration document for KobeanEngram.
/// Syncs harnesses, LLMs, execution flags, presets, and defaults to `~/.config/kobeanengram/config.json`
/// (or a custom/vault path) while NEVER persisting API keys or credentials (which remain in macOS Keychain).
public struct EngramConfigurationDocument: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var vaultPath: String
    public var defaultWorkingDirectory: String
    public var defaultHarnessID: String
    public var defaultModel: String
    public var distillationHarnessID: String
    public var distillationModel: String
    public var antigravityIdleTimeoutMinutes: Int
    public var antigravityMaxIdleWorkers: Int
    public var presets: [HarnessPreset]
    public var harnesses: [AIProviderConfig]

    public init(
        schemaVersion: Int = EngramConfigurationDocument.currentSchemaVersion,
        vaultPath: String = AppSettings.defaultVaultPath(),
        defaultWorkingDirectory: String = "",
        defaultHarnessID: String = "",
        defaultModel: String = "",
        distillationHarnessID: String = "",
        distillationModel: String = "",
        antigravityIdleTimeoutMinutes: Int = 15,
        antigravityMaxIdleWorkers: Int = 4,
        presets: [HarnessPreset] = HarnessPreset.defaultPresets(),
        harnesses: [AIProviderConfig] = AIProviderConfig.defaultProviders()
    ) {
        self.schemaVersion = schemaVersion
        self.vaultPath = vaultPath
        self.defaultWorkingDirectory = defaultWorkingDirectory
        self.defaultHarnessID = defaultHarnessID
        self.defaultModel = defaultModel
        self.distillationHarnessID = distillationHarnessID
        self.distillationModel = distillationModel
        self.antigravityIdleTimeoutMinutes = max(1, antigravityIdleTimeoutMinutes)
        self.antigravityMaxIdleWorkers = max(1, antigravityMaxIdleWorkers)
        self.presets = presets
        self.harnesses = harnesses
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion
        case vaultPath
        case defaultWorkingDirectory
        case defaultHarnessID
        case defaultModel
        case distillationHarnessID
        case distillationModel
        case antigravityIdleTimeoutMinutes
        case antigravityMaxIdleWorkers
        case presets
        case harnesses
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        self.vaultPath = try c.decodeIfPresent(String.self, forKey: .vaultPath) ?? AppSettings.defaultVaultPath()
        self.defaultWorkingDirectory = try c.decodeIfPresent(String.self, forKey: .defaultWorkingDirectory) ?? ""
        self.defaultHarnessID = try c.decodeIfPresent(String.self, forKey: .defaultHarnessID) ?? ""
        self.defaultModel = try c.decodeIfPresent(String.self, forKey: .defaultModel) ?? ""
        self.distillationHarnessID = try c.decodeIfPresent(String.self, forKey: .distillationHarnessID) ?? ""
        self.distillationModel = try c.decodeIfPresent(String.self, forKey: .distillationModel) ?? ""
        self.antigravityIdleTimeoutMinutes = max(1, try c.decodeIfPresent(Int.self, forKey: .antigravityIdleTimeoutMinutes) ?? 15)
        self.antigravityMaxIdleWorkers = max(1, try c.decodeIfPresent(Int.self, forKey: .antigravityMaxIdleWorkers) ?? 4)
        self.presets = try c.decodeIfPresent([HarnessPreset].self, forKey: .presets) ?? HarnessPreset.defaultPresets()
        self.harnesses = try c.decodeIfPresent([AIProviderConfig].self, forKey: .harnesses) ?? []
    }
}

public enum EngramConfigFileStore {

    public static func makeDocument(
        settings: AppSettings,
        providers: [AIProviderConfig]
    ) -> EngramConfigurationDocument {
        EngramConfigurationDocument(
            schemaVersion: EngramConfigurationDocument.currentSchemaVersion,
            vaultPath: settings.vaultPath,
            defaultWorkingDirectory: settings.defaultWorkingDirectory,
            defaultHarnessID: settings.harnessDefaults.defaultProviderID,
            defaultModel: settings.harnessDefaults.defaultModelOverride,
            distillationHarnessID: settings.harnessDefaults.distillationProviderID,
            distillationModel: settings.harnessDefaults.distillationModelOverride,
            antigravityIdleTimeoutMinutes: settings.harnessDefaults.antigravityIdleTimeoutMinutes,
            antigravityMaxIdleWorkers: settings.harnessDefaults.antigravityMaxIdleWorkers,
            presets: settings.harnessDefaults.presets,
            harnesses: providers
        )
    }

    public static func encodePrettyJSON(_ document: EngramConfigurationDocument) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(document)
    }

    @discardableResult
    public static func write(
        document: EngramConfigurationDocument,
        toPath path: String
    ) throws -> URL {
        let expanded = NSString(string: path).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        let parent = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let data = try encodePrettyJSON(document)
        try data.write(to: url, options: .atomic)
        return url
    }

    public static func load(fromPath path: String) throws -> EngramConfigurationDocument {
        let expanded = NSString(string: path).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(EngramConfigurationDocument.self, from: data)
    }

    public static func fileModificationDate(atPath path: String) -> Date? {
        let expanded = NSString(string: path).expandingTildeInPath
        let attrs = try? FileManager.default.attributesOfItem(atPath: expanded)
        return attrs?[.modificationDate] as? Date
    }

    /// Merges a loaded `EngramConfigurationDocument` cleanly into in-memory `AppSettings` and `[AIProviderConfig]`,
    /// preserving built-in harnesses that aren't explicitly listed while applying all customized models, flags, and presets.
    public static func apply(
        document: EngramConfigurationDocument,
        to settings: inout AppSettings,
        providers: inout [AIProviderConfig]
    ) {
        let trimmedVault = document.vaultPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedVault.isEmpty {
            settings.vaultPath = trimmedVault
        }
        settings.defaultWorkingDirectory = document.defaultWorkingDirectory
        settings.harnessDefaults.defaultProviderID = document.defaultHarnessID
        settings.harnessDefaults.defaultModelOverride = document.defaultModel
        settings.harnessDefaults.distillationProviderID = document.distillationHarnessID
        settings.harnessDefaults.distillationModelOverride = document.distillationModel
        settings.harnessDefaults.antigravityIdleTimeoutMinutes = max(1, document.antigravityIdleTimeoutMinutes)
        settings.harnessDefaults.antigravityMaxIdleWorkers = max(1, document.antigravityMaxIdleWorkers)
        settings.harnessDefaults.presets = document.presets

        if !document.harnesses.isEmpty {
            var merged = providers
            for incoming in document.harnesses {
                if let idx = merged.firstIndex(where: { $0.id == incoming.id }) {
                    merged[idx] = incoming
                } else {
                    merged.append(incoming)
                }
            }
            // Ensure all built-in provider kinds remain available
            for builtIn in AIProviderConfig.defaultProviders() {
                if !merged.contains(where: { $0.id == builtIn.id || $0.kind == builtIn.kind }) {
                    merged.append(builtIn)
                }
            }
            providers = merged
        }
    }
}
