import Darwin
import Foundation
import NoSnitchCore
import Security

/// Minimal, read-only privileged helper daemon for No Snitch.
/// Streams system-level TCC snapshots and unified log permission events over a local Unix socket.
/// Accepts NO commands from clients (strictly one-way read-only telemetry).
final class HelperServer: @unchecked Sendable {
    private static let maxClients = 8
    private static let allowedClientIdentifier = "com.nosnitch.app"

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

        var bound = false
        for attempt in 1...3 {
            if setupListeningSocket() {
                bound = true
                break
            }
            fputs("[NoSnitchHelper] Failed to bind socket at \(socketPath) (attempt \(attempt)/3)\n", stderr)
            sleep(1)
        }
        guard bound else {
            fputs("[NoSnitchHelper] Giving up binding socket at \(socketPath)\n", stderr)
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
            self.broadcastLocked(self.currentStatusMessage())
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

        // Keep the socket closed to others until listen() is ready below.
        let prevMask = umask(0o177)
        let bindRC = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        umask(prevMask)

        guard bindRC == 0 else {
            close(fd)
            return false
        }

        // World-connectable on purpose: the daemon starts at boot, before anyone has logged in, so the
        // file mode cannot name the future console user. Access control is enforced per connection by
        // `isAuthorizedPeer` (uid, then code signature).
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

            // Authenticate peer UID + PID + code signature before admitting client
            guard Self.isAuthorizedPeer(fd: clientFD) else {
                fputs("[NoSnitchHelper] Rejected unauthorized socket client\n", stderr)
                close(clientFD)
                continue
            }

            // Prevent SIGPIPE and enforce non-blocking I/O so one slow/stalled client can NEVER stall ioQueue
            var noSigPipe: Int32 = 1
            setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
            let flags = fcntl(clientFD, F_GETFL, 0)
            if flags >= 0 {
                _ = fcntl(clientFD, F_SETFL, flags | O_NONBLOCK)
            }

            ioQueue.async { [weak self] in
                guard let self else {
                    close(clientFD)
                    return
                }
                guard self.clients.count < Self.maxClients else {
                    fputs("[NoSnitchHelper] Max client limit reached, closing connection\n", stderr)
                    close(clientFD)
                    return
                }
                self.clients.insert(clientFD)
                self.send(self.currentStatusMessage(), to: clientFD)
                if self.clients.contains(clientFD), !self.latestSystemRecords.isEmpty {
                    self.send(.systemTCCSnapshot(records: self.latestSystemRecords, timestamp: Date()), to: clientFD)
                }
            }
        }
    }

    private static func activeConsoleOwner() -> (uid: uid_t, gid: gid_t)? {
        var st = stat()
        guard stat("/dev/console", &st) == 0 else { return nil }
        return (st.st_uid, st.st_gid)
    }

    private static func isAuthorizedPeer(fd: Int32) -> Bool {
        var peerUID: uid_t = 0
        var peerGID: gid_t = 0
        guard getpeereid(fd, &peerUID, &peerGID) == 0 else {
            return false
        }

        // Only allow root or the active GUI console user
        let consoleUID = activeConsoleOwner()?.uid
        let uidAllowed = (peerUID == 0) || (consoleUID != nil && consoleUID != 0 && peerUID == consoleUID)
        guard uidAllowed else { return false }

        // Obtain peer PID via LOCAL_PEERPID and verify its code signature & signing identifier
        var peerPID: pid_t = 0
        var pidLen = socklen_t(MemoryLayout<pid_t>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &peerPID, &pidLen) == 0, peerPID > 0 else {
            return false
        }

        var guestCode: SecCode?
        let attrs = [kSecGuestAttributePid: NSNumber(value: peerPID)] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attrs, [], &guestCode) == errSecSuccess,
              let guestCode
        else { return false }

        guard SecCodeCheckValidity(guestCode, [], nil) == errSecSuccess else {
            return false
        }

        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(guestCode, [], &staticCode) == errSecSuccess,
              let staticCode
        else { return false }

        var infoCF: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(staticCode, flags, &infoCF) == errSecSuccess,
              let info = infoCF as? [String: Any],
              let identifier = info[kSecCodeInfoIdentifier as String] as? String
        else { return false }

        guard identifier == allowedClientIdentifier else { return false }

        // If helper itself has a Developer Team ID, require peer to carry the exact same Team ID
        if let helperTeam = Self.selfTeamIdentifier(), !helperTeam.isEmpty {
            let peerTeam = info[kSecCodeInfoTeamIdentifier as String] as? String
            guard peerTeam == helperTeam else { return false }
        }

        return true
    }

    private static func selfTeamIdentifier() -> String? {
        var selfCode: SecCode?
        guard SecCodeCopySelf([], &selfCode) == errSecSuccess, let selfCode else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(selfCode, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var infoCF: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(staticCode, flags, &infoCF) == errSecSuccess,
              let info = infoCF as? [String: Any]
        else { return nil }
        return info[kSecCodeInfoTeamIdentifier as String] as? String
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
            if !writeNonBlocking(payload, to: fd) {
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
        if !writeNonBlocking(payload, to: fd) {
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

    /// Non-blocking write with brief poll budget (50ms) so a full send buffer disconnects the stalled client
    /// rather than blocking `ioQueue` indefinitely.
    private func writeNonBlocking(_ data: Data, to fd: Int32) -> Bool {
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return true }
            var totalSent = 0
            var stalledRetries = 0
            while totalSent < data.count {
                let n = Darwin.write(fd, base.advanced(by: totalSent), data.count - totalSent)
                if n > 0 {
                    totalSent += n
                    stalledRetries = 0
                    continue
                }
                if n < 0 && errno == EINTR {
                    continue
                }
                if n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) {
                    stalledRetries += 1
                    if stalledRetries > 2 {
                        return false
                    }
                    var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                    let ready = Darwin.poll(&pfd, 1, 25)
                    if ready <= 0 || (pfd.revents & Int16(POLLERR | POLLHUP | POLLNVAL)) != 0 {
                        return false
                    }
                    continue
                }
                return false
            }
            return true
        }
    }
}

let server = HelperServer()
server.run()
