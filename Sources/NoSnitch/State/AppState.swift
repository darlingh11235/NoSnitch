import AppKit
import Foundation
import NoSnitchCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

public enum SidebarTab: String, CaseIterable, Identifiable {
    case overview = "态势总览"
    case timeline = "实时时间线"
    case matrix = "应用权限矩阵"
    case settings = "规则与系统设置"

    public var id: String { rawValue }

    var sfSymbol: String {
        switch self {
        case .overview: return "chart.bar.xaxis"
        case .timeline: return "waveform.path.ecg.rectangle"
        case .matrix: return "square.grid.3x3.topleft.filled"
        case .settings: return "slider.horizontal.3"
        }
    }
}

public enum DashboardRange: String, CaseIterable, Identifiable {
    case last24Hours = "过去 24 小时"
    case last7Days = "最近 7 天"

    public var id: String { rawValue }
}

public enum MatrixViewMode: String, CaseIterable, Identifiable {
    case crossGrid = "二维交叉矩阵"
    case cards = "应用隐私卡片"

    public var id: String { rawValue }

    var sfSymbol: String {
        switch self {
        case .crossGrid: return "tablecells"
        case .cards: return "square.grid.2x2"
        }
    }
}

public enum MatrixFilterScope: String, CaseIterable, Identifiable {
    case all = "全部应用"
    case highRisk = "高敏感授权"
    case recent = "近期活跃"
    case muted = "已静默"

    public var id: String { rawValue }
}

public struct HourlySparkBucket: Identifiable, Sendable {
    public let id: Int
    public let hourStart: Date
    public let label: String
    public let totalCount: Int
    public let highSensitivityCount: Int
}

public struct TopAppUsageMetric: Identifiable, Sendable {
    public var id: String { bundleID }
    public let bundleID: String
    public let appName: String
    public let appPath: String?
    public let eventCount: Int
    public let totalDurationSeconds: Double
    public let categories: [PermissionCategory]
    public let lastTimestamp: Date
}

public struct CategoryUsageMetric: Identifiable, Sendable {
    public var id: String { category.rawValue }
    public let category: PermissionCategory
    public let count: Int
    public let share: Double
}

public enum DashboardChartSeriesGroup: String, CaseIterable, Identifiable, Sendable {
    case camera = "摄像头"
    case microphone = "麦克风"
    case screen = "录屏"
    case location = "定位"
    case privacy = "文件与隐私"

    public var id: String { rawValue }

    var color: Color {
        switch self {
        case .camera: return .nsEmerald
        case .microphone: return .nsAmber
        case .screen: return .nsViolet
        case .location: return .nsCyan
        case .privacy: return .indigo
        }
    }

    static func from(_ category: PermissionCategory) -> DashboardChartSeriesGroup {
        switch category {
        case .camera: return .camera
        case .microphone: return .microphone
        case .screenRecording: return .screen
        case .location: return .location
        default: return .privacy
        }
    }
}

public struct DashboardTrendPoint: Identifiable, Sendable {
    public var id: String { "\(slotIndex)-\(series.rawValue)" }
    public let slotIndex: Int
    public let date: Date
    public let label: String
    public let series: DashboardChartSeriesGroup
    public let count: Int
}

public struct TimelineDaySection: Identifiable, Sendable {
    public let id: Date
    public let title: String
    public let events: [PermissionEvent]
}

@MainActor
@Observable
final class AppState {
    // Navigation & Filters
    var selectedTab: SidebarTab = .overview
    var dashboardRange: DashboardRange = .last24Hours {
        didSet { rebuildDashboardCache() }
    }
    var searchText: String = "" { didSet { scheduleReloadTimeline() } }
    var selectedCategory: PermissionCategory? = nil { didSet { scheduleReloadTimeline() } }
    var selectedBundleFilter: String? = nil { didSet { scheduleReloadTimeline() } }
    var selectedRange: TimelineRange = .last7Days { didSet { scheduleReloadTimeline() } }
    var showSystemProcesses: Bool = false {
        didSet {
            settings.showSystemProcessesByDefault = showSystemProcesses
            saveSettings()
            scheduleReloadTimeline()
            Task { await reloadAppSummaries() }
        }
    }
    var showRawEvents: Bool = false {
        didSet {
            settings.showRawEventsByDefault = showRawEvents
            saveSettings()
            scheduleReloadTimeline()
        }
    }

    // Matrix State
    var matrixMode: MatrixViewMode = .crossGrid
    var matrixFilterScope: MatrixFilterScope = .all {
        didSet { rebuildFilteredAppSummariesCache() }
    }
    var matrixSearchText: String = "" {
        didSet { rebuildFilteredAppSummariesCache() }
    }
    var selectedAppSummary: AppPermissionSummary? = nil

    // Timeline Selection
    var selectedEvent: PermissionEvent? = nil

    // Live Data
    var activeSessions: [ActiveSensorSession] = []
    var timelineEvents: [PermissionEvent] = []
    var dashboardEvents: [PermissionEvent] = []
    var recentMenuEvents: [PermissionEvent] = []
    var appSummaries: [AppPermissionSummary] = []

    // O(1) Pre-Computed View Caches (eliminates main-thread O(N) recomputations during tab switching & animations)
    var cachedTimelineSections: [TimelineDaySection] = []
    var cachedFilteredAppSummaries: [AppPermissionSummary] = []
    var cachedHighRiskGrantedAppsCount: Int = 0
    var cachedHourlySparkBuckets24h: [HourlySparkBucket] = []
    var cachedRangeEventCount: Int = 0
    var cachedTotalSensorDuration: Double = 0
    var cachedRecentGrantChanges: [PermissionEvent] = []
    var cachedTopApps: [TopAppUsageMetric] = []
    var cachedCategoryDistribution: [CategoryUsageMetric] = []
    var cachedTrendPoints: [DashboardTrendPoint] = []

    // System Status
    var hasFullDiskAccess: Bool = false
    var helperInstalled: Bool = false
    var helperConnected: Bool = false
    var helperSystemTCCReadable: Bool = false
    var isManagingHelper: Bool = false
    var unifiedLogRunning: Bool = false
    var unifiedLogError: String? = nil
    var totalEventCount: Int = 0
    var databaseSizeBytes: Int64 = 0
    var statusBannerMessage: String? = nil
    let cpuBrand: String = SystemIntegrationService.cpuBrandString()

    // Persisted Settings
    var settings: AppSettings = .default

    private enum MonitorEvent: Sendable {
        case sensor(SensorSignal)
        case log(ParsedLogSignal, EventSource)
        case tcc(TCCScope, TCCReadResult, EventSource)
        case helper(HelperMessage)
    }

    // Internals
    private var database: SQLiteDatabase?
    private let aggregator = SessionAggregator()
    private var audioMonitor: AudioSensorMonitor?
    private var cameraMonitor: CameraSensorMonitor?
    private var userTCCWatcher: TCCDatabaseWatcher?
    private var unifiedLogMonitor: UnifiedLogMonitor?
    private var helperClient: HelperIPCClient?
    private var monitorContinuation: AsyncStream<MonitorEvent>.Continuation?
    private var monitorConsumerTask: Task<Void, Never>?
    private var periodicPruneTask: Task<Void, Never>?
    private var reloadTask: Task<Void, Never>?
    private var hasStarted = false

    private static let settingsDefaultsKey = "com.nosnitch.settings.v1"
    private static let hourLabelFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:00"
        return f
    }()
    private static let dayLabelFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM/dd"
        return f
    }()

    init() {
        loadSettings()
        showSystemProcesses = settings.showSystemProcessesByDefault
        showRawEvents = settings.showRawEventsByDefault
        rebuildDashboardCache()
    }

    func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true

        NotificationManager.shared.requestAuthorizationIfNeeded()
        refreshSystemDiagnostics()

        do {
            let db = try SQLiteDatabase()
            self.database = db
            Task.detached(priority: .utility) { [weak self] in
                try? await db.closeDanglingActiveSessions()
                _ = try? await db.pruneEvents(olderThanDays: await self?.settings.retentionDays ?? 90)
                await self?.reloadAllData()
            }
            startPeriodicRetentionPruning(db: db)
        } catch {
            statusBannerMessage = "数据库初始化失败：\(error.localizedDescription)"
        }

        startMonitors()
    }

    func stopAll() {
        periodicPruneTask?.cancel()
        periodicPruneTask = nil
        audioMonitor?.stop()
        cameraMonitor?.stop()
        userTCCWatcher?.stop()
        unifiedLogMonitor?.stop()
        helperClient?.stop()
        monitorContinuation?.finish()
        monitorContinuation = nil
        monitorConsumerTask?.cancel()
        monitorConsumerTask = nil
    }

    private func startPeriodicRetentionPruning(db: SQLiteDatabase) {
        periodicPruneTask?.cancel()
        periodicPruneTask = Task.detached(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(86_400))
                guard !Task.isCancelled, let self else { break }
                let days = await self.settings.retentionDays
                let removed = (try? await db.pruneEvents(olderThanDays: days)) ?? 0
                if removed > 0 {
                    await self.reloadTimeline()
                }
            }
        }
    }

    // MARK: - Monitors Wiring (Strict FIFO AsyncStream Ordering)

    private func startMonitors() {
        let (stream, continuation) = AsyncStream<MonitorEvent>.makeStream()
        monitorContinuation = continuation

        monitorConsumerTask = Task.detached(priority: .utility) { [weak self] in
            for await item in stream {
                guard !Task.isCancelled, let self else { break }
                switch item {
                case .sensor(let signal):
                    await self.handleSensorSignal(signal)
                case .log(let signal, let source):
                    await self.handleLogSignal(signal, source: source)
                case .tcc(let scope, let result, let source):
                    await self.handleTCCReadResult(scope: scope, result: result, source: source)
                case .helper(let message):
                    await self.handleHelperMessage(message)
                }
            }
        }

        let audio = AudioSensorMonitor { signal in
            continuation.yield(.sensor(signal))
        }
        audioMonitor = audio
        audio.start()

        let camera = CameraSensorMonitor { signal in
            continuation.yield(.sensor(signal))
        }
        cameraMonitor = camera
        camera.start()

        let tccWatcher = TCCDatabaseWatcher(scope: .user) { scope, result in
            continuation.yield(.tcc(scope, result, .tccDatabase))
        }
        userTCCWatcher = tccWatcher
        tccWatcher.start()

        let logMonitor = UnifiedLogMonitor(
            onSignal: { signal in
                continuation.yield(.log(signal, .unifiedLog))
            },
            onStatusChange: { [weak self] running, err in
                Task { @MainActor in
                    self?.unifiedLogRunning = running
                    self?.unifiedLogError = err
                }
            }
        )
        unifiedLogMonitor = logMonitor
        logMonitor.start()

        let client = HelperIPCClient(
            onMessage: { message in
                continuation.yield(.helper(message))
            },
            onConnectionChange: { [weak self] connected in
                Task { @MainActor in
                    guard let self else { return }
                    self.helperConnected = connected
                    if connected {
                        // Stop redundant user-space `log stream` while root helper streams global logs
                        self.unifiedLogMonitor?.stop()
                    } else {
                        self.helperSystemTCCReadable = false
                        self.unifiedLogMonitor?.start()
                    }
                }
            }
        )
        helperClient = client
        client.start()
    }

    private func handleSensorSignal(_ signal: SensorSignal) async {
        guard let event = await aggregator.ingest(sensorSignal: signal) else { return }
        let active = await aggregator.currentActiveSessions()

        if let db = database {
            try? await db.upsertEvent(event)
        }

        await MainActor.run {
            self.activeSessions = active
            NotificationManager.shared.notifyIfEligible(event: event, settings: self.settings)
            self.scheduleReloadTimeline()
        }
    }

    private func handleLogSignal(_ signal: ParsedLogSignal, source: EventSource) async {
        if source == .unifiedLog && helperConnected {
            return
        }
        guard let event = await aggregator.ingest(logSignal: signal, source: source) else { return }
        let active = await aggregator.currentActiveSessions()

        if let db = database {
            try? await db.upsertEvent(event)
        }

        await MainActor.run {
            self.activeSessions = active
            NotificationManager.shared.notifyIfEligible(event: event, settings: self.settings)
            self.scheduleReloadTimeline()
        }
    }

    private func handleTCCReadResult(scope: TCCScope, result: TCCReadResult, source: EventSource) async {
        switch result {
        case .success(let records):
            if scope == .user {
                await MainActor.run { self.hasFullDiskAccess = true }
            }
            guard let db = database else { return }
            if let diffEvents = try? await db.syncTCCSnapshot(scope: scope, records: records, source: source) {
                await MainActor.run {
                    for event in diffEvents {
                        NotificationManager.shared.notifyIfEligible(event: event, settings: self.settings)
                    }
                }
            }
            await reloadAppSummaries()
            await reloadTimeline()

        case .permissionDenied:
            if scope == .user {
                await MainActor.run { self.hasFullDiskAccess = false }
            }
        case .notFound, .failed:
            break
        }
    }

    private func handleHelperMessage(_ message: HelperMessage) async {
        switch message {
        case .systemTCCSnapshot(let records, _):
            await MainActor.run { self.helperSystemTCCReadable = true }
            await handleTCCReadResult(scope: .system, result: .success(records), source: .privilegedHelper)

        case .logSignal(let signal):
            await handleLogSignal(signal, source: .privilegedHelper)

        case .status(_, let readable, _):
            await MainActor.run {
                self.helperConnected = true
                self.helperSystemTCCReadable = readable
            }
        }
    }

    // MARK: - Queries & Pre-Computed Cache Builders

    func refreshSystemDiagnostics() {
        hasFullDiskAccess = TCCDatabaseReader.hasFullDiskAccess()
        helperInstalled = SystemIntegrationService.shared.isPrivilegedHelperInstalled()
        settings.launchAtLogin = SystemIntegrationService.shared.isLaunchAtLoginEnabled()
        userTCCWatcher?.triggerRefresh()
    }

    func reloadAllData() async {
        await reloadTimeline()
        await reloadAppSummaries()
    }

    func scheduleReloadTimeline() {
        reloadTask?.cancel()
        reloadTask = Task {
            try? await Task.sleep(for: .milliseconds(140))
            guard !Task.isCancelled else { return }
            await reloadTimeline()
        }
    }

    func reloadTimeline() async {
        guard let db = database else { return }
        let filter = EventQueryFilter(
            searchText: searchText,
            category: selectedCategory,
            bundleID: selectedBundleFilter,
            includeSystemProcesses: showSystemProcesses,
            includeRawTCCAccess: showRawEvents,
            since: selectedRange.startDate,
            limit: 400
        )
        let dashFilter = EventQueryFilter(
            includeSystemProcesses: showSystemProcesses,
            includeRawTCCAccess: false,
            since: Date().addingTimeInterval(-7 * 86400),
            limit: 2000
        )
        let menuFilter = EventQueryFilter(
            includeSystemProcesses: showSystemProcesses,
            includeRawTCCAccess: false,
            limit: 12
        )

        let events = (try? await db.queryEvents(filter: filter)) ?? []
        let dashEvents = (try? await db.queryEvents(filter: dashFilter)) ?? []
        let menuEvents = (try? await db.queryEvents(filter: menuFilter)) ?? []
        let count = (try? await db.totalEventCount()) ?? 0
        let size = await db.databaseFileSizeBytes()

        let sections = Self.groupEventsByDay(events)

        self.timelineEvents = events
        self.cachedTimelineSections = sections
        self.dashboardEvents = dashEvents
        self.recentMenuEvents = menuEvents
        self.totalEventCount = count
        self.databaseSizeBytes = size

        rebuildDashboardCache()
        rebuildSparkline24hCache()

        if let currentSelected = self.selectedEvent {
            self.selectedEvent = events.first(where: { $0.id == currentSelected.id }) ?? currentSelected
        }

        let iconEntries = events.prefix(60).map { ($0.appBundleID, $0.appPath) }
        SystemIntegrationService.shared.prewarmIcons(entries: iconEntries)
    }

    func reloadAppSummaries() async {
        guard let db = database else { return }
        let summaries = (try? await db.fetchAppSummaries(includeSystemProcesses: showSystemProcesses)) ?? []
        self.appSummaries = summaries
        self.cachedHighRiskGrantedAppsCount = summaries.filter { summary in
            summary.grantedCategories.contains(where: { $0.isHighSensitivity })
        }.count
        rebuildFilteredAppSummariesCache()

        if let selected = self.selectedAppSummary {
            self.selectedAppSummary = summaries.first(where: { $0.bundleID == selected.bundleID })
        }

        let iconEntries = summaries.map { ($0.bundleID, $0.appPath) }
        SystemIntegrationService.shared.prewarmIcons(entries: iconEntries)
    }

    private static func groupEventsByDay(_ events: [PermissionEvent]) -> [TimelineDaySection] {
        guard !events.isEmpty else { return [] }
        let cal = Calendar.current
        var order: [Date] = []
        var bucketMap: [Date: [PermissionEvent]] = [:]

        for ev in events {
            let day = cal.startOfDay(for: ev.timestamp)
            if bucketMap[day] == nil {
                order.append(day)
                bucketMap[day] = []
            }
            bucketMap[day]?.append(ev)
        }

        return order.map { day in
            TimelineDaySection(
                id: day,
                title: TimeFormatters.daySectionTitle(for: day),
                events: bucketMap[day] ?? []
            )
        }
    }

    private func rebuildFilteredAppSummariesCache() {
        let q = matrixSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        cachedFilteredAppSummaries = appSummaries.filter { summary in
            switch matrixFilterScope {
            case .all:
                break
            case .highRisk:
                guard summary.grantedCategories.contains(where: { $0.isHighSensitivity }) else { return false }
            case .recent:
                guard summary.lastUsedAt != nil || summary.totalEventCount > 0 else { return false }
            case .muted:
                guard settings.mutedBundleIDs.contains(summary.bundleID) else { return false }
            }

            guard !q.isEmpty else { return true }
            return summary.appName.localizedCaseInsensitiveContains(q)
                || summary.bundleID.localizedCaseInsensitiveContains(q)
                || summary.permissions.contains { $0.category.displayName.localizedCaseInsensitiveContains(q) }
        }
    }

    private func rebuildSparkline24hCache() {
        let cal = Calendar.current
        let now = Date()
        let currentHour = cal.dateInterval(of: .hour, for: now)?.start ?? now
        let startHour = cal.date(byAdding: .hour, value: -23, to: currentHour) ?? now.addingTimeInterval(-23 * 3600)

        var counts = Array(repeating: 0, count: 24)
        var highCounts = Array(repeating: 0, count: 24)

        for ev in dashboardEvents where ev.timestamp >= startHour {
            let diffHours = Int(ev.timestamp.timeIntervalSince(startHour) / 3600.0)
            if diffHours >= 0 && diffHours < 24 {
                counts[diffHours] += 1
                if ev.category.isHighSensitivity {
                    highCounts[diffHours] += 1
                }
            }
        }

        cachedHourlySparkBuckets24h = (0..<24).map { idx in
            let date = cal.date(byAdding: .hour, value: idx, to: startHour) ?? startHour
            return HourlySparkBucket(
                id: idx,
                hourStart: date,
                label: Self.hourLabelFormatter.string(from: date),
                totalCount: counts[idx],
                highSensitivityCount: highCounts[idx]
            )
        }
    }

    private func rebuildDashboardCache() {
        let now = Date()
        let cal = Calendar.current
        let cutoff: Date = switch dashboardRange {
        case .last24Hours: now.addingTimeInterval(-24 * 3600)
        case .last7Days: now.addingTimeInterval(-7 * 86400)
        }

        let rangeEvents = dashboardEvents.filter { $0.timestamp >= cutoff }
        cachedRangeEventCount = rangeEvents.count

        // 1. Sensor duration + Top Apps + Category distribution in a SINGLE pass!
        struct AppAcc {
            var appName: String
            var appPath: String?
            var count: Int = 0
            var duration: Double = 0
            var categories: Set<PermissionCategory> = []
            var lastTs: Date = .distantPast
        }

        var totalDur: Double = 0
        var appMap: [String: AppAcc] = [:]
        var catCounts: [PermissionCategory: Int] = [:]

        for ev in rangeEvents {
            catCounts[ev.category, default: 0] += 1

            var evDur: Double = 0
            if let d = ev.durationSeconds {
                evDur = d
            } else if let end = ev.endTimestamp {
                evDur = max(0, end.timeIntervalSince(ev.timestamp))
            } else if ev.kind == .sensorSession && ev.outcome == .active {
                evDur = max(0, now.timeIntervalSince(ev.timestamp))
            }
            if ev.kind == .sensorSession {
                totalDur += evDur
            }

            var acc = appMap[ev.appBundleID] ?? AppAcc(appName: ev.appName, appPath: ev.appPath)
            acc.count += 1
            acc.duration += evDur
            acc.categories.insert(ev.category)
            if ev.timestamp > acc.lastTs { acc.lastTs = ev.timestamp }
            if acc.appPath == nil, let p = ev.appPath { acc.appPath = p }
            appMap[ev.appBundleID] = acc
        }

        cachedTotalSensorDuration = totalDur
        cachedRecentGrantChanges = Array(dashboardEvents.filter { $0.kind == .tccGrantChanged }.prefix(6))

        cachedTopApps = appMap.map { bundleID, acc in
            TopAppUsageMetric(
                bundleID: bundleID,
                appName: acc.appName,
                appPath: acc.appPath,
                eventCount: acc.count,
                totalDurationSeconds: acc.duration,
                categories: acc.categories.sorted { $0.rawValue < $1.rawValue },
                lastTimestamp: acc.lastTs
            )
        }
        .sorted {
            if $0.eventCount != $1.eventCount { return $0.eventCount > $1.eventCount }
            return $0.lastTimestamp > $1.lastTimestamp
        }

        if rangeEvents.isEmpty {
            cachedCategoryDistribution = []
        } else {
            let total = Double(rangeEvents.count)
            cachedCategoryDistribution = catCounts
                .map { CategoryUsageMetric(category: $0.key, count: $0.value, share: Double($0.value) / total) }
                .sorted { $0.count > $1.count }
        }

        // 2. Build Chart Trend Points once
        switch dashboardRange {
        case .last24Hours:
            let currentHour = cal.dateInterval(of: .hour, for: now)?.start ?? now
            let startHour = cal.date(byAdding: .hour, value: -23, to: currentHour) ?? now.addingTimeInterval(-23 * 3600)
            var buckets: [[DashboardChartSeriesGroup: Int]] = Array(repeating: [:], count: 24)
            for ev in rangeEvents where ev.timestamp >= startHour {
                let idx = Int(ev.timestamp.timeIntervalSince(startHour) / 3600.0)
                if idx >= 0 && idx < 24 {
                    let grp = DashboardChartSeriesGroup.from(ev.category)
                    buckets[idx][grp, default: 0] += 1
                }
            }
            var pts: [DashboardTrendPoint] = []
            pts.reserveCapacity(24 * DashboardChartSeriesGroup.allCases.count)
            for idx in 0..<24 {
                let slotDate = cal.date(byAdding: .hour, value: idx, to: startHour) ?? startHour
                let lbl = Self.hourLabelFormatter.string(from: slotDate)
                for grp in DashboardChartSeriesGroup.allCases {
                    pts.append(
                        DashboardTrendPoint(
                            slotIndex: idx,
                            date: slotDate,
                            label: lbl,
                            series: grp,
                            count: buckets[idx][grp] ?? 0
                        )
                    )
                }
            }
            cachedTrendPoints = pts

        case .last7Days:
            let todayStart = cal.startOfDay(for: now)
            let startDay = cal.date(byAdding: .day, value: -6, to: todayStart) ?? now.addingTimeInterval(-6 * 86400)
            var buckets: [[DashboardChartSeriesGroup: Int]] = Array(repeating: [:], count: 7)
            for ev in rangeEvents where ev.timestamp >= startDay {
                let dayDiff = cal.dateComponents([.day], from: startDay, to: cal.startOfDay(for: ev.timestamp)).day ?? -1
                if dayDiff >= 0 && dayDiff < 7 {
                    let grp = DashboardChartSeriesGroup.from(ev.category)
                    buckets[dayDiff][grp, default: 0] += 1
                }
            }
            var pts: [DashboardTrendPoint] = []
            pts.reserveCapacity(7 * DashboardChartSeriesGroup.allCases.count)
            for idx in 0..<7 {
                let slotDate = cal.date(byAdding: .day, value: idx, to: startDay) ?? startDay
                let lbl = idx == 6 ? "今天" : Self.dayLabelFormatter.string(from: slotDate)
                for grp in DashboardChartSeriesGroup.allCases {
                    pts.append(
                        DashboardTrendPoint(
                            slotIndex: idx,
                            date: slotDate,
                            label: lbl,
                            series: grp,
                            count: buckets[idx][grp] ?? 0
                        )
                    )
                }
            }
            cachedTrendPoints = pts
        }
    }

    // MARK: - Navigation & Rules Actions

    func filterTimeline(forBundleID bundleID: String) {
        selectedBundleFilter = bundleID
        selectedCategory = nil
        selectedTab = .timeline
    }

    func filterTimeline(forCategory category: PermissionCategory) {
        selectedCategory = category
        selectedBundleFilter = nil
        selectedTab = .timeline
    }

    func openAppInMatrix(bundleID: String) {
        if let summary = appSummaries.first(where: { $0.bundleID == bundleID }) {
            selectedAppSummary = summary
        }
        selectedTab = .matrix
    }

    func clearBundleFilter() {
        selectedBundleFilter = nil
    }

    func toggleMute(bundleID: String) {
        if settings.mutedBundleIDs.contains(bundleID) {
            settings.mutedBundleIDs.remove(bundleID)
        } else {
            settings.mutedBundleIDs.insert(bundleID)
        }
        saveSettings()
        if matrixFilterScope == .muted {
            rebuildFilteredAppSummariesCache()
        }
    }

    func toggleNotifiedCategory(_ category: PermissionCategory) {
        if settings.notifiedCategories.contains(category) {
            settings.notifiedCategories.remove(category)
        } else {
            settings.notifiedCategories.insert(category)
        }
        saveSettings()
    }

    func applyHighRiskNotificationPreset() {
        settings.notifiedCategories = [
            .camera, .microphone, .screenRecording, .location,
            .fullDiskAccess, .accessibility, .inputMonitoring,
        ]
        saveSettings()
    }

    func applyAllCategoriesNotificationPreset(from categories: [PermissionCategory]) {
        settings.notifiedCategories = Set(categories)
        saveSettings()
    }

    func updateRetentionDays(_ days: Int) {
        settings.retentionDays = days
        saveSettings()
    }

    func updateLaunchAtLogin(_ enabled: Bool) {
        do {
            try SystemIntegrationService.shared.setLaunchAtLogin(enabled: enabled)
            settings.launchAtLogin = enabled
            saveSettings()
        } catch {
            statusBannerMessage = "设置开机自启失败：\(error.localizedDescription)"
        }
    }

    func pruneNow() {
        guard let db = database else { return }
        let days = settings.retentionDays
        Task {
            let removed = (try? await db.pruneEvents(olderThanDays: days)) ?? 0
            await reloadTimeline()
            statusBannerMessage = "已清理 \(removed) 条超过 \(days) 天的历史记录。"
        }
    }

    func installHelper() {
        guard !isManagingHelper else { return }
        isManagingHelper = true
        Task {
            let result = await SystemIntegrationService.shared.installPrivilegedHelper()
            self.isManagingHelper = false
            switch result {
            case .success(let msg):
                self.statusBannerMessage = msg
                self.refreshSystemDiagnostics()
            case .failure(let err):
                self.statusBannerMessage = "安装失败：\(err.localizedDescription)"
            }
        }
    }

    func uninstallHelper() {
        guard !isManagingHelper else { return }
        isManagingHelper = true
        Task {
            let result = await SystemIntegrationService.shared.uninstallPrivilegedHelper()
            self.isManagingHelper = false
            switch result {
            case .success(let msg):
                self.statusBannerMessage = msg
                self.helperConnected = false
                self.helperSystemTCCReadable = false
                self.unifiedLogMonitor?.start()
                self.refreshSystemDiagnostics()
            case .failure(let err):
                self.statusBannerMessage = "卸载失败：\(err.localizedDescription)"
            }
        }
    }

    func exportAuditReport(format: ExportFormat) {
        let panel = NSSavePanel()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        panel.nameFieldStringValue = "NoSnitch-Audit-\(stamp).\(format.fileExtension)"
        panel.allowedContentTypes = format == .csv ? [.commaSeparatedText] : [.json]

        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let db = database else {
            statusBannerMessage = "导出失败：数据库尚未初始化"
            return
        }

        let exportFilter = EventQueryFilter(
            includeSystemProcesses: showSystemProcesses,
            includeRawTCCAccess: showRawEvents,
            limit: 100_000
        )

        Task {
            do {
                let eventsToExport = try await db.queryEvents(filter: exportFilter)
                switch format {
                case .csv:
                    let csv = ExportService.exportCSV(events: eventsToExport)
                    try csv.write(to: url, atomically: true, encoding: .utf8)
                case .json:
                    let data = try ExportService.exportJSON(events: eventsToExport)
                    try data.write(to: url, options: .atomic)
                }
                self.statusBannerMessage = "已导出完整审计记录（共 \(eventsToExport.count) 条）到 \(url.lastPathComponent)"
            } catch {
                self.statusBannerMessage = "导出失败：\(error.localizedDescription)"
            }
        }
    }

    // MARK: - Lightweight O(1) Computed Helpers

    var databasePathDisplay: String {
        database?.path ?? SQLiteDatabase.defaultDatabasePath()
    }

    var visibleActiveSessions: [ActiveSensorSession] {
        if showSystemProcesses { return activeSessions }
        return activeSessions.filter { !$0.isSystemProcess }
    }

    var activeDistinctSensorCategories: [PermissionCategory] {
        var seen = Set<PermissionCategory>()
        var ordered: [PermissionCategory] = []
        for s in visibleActiveSessions where seen.insert(s.category).inserted {
            ordered.append(s.category)
        }
        return ordered
    }

    var highRiskGrantedAppsCount: Int { cachedHighRiskGrantedAppsCount }
    var filteredAppSummaries: [AppPermissionSummary] { cachedFilteredAppSummaries }
    var hourlySparkBuckets24h: [HourlySparkBucket] { cachedHourlySparkBuckets24h }

    func recentEvents(forBundleID bundleID: String, limit: Int = 8) -> [PermissionEvent] {
        Array(dashboardEvents.filter { $0.appBundleID == bundleID }.prefix(limit))
    }

    // MARK: - Persistence

    func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.settingsDefaultsKey)
        }
    }

    private func loadSettings() {
        if let data = UserDefaults.standard.data(forKey: Self.settingsDefaultsKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data)
        {
            settings = decoded
        }
    }
}
