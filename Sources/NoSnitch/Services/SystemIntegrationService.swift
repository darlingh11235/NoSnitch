import AppKit
import CryptoKit
import Foundation
import NoSnitchCore
import Security

@MainActor
final class SystemIntegrationService {
    static let shared = SystemIntegrationService()

    private var iconCache: [String: NSImage] = [:]

    private init() {}

    func openSystemSettings(for category: PermissionCategory) {
        NSWorkspace.shared.open(category.systemSettingsURL)
    }

    func openFullDiskAccessSettings() {
        NSWorkspace.shared.open(PermissionCategory.fullDiskAccess.systemSettingsURL)
    }

    func revealAppInFinder(path: String?) {
        guard let path, FileManager.default.fileExists(atPath: path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func appIcon(bundleID: String, path: String?) -> NSImage {
        let key = path ?? bundleID
        if let cached = iconCache[key] {
            return cached
        }
        let image = Self.loadIconFromSystem(bundleID: bundleID, path: path)
        iconCache[key] = image
        return image
    }

    func prewarmIcons(entries: [(bundleID: String, path: String?)]) {
        let missing = entries.filter { iconCache[$0.path ?? $0.bundleID] == nil }
        guard !missing.isEmpty else { return }

        var uniqueKeys = Set<String>()
        let deduplicated = missing.filter { uniqueKeys.insert($0.path ?? $0.bundleID).inserted }

        Task.detached(priority: .utility) {
            var loaded: [(String, NSImage)] = []
            loaded.reserveCapacity(deduplicated.count)
            for item in deduplicated {
                let key = item.path ?? item.bundleID
                let img = Self.loadIconFromSystem(bundleID: item.bundleID, path: item.path)
                loaded.append((key, img))
            }
            await MainActor.run { [loaded] in
                for (k, img) in loaded where SystemIntegrationService.shared.iconCache[k] == nil {
                    SystemIntegrationService.shared.iconCache[k] = img
                }
            }
        }
    }

    nonisolated private static func loadIconFromSystem(bundleID: String, path: String?) -> NSImage {
        let image: NSImage
        if let path, FileManager.default.fileExists(atPath: path) {
            image = NSWorkspace.shared.icon(forFile: path)
        } else if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            image = NSWorkspace.shared.icon(forFile: appURL.path)
        } else {
            image = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil)
                ?? NSWorkspace.shared.icon(for: .applicationBundle)
        }
        image.size = NSSize(width: 32, height: 32)
        return image
    }

    // MARK: - Launch At Login (LaunchAgent — works cleanly without Developer ID signing)

    private var launchAgentPath: String {
        NSHomeDirectory() + "/Library/LaunchAgents/com.nosnitch.app.plist"
    }

    func isLaunchAtLoginEnabled() -> Bool {
        FileManager.default.fileExists(atPath: launchAgentPath)
    }

    func setLaunchAtLogin(enabled: Bool) throws {
        let fm = FileManager.default
        if !enabled {
            if fm.fileExists(atPath: launchAgentPath) {
                try fm.removeItem(atPath: launchAgentPath)
            }
            return
        }

        let execPath = Bundle.main.executablePath ?? ProcessInfo.processInfo.arguments[0]
        let dir = (launchAgentPath as NSString).deletingLastPathComponent
        try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)

        let plist: [String: Any] = [
            "Label": "com.nosnitch.app",
            "ProgramArguments": [execPath, "--background"],
            "RunAtLoad": true,
            "KeepAlive": false,
            "ProcessType": "Interactive",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: URL(fileURLWithPath: launchAgentPath), options: .atomic)
    }

    // MARK: - Optional Privileged Helper Installer (LaunchDaemon)

    func isPrivilegedHelperInstalled() -> Bool {
        FileManager.default.fileExists(atPath: HelperConstants.daemonPlistPath)
            && FileManager.default.fileExists(atPath: HelperConstants.installedHelperBinaryPath)
    }

    func bundledHelperBinaryPath() -> String? {
        // Strictly resolve inside the signed .app bundle; never fall back to untrusted argv[0].
        let bundleRoot = Bundle.main.bundleURL.resolvingSymlinksInPath().path
        let candidate = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Helpers/NoSnitchHelper")
            .resolvingSymlinksInPath().path
        guard candidate.hasPrefix(bundleRoot + "/"),
              FileManager.default.isExecutableFile(atPath: candidate)
        else { return nil }
        return candidate
    }

    private nonisolated static func verifyAndHashHelper(at path: String) -> Result<String, Error> {
        let url = URL(fileURLWithPath: path)

        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode) == errSecSuccess,
              let staticCode
        else {
            return .failure(NSError(
                domain: "NoSnitch",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "无法读取特权助手的代码签名对象。"]
            ))
        }

        let validityFlags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures)
        guard SecStaticCodeCheckValidity(staticCode, validityFlags, nil) == errSecSuccess else {
            return .failure(NSError(
                domain: "NoSnitch",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "特权助手代码签名校验失败，已中止安装。"]
            ))
        }

        var infoCF: CFDictionary?
        let infoFlags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(staticCode, infoFlags, &infoCF) == errSecSuccess,
              let info = infoCF as? [String: Any],
              let identifier = info[kSecCodeInfoIdentifier as String] as? String,
              identifier == HelperConstants.daemonLabel
        else {
            return .failure(NSError(
                domain: "NoSnitch",
                code: 4,
                userInfo: [NSLocalizedDescriptionKey: "特权助手签名标识符不匹配（需为 \(HelperConstants.daemonLabel)），请重新执行构建脚本打包。"]
            ))
        }

        do {
            let data = try Data(contentsOf: url)
            let digest = SHA256.hash(data: data)
            let hex = digest.map { String(format: "%02x", $0) }.joined()
            return .success(hex)
        } catch {
            return .failure(error)
        }
    }

    func installPrivilegedHelper() async -> Result<String, Error> {
        guard let sourceBinary = bundledHelperBinaryPath() else {
            return .failure(NSError(
                domain: "NoSnitch",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "未找到应用包内的 NoSnitchHelper 可执行文件，请先使用构建脚本打包 No Snitch.app。"]
            ))
        }

        let hashResult = await Task.detached(priority: .userInitiated) {
            Self.verifyAndHashHelper(at: sourceBinary)
        }.value

        let expectedSHA256: String
        switch hashResult {
        case .success(let hex):
            expectedSHA256 = hex
        case .failure(let err):
            return .failure(err)
        }

        let escapedSrc = Self.shellEscape(sourceBinary)
        let dstBin = HelperConstants.installedHelperBinaryPath
        let dstPlist = HelperConstants.daemonPlistPath
        let label = HelperConstants.daemonLabel

        // Copy helper to a root-owned staging file, verify exact SHA-256 + codesign BEFORE moving into place,
        // and write the LaunchDaemon plist directly as root via heredoc (eliminating $TMPDIR TOCTOU).
        let script = """
        set -e
        mkdir -p /Library/PrivilegedHelperTools /Library/LaunchDaemons
        STAGING_BIN="/Library/PrivilegedHelperTools/.NoSnitchHelper.staging.$$"
        STAGING_PLIST="/Library/LaunchDaemons/.com.nosnitch.helper.plist.staging.$$"
        trap 'rm -f "$STAGING_BIN" "$STAGING_PLIST"' EXIT
        cp -f \(escapedSrc) "$STAGING_BIN"
        chown root:wheel "$STAGING_BIN"
        chmod 755 "$STAGING_BIN"
        ACTUAL_SHA=$(/usr/bin/shasum -a 256 "$STAGING_BIN" | /usr/bin/awk '{print $1}')
        if [ "$ACTUAL_SHA" != "\(expectedSHA256)" ]; then
            echo "Helper SHA-256 verification failed" >&2
            exit 1
        fi
        /usr/bin/codesign --verify --strict "$STAGING_BIN"
        mv -f "$STAGING_BIN" \(dstBin)
        cat <<'NOSNITCH_PLIST' > "$STAGING_PLIST"
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(label)</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(dstBin)</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>KeepAlive</key>
            <dict>
                <key>SuccessfulExit</key>
                <false/>
            </dict>
            <key>ThrottleInterval</key>
            <integer>15</integer>
            <key>ProcessType</key>
            <string>Background</string>
            <key>LowPriorityIO</key>
            <true/>
            <key>StandardErrorPath</key>
            <string>/var/log/nosnitch-helper.err.log</string>
        </dict>
        </plist>
        NOSNITCH_PLIST
        chown root:wheel "$STAGING_PLIST"
        chmod 644 "$STAGING_PLIST"
        mv -f "$STAGING_PLIST" \(dstPlist)
        (launchctl bootout system/\(label) 2>/dev/null || true)
        launchctl bootstrap system \(dstPlist)
        """

        return await Self.runAdminShellScriptAsync(
            script,
            successMessage: "特权助手已通过签名与哈希校验并启动。若需读取系统级 TCC.db，请同时在“完全磁盘访问权限”中添加 /Library/PrivilegedHelperTools/NoSnitchHelper。"
        )
    }

    func uninstallPrivilegedHelper() async -> Result<String, Error> {
        let label = HelperConstants.daemonLabel
        let dstBin = HelperConstants.installedHelperBinaryPath
        let dstPlist = HelperConstants.daemonPlistPath
        let sock = HelperConstants.socketPath

        let script = """
        (launchctl bootout system/\(label) 2>/dev/null || true) && \
        rm -f \(dstPlist) \(dstBin) \(sock)
        """
        return await Self.runAdminShellScriptAsync(
            script,
            successMessage: "特权助手已彻底卸载，已切换回普通用户态监听模式。"
        )
    }

    private nonisolated static func runAdminShellScriptAsync(
        _ shellCommand: String,
        successMessage: String
    ) async -> Result<String, Error> {
        await Task.detached(priority: .userInitiated) {
            let appleScriptEscaped = shellCommand
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            let appleScript = "do shell script \"\(appleScriptEscaped)\" with administrator privileges"

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", appleScript]

            let errPipe = Pipe()
            proc.standardError = errPipe

            do {
                try proc.run()
                proc.waitUntilExit()
                if proc.terminationStatus == 0 {
                    return .success(successMessage)
                } else {
                    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                    let errStr = String(data: errData, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? "管理员授权取消或执行失败"
                    return .failure(NSError(
                        domain: "NoSnitch",
                        code: Int(proc.terminationStatus),
                        userInfo: [NSLocalizedDescriptionKey: errStr]
                    ))
                }
            } catch {
                return .failure(error)
            }
        }.value
    }

    private nonisolated static func shellEscape(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func cpuBrandString() -> String {
        var size: size_t = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        guard size > 0 else { return "Apple Silicon" }
        var buf = [CChar](repeating: 0, count: size)
        sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0)
        let bytes = buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
