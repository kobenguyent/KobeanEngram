import CryptoKit
import Foundation

public enum UpdateCheckOutcome: Equatable, Sendable {
    case updateAvailable(release: GitHubRelease, latestVersion: SemanticVersion, asset: GitHubReleaseAsset?)
    case upToDate(currentVersion: SemanticVersion, latestRelease: GitHubRelease?)
    case noReleasesPublished
}

public struct DownloadedUpdate: Equatable, Sendable {
    public let release: GitHubRelease
    public let asset: GitHubReleaseAsset
    public let localFileURL: URL
    public let sha256Hex: String
    public let checksumVerified: Bool

    public init(
        release: GitHubRelease,
        asset: GitHubReleaseAsset,
        localFileURL: URL,
        sha256Hex: String,
        checksumVerified: Bool
    ) {
        self.release = release
        self.asset = asset
        self.localFileURL = localFileURL
        self.sha256Hex = sha256Hex
        self.checksumVerified = checksumVerified
    }
}

public enum UpdateServiceError: LocalizedError, Sendable {
    case invalidRepository(String)
    case httpStatus(Int, String)
    case missingDownloadAsset(String)
    case checksumMismatch(expected: String, actual: String)
    case downloadFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidRepository(let repo):
            return "Invalid GitHub repository format '\(repo)'. Expected 'owner/repo'."
        case .httpStatus(let code, let detail):
            return "GitHub Releases API returned HTTP \(code): \(detail)"
        case .missingDownloadAsset(let tag):
            return "Release \(tag) does not contain a macOS .zip or .dmg artifact."
        case .checksumMismatch(let expected, let actual):
            return "SHA-256 integrity check failed! Expected \(expected.prefix(12))…, got \(actual.prefix(12))…."
        case .downloadFailed(let reason):
            return "Update download failed: \(reason)"
        }
    }
}

/// Checks GitHub Releases for newer versions of KobeanEngram, downloads artifacts with progress,
/// and verifies cryptographic SHA-256 checksums against `SHA256SUMS.txt`.
public final class UpdateService: @unchecked Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func checkForUpdate(
        repository: String,
        currentVersionString: String,
        includePrereleases: Bool = false
    ) async throws -> UpdateCheckOutcome {
        let cleanedRepo = repository.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let parts = cleanedRepo.split(separator: "/")
        guard parts.count == 2 else {
            throw UpdateServiceError.invalidRepository(repository)
        }

        let currentVersion = SemanticVersion(parsing: currentVersionString) ?? SemanticVersion(major: 0, minor: 0, patch: 0)
        let endpoint = includePrereleases
            ? "https://api.github.com/repos/\(cleanedRepo)/releases?per_page=15"
            : "https://api.github.com/repos/\(cleanedRepo)/releases/latest"

        guard let url = URL(string: endpoint) else {
            throw UpdateServiceError.invalidRepository(repository)
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("KobeanEngram/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateServiceError.httpStatus(0, "Non-HTTP response")
        }

        if http.statusCode == 404 {
            return .noReleasesPublished
        }

        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw UpdateServiceError.httpStatus(http.statusCode, String(body.prefix(200)))
        }

        let decoder = JSONDecoder()
        let latestRelease: GitHubRelease?
        if includePrereleases {
            let releases = try decoder.decode([GitHubRelease].self, from: data)
            latestRelease = releases
                .filter { !$0.draft && $0.semanticVersion != nil }
                .max { ($0.semanticVersion ?? currentVersion) < ($1.semanticVersion ?? currentVersion) }
        } else {
            let single = try decoder.decode(GitHubRelease.self, from: data)
            latestRelease = single.draft ? nil : single
        }

        guard let release = latestRelease, let remoteVersion = release.semanticVersion else {
            return .noReleasesPublished
        }

        if remoteVersion > currentVersion {
            return .updateAvailable(
                release: release,
                latestVersion: remoteVersion,
                asset: release.preferredMacOSAsset()
            )
        } else {
            return .upToDate(currentVersion: currentVersion, latestRelease: release)
        }
    }

    public func downloadUpdate(
        release: GitHubRelease,
        asset: GitHubReleaseAsset? = nil,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> DownloadedUpdate {
        guard let targetAsset = asset ?? release.preferredMacOSAsset() else {
            throw UpdateServiceError.missingDownloadAsset(release.tagName)
        }

        let destinationDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("KobeanEngram-Update-\(release.tagName)", isDirectory: true)
        try FileManager.default.createDirectory(at: destinationDir, withIntermediateDirectories: true)
        let localURL = destinationDir.appendingPathComponent(targetAsset.name)
        if FileManager.default.fileExists(atPath: localURL.path) {
            try? FileManager.default.removeItem(at: localURL)
        }

        var request = URLRequest(url: targetAsset.browserDownloadURL)
        request.timeoutInterval = 300
        request.setValue("KobeanEngram-Updater", forHTTPHeaderField: "User-Agent")

        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw UpdateServiceError.httpStatus(code, "Failed to download \(targetAsset.name)")
        }

        let expectedBytes = max(Int64(targetAsset.size), http.expectedContentLength)
        FileManager.default.createFile(atPath: localURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: localURL)
        defer { try? handle.close() }

        var hasher = SHA256()
        var buffer = Data()
        buffer.reserveCapacity(65_536)
        var downloaded: Int64 = 0

        for try await byte in bytes {
            try Task.checkCancellation()
            buffer.append(byte)
            if buffer.count >= 65_536 {
                try handle.write(contentsOf: buffer)
                hasher.update(data: buffer)
                downloaded += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                if expectedBytes > 0 {
                    onProgress(min(0.99, Double(downloaded) / Double(expectedBytes)))
                }
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
            hasher.update(data: buffer)
            downloaded += Int64(buffer.count)
        }
        onProgress(1.0)

        let digestHex = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        var verified = false

        if let checksumAsset = release.checksumAsset {
            if let checksumMap = try? await fetchChecksumMap(from: checksumAsset.browserDownloadURL),
               let expectedHex = checksumMap[targetAsset.name]?.lowercased() {
                if expectedHex != digestHex.lowercased() {
                    try? FileManager.default.removeItem(at: localURL)
                    throw UpdateServiceError.checksumMismatch(expected: expectedHex, actual: digestHex)
                }
                verified = true
            }
        }

        return DownloadedUpdate(
            release: release,
            asset: targetAsset,
            localFileURL: localURL,
            sha256Hex: digestHex,
            checksumVerified: verified
        )
    }

    private func fetchChecksumMap(from url: URL) async throws -> [String: String] {
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("KobeanEngram-Updater", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let text = String(data: data, encoding: .utf8) else {
            return [:]
        }
        return GitHubRelease.parseSHA256Sums(text)
    }
}
