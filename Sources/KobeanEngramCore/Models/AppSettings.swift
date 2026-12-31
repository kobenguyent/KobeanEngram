import Foundation

public struct AppSettings: Codable, Equatable, Sendable {
    public var vaultPath: String
    public var recall: RecallConfiguration
    public var redaction: RedactionPolicy
    public var githubRepository: String
    public var checkUpdatesOnLaunch: Bool
    public var includePrereleases: Bool
    public var autoImportNewHistoryOnLaunch: Bool
    public var autoImportLinkContextsInCoreMemory: Bool
    public var defaultWorkingDirectory: String
    public var harnessDefaults: HarnessRoutingConfiguration

    public init(
        vaultPath: String = AppSettings.defaultVaultPath(),
        recall: RecallConfiguration = RecallConfiguration(),
        redaction: RedactionPolicy = RedactionPolicy(),
        githubRepository: String = AppSettings.defaultGitHubRepository(),
        checkUpdatesOnLaunch: Bool = true,
        includePrereleases: Bool = false,
        autoImportNewHistoryOnLaunch: Bool = true,
        autoImportLinkContextsInCoreMemory: Bool = false,
        defaultWorkingDirectory: String = "",
        harnessDefaults: HarnessRoutingConfiguration = HarnessRoutingConfiguration()
    ) {
        self.vaultPath = vaultPath
        self.recall = recall
        self.redaction = redaction
        self.githubRepository = githubRepository
        self.checkUpdatesOnLaunch = checkUpdatesOnLaunch
        self.includePrereleases = includePrereleases
        self.autoImportNewHistoryOnLaunch = autoImportNewHistoryOnLaunch
        self.autoImportLinkContextsInCoreMemory = autoImportLinkContextsInCoreMemory
        self.defaultWorkingDirectory = defaultWorkingDirectory
        self.harnessDefaults = harnessDefaults
    }

    enum CodingKeys: String, CodingKey {
        case vaultPath
        case recall
        case redaction
        case githubRepository
        case checkUpdatesOnLaunch
        case includePrereleases
        case autoImportNewHistoryOnLaunch
        case autoImportLinkContextsInCoreMemory
        case defaultWorkingDirectory
        case harnessDefaults
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.vaultPath = try container.decodeIfPresent(String.self, forKey: .vaultPath) ?? Self.defaultVaultPath()
        self.recall = try container.decodeIfPresent(RecallConfiguration.self, forKey: .recall) ?? RecallConfiguration()
        self.redaction = try container.decodeIfPresent(RedactionPolicy.self, forKey: .redaction) ?? RedactionPolicy()
        self.githubRepository = try container.decodeIfPresent(String.self, forKey: .githubRepository) ?? Self.defaultGitHubRepository()
        self.checkUpdatesOnLaunch = try container.decodeIfPresent(Bool.self, forKey: .checkUpdatesOnLaunch) ?? true
        self.includePrereleases = try container.decodeIfPresent(Bool.self, forKey: .includePrereleases) ?? false
        self.autoImportNewHistoryOnLaunch = try container.decodeIfPresent(Bool.self, forKey: .autoImportNewHistoryOnLaunch) ?? true
        self.autoImportLinkContextsInCoreMemory = try container.decodeIfPresent(Bool.self, forKey: .autoImportLinkContextsInCoreMemory) ?? false
        self.defaultWorkingDirectory = try container.decodeIfPresent(String.self, forKey: .defaultWorkingDirectory) ?? ""
        self.harnessDefaults = try container.decodeIfPresent(HarnessRoutingConfiguration.self, forKey: .harnessDefaults) ?? HarnessRoutingConfiguration()
    }

    public static func defaultVaultPath() -> String {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("KobeanEngramVault", isDirectory: true)
            .path
    }

    public static func defaultGitHubRepository() -> String {
        if let repo = Bundle.main.object(forInfoDictionaryKey: "KobeanEngramGitHubRepo") as? String,
           !repo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return repo
        }
        return "kobenguyent/KobeanEngram"
    }

    public static func currentAppVersion() -> String {
        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           !version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return version
        }
        return "1.0.0"
    }

    public static func currentBuildNumber() -> String {
        if let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
           !build.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return build
        }
        return "1"
    }
}
