import AppKit
import Foundation
import NoSnitchCore
import Observation
import UniformTypeIdentifiers

public enum SidebarTab: String, CaseIterable, Identifiable {
    case overview = "态势总览"
    case timeline = "实时时间线"
    case matrix = "应用权限矩阵"
    case settings = "规则与系统设置"

    public var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .overview: return "全局隐私态势与活动趋势"
        case .timeline: return "传感器会话与权限审计流"
        case .matrix: return "二维交叉授权表与应用档案"
        case .settings: return "采集引擎、告警与存储策略"
        }
    }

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

@MainActor
@Observable
final class AppState {
    // Navigation & Filters
    var selectedTab: SidebarTab = .overview
    var dashboardRange: DashboardRange = .last24Hours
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
    var matrixFilterScope: MatrixFilterScope = .all
    var matrixSearchText: String = ""
    var selectedAppSummary: AppPermissionSummary? = nil

    // Timeline Selection
    var selectedEvent: PermissionEvent? = nil

    // Live Data
    var activeSessions: [ActiveSensorSession] = []
    var timelineEvents: [PermissionEvent] = []
    var dashboardEvents: [PermissionEvent] = []
    var recentMenuEvents: [PermissionEvent] = []
    var appSummaries: [AppPermissionSummary] = []

    // System Status
    var hasFullDiskAccess: Bool = false
    var helperInstalled: Bool = false
    var helperConnected: Bool = false
    var helperSystemTCCReadable: Bool = false
    var unifiedLogRunning: Bool = false
    var unifiedLogError: String? = nil
    var totalEventCount: Int = 0
    var databaseSizeBytes: Int64 = 0
    var statusBannerMessage: String? = nil
    let cpuBrand: String = SystemIntegrationService.cpuBrandString()

    // Persisted Settings
    var settings: AppSettings = .default

    // Internals
    private var database: SQLiteDatabase?
    private let aggregator = SessionAggregator()
    private var audioMonitor: AudioSensorMonitor?
    private var cameraMonitor: CameraSensorMonitor?
    private var userTCCWatcher: TCCDatabaseWatcher?
    private var unifiedLogMonitor: UnifiedLogMonitor?
    private var helperClient: HelperIPCClient?
    private var reloadTask: Task<Void, Never>?
    private var hasStarted = false

    private static let settingsDefaultsKey = "com.nosnitch.settings.v1"

    init() {
        loadSettings()
        showSystemProcesses = settings.showSystemProcessesByDefault
        showRawEvents = settings.showRawEventsByDefault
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
        } catch {
            statusBannerMessage = "数据库初始化失败：\(error.localizedDescription)"
        }

        startMonitors()
    }

    func stopAll() {
        audioMonitor?.stop()
        cameraMonitor?.stop()
        userTCCWatcher?.stop()
        unifiedLogMonitor?.stop()
        helperClient?.stop()
    }

    // MARK: - Monitors Wiring

    private func startMonitors() {
        // 1. CoreAudio Microphone Monitor (Apple Silicon E-core .utility QoS)
        let audio = AudioSensorMonitor { [weak self] signal in
            Task.detached(priority: .utility) {
                await self?.handleSensorSignal(signal)
            }
        }
        audioMonitor = audio
        audio.start()

        // 2. CoreMediaIO Camera Monitor
        let camera = CameraSensorMonitor { [weak self] signal in
            Task.detached(priority: .utility) {
                await self?.handleSensorSignal(signal)
            }
        }
        cameraMonitor = camera
        camera.start()

        // 3. User-level TCC.db event-driven file watcher
        let tccWatcher = TCCDatabaseWatcher(scope: .user) { [weak self] scope, result in
            Task.detached(priority: .utility) {
                await self?.handleTCCReadResult(scope: scope, result: result, source: .tccDatabase)
            }
        }
        userTCCWatcher = tccWatcher
        tccWatcher.start()

        // 4. Unified Log stream (for TCC checks, screen recording, location, camera attribution)
        let logMonitor = UnifiedLogMonitor(
            onSignal: { [weak self] signal in
                Task.detached(priority: .utility) {
                    await self?.handleLogSignal(signal, source: .unifiedLog)
                }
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

        // 5. Optional Privileged Helper IPC client
        let client = HelperIPCClient(
            onMessage: { [weak self] message in
                Task.detached(priority: .utility) {
                    await self?.handleHelperMessage(message)
                }
            },
            onConnectionChange: { [weak self] connected in
                Task { @MainActor in
                    self?.helperConnected = connected
                    if !connected {
                        self?.helperSystemTCCReadable = false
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

    // MARK: - Queries & Actions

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
            try? await Task.sleep(for: .milliseconds(150))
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
            limit: 600
        )
        let dashFilter = EventQueryFilter(
            includeSystemProcesses: showSystemProcesses,
            includeRawTCCAccess: false,
            since: Date().addingTimeInterval(-7 * 86400),
            limit: 2500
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

        self.timelineEvents = events
        self.dashboardEvents = dashEvents
        self.recentMenuEvents = menuEvents
        self.totalEventCount = count
        self.databaseSizeBytes = size

        if let currentSelected = self.selectedEvent {
            self.selectedEvent = events.first(where: { $0.id == currentSelected.id }) ?? currentSelected
        }
    }

    func reloadAppSummaries() async {
        guard let db = database else { return }
        let summaries = (try? await db.fetchAppSummaries(includeSystemProcesses: showSystemProcesses)) ?? []
        self.appSummaries = summaries
        if let selected = self.selectedAppSummary {
            self.selectedAppSummary = summaries.first(where: { $0.bundleID == selected.bundleID })
        }
    }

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

    // MARK: - Rules & Settings Actions

    func toggleMute(bundleID: String) {
        if settings.mutedBundleIDs.contains(bundleID) {
            settings.mutedBundleIDs.remove(bundleID)
        } else {
            settings.mutedBundleIDs.insert(bundleID)
        }
        saveSettings()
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
        let result = SystemIntegrationService.shared.installPrivilegedHelper()
        switch result {
        case .success(let msg):
            statusBannerMessage = msg
            refreshSystemDiagnostics()
        case .failure(let err):
            statusBannerMessage = "安装失败：\(err.localizedDescription)"
        }
    }

    func uninstallHelper() {
        let result = SystemIntegrationService.shared.uninstallPrivilegedHelper()
        switch result {
        case .success(let msg):
            statusBannerMessage = msg
            helperConnected = false
            helperSystemTCCReadable = false
            refreshSystemDiagnostics()
        case .failure(let err):
            statusBannerMessage = "卸载失败：\(err.localizedDescription)"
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
        let eventsToExport = timelineEvents

        do {
            switch format {
            case .csv:
                let csv = ExportService.exportCSV(events: eventsToExport)
                try csv.write(to: url, atomically: true, encoding: .utf8)
            case .json:
                let data = try ExportService.exportJSON(events: eventsToExport)
                try data.write(to: url, options: .atomic)
            }
            statusBannerMessage = "已导出 \(eventsToExport.count) 条记录到 \(url.lastPathComponent)"
        } catch {
            statusBannerMessage = "导出失败：\(error.localizedDescription)"
        }
    }

    // MARK: - Computed View Telemetry & Analytics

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
        for s in visibleActiveSessions {
            if seen.insert(s.category).inserted {
                ordered.append(s.category)
            }
        }
        return ordered
    }

    var eventsInDashboardRange: [PermissionEvent] {
        let cutoff: Date
        switch dashboardRange {
        case .last24Hours:
            cutoff = Date().addingTimeInterval(-24 * 3600)
        case .last7Days:
            cutoff = Date().addingTimeInterval(-7 * 86400)
        }
        return dashboardEvents.filter { $0.timestamp >= cutoff }
    }

    var last24HourEvents: [PermissionEvent] {
        let cutoff = Date().addingTimeInterval(-24 * 3600)
        return dashboardEvents.filter { $0.timestamp >= cutoff }
    }

    var hourlySparkBuckets24h: [HourlySparkBucket] {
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

        let formatter = DateFormatter()
        formatter.dateFormat = "HH:00"

        return (0..<24).map { idx in
            let date = cal.date(byAdding: .hour, value: idx, to: startHour) ?? startHour
            return HourlySparkBucket(
                id: idx,
                hourStart: date,
                label: formatter.string(from: date),
                totalCount: counts[idx],
                highSensitivityCount: highCounts[idx]
            )
        }
    }

    var topActiveAppsInDashboard: [TopAppUsageMetric] {
        struct Acc {
            var appName: String
            var appPath: String?
            var count: Int = 0
            var duration: Double = 0
            var categories: Set<PermissionCategory> = []
            var lastTs: Date = .distantPast
        }
        var map: [String: Acc] = [:]
        for ev in eventsInDashboardRange {
            var entry = map[ev.appBundleID] ?? Acc(appName: ev.appName, appPath: ev.appPath)
            entry.count += 1
            if let d = ev.durationSeconds {
                entry.duration += d
            } else if let end = ev.endTimestamp {
                entry.duration += max(0, end.timeIntervalSince(ev.timestamp))
            }
            entry.categories.insert(ev.category)
            if ev.timestamp > entry.lastTs {
                entry.lastTs = ev.timestamp
            }
            if entry.appPath == nil, let p = ev.appPath {
                entry.appPath = p
            }
            map[ev.appBundleID] = entry
        }

        return map.map { bundleID, acc in
            let sortedCats = acc.categories.sorted { $0.rawValue < $1.rawValue }
            return TopAppUsageMetric(
                bundleID: bundleID,
                appName: acc.appName,
                appPath: acc.appPath,
                eventCount: acc.count,
                totalDurationSeconds: acc.duration,
                categories: sortedCats,
                lastTimestamp: acc.lastTs
            )
        }
        .sorted {
            if $0.eventCount != $1.eventCount { return $0.eventCount > $1.eventCount }
            return $0.lastTimestamp > $1.lastTimestamp
        }
    }

    var categoryDistributionInDashboard: [CategoryUsageMetric] {
        let events = eventsInDashboardRange
        guard !events.isEmpty else { return [] }
        var counts: [PermissionCategory: Int] = [:]
        for ev in events {
            counts[ev.category, default: 0] += 1
        }
        let total = Double(events.count)
        return counts
            .map { CategoryUsageMetric(category: $0.key, count: $0.value, share: Double($0.value) / total) }
            .sorted { $0.count > $1.count }
    }

    var recentGrantChanges: [PermissionEvent] {
        dashboardEvents.filter { $0.kind == .tccGrantChanged }.prefix(6).map { $0 }
    }

    var totalSensorDurationInDashboard: Double {
        let now = Date()
        return eventsInDashboardRange.reduce(0.0) { partial, ev in
            guard ev.kind == .sensorSession else { return partial }
            if let d = ev.durationSeconds { return partial + d }
            if let end = ev.endTimestamp { return partial + max(0, end.timeIntervalSince(ev.timestamp)) }
            if ev.outcome == .active { return partial + max(0, now.timeIntervalSince(ev.timestamp)) }
            return partial
        }
    }

    var highRiskGrantedAppsCount: Int {
        appSummaries.filter { summary in
            summary.grantedCategories.contains(where: { $0.isHighSensitivity })
        }.count
    }

    var filteredAppSummaries: [AppPermissionSummary] {
        let q = matrixSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return appSummaries.filter { summary in
            // Scope filter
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

            // Text search
            guard !q.isEmpty else { return true }
            return summary.appName.localizedCaseInsensitiveContains(q)
                || summary.bundleID.localizedCaseInsensitiveContains(q)
                || summary.permissions.contains { $0.category.displayName.localizedCaseInsensitiveContains(q) }
        }
    }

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
