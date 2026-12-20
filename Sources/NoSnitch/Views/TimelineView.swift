import NoSnitchCore
import SwiftUI

private struct TimelineDaySection: Identifiable {
    let id: Date
    let title: String
    let events: [PermissionEvent]
}

struct TimelineAuditView: View {
    @Bindable var appState: AppState
    @Namespace private var filterMorphNS

    private let quickCategories: [PermissionCategory] = [
        .camera, .microphone, .screenRecording, .location,
        .fullDiskAccess, .accessibility, .inputMonitoring,
        .filesAndFolders, .photos, .contacts, .automation,
    ]

    var body: some View {
        ScrollView {
            if appState.timelineEvents.isEmpty {
                emptyTimelineView
                    .padding(.top, 70)
            } else {
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(groupedDaySections) { section in
                        VStack(alignment: .leading, spacing: 10) {
                            // Floating Liquid Glass Date Pill
                            HStack(spacing: 8) {
                                Image(systemName: "calendar.badge.clock")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color.nsCyan)
                                Text(section.title)
                                    .font(.system(size: 12, weight: .bold))
                                Text("\(section.events.count) 条记录")
                                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5.5)
                            .glassEffect(.regular, in: Capsule())
                            .padding(.leading, 6)

                            VStack(spacing: 4) {
                                ForEach(Array(section.events.enumerated()), id: \.element.id) { idx, event in
                                    TimelineTrackEventRow(
                                        event: event,
                                        isFirst: idx == 0,
                                        isLast: idx == section.events.count - 1,
                                        isSelected: appState.selectedEvent?.id == event.id,
                                        isMuted: appState.settings.mutedBundleIDs.contains(event.appBundleID),
                                        onSelect: {
                                            withAnimation(.bouncy(duration: 0.36, extraBounce: 0.06)) {
                                                if appState.selectedEvent?.id == event.id {
                                                    appState.selectedEvent = nil
                                                } else {
                                                    appState.selectedEvent = event
                                                }
                                            }
                                        },
                                        onToggleMute: {
                                            appState.toggleMute(bundleID: event.appBundleID)
                                        },
                                        onOpenSettings: {
                                            SystemIntegrationService.shared.openSystemSettings(for: event.category)
                                        },
                                        onRevealFinder: {
                                            SystemIntegrationService.shared.revealAppInFinder(path: event.appPath)
                                        },
                                        onFocusApp: {
                                            withAnimation(.bouncy(duration: 0.34)) {
                                                appState.openAppInMatrix(bundleID: event.appBundleID)
                                            }
                                        }
                                    )
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
        }
        .scrollContentBackground(.hidden)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .safeAreaBar(edge: .top) {
            VStack(spacing: 8) {
                floatingFilterRefractionBar
                if !appState.visibleActiveSessions.isEmpty {
                    liveActiveSensorStrip
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 10)
            .padding(.bottom, 6)
        }
        .safeAreaBar(edge: .trailing) {
            GlassEffectContainer(spacing: 12) {
                if let selected = appState.selectedEvent {
                    eventInspectorDrawer(selected)
                        .frame(width: 344)
                        .padding(.vertical, 12)
                        .padding(.trailing, 18)
                        .glassEffectTransition(.materialize)
                }
            }
        }
        .animation(.bouncy(duration: 0.36, extraBounce: 0.06), value: appState.selectedEvent?.id)
    }

    // MARK: - 1. Floating Top Liquid Glass Refraction Filter Pod

    private var floatingFilterRefractionBar: some View {
        GlassBentoCard(cornerRadius: 20, padding: 13, prominence: .regular) {
            VStack(alignment: .leading, spacing: 10) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 9) {
                        // Search Capsule
                        HStack(spacing: 7) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.secondary)

                            TextField("搜索应用名、Bundle ID、底层服务或摘要…", text: $appState.searchText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12.5))

                            if !appState.searchText.isEmpty {
                                Button {
                                    appState.searchText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }

                            Text("\(appState.timelineEvents.count) 条")
                                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                .padding(.horizontal, 7.5)
                                .padding(.vertical, 2)
                                .foregroundStyle(.secondary)
                                .glassEffect(.clear, in: Capsule())
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .glassEffect(.clear.interactive(), in: Capsule())

                        // Time Range Menu Capsule
                        Menu {
                            ForEach(TimelineRange.allCases) { range in
                                Button {
                                    appState.selectedRange = range
                                } label: {
                                    if appState.selectedRange == range {
                                        Label(range.rawValue, systemImage: "checkmark")
                                    } else {
                                        Text(range.rawValue)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(appState.selectedRange.rawValue)
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                        }
                        .buttonStyle(.glass)

                        // Liquid Glass Pill Toggles
                        LiquidPillToggle(
                            title: "系统进程",
                            symbol: "cpu",
                            isOn: $appState.showSystemProcesses,
                            tint: .nsCyan
                        )

                        LiquidPillToggle(
                            title: "原始明细",
                            symbol: "waveform",
                            isOn: $appState.showRawEvents,
                            tint: .nsViolet,
                            helpText: "展开被聚合的底层高频 TCC 校验明细"
                        )

                        // Export Menu
                        Menu {
                            Button("导出 CSV 审计报告") {
                                appState.exportAuditReport(format: .csv)
                            }
                            Button("导出 JSON 审计报告") {
                                appState.exportAuditReport(format: .json)
                            }
                        } label: {
                            Label("导出", systemImage: "square.and.arrow.up")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .buttonStyle(.glass)
                    }
                }

                // Liquid Morphing Category Filter Strip
                ScrollView(.horizontal, showsIndicators: false) {
                    GlassEffectContainer(spacing: 6) {
                        HStack(spacing: 6) {
                            liquidCategoryChip(
                                id: "all",
                                title: "全部权限",
                                symbol: "sparkles",
                                tint: .accentColor,
                                isSelected: appState.selectedCategory == nil
                            ) {
                                withAnimation(.bouncy(duration: 0.36, extraBounce: 0.08)) {
                                    appState.selectedCategory = nil
                                }
                            }

                            ForEach(quickCategories) { cat in
                                liquidCategoryChip(
                                    id: cat.rawValue,
                                    title: cat.shortMatrixTitle,
                                    symbol: cat.sfSymbol,
                                    tint: cat.tintColor,
                                    isSelected: appState.selectedCategory == cat
                                ) {
                                    withAnimation(.bouncy(duration: 0.36, extraBounce: 0.08)) {
                                        appState.selectedCategory = (appState.selectedCategory == cat) ? nil : cat
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                if let bundleFilter = appState.selectedBundleFilter {
                    HStack(spacing: 8) {
                        AppIconView(bundleID: bundleFilter, path: nil, size: 18)
                        Text("正在聚焦应用：\(bundleFilter)")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                        Button {
                            withAnimation(.bouncy(duration: 0.32)) {
                                appState.clearBundleFilter()
                            }
                        } label: {
                            Label("取消聚焦", systemImage: "xmark.circle.fill")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        Spacer()
                        Button("查看权限档案") {
                            withAnimation(.bouncy(duration: 0.34)) {
                                appState.openAppInMatrix(bundleID: bundleFilter)
                            }
                        }
                        .buttonStyle(.glass)
                        .controlSize(.mini)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassEffect(.regular.tint(Color.accentColor.opacity(0.20)), in: Capsule())
                    .glassEffectTransition(.materialize)
                }
            }
        }
    }

    private func liquidCategoryChip(
        id: String,
        title: String,
        symbol: String,
        tint: Color,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4.5) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
            }
            .padding(.horizontal, 10.5)
            .padding(.vertical, 5.5)
            .foregroundStyle(isSelected ? tint : .primary.opacity(0.82))
            .background {
                if isSelected {
                    Capsule()
                        .fill(.clear)
                        .glassEffect(
                            .regular.tint(tint.opacity(0.32)).interactive(),
                            in: Capsule()
                        )
                        .glassEffectID("timelineCategorySelection", in: filterMorphNS)
                        .glassEffectTransition(.matchedGeometry)
                } else {
                    Capsule()
                        .fill(.clear)
                        .glassEffect(.clear.interactive(), in: Capsule())
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 2. Floating Live Active Sensor Strip

    private var liveActiveSensorStrip: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        ForEach(appState.visibleActiveSessions) { session in
                            HStack(spacing: 10) {
                                LivePulseDot(color: session.category.tintColor, size: 7)
                                AppIconView(bundleID: session.appBundleID, path: session.appPath, size: 28)

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(session.appName)
                                            .font(.system(size: 12.5, weight: .semibold))
                                        CategoryPill(category: session.category, compact: true)
                                    }
                                    HStack(spacing: 6) {
                                        Text("实时占用 \(TimeFormatters.liveElapsed(since: session.startedAt, now: context.date))")
                                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                            .foregroundStyle(session.category.tintColor)
                                        if let dev = session.deviceName {
                                            Text("· \(dev)")
                                                .font(.system(size: 11))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }

                                Button("隐私设置") {
                                    SystemIntegrationService.shared.openSystemSettings(for: session.category)
                                }
                                .controlSize(.small)
                                .buttonStyle(.glass)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .glassEffect(
                                .regular.tint(session.category.tintColor.opacity(0.22)).interactive(),
                                in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                            )
                            .glassEffectTransition(.materialize)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 3. Day Grouping & Empty State

    private var groupedDaySections: [TimelineDaySection] {
        let cal = Calendar.current
        var order: [Date] = []
        var bucketMap: [Date: [PermissionEvent]] = [:]

        for ev in appState.timelineEvents {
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

    private var emptyTimelineView: some View {
        VStack(spacing: 14) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Color.nsCyan)
                .frame(width: 68, height: 68)
                .glassEffect(.regular.tint(Color.nsCyan.opacity(0.22)), in: Circle())

            Text("当前筛选条件下暂无权限活动")
                .font(.system(size: 16, weight: .bold))
            Text("当应用开启摄像头、麦克风、录屏、定位服务或发生 TCC 隐私授权变更时，事件将按时间轴自动归档于此。")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)

            if appState.selectedCategory != nil || !appState.searchText.isEmpty || appState.selectedBundleFilter != nil {
                Button("重置全部筛选条件") {
                    withAnimation(.bouncy(duration: 0.34)) {
                        appState.selectedCategory = nil
                        appState.searchText = ""
                        appState.selectedBundleFilter = nil
                    }
                }
                .controlSize(.small)
                .buttonStyle(.glassProminent)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 4. Floating Liquid Glass Event Inspector Drawer

    private func eventInspectorDrawer(_ event: PermissionEvent) -> some View {
        GlassBentoCard(cornerRadius: 22, padding: 18, prominence: .regular, tint: event.category.tintColor) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top, spacing: 12) {
                        AppIconView(bundleID: event.appBundleID, path: event.appPath, size: 44)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(event.appName)
                                .font(.system(size: 16, weight: .bold))
                                .lineLimit(2)
                            Text(event.appBundleID)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }

                        Spacer(minLength: 4)

                        GlassIconActionButton(symbol: "xmark", helpText: "关闭详情抽屉") {
                            withAnimation(.bouncy(duration: 0.34)) {
                                appState.selectedEvent = nil
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        CategoryPill(category: event.category)
                        OutcomeBadge(outcome: event.outcome)
                        if event.isSystemProcess {
                            Text("系统进程")
                                .font(.system(size: 10.5, weight: .semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .glassEffect(.clear, in: Capsule())
                                .foregroundStyle(.secondary)
                        }
                    }

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        drawerMetricTile(title: "事件类型", value: event.kind.displayName, symbol: "tag.fill")
                        drawerMetricTile(title: "采集引擎", value: event.source.displayName, symbol: "antenna.radiowaves.left.and.right")
                        drawerMetricTile(title: "持续时长", value: event.formattedDuration ?? "瞬时事件", symbol: "clock.fill")
                        drawerMetricTile(
                            title: "进程 / 聚合",
                            value: event.pid != nil ? "PID \(event.pid!)" : "×\(event.rawEventCount) 次",
                            symbol: "terminal.fill"
                        )
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        drawerDetailLine("开始时间", TimeFormatters.fullDateTime.string(from: event.timestamp))
                        if let end = event.endTimestamp {
                            drawerDetailLine("结束时间", TimeFormatters.fullDateTime.string(from: end))
                        }
                        drawerDetailLine("底层服务", event.rawService, monospaced: true)
                        if event.rawEventCount > 1 {
                            drawerDetailLine("高频聚合", "已自动合并 \(event.rawEventCount) 次连续校验")
                        }
                        if let path = event.appPath {
                            drawerDetailLine("可执行路径", path, monospaced: true)
                        }
                    }
                    .padding(12)
                    .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    if !event.details.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("原始审计载荷摘要")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.secondary)
                            Text(event.details)
                                .font(.system(size: 11, design: .monospaced))
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .textSelection(.enabled)
                        }
                    }

                    VStack(spacing: 8) {
                        Button {
                            SystemIntegrationService.shared.openSystemSettings(for: event.category)
                        } label: {
                            Label("打开「\(event.category.displayName)」系统隐私设置", systemImage: "gearshape.fill")
                                .font(.system(size: 12.5, weight: .semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .controlSize(.regular)
                        .buttonStyle(.glassProminent)

                        HStack(spacing: 8) {
                            let isMuted = appState.settings.mutedBundleIDs.contains(event.appBundleID)
                            Button {
                                appState.toggleMute(bundleID: event.appBundleID)
                            } label: {
                                Label(
                                    isMuted ? "恢复通知" : "静默通知",
                                    systemImage: isMuted ? "bell.fill" : "bell.slash.fill"
                                )
                                .font(.system(size: 12, weight: .medium))
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glass)

                            Button {
                                withAnimation(.bouncy(duration: 0.34)) {
                                    appState.openAppInMatrix(bundleID: event.appBundleID)
                                }
                            } label: {
                                Label("权限档案", systemImage: "square.grid.3x3.topleft.filled")
                                    .font(.system(size: 12, weight: .medium))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glass)
                        }

                        if event.appPath != nil {
                            Button {
                                SystemIntegrationService.shared.revealAppInFinder(path: event.appPath)
                            } label: {
                                Label("在访达中定位应用包", systemImage: "folder.fill")
                                    .font(.system(size: 12, weight: .medium))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glass)
                        }
                    }
                }
            }
        }
    }

    private func drawerMetricTile(title: String, value: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.system(size: 12, weight: .bold))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func drawerDetailLine(_ title: String, _ value: String, monospaced: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(monospaced ? .system(size: 11, design: .monospaced) : .system(size: 11.5))
                .textSelection(.enabled)
        }
    }
}

// MARK: - Visual Timeline Row with Left Track Rail & Liquid Droplet Hover Actions

private struct TimelineTrackEventRow: View {
    let event: PermissionEvent
    let isFirst: Bool
    let isLast: Bool
    let isSelected: Bool
    let isMuted: Bool
    let onSelect: () -> Void
    let onToggleMute: () -> Void
    let onOpenSettings: () -> Void
    let onRevealFinder: () -> Void
    let onFocusApp: () -> Void

    @State private var isHovered = false

    private var durationRatio: CGFloat? {
        guard event.kind == .sensorSession else { return nil }
        let secs: Double
        if let d = event.durationSeconds {
            secs = d
        } else if let end = event.endTimestamp {
            secs = max(0, end.timeIntervalSince(event.timestamp))
        } else if event.outcome == .active {
            secs = max(5, Date().timeIntervalSince(event.timestamp))
        } else {
            return nil
        }
        let clamped = min(1.0, max(0.12, log10(max(1.5, secs)) / log10(1800.0)))
        return CGFloat(clamped)
    }

    var body: some View {
        HStack(spacing: 12) {
            // Left Time + Vertical Timeline Track Column
            HStack(spacing: 10) {
                Text(TimeFormatters.shortTime.string(from: event.timestamp))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .frame(width: 56, alignment: .trailing)

                ZStack {
                    VStack(spacing: 0) {
                        Rectangle()
                            .fill(isFirst ? Color.clear : Color.secondary.opacity(0.24))
                            .frame(width: 2)
                        Rectangle()
                            .fill(isLast ? Color.clear : Color.secondary.opacity(0.24))
                            .frame(width: 2)
                    }

                    if event.outcome == .active {
                        LivePulseDot(color: event.category.tintColor, size: 8)
                    } else {
                        ZStack {
                            Circle()
                                .fill(event.category.tintColor.opacity(0.24))
                                .frame(width: 16, height: 16)
                            Circle()
                                .fill(event.category.tintColor)
                                .frame(width: 8, height: 8)
                        }
                    }
                }
                .frame(width: 18)
            }

            // Right Pure `.glassEffect` Interactive Card
            Button(action: onSelect) {
                GlassBentoCard(
                    cornerRadius: 16,
                    padding: 12,
                    prominence: isSelected ? .regular : .clear,
                    tint: (isSelected || isHovered) ? event.category.tintColor : nil,
                    interactive: true,
                    isSelected: isSelected
                ) {
                    HStack(spacing: 12) {
                        AppIconView(bundleID: event.appBundleID, path: event.appPath, size: 34)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 7) {
                                Text(event.appName)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .lineLimit(1)

                                if event.isSystemProcess {
                                    Text("系统")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .glassEffect(.clear, in: Capsule())
                                        .foregroundStyle(.secondary)
                                }

                                if isMuted {
                                    Image(systemName: "bell.slash.fill")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .help("该应用处于通知白名单")
                                }

                                CategoryPill(category: event.category, compact: true)
                                OutcomeBadge(outcome: event.outcome)

                                if event.rawEventCount > 1 {
                                    Text("×\(event.rawEventCount)")
                                        .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                                        .padding(.horizontal, 6.5)
                                        .padding(.vertical, 1.5)
                                        .glassEffect(.clear.tint(Color.accentColor.opacity(0.24)), in: Capsule())
                                        .foregroundStyle(Color.accentColor)
                                }

                                Spacer(minLength: 4)

                                GlassEffectContainer(spacing: 7) {
                                    if isHovered || isSelected {
                                        HStack(spacing: 5) {
                                            GlassIconActionButton(
                                                symbol: isMuted ? "bell.fill" : "bell.slash",
                                                helpText: isMuted ? "移出通知白名单" : "静默该应用桌面通知",
                                                action: onToggleMute
                                            )
                                            GlassIconActionButton(
                                                symbol: "square.grid.3x3.topleft.filled",
                                                helpText: "查看该应用权限矩阵档案",
                                                action: onFocusApp
                                            )
                                            GlassIconActionButton(
                                                symbol: "gearshape.fill",
                                                helpText: "打开系统隐私设置",
                                                tint: event.category.tintColor,
                                                action: onOpenSettings
                                            )
                                            if event.appPath != nil {
                                                GlassIconActionButton(
                                                    symbol: "folder",
                                                    helpText: "在访达中定位应用",
                                                    action: onRevealFinder
                                                )
                                            }
                                        }
                                    } else {
                                        Text(TimeFormatters.relativeOrShort(event.timestamp))
                                            .font(.system(size: 11).monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }

                            HStack(spacing: 10) {
                                Text(event.kind.displayName)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)

                                if let dur = event.formattedDuration, let ratio = durationRatio {
                                    HStack(spacing: 6) {
                                        Image(systemName: "clock")
                                            .font(.system(size: 10))
                                            .foregroundStyle(event.category.tintColor)

                                        ZStack(alignment: .leading) {
                                            Capsule()
                                                .fill(Color.secondary.opacity(0.16))
                                                .frame(width: 74, height: 5)
                                            Capsule()
                                                .fill(event.category.tintColor.gradient)
                                                .frame(width: 74 * ratio, height: 5)
                                        }

                                        Text(dur)
                                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                                            .foregroundStyle(.primary.opacity(0.84))
                                    }
                                }

                                if !event.details.isEmpty {
                                    Text("· \(event.details)")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(.bouncy(duration: 0.26, extraBounce: 0.06)) {
                    isHovered = hovering
                }
            }
        }
    }
}
