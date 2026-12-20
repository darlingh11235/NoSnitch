import Foundation
import NoSnitchCore

struct AssertionError: Error, CustomStringConvertible {
    let description: String
}

func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw AssertionError(description: "FAILED: \(message)")
    }
}

@main
struct NoSnitchSelfTest {
    static func main() async {
        let tests: [(String, @Sendable () async throws -> Void)] = [
            ("PermissionCategory TCC mapping", testPermissionCategoryMapping),
            ("AppIdentityResolver system classification", testSystemProcessClassification),
            ("SQLiteDatabase WAL lifecycle, TCC diffing & pruning", testSQLiteLifecycleAndTCCDiffing),
            ("UnifiedLogParser TCC / locationd / ScreenCaptureKit", testUnifiedLogParser),
            ("SessionAggregator session merging & camera attribution", testSessionAggregatorMerging),
            ("TCCTransactionCorrelator multi-line msgID & preflight accuracy", testTCCTransactionCorrelator),
            ("ExportService CSV escaping & ISO-8601 JSON", testExportCSVAndJSON),
        ]

        var passed = 0
        for (name, body) in tests {
            do {
                try await body()
                print("  [PASS] \(name)")
                passed += 1
            } catch {
                fputs("  [FAIL] \(name): \(error)\n", stderr)
                exit(1)
            }
        }
        print("All \(passed)/\(tests.count) NoSnitchCore self-tests passed!")
    }

    static func testPermissionCategoryMapping() async throws {
        try expect(PermissionCategory.fromTCCService("kTCCServiceCamera") == .camera, "camera")
        try expect(PermissionCategory.fromTCCService("kTCCServiceMicrophone") == .microphone, "microphone")
        try expect(PermissionCategory.fromTCCService("kTCCServiceScreenCapture") == .screenRecording, "screenRecording")
        try expect(PermissionCategory.fromTCCService("kTCCServiceSystemPolicyAllFiles") == .fullDiskAccess, "FDA")
        try expect(PermissionCategory.fromTCCService("kTCCServiceAddressBook") == .contacts, "contacts")
        try expect(PermissionCategory.fromTCCService("kTCCServiceListenEvent") == .inputMonitoring, "inputMonitoring")
        try expect(PermissionCategory.fromTCCService("kTCCServiceUnknownFutureThing") == .other, "other")
    }

    static func testSystemProcessClassification() async throws {
        try expect(AppIdentityResolver.classifyAsSystem(bundleID: "com.apple.controlcenter", path: nil), "apple bundleID")
        try expect(AppIdentityResolver.classifyAsSystem(bundleID: "custom", path: "/System/Library/CoreServices/Finder.app"), "system path")
        try expect(!AppIdentityResolver.classifyAsSystem(bundleID: "us.zoom.xos", path: "/Applications/zoom.us.app"), "third-party app")
    }

    static func testSQLiteLifecycleAndTCCDiffing() async throws {
        let tmpPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("nosnitch-test-\(UUID().uuidString).sqlite").path
        defer {
            try? FileManager.default.removeItem(atPath: tmpPath)
            try? FileManager.default.removeItem(atPath: tmpPath + "-wal")
            try? FileManager.default.removeItem(atPath: tmpPath + "-shm")
        }

        let db = try SQLiteDatabase(path: tmpPath)

        let baseline = [
            TCCRecord(scope: .user, service: "kTCCServiceCamera", client: "us.zoom.xos", authValue: .allowed),
            TCCRecord(scope: .user, service: "kTCCServiceMicrophone", client: "us.zoom.xos", authValue: .allowed),
        ]
        let initialDiff = try await db.syncTCCSnapshot(scope: .user, records: baseline, source: .tccDatabase)
        try expect(initialDiff.isEmpty, "Initial baseline sync should be silent")

        let updated = [
            TCCRecord(scope: .user, service: "kTCCServiceMicrophone", client: "us.zoom.xos", authValue: .denied),
            TCCRecord(scope: .user, service: "kTCCServiceCamera", client: "com.tinyspeck.slackmacgap", authValue: .allowed),
        ]
        let diff = try await db.syncTCCSnapshot(scope: .user, records: updated, source: .tccDatabase)
        try expect(diff.count == 3, "Expected 3 diff events, got \(diff.count)")
        try expect(diff.contains { $0.appBundleID == "us.zoom.xos" && $0.category == .microphone && $0.outcome == .denied }, "zoom mic denied")
        try expect(diff.contains { $0.appBundleID == "com.tinyspeck.slackmacgap" && $0.category == .camera && $0.outcome == .allowed }, "slack camera added")
        try expect(diff.contains { $0.appBundleID == "us.zoom.xos" && $0.category == .camera && $0.outcome == .revoked }, "zoom camera revoked")

        let events = try await db.queryEvents(filter: EventQueryFilter(includeSystemProcesses: true, includeRawTCCAccess: true))
        try expect(events.count == 3, "Expected 3 queried events")

        let summaries = try await db.fetchAppSummaries(includeSystemProcesses: false)
        try expect(summaries.contains { $0.bundleID == "com.tinyspeck.slackmacgap" && $0.grantedPermissions.count == 1 }, "slack summary")

        let oldEvent = PermissionEvent(
            timestamp: Date().addingTimeInterval(-120 * 86400),
            kind: .tccAccess,
            category: .photos,
            rawService: "kTCCServicePhotos",
            appBundleID: "com.example.old",
            appName: "OldApp",
            outcome: .allowed,
            source: .unifiedLog
        )
        try await db.upsertEvent(oldEvent)
        let pruned = try await db.pruneEvents(olderThanDays: 90)
        try expect(pruned == 1, "Expected 1 pruned event")
    }

    static func testUnifiedLogParser() async throws {
        let tccJSON = """
        {"timestamp":"2026-12-18 13:15:01.123456+0800","subsystem":"com.apple.TCC","eventMessage":"AUTHREQ_RESULT: service=kTCCServicePhotos, identifier=com.example.editor, pid=4210, authValue=2"}
        """
        let tccSignal = UnifiedLogParser.parse(ndjsonLine: tccJSON)
        try expect(tccSignal?.category == .photos, "photos category")
        try expect(tccSignal?.bundleID == "com.example.editor", "bundleID")
        try expect(tccSignal?.pid == 4210, "pid")
        try expect(tccSignal?.outcome == .allowed, "allowed")

        let locJSON = """
        {"timestamp":"2026-12-18 13:16:02.000000+0800","subsystem":"com.apple.locationd","eventMessage":"Starting location updates for client=com.example.weather pid=5512"}
        """
        let locSignal = UnifiedLogParser.parse(ndjsonLine: locJSON)
        try expect(locSignal?.category == .location, "location")
        try expect(locSignal?.signalType == .sensorStart, "sensorStart")

        let screenJSON = """
        {"timestamp":"2026-12-18 13:17:03.000000+0800","subsystem":"com.apple.screencapturekit","eventMessage":"SCStream start capture bundleID=com.loom.desktop pid=7788"}
        """
        let screenSignal = UnifiedLogParser.parse(ndjsonLine: screenJSON)
        try expect(screenSignal?.category == .screenRecording, "screenRecording")
        try expect(screenSignal?.bundleID == "com.loom.desktop", "loom bundle")
    }

    static func testSessionAggregatorMerging() async throws {
        let aggregator = SessionAggregator()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        let startEvt = await aggregator.ingest(sensorSignal: SensorSignal(
            category: .camera,
            state: .started,
            deviceName: "FaceTime HD Camera",
            source: .coreMediaIO,
            timestamp: t0
        ))
        try expect(startEvt?.outcome == .active, "active start")
        let sessionID = startEvt?.id

        let attrEvt = await aggregator.ingest(logSignal: ParsedLogSignal(
            timestamp: t0.addingTimeInterval(1),
            signalType: .cameraAttribution,
            category: .camera,
            rawService: "kTCCServiceCamera",
            bundleID: "us.zoom.xos",
            pid: 9999,
            outcome: .active,
            details: "camera attribution"
        ))
        try expect(attrEvt?.id == sessionID && attrEvt?.appBundleID == "us.zoom.xos", "upgraded attribution")

        let stopEvt = await aggregator.ingest(sensorSignal: SensorSignal(
            category: .camera,
            state: .stopped,
            deviceName: "FaceTime HD Camera",
            source: .coreMediaIO,
            timestamp: t0.addingTimeInterval(120)
        ))
        try expect(stopEvt?.id == sessionID && stopEvt?.outcome == .ended, "ended session")
        try expect(abs((stopEvt?.durationSeconds ?? 0) - 120) < 0.01, "120s duration")
    }

    static func testTCCTransactionCorrelator() async throws {
        let correlator = TCCTransactionCorrelator()

        // Simulate ChatGPT Computer Use (`com.openai.sky.CUAService`, PID 550) sending a preflight status probe
        // across 4 separate `com.apple.TCC` lines sharing `msgID=550.1191`, ending in `authValue=1` (Unknown / Not Determined).
        let line1 = """
        {"timestamp":"2026-12-20 17:19:35.100000+0800","subsystem":"com.apple.TCC","processID":550,"processImagePath":"/Applications/ChatGPT.app/Contents/MacOS/CUAService","eventMessage":"SEND: 0/7 synchronous to com.apple.tccd: request: msgID=550.1191, function=TCCAccessRequest, service=kTCCServiceReminders,"}
        """
        let line2 = """
        {"timestamp":"2026-12-20 17:19:35.101000+0800","subsystem":"com.apple.TCC","processID":188,"processImagePath":"/System/Library/PrivateFrameworks/TCC.framework/Support/tccd","eventMessage":"AUTHREQ_ATTRIBUTION: msgID=550.1191, attribution={accessing={TCCDProcess: identifier=com.openai.sky.CUAService, pid=550, auid=501, euid=501, binary_path=/Applications/ChatGPT.app/Contents/MacOS/CUAService}}"}
        """
        let line3 = """
        {"timestamp":"2026-12-20 17:19:35.101500+0800","subsystem":"com.apple.TCC","processID":188,"processImagePath":"/System/Library/PrivateFrameworks/TCC.framework/Support/tccd","eventMessage":"AUTHREQ_CTX: msgID=550.1191, function=TCCAccessRequest, service=kTCCServiceReminders, preflight=yes, query=1"}
        """
        let line4 = """
        {"timestamp":"2026-12-20 17:19:35.102000+0800","subsystem":"com.apple.TCC","processID":188,"processImagePath":"/System/Library/PrivateFrameworks/TCC.framework/Support/tccd","eventMessage":"AUTHREQ_RESULT: msgID=550.1191, authValue=1, authReason=5, authVersion=1, desired_auth=2, error=(null),"}
        """

        try expect(correlator.ingest(ndjsonLine: line1).isEmpty, "SEND alone must wait for verdict")
        try expect(correlator.ingest(ndjsonLine: line2).isEmpty, "ATTRIBUTION alone must wait for verdict")
        try expect(correlator.ingest(ndjsonLine: line3).isEmpty, "CTX alone must wait for verdict")
        let resolved = correlator.ingest(ndjsonLine: line4)
        try expect(resolved.count == 1, "Must emit exactly 1 deduplicated signal for msgID=550.1191")
        try expect(resolved[0].bundleID == "com.openai.sky.CUAService", "Must attribute CUAService")
        try expect(resolved[0].category == .reminders, "Must map Reminders")
        try expect(resolved[0].isPreflight == true, "Must mark preflight=yes")
        try expect(resolved[0].outcome == .unknown, "authValue=1 MUST be .unknown, NEVER .allowed!")

        // Trailing duplicate line for same msgID must be ignored (no x3 inflation)
        try expect(correlator.ingest(ndjsonLine: line1).isEmpty, "Completed msgID must not re-emit")
    }

    static func testExportCSVAndJSON() async throws {
        let event = PermissionEvent(
            id: "evt-1",
            timestamp: Date(timeIntervalSince1970: 1_700_000_000),
            endTimestamp: Date(timeIntervalSince1970: 1_700_000_060),
            durationSeconds: 60,
            kind: .sensorSession,
            category: .microphone,
            rawService: "kTCCServiceMicrophone",
            appBundleID: "us.zoom.xos",
            appName: "Zoom, Inc.",
            outcome: .ended,
            source: .coreAudio,
            details: "设备：\"MacBook Pro 麦克风\""
        )
        let csv = ExportService.exportCSV(events: [event])
        try expect(csv.contains("\"Zoom, Inc.\""), "CSV comma escaping")
        try expect(csv.contains("\"设备：\"\"MacBook Pro 麦克风\"\"\""), "CSV quote escaping")

        let jsonData = try ExportService.exportJSON(events: [event])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode([PermissionEvent].self, from: jsonData)
        try expect(decoded.first?.id == "evt-1", "JSON round-trip")
    }
}
