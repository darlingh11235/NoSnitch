import Foundation

public enum EventKind: String, Codable, Sendable, CaseIterable {
    case sensorSession
    case tccAccess
    case tccPreflight
    case tccGrantChanged

    public var displayName: String {
        switch self {
        case .sensorSession: return "传感器会话"
        case .tccAccess: return "权限调用"
        case .tccPreflight: return "状态预检"
        case .tccGrantChanged: return "授权变更"
        }
    }
}

public enum AccessOutcome: String, Codable, Sendable, CaseIterable {
    case active
    case ended
    case allowed
    case denied
    case revoked
    case unknown

    public var displayName: String {
        switch self {
        case .active: return "正在使用"
        case .ended: return "已结束"
        case .allowed: return "已允许"
        case .denied: return "已拒绝"
        case .revoked: return "已撤销"
        case .unknown: return "未授权/仅探测"
        }
    }
}

public enum EventSource: String, Codable, Sendable {
    case coreAudio
    case coreMediaIO
    case unifiedLog
    case tccDatabase
    case privilegedHelper

    public var displayName: String {
        switch self {
        case .coreAudio: return "CoreAudio"
        case .coreMediaIO: return "CoreMediaIO"
        case .unifiedLog: return "Unified Log"
        case .tccDatabase: return "TCC 数据库"
        case .privilegedHelper: return "特权助手"
        }
    }
}

public struct PermissionEvent: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let timestamp: Date
    public var endTimestamp: Date?
    public var durationSeconds: Double?
    public let kind: EventKind
    public let category: PermissionCategory
    public let rawService: String
    public let appBundleID: String
    public let appName: String
    public let appPath: String?
    public let pid: Int32?
    public let isSystemProcess: Bool
    public var outcome: AccessOutcome
    public let source: EventSource
    public var details: String
    public var rawEventCount: Int

    public init(
        id: String = UUID().uuidString,
        timestamp: Date = Date(),
        endTimestamp: Date? = nil,
        durationSeconds: Double? = nil,
        kind: EventKind,
        category: PermissionCategory,
        rawService: String,
        appBundleID: String,
        appName: String,
        appPath: String? = nil,
        pid: Int32? = nil,
        isSystemProcess: Bool = false,
        outcome: AccessOutcome,
        source: EventSource,
        details: String = "",
        rawEventCount: Int = 1
    ) {
        self.id = id
        self.timestamp = timestamp
        self.endTimestamp = endTimestamp
        self.durationSeconds = durationSeconds
        self.kind = kind
        self.category = category
        self.rawService = rawService
        self.appBundleID = appBundleID
        self.appName = appName
        self.appPath = appPath
        self.pid = pid
        self.isSystemProcess = isSystemProcess
        self.outcome = outcome
        self.source = source
        self.details = details
        self.rawEventCount = rawEventCount
    }

    public var formattedDuration: String? {
        let seconds: Double
        if let durationSeconds {
            seconds = durationSeconds
        } else if let endTimestamp {
            seconds = max(0, endTimestamp.timeIntervalSince(timestamp))
        } else if outcome == .active {
            seconds = max(0, Date().timeIntervalSince(timestamp))
        } else {
            return nil
        }

        let total = Int(seconds.rounded())
        if total < 60 {
            return "\(total) 秒"
        } else if total < 3600 {
            let m = total / 60
            let s = total % 60
            return s == 0 ? "\(m) 分钟" : "\(m) 分 \(s) 秒"
        } else {
            let h = total / 3600
            let m = (total % 3600) / 60
            return "\(h) 小时 \(m) 分"
        }
    }
}

public struct ActiveSensorSession: Identifiable, Sendable, Equatable {
    public let id: String
    public let category: PermissionCategory
    public let appBundleID: String
    public let appName: String
    public let appPath: String?
    public let pid: Int32?
    public let isSystemProcess: Bool
    public let startedAt: Date
    public let source: EventSource
    public let deviceName: String?

    public init(
        id: String,
        category: PermissionCategory,
        appBundleID: String,
        appName: String,
        appPath: String? = nil,
        pid: Int32? = nil,
        isSystemProcess: Bool = false,
        startedAt: Date = Date(),
        source: EventSource,
        deviceName: String? = nil
    ) {
        self.id = id
        self.category = category
        self.appBundleID = appBundleID
        self.appName = appName
        self.appPath = appPath
        self.pid = pid
        self.isSystemProcess = isSystemProcess
        self.startedAt = startedAt
        self.source = source
        self.deviceName = deviceName
    }
}
