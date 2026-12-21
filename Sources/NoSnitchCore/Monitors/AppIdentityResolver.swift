import AppKit
import Darwin
import Foundation
import os
import Security

public struct ResolvedAppIdentity: Sendable, Equatable {
    public let bundleID: String
    public let appName: String
    public let appPath: String?
    public let isSystemProcess: Bool

    public init(bundleID: String, appName: String, appPath: String?, isSystemProcess: Bool) {
        self.bundleID = bundleID
        self.appName = appName
        self.appPath = appPath
        self.isSystemProcess = isSystemProcess
    }
}

public actor AppIdentityResolver {
    public static let shared = AppIdentityResolver()

    private var bundleCache: [String: ResolvedAppIdentity] = [:]
    private var pathCache: [String: ResolvedAppIdentity] = [:]

    public init() {}

    public func resolve(pid: Int32) -> ResolvedAppIdentity {
        let execPath = Self.executablePath(for: pid)

        if let runningApp = NSRunningApplication(processIdentifier: pid) {
            let bundleID = runningApp.bundleIdentifier ?? execPath ?? "pid.\(pid)"
            let bundlePath = runningApp.bundleURL?.path ?? execPath
            let name = runningApp.localizedName
                ?? Self.displayName(fromPath: bundlePath)
                ?? Self.displayName(fromBundleID: bundleID)
            let isSys = Self.classifyAsSystem(bundleID: bundleID, path: bundlePath)
            let identity = ResolvedAppIdentity(
                bundleID: bundleID,
                appName: name,
                appPath: bundlePath,
                isSystemProcess: isSys
            )
            bundleCache[bundleID] = identity
            return identity
        }

        if let execPath {
            return resolve(path: execPath, fallbackBundleID: nil)
        }

        return ResolvedAppIdentity(
            bundleID: "pid.\(pid)",
            appName: "PID \(pid)",
            appPath: nil,
            isSystemProcess: false
        )
    }

    public func resolve(clientIdentifier: String) -> ResolvedAppIdentity {
        let trimmed = clientIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return ResolvedAppIdentity(bundleID: "unknown", appName: "未知应用", appPath: nil, isSystemProcess: false)
        }

        if let cached = bundleCache[trimmed] {
            return cached
        }

        if trimmed.hasPrefix("/") {
            return resolve(path: trimmed, fallbackBundleID: nil)
        }

        let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: trimmed)
        let appPath = appURL?.path
        let appName = Self.displayName(fromAppURL: appURL)
            ?? Self.displayName(fromBundleID: trimmed)
        let isSys = Self.classifyAsSystem(bundleID: trimmed, path: appPath)

        let identity = ResolvedAppIdentity(
            bundleID: trimmed,
            appName: appName,
            appPath: appPath,
            isSystemProcess: isSys
        )
        bundleCache[trimmed] = identity
        return identity
    }

    public func resolve(path: String, fallbackBundleID: String?) -> ResolvedAppIdentity {
        if let cached = pathCache[path] {
            return cached
        }

        let appBundlePath = Self.enclosingAppBundlePath(for: path)
        let resolvedPath = appBundlePath ?? path
        var bundleID = fallbackBundleID
        var appName: String?

        if let bundlePath = appBundlePath, let bundle = Bundle(path: bundlePath) {
            bundleID = bundleID ?? bundle.bundleIdentifier
            appName = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
        }

        let finalBundleID = bundleID ?? resolvedPath
        let finalName = appName
            ?? Self.displayName(fromPath: resolvedPath)
            ?? Self.displayName(fromBundleID: finalBundleID)
        let isSys = Self.classifyAsSystem(bundleID: finalBundleID, path: resolvedPath)

        let identity = ResolvedAppIdentity(
            bundleID: finalBundleID,
            appName: finalName,
            appPath: resolvedPath,
            isSystemProcess: isSys
        )
        pathCache[path] = identity
        bundleCache[finalBundleID] = identity
        return identity
    }

    private static let appleSignCache = OSAllocatedUnfairLock<[String: Bool]>(initialState: [:])
    private nonisolated(unsafe) static let applePlatformRequirement: SecRequirement? = {
        var req: SecRequirement?
        guard SecRequirementCreateWithString("anchor apple" as CFString, [], &req) == errSecSuccess else {
            return nil
        }
        return req
    }()

    /// Verifies cryptographic Apple platform signature (`anchor apple`) for an on-disk binary or app bundle.
    /// Defeats third-party apps that spoof `CFBundleIdentifier = com.apple.*` to evade default audit views/alerts.
    public nonisolated static func isApplePlatformSigned(path: String) -> Bool {
        if let cached = appleSignCache.withLock({ $0[path] }) {
            return cached
        }
        let url = URL(fileURLWithPath: path)
        var staticCode: SecStaticCode?
        var verified = false
        if let req = applePlatformRequirement,
           SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode) == errSecSuccess,
           let staticCode
        {
            verified = (SecStaticCodeCheckValidity(staticCode, [], req) == errSecSuccess)
        }
        let result = verified
        appleSignCache.withLock { cache in
            if cache.count > 512 { cache.removeAll(keepingCapacity: true) }
            cache[path] = result
        }
        return result
    }

    public nonisolated static func classifyAsSystem(bundleID: String, path: String?) -> Bool {
        // 1. SIP-protected system locations are unconditionally trusted Apple system components
        if let path, !path.isEmpty {
            if path.hasPrefix("/System/")
                || path.hasPrefix("/usr/libexec/")
                || path.hasPrefix("/usr/sbin/")
                || path.hasPrefix("/sbin/")
                || path.hasPrefix("/Library/Apple/")
            {
                return true
            }
            // 2. Any binary/bundle outside SIP paths MUST pass cryptographic `anchor apple` verification.
            // A third-party app named `com.apple.*` in /Applications or /tmp will return false here!
            return isApplePlatformSigned(path: path)
        }

        // 3. No path provided (e.g., virtual TCC identifier): if installed on disk, verify its signature!
        let lowerID = bundleID.lowercased()
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return classifyAsSystem(bundleID: bundleID, path: appURL.path)
        }

        // 4. Fallback only for well-known unbundled Apple system daemons or unresolvable com.apple.* virtual IDs
        let knownSystemDaemons: Set<String> = [
            "tccd", "locationd", "coreaudiod", "avconferenced", "controlcenter",
            "windowserver", "screencaptureui", "replayd", "cameracaptured",
            "cmioextension", "audiomxd", "callservicesd", "siri", "assistantd",
            "spotlight", "mds", "mds_stores", "finder", "dock", "loginwindow",
        ]
        if knownSystemDaemons.contains(lowerID) {
            return true
        }
        if lowerID.hasPrefix("com.apple.") || lowerID == "apple" {
            return true
        }
        return false
    }

    public nonisolated static func executablePath(for pid: Int32) -> String? {
        guard pid > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        let bytes = buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }

    private nonisolated static func enclosingAppBundlePath(for path: String) -> String? {
        let nsPath = path as NSString
        let components = nsPath.pathComponents
        for (idx, comp) in components.enumerated() where comp.hasSuffix(".app") {
            return NSString.path(withComponents: Array(components.prefix(idx + 1)))
        }
        return nil
    }

    private nonisolated static func displayName(fromAppURL url: URL?) -> String? {
        guard let url else { return nil }
        if let bundle = Bundle(url: url) {
            if let display = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, !display.isEmpty {
                return display
            }
            if let name = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String, !name.isEmpty {
                return name
            }
        }
        return displayName(fromPath: url.path)
    }

    private nonisolated static func displayName(fromPath path: String?) -> String? {
        guard let path, !path.isEmpty else { return nil }
        let last = (path as NSString).lastPathComponent
        if last.hasSuffix(".app") {
            return String(last.dropLast(4))
        }
        return last.isEmpty ? nil : last
    }

    private nonisolated static func displayName(fromBundleID bundleID: String) -> String {
        if bundleID.contains("/") {
            return displayName(fromPath: bundleID) ?? bundleID
        }
        let parts = bundleID.split(separator: ".")
        if let last = parts.last, !last.isEmpty {
            return String(last)
        }
        return bundleID
    }
}
