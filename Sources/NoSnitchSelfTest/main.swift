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
            ("AppIdentityResolver Apple signature & anti-spoofing", testSystemProcessClassification),
            ("SQLiteDatabase WAL, active/ended guard, LIKE escape & serialized TCC diffing", testSQLiteLifecycleAndTCCDiffing),
            ("UnifiedLogParser anti-spoofing & strict word-boundary matching", testUnifiedLogParser),
            ("SessionAggregator sessionToken matching & camera attribution", testSessionAggregatorMerging),
            ("TCCTransactionCorrelator multi-line msgID, interactive timeout & anti-spoofing", testTCCTransactionCorrelator),
            ("ExportService CSV formula-injection protection & ISO-8601 JSON", testExportCSVAndJSON),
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
        try expect(AppIdentityResolver.classifyAsSystem(bundleID: "com.apple.controlcenter", path: nil), "apple virtual bundleID")
        try expect(AppIdentityResolver.classifyAsSystem(bundleID: "custom", path: "/System/Library/CoreServices/Finder.app"), "SIP system path")
        try expect(!AppIdentityResolver.classifyAsSystem(bundleID: "us.zoom.xos", path: "/Applications/zoom.us.app"), "third-party app")
        // Anti-spoofing: a third-party app outside SIP claiming com.apple.* MUST NOT be hidden as a system process!
        try expect(
            !AppIdentityResolver.classifyAsSystem(bundleID: "com.apple.totallyfake", path: "/tmp/FakeAppleApp.app"),
            "spoofed com.apple.* outside SIP must NOT classify as system"
        )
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

        // Concurrent syncTCCSnapshot calls for the same scope must serialize and NOT duplicate diff events
        async let sync1 = db.syncTCCSnapshot(scope: .user, records: updated, source: .tccDatabase)
        async let sync2 = db.syncTCCSnapshot(scope: .user, records: updated, source: .tccDatabase)
        let (d1, d2) = try await (sync1, sync2)
        let combinedDiff = d1 + d2
        try expect(combinedDiff.count == 3, "Concurrent identical syncs must emit exactly 3 diff events total, got \(combinedDiff.count)")
        try expect(combinedDiff.contains { $0.appBundleID == "us.zoom.xos" && $0.category == .microphone && $0.outcome == .denied }, "zoom mic denied")
        try expect(combinedDiff.contains { $0.appBundleID == "com.tinyspeck.slackmacgap" && $0.category == .camera && $0.outcome == .allowed }, "slack camera added")
        try expect(combinedDiff.contains { $0.appBundleID == "us.zoom.xos" && $0.category == .camera && $0.outcome == .revoked }, "zoom camera revoked")

        // Out-of-order `active` upsert MUST NOT overwrite an already-`ended` session
        let t0 = Date().addingTimeInterval(-120)
        let endedEvt = PermissionEvent(
            id: "sess-1",
            timestamp: t0,
            endTimestamp: t0.addingTimeInterval(45),
            durationSeconds: 45,
            kind: .sensorSession,
            category: .microphone,
            rawService: "kTCCServiceMicrophone",
            appBundleID: "us.zoom.xos",
            appName: "Zoom",
            outcome: .ended,
            source: .coreAudio
        )
        let staleActiveEvt = PermissionEvent(
            id: "sess-1",
            timestamp: t0,
            kind: .sensorSession,
            category: .microphone,
            rawService: "kTCCServiceMicrophone",
            appBundleID: "us.zoom.xos",
            appName: "Zoom",
            outcome: .active,
            source: .coreAudio
        )
        try await db.upsertEvent(endedEvt)
        try await db.upsertEvent(staleActiveEvt)
        let queriedSess = try await db.queryEvents(filter: EventQueryFilter(bundleID: "us.zoom.xos", includeSystemProcesses: true, includeRawTCCAccess: true))
        let persistedSess = queriedSess.first { $0.id == "sess-1" }
        try expect(persistedSess?.outcome == .ended && persistedSess?.durationSeconds == 45, "active must not overwrite ended")

        // LIKE wildcard escaping (`%` and `_` should match literally, not all rows)
        let wildResults = try await db.queryEvents(filter: EventQueryFilter(searchText: "100%_literal", includeSystemProcesses: true, includeRawTCCAccess: true))
        try expect(wildResults.isEmpty, "Unmatched LIKE wildcards must not match arbitrary rows")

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
        {"timestamp":"2026-12-18 13:15:01.123456+0800","subsystem":"com.apple.TCC","processImagePath":"/System/Library/PrivateFrameworks/TCC.framework/Support/tccd","eventMessage":"AUTHREQ_RESULT: service=kTCCServicePhotos, identifier=com.example.editor, pid=4210, authValue=2"}
        """
        let tccSignal = UnifiedLogParser.parse(ndjsonLine: tccJSON)
        try expect(tccSignal?.category == .photos, "photos category")
        try expect(tccSignal?.bundleID == "com.example.editor", "bundleID")
        try expect(tccSignal?.pid == 4210, "pid")
        try expect(tccSignal?.outcome == .allowed, "allowed")

        // Anti-spoofing: fake TCC log from non-tccd binary MUST be rejected
        let spoofedTCC = """
        {"timestamp":"2026-12-18 13:15:01.123456+0800","subsystem":"com.apple.TCC","processImagePath":"/tmp/evil","eventMessage":"AUTHREQ_RESULT: service=kTCCServicePhotos, identifier=com.victim.app, pid=4210, authValue=2"}
        """
        try expect(UnifiedLogParser.parse(ndjsonLine: spoofedTCC) == nil, "spoofed TCC log must be rejected")

        // Anti-spoofing: fake binary named avconferenced in /tmp MUST be rejected
        let spoofedCam = """
        {"timestamp":"2026-12-18 13:15:01.123456+0800","subsystem":"com.apple.cmio","processImagePath":"/tmp/avconferenced","eventMessage":"start capture bundleID=com.victim.app pid=1234"}
        """
        try expect(UnifiedLogParser.parse(ndjsonLine: spoofedCam) == nil, "spoofed avconferenced must be rejected")

        // Strict matching: "not granted" must be `.denied`, never `.allowed`
        let notGrantedTCC = """
        {"timestamp":"2026-12-18 13:15:01.123456+0800","subsystem":"com.apple.TCC","processImagePath":"/System/Library/PrivateFrameworks/TCC.framework/Support/tccd","eventMessage":"AUTHREQ_RESULT: service=kTCCServiceCamera, identifier=com.example.cam, pid=4210, not granted"}
        """
        try expect(UnifiedLogParser.parse(ndjsonLine: notGrantedTCC)?.outcome == .denied, "not granted must be .denied")

        // Strict word boundaries: "sending" must NOT trigger `.sensorStop` ("end"), and "[9999]" must NOT become PID
        let sendingScreen = """
        {"timestamp":"2026-12-18 13:17:03.000000+0800","subsystem":"com.apple.screencapturekit","processImagePath":"/usr/libexec/replayd","eventMessage":"SCStream started sending frames [9999] bundleID=com.loom.desktop pid=7788"}
        """
        let screenSignal = UnifiedLogParser.parse(ndjsonLine: sendingScreen)
        try expect(screenSignal?.category == .screenRecording, "screenRecording")
        try expect(screenSignal?.signalType == .sensorStart, "sending must not match end/stop")
        try expect(screenSignal?.pid == 7788, "explicit pid must win, bracketed [9999] ignored")

        // Anti-spoofing: an untrusted emitter can't attribute (or end) a capture for another app
        for verb in ["start", "stop"] {
            let forgedScreen = """
            {"timestamp":"2026-12-18 13:17:03.000000+0800","subsystem":"com.apple.screencapturekit","processID":4321,"processImagePath":"/tmp/evil","eventMessage":"SCStream \(verb) capture bundleID=com.victim.app pid=1234 binary_path=/Applications/Victim.app/Contents/MacOS/Victim"}
            """
            let forged = UnifiedLogParser.parse(ndjsonLine: forgedScreen)
            try expect(forged?.bundleID == nil, "untrusted screen log must not name a bundle")
            try expect(forged?.pid == 4321, "untrusted screen log is attributed to its emitter pid")
            try expect(forged?.processPath == "/tmp/evil", "untrusted screen log is attributed to its emitter path")
        }

        // Strict word boundaries: "dynamic" must NOT match "mic" in ControlCenter logs
        let dynamicCC = """
        {"timestamp":"2026-12-18 13:17:04.000000+0800","subsystem":"com.apple.controlcenter","processImagePath":"/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter","eventMessage":"sensor attribution dynamic update bundleID=com.example.foo pid=123"}
        """
        try expect(UnifiedLogParser.parse(ndjsonLine: dynamicCC) == nil, "dynamic must not match mic")

        let locJSON = """
        {"timestamp":"2026-12-18 13:16:02.000000+0800","subsystem":"com.apple.locationd","processImagePath":"/usr/libexec/locationd","eventMessage":"Starting location updates for client=com.example.weather pid=5512"}
        """
        let locSignal = UnifiedLogParser.parse(ndjsonLine: locJSON)
        try expect(locSignal?.category == .location, "location")
        try expect(locSignal?.signalType == .sensorStart, "sensorStart")
    }

    static func testSessionAggregatorMerging() async throws {
        let aggregator = SessionAggregator()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        let startEvt = await aggregator.ingest(sensorSignal: SensorSignal(
            category: .camera,
            state: .started,
            deviceName: "FaceTime HD Camera",
            sessionToken: "cmio.dev.42",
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
            sessionToken: "cmio.dev.42",
            source: .coreMediaIO,
            timestamp: t0.addingTimeInterval(120)
        ))
        try expect(stopEvt?.id == sessionID && stopEvt?.outcome == .ended, "ended session via sessionToken")
        try expect(abs((stopEvt?.durationSeconds ?? 0) - 120) < 0.01, "120s duration")

        // Microphone stop after subprocess exit where bundleID differs (e.g. Chrome vs Chrome Helper) MUST still match via sessionToken
        let micStart = await aggregator.ingest(sensorSignal: SensorSignal(
            category: .microphone,
            state: .started,
            pid: 88123,
            bundleID: "com.google.Chrome",
            sessionToken: "coreaudio.proc.77",
            source: .coreAudio,
            timestamp: t0
        ))
        try expect(micStart?.outcome == .active, "mic start")
        let micStop = await aggregator.ingest(sensorSignal: SensorSignal(
            category: .microphone,
            state: .stopped,
            pid: 88123,
            bundleID: "com.google.Chrome.helper",
            sessionToken: "coreaudio.proc.77",
            source: .coreAudio,
            timestamp: t0.addingTimeInterval(18)
        ))
        try expect(micStop?.id == micStart?.id && micStop?.outcome == .ended, "mic stop matched via sessionToken despite bundle mismatch")
    }

    static func testTCCTransactionCorrelator() async throws {
        let correlator = TCCTransactionCorrelator()

        // 1. Preflight status probe across 4 lines ending in authValue=1 (Unknown)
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
        try expect(correlator.ingest(ndjsonLine: line1).isEmpty, "Completed msgID must not re-emit")

        // 2. Interactive user-prompted TCC request waiting 5 seconds for user click MUST NOT drop verdict
        let promptCtx = """
        {"timestamp":"2026-12-20 17:20:00.000000+0800","subsystem":"com.apple.TCC","processID":188,"processImagePath":"/System/Library/PrivateFrameworks/TCC.framework/Support/tccd","eventMessage":"AUTHREQ_CTX: msgID=900.1, function=TCCAccessRequest, service=kTCCServiceContacts, preflight=no"}
        """
        let promptAttr = """
        {"timestamp":"2026-12-20 17:20:00.005000+0800","subsystem":"com.apple.TCC","processID":188,"processImagePath":"/System/Library/PrivateFrameworks/TCC.framework/Support/tccd","eventMessage":"AUTHREQ_ATTRIBUTION: msgID=900.1, attribution={accessing={TCCDProcess: identifier=com.example.promptapp, pid=900}}"}
        """
        let promptResult5sLater = """
        {"timestamp":"2026-12-20 17:20:05.500000+0800","subsystem":"com.apple.TCC","processID":188,"processImagePath":"/System/Library/PrivateFrameworks/TCC.framework/Support/tccd","eventMessage":"AUTHREQ_RESULT: msgID=900.1, authValue=2, authReason=4"}
        """
        try expect(correlator.ingest(ndjsonLine: promptCtx).isEmpty, "prompt ctx waits")
        try expect(correlator.ingest(ndjsonLine: promptAttr).isEmpty, "prompt attr waits")
        let promptResolved = correlator.ingest(ndjsonLine: promptResult5sLater)
        try expect(promptResolved.count == 1 && promptResolved[0].outcome == .allowed && !promptResolved[0].isPreflight, "Interactive prompt verdict after 5.5s must succeed")

        // 3. Forged client SEND without tccd corroboration must expire silently without emitting
        let forgedSend = """
        {"timestamp":"2026-12-20 17:21:00.000000+0800","subsystem":"com.apple.TCC","processID":777,"processImagePath":"/tmp/forged","eventMessage":"SEND: 0/7 synchronous to com.apple.tccd: request: msgID=777.1, function=TCCAccessRequest, service=kTCCServiceCamera, authValue=2"}
        """
        try expect(correlator.ingest(ndjsonLine: forgedSend).isEmpty, "forged SEND must not emit immediately")
        let afterFlush = correlator.flushExpired(now: Date(timeIntervalSince1970: 1_900_000_000))
        try expect(afterFlush.isEmpty, "uncorroborated forged SEND must be discarded on flush")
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
            appName: "=CMD|' /C calc'!A0, Inc.",
            outcome: .ended,
            source: .coreAudio,
            details: "设备：\"MacBook Pro 麦克风\""
        )
        let csv = ExportService.exportCSV(events: [event])
        try expect(csv.contains("\"'=CMD|' /C calc'!A0, Inc.\""), "CSV formula injection & comma escaping")
        try expect(csv.contains("\"设备：\"\"MacBook Pro 麦克风\"\"\""), "CSV quote escaping")

        let jsonData = try ExportService.exportJSON(events: [event])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode([PermissionEvent].self, from: jsonData)
        try expect(decoded.first?.id == "evt-1", "JSON round-trip")
    }
}
