import Foundation

public struct AppSettings: Codable, Sendable, Equatable {
    public var notificationsEnabled: Bool
    public var notifiedCategories: Set<PermissionCategory>
    public var notifyOnGrantChanges: Bool
    public var mutedBundleIDs: Set<String>
    public var showSystemProcessesByDefault: Bool
    public var showRawEventsByDefault: Bool
    public var retentionDays: Int
    public var launchAtLogin: Bool
    public var notificationCooldownSeconds: Int

    public static let `default` = AppSettings(
        notificationsEnabled: true,
        notifiedCategories: [
            .camera,
            .microphone,
            .screenRecording,
            .location,
            .fullDiskAccess,
            .accessibility,
            .inputMonitoring,
        ],
        notifyOnGrantChanges: true,
        mutedBundleIDs: [],
        showSystemProcessesByDefault: false,
        showRawEventsByDefault: false,
        retentionDays: 90,
        launchAtLogin: false,
        notificationCooldownSeconds: 30
    )

    public init(
        notificationsEnabled: Bool,
        notifiedCategories: Set<PermissionCategory>,
        notifyOnGrantChanges: Bool,
        mutedBundleIDs: Set<String>,
        showSystemProcessesByDefault: Bool,
        showRawEventsByDefault: Bool,
        retentionDays: Int,
        launchAtLogin: Bool,
        notificationCooldownSeconds: Int
    ) {
        self.notificationsEnabled = notificationsEnabled
        self.notifiedCategories = notifiedCategories
        self.notifyOnGrantChanges = notifyOnGrantChanges
        self.mutedBundleIDs = mutedBundleIDs
        self.showSystemProcessesByDefault = showSystemProcessesByDefault
        self.showRawEventsByDefault = showRawEventsByDefault
        self.retentionDays = retentionDays
        self.launchAtLogin = launchAtLogin
        self.notificationCooldownSeconds = notificationCooldownSeconds
    }

    public func shouldNotify(for event: PermissionEvent) -> Bool {
        guard notificationsEnabled else { return false }
        if event.isSystemProcess { return false }
        if mutedBundleIDs.contains(event.appBundleID) { return false }

        switch event.kind {
        case .tccGrantChanged:
            return notifyOnGrantChanges
        case .sensorSession:
            return event.outcome == .active && notifiedCategories.contains(event.category)
        case .tccAccess:
            return outcomeIsConfirmedAllow(event.outcome) && notifiedCategories.contains(event.category)
        case .tccPreflight:
            return false
        }
    }

    private func outcomeIsConfirmedAllow(_ outcome: AccessOutcome) -> Bool {
        outcome == .allowed || outcome == .active
    }
}

public enum TimelineRange: String, CaseIterable, Identifiable, Sendable {
    case lastHour = "最近 1 小时"
    case today = "今天"
    case last7Days = "最近 7 天"
    case last30Days = "最近 30 天"
    case all = "全部记录"

    public var id: String { rawValue }

    public var startDate: Date? {
        let now = Date()
        switch self {
        case .lastHour:
            return now.addingTimeInterval(-3600)
        case .today:
            return Calendar.current.startOfDay(for: now)
        case .last7Days:
            return now.addingTimeInterval(-7 * 86400)
        case .last30Days:
            return now.addingTimeInterval(-30 * 86400)
        case .all:
            return nil
        }
    }
}

public struct EventQueryFilter: Sendable, Equatable {
    public var searchText: String
    public var category: PermissionCategory?
    public var bundleID: String?
    public var includeSystemProcesses: Bool
    public var includeRawTCCAccess: Bool
    public var since: Date?
    public var limit: Int

    public init(
        searchText: String = "",
        category: PermissionCategory? = nil,
        bundleID: String? = nil,
        includeSystemProcesses: Bool = false,
        includeRawTCCAccess: Bool = false,
        since: Date? = nil,
        limit: Int = 500
    ) {
        self.searchText = searchText
        self.category = category
        self.bundleID = bundleID
        self.includeSystemProcesses = includeSystemProcesses
        self.includeRawTCCAccess = includeRawTCCAccess
        self.since = since
        self.limit = limit
    }
}
