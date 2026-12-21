import Darwin
import Foundation
import SQLite3

public enum TCCReadResult: Sendable {
    case success([TCCRecord])
    case permissionDenied
    case notFound
    case failed(String)
}

/// Safe read-only reader for macOS TCC.db (both user-level and system-level).
public struct TCCDatabaseReader: Sendable {
    public static var userTCCPath: String {
        NSHomeDirectory() + "/Library/Application Support/com.apple.TCC/TCC.db"
    }

    public static let systemTCCPath = "/Library/Application Support/com.apple.TCC/TCC.db"

    public static func hasFullDiskAccess() -> Bool {
        // Attempting to open the user's TCC.db (or Safari/Mail protected file) reliably tests FDA on macOS.
        let path = userTCCPath
        let fd = open(path, O_RDONLY)
        if fd >= 0 {
            close(fd)
            return true
        }
        return false
    }

    public static func read(scope: TCCScope, customPath: String? = nil) -> TCCReadResult {
        let path = customPath ?? (scope == .user ? userTCCPath : systemTCCPath)
        guard FileManager.default.fileExists(atPath: path) else {
            return .notFound
        }

        let fd = open(path, O_RDONLY)
        if fd < 0 {
            if errno == EPERM || errno == EACCES {
                return .permissionDenied
            }
            return .failed("open(\(path)) failed: errno=\(errno)")
        }
        close(fd)

        var db: OpaquePointer?
        // Open read-only with URI mode so we never lock tccd or modify WAL files.
        let uri = "file:\(path)?mode=ro"
        let rc = sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil)
        if rc != SQLITE_OK || db == nil {
            if let db { sqlite3_close(db) }
            // Fallback: copy to a temporary snapshot if SQLite cannot create -shm in protected directory
            return readViaTemporaryCopy(path: path, scope: scope)
        }
        defer { sqlite3_close(db) }

        sqlite3_busy_timeout(db, 1500)
        switch queryRecords(db: db!, scope: scope) {
        case .success(let records):
            return .success(records)
        case .failed:
            return readViaTemporaryCopy(path: path, scope: scope)
        case .permissionDenied:
            return .permissionDenied
        case .notFound:
            return .notFound
        }
    }

    private static func readViaTemporaryCopy(path: String, scope: TCCScope) -> TCCReadResult {
        // Retry once in case tccd checkpoints WAL mid-copy so we never accept a torn snapshot.
        for attempt in 1...2 {
            let tmpDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("nosnitch-tcc-\(UUID().uuidString)", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            } catch {
                return .failed(error.localizedDescription)
            }
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            let dst = tmpDir.appendingPathComponent("TCC.db")
            do {
                try FileManager.default.copyItem(atPath: path, toPath: dst.path)
                for suffix in ["-wal", "-shm"] {
                    let sidecar = path + suffix
                    if FileManager.default.fileExists(atPath: sidecar) {
                        try? FileManager.default.copyItem(atPath: sidecar, toPath: dst.path + suffix)
                    }
                }
            } catch {
                return .permissionDenied
            }

            var db: OpaquePointer?
            guard sqlite3_open_v2(dst.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
                if let db { sqlite3_close(db) }
                if attempt == 2 { return .failed("无法打开临时 TCC 快照") }
                usleep(50_000)
                continue
            }
            defer { sqlite3_close(db) }

            let result = queryRecords(db: db, scope: scope)
            if case .success = result {
                return result
            }
            if attempt == 2 {
                return result
            }
            usleep(50_000)
        }
        return .failed("无法读取临时 TCC 快照")
    }

    private static func queryRecords(db: OpaquePointer, scope: TCCScope) -> TCCReadResult {
        // Inspect columns to stay compatible across macOS versions; abort if schema inspection fails (e.g. SQLITE_BUSY).
        guard let columns = fetchTableColumns(db: db, table: "access"), !columns.isEmpty else {
            return .failed("无法读取 TCC access 表结构: \(String(cString: sqlite3_errmsg(db)))")
        }
        let hasAuthValue = columns.contains("auth_value")
        let hasAuthReason = columns.contains("auth_reason")
        let hasLastModified = columns.contains("last_modified")
        let hasIndirect = columns.contains("indirect_object_identifier")

        let authCol = hasAuthValue ? "auth_value" : "allowed"
        let reasonCol = hasAuthReason ? "auth_reason" : "0"
        let modCol = hasLastModified ? "last_modified" : "NULL"
        let indirectCol = hasIndirect ? "COALESCE(indirect_object_identifier, 'UNUSED')" : "'UNUSED'"

        let sql = "SELECT service, client, client_type, \(authCol), \(reasonCol), \(modCol), \(indirectCol) FROM access;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return .failed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }

        var records: [TCCRecord] = []
        var stepRC: Int32 = SQLITE_ROW
        while true {
            stepRC = sqlite3_step(stmt)
            if stepRC != SQLITE_ROW {
                break
            }
            let service = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
            let client = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
            guard !service.isEmpty, !client.isEmpty else { continue }

            let clientType = Int(sqlite3_column_int(stmt, 2))
            let rawAuth = Int(sqlite3_column_int(stmt, 3))
            let authValue: TCCAuthValue
            if hasAuthValue {
                authValue = TCCAuthValue(rawValue: rawAuth) ?? .unknown
            } else {
                authValue = rawAuth != 0 ? .allowed : .denied
            }
            let authReason = Int(sqlite3_column_int(stmt, 4))
            let lastMod: Date?
            if sqlite3_column_type(stmt, 5) == SQLITE_NULL {
                lastMod = nil
            } else {
                let ts = sqlite3_column_double(stmt, 5)
                lastMod = ts > 0 ? Date(timeIntervalSince1970: ts) : nil
            }
            let indirect = sqlite3_column_text(stmt, 6).map { String(cString: $0) } ?? "UNUSED"

            records.append(TCCRecord(
                scope: scope,
                service: service,
                client: client,
                clientType: clientType,
                authValue: authValue,
                authReason: authReason,
                lastModified: lastMod,
                indirectObjectIdentifier: indirect
            ))
        }

        // CRITICAL: Only accept snapshot when SQLite reached SQLITE_DONE cleanly!
        // A partial read interrupted by SQLITE_BUSY / I/O error would otherwise trigger false revocation alerts.
        guard stepRC == SQLITE_DONE else {
            return .failed("TCC.db 读取中断 (rc=\(stepRC)): \(String(cString: sqlite3_errmsg(db)))")
        }
        return .success(records)
    }

    private static func fetchTableColumns(db: OpaquePointer, table: String) -> Set<String>? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA table_info(\(table));", -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return nil
        }
        defer { sqlite3_finalize(stmt) }
        var cols: Set<String> = []
        var stepRC: Int32 = SQLITE_ROW
        while true {
            stepRC = sqlite3_step(stmt)
            if stepRC != SQLITE_ROW { break }
            if let ptr = sqlite3_column_text(stmt, 1) {
                cols.insert(String(cString: ptr))
            }
        }
        guard stepRC == SQLITE_DONE else { return nil }
        return cols
    }
}

/// Event-driven filesystem watcher for TCC.db changes (runs on .utility QoS queue, Apple Silicon E-cores).
public final class TCCDatabaseWatcher: @unchecked Sendable {
    private let scope: TCCScope
    private let path: String
    private let queue = DispatchQueue(label: "com.nosnitch.monitor.tcc", qos: .utility)
    private let onSnapshot: @Sendable (TCCScope, TCCReadResult) -> Void

    private var dirSource: DispatchSourceFileSystemObject?
    private var dirFD: Int32 = -1
    private var debounceWorkItem: DispatchWorkItem?
    private var periodicTimer: DispatchSourceTimer?

    public init(
        scope: TCCScope,
        path: String? = nil,
        onSnapshot: @escaping @Sendable (TCCScope, TCCReadResult) -> Void
    ) {
        self.scope = scope
        self.path = path ?? (scope == .user ? TCCDatabaseReader.userTCCPath : TCCDatabaseReader.systemTCCPath)
        self.onSnapshot = onSnapshot
    }

    deinit {
        stop()
    }

    public func start() {
        queue.async { [weak self] in
            guard let self else { return }
            self.triggerReadNow()
            self.setupDirectoryWatcher()
            self.setupLowFrequencyBackupTimer()
        }
    }

    public func triggerRefresh() {
        queue.async { [weak self] in
            self?.triggerReadNow()
        }
    }

    public func stop() {
        queue.sync {
            self.debounceWorkItem?.cancel()
            self.debounceWorkItem = nil
            self.periodicTimer?.cancel()
            self.periodicTimer = nil
            self.dirSource?.cancel()
            self.dirSource = nil
            self.dirFD = -1
        }
    }

    private func setupDirectoryWatcher() {
        let dirPath = (path as NSString).deletingLastPathComponent
        let fd = open(dirPath, O_EVTONLY)
        guard fd >= 0 else { return }
        dirFD = fd

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .extend, .attrib],
            queue: queue
        )
        source.setEventHandler { [weak self] in
            self?.scheduleDebouncedRead()
        }
        source.setCancelHandler { [fd] in
            close(fd)
        }
        dirSource = source
        source.resume()
    }

    private func setupLowFrequencyBackupTimer() {
        // Gentle 60-second fallback timer with 10s leeway so macOS coalesces wakeups on E-cores.
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 60, repeating: 60, leeway: .seconds(10))
        timer.setEventHandler { [weak self] in
            self?.triggerReadNow()
        }
        periodicTimer = timer
        timer.resume()
    }

    private func scheduleDebouncedRead() {
        debounceWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.triggerReadNow()
        }
        debounceWorkItem = item
        queue.asyncAfter(deadline: .now() + 0.6, execute: item)
    }

    private func triggerReadNow() {
        let result = TCCDatabaseReader.read(scope: scope, customPath: path)
        onSnapshot(scope, result)
    }
}
