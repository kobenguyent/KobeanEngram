import Foundation

public enum UpdateInstallMode: Equatable, Sendable {
    case replaceAndRelaunch(targetAppURL: URL)
    case openArtifactAndQuit
}

public struct UpdateInstallPlan: Equatable, Sendable {
    public let downloadedAssetURL: URL
    public let currentPID: Int32
    public let mode: UpdateInstallMode
    public let appBundleName: String

    public init(
        downloadedAssetURL: URL,
        currentPID: Int32 = ProcessInfo.processInfo.processIdentifier,
        mode: UpdateInstallMode,
        appBundleName: String = "KobeanEngram.app"
    ) {
        self.downloadedAssetURL = downloadedAssetURL
        self.currentPID = currentPID
        self.mode = mode
        self.appBundleName = appBundleName
    }
}

public enum UpdateInstallerError: LocalizedError, Sendable {
    case assetNotFound(String)
    case unsupportedArchive(String)
    case failedToLaunchHelper(String)

    public var errorDescription: String? {
        switch self {
        case .assetNotFound(let path):
            return "Downloaded update artifact not found at \(path)."
        case .unsupportedArchive(let name):
            return "Unsupported update package format: \(name). Expected .zip or .dmg."
        case .failedToLaunchHelper(let reason):
            return "Failed to launch detached update installer: \(reason)"
        }
    }
}

/// Installs a downloaded `.zip` or `.dmg` release by spawning a detached macOS helper script.
/// After `launchDetachedInstaller` succeeds, the caller terminates the current app (`NSApp.terminate(nil)`)
/// so the helper can atomically swap `KobeanEngram.app` and relaunch the updated version!
public enum UpdateInstaller {

    public static func currentAppBundleURL(bundle: Bundle = .main) -> URL? {
        let url = bundle.bundleURL
        guard url.pathExtension.lowercased() == "app" else { return nil }
        return url
    }

    public static func makeDefaultPlan(downloadedAssetURL: URL) -> UpdateInstallPlan {
        if let appURL = currentAppBundleURL() {
            return UpdateInstallPlan(
                downloadedAssetURL: downloadedAssetURL,
                mode: .replaceAndRelaunch(targetAppURL: appURL)
            )
        }
        return UpdateInstallPlan(
            downloadedAssetURL: downloadedAssetURL,
            mode: .openArtifactAndQuit
        )
    }

    public static func buildInstallScript(
        plan: UpdateInstallPlan,
        selfScriptPath: String
    ) throws -> String {
        let ext = plan.downloadedAssetURL.pathExtension.lowercased()
        guard ext == "zip" || ext == "dmg" else {
            throw UpdateInstallerError.unsupportedArchive(plan.downloadedAssetURL.lastPathComponent)
        }

        let escapedAsset = shellQuote(plan.downloadedAssetURL.path)
        let escapedSelf = shellQuote(selfScriptPath)
        let escapedBundleName = shellQuote(plan.appBundleName)

        let waitSnippet = """
        #!/usr/bin/env bash
        set -euo pipefail

        PID=\(plan.currentPID)
        ASSET=\(escapedAsset)
        SELF_SCRIPT=\(escapedSelf)
        BUNDLE_NAME=\(escapedBundleName)

        # Wait up to 30 seconds for the current KobeanEngram process to exit cleanly
        for _ in $(seq 1 150); do
          if ! kill -0 "$PID" 2>/dev/null; then
            break
          fi
          sleep 0.2
        done
        sleep 0.4
        """

        switch plan.mode {
        case .openArtifactAndQuit:
            return """
            \(waitSnippet)

            open "$ASSET"
            rm -f "$SELF_SCRIPT"
            """

        case .replaceAndRelaunch(let targetAppURL):
            let escapedTarget = shellQuote(targetAppURL.path)
            let extractBlock: String
            if ext == "dmg" {
                extractBlock = """
                MOUNT_DIR="$WORK_DIR/mnt"
                mkdir -p "$MOUNT_DIR"
                hdiutil attach -nobrowse -readonly -mountpoint "$MOUNT_DIR" "$ASSET" >/dev/null
                SRC_APP="$(find "$MOUNT_DIR" -maxdepth 2 -name "$BUNDLE_NAME" -type d | head -n 1 || true)"
                if [[ -z "$SRC_APP" ]]; then
                  SRC_APP="$(find "$MOUNT_DIR" -maxdepth 2 -name "*.app" -type d | head -n 1 || true)"
                fi
                if [[ -z "$SRC_APP" ]]; then
                  hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach "$MOUNT_DIR" -force -quiet || true
                  open "$ASSET"
                  exit 1
                fi
                ditto "$SRC_APP" "$STAGED_APP"
                hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach "$MOUNT_DIR" -force -quiet || true
                """
            } else {
                extractBlock = """
                EXTRACT_DIR="$WORK_DIR/extracted"
                mkdir -p "$EXTRACT_DIR"
                ditto -x -k "$ASSET" "$EXTRACT_DIR"
                SRC_APP="$(find "$EXTRACT_DIR" -maxdepth 3 -name "$BUNDLE_NAME" -type d | head -n 1 || true)"
                if [[ -z "$SRC_APP" ]]; then
                  SRC_APP="$(find "$EXTRACT_DIR" -maxdepth 3 -name "*.app" -type d | head -n 1 || true)"
                fi
                if [[ -z "$SRC_APP" ]]; then
                  open "$ASSET"
                  exit 1
                fi
                ditto "$SRC_APP" "$STAGED_APP"
                """
            }

            return """
            \(waitSnippet)

            TARGET_APP=\(escapedTarget)
            TARGET_DIR="$(dirname "$TARGET_APP")"
            WORK_DIR="$(mktemp -d /tmp/kobeanengram-update-XXXXXX)"
            STAGED_APP="$WORK_DIR/$BUNDLE_NAME"

            cleanup() {
              rm -rf "$WORK_DIR" "$SELF_SCRIPT"
            }
            trap cleanup EXIT

            \(extractBlock)

            # Strip Gatekeeper quarantine flags from downloaded ad-hoc / unsigned build
            xattr -cr "$STAGED_APP" 2>/dev/null || true

            if [[ -w "$TARGET_DIR" && ( ! -e "$TARGET_APP" || -w "$TARGET_APP" ) ]]; then
              BACKUP_APP="$WORK_DIR/backup.app"
              if [[ -e "$TARGET_APP" ]]; then
                mv "$TARGET_APP" "$BACKUP_APP"
              fi
              if ! ditto "$STAGED_APP" "$TARGET_APP"; then
                if [[ -e "$BACKUP_APP" ]]; then
                  mv "$BACKUP_APP" "$TARGET_APP"
                fi
                open "$ASSET" 2>/dev/null || true
                exit 1
              fi
              xattr -cr "$TARGET_APP" 2>/dev/null || true
            else
              # Target folder (e.g. /Applications) requires elevated privileges
              if ! osascript - "$STAGED_APP" "$TARGET_APP" <<'APPLESCRIPT'
            on run argv
              set srcApp to item 1 of argv
              set dstApp to item 2 of argv
              set cmd to "rm -rf " & quoted form of dstApp & " && ditto " & quoted form of srcApp & " " & quoted form of dstApp & " && xattr -cr " & quoted form of dstApp
              do shell script cmd with administrator privileges
            end run
            APPLESCRIPT
              then
                open "$ASSET" 2>/dev/null || true
                exit 1
              fi
            fi

            open -n "$TARGET_APP" || open "$TARGET_APP"
            """
        }
    }

    public static func launchDetachedInstaller(plan: UpdateInstallPlan) throws {
        guard FileManager.default.fileExists(atPath: plan.downloadedAssetURL.path) else {
            throw UpdateInstallerError.assetNotFound(plan.downloadedAssetURL.path)
        }

        let scriptURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("kobeanengram-install-\(UUID().uuidString).sh")
        let script = try buildInstallScript(plan: plan, selfScriptPath: scriptURL.path)
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let logURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("kobeanengram-updater.log")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [
            "-c",
            "nohup /bin/bash \(shellQuote(scriptURL.path)) </dev/null >\(shellQuote(logURL.path)) 2>&1 &"
        ]

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw UpdateInstallerError.failedToLaunchHelper(error.localizedDescription)
        }
    }

    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }
}
