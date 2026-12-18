import Darwin
import Foundation
import NoSnitchCore

/// Minimal, read-only privileged helper daemon for No Snitch.
/// Streams system-level TCC snapshots and unified log permission events over a local Unix socket.
/// Accepts NO commands from clients (strictly one-way read-only telemetry).
final class HelperServer: @unchecked Sendable {
    private let socketPath: String
    private let startedAt = Date()
    private let ioQueue = DispatchQueue(label: "com.nosnitch.helper.io", qos: .utility)
    private let acceptQueue = DispatchQueue(label: "com.nosnitch.helper.accept", qos: .utility)

    private var serverFD: Int32 = -1
    private var clients: Set<Int32> = []
    private var latestSystemRecords: [TCCRecord] = []
    private var systemTCCReadable = false

    private var tccWatcher: TCCDatabaseWatcher?
    private var logMonitor: UnifiedLogMonitor?
    private var heartbeatTimer: DispatchSourceTimer?

    init(socketPath: String = HelperConstants.socketPath) {
        self.socketPath = socketPath
    }

    func run() -> Never {
        signal(SIGPIPE, SIG_IGN)

        guard setupListeningSocket() else {
            fputs("[NoSnitchHelper] Failed to bind socket at \(socketPath)\n", stderr)
            exit(1)
        }

        // Watch system-level TCC database (/Library/Application Support/com.apple.TCC/TCC.db)
        let watcher = TCCDatabaseWatcher(scope: .system) { [weak self] _, result in
            self?.handleSystemTCCResult(result)
        }
        tccWatcher = watcher
        watcher.start()

        // Stream root-visible unified logs
        let monitor = UnifiedLogMonitor(onSignal: { [weak self] signal in
            self?.broadcast(.logSignal(signal))
        })
        logMonitor = monitor
        monitor.start()

        // Gentle 30-second heartbeat (coalesced on Apple Silicon E-cores)
        let timer = DispatchSource.makeTimerSource(queue: ioQueue)
        timer.schedule(deadline: .now() + 30, repeating: 30, leeway: .seconds(5))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.broadcast(self.currentStatusMessage())
        }
        heartbeatTimer = timer
        timer.resume()

        // Accept incoming local client connections
        acceptQueue.async { [weak self] in
            self?.acceptLoop()
        }

        dispatchMain()
    }

    private func setupListeningSocket() -> Bool {
        unlink(socketPath)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        _ = socketPath.withCString { cStr in
            withUnsafeMutablePointer(to: &addr.sun_path.0) { ptr in
                strncpy(ptr, cStr, maxLen - 1)
            }
        }

        let bindRC = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindRC == 0 else {
            close(fd)
            return false
        }

        // Allow local user-space No Snitch app to connect (strictly read-only telemetry)
        chmod(socketPath, 0o666)

        guard listen(fd, 8) == 0 else {
            close(fd)
            return false
        }

        serverFD = fd
        return true
    }

    private func acceptLoop() {
        while serverFD >= 0 {
            let clientFD = accept(serverFD, nil, nil)
            guard clientFD >= 0 else {
                if errno == EINTR { continue }
                usleep(100_000)
                continue
            }

            // Prevent SIGPIPE per-socket as an extra safeguard
            var noSigPipe: Int32 = 1
            setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

            ioQueue.async { [weak self] in
                guard let self else {
                    close(clientFD)
                    return
                }
                self.clients.insert(clientFD)
                self.send(self.currentStatusMessage(), to: clientFD)
                if !self.latestSystemRecords.isEmpty {
                    self.send(.systemTCCSnapshot(records: self.latestSystemRecords, timestamp: Date()), to: clientFD)
                }
            }
        }
    }

    private func handleSystemTCCResult(_ result: TCCReadResult) {
        ioQueue.async { [weak self] in
            guard let self else { return }
            switch result {
            case .success(let records):
                self.systemTCCReadable = true
                self.latestSystemRecords = records
                self.broadcastLocked(.systemTCCSnapshot(records: records, timestamp: Date()))
                self.broadcastLocked(self.currentStatusMessage())
            case .permissionDenied, .notFound, .failed:
                self.systemTCCReadable = false
                self.broadcastLocked(self.currentStatusMessage())
            }
        }
    }

    private func currentStatusMessage() -> HelperMessage {
        .status(
            helperPID: getpid(),
            systemTCCReadable: systemTCCReadable,
            uptimeSeconds: Date().timeIntervalSince(startedAt)
        )
    }

    private func broadcast(_ message: HelperMessage) {
        ioQueue.async { [weak self] in
            self?.broadcastLocked(message)
        }
    }

    private func broadcastLocked(_ message: HelperMessage) {
        guard !clients.isEmpty else { return }
        guard let payload = encode(message) else { return }

        var deadClients: [Int32] = []
        for fd in clients {
            if !writeAll(payload, to: fd) {
                deadClients.append(fd)
            }
        }
        for fd in deadClients {
            clients.remove(fd)
            close(fd)
        }
    }

    private func send(_ message: HelperMessage, to fd: Int32) {
        guard let payload = encode(message) else { return }
        if !writeAll(payload, to: fd) {
            clients.remove(fd)
            close(fd)
        }
    }

    private func encode(_ message: HelperMessage) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard var data = try? encoder.encode(message) else { return nil }
        data.append(UInt8(ascii: "\n"))
        return data
    }

    private func writeAll(_ data: Data, to fd: Int32) -> Bool {
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return true }
            var totalSent = 0
            while totalSent < data.count {
                let n = Darwin.write(fd, base.advanced(by: totalSent), data.count - totalSent)
                if n <= 0 {
                    if errno == EINTR { continue }
                    return false
                }
                totalSent += n
            }
            return true
        }
    }
}

let server = HelperServer()
server.run()
