import Darwin
import Foundation
import os

public enum HelperConstants {
    public static let socketPath = "/var/run/com.nosnitch.helper.sock"
    public static let daemonLabel = "com.nosnitch.helper"
    public static let daemonPlistPath = "/Library/LaunchDaemons/com.nosnitch.helper.plist"
    public static let installedHelperBinaryPath = "/Library/PrivilegedHelperTools/NoSnitchHelper"
}

public enum HelperMessage: Codable, Sendable {
    case systemTCCSnapshot(records: [TCCRecord], timestamp: Date)
    case logSignal(ParsedLogSignal)
    case status(helperPID: Int32, systemTCCReadable: Bool, uptimeSeconds: Double)
}

/// Read-only Unix Domain Socket client that subscribes to the optional root LaunchDaemon helper.
/// Gracefully degrades when the helper is not installed.
/// Uses lock-protected fd shutdown in `stop()` so stopping while blocked in `read()` NEVER deadlocks.
public final class HelperIPCClient: @unchecked Sendable {
    private struct State {
        var isRunning = false
        var currentFD: Int32 = -1
    }

    private let socketPath: String
    private let queue = DispatchQueue(label: "com.nosnitch.ipc.client", qos: .utility)
    private let stateLock = OSAllocatedUnfairLock(initialState: State())
    private let onMessage: @Sendable (HelperMessage) -> Void
    private let onConnectionChange: @Sendable (Bool) -> Void

    public init(
        socketPath: String = HelperConstants.socketPath,
        onMessage: @escaping @Sendable (HelperMessage) -> Void,
        onConnectionChange: @escaping @Sendable (Bool) -> Void
    ) {
        self.socketPath = socketPath
        self.onMessage = onMessage
        self.onConnectionChange = onConnectionChange
    }

    deinit {
        stop()
    }

    public func start() {
        let shouldStart = stateLock.withLock { state -> Bool in
            guard !state.isRunning else { return false }
            state.isRunning = true
            return true
        }
        guard shouldStart else { return }

        queue.async { [weak self] in
            self?.connectLoop()
        }
    }

    /// Lock-free of `queue` — immediately shuts down the active socket descriptor to unblock `Darwin.read()`
    /// without ever calling `queue.sync` (preventing Quit deadlock when connected to the helper).
    public func stop() {
        let fdToClose = stateLock.withLock { state -> Int32 in
            state.isRunning = false
            let fd = state.currentFD
            state.currentFD = -1
            return fd
        }
        if fdToClose >= 0 {
            Darwin.shutdown(fdToClose, SHUT_RDWR)
            Darwin.close(fdToClose)
        }
    }

    private var isRunning: Bool {
        stateLock.withLock { $0.isRunning }
    }

    private func connectLoop() {
        guard isRunning else { return }

        guard FileManager.default.fileExists(atPath: socketPath) else {
            onConnectionChange(false)
            scheduleReconnect(delay: 10.0)
            return
        }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            onConnectionChange(false)
            scheduleReconnect(delay: 10.0)
            return
        }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        _ = socketPath.withCString { cStr in
            withUnsafeMutablePointer(to: &addr.sun_path.0) { ptr in
                strncpy(ptr, cStr, maxLen - 1)
            }
        }

        let connectRC = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }

        guard connectRC == 0 else {
            Darwin.close(fd)
            onConnectionChange(false)
            scheduleReconnect(delay: 8.0)
            return
        }

        let registered = stateLock.withLock { state -> Bool in
            guard state.isRunning else { return false }
            state.currentFD = fd
            return true
        }
        guard registered else {
            Darwin.close(fd)
            return
        }

        onConnectionChange(true)

        // Read newline-delimited JSON messages until EOF/error/shutdown
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 8192)
        let newline = UInt8(ascii: "\n")

        while isRunning {
            let n = Darwin.read(fd, &chunk, chunk.count)
            if n < 0 && errno == EINTR {
                continue
            }
            if n <= 0 {
                break
            }
            buffer.append(contentsOf: chunk[0..<n])
            while let nlRange = buffer.firstRange(of: Data([newline])) {
                let line = buffer.subdata(in: buffer.startIndex..<nlRange.lowerBound)
                buffer.removeSubrange(buffer.startIndex..<nlRange.upperBound)
                if let msg = try? decoder.decode(HelperMessage.self, from: line) {
                    onMessage(msg)
                }
            }
            if buffer.count > 2_000_000 {
                buffer.removeAll(keepingCapacity: false)
            }
        }

        let shouldCloseHere = stateLock.withLock { state -> Bool in
            if state.currentFD == fd {
                state.currentFD = -1
                return true
            }
            return false
        }
        if shouldCloseHere {
            Darwin.close(fd)
        }

        onConnectionChange(false)
        scheduleReconnect(delay: 5.0)
    }

    private func scheduleReconnect(delay: TimeInterval) {
        guard isRunning else { return }
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.connectLoop()
        }
    }
}
