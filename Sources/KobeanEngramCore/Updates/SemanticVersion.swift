import Foundation

public struct SemanticVersion: Comparable, Hashable, Codable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: String?

    public init(major: Int, minor: Int, patch: Int, prerelease: String? = nil) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease
    }

    public init?(parsing raw: String) {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("v") || cleaned.hasPrefix("V") {
            cleaned.removeFirst()
        }
        // Strip +build metadata if present
        if let plusIdx = cleaned.firstIndex(of: "+") {
            cleaned = String(cleaned[..<plusIdx])
        }

        let prePart: String?
        let corePart: String
        if let dashIdx = cleaned.firstIndex(of: "-") {
            corePart = String(cleaned[..<dashIdx])
            let pre = String(cleaned[cleaned.index(after: dashIdx)...])
            prePart = pre.isEmpty ? nil : pre
        } else {
            corePart = cleaned
            prePart = nil
        }

        let parts = corePart.split(separator: ".").map(String.init)
        guard !parts.isEmpty, parts.count <= 3 else { return nil }
        guard let maj = Int(parts[0]), maj >= 0 else { return nil }
        let min = parts.count > 1 ? Int(parts[1]) : 0
        let pat = parts.count > 2 ? Int(parts[2]) : 0
        guard let validMin = min, validMin >= 0, let validPat = pat, validPat >= 0 else {
            return nil
        }

        self.major = maj
        self.minor = validMin
        self.patch = validPat
        self.prerelease = prePart
    }

    public var description: String {
        if let pre = prerelease, !pre.isEmpty {
            return "\(major).\(minor).\(patch)-\(pre)"
        }
        return "\(major).\(minor).\(patch)"
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil):
            return false
        case (_?, nil):
            return true // Pre-release is lower precedence than final release
        case (nil, _?):
            return false
        case (let lp?, let rp?):
            return comparePrerelease(lp, rp) < 0
        }
    }

    private static func comparePrerelease(_ lhs: String, _ rhs: String) -> Int {
        let lParts = lhs.split(separator: ".").map(String.init)
        let rParts = rhs.split(separator: ".").map(String.init)
        let count = max(lParts.count, rParts.count)
        for i in 0..<count {
            if i >= lParts.count { return -1 }
            if i >= rParts.count { return 1 }
            let l = lParts[i]
            let r = rParts[i]
            if l == r { continue }
            if let li = Int(l), let ri = Int(r) {
                return li < ri ? -1 : 1
            }
            return l < r ? -1 : 1
        }
        return 0
    }
}
