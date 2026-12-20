import Foundation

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
/// so preflight probes (`preflight=yes`) and `authValue=1 (Unknown)` are NEVER misreported as `Allowed`
/// and multiple log lines of one XPC transaction are NEVER double-counted as `×3`.
public final class TCCTransactionCorrelator: @unchecked Sendable {
    private struct PendingTransaction {
        let msgID: String
        var firstTimestamp: Date
        var rawService: String?
        var bundleID: String?
        var pid: Int32?
        var processPath: String?
        var isPreflight: Bool = false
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

    /// Consumes a single `log stream --style ndjson` line, returning any completed signals
    /// (plus any expired pending transactions older than `timeoutSeconds`).
    public func ingest(ndjsonLine: String, timeoutSeconds: TimeInterval = 0.35) -> [ParsedLogSignal] {
        guard let entry = UnifiedLogParser.decodeRawEntry(ndjsonLine: ndjsonLine),
              let message = entry.eventMessage,
              !message.isEmpty
        else {
            return []
        }

        let ts = UnifiedLogParser.parseLogTimestamp(entry.timestamp) ?? Date()
        let subsystem = entry.subsystem ?? ""

        var emitted = flushExpired(now: ts, timeoutSeconds: timeoutSeconds)

        if subsystem != "com.apple.TCC" {
            if let direct = UnifiedLogParser.parseDecodedEntry(entry, timestamp: ts) {
                emitted.append(direct)
            }
            return emitted
        }

        // Check if this TCC message belongs to a multi-line `msgID=<pid>.<seq>` transaction
        guard let msgID = UnifiedLogParser.firstMatch(in: message, pattern: #"msgID=([0-9]+\.[0-9]+)"#, group: 1) else {
            if let single = UnifiedLogParser.parseTCCMessage(message, entry: entry, timestamp: ts) {
                emitted.append(single)
            }
            return emitted
        }

        // Ignore trailing lines (e.g. client RECV) for an already-resolved msgID
        if completedMsgIDs[msgID] != nil {
            return emitted
        }

        var tx = pending[msgID] ?? PendingTransaction(msgID: msgID, firstTimestamp: ts)
        if tx.lastMessageSample.isEmpty || message.contains("AUTHREQ_CTX") || message.contains("AUTHREQ_RESULT") {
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

        // 3. Extract calling client attribution (preferring `accessing=` or `subject=`, falling back to non-tccd process / msgID prefix)
        let isDaemonProcess = entry.processImagePath?.hasSuffix("/tccd") == true
        if tx.bundleID == nil {
            tx.bundleID = UnifiedLogParser.extractBundleID(from: message)
                ?? UnifiedLogParser.extractSubjectBundleID(from: message)
        }
        if tx.pid == nil {
            tx.pid = UnifiedLogParser.extractPID(from: message)
                ?? (!isDaemonProcess ? entry.processID : nil)
                ?? UnifiedLogParser.extractClientPIDFromMsgID(msgID)
        }
        if tx.processPath == nil {
            tx.processPath = UnifiedLogParser.extractPath(from: message)
                ?? (!isDaemonProcess ? entry.processImagePath : nil)
        }

        // 4. Extract authoritative verdict (`authValue=0|1|2|3` from `AUTHREQ_RESULT` / reply)
        if let (outcome, authVal) = UnifiedLogParser.extractExplicitTCCOutcome(from: message) {
            tx.explicitOutcome = outcome
            if let authVal {
                tx.explicitAuthValue = authVal
            }
        }

        // Emit immediately once we have BOTH the service AND the authoritative verdict (plus client identity)
        if tx.explicitOutcome != nil,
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
        }

        return emitted
    }

    public func flushExpired(now: Date = Date(), timeoutSeconds: TimeInterval = 0.35) -> [ParsedLogSignal] {
        guard !pending.isEmpty else { return [] }
        var flushed: [ParsedLogSignal] = []
        var keysToRemove: [String] = []

        for (msgID, tx) in pending where now.timeIntervalSince(tx.firstTimestamp) >= timeoutSeconds {
            keysToRemove.append(msgID)
            if let sig = finalize(tx) {
                flushed.append(sig)
            }
            recordCompleted(msgID: msgID, at: now)
        }

        for k in keysToRemove {
            pending.removeValue(forKey: k)
        }
        return flushed.sorted { $0.timestamp < $1.timestamp }
    }

    private func finalize(_ tx: PendingTransaction) -> ParsedLogSignal? {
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
            let cutoff = date.addingTimeInterval(-15)
            completedMsgIDs = completedMsgIDs.filter { $0.value >= cutoff }
        }
    }
}

/// Pure, unit-testable parser for macOS `log stream --style ndjson` entries.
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

    struct RawLogEntry: Decodable {
        let timestamp: String?
        let subsystem: String?
        let category: String?
        let processImagePath: String?
        let processID: Int32?
        let eventMessage: String?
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

        if subsystem == "com.apple.TCC" {
            return parseTCCMessage(message, entry: entry, timestamp: ts)
        }
        if subsystem == "com.apple.locationd" {
            return parseLocationMessage(message, timestamp: ts)
        }
        if subsystem == "com.apple.screencapturekit"
            || subsystem == "com.apple.SkyLight"
            || (entry.processImagePath?.hasSuffix("/replayd") == true)
        {
            return parseScreenCaptureMessage(message, entry: entry, timestamp: ts)
        }
        if subsystem == "com.apple.controlcenter" {
            return parseControlCenterMessage(message, timestamp: ts)
        }
        if subsystem == "com.apple.cmio" || (entry.processImagePath?.hasSuffix("/avconferenced") == true) {
            return parseCameraAttributionMessage(message, timestamp: ts)
        }
        return nil
    }

    // MARK: - Subsystem Parsers

    static func parseTCCMessage(_ message: String, entry: RawLogEntry? = nil, timestamp: Date) -> ParsedLogSignal? {
        guard let service = firstMatch(in: message, pattern: #"kTCCService[A-Za-z0-9_]+"#) else {
            return nil
        }

        let isDaemon = entry?.processImagePath?.hasSuffix("/tccd") == true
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
        if message.localizedCaseInsensitiveContains("allowed=1")
            || message.localizedCaseInsensitiveContains("granted")
        {
            return (.allowed, 2)
        }
        if message.localizedCaseInsensitiveContains("allowed=0")
            || message.localizedCaseInsensitiveContains("denied")
            || message.localizedCaseInsensitiveContains("rejected")
        {
            return (.denied, 0)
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
        let isRequest = lower.contains("requestlocation") || (lower.contains("clclient") && lower.contains("authorized"))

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
        timestamp: Date
    ) -> ParsedLogSignal? {
        let lower = message.lowercased()
        let isCaptureRelated = lower.contains("screencapture")
            || lower.contains("scstream")
            || lower.contains("displaystream")
            || lower.contains("screen capture")
            || lower.contains("windowcapture")
        guard isCaptureRelated else { return nil }

        let isStart = lower.contains("start") || lower.contains("begin") || lower.contains("created stream") || lower.contains("active")
        let isStop = lower.contains("stop") || lower.contains("end") || lower.contains("invalidat") || lower.contains("closed stream")
        guard isStart || isStop else { return nil }

        let bundleID = extractBundleID(from: message)
        let pid = extractPID(from: message) ?? entry.processID
        guard bundleID != nil || (pid != nil && pid != 0) else { return nil }

        return ParsedLogSignal(
            timestamp: timestamp,
            signalType: isStop ? .sensorStop : .sensorStart,
            category: .screenRecording,
            rawService: "kTCCServiceScreenCapture",
            bundleID: bundleID,
            pid: pid,
            processPath: extractPath(from: message) ?? entry.processImagePath,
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
        if lower.contains("camera") {
            category = .camera
        } else if lower.contains("screen") || lower.contains("capture") {
            category = .screenRecording
        } else if lower.contains("location") {
            category = .location
        } else if lower.contains("mic") || lower.contains("audio") {
            category = .microphone
        } else {
            category = nil
        }

        guard let category else { return nil }
        let bundleID = extractBundleID(from: message)
        let pid = extractPID(from: message)
        guard bundleID != nil || pid != nil else { return nil }

        let isStop = lower.contains("ended") || lower.contains("stopped") || lower.contains("inactive") || lower.contains("removed")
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
        guard lower.contains("start") || lower.contains("client") || lower.contains("capture") || lower.contains("stream") else {
            return nil
        }
        let bundleID = extractBundleID(from: message)
        let pid = extractPID(from: message)
        guard bundleID != nil || pid != nil else { return nil }

        let isStop = lower.contains("stop") || lower.contains("disconnect") || lower.contains("remove client")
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

    // MARK: - Extraction Helpers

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
            #"\[(\d{2,6})\]"#,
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

    static func firstMatch(in text: String, pattern: String, group: Int = 0) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              group < match.numberOfRanges,
              let swiftRange = Range(match.range(at: group), in: text)
        else { return nil }
        return String(text[swiftRange])
    }

    static func parseLogTimestamp(_ string: String?) -> Date? {
        guard let string else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSSZ"
        if let date = formatter.date(from: string) { return date }
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSZ"
        return formatter.date(from: string)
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
        queue.sync { [weak self] in
            guard let self else { return }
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
        queue.asyncAfter(deadline: .now() + 0.40) { [weak self] in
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
