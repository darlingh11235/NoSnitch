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
        self.details = details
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

    private struct RawLogEntry: Decodable {
        let timestamp: String?
        let subsystem: String?
        let category: String?
        let processImagePath: String?
        let processID: Int32?
        let eventMessage: String?
    }

    public static func parse(ndjsonLine: String) -> ParsedLogSignal? {
        let trimmed = ndjsonLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.first == "{", let data = trimmed.data(using: .utf8) else { return nil }
        guard let entry = try? JSONDecoder().decode(RawLogEntry.self, from: data) else { return nil }
        guard let message = entry.eventMessage, !message.isEmpty else { return nil }

        let ts = parseLogTimestamp(entry.timestamp) ?? Date()
        let subsystem = entry.subsystem ?? ""

        if subsystem == "com.apple.TCC" {
            return parseTCCMessage(message, timestamp: ts)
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

    private static func parseTCCMessage(_ message: String, timestamp: Date) -> ParsedLogSignal? {
        // Common macOS TCC log formats:
        // "AUTHREQ_RESULT: msgID=..., authValue=2, authReason=4, authVersion=1, error=(null)"
        // "AUTHREQ_ATTRIBUTION: msgID=..., attribution={accessing={TCCDProcess: identifier=us.zoom.xos, pid=1234, ...}, responsible={...}}"
        // "TCCAccessRequest: service=kTCCServiceCamera, client=us.zoom.xos, pid=1234, allowed=1"
        guard let service = firstMatch(in: message, pattern: #"kTCCService[A-Za-z0-9_]+"#) else {
            return nil
        }

        let category = PermissionCategory.fromTCCService(service)
        let bundleID = extractBundleID(from: message)
        let pid = extractPID(from: message)
        let path = extractPath(from: message)

        // Require at least a client attribution (bundleID, pid, or path) so we skip generic internal log lines
        guard bundleID != nil || pid != nil || path != nil else {
            return nil
        }

        let outcome: AccessOutcome
        if let authValStr = firstMatch(in: message, pattern: #"authValue\s*=\s*(\d+)"#, group: 1),
           let authVal = Int(authValStr)
        {
            outcome = (authVal == 2 || authVal == 3) ? .allowed : (authVal == 0 ? .denied : .unknown)
        } else if message.localizedCaseInsensitiveContains("allowed=1")
            || message.localizedCaseInsensitiveContains("granted")
            || message.localizedCaseInsensitiveContains("AUTHREQ_RESULT") && message.contains("=2")
        {
            outcome = .allowed
        } else if message.localizedCaseInsensitiveContains("allowed=0")
            || message.localizedCaseInsensitiveContains("denied")
            || message.localizedCaseInsensitiveContains("rejected")
        {
            outcome = .denied
        } else {
            outcome = .allowed
        }

        let signalType: ParsedLogSignal.SignalType
        if category == .camera {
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
            details: summary
        )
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
        let isRequest = lower.contains("requestlocation") || lower.contains("clclient") && lower.contains("authorized")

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
        // ControlCenter sensor indicator logs often report active camera / mic / screen / location attributions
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

    private static func extractBundleID(from text: String) -> String? {
        let patterns = [
            #"identifier=([A-Za-z0-9._-]+\.[A-Za-z0-9._-]+)"#,
            #"bundleID\s*[=:]\s*"?([A-Za-z0-9._-]+\.[A-Za-z0-9._-]+)"?"#,
            #"bundleId\s*[=:]\s*"?([A-Za-z0-9._-]+\.[A-Za-z0-9._-]+)"?"#,
            #"client\s*[=:]\s*"?([A-Za-z0-9._-]+\.[A-Za-z0-9._-]+)"?"#,
            #"attribution=\{[^}]*identifier=([A-Za-z0-9._-]+\.[A-Za-z0-9._-]+)"#,
        ]
        for p in patterns {
            if let match = firstMatch(in: text, pattern: p, group: 1),
               !match.hasPrefix("kTCCService")
            {
                return match
            }
        }
        return nil
    }

    private static func extractPID(from text: String) -> Int32? {
        let patterns = [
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

    private static func extractPath(from text: String) -> String? {
        firstMatch(in: text, pattern: #"binary_path=([^,}\s]+)"#, group: 1)
    }

    private static func firstMatch(in text: String, pattern: String, group: Int = 0) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              group < match.numberOfRanges,
              let swiftRange = Range(match.range(at: group), in: text)
        else { return nil }
        return String(text[swiftRange])
    }

    private static func parseLogTimestamp(_ string: String?) -> Date? {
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

    private var isRunning = false
    private var process: Process?
    private var lineBuffer = Data()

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
                // If sandboxed, do not tight-loop restart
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

            if let line = String(data: lineData, encoding: .utf8),
               let signal = UnifiedLogParser.parse(ndjsonLine: line)
            {
                onSignal(signal)
            }
        }

        // Prevent unbounded memory growth on malformed lines
        if lineBuffer.count > 256_000 {
            lineBuffer.removeAll(keepingCapacity: false)
        }
    }
}
