import Foundation
import SQLite3

public enum DatabaseError: Error, LocalizedError {
    case openFailed(String)
    case executeFailed(String)
    case prepareFailed(String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let msg): return "无法打开 SQLite 数据库: \(msg)"
        case .executeFailed(let msg): return "SQLite 执行失败: \(msg)"
        case .prepareFailed(let msg): return "SQLite 语句编译失败: \(msg)"
        }
    }
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

private final class SQLiteHandle: @unchecked Sendable {
    let pointer: OpaquePointer

    init(_ pointer: OpaquePointer) {
        self.pointer = pointer
    }

    deinit {
        sqlite3_close(pointer)
    }
}

public actor SQLiteDatabase {
    public nonisolated let path: String
    private let handle: SQLiteHandle
    private var db: OpaquePointer? { handle.pointer }
    private var activeTCCSyncScopes: Set<TCCScope> = []
    private var tccSyncWaiters: [TCCScope: [CheckedContinuation<Void, Never>]] = [:]

    public static func defaultDatabasePath() -> String {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("NoSnitch", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("nosnitch.sqlite").path
    }

    public init(path: String = SQLiteDatabase.defaultDatabasePath()) throws {
        self.path = path
        let parent = (path as NSString).deletingLastPathComponent
        if !parent.isEmpty && path != ":memory:" {
            try? FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
        }

        var rawHandle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(path, &rawHandle, flags, nil)
        guard rc == SQLITE_OK, let rawHandle else {
            let msg = rawHandle.map { String(cString: sqlite3_errmsg($0)) } ?? "rc=\(rc)"
            if let rawHandle { sqlite3_close(rawHandle) }
            throw DatabaseError.openFailed(msg)
        }
        self.handle = SQLiteHandle(rawHandle)

        try Self.exec(db: rawHandle, sql: """
            PRAGMA journal_mode = WAL;
            PRAGMA synchronous = NORMAL;
            PRAGMA temp_store = MEMORY;
            PRAGMA busy_timeout = 3000;
            """)

        try Self.createSchema(db: rawHandle)
    }

    private static func createSchema(db: OpaquePointer) throws {
        try exec(db: db, sql: """
            CREATE TABLE IF NOT EXISTS events (
                id TEXT PRIMARY KEY,
                timestamp REAL NOT NULL,
                end_timestamp REAL,
                duration_seconds REAL,
                kind TEXT NOT NULL,
                category TEXT NOT NULL,
                raw_service TEXT NOT NULL,
                app_bundle_id TEXT NOT NULL,
                app_name TEXT NOT NULL,
                app_path TEXT,
                pid INTEGER,
                is_system_process INTEGER NOT NULL DEFAULT 0,
                outcome TEXT NOT NULL,
                source TEXT NOT NULL,
                details TEXT NOT NULL DEFAULT '',
                raw_event_count INTEGER NOT NULL DEFAULT 1
            );

            CREATE INDEX IF NOT EXISTS idx_events_timestamp ON events(timestamp DESC);
            CREATE INDEX IF NOT EXISTS idx_events_bundle ON events(app_bundle_id, timestamp DESC);
            CREATE INDEX IF NOT EXISTS idx_events_category ON events(category, timestamp DESC);
            CREATE INDEX IF NOT EXISTS idx_events_kind ON events(kind, timestamp DESC);

            CREATE TABLE IF NOT EXISTS tcc_records (
                record_key TEXT PRIMARY KEY,
                scope TEXT NOT NULL,
                service TEXT NOT NULL,
                client TEXT NOT NULL,
                client_type INTEGER NOT NULL DEFAULT 0,
                auth_value INTEGER NOT NULL,
                auth_reason INTEGER NOT NULL DEFAULT 0,
                last_modified REAL,
                indirect_object TEXT NOT NULL DEFAULT 'UNUSED',
                updated_at REAL NOT NULL
            );

            CREATE INDEX IF NOT EXISTS idx_tcc_scope ON tcc_records(scope);
            CREATE INDEX IF NOT EXISTS idx_tcc_client ON tcc_records(client);

            CREATE TABLE IF NOT EXISTS metadata (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );

            -- Repair historical outgoing XPC SEND / preflight rows previously misclassified as allowed tccAccess
            UPDATE events
            SET kind = 'tccPreflight',
                outcome = 'unknown'
            WHERE kind = 'tccAccess'
              AND outcome = 'allowed'
              AND (
                  details LIKE 'SEND:%synchronous to com.apple.tccd%'
                  OR details LIKE 'AUTHREQ_CTX:%'
                  OR details LIKE '%preflight=yes%'
                  OR details LIKE '%preflight=true%'
                  OR details LIKE '%preflight=1%'
              );
            """)
    }

    private static func exec(db: OpaquePointer, sql: String) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if rc != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(db))
            sqlite3_free(errMsg)
            throw DatabaseError.executeFailed(msg)
        }
    }

    // MARK: - Events

    public func upsertEvent(_ event: PermissionEvent) throws {
        try upsertEvents([event])
    }

    public func upsertEvents(_ events: [PermissionEvent]) throws {
        guard !events.isEmpty, let db else { return }
        try Self.exec(db: db, sql: "BEGIN IMMEDIATE TRANSACTION;")
        do {
            let sql = """
                INSERT INTO events (
                    id, timestamp, end_timestamp, duration_seconds, kind, category,
                    raw_service, app_bundle_id, app_name, app_path, pid,
                    is_system_process, outcome, source, details, raw_event_count
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    end_timestamp = CASE WHEN events.outcome = 'ended' AND excluded.outcome = 'active' THEN events.end_timestamp ELSE excluded.end_timestamp END,
                    duration_seconds = CASE WHEN events.outcome = 'ended' AND excluded.outcome = 'active' THEN events.duration_seconds ELSE excluded.duration_seconds END,
                    outcome = CASE WHEN events.outcome = 'ended' AND excluded.outcome = 'active' THEN events.outcome ELSE excluded.outcome END,
                    details = CASE WHEN events.outcome = 'ended' AND excluded.outcome = 'active' THEN events.details ELSE excluded.details END,
                    raw_event_count = MAX(events.raw_event_count, excluded.raw_event_count);
                """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
                throw DatabaseError.prepareFailed(String(cString: sqlite3_errmsg(db)))
            }
            defer { sqlite3_finalize(stmt) }

            for event in events {
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)

                bindText(stmt, index: 1, value: event.id)
                sqlite3_bind_double(stmt, 2, event.timestamp.timeIntervalSince1970)
                if let end = event.endTimestamp {
                    sqlite3_bind_double(stmt, 3, end.timeIntervalSince1970)
                } else {
                    sqlite3_bind_null(stmt, 3)
                }
                if let dur = event.durationSeconds {
                    sqlite3_bind_double(stmt, 4, dur)
                } else {
                    sqlite3_bind_null(stmt, 4)
                }
                bindText(stmt, index: 5, value: event.kind.rawValue)
                bindText(stmt, index: 6, value: event.category.rawValue)
                bindText(stmt, index: 7, value: event.rawService)
                bindText(stmt, index: 8, value: event.appBundleID)
                bindText(stmt, index: 9, value: event.appName)
                bindOptionalText(stmt, index: 10, value: event.appPath)
                if let pid = event.pid {
                    sqlite3_bind_int(stmt, 11, pid)
                } else {
                    sqlite3_bind_null(stmt, 11)
                }
                sqlite3_bind_int(stmt, 12, event.isSystemProcess ? 1 : 0)
                bindText(stmt, index: 13, value: event.outcome.rawValue)
                bindText(stmt, index: 14, value: event.source.rawValue)
                bindText(stmt, index: 15, value: event.details)
                sqlite3_bind_int(stmt, 16, Int32(event.rawEventCount))

                let stepRC = sqlite3_step(stmt)
                guard stepRC == SQLITE_DONE else {
                    throw DatabaseError.executeFailed(String(cString: sqlite3_errmsg(db)))
                }
            }
            try Self.exec(db: db, sql: "COMMIT;")
        } catch {
            try? Self.exec(db: db, sql: "ROLLBACK;")
            throw error
        }
    }

    public func queryEvents(filter: EventQueryFilter = EventQueryFilter()) throws -> [PermissionEvent] {
        guard let db else { return [] }
        var clauses: [String] = []
        enum BindVal {
            case text(String)
            case double(Double)
            case int(Int32)
        }
        var bindings: [BindVal] = []

        if !filter.includeSystemProcesses {
            clauses.append("is_system_process = 0")
        }
        if !filter.includeRawTCCAccess {
            clauses.append("kind != 'tccPreflight'")
            clauses.append("(kind != 'tccAccess' OR (outcome != 'unknown' AND category NOT IN ('camera', 'microphone', 'screenRecording')))")
        }
        if let category = filter.category {
            clauses.append("category = ?")
            bindings.append(.text(category.rawValue))
        }
        if let bundleID = filter.bundleID, !bundleID.isEmpty {
            clauses.append("app_bundle_id = ?")
            bindings.append(.text(bundleID))
        }
        if let since = filter.since {
            clauses.append("timestamp >= ?")
            bindings.append(.double(since.timeIntervalSince1970))
        }
        let search = filter.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !search.isEmpty {
            let escapedSearch = search
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "%", with: "\\%")
                .replacingOccurrences(of: "_", with: "\\_")
            clauses.append("(app_name LIKE ? ESCAPE '\\' OR app_bundle_id LIKE ? ESCAPE '\\' OR raw_service LIKE ? ESCAPE '\\' OR details LIKE ? ESCAPE '\\')")
            let pattern = "%\(escapedSearch)%"
            bindings.append(.text(pattern))
            bindings.append(.text(pattern))
            bindings.append(.text(pattern))
            bindings.append(.text(pattern))
        }

        let whereSQL = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
        let sql = """
            SELECT id, timestamp, end_timestamp, duration_seconds, kind, category,
                   raw_service, app_bundle_id, app_name, app_path, pid,
                   is_system_process, outcome, source, details, raw_event_count
            FROM events
            \(whereSQL)
            ORDER BY timestamp DESC
            LIMIT ?;
            """
        bindings.append(.int(Int32(max(1, filter.limit))))

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw DatabaseError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }

        for (offset, val) in bindings.enumerated() {
            let idx = Int32(offset + 1)
            switch val {
            case .text(let s): bindText(stmt, index: idx, value: s)
            case .double(let d): sqlite3_bind_double(stmt, idx, d)
            case .int(let i): sqlite3_bind_int(stmt, idx, i)
            }
        }

        var results: [PermissionEvent] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            results.append(readEventRow(stmt))
        }
        return results
    }

    public func closeDanglingActiveSessions(at date: Date = Date()) throws {
        guard let db else { return }
        let sql = """
            UPDATE events
            SET outcome = 'ended',
                end_timestamp = ?,
                duration_seconds = MAX(0, ? - timestamp)
            WHERE kind = 'sensorSession' AND outcome = 'active';
            """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw DatabaseError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        let ts = date.timeIntervalSince1970
        sqlite3_bind_double(stmt, 1, ts)
        sqlite3_bind_double(stmt, 2, ts)
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE else {
            throw DatabaseError.executeFailed(String(cString: sqlite3_errmsg(db)))
        }
    }

    // MARK: - TCC Snapshot Sync & Diff (Serialized Per Scope Against Actor Reentrancy)

    private func acquireTCCSyncLock(for scope: TCCScope) async {
        while activeTCCSyncScopes.contains(scope) {
            await withCheckedContinuation { continuation in
                tccSyncWaiters[scope, default: []].append(continuation)
            }
        }
        activeTCCSyncScopes.insert(scope)
    }

    private func releaseTCCSyncLock(for scope: TCCScope) {
        activeTCCSyncScopes.remove(scope)
        if var queue = tccSyncWaiters[scope], !queue.isEmpty {
            let next = queue.removeFirst()
            tccSyncWaiters[scope] = queue
            next.resume()
        }
    }

    public func syncTCCSnapshot(
        scope: TCCScope,
        records: [TCCRecord],
        source: EventSource,
        resolver: AppIdentityResolver = .shared
    ) async throws -> [PermissionEvent] {
        await acquireTCCSyncLock(for: scope)
        defer { releaseTCCSyncLock(for: scope) }

        guard let db else { return [] }

        let existing = try fetchTCCRecords(scope: scope)
        let baselineKey = "tcc_baseline_\(scope.rawValue)"
        let hasBaseline = try getMetadata(key: baselineKey) != nil

        var existingMap: [String: TCCRecord] = [:]
        for r in existing { existingMap[r.id] = r }

        var incomingMap: [String: TCCRecord] = [:]
        for r in records { incomingMap[r.id] = r }

        var diffEvents: [PermissionEvent] = []
        let now = Date()

        if hasBaseline {
            for (key, newRec) in incomingMap {
                if let oldRec = existingMap[key] {
                    if oldRec.authValue != newRec.authValue {
                        let identity = await resolver.resolve(clientIdentifier: newRec.client)
                        let outcome: AccessOutcome = newRec.authValue.isGranted ? .allowed : .denied
                        diffEvents.append(PermissionEvent(
                            timestamp: newRec.lastModified ?? now,
                            kind: .tccGrantChanged,
                            category: newRec.category,
                            rawService: newRec.service,
                            appBundleID: identity.bundleID,
                            appName: identity.appName,
                            appPath: identity.appPath,
                            isSystemProcess: identity.isSystemProcess,
                            outcome: outcome,
                            source: source,
                            details: "[\(scope.displayName)] 授权变更：\(oldRec.authValue.displayName) → \(newRec.authValue.displayName)"
                        ))
                    }
                } else {
                    let identity = await resolver.resolve(clientIdentifier: newRec.client)
                    let outcome: AccessOutcome = newRec.authValue.isGranted ? .allowed : .denied
                    diffEvents.append(PermissionEvent(
                        timestamp: newRec.lastModified ?? now,
                        kind: .tccGrantChanged,
                        category: newRec.category,
                        rawService: newRec.service,
                        appBundleID: identity.bundleID,
                        appName: identity.appName,
                        appPath: identity.appPath,
                        isSystemProcess: identity.isSystemProcess,
                        outcome: outcome,
                        source: source,
                        details: "[\(scope.displayName)] 新增授权记录：\(newRec.authValue.displayName)"
                    ))
                }
            }

            for (key, oldRec) in existingMap where incomingMap[key] == nil {
                let identity = await resolver.resolve(clientIdentifier: oldRec.client)
                diffEvents.append(PermissionEvent(
                    timestamp: now,
                    kind: .tccGrantChanged,
                    category: oldRec.category,
                    rawService: oldRec.service,
                    appBundleID: identity.bundleID,
                    appName: identity.appName,
                    appPath: identity.appPath,
                    isSystemProcess: identity.isSystemProcess,
                    outcome: .revoked,
                    source: source,
                    details: "[\(scope.displayName)] 授权已移除（原状态：\(oldRec.authValue.displayName)）"
                ))
            }
        }

        // Persist updated TCC snapshot atomically
        try Self.exec(db: db, sql: "BEGIN IMMEDIATE TRANSACTION;")
        do {
            var delStmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "DELETE FROM tcc_records WHERE scope = ?;", -1, &delStmt, nil) == SQLITE_OK, let delStmt else {
                throw DatabaseError.prepareFailed(String(cString: sqlite3_errmsg(db)))
            }
            bindText(delStmt, index: 1, value: scope.rawValue)
            sqlite3_step(delStmt)
            sqlite3_finalize(delStmt)

            let insertSQL = """
                INSERT OR REPLACE INTO tcc_records (
                    record_key, scope, service, client, client_type,
                    auth_value, auth_reason, last_modified, indirect_object, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
                """
            var insStmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, insertSQL, -1, &insStmt, nil) == SQLITE_OK, let insStmt else {
                throw DatabaseError.prepareFailed(String(cString: sqlite3_errmsg(db)))
            }
            defer { sqlite3_finalize(insStmt) }

            let updatedTs = now.timeIntervalSince1970
            for rec in records {
                sqlite3_reset(insStmt)
                sqlite3_clear_bindings(insStmt)
                bindText(insStmt, index: 1, value: rec.id)
                bindText(insStmt, index: 2, value: rec.scope.rawValue)
                bindText(insStmt, index: 3, value: rec.service)
                bindText(insStmt, index: 4, value: rec.client)
                sqlite3_bind_int(insStmt, 5, Int32(rec.clientType))
                sqlite3_bind_int(insStmt, 6, Int32(rec.authValue.rawValue))
                sqlite3_bind_int(insStmt, 7, Int32(rec.authReason))
                if let lm = rec.lastModified {
                    sqlite3_bind_double(insStmt, 8, lm.timeIntervalSince1970)
                } else {
                    sqlite3_bind_null(insStmt, 8)
                }
                bindText(insStmt, index: 9, value: rec.indirectObjectIdentifier)
                sqlite3_bind_double(insStmt, 10, updatedTs)
                guard sqlite3_step(insStmt) == SQLITE_DONE else {
                    throw DatabaseError.executeFailed(String(cString: sqlite3_errmsg(db)))
                }
            }

            if !hasBaseline {
                try setMetadataInTransaction(db: db, key: baselineKey, value: String(updatedTs))
            }
            try Self.exec(db: db, sql: "COMMIT;")
        } catch {
            try? Self.exec(db: db, sql: "ROLLBACK;")
            throw error
        }

        if !diffEvents.isEmpty {
            try upsertEvents(diffEvents)
        }

        return diffEvents
    }

    public func fetchTCCRecords(scope: TCCScope? = nil) throws -> [TCCRecord] {
        guard let db else { return [] }
        let sql = scope == nil
            ? "SELECT scope, service, client, client_type, auth_value, auth_reason, last_modified, indirect_object FROM tcc_records;"
            : "SELECT scope, service, client, client_type, auth_value, auth_reason, last_modified, indirect_object FROM tcc_records WHERE scope = ?;"

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw DatabaseError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        if let scope {
            bindText(stmt, index: 1, value: scope.rawValue)
        }

        var rows: [TCCRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let scopeVal = TCCScope(rawValue: colText(stmt, 0)) ?? .user
            let service = colText(stmt, 1)
            let client = colText(stmt, 2)
            let clientType = Int(sqlite3_column_int(stmt, 3))
            let authVal = TCCAuthValue(rawValue: Int(sqlite3_column_int(stmt, 4))) ?? .unknown
            let authReason = Int(sqlite3_column_int(stmt, 5))
            let lastMod: Date? = sqlite3_column_type(stmt, 6) == SQLITE_NULL
                ? nil
                : Date(timeIntervalSince1970: sqlite3_column_double(stmt, 6))
            let indirect = colText(stmt, 7)

            rows.append(TCCRecord(
                scope: scopeVal,
                service: service,
                client: client,
                clientType: clientType,
                authValue: authVal,
                authReason: authReason,
                lastModified: lastMod,
                indirectObjectIdentifier: indirect
            ))
        }
        return rows
    }

    public func fetchAppSummaries(
        includeSystemProcesses: Bool,
        resolver: AppIdentityResolver = .shared
    ) async throws -> [AppPermissionSummary] {
        let tccRecords = try fetchTCCRecords(scope: nil)
        let usageStats = try fetchUsageStatsByBundle()
        let observedByBundle = try fetchObservedCategoriesByBundle()

        var groupedRecords: [String: [TCCRecord]] = [:]
        for rec in tccRecords {
            groupedRecords[rec.client, default: []].append(rec)
        }

        var allClients = Set(groupedRecords.keys)
        allClients.formUnion(usageStats.keys)

        var summaries: [AppPermissionSummary] = []
        for client in allClients {
            let identity = await resolver.resolve(clientIdentifier: client)
            if !includeSystemProcesses && identity.isSystemProcess {
                continue
            }

            let recs = groupedRecords[client] ?? []
            var entries = recs.map { rec in
                AppPermissionEntry(
                    category: rec.category,
                    rawService: rec.service,
                    scope: rec.scope,
                    authValue: rec.authValue,
                    lastModified: rec.lastModified,
                    indirectObject: rec.indirectObjectIdentifier
                )
            }

            let existingCategories = Set(entries.map(\.category))
            let observedList = (observedByBundle[client] ?? []) + (identity.bundleID != client ? (observedByBundle[identity.bundleID] ?? []) : [])
            var addedObserved = Set<PermissionCategory>()
            for obs in observedList where !existingCategories.contains(obs.category) && addedObserved.insert(obs.category).inserted {
                entries.append(
                    AppPermissionEntry(
                        category: obs.category,
                        rawService: obs.rawService,
                        scope: .user,
                        authValue: obs.wasDenied ? .denied : .allowed,
                        lastModified: obs.lastTimestamp,
                        indirectObject: "LIVE_OBSERVED"
                    )
                )
            }

            entries.sort { lhs, rhs in
                if lhs.authValue.isGranted != rhs.authValue.isGranted {
                    return lhs.authValue.isGranted
                }
                return lhs.category.displayName < rhs.category.displayName
            }

            let stats = usageStats[client] ?? usageStats[identity.bundleID]
            summaries.append(AppPermissionSummary(
                bundleID: identity.bundleID,
                appName: identity.appName,
                appPath: identity.appPath,
                isSystemProcess: identity.isSystemProcess,
                permissions: entries,
                lastUsedAt: stats?.lastUsed,
                totalEventCount: stats?.count ?? 0
            ))
        }

        // Deduplicate by resolved bundleID if a path and bundleID mapped to same app
        var merged: [String: AppPermissionSummary] = [:]
        for item in summaries {
            if let existing = merged[item.bundleID] {
                let combinedPerms = Array(Dictionary(grouping: existing.permissions + item.permissions, by: \.id).values.compactMap(\.first))
                let latest = [existing.lastUsedAt, item.lastUsedAt].compactMap { $0 }.max()
                merged[item.bundleID] = AppPermissionSummary(
                    bundleID: existing.bundleID,
                    appName: existing.appName,
                    appPath: existing.appPath ?? item.appPath,
                    isSystemProcess: existing.isSystemProcess && item.isSystemProcess,
                    permissions: combinedPerms,
                    lastUsedAt: latest,
                    totalEventCount: max(existing.totalEventCount, item.totalEventCount)
                )
            } else {
                merged[item.bundleID] = item
            }
        }

        return merged.values.sorted { lhs, rhs in
            if let lDate = lhs.lastUsedAt, let rDate = rhs.lastUsedAt, lDate != rDate {
                return lDate > rDate
            }
            if lhs.lastUsedAt != nil && rhs.lastUsedAt == nil { return true }
            if lhs.lastUsedAt == nil && rhs.lastUsedAt != nil { return false }
            if lhs.grantedPermissions.count != rhs.grantedPermissions.count {
                return lhs.grantedPermissions.count > rhs.grantedPermissions.count
            }
            return lhs.appName.localizedCaseInsensitiveCompare(rhs.appName) == .orderedAscending
        }
    }

    private func fetchUsageStatsByBundle() throws -> [String: (lastUsed: Date, count: Int)] {
        guard let db else { return [:] }
        let sql = """
            SELECT app_bundle_id, MAX(timestamp), COUNT(*)
            FROM events
            WHERE kind != 'tccPreflight' AND outcome != 'unknown'
            GROUP BY app_bundle_id;
            """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw DatabaseError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }

        var stats: [String: (Date, Int)] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            let bundle = colText(stmt, 0)
            let maxTs = sqlite3_column_double(stmt, 1)
            let count = Int(sqlite3_column_int(stmt, 2))
            stats[bundle] = (Date(timeIntervalSince1970: maxTs), count)
        }
        return stats
    }

    private struct ObservedCategoryUsage {
        let category: PermissionCategory
        let rawService: String
        let wasDenied: Bool
        let lastTimestamp: Date
    }

    private func fetchObservedCategoriesByBundle() throws -> [String: [ObservedCategoryUsage]] {
        guard let db else { return [:] }
        let sql = """
            SELECT app_bundle_id, category, MAX(raw_service), MAX(CASE WHEN outcome != 'denied' THEN 1 ELSE 0 END), MAX(timestamp)
            FROM events
            WHERE kind != 'tccPreflight' AND outcome != 'unknown'
            GROUP BY app_bundle_id, category;
            """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw DatabaseError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }

        var map: [String: [ObservedCategoryUsage]] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            let bundle = colText(stmt, 0)
            let catRaw = colText(stmt, 1)
            let rawSvc = colText(stmt, 2)
            let allowedAny = sqlite3_column_int(stmt, 3) > 0
            let maxTs = sqlite3_column_double(stmt, 4)
            let category = PermissionCategory(rawValue: catRaw) ?? PermissionCategory.fromTCCService(rawSvc)
            map[bundle, default: []].append(
                ObservedCategoryUsage(
                    category: category,
                    rawService: rawSvc,
                    wasDenied: !allowedAny,
                    lastTimestamp: Date(timeIntervalSince1970: maxTs)
                )
            )
        }
        return map
    }

    // MARK: - Maintenance & Stats

    @discardableResult
    public func pruneEvents(olderThanDays days: Int) throws -> Int {
        guard let db, days > 0 else { return 0 }
        let cutoff = Date().addingTimeInterval(-Double(days) * 86400).timeIntervalSince1970
        let sql = "DELETE FROM events WHERE timestamp < ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw DatabaseError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, cutoff)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw DatabaseError.executeFailed(String(cString: sqlite3_errmsg(db)))
        }
        return Int(sqlite3_changes(db))
    }

    public func totalEventCount() throws -> Int {
        guard let db else { return 0 }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM events;", -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return 0
        }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int(stmt, 0)) : 0
    }

    public func databaseFileSizeBytes() -> Int64 {
        guard path != ":memory:" else { return 0 }
        let fm = FileManager.default
        let paths = [path, path + "-wal", path + "-shm"]
        return paths.reduce(0) { sum, p in
            let size = (try? fm.attributesOfItem(atPath: p)[.size] as? NSNumber)?.int64Value ?? 0
            return sum + size
        }
    }

    // MARK: - Helpers

    private func getMetadata(key: String) throws -> String? {
        guard let db else { return nil }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT value FROM metadata WHERE key = ?;", -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw DatabaseError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: key)
        if sqlite3_step(stmt) == SQLITE_ROW {
            return colText(stmt, 0)
        }
        return nil
    }

    private func setMetadataInTransaction(db: OpaquePointer, key: String, value: String) throws {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO metadata (key, value) VALUES (?, ?);", -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw DatabaseError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: key)
        bindText(stmt, index: 2, value: value)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw DatabaseError.executeFailed(String(cString: sqlite3_errmsg(db)))
        }
    }

    private func readEventRow(_ stmt: OpaquePointer) -> PermissionEvent {
        let id = colText(stmt, 0)
        let ts = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 1))
        let endTs: Date? = sqlite3_column_type(stmt, 2) == SQLITE_NULL
            ? nil : Date(timeIntervalSince1970: sqlite3_column_double(stmt, 2))
        let dur: Double? = sqlite3_column_type(stmt, 3) == SQLITE_NULL
            ? nil : sqlite3_column_double(stmt, 3)
        let kind = EventKind(rawValue: colText(stmt, 4)) ?? .tccAccess
        let category = PermissionCategory(rawValue: colText(stmt, 5)) ?? .other
        let rawService = colText(stmt, 6)
        let bundleID = colText(stmt, 7)
        let appName = colText(stmt, 8)
        let appPath: String? = sqlite3_column_type(stmt, 9) == SQLITE_NULL ? nil : colText(stmt, 9)
        let pid: Int32? = sqlite3_column_type(stmt, 10) == SQLITE_NULL ? nil : sqlite3_column_int(stmt, 10)
        let isSys = sqlite3_column_int(stmt, 11) != 0
        let outcome = AccessOutcome(rawValue: colText(stmt, 12)) ?? .unknown
        let source = EventSource(rawValue: colText(stmt, 13)) ?? .unifiedLog
        let details = colText(stmt, 14)
        let rawCount = Int(sqlite3_column_int(stmt, 15))

        return PermissionEvent(
            id: id,
            timestamp: ts,
            endTimestamp: endTs,
            durationSeconds: dur,
            kind: kind,
            category: category,
            rawService: rawService,
            appBundleID: bundleID,
            appName: appName,
            appPath: appPath,
            pid: pid,
            isSystemProcess: isSys,
            outcome: outcome,
            source: source,
            details: details,
            rawEventCount: rawCount
        )
    }

    private func bindText(_ stmt: OpaquePointer, index: Int32, value: String) {
        sqlite3_bind_text(stmt, index, value, -1, sqliteTransient)
    }

    private func bindOptionalText(_ stmt: OpaquePointer, index: Int32, value: String?) {
        if let value {
            sqlite3_bind_text(stmt, index, value, -1, sqliteTransient)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func colText(_ stmt: OpaquePointer, _ idx: Int32) -> String {
        guard let cStr = sqlite3_column_text(stmt, idx) else { return "" }
        return String(cString: cStr)
    }
}
