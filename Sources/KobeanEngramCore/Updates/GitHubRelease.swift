import Foundation

public struct GitHubReleaseAsset: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public let name: String
    public let contentType: String?
    public let size: Int
    public let browserDownloadURL: URL

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case contentType = "content_type"
        case size
        case browserDownloadURL = "browser_download_url"
    }

    public init(id: Int, name: String, contentType: String?, size: Int, browserDownloadURL: URL) {
        self.id = id
        self.name = name
        self.contentType = contentType
        self.size = size
        self.browserDownloadURL = browserDownloadURL
    }
}

public struct GitHubRelease: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public let tagName: String
    public let name: String?
    public let body: String?
    public let htmlURL: URL
    public let draft: Bool
    public let prerelease: Bool
    public let publishedAt: String?
    public let assets: [GitHubReleaseAsset]

    enum CodingKeys: String, CodingKey {
        case id
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case draft
        case prerelease
        case publishedAt = "published_at"
        case assets
    }

    public init(
        id: Int,
        tagName: String,
        name: String?,
        body: String?,
        htmlURL: URL,
        draft: Bool,
        prerelease: Bool,
        publishedAt: String?,
        assets: [GitHubReleaseAsset]
    ) {
        self.id = id
        self.tagName = tagName
        self.name = name
        self.body = body
        self.htmlURL = htmlURL
        self.draft = draft
        self.prerelease = prerelease
        self.publishedAt = publishedAt
        self.assets = assets
    }

    public var semanticVersion: SemanticVersion? {
        SemanticVersion(parsing: tagName)
    }

    public var displayTitle: String {
        if let n = name, !n.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return n
        }
        return tagName
    }

    /// Selects the optimal macOS download asset for automatic in-app updates:
    /// prefers `.zip` (fastest silent `ditto` unpack), falls back to `.dmg`,
    /// preferring universal or host-matching architecture.
    public func preferredMacOSAsset(hostArch: String = Self.currentHostArch()) -> GitHubReleaseAsset? {
        let candidates = assets.filter { asset in
            let lower = asset.name.lowercased()
            return lower.hasSuffix(".zip") || lower.hasSuffix(".dmg")
        }
        guard !candidates.isEmpty else { return nil }

        func score(_ asset: GitHubReleaseAsset) -> Int {
            let lower = asset.name.lowercased()
            var s = 0
            if lower.hasSuffix(".zip") { s += 100 }
            else if lower.hasSuffix(".dmg") { s += 70 }

            if lower.contains("universal") { s += 30 }
            else if lower.contains(hostArch.lowercased()) { s += 25 }
            else if hostArch == "arm64" && lower.contains("apple-silicon") { s += 25 }

            if lower.contains("macos") || lower.contains("darwin") || lower.contains("kobeanengram") {
                s += 10
            }
            return s
        }

        return candidates.max(by: { score($0) < score($1) })
    }

    public var checksumAsset: GitHubReleaseAsset? {
        assets.first { $0.name.lowercased().contains("sha256") }
    }

    public static func currentHostArch() -> String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "universal"
        #endif
    }

    /// Parses standard `shasum -a 256` output (`<64-hex>  <filename>`) into `[filename: sha256Hex]`.
    public static func parseSHA256Sums(_ text: String) -> [String: String] {
        var map: [String: String] = [:]
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            let parts = trimmed.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
            guard parts.count >= 2 else { continue }
            let hash = parts[0].lowercased()
            guard hash.count == 64 else { continue }
            var name = parts[1]
            if name.hasPrefix("*") { name.removeFirst() }
            name = URL(fileURLWithPath: name).lastPathComponent
            map[name] = hash
        }
        return map
    }
}
