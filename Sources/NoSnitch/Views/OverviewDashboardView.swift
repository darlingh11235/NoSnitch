import Charts
import NoSnitchCore
import SwiftUI

private enum ChartSeriesGroup: String, CaseIterable, Identifiable {
    case camera = "摄像头"
    case microphone = "麦克风"
    case screen = "录屏"
    case location = "定位"
    case privacy = "文件与隐私"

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
    @State private var selectedChartLabel: String? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GlassEffectContainer(spacing: 12) {
                    VStack(alignment: .leading, spacing: 12) {
                        if !appState.visibleActiveSessions.isEmpty {
                            liveRadarHeroSection
                                .glassEffectTransition(.materialize)
                        }

                        if !appState.hasFullDiskAccess {
                            fdaCompactGlassStrip
                                .glassEffectTransition(.materialize)
                        }
                    }
                }

                kpiGridSection

                activityTrendChartCard

                bottomBentoRow
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
        .scrollContentBackground(.hidden)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .safeAreaBar(edge: .top) {
            floatingTopRefractionBar
                .padding(.horizontal, 20)
                .padding(.top, 36)
                .padding(.bottom, 6)
        }
    }

    // MARK: - 1. Floating Liquid Glass Top Refraction Bar

    private var floatingTopRefractionBar: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                // Floating Title & Live Guard Capsule (Single `.glassEffect`, zero nested glass!)
                HStack(spacing: 10) {
                    Text("隐私态势总览")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)

                    HStack(spacing: 5) {
                        if appState.visibleActiveSessions.isEmpty {
                            Circle()
                                .fill(Color.nsEmerald)
                                .frame(width: 6.5, height: 6.5)
                                .shadow(color: Color.nsEmerald.opacity(0.7), radius: 3)
                            Text("静默受控")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.nsEmerald)
                        } else {
                            LivePulseDot(color: .nsAmber, size: 6)
                            Text("\(appState.visibleActiveSessions.count) 项硬件活跃")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.nsAmber)
                        }
                    }
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 2.5)
                    .background(
                        (appState.visibleActiveSessions.isEmpty ? Color.nsEmerald : Color.nsAmber).opacity(0.16),
                        in: Capsule()
                    )
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 8)
                .glassEffect(.regular, in: Capsule())

                Spacer(minLength: 8)

                // Liquid Droplet Range Switcher (Zero blurred text!)
                GlassSegmentedControl(
                    items: DashboardRange.allCases,
                    selection: $appState.dashboardRange,
                    accent: .nsCyan,
                    title: { $0.rawValue }
                )

                GlassCapsuleToggle(
                    title: "系统进程",
                    symbol: "cpu",
                    isOn: $appState.showSystemProcesses,
                    tint: .nsCyan
                )

                GlassDropletIconButton(symbol: "arrow.clockwise", helpText: "刷新权限快照与统计") {
                    appState.refreshSystemDiagnostics()
                    Task { await appState.reloadAllData() }
                }
            }
        }
    }

    // MARK: - 2. Live Active Sensor Radar Hero

    private var liveRadarHeroSection: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            LiquidCard(cornerRadius: 18, padding: 14, density: .regular, subtleTint: .nsAmber, isSelected: true) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        LivePulseDot(color: .nsAmber, size: 7.5)
                        Text("实时硬件传感器雷达")
                            .font(.system(size: 13.5, weight: .bold))
                        Text("检测到敏感硬件正在被持续调用")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("查看时间线") {
                            withAnimation(.bouncy(duration: 0.34)) {
                                appState.selectedTab = .timeline
                            }
                        }
                        .controlSize(.small)
                        .buttonStyle(.glass)
                    }

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 260, maximum: 450), spacing: 10)],
                        spacing: 10
                    ) {
                        ForEach(appState.visibleActiveSessions) { session in
                            HStack(spacing: 11) {
                                AppIconView(bundleID: session.appBundleID, path: session.appPath, size: 34)

                                VStack(alignment: .leading, spacing: 2.5) {
                                    HStack(spacing: 6) {
                                        Text(session.appName)
                                            .font(.system(size: 13, weight: .semibold))
                                            .lineLimit(1)
                                        CategoryPill(category: session.category, compact: true)
                                    }
                                    HStack(spacing: 6) {
                                        Text("已持续 \(TimeFormatters.liveElapsed(since: session.startedAt, now: context.date))")
                                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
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

                                Button {
                                    SystemIntegrationService.shared.openSystemSettings(for: session.category)
                                } label: {
                                    Image(systemName: "gearshape.fill")
                                        .font(.system(size: 11.5))
                                }
                                .buttonStyle(.glass)
                                .controlSize(.small)
                            }
                            .padding(10)
                            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
            }
        }
    }

    // MARK: - 3. Compact Clear-Glass FDA Strip (No Baby-Blue Block!)

    private var fdaCompactGlassStrip: some View {
        LiquidCard(cornerRadius: 16, padding: 12, density: .clear) {
            HStack(spacing: 12) {
                Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.nsCyan)
                    .frame(width: 34, height: 34)
                    .background(Color.nsCyan.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 1.5) {
                    Text("开启「完全磁盘访问权限」以解锁静态 TCC 授权全景")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("当前已实时捕获并呈现硬件与日志调用动态；授权只读访问 TCC.db 后将自动补全所有历史静态授权勾选项。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 12)

                HStack(spacing: 8) {
                    Button("前往授权") {
                        SystemIntegrationService.shared.openFullDiskAccessSettings()
                    }
                    .controlSize(.small)
                    .buttonStyle(.glass)

                    Button("重新检测") {
                        appState.refreshSystemDiagnostics()
                    }
                    .controlSize(.small)
                    .buttonStyle(.glass)
                }
            }
        }
    }

    // MARK: - 4. Four Untinted Crystal `.glassEffect(.clear)` KPI Cards

    private var kpiGridSection: some View {
        let activeCount = appState.visibleActiveSessions.count
        let rangeEvents = appState.eventsInDashboardRange
        let totalDur = appState.totalSensorDurationInDashboard
        let highRiskApps = appState.highRiskGrantedAppsCount
        let grantChanges = appState.recentGrantChanges.count

        return LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4),
            spacing: 12
        ) {
            crystalKPICard(
                title: "实时敏感占用",
                value: "\(activeCount)",
                unit: "项",
                subtitle: activeCount > 0
                    ? appState.activeDistinctSensorCategories.map(\.shortMatrixTitle).joined(separator: " · ") + " 正在运行"
                    : "摄像头 · 麦克风 · 录屏静默",
                symbol: activeCount > 0 ? "eye.trianglebadge.exclamationmark.fill" : "checkmark.shield.fill",
                accent: activeCount > 0 ? .nsAmber : .nsEmerald,
                isLive: activeCount > 0
            ) {
                withAnimation(.bouncy(duration: 0.34)) {
                    appState.selectedTab = .timeline
                }
            }

            crystalKPICard(
                title: appState.dashboardRange == .last24Hours ? "24h 隐私调用" : "7 天隐私调用",
                value: "\(rangeEvents.count)",
                unit: "次",
                subtitle: totalDur > 0
                    ? "硬件累计占用 \(TimeFormatters.formatDurationCompact(totalDur))"
                    : "累计本地归档 \(appState.totalEventCount) 条",
                symbol: "waveform.path.ecg",
                accent: .nsCyan
            ) {
                withAnimation(.bouncy(duration: 0.34)) {
                    appState.selectedTab = .timeline
                }
            }

            crystalKPICard(
                title: "涉及高敏应用",
                value: "\(highRiskApps)",
                unit: "个",
                subtitle: "共盘点 \(appState.appSummaries.count) 个应用档案",
                symbol: "lock.trianglebadge.exclamationmark.fill",
                accent: highRiskApps > 0 ? .nsCrimson : .nsViolet
            ) {
                withAnimation(.bouncy(duration: 0.34)) {
                    appState.matrixFilterScope = highRiskApps > 0 ? .highRisk : .all
                    appState.selectedTab = .matrix
                }
            }

            crystalKPICard(
                title: "近期授权变更",
                value: "\(grantChanges)",
                unit: "次",
                subtitle: appState.settings.mutedBundleIDs.isEmpty
                    ? "实时桌面告警守护已开启"
                    : "白名单已静默 \(appState.settings.mutedBundleIDs.count) 个应用",
                symbol: "bell.badge.waveform.fill",
                accent: .nsViolet
            ) {
                withAnimation(.bouncy(duration: 0.34)) {
                    appState.selectedTab = .settings
                }
            }
        }
    }

    private func crystalKPICard(
        title: String,
        value: String,
        unit: String,
        subtitle: String,
        symbol: String,
        accent: Color,
        isLive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            LiquidCard(cornerRadius: 18, padding: 14, density: .clear, interactive: true) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text(title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.68))
                        Spacer()
                        ZStack {
                            if isLive {
                                LivePulseDot(color: accent, size: 6.5)
                            } else {
                                Image(systemName: symbol)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(accent)
                            }
                        }
                        .frame(width: 28, height: 28)
                        .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(accent.opacity(0.30), lineWidth: 0.75)
                        )
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(value)
                            .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white)
                            .contentTransition(.numericText())
                        Text(unit)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                    }

                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - 5. Crystal `.glassEffect(.clear)` Interactive Trend Chart Card

    private var activityTrendChartCard: some View {
        let points = buildTrendPoints()
        let totalInChart = points.reduce(0) { $0 + $1.count }

        return LiquidCard(cornerRadius: 20, padding: 16, density: .clear) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(appState.dashboardRange == .last24Hours ? "24 小时权限调用趋势" : "最近 7 天权限调用趋势")
                                .font(.system(size: 14.5, weight: .bold))
                            if let hovered = selectedChartLabel {
                                let slotTotal = points.filter { $0.label == hovered }.reduce(0) { $0 + $1.count }
                                Text("\(hovered) · \(slotTotal) 次调用")
                                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(Color.nsCyan)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(Color.nsCyan.opacity(0.16), in: Capsule())
                            }
                        }
                        Text("按敏感硬件与隐私数据类型拆分的时段活跃度分布（悬停柱体可检视单时段明细）")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.55))
                    }

                    Spacer()

                    HStack(spacing: 11) {
                        ForEach(ChartSeriesGroup.allCases) { group in
                            HStack(spacing: 4.5) {
                                Circle()
                                    .fill(group.color)
                                    .frame(width: 6.5, height: 6.5)
                                    .shadow(color: group.color.opacity(0.6), radius: 2.5)
                                Text(group.rawValue)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.68))
                            }
                        }
                    }
                }

                ZStack {
                    Chart {
                        ForEach(points) { pt in
                            BarMark(
                                x: .value("时段", pt.label),
                                y: .value("调用次数", pt.count),
                                width: .ratio(0.58)
                            )
                            .foregroundStyle(pt.series.color.gradient)
                            .cornerRadius(4)
                        }

                        if let hovered = selectedChartLabel {
                            RuleMark(x: .value("时段", hovered))
                                .foregroundStyle(Color.nsCyan.opacity(0.45))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        }
                    }
                    .chartXSelection(value: $selectedChartLabel)
                    .chartYAxis {
                        AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
                                .foregroundStyle(Color.white.opacity(0.10))
                            AxisValueLabel()
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(Color.white.opacity(0.45))
                        }
                    }
                    .chartXAxis {
                        AxisMarks { value in
                            if let label = value.as(String.self), shouldDisplayAxisLabel(label) {
                                AxisValueLabel {
                                    Text(label)
                                        .font(.system(size: 10).monospacedDigit())
                                        .foregroundStyle(Color.white.opacity(0.52))
                                }
                            }
                        }
                    }
                    .frame(height: 158)
                    .animation(.bouncy(duration: 0.36), value: appState.dashboardRange)

                    if totalInChart == 0 {
                        Text("当前统计窗口内尚无敏感调用波动")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }
            }
        }
    }

    private func shouldDisplayAxisLabel(_ label: String) -> Bool {
        if appState.dashboardRange == .last7Days {
            return true
        }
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

    // MARK: - 6. Bottom Two-Column Crystal `.glassEffect(.clear)` Bento Row

    private var bottomBentoRow: some View {
        HStack(alignment: .top, spacing: 14) {
            topAppsCard
                .frame(maxWidth: .infinity)

            categoryAndGrantsCard
                .frame(maxWidth: .infinity)
        }
    }

    private var topAppsCard: some View {
        let topApps = Array(appState.topActiveAppsInDashboard.prefix(5))
        let maxCount = max(1, topApps.first?.eventCount ?? 1)

        return LiquidCard(cornerRadius: 20, padding: 16, density: .clear) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("高频权限调用应用", systemImage: "app.badge.checkmark")
                        .font(.system(size: 14, weight: .bold))
                    Spacer()
                    Button("全部矩阵") {
                        withAnimation(.bouncy(duration: 0.34)) {
                            appState.selectedTab = .matrix
                        }
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                }

                if topApps.isEmpty {
                    Text("暂无应用调用排行")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.45))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                } else {
                    VStack(spacing: 8) {
                        ForEach(topApps) { item in
                            Button {
                                withAnimation(.bouncy(duration: 0.34)) {
                                    appState.filterTimeline(forBundleID: item.bundleID)
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    AppIconView(bundleID: item.bundleID, path: item.appPath, size: 26)

                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(item.appName)
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Spacer()
                                            Text("\(item.eventCount) 次")
                                                .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                                                .foregroundStyle(.white.opacity(0.75))
                                        }

                                        GeometryReader { geo in
                                            let ratio = max(0.06, CGFloat(item.eventCount) / CGFloat(maxCount))
                                            let barColor = item.categories.first?.tintColor ?? .nsCyan
                                            ZStack(alignment: .leading) {
                                                Capsule()
                                                    .fill(Color.white.opacity(0.09))
                                                Capsule()
                                                    .fill(barColor.gradient)
                                                    .frame(width: geo.size.width * ratio)
                                                    .shadow(color: barColor.opacity(0.45), radius: 3)
                                            }
                                        }
                                        .frame(height: 5)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .contentShape(Rectangle())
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

        return LiquidCard(cornerRadius: 20, padding: 16, density: .clear) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("敏感权限类型分布", systemImage: "chart.pie.fill")
                        .font(.system(size: 14, weight: .bold))
                    Spacer()
                    if !categories.isEmpty {
                        Text("点击按类别筛选")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }

                if categories.isEmpty {
                    Text("暂无类别分布统计")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.45))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                } else {
                    VStack(spacing: 8) {
                        ForEach(categories) { metric in
                            Button {
                                withAnimation(.bouncy(duration: 0.34)) {
                                    appState.filterTimeline(forCategory: metric.category)
                                }
                            } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: metric.category.sfSymbol)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(metric.category.tintColor)
                                        .frame(width: 24, height: 24)
                                        .background(metric.category.tintColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                                    Text(metric.category.displayName)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.88))
                                        .frame(width: 92, alignment: .leading)
                                        .lineLimit(1)

                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule()
                                                .fill(Color.white.opacity(0.09))
                                            Capsule()
                                                .fill(metric.category.tintColor.gradient)
                                                .frame(width: max(6, geo.size.width * CGFloat(metric.share)))
                                        }
                                    }
                                    .frame(height: 5.5)

                                    Text("\(Int((metric.share * 100).rounded()))%")
                                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                                        .foregroundStyle(.white.opacity(0.62))
                                        .frame(width: 34, alignment: .trailing)

                                    Text("\(metric.count)")
                                        .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                                        .foregroundStyle(.white)
                                        .frame(width: 28, alignment: .trailing)
                                }
                                .padding(.vertical, 2)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider()
                    .overlay(Color.white.opacity(0.10))

                HStack(spacing: 8) {
                    if grantDiffs.isEmpty {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.nsEmerald)
                        Text("近期未检测到应用新增提权或 TCC 授权篡改")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.62))
                    } else {
                        Image(systemName: "bell.badge.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.nsAmber)
                        Text("检测到 \(grantDiffs.count) 次 TCC 授权变更")
                            .font(.system(size: 11.5, weight: .semibold))
                        Spacer()
                        Button("查看明细") {
                            withAnimation(.bouncy(duration: 0.34)) {
                                appState.selectedTab = .timeline
                            }
                        }
                        .buttonStyle(.glass)
                        .controlSize(.mini)
                    }
                }
            }
        }
    }
}
