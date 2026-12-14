import Foundation

public struct AppSettings: Codable, Equatable, Sendable {
    public var vaultPath: String
    public var recall: RecallConfiguration
    public var githubRepository: String
    public var checkUpdatesOnLaunch: Bool
    public var includePrereleases: Bool
    public var defaultWorkingDirectory: String

    public init(
        vaultPath: String = AppSettings.defaultVaultPath(),
        recall: RecallConfiguration = RecallConfiguration(),
        githubRepository: String = AppSettings.defaultGitHubRepository(),
        checkUpdatesOnLaunch: Bool = true,
        includePrereleases: Bool = false,
        defaultWorkingDirectory: String = ""
    ) {
        self.vaultPath = vaultPath
        self.recall = recall
        self.githubRepository = githubRepository
        self.checkUpdatesOnLaunch = checkUpdatesOnLaunch
        self.includePrereleases = includePrereleases
        self.defaultWorkingDirectory = defaultWorkingDirectory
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
