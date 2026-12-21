import Foundation

/// Aggregates real-time sensor signals and unified log bursts into clean sessions & deduplicated events.
public actor SessionAggregator {
    private struct SessionKey: Hashable {
        let category: PermissionCategory
        let attributionKey: String
    }

    private struct ActiveEntry {
        let eventID: String
        var session: ActiveSensorSession
        let rawService: String
        var deviceName: String?
        var sessionToken: String?
        var lastHeartbeat: Date
    }

    private struct BurstKey: Hashable {
        let bundleID: String
        let rawService: String
        let outcome: AccessOutcome
    }

    private struct BurstState {
        let event: PermissionEvent
        let lastSeen: Date
    }

    private let resolver: AppIdentityResolver
    private var activeSessions: [SessionKey: ActiveEntry] = [:]
    private var recentCameraAttribution: (identity: ResolvedAppIdentity, pid: Int32?, at: Date)?
    private var burstCache: [BurstKey: BurstState] = [:]

    public init(resolver: AppIdentityResolver = .shared) {
        self.resolver = resolver
    }

    public func currentActiveSessions() -> [ActiveSensorSession] {
        activeSessions.values
            .map(\.session)
            .sorted { $0.startedAt > $1.startedAt }
    }

    /// Processes a hardware sensor start/stop signal (CoreAudio / CoreMediaIO).
    public func ingest(sensorSignal: SensorSignal) async -> PermissionEvent? {
        // On `.stopped`, match by immutable `sessionToken` or `pid` BEFORE re-resolving identity!
        // Processes have often exited by the time CoreAudio emits stop, so re-resolving would yield a different key.
        if sensorSignal.state == .stopped {
            if let token = sensorSignal.sessionToken,
               let matchedKey = activeSessions.first(where: { $0.value.sessionToken == token })?.key
            {
                return closeSession(forKey: matchedKey, at: sensorSignal.timestamp)
            }
            if let pid = sensorSignal.pid, pid > 0,
               let matchedKey = activeSessions.first(where: {
                   $0.key.category == sensorSignal.category && $0.value.session.pid == pid
               })?.key
            {
                return closeSession(forKey: matchedKey, at: sensorSignal.timestamp)
            }
        }

        let identity = await resolveIdentity(
            pid: sensorSignal.pid,
            bundleID: sensorSignal.bundleID,
            path: nil,
            category: sensorSignal.category,
            deviceName: sensorSignal.deviceName
        )

        // When CoreMediaIO reports camera started without PID/bundleID, check if Unified Log recently attributed an app
        let effectiveIdentity: ResolvedAppIdentity
        let effectivePID: Int32?
        if sensorSignal.category == .camera,
           sensorSignal.pid == nil,
           sensorSignal.bundleID == nil,
           let recent = recentCameraAttribution,
           Date().timeIntervalSince(recent.at) <= 8.0
        {
            effectiveIdentity = recent.identity
            effectivePID = recent.pid
        } else {
            effectiveIdentity = identity
            effectivePID = sensorSignal.pid
        }

        let attrKey = effectiveIdentity.bundleID
        let key = SessionKey(category: sensorSignal.category, attributionKey: attrKey)

        switch sensorSignal.state {
        case .started:
            // Deduplicate by sessionToken or SessionKey
            if let token = sensorSignal.sessionToken,
               let existingKey = activeSessions.first(where: { $0.value.sessionToken == token })?.key,
               var existing = activeSessions[existingKey]
            {
                existing.lastHeartbeat = sensorSignal.timestamp
                activeSessions[existingKey] = existing
                return nil
            }
            if var existing = activeSessions[key] {
                existing.lastHeartbeat = sensorSignal.timestamp
                if existing.sessionToken == nil {
                    existing.sessionToken = sensorSignal.sessionToken
                }
                activeSessions[key] = existing
                return nil
            }

            let eventID = UUID().uuidString
            let session = ActiveSensorSession(
                id: eventID,
                category: sensorSignal.category,
                appBundleID: effectiveIdentity.bundleID,
                appName: effectiveIdentity.appName,
                appPath: effectiveIdentity.appPath,
                pid: effectivePID,
                isSystemProcess: effectiveIdentity.isSystemProcess,
                startedAt: sensorSignal.timestamp,
                source: sensorSignal.source,
                deviceName: sensorSignal.deviceName
            )
            let rawService = rawServiceFor(category: sensorSignal.category)
            activeSessions[key] = ActiveEntry(
                eventID: eventID,
                session: session,
                rawService: rawService,
                deviceName: sensorSignal.deviceName,
                sessionToken: sensorSignal.sessionToken,
                lastHeartbeat: sensorSignal.timestamp
            )

            let detail = sensorSignal.deviceName.map { "设备：\($0)" } ?? "传感器已开启"
            return PermissionEvent(
                id: eventID,
                timestamp: sensorSignal.timestamp,
                kind: .sensorSession,
                category: sensorSignal.category,
                rawService: rawService,
                appBundleID: effectiveIdentity.bundleID,
                appName: effectiveIdentity.appName,
                appPath: effectiveIdentity.appPath,
                pid: effectivePID,
                isSystemProcess: effectiveIdentity.isSystemProcess,
                outcome: .active,
                source: sensorSignal.source,
                details: detail
            )

        case .stopped:
            // Try exact key first; for device-level stop, fall back to any active session of that category/device
            let matchedKey: SessionKey?
            if activeSessions[key] != nil {
                matchedKey = key
            } else if sensorSignal.pid == nil && sensorSignal.bundleID == nil {
                matchedKey = activeSessions.first(where: {
                    $0.key.category == sensorSignal.category
                        && (sensorSignal.deviceName == nil || $0.value.deviceName == sensorSignal.deviceName)
                })?.key
            } else {
                matchedKey = nil
            }

            guard let matchedKey else { return nil }
            return closeSession(forKey: matchedKey, at: sensorSignal.timestamp)
        }
    }

    private func closeSession(forKey matchedKey: SessionKey, at timestamp: Date) -> PermissionEvent? {
        guard let entry = activeSessions.removeValue(forKey: matchedKey) else {
            return nil
        }

        let duration = max(0, timestamp.timeIntervalSince(entry.session.startedAt))
        let detail = entry.deviceName.map { "设备：\($0)" } ?? "传感器已关闭"
        return PermissionEvent(
            id: entry.eventID,
            timestamp: entry.session.startedAt,
            endTimestamp: timestamp,
            durationSeconds: duration,
            kind: .sensorSession,
            category: entry.session.category,
            rawService: entry.rawService,
            appBundleID: entry.session.appBundleID,
            appName: entry.session.appName,
            appPath: entry.session.appPath,
            pid: entry.session.pid,
            isSystemProcess: entry.session.isSystemProcess,
            outcome: .ended,
            source: entry.session.source,
            details: detail
        )
    }

    /// Processes a parsed Unified Log signal (TCC checks, screen recording, location, camera attribution).
    public func ingest(logSignal: ParsedLogSignal, source: EventSource = .unifiedLog) async -> PermissionEvent? {
        let identity = await resolveIdentity(
            pid: logSignal.pid,
            bundleID: logSignal.bundleID,
            path: logSignal.processPath,
            category: logSignal.category,
            deviceName: nil
        )

        switch logSignal.signalType {
        case .cameraAttribution:
            recentCameraAttribution = (identity, logSignal.pid, logSignal.timestamp)
            // If an unattributed hardware camera session is already active, upgrade its attribution in place!
            if let unattributedKey = activeSessions.first(where: {
                $0.key.category == .camera && $0.key.attributionKey.hasPrefix("hardware.")
            })?.key, var entry = activeSessions.removeValue(forKey: unattributedKey) {
                let upgraded = ActiveSensorSession(
                    id: entry.eventID,
                    category: .camera,
                    appBundleID: identity.bundleID,
                    appName: identity.appName,
                    appPath: identity.appPath,
                    pid: logSignal.pid,
                    isSystemProcess: identity.isSystemProcess,
                    startedAt: entry.session.startedAt,
                    source: entry.session.source,
                    deviceName: entry.deviceName
                )
                entry.session = upgraded
                activeSessions[SessionKey(category: .camera, attributionKey: identity.bundleID)] = entry
                return PermissionEvent(
                    id: entry.eventID,
                    timestamp: upgraded.startedAt,
                    kind: .sensorSession,
                    category: .camera,
                    rawService: "kTCCServiceCamera",
                    appBundleID: identity.bundleID,
                    appName: identity.appName,
                    appPath: identity.appPath,
                    pid: logSignal.pid,
                    isSystemProcess: identity.isSystemProcess,
                    outcome: .active,
                    source: source,
                    details: entry.deviceName.map { "设备：\($0)（已识别调用方）" } ?? "摄像头已开启"
                )
            }
            return nil

        case .sensorStart:
            return await ingest(sensorSignal: SensorSignal(
                category: logSignal.category,
                state: .started,
                pid: logSignal.pid,
                bundleID: identity.bundleID,
                deviceName: nil,
                source: source,
                timestamp: logSignal.timestamp
            ))

        case .sensorStop:
            return await ingest(sensorSignal: SensorSignal(
                category: logSignal.category,
                state: .stopped,
                pid: logSignal.pid,
                bundleID: identity.bundleID,
                deviceName: nil,
                source: source,
                timestamp: logSignal.timestamp
            ))

        case .tccCheck:
            let kind: EventKind = logSignal.isPreflight ? .tccPreflight : .tccAccess
            // Coalesce bursty identical TCC checks within 15 seconds into a single row with rawEventCount++
            let burstKey = BurstKey(
                bundleID: identity.bundleID,
                rawService: "\(kind.rawValue)|\(logSignal.rawService)",
                outcome: logSignal.outcome
            )
            if let prev = burstCache[burstKey],
               logSignal.timestamp.timeIntervalSince(prev.lastSeen) <= 15.0
            {
                var updated = prev.event
                updated.rawEventCount += 1
                updated.endTimestamp = logSignal.timestamp
                burstCache[burstKey] = BurstState(event: updated, lastSeen: logSignal.timestamp)
                return updated
            }

            let event = PermissionEvent(
                timestamp: logSignal.timestamp,
                kind: kind,
                category: logSignal.category,
                rawService: logSignal.rawService,
                appBundleID: identity.bundleID,
                appName: identity.appName,
                appPath: identity.appPath,
                pid: logSignal.pid,
                isSystemProcess: identity.isSystemProcess,
                outcome: logSignal.outcome,
                source: source,
                details: logSignal.details,
                rawEventCount: 1
            )
            burstCache[burstKey] = BurstState(event: event, lastSeen: logSignal.timestamp)
            // Keep cache bounded
            if burstCache.count > 256 {
                let cutoff = logSignal.timestamp.addingTimeInterval(-30)
                burstCache = burstCache.filter { $0.value.lastSeen >= cutoff }
            }
            return event
        }
    }

    private func resolveIdentity(
        pid: Int32?,
        bundleID: String?,
        path: String?,
        category: PermissionCategory,
        deviceName: String?
    ) async -> ResolvedAppIdentity {
        if let pid, pid > 0 {
            let resolved = await resolver.resolve(pid: pid)
            if !resolved.bundleID.hasPrefix("pid.") {
                return resolved
            }
        }
        if let bundleID, !bundleID.isEmpty {
            return await resolver.resolve(clientIdentifier: bundleID)
        }
        if let path, !path.isEmpty {
            return await resolver.resolve(path: path, fallbackBundleID: nil)
        }
        let fallbackName = deviceName.map { "\($0)（调用方待识别）" } ?? "\(category.displayName)活动"
        return ResolvedAppIdentity(
            bundleID: "hardware.\(category.rawValue)",
            appName: fallbackName,
            appPath: nil,
            isSystemProcess: false
        )
    }

    private func rawServiceFor(category: PermissionCategory) -> String {
        switch category {
        case .camera: return "kTCCServiceCamera"
        case .microphone: return "kTCCServiceMicrophone"
        case .screenRecording: return "kTCCServiceScreenCapture"
        case .location: return "kTCCServiceLocation"
        default: return "sensor.\(category.rawValue)"
        }
    }
}
