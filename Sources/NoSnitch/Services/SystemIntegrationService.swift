import AppKit
import Foundation
import NoSnitchCore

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
        let candidates: [String] = [
            Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/NoSnitchHelper").path,
            URL(fileURLWithPath: ProcessInfo.processInfo.arguments[0])
                .deletingLastPathComponent()
                .appendingPathComponent("NoSnitchHelper").path,
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func installPrivilegedHelper() -> Result<String, Error> {
        guard let sourceBinary = bundledHelperBinaryPath() else {
            return .failure(NSError(
                domain: "NoSnitch",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "未找到 NoSnitchHelper 可执行文件，请先使用构建脚本打包 No Snitch.app。"]
            ))
        }

        let plistContent = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(HelperConstants.daemonLabel)</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(HelperConstants.installedHelperBinaryPath)</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>KeepAlive</key>
            <true/>
            <key>ProcessType</key>
            <string>Background</string>
            <key>LowPriorityIO</key>
            <true/>
            <key>StandardErrorPath</key>
            <string>/var/log/nosnitch-helper.err.log</string>
        </dict>
        </plist>
        """

        let tmpPlist = FileManager.default.temporaryDirectory
            .appendingPathComponent("com.nosnitch.helper.plist")
        do {
            try plistContent.write(to: tmpPlist, atomically: true, encoding: .utf8)
        } catch {
            return .failure(error)
        }

        let escapedSrc = shellEscape(sourceBinary)
        let escapedTmpPlist = shellEscape(tmpPlist.path)
        let dstBin = HelperConstants.installedHelperBinaryPath
        let dstPlist = HelperConstants.daemonPlistPath
        let label = HelperConstants.daemonLabel

        let script = """
        mkdir -p /Library/PrivilegedHelperTools /Library/LaunchDaemons && \
        cp -f \(escapedSrc) \(dstBin) && \
        chown root:wheel \(dstBin) && \
        chmod 755 \(dstBin) && \
        cp -f \(escapedTmpPlist) \(dstPlist) && \
        chown root:wheel \(dstPlist) && \
        chmod 644 \(dstPlist) && \
        (launchctl bootout system/\(label) 2>/dev/null || true) && \
        launchctl bootstrap system \(dstPlist)
        """

        return runAdminShellScript(script, successMessage: "特权助手已安装并启动。若需读取系统级 TCC.db，请同时在“完全磁盘访问权限”中添加 /Library/PrivilegedHelperTools/NoSnitchHelper。")
    }

    func uninstallPrivilegedHelper() -> Result<String, Error> {
        let label = HelperConstants.daemonLabel
        let dstBin = HelperConstants.installedHelperBinaryPath
        let dstPlist = HelperConstants.daemonPlistPath
        let sock = HelperConstants.socketPath

        let script = """
        (launchctl bootout system/\(label) 2>/dev/null || true) && \
        rm -f \(dstPlist) \(dstBin) \(sock)
        """
        return runAdminShellScript(script, successMessage: "特权助手已彻底卸载，已切换回普通用户态监听模式。")
    }

    private func runAdminShellScript(_ shellCommand: String, successMessage: String) -> Result<String, Error> {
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
    }

    private func shellEscape(_ path: String) -> String {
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
