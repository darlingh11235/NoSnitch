import AppKit
import Foundation
import NoSnitchCore
import Observation
import UniformTypeIdentifiers

public enum SidebarTab: String, CaseIterable, Identifiable {
    case timeline = "实时状态与时间线"
    case matrix = "应用权限总览"
    case settings = "规则与系统设置"

    public var id: String { rawValue }

    var sfSymbol: String {
        switch self {
        case .timeline: return "waveform.path.ecg.rectangle"
        case .matrix: return "square.grid.2x2"
        case .settings: return "slider.horizontal.3"
        }
    }
}

@MainActor
@Observable
final class AppState {
    // Navigation & Filters
    var selectedTab: SidebarTab = .timeline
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
    var matrixSearchText: String = ""
    var selectedEvent: PermissionEvent? = nil

    // Live Data
    var activeSessions: [ActiveSensorSession] = []
    var timelineEvents: [PermissionEvent] = []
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
        // If helper is connected, avoid duplicate unified log events from the user-space stream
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
        let menuFilter = EventQueryFilter(
            includeSystemProcesses: showSystemProcesses,
            includeRawTCCAccess: false,
            limit: 10
        )

        let events = (try? await db.queryEvents(filter: filter)) ?? []
        let menuEvents = (try? await db.queryEvents(filter: menuFilter)) ?? []
        let count = (try? await db.totalEventCount()) ?? 0
        let size = await db.databaseFileSizeBytes()

        self.timelineEvents = events
        self.recentMenuEvents = menuEvents
        self.totalEventCount = count
        self.databaseSizeBytes = size
    }

    func reloadAppSummaries() async {
        guard let db = database else { return }
        let summaries = (try? await db.fetchAppSummaries(includeSystemProcesses: showSystemProcesses)) ?? []
        self.appSummaries = summaries
    }

    func filterTimeline(forBundleID bundleID: String) {
        selectedBundleFilter = bundleID
        selectedCategory = nil
        selectedTab = .timeline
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

    var databasePathDisplay: String {
        database?.path ?? SQLiteDatabase.defaultDatabasePath()
    }

    var visibleActiveSessions: [ActiveSensorSession] {
        if showSystemProcesses { return activeSessions }
        return activeSessions.filter { !$0.isSystemProcess }
    }

    var filteredAppSummaries: [AppPermissionSummary] {
        let q = matrixSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return appSummaries }
        return appSummaries.filter {
            $0.appName.localizedCaseInsensitiveContains(q)
                || $0.bundleID.localizedCaseInsensitiveContains(q)
                || $0.permissions.contains { $0.category.displayName.localizedCaseInsensitiveContains(q) }
        }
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
