import Charts
import NoSnitchCore
import SwiftUI

private enum ChartSeriesGroup: String, CaseIterable, Identifiable {
    case camera = "摄像头"
    case microphone = "麦克风"
    case screen = "录屏"
    case location = "定位"
    case privacy = "文件与隐私数据"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .camera: return .nsEmerald
        case .microphone: return .nsAmber
        case .screen: return .nsViolet
        case .location: return .nsCyan
        case .privacy: return .indigo
        }
    }

    static func from(_ category: PermissionCategory) -> ChartSeriesGroup {
        switch category {
        case .camera: return .camera
        case .microphone: return .microphone
        case .screenRecording: return .screen
        case .location: return .location
        default: return .privacy
        }
    }
}

private struct TrendChartPoint: Identifiable {
    var id: String { "\(slotIndex)-\(series.rawValue)" }
    let slotIndex: Int
    let date: Date
    let label: String
    let series: ChartSeriesGroup
    let count: Int
}

struct OverviewDashboardView: View {
    @Bindable var appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerToolbar

                if !appState.visibleActiveSessions.isEmpty {
                    liveRadarHeroSection
                }

                if !appState.hasFullDiskAccess {
                    fdaOnboardingGlassCard
                }

                kpiGridSection

                activityTrendChartCard

                bottomBentoRow
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
    }

    // MARK: - 1. Floating Liquid Glass Top Header

    private var headerToolbar: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text("隐私态势总览")
                        .font(.system(size: 22, weight: .bold, design: .rounded))

                    if appState.visibleActiveSessions.isEmpty {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(Color.nsEmerald)
                                .frame(width: 6.5, height: 6.5)
                            Text("静默受控")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.nsEmerald)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .liquidGlass(in: Capsule(), tint: Color.nsEmerald.opacity(0.18))
                    } else {
                        HStack(spacing: 5) {
                            LivePulseDot(color: .nsAmber, size: 6)
                            Text("\(appState.visibleActiveSessions.count) 项硬件活跃中")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.nsAmber)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .liquidGlass(in: Capsule(), tint: Color.nsAmber.opacity(0.22))
                    }
                }

                Text("纯本地 SQLite WAL 审计引擎 · 零网络遥测上传 · \(appState.cpuBrand) 能效核驱动")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            LiquidGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    // Range Switcher Capsule
                    HStack(spacing: 2) {
                        ForEach(DashboardRange.allCases) { range in
                            let selected = appState.dashboardRange == range
                            Button {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                    appState.dashboardRange = range
                                }
                            } label: {
                                Text(range.rawValue)
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5.5)
                                    .foregroundStyle(selected ? Color.primary : Color.secondary)
                                    .background(
                                        selected ? Color.accentColor.opacity(0.18) : Color.clear,
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .liquidGlass(in: Capsule(), interactive: true)

                    // System Process Pill Toggle
                    Button {
                        appState.showSystemProcesses.toggle()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: appState.showSystemProcesses ? "cpu.fill" : "cpu")
                                .font(.system(size: 11))
                            Text("系统进程")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .foregroundStyle(appState.showSystemProcesses ? Color.nsCyan : .secondary)
                    }
                    .buttonStyle(.plain)
                    .liquidGlass(
                        in: Capsule(),
                        tint: appState.showSystemProcesses ? Color.nsCyan.opacity(0.22) : nil,
                        interactive: true
                    )

                    // Quick Refresh
                    Button {
                        appState.refreshSystemDiagnostics()
                        Task { await appState.reloadAllData() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                    .liquidGlass(in: Circle(), interactive: true)
                    .help("刷新权限快照与统计数据")
                }
            }
        }
    }

    // MARK: - 2. Live Active Sensor Radar Hero

    private var liveRadarHeroSection: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            GlassBentoCard(cornerRadius: 18, padding: 16, tint: .nsAmber, useNativeLiquidGlass: true) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        LivePulseDot(color: .nsAmber, size: 8)
                        Text("实时硬件传感器雷达")
                            .font(.system(size: 13.5, weight: .bold))
                        Text("检测到敏感硬件正在被前台或后台进程持续占用")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("查看完整时间线") {
                            appState.selectedTab = .timeline
                        }
                        .controlSize(.small)
                        .liquidGlassButton()
                    }

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 270, maximum: 460), spacing: 12)],
                        spacing: 12
                    ) {
                        ForEach(appState.visibleActiveSessions) { session in
                            HStack(spacing: 12) {
                                AppIconView(bundleID: session.appBundleID, path: session.appPath, size: 36)

                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(session.appName)
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .lineLimit(1)
                                        CategoryPill(category: session.category, compact: true)
                                    }
                                    HStack(spacing: 6) {
                                        Text("已持续 \(TimeFormatters.liveElapsed(since: session.startedAt, now: context.date))")
                                            .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                                            .foregroundStyle(Color.nsAmber)
                                        if let dev = session.deviceName {
                                            Text("· \(dev)")
                                                .font(.system(size: 11))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                }

                                Spacer(minLength: 4)

                                GlassIconActionButton(
                                    symbol: "gearshape.fill",
                                    helpText: "打开系统隐私设置",
                                    tint: session.category.tintColor
                                ) {
                                    SystemIntegrationService.shared.openSystemSettings(for: session.category)
                                }
                            }
                            .padding(12)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .strokeBorder(session.category.tintColor.opacity(0.32), lineWidth: 1)
                            )
                        }
                    }
                }
            }
        }
    }

    // MARK: - 3. FDA Onboarding Card (when missing)

    private var fdaOnboardingGlassCard: some View {
        GlassBentoCard(cornerRadius: 16, padding: 15, tint: .nsCyan, useNativeLiquidGlass: true) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(Color.nsCyan.opacity(0.16))
                        .frame(width: 40, height: 40)
                    Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Color.nsCyan)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("开启「完全磁盘访问权限」以解锁完整应用授权矩阵")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text("摄像头与麦克风实时侦测已自动就绪；授予只读访问 TCC.db 后，即可汇总每个应用持有的全部隐私权限清单与授权变更。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 12)

                HStack(spacing: 8) {
                    Button("前往系统设置授权") {
                        SystemIntegrationService.shared.openFullDiskAccessSettings()
                    }
                    .controlSize(.small)
                    .liquidGlassButton(prominent: true)

                    Button("重新检测") {
                        appState.refreshSystemDiagnostics()
                    }
                    .controlSize(.small)
                    .liquidGlassButton()
                }
            }
        }
    }

    // MARK: - 4. Four KPI Bento Cards

    private var kpiGridSection: some View {
        let activeCount = appState.visibleActiveSessions.count
        let rangeEvents = appState.eventsInDashboardRange
        let totalDur = appState.totalSensorDurationInDashboard
        let highRiskApps = appState.highRiskGrantedAppsCount
        let grantChanges = appState.recentGrantChanges.count

        return LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4),
            spacing: 14
        ) {
            kpiCard(
                title: "实时敏感占用",
                value: "\(activeCount)",
                unit: "项",
                subtitle: activeCount > 0
                    ? appState.activeDistinctSensorCategories.map(\.shortMatrixTitle).joined(separator: " · ") + " 正在运行"
                    : "摄像头 · 麦克风 · 录屏静默",
                symbol: activeCount > 0 ? "eye.trianglebadge.exclamationmark.fill" : "checkmark.shield.fill",
                tint: activeCount > 0 ? .nsAmber : .nsEmerald,
                isLive: activeCount > 0
            ) {
                appState.selectedTab = .timeline
            }

            kpiCard(
                title: appState.dashboardRange == .last24Hours ? "24h 隐私调用" : "7 天隐私调用",
                value: "\(rangeEvents.count)",
                unit: "次",
                subtitle: totalDur > 0
                    ? "硬件累计占用 \(TimeFormatters.formatDurationCompact(totalDur))"
                    : "累计历史归档 \(appState.totalEventCount) 条",
                symbol: "waveform.path.ecg",
                tint: .nsCyan
            ) {
                appState.selectedTab = .timeline
            }

            kpiCard(
                title: "高敏感获权应用",
                value: "\(highRiskApps)",
                unit: "个",
                subtitle: appState.appSummaries.isEmpty
                    ? (appState.hasFullDiskAccess ? "正在扫描 TCC 授权库" : "授权 FDA 后自动盘点")
                    : "共纳管 \(appState.appSummaries.count) 个应用的授权档案",
                symbol: "lock.trianglebadge.exclamationmark.fill",
                tint: highRiskApps > 0 ? .nsCrimson : .nsViolet
            ) {
                appState.matrixFilterScope = highRiskApps > 0 ? .highRisk : .all
                appState.selectedTab = .matrix
            }

            kpiCard(
                title: "近期授权变更",
                value: "\(grantChanges)",
                unit: "次",
                subtitle: appState.settings.mutedBundleIDs.isEmpty
                    ? "实时桌面告警已开启守护"
                    : "已静默白名单 \(appState.settings.mutedBundleIDs.count) 个应用",
                symbol: "bell.badge.waveform.fill",
                tint: .nsViolet
            ) {
                appState.selectedTab = .settings
            }
        }
    }

    private func kpiCard(
        title: String,
        value: String,
        unit: String,
        subtitle: String,
        symbol: String,
        tint: Color,
        isLive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            GlassBentoCard(cornerRadius: 16, padding: 15, tint: tint, useNativeLiquidGlass: true) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        ZStack {
                            Circle()
                                .fill(tint.opacity(0.16))
                                .frame(width: 28, height: 28)
                            if isLive {
                                LivePulseDot(color: tint, size: 7)
                            } else {
                                Image(systemName: symbol)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(tint)
                            }
                        }
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(value)
                            .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.primary)
                        Text(unit)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }

                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - 5. Swift Charts Activity Trend Card

    private var activityTrendChartCard: some View {
        let points = buildTrendPoints()
        let totalInChart = points.reduce(0) { $0 + $1.count }

        return GlassBentoCard(cornerRadius: 18, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(appState.dashboardRange == .last24Hours ? "24 小时权限调用趋势" : "最近 7 天权限调用趋势")
                            .font(.system(size: 15, weight: .bold))
                        Text("按敏感硬件与隐私数据类型拆分的时段活跃度分布")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    // Custom Glass Legend
                    HStack(spacing: 12) {
                        ForEach(ChartSeriesGroup.allCases) { group in
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(group.color)
                                    .frame(width: 7, height: 7)
                                Text(group.rawValue)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                ZStack {
                    Chart(points) { pt in
                        BarMark(
                            x: .value("时段", pt.label),
                            y: .value("调用次数", pt.count)
                        )
                        .foregroundStyle(pt.series.color.gradient)
                        .cornerRadius(3.5)
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading) { value in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
                                .foregroundStyle(Color.secondary.opacity(0.22))
                            AxisValueLabel()
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .chartXAxis {
                        AxisMarks { value in
                            if let label = value.as(String.self) {
                                if shouldDisplayAxisLabel(label) {
                                    AxisValueLabel {
                                        Text(label)
                                            .font(.system(size: 10).monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    .frame(height: 190)

                    if totalInChart == 0 {
                        VStack(spacing: 6) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 18))
                                .foregroundStyle(Color.nsCyan)
                            Text("当前统计窗口内尚无敏感调用波动")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Text("当应用访问摄像头、麦克风、录屏、定位或变更授权时，这里会自动绘制分时柱状图")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .liquidGlass(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
    }

    private func shouldDisplayAxisLabel(_ label: String) -> Bool {
        if appState.dashboardRange == .last7Days {
            return true
        }
        // For 24 hourly labels ("HH:00"), display every 3 hours to keep axis airy
        guard let hourPart = label.split(separator: ":").first,
              let hour = Int(hourPart)
        else { return true }
        return hour % 3 == 0
    }

    private func buildTrendPoints() -> [TrendChartPoint] {
        let cal = Calendar.current
        let now = Date()
        let events = appState.eventsInDashboardRange

        switch appState.dashboardRange {
        case .last24Hours:
            let currentHour = cal.dateInterval(of: .hour, for: now)?.start ?? now
            let startHour = cal.date(byAdding: .hour, value: -23, to: currentHour) ?? now.addingTimeInterval(-23 * 3600)
            let fmt = DateFormatter()
            fmt.dateFormat = "HH:00"

            var buckets: [[ChartSeriesGroup: Int]] = Array(repeating: [:], count: 24)
            for ev in events where ev.timestamp >= startHour {
                let idx = Int(ev.timestamp.timeIntervalSince(startHour) / 3600.0)
                if idx >= 0 && idx < 24 {
                    let grp = ChartSeriesGroup.from(ev.category)
                    buckets[idx][grp, default: 0] += 1
                }
            }

            var points: [TrendChartPoint] = []
            for idx in 0..<24 {
                let slotDate = cal.date(byAdding: .hour, value: idx, to: startHour) ?? startHour
                let lbl = fmt.string(from: slotDate)
                for grp in ChartSeriesGroup.allCases {
                    points.append(
                        TrendChartPoint(
                            slotIndex: idx,
                            date: slotDate,
                            label: lbl,
                            series: grp,
                            count: buckets[idx][grp] ?? 0
                        )
                    )
                }
            }
            return points

        case .last7Days:
            let todayStart = cal.startOfDay(for: now)
            let startDay = cal.date(byAdding: .day, value: -6, to: todayStart) ?? now.addingTimeInterval(-6 * 86400)
            let fmt = DateFormatter()
            fmt.dateFormat = "MM/dd"

            var buckets: [[ChartSeriesGroup: Int]] = Array(repeating: [:], count: 7)
            for ev in events where ev.timestamp >= startDay {
                let dayDiff = cal.dateComponents([.day], from: startDay, to: cal.startOfDay(for: ev.timestamp)).day ?? -1
                if dayDiff >= 0 && dayDiff < 7 {
                    let grp = ChartSeriesGroup.from(ev.category)
                    buckets[dayDiff][grp, default: 0] += 1
                }
            }

            var points: [TrendChartPoint] = []
            for idx in 0..<7 {
                let slotDate = cal.date(byAdding: .day, value: idx, to: startDay) ?? startDay
                let lbl = idx == 6 ? "今天" : fmt.string(from: slotDate)
                for grp in ChartSeriesGroup.allCases {
                    points.append(
                        TrendChartPoint(
                            slotIndex: idx,
                            date: slotDate,
                            label: lbl,
                            series: grp,
                            count: buckets[idx][grp] ?? 0
                        )
                    )
                }
            }
            return points
        }
    }

    // MARK: - 6. Bottom Two-Column Bento Grid

    private var bottomBentoRow: some View {
        HStack(alignment: .top, spacing: 16) {
            topAppsCard
                .frame(maxWidth: .infinity)

            categoryAndGrantsCard
                .frame(maxWidth: .infinity)
        }
    }

    private var topAppsCard: some View {
        let topApps = Array(appState.topActiveAppsInDashboard.prefix(6))
        let maxCount = max(1, topApps.first?.eventCount ?? 1)

        return GlassBentoCard(cornerRadius: 18, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("高频权限调用应用", systemImage: "app.badge.checkmark")
                        .font(.system(size: 14.5, weight: .bold))
                    Spacer()
                    Button("全部矩阵") {
                        appState.selectedTab = .matrix
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                }

                if topApps.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "apps.iphone.badge.plus")
                            .font(.system(size: 26))
                            .foregroundStyle(.tertiary)
                        Text("暂无应用调用排行")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("触发硬件或隐私权限访问的应用将按活跃度在此排序")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 34)
                } else {
                    VStack(spacing: 10) {
                        ForEach(topApps) { item in
                            Button {
                                appState.filterTimeline(forBundleID: item.bundleID)
                            } label: {
                                VStack(spacing: 6) {
                                    HStack(spacing: 10) {
                                        AppIconView(bundleID: item.bundleID, path: item.appPath, size: 28)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.appName)
                                                .font(.system(size: 13, weight: .semibold))
                                                .lineLimit(1)
                                            HStack(spacing: 4) {
                                                ForEach(item.categories.prefix(3)) { cat in
                                                    Image(systemName: cat.sfSymbol)
                                                        .font(.system(size: 9.5, weight: .semibold))
                                                        .foregroundStyle(cat.tintColor)
                                                }
                                                if item.totalDurationSeconds > 0 {
                                                    Text("· 占用 \(TimeFormatters.formatDurationCompact(item.totalDurationSeconds))")
                                                        .font(.system(size: 10.5))
                                                        .foregroundStyle(.secondary)
                                                } else {
                                                    Text("· \(TimeFormatters.relativeOrShort(item.lastTimestamp))")
                                                        .font(.system(size: 10.5))
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                        }

                                        Spacer()

                                        Text("\(item.eventCount) 次")
                                            .font(.system(size: 12, weight: .bold).monospacedDigit())
                                            .foregroundStyle(.primary)
                                    }

                                    GeometryReader { geo in
                                        let ratio = max(0.06, CGFloat(item.eventCount) / CGFloat(maxCount))
                                        let barColor = item.categories.first?.tintColor ?? .nsCyan
                                        ZStack(alignment: .leading) {
                                            Capsule()
                                                .fill(Color.secondary.opacity(0.12))
                                            Capsule()
                                                .fill(
                                                    LinearGradient(
                                                        colors: [barColor, barColor.opacity(0.55)],
                                                        startPoint: .leading,
                                                        endPoint: .trailing
                                                    )
                                                )
                                                .frame(width: geo.size.width * ratio)
                                        }
                                    }
                                    .frame(height: 5)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var categoryAndGrantsCard: some View {
        let categories = Array(appState.categoryDistributionInDashboard.prefix(5))
        let grantDiffs = Array(appState.recentGrantChanges.prefix(3))

        return GlassBentoCard(cornerRadius: 18, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("敏感权限类型分布", systemImage: "chart.pie.fill")
                        .font(.system(size: 14.5, weight: .bold))
                    Spacer()
                    if !categories.isEmpty {
                        Text("点击按类别筛选")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                }

                if categories.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "shield.checkered")
                            .font(.system(size: 26))
                            .foregroundStyle(.tertiary)
                        Text("暂无类别分布统计")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 22)
                } else {
                    VStack(spacing: 9) {
                        ForEach(categories) { metric in
                            Button {
                                appState.filterTimeline(forCategory: metric.category)
                            } label: {
                                HStack(spacing: 10) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(metric.category.tintColor.opacity(0.15))
                                            .frame(width: 26, height: 26)
                                        Image(systemName: metric.category.sfSymbol)
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(metric.category.tintColor)
                                    }

                                    Text(metric.category.displayName)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .frame(width: 96, alignment: .leading)
                                        .lineLimit(1)

                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule()
                                                .fill(Color.secondary.opacity(0.12))
                                            Capsule()
                                                .fill(metric.category.tintColor.gradient)
                                                .frame(width: max(8, geo.size.width * CGFloat(metric.share)))
                                        }
                                    }
                                    .frame(height: 6)

                                    Text("\(Int((metric.share * 100).rounded()))%")
                                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 34, alignment: .trailing)

                                    Text("\(metric.count)")
                                        .font(.system(size: 12, weight: .bold).monospacedDigit())
                                        .frame(width: 32, alignment: .trailing)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider()
                    .opacity(0.5)

                VStack(alignment: .leading, spacing: 8) {
                    Text("最近 TCC 授权变更")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.secondary)

                    if grantDiffs.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundStyle(Color.nsEmerald)
                            Text("近期未检测到应用新增提权或授权状态篡改")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    } else {
                        ForEach(grantDiffs) { ev in
                            Button {
                                appState.selectedEvent = ev
                                appState.selectedTab = .timeline
                            } label: {
                                HStack(spacing: 8) {
                                    AppIconView(bundleID: ev.appBundleID, path: ev.appPath, size: 20)
                                    Text(ev.appName)
                                        .font(.system(size: 12, weight: .semibold))
                                        .lineLimit(1)
                                    CategoryPill(category: ev.category, compact: true)
                                    OutcomeBadge(outcome: ev.outcome)
                                    Spacer()
                                    Text(TimeFormatters.relativeOrShort(ev.timestamp))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}
