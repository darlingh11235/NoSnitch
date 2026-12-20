import NoSnitchCore
import SwiftUI

private struct TimelineDaySection: Identifiable {
    let id: Date
    let title: String
    let events: [PermissionEvent]
}

struct TimelineAuditView: View {
    @Bindable var appState: AppState

    private let quickCategories: [PermissionCategory] = [
        .camera, .microphone, .screenRecording, .location,
        .fullDiskAccess, .accessibility, .inputMonitoring,
        .filesAndFolders, .photos, .contacts, .automation,
    ]

    private var isInspectorPresented: Binding<Bool> {
        Binding(
            get: { appState.selectedEvent != nil },
            set: { if !$0 { appState.selectedEvent = nil } }
        )
    }

    var body: some View {
        ScrollView {
            if appState.timelineEvents.isEmpty {
                emptyTimelineView
                    .padding(.top, 90)
            } else {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if let bundleFilter = appState.selectedBundleFilter {
                        HStack(spacing: 8) {
                            AppIconView(bundleID: bundleFilter, path: nil, size: 18)
                            Text("正在筛选应用：\(bundleFilter)")
                                .font(.system(size: 12, weight: .semibold))
                            Button("清除") {
                                appState.clearBundleFilter()
                            }
                            .controlSize(.mini)
                            Spacer()
                            Button("在权限矩阵中查看") {
                                appState.openAppInMatrix(bundleID: bundleFilter)
                            }
                            .buttonStyle(.link)
                            .font(.system(size: 11.5, weight: .medium))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    ForEach(groupedDaySections) { section in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(section.title)
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(.secondary)
                                Text("\(section.events.count) 条")
                                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 1.5)
                                    .background(Color.secondary.opacity(0.12), in: Capsule())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.leading, 68)

                            VStack(spacing: 5) {
                                ForEach(Array(section.events.enumerated()), id: \.element.id) { idx, event in
                                    TimelineTrackEventRow(
                                        event: event,
                                        isFirst: idx == 0,
                                        isLast: idx == section.events.count - 1,
                                        isSelected: appState.selectedEvent?.id == event.id,
                                        isMuted: appState.settings.mutedBundleIDs.contains(event.appBundleID),
                                        onSelect: {
                                            if appState.selectedEvent?.id == event.id {
                                                appState.selectedEvent = nil
                                            } else {
                                                appState.selectedEvent = event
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
                                            appState.openAppInMatrix(bundleID: event.appBundleID)
                                        }
                                    )
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .safeAreaBar(edge: .top) {
            VStack(spacing: 8) {
                floatingCategoryFilterBar
                if !appState.visibleActiveSessions.isEmpty {
                    liveActiveSensorStrip
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 6)
            .padding(.bottom, 4)
        }
        .navigationTitle("实时时间线")
        .navigationSubtitle("当前展示 \(appState.timelineEvents.count) 条权限审计事件")
        .searchable(
            text: $appState.searchText,
            placement: .toolbar,
            prompt: "搜索应用名、Bundle ID、底层服务或摘要"
        )
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("时间范围", selection: $appState.selectedRange) {
                    ForEach(TimelineRange.allCases) { range in
                        Text(range.rawValue).tag(range)
                    }
                }
                .frame(width: 116)

                Toggle(isOn: $appState.showSystemProcesses) {
                    Label("系统进程", systemImage: "cpu")
                }
                .help("显示或隐藏 macOS 系统内置守护进程")

                Toggle(isOn: $appState.showRawEvents) {
                    Label("原始明细", systemImage: "waveform")
                }
                .help("展开被聚合的底层高频 TCC 校验明细")

                Menu {
                    Button("导出 CSV 审计报告") {
                        appState.exportAuditReport(format: .csv)
                    }
                    Button("导出 JSON 审计报告") {
                        appState.exportAuditReport(format: .json)
                    }
                } label: {
                    Label("导出", systemImage: "square.and.arrow.up")
                }
            }
        }
        .inspector(isPresented: isInspectorPresented) {
            if let selected = appState.selectedEvent {
                eventInspectorContent(selected)
                    .inspectorColumnWidth(min: 295, ideal: 320, max: 365)
            }
        }
    }

    // MARK: - 1. Single Untinted Floating Liquid Glass Category Strip (Zero Nested Glass!)

    private var floatingCategoryFilterBar: some View {
        FloatingLiquidBar(cornerRadius: 999, hPadding: 10, vPadding: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    filterChipButton(
                        title: "全部权限",
                        symbol: "line.3.horizontal.decrease.circle",
                        tint: .accentColor,
                        isSelected: appState.selectedCategory == nil
                    ) {
                        appState.selectedCategory = nil
                    }

                    ForEach(quickCategories) { cat in
                        filterChipButton(
                            title: cat.shortMatrixTitle,
                            symbol: cat.sfSymbol,
                            tint: cat.tintColor,
                            isSelected: appState.selectedCategory == cat
                        ) {
                            appState.selectedCategory = (appState.selectedCategory == cat) ? nil : cat
                        }
                    }
                }
            }
        }
    }

    private func filterChipButton(
        title: String,
        symbol: String,
        tint: Color,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4.5)
            .foregroundStyle(isSelected ? .white : .primary.opacity(0.82))
            .background(
                isSelected ? AnyShapeStyle(tint) : AnyShapeStyle(Color.clear),
                in: Capsule()
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 2. Floating Live Sensor Banner

    private var liveActiveSensorStrip: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(appState.visibleActiveSessions) { session in
                        FloatingLiquidBar(cornerRadius: 14, hPadding: 12, vPadding: 8) {
                            HStack(spacing: 10) {
                                LivePulseDot(color: session.category.tintColor, size: 6.5)
                                AppIconView(bundleID: session.appBundleID, path: session.appPath, size: 26)
                                VStack(alignment: .leading, spacing: 1.5) {
                                    HStack(spacing: 6) {
                                        Text(session.appName)
                                            .font(.system(size: 12.5, weight: .semibold))
                                        CategoryPill(category: session.category, compact: true)
                                    }
                                    Text("持续 \(TimeFormatters.liveElapsed(since: session.startedAt, now: context.date))")
                                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(session.category.tintColor)
                                }
                                Button("隐私设置") {
                                    SystemIntegrationService.shared.openSystemSettings(for: session.category)
                                }
                                .controlSize(.mini)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 3. Grouping & Empty State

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
        VStack(spacing: 12) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 32))
                .foregroundStyle(.tertiary)
            Text("当前筛选条件下暂无权限活动")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.secondary)
            Text("当应用调用摄像头、麦克风、录屏、定位或触发 TCC 授权变更时，事件将按时间轴自动展示。")
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            if appState.selectedCategory != nil || !appState.searchText.isEmpty || appState.selectedBundleFilter != nil {
                Button("重置筛选条件") {
                    appState.selectedCategory = nil
                    appState.searchText = ""
                    appState.selectedBundleFilter = nil
                }
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 4. Native Right-Side Event Inspector

    private func eventInspectorContent(_ event: PermissionEvent) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                HStack(spacing: 11) {
                    AppIconView(bundleID: event.appBundleID, path: event.appPath, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.appName)
                            .font(.system(size: 15, weight: .bold))
                        Text(event.appBundleID)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }

                HStack(spacing: 6) {
                    CategoryPill(category: event.category)
                    OutcomeBadge(outcome: event.outcome)
                    if event.isSystemProcess {
                        Text("系统进程")
                            .font(.system(size: 10.5))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                            .foregroundStyle(.secondary)
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    inspectorTile(title: "事件类型", value: event.kind.displayName)
                    inspectorTile(title: "采集来源", value: event.source.displayName)
                    inspectorTile(title: "持续时长", value: event.formattedDuration ?? "瞬时事件")
                    inspectorTile(
                        title: "进程 / 聚合",
                        value: event.pid != nil ? "PID \(event.pid!)" : "×\(event.rawEventCount) 次"
                    )
                }

                Divider()

                VStack(alignment: .leading, spacing: 9) {
                    inspectorLine("开始时间", TimeFormatters.fullDateTime.string(from: event.timestamp))
                    if let end = event.endTimestamp {
                        inspectorLine("结束时间", TimeFormatters.fullDateTime.string(from: end))
                    }
                    inspectorLine("原始服务名", event.rawService, monospaced: true)
                    if let path = event.appPath {
                        inspectorLine("可执行路径", path, monospaced: true)
                    }
                }

                if !event.details.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("原始审计摘要")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.secondary)
                        Text(event.details)
                            .font(.system(size: 11, design: .monospaced))
                            .padding(9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .textSelection(.enabled)
                    }
                }

                Divider()

                VStack(spacing: 8) {
                    Button {
                        SystemIntegrationService.shared.openSystemSettings(for: event.category)
                    } label: {
                        Label("打开「\(event.category.displayName)」隐私设置", systemImage: "gearshape.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    HStack(spacing: 8) {
                        let isMuted = appState.settings.mutedBundleIDs.contains(event.appBundleID)
                        Button {
                            appState.toggleMute(bundleID: event.appBundleID)
                        } label: {
                            Label(isMuted ? "恢复通知" : "静默通知", systemImage: isMuted ? "bell.fill" : "bell.slash")
                                .frame(maxWidth: .infinity)
                        }

                        Button {
                            appState.openAppInMatrix(bundleID: event.appBundleID)
                        } label: {
                            Label("权限矩阵", systemImage: "square.grid.3x3.topleft.filled")
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .controlSize(.small)

                    if event.appPath != nil {
                        Button {
                            SystemIntegrationService.shared.revealAppInFinder(path: event.appPath)
                        } label: {
                            Label("在访达中显示应用", systemImage: "folder")
                                .frame(maxWidth: .infinity)
                        }
                        .controlSize(.small)
                    }
                }
            }
            .padding(16)
        }
    }

    private func inspectorTile(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12, weight: .bold))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func inspectorLine(_ title: String, _ value: String, monospaced: Bool = false) -> some View {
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

// MARK: - Visual Timeline Row with Left Track Rail & Hover Quick Actions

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
            HStack(spacing: 10) {
                Text(TimeFormatters.shortTime.string(from: event.timestamp))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .frame(width: 54, alignment: .trailing)

                ZStack {
                    VStack(spacing: 0) {
                        Rectangle()
                            .fill(isFirst ? Color.clear : Color.secondary.opacity(0.20))
                            .frame(width: 1.5)
                        Rectangle()
                            .fill(isLast ? Color.clear : Color.secondary.opacity(0.20))
                            .frame(width: 1.5)
                    }

                    if event.outcome == .active {
                        LivePulseDot(color: event.category.tintColor, size: 7)
                    } else {
                        Circle()
                            .fill(event.category.tintColor)
                            .frame(width: 7.5, height: 7.5)
                            .overlay(
                                Circle()
                                    .stroke(event.category.tintColor.opacity(0.25), lineWidth: 3)
                            )
                    }
                }
                .frame(width: 14)
            }

            Button(action: onSelect) {
                SurfaceCard(
                    cornerRadius: 12,
                    padding: 11,
                    accentBorder: event.category.tintColor,
                    isSelected: isSelected,
                    isHovered: isHovered
                ) {
                    HStack(spacing: 11) {
                        AppIconView(bundleID: event.appBundleID, path: event.appPath, size: 32)

                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text(event.appName)
                                    .font(.system(size: 13, weight: .semibold))
                                    .lineLimit(1)

                                if event.isSystemProcess {
                                    Text("系统")
                                        .font(.system(size: 9.5, weight: .medium))
                                        .padding(.horizontal, 5.5)
                                        .padding(.vertical, 1)
                                        .background(Color.secondary.opacity(0.14), in: Capsule())
                                        .foregroundStyle(.secondary)
                                }

                                if isMuted {
                                    Image(systemName: "bell.slash.fill")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.secondary)
                                }

                                CategoryPill(category: event.category, compact: true)
                                OutcomeBadge(outcome: event.outcome)

                                if event.rawEventCount > 1 {
                                    Text("×\(event.rawEventCount)")
                                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                                        .foregroundStyle(Color.accentColor)
                                }

                                Spacer(minLength: 4)

                                if isHovered || isSelected {
                                    HStack(spacing: 5) {
                                        CompactActionIconButton(
                                            symbol: isMuted ? "bell.fill" : "bell.slash",
                                            helpText: isMuted ? "恢复通知" : "静默该应用",
                                            action: onToggleMute
                                        )
                                        CompactActionIconButton(
                                            symbol: "square.grid.3x3.topleft.filled",
                                            helpText: "查看权限档案",
                                            action: onFocusApp
                                        )
                                        CompactActionIconButton(
                                            symbol: "gearshape",
                                            helpText: "系统隐私设置",
                                            tint: event.category.tintColor,
                                            action: onOpenSettings
                                        )
                                        if event.appPath != nil {
                                            CompactActionIconButton(
                                                symbol: "folder",
                                                helpText: "访达定位",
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

                            HStack(spacing: 8) {
                                Text(event.kind.displayName)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)

                                if let dur = event.formattedDuration, let ratio = durationRatio {
                                    HStack(spacing: 5) {
                                        ZStack(alignment: .leading) {
                                            Capsule()
                                                .fill(Color.secondary.opacity(0.14))
                                                .frame(width: 68, height: 4.5)
                                            Capsule()
                                                .fill(event.category.tintColor.gradient)
                                                .frame(width: 68 * ratio, height: 4.5)
                                        }
                                        Text(dur)
                                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                if !event.details.isEmpty {
                                    Text("· \(event.details)")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
        }
    }
}
