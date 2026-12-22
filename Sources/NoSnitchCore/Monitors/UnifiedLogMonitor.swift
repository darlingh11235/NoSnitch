import Foundation
import os

public struct ParsedLogSignal: Codable, Sendable, Equatable {
    public enum SignalType: String, Codable, Sendable {
        case tccCheck
        case sensorStart
        case sensorStop
        case cameraAttribution
    }

    public let timestamp: Date
    public let signalType: SignalType
    public let category: PermissionCategory
    public let rawService: String
    public let bundleID: String?
    public let pid: Int32?
    public let processPath: String?
    public let outcome: AccessOutcome
    public let isPreflight: Bool
    public let details: String

    public init(
        timestamp: Date,
        signalType: SignalType,
        category: PermissionCategory,
        rawService: String,
        bundleID: String? = nil,
        pid: Int32? = nil,
        processPath: String? = nil,
        outcome: AccessOutcome,
        isPreflight: Bool = false,
        details: String
    ) {
        self.timestamp = timestamp
        self.signalType = signalType
        self.category = category
        self.rawService = rawService
        self.bundleID = bundleID
        self.pid = pid
        self.processPath = processPath
        self.outcome = outcome
        self.isPreflight = isPreflight
        self.details = details
    }
}

/// Correlates multi-line macOS `com.apple.TCC` transactions sharing `msgID=<pid>.<seq>`
/// (`SEND:` -> `AUTHREQ_ATTRIBUTION:` -> `AUTHREQ_CTX:` -> `AUTHREQ_SUBJECT:` -> `AUTHREQ_RESULT:`)
/// so preflight probes (`preflight=yes`) and `authValue=1 (Unknown)` are NEVER misreported as `Allowed`,
/// multiple log lines of one XPC transaction are NEVER double-counted as `×3`,
/// forged client logs without authoritative `tccd` corroboration are rejected,
/// and interactive consent popups wait up to 30 seconds for the user's verdict.
public final class TCCTransactionCorrelator: @unchecked Sendable {
    private struct PendingTransaction {
        let msgID: String
        var firstTimestamp: Date
        var rawService: String?
        var bundleID: String?
        var pid: Int32?
        var processPath: String?
        var isPreflight: Bool = false
        var seenAuthoritativeTCCD: Bool = false
        var explicitAuthValue: Int?
        var explicitOutcome: AccessOutcome?
        var lastMessageSample: String = ""
    }

    private var pending: [String: PendingTransaction] = [:]
    private var completedMsgIDs: [String: Date] = [:]

    public init() {}

    public func hasPendingTransactions() -> Bool {
        !pending.isEmpty
    }

    public func hasFastPendingTransactions() -> Bool {
        pending.values.contains { $0.isPreflight || !$0.seenAuthoritativeTCCD }
    }

    /// Consumes a single `log stream --style ndjson` line, returning any completed signals
    /// (plus any expired pending transactions).
    /// Preflight probes expire quickly (`preflightTimeout`, default 0.5s); interactive permission prompts
    /// wait up to `interactiveTimeout` (default 30s) for the user to click Allow/Deny.
    public func ingest(
        ndjsonLine: String,
        preflightTimeout: TimeInterval = 0.5,
        interactiveTimeout: TimeInterval = 30.0
    ) -> [ParsedLogSignal] {
        guard let entry = UnifiedLogParser.decodeRawEntry(ndjsonLine: ndjsonLine),
              let message = entry.eventMessage,
              !message.isEmpty
        else {
            return []
        }

        let ts = UnifiedLogParser.parseLogTimestamp(entry.timestamp) ?? Date()
        let subsystem = entry.subsystem ?? ""

        var emitted = flushExpired(
            now: ts,
            preflightTimeout: preflightTimeout,
            interactiveTimeout: interactiveTimeout
        )

        if subsystem != "com.apple.TCC" {
            if let direct = UnifiedLogParser.parseDecodedEntry(entry, timestamp: ts) {
                emitted.append(direct)
            }
            return emitted
        }

        let isAuthoritativeTCCD = UnifiedLogParser.isAuthoritativeTCCDPath(entry.processImagePath)

        // Check if this TCC message belongs to a multi-line `msgID=<pid>.<seq>` transaction
        guard let msgID = UnifiedLogParser.firstMatch(in: message, pattern: #"msgID=([0-9]+\.[0-9]+)"#, group: 1) else {
            // Single-line TCC events without msgID are only accepted from authoritative SIP-protected tccd
            if isAuthoritativeTCCD, let single = UnifiedLogParser.parseTCCMessage(message, entry: entry, timestamp: ts) {
                emitted.append(single)
            }
            return emitted
        }

        // Ignore trailing lines (e.g. client RECV) for an already-resolved msgID
        if completedMsgIDs[msgID] != nil {
            return emitted
        }

        var tx = pending[msgID] ?? PendingTransaction(msgID: msgID, firstTimestamp: ts)
        if isAuthoritativeTCCD {
            tx.seenAuthoritativeTCCD = true
        }
        if tx.lastMessageSample.isEmpty || (isAuthoritativeTCCD && (message.contains("AUTHREQ_CTX") || message.contains("AUTHREQ_RESULT"))) {
            tx.lastMessageSample = message
        }

        // 1. Extract service name (`kTCCService...`)
        if tx.rawService == nil,
           let svc = UnifiedLogParser.firstMatch(in: message, pattern: #"kTCCService[A-Za-z0-9_]+"#)
        {
            tx.rawService = svc
        }

        // 2. Detect preflight / silent status probe (`preflight=yes`, `query=1`, `TCCAccessPreflight`, `preflight_unknown`)
        if UnifiedLogParser.messageIndicatesPreflight(message) {
            tx.isPreflight = true
        }

        // 3. Extract calling client attribution (preferring authoritative tccd `accessing=`/`subject=`)
        if isAuthoritativeTCCD {
            if let authoritativeBundle = UnifiedLogParser.extractBundleID(from: message)
                ?? UnifiedLogParser.extractSubjectBundleID(from: message)
            {
                tx.bundleID = authoritativeBundle
            }
            if let authoritativePID = UnifiedLogParser.extractPID(from: message) {
                tx.pid = authoritativePID
            } else if tx.pid == nil {
                tx.pid = UnifiedLogParser.extractClientPIDFromMsgID(msgID)
            }
            if let authoritativePath = UnifiedLogParser.extractPath(from: message) {
                tx.processPath = authoritativePath
            }
        } else {
            // Non-tccd client SEND line can seed metadata while waiting for tccd, never override tccd
            if tx.bundleID == nil {
                tx.bundleID = UnifiedLogParser.extractBundleID(from: message)
            }
            if tx.pid == nil {
                tx.pid = entry.processID ?? UnifiedLogParser.extractClientPIDFromMsgID(msgID)
            }
            if tx.processPath == nil {
                tx.processPath = entry.processImagePath
            }
        }

        // 4. ONLY trust `authValue` / outcome verdicts emitted by SIP-protected `tccd`!
        if isAuthoritativeTCCD, let (outcome, authVal) = UnifiedLogParser.extractExplicitTCCOutcome(from: message) {
            tx.explicitOutcome = outcome
            if let authVal {
                tx.explicitAuthValue = authVal
            }
        }

        // Emit immediately once authoritative tccd confirms BOTH the service AND the verdict (plus client identity)
        if tx.seenAuthoritativeTCCD,
           tx.explicitOutcome != nil,
           tx.rawService != nil,
           (tx.bundleID != nil || tx.pid != nil || tx.processPath != nil)
        {
            if let sig = finalize(tx) {
                emitted.append(sig)
            }
            pending.removeValue(forKey: msgID)
            recordCompleted(msgID: msgID, at: ts)
        } else {
            pending[msgID] = tx
            if pending.count > 512 {
                // Evict oldest uncorroborated entries to prevent unbounded memory growth
                let sortedKeys = pending.sorted { $0.value.firstTimestamp < $1.value.firstTimestamp }.map(\.key)
                for key in sortedKeys.prefix(pending.count - 256) {
                    pending.removeValue(forKey: key)
                }
            }
        }

        return emitted
    }

    public func flushExpired(
        now: Date = Date(),
        preflightTimeout: TimeInterval = 0.5,
        interactiveTimeout: TimeInterval = 30.0
    ) -> [ParsedLogSignal] {
        guard !pending.isEmpty else { return [] }
        var flushed: [ParsedLogSignal] = []
        var keysToRemove: [String] = []

        for (msgID, tx) in pending {
            let age = now.timeIntervalSince(tx.firstTimestamp)
            // Uncorroborated client SEND lines expire quickly and are discarded (anti-spoofing)
            if !tx.seenAuthoritativeTCCD {
                if age >= preflightTimeout {
                    keysToRemove.append(msgID)
                }
                continue
            }

            let limit = tx.isPreflight ? preflightTimeout : interactiveTimeout
            if age >= limit {
                keysToRemove.append(msgID)
                if let sig = finalize(tx) {
                    flushed.append(sig)
                }
                // Only mark preflight / explicitly resolved transactions as completed;
                // leave interactive timed-out msgIDs unblocked in case a late AUTHREQ_RESULT arrives.
                if tx.isPreflight || tx.explicitOutcome != nil {
                    recordCompleted(msgID: msgID, at: now)
                }
            }
        }

        for k in keysToRemove {
            pending.removeValue(forKey: k)
        }
        return flushed.sorted { $0.timestamp < $1.timestamp }
    }

    private func finalize(_ tx: PendingTransaction) -> ParsedLogSignal? {
        guard tx.seenAuthoritativeTCCD else { return nil }
        guard let service = tx.rawService else { return nil }
        guard tx.bundleID != nil || tx.pid != nil || tx.processPath != nil else { return nil }

        let category = PermissionCategory.fromTCCService(service)
        // CRITICAL: Never fabricate `.allowed` when `AUTHREQ_RESULT` was absent or `authValue == 1`!
        let outcome = tx.explicitOutcome ?? .unknown
        let effectivePreflight = tx.isPreflight || (tx.explicitAuthValue == 1)

        let signalType: ParsedLogSignal.SignalType
        if category == .camera && outcome == .allowed && !effectivePreflight {
            signalType = .cameraAttribution
        } else {
            signalType = .tccCheck
        }

        let modeTag = effectivePreflight ? "状态预检 (preflight)" : "权限请求"
        let authTag: String
        if let av = tx.explicitAuthValue {
            authTag = "authValue=\(av) (\(outcome.displayName))"
        } else {
            authTag = outcome.displayName
        }
        let summary = "[\(modeTag)] msgID=\(tx.msgID) · \(service) · \(authTag)"

        return ParsedLogSignal(
            timestamp: tx.firstTimestamp,
            signalType: signalType,
            category: category,
            rawService: service,
            bundleID: tx.bundleID,
            pid: tx.pid,
            processPath: tx.processPath,
            outcome: outcome,
            isPreflight: effectivePreflight,
            details: summary
        )
    }

    private func recordCompleted(msgID: String, at date: Date) {
        completedMsgIDs[msgID] = date
        if completedMsgIDs.count > 512 {
            let cutoff = date.addingTimeInterval(-60)
            completedMsgIDs = completedMsgIDs.filter { $0.value >= cutoff }
        }
    }
}

/// Pure, unit-testable parser for macOS `log stream --style ndjson` entries.
/// Caches all compiled regexes and DateFormatters thread-safely for low-power E-core execution.
public struct UnifiedLogParser: Sendable {
    public static let streamPredicate: String = [
        #"subsystem == "com.apple.TCC""#,
        #"subsystem == "com.apple.locationd""#,
        #"subsystem == "com.apple.controlcenter""#,
        #"subsystem == "com.apple.cmio""#,
        #"subsystem == "com.apple.SkyLight""#,
        #"subsystem == "com.apple.screencapturekit""#,
        #"process == "avconferenced""#,
        #"process == "replayd""#,
    ].joined(separator: " OR ")

    private static let tccdPath = "/System/Library/PrivateFrameworks/TCC.framework/Support/tccd"
    private static let regexCache = OSAllocatedUnfairLock<[String: NSRegularExpression]>(initialState: [:])
    private static let dateFormatterLock = OSAllocatedUnfairLock<(DateFormatter, DateFormatter)>(initialState: {
        let micro = DateFormatter()
        micro.locale = Locale(identifier: "en_US_POSIX")
        micro.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSSZ"
        let milli = DateFormatter()
        milli.locale = Locale(identifier: "en_US_POSIX")
        milli.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSZ"
        return (micro, milli)
    }())

    struct RawLogEntry: Decodable {
        let timestamp: String?
        let subsystem: String?
        let category: String?
        let processImagePath: String?
        let processID: Int32?
        let eventMessage: String?
    }

    static func isAuthoritativeTCCDPath(_ path: String?) -> Bool {
        path == tccdPath
    }

    static func isSIPProtectedPath(_ path: String?) -> Bool {
        guard let path, !path.hasPrefix("/System/Volumes/Data/") else { return false }
        return path.hasPrefix("/System/")
            || path.hasPrefix("/usr/libexec/")
            || path.hasPrefix("/usr/sbin/")
            || path.hasPrefix("/sbin/")
            || path.hasPrefix("/Library/Apple/")
    }

    static func decodeRawEntry(ndjsonLine: String) -> RawLogEntry? {
        let trimmed = ndjsonLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.first == "{", let data = trimmed.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(RawLogEntry.self, from: data)
    }

    public static func parse(ndjsonLine: String) -> ParsedLogSignal? {
        guard let entry = decodeRawEntry(ndjsonLine: ndjsonLine) else { return nil }
        let ts = parseLogTimestamp(entry.timestamp) ?? Date()
        return parseDecodedEntry(entry, timestamp: ts)
    }

    static func parseDecodedEntry(_ entry: RawLogEntry, timestamp ts: Date) -> ParsedLogSignal? {
        guard let message = entry.eventMessage, !message.isEmpty else { return nil }
        let subsystem = entry.subsystem ?? ""
        let imagePath = entry.processImagePath

        if subsystem == "com.apple.TCC" {
            // Only accept authoritative SIP-protected tccd entries to defeat os_log spoofing
            guard isAuthoritativeTCCDPath(imagePath) else { return nil }
            return parseTCCMessage(message, entry: entry, timestamp: ts)
        }
        if subsystem == "com.apple.locationd" {
            guard imagePath == "/usr/libexec/locationd" || isSIPProtectedPath(imagePath) else { return nil }
            return parseLocationMessage(message, timestamp: ts)
        }
        if subsystem == "com.apple.screencapturekit"
            || subsystem == "com.apple.SkyLight"
            || imagePath == "/usr/libexec/replayd"
        {
            // ScreenCaptureKit also logs from inside the capturing app, so those entries can't be rejected.
            // Any process can write them, so they may only ever describe the process that emitted them.
            let isTrusted = isSIPProtectedPath(imagePath)
            if subsystem != "com.apple.screencapturekit" && !isTrusted {
                return nil
            }
            return parseScreenCaptureMessage(message, entry: entry, timestamp: ts, trustMessageAttribution: isTrusted)
        }
        if subsystem == "com.apple.controlcenter" {
            guard imagePath?.hasPrefix("/System/Library/CoreServices/ControlCenter.app/") == true else { return nil }
            return parseControlCenterMessage(message, timestamp: ts)
        }
        if subsystem == "com.apple.cmio" || imagePath == "/usr/libexec/avconferenced" {
            guard isSIPProtectedPath(imagePath) else { return nil }
            return parseCameraAttributionMessage(message, timestamp: ts)
        }
        return nil
    }

    // MARK: - Subsystem Parsers

    static func parseTCCMessage(_ message: String, entry: RawLogEntry? = nil, timestamp: Date) -> ParsedLogSignal? {
        guard let service = firstMatch(in: message, pattern: #"kTCCService[A-Za-z0-9_]+"#) else {
            return nil
        }

        let isDaemon = isAuthoritativeTCCDPath(entry?.processImagePath)
        let msgID = firstMatch(in: message, pattern: #"msgID=([0-9]+\.[0-9]+)"#, group: 1)

        let category = PermissionCategory.fromTCCService(service)
        let bundleID = extractBundleID(from: message) ?? extractSubjectBundleID(from: message)
        let pid = extractPID(from: message)
            ?? (!isDaemon ? entry?.processID : nil)
            ?? msgID.flatMap(extractClientPIDFromMsgID)
        let path = extractPath(from: message) ?? (!isDaemon ? entry?.processImagePath : nil)

        guard bundleID != nil || pid != nil || path != nil else {
            return nil
        }

        let isPreflight = messageIndicatesPreflight(message)
        let explicit = extractExplicitTCCOutcome(from: message)
        // NEVER assume `.allowed` when no explicit verdict (`authValue=2|3` or `allowed=1`) is present!
        let outcome = explicit?.0 ?? .unknown
        let effectivePreflight = isPreflight || (explicit?.1 == 1)

        let signalType: ParsedLogSignal.SignalType
        if category == .camera && outcome == .allowed && !effectivePreflight {
            signalType = .cameraAttribution
        } else {
            signalType = .tccCheck
        }

        let summary = message.count > 240 ? String(message.prefix(240)) + "…" : message
        return ParsedLogSignal(
            timestamp: timestamp,
            signalType: signalType,
            category: category,
            rawService: service,
            bundleID: bundleID,
            pid: pid,
            processPath: path,
            outcome: outcome,
            isPreflight: effectivePreflight,
            details: summary
        )
    }

    static func messageIndicatesPreflight(_ message: String) -> Bool {
        let lower = message.lowercased()
        return lower.contains("preflight=yes")
            || lower.contains("preflight=true")
            || lower.contains("preflight=1")
            || lower.contains("preflight = 1")
            || lower.contains("tccaccesspreflight")
            || lower.contains("preflight_unknown")
            || lower.contains("query=1")
    }

    static func extractExplicitTCCOutcome(from message: String) -> (AccessOutcome, Int?)? {
        if let authValStr = firstMatch(in: message, pattern: #"auth(?:_v|V)alue\s*[:=]\s*(\d+)"#, group: 1),
           let authVal = Int(authValStr)
        {
            let outcome: AccessOutcome = switch authVal {
            case 2, 3: .allowed
            case 0: .denied
            default: .unknown
            }
            return (outcome, authVal)
        }
        // Check explicit negative verdicts BEFORE positive ones so "not granted" is NEVER treated as `.allowed`!
        if matches(in: message, pattern: #"(?i)(allowed\s*=\s*0|\bnot\s+granted\b|\bungranted\b|\bdenied\b|\brejected\b)"#) {
            return (.denied, 0)
        }
        if matches(in: message, pattern: #"(?i)(allowed\s*=\s*1|\bgranted\b)"#) {
            return (.allowed, 2)
        }
        return nil
    }

    private static func parseLocationMessage(_ message: String, timestamp: Date) -> ParsedLogSignal? {
        let lower = message.lowercased()
        let isStart = lower.contains("starting location")
            || lower.contains("startupdatinglocation")
            || lower.contains("client is now active")
            || lower.contains("active location client")
            || lower.contains("location services started")
        let isStop = lower.contains("stopping location")
            || lower.contains("stopupdatinglocation")
            || lower.contains("client is no longer active")
            || lower.contains("location services stopped")
        let isRequest = lower.contains("requestlocation")
            || (lower.contains("clclient") && matches(in: lower, pattern: #"\bauthorized\b"#) && !lower.contains("not authorized") && !lower.contains("unauthorized"))

        guard isStart || isStop || isRequest else { return nil }
        let bundleID = extractBundleID(from: message)
        let pid = extractPID(from: message)
        guard bundleID != nil || pid != nil else { return nil }

        let sigType: ParsedLogSignal.SignalType = isStop ? .sensorStop : (isStart ? .sensorStart : .tccCheck)
        let outcome: AccessOutcome = isStop ? .ended : (isStart ? .active : .allowed)

        return ParsedLogSignal(
            timestamp: timestamp,
            signalType: sigType,
            category: .location,
            rawService: "kTCCServiceLocation",
            bundleID: bundleID,
            pid: pid,
            outcome: outcome,
            details: String(message.prefix(220))
        )
    }

    private static func parseScreenCaptureMessage(
        _ message: String,
        entry: RawLogEntry,
        timestamp: Date,
        trustMessageAttribution: Bool
    ) -> ParsedLogSignal? {
        let lower = message.lowercased()
        let isCaptureRelated = lower.contains("screencapture")
            || lower.contains("scstream")
            || lower.contains("displaystream")
            || lower.contains("screen capture")
            || lower.contains("windowcapture")
        guard isCaptureRelated else { return nil }

        // Use strict word boundaries so "sending", "pending", "endpoint" do NOT falsely match "end"
        let isStop = matches(in: lower, pattern: #"\b(stop|stopped|stopping|end|ended|ending|invalidat\w*|closed\s+stream)\b"#)
        let isStart = matches(in: lower, pattern: #"\b(start|started|starting|begin|began|created\s+stream|active)\b"#)
        guard isStart || isStop else { return nil }

        // Untrusted emitters can't name another app: identity comes from the log system, not the text.
        let bundleID = trustMessageAttribution ? extractBundleID(from: message) : nil
        let pid = trustMessageAttribution ? (extractPID(from: message) ?? entry.processID) : entry.processID
        let path = (trustMessageAttribution ? extractPath(from: message) : nil) ?? entry.processImagePath
        guard bundleID != nil || (pid != nil && pid != 0) else { return nil }

        return ParsedLogSignal(
            timestamp: timestamp,
            signalType: isStop ? .sensorStop : .sensorStart,
            category: .screenRecording,
            rawService: "kTCCServiceScreenCapture",
            bundleID: bundleID,
            pid: pid,
            processPath: path,
            outcome: isStop ? .ended : .active,
            details: String(message.prefix(220))
        )
    }

    private static func parseControlCenterMessage(_ message: String, timestamp: Date) -> ParsedLogSignal? {
        let lower = message.lowercased()
        guard lower.contains("sensor") || lower.contains("attribution") || lower.contains("recording") else {
            return nil
        }

        let category: PermissionCategory?
        if matches(in: lower, pattern: #"\bcamera\b"#) {
            category = .camera
        } else if matches(in: lower, pattern: #"\b(screen|capture)\b"#) {
            category = .screenRecording
        } else if matches(in: lower, pattern: #"\blocation\b"#) {
            category = .location
        } else if matches(in: lower, pattern: #"\b(mic|microphone|audio)\b"#) {
            category = .microphone
        } else {
            category = nil
        }

        guard let category else { return nil }
        let bundleID = extractBundleID(from: message)
        let pid = extractPID(from: message)
        guard bundleID != nil || pid != nil else { return nil }

        let isStop = matches(in: lower, pattern: #"\b(ended|stopped|inactive|removed)\b"#)
        return ParsedLogSignal(
            timestamp: timestamp,
            signalType: category == .camera && !isStop ? .cameraAttribution : (isStop ? .sensorStop : .sensorStart),
            category: category,
            rawService: "controlcenter.\(category.rawValue)",
            bundleID: bundleID,
            pid: pid,
            outcome: isStop ? .ended : .active,
            details: String(message.prefix(220))
        )
    }

    private static func parseCameraAttributionMessage(_ message: String, timestamp: Date) -> ParsedLogSignal? {
        let lower = message.lowercased()
        guard matches(in: lower, pattern: #"\b(start|started|starting|client|capture|stream)\b"#) else {
            return nil
        }
        let bundleID = extractBundleID(from: message)
        let pid = extractPID(from: message)
        guard bundleID != nil || pid != nil else { return nil }

        let isStop = matches(in: lower, pattern: #"\b(stop|stopped|stopping|disconnect|disconnected|remove\s+client)\b"#)
        return ParsedLogSignal(
            timestamp: timestamp,
            signalType: isStop ? .sensorStop : .cameraAttribution,
            category: .camera,
            rawService: "kTCCServiceCamera",
            bundleID: bundleID,
            pid: pid,
            outcome: isStop ? .ended : .active,
            details: String(message.prefix(220))
        )
    }

    // MARK: - Extraction Helpers (Cached Regexes & Formatters)

    static func extractBundleID(from text: String) -> String? {
        let patterns = [
            #"accessing=\{[^}]*identifier=([A-Za-z0-9._-]+\.[A-Za-z0-9._-]+)"#,
            #"attribution=\{[^}]*identifier=([A-Za-z0-9._-]+\.[A-Za-z0-9._-]+)"#,
            #"identifier=([A-Za-z0-9._-]+\.[A-Za-z0-9._-]+)"#,
            #"bundleID\s*[=:]\s*"?([A-Za-z0-9._-]+\.[A-Za-z0-9._-]+)"?"#,
            #"bundleId\s*[=:]\s*"?([A-Za-z0-9._-]+\.[A-Za-z0-9._-]+)"?"#,
            #"client\s*[=:]\s*"?([A-Za-z0-9._-]+\.[A-Za-z0-9._-]+)"?"#,
        ]
        for p in patterns {
            if let match = firstMatch(in: text, pattern: p, group: 1),
               !match.hasPrefix("kTCCService"),
               match != "com.apple.tccd"
            {
                return match
            }
        }
        return nil
    }

    static func extractSubjectBundleID(from text: String) -> String? {
        guard let match = firstMatch(in: text, pattern: #"subject=([A-Za-z0-9._-]+\.[A-Za-z0-9._-]+)"#, group: 1),
              !match.hasPrefix("kTCCService"),
              match != "com.apple.tccd"
        else { return nil }
        return match
    }

    static func extractClientPIDFromMsgID(_ msgID: String) -> Int32? {
        guard let prefix = msgID.split(separator: ".").first,
              let val = Int32(prefix),
              val > 1
        else { return nil }
        return val
    }

    static func extractPID(from text: String) -> Int32? {
        let patterns = [
            #"accessing=\{[^}]*\bpid\s*[=:]\s*(\d+)"#,
            #"\bpid\s*[=:]\s*(\d+)"#,
            #"\bPID\s*[=:]\s*(\d+)"#,
        ]
        for p in patterns {
            if let str = firstMatch(in: text, pattern: p, group: 1), let val = Int32(str), val > 0 {
                return val
            }
        }
        return nil
    }

    static func extractPath(from text: String) -> String? {
        firstMatch(in: text, pattern: #"binary_path=([^,}\s]+)"#, group: 1)
    }

    private static func cachedRegex(for pattern: String) -> NSRegularExpression? {
        if let existing = regexCache.withLock({ $0[pattern] }) {
            return existing
        }
        guard let compiled = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        regexCache.withLock { $0[pattern] = compiled }
        return compiled
    }

    static func matches(in text: String, pattern: String) -> Bool {
        guard let regex = cachedRegex(for: pattern) else { return false }
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }

    static func firstMatch(in text: String, pattern: String, group: Int = 0) -> String? {
        guard let regex = cachedRegex(for: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              group < match.numberOfRanges,
              let swiftRange = Range(match.range(at: group), in: text)
        else { return nil }
        return String(text[swiftRange])
    }

    static func parseLogTimestamp(_ string: String?) -> Date? {
        guard let string else { return nil }
        return dateFormatterLock.withLock { formatters in
            if let date = formatters.0.date(from: string) { return date }
            return formatters.1.date(from: string)
        }
    }
}

/// Runs `/usr/bin/log stream --style ndjson` on a low-power .utility background queue.
public final class UnifiedLogMonitor: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.nosnitch.monitor.unifiedlog", qos: .utility)
    private let onSignal: @Sendable (ParsedLogSignal) -> Void
    private let onStatusChange: (@Sendable (Bool, String?) -> Void)?
    private let correlator = TCCTransactionCorrelator()

    private var isRunning = false
    private var process: Process?
    private var lineBuffer = Data()
    private var flushTimerScheduled = false

    public init(
        onSignal: @escaping @Sendable (ParsedLogSignal) -> Void,
        onStatusChange: (@Sendable (Bool, String?) -> Void)? = nil
    ) {
        self.onSignal = onSignal
        self.onStatusChange = onStatusChange
    }

    deinit {
        stop()
    }

    public func start() {
        queue.async { [weak self] in
            guard let self, !self.isRunning else { return }
            self.isRunning = true
            self.spawnStreamProcess(retryDelay: 2.0)
        }
    }

    public func stop() {
        queue.sync {
            self.isRunning = false
            if let proc = self.process, proc.isRunning {
                proc.terminate()
            }
            self.process = nil
        }
    }

    private func spawnStreamProcess(retryDelay: TimeInterval) {
        guard isRunning else { return }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        proc.arguments = [
            "stream",
            "--style", "ndjson",
            "--level", "info",
            "--predicate", UnifiedLogParser.streamPredicate,
        ]

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe

        stdoutPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty, let monitor = self else { return }
            monitor.queue.async {
                monitor.consume(chunk: chunk)
            }
        }

        proc.terminationHandler = { [weak self] _ in
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)

            guard let monitor = self else { return }
            monitor.queue.async {
                monitor.process = nil
                monitor.onStatusChange?(false, errText)
                guard monitor.isRunning else { return }
                if errText?.localizedCaseInsensitiveContains("sandboxed") == true {
                    return
                }
                let nextDelay = min(retryDelay * 2, 30.0)
                monitor.queue.asyncAfter(deadline: .now() + retryDelay) { [weak monitor] in
                    monitor?.spawnStreamProcess(retryDelay: nextDelay)
                }
            }
        }

        do {
            try proc.run()
            self.process = proc
            onStatusChange?(true, nil)
        } catch {
            onStatusChange?(false, error.localizedDescription)
        }
    }

    private func consume(chunk: Data) {
        lineBuffer.append(chunk)
        let newline = UInt8(ascii: "\n")

        while let range = lineBuffer.firstRange(of: Data([newline])) {
            let lineData = lineBuffer.subdata(in: lineBuffer.startIndex..<range.lowerBound)
            lineBuffer.removeSubrange(lineBuffer.startIndex..<range.upperBound)

            if let line = String(data: lineData, encoding: .utf8) {
                let signals = correlator.ingest(ndjsonLine: line)
                for sig in signals {
                    onSignal(sig)
                }
            }
        }

        schedulePendingFlushIfNeeded()

        if lineBuffer.count > 256_000 {
            lineBuffer.removeAll(keepingCapacity: false)
        }
    }

    private func schedulePendingFlushIfNeeded() {
        guard correlator.hasPendingTransactions(), !flushTimerScheduled else { return }
        flushTimerScheduled = true
        let delay: TimeInterval = correlator.hasFastPendingTransactions() ? 0.55 : 2.0
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.flushTimerScheduled = false
            let expired = self.correlator.flushExpired()
            for sig in expired {
                self.onSignal(sig)
            }
            self.schedulePendingFlushIfNeeded()
        }
    }
}
