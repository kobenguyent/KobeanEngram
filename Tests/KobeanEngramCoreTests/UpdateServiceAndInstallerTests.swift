import Foundation
import Testing
@testable import KobeanEngramCore

@Suite("GitHub Releases Auto-Updater and Self-Installer")
struct UpdateServiceAndInstallerTests {

    @Test("SemanticVersion parses tags, prereleases, and compares accurately")
    func semanticVersionParsingAndOrdering() {
        let v100 = SemanticVersion(parsing: "v1.0.0")
        let v101 = SemanticVersion(parsing: "1.0.1")
        let v110 = SemanticVersion(parsing: "v1.1.0")
        let v110Beta = SemanticVersion(parsing: "v1.1.0-beta.1")
        let v200 = SemanticVersion(parsing: "2.0.0+build.42")

        #expect(v100 != nil && v101 != nil && v110 != nil && v110Beta != nil && v200 != nil)
        #expect(v100! < v101!)
        #expect(v101! < v110Beta!)
        #expect(v110Beta! < v110!)
        #expect(v110! < v200!)
        #expect(SemanticVersion(parsing: "not-a-version") == nil)
    }

    @Test("GitHubRelease prefers universal ZIP for silent self-updates and parses SHA256SUMS.txt")
    func preferredMacOSAssetAndChecksumParsing() {
        let zipAsset = GitHubReleaseAsset(
            id: 1,
            name: "KobeanEngram-1.2.0-macOS-universal.zip",
            contentType: "application/zip",
            size: 12_000_000,
            browserDownloadURL: URL(string: "https://example.com/app.zip")!
        )
        let dmgAsset = GitHubReleaseAsset(
            id: 2,
            name: "KobeanEngram-1.2.0-macOS-universal.dmg",
            contentType: "application/x-apple-diskimage",
            size: 13_000_000,
            browserDownloadURL: URL(string: "https://example.com/app.dmg")!
        )
        let shaAsset = GitHubReleaseAsset(
            id: 3,
            name: "SHA256SUMS.txt",
            contentType: "text/plain",
            size: 200,
            browserDownloadURL: URL(string: "https://example.com/SHA256SUMS.txt")!
        )

        let release = GitHubRelease(
            id: 10,
            tagName: "v1.2.0",
            name: "KobeanEngram v1.2.0",
            body: "Release notes",
            htmlURL: URL(string: "https://github.com/kobenguyent/KobeanEngram/releases/tag/v1.2.0")!,
            draft: false,
            prerelease: false,
            publishedAt: "2026-12-14T00:00:00Z",
            assets: [dmgAsset, shaAsset, zipAsset]
        )

        #expect(release.preferredMacOSAsset()?.id == zipAsset.id)
        #expect(release.checksumAsset?.id == shaAsset.id)

        let sumsText = """
        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa  KobeanEngram-1.2.0-macOS-universal.dmg
        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb  KobeanEngram-1.2.0-macOS-universal.zip
        """
        let map = GitHubRelease.parseSHA256Sums(sumsText)
        #expect(map["KobeanEngram-1.2.0-macOS-universal.zip"] == String(repeating: "b", count: 64))
        #expect(map["KobeanEngram-1.2.0-macOS-universal.dmg"] == String(repeating: "a", count: 64))
    }

    @Test("UpdateInstaller generates valid self-replacement scripts for ZIP and DMG and rejects unknown archives")
    func updateInstallerScriptGenerationForZipAndDmg() throws {
        let zipPlan = UpdateInstallPlan(
            downloadedAssetURL: URL(fileURLWithPath: "/tmp/KobeanEngram-1.2.0-macOS-universal.zip"),
            currentPID: 99999,
            mode: .replaceAndRelaunch(targetAppURL: URL(fileURLWithPath: "/Applications/KobeanEngram.app"))
        )
        let zipScript = try UpdateInstaller.buildInstallScript(plan: zipPlan, selfScriptPath: "/tmp/self.sh")
        #expect(zipScript.contains("ditto -x -k"))
        #expect(zipScript.contains("xattr -cr"))
        #expect(zipScript.contains("open -n \"$TARGET_APP\""))
        #expect(zipScript.contains("kill -0 \"$PID\""))

        let dmgPlan = UpdateInstallPlan(
            downloadedAssetURL: URL(fileURLWithPath: "/tmp/KobeanEngram-1.2.0-macOS-universal.dmg"),
            currentPID: 99999,
            mode: .replaceAndRelaunch(targetAppURL: URL(fileURLWithPath: "/Applications/KobeanEngram.app"))
        )
        let dmgScript = try UpdateInstaller.buildInstallScript(plan: dmgPlan, selfScriptPath: "/tmp/self.sh")
        #expect(dmgScript.contains("hdiutil attach"))
        #expect(dmgScript.contains("hdiutil detach"))

        let badPlan = UpdateInstallPlan(
            downloadedAssetURL: URL(fileURLWithPath: "/tmp/release.tar.gz"),
            currentPID: 99999,
            mode: .openArtifactAndQuit
        )
        #expect(throws: Error.self) {
            _ = try UpdateInstaller.buildInstallScript(plan: badPlan, selfScriptPath: "/tmp/self.sh")
        }
    }
}
