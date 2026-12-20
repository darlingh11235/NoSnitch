import NoSnitchCore
import SwiftUI

private struct TimelineDaySection: Identifiable {
    let id: Date
    let title: String
    let events: [PermissionEvent]
}

struct TimelineAuditView: View {
    @Bindable var appState: AppState
    @Namespace private var categoryLensNS

    private let quickCategories: [PermissionCategory] = [
        .camera, .microphone, .screenRecording, .location,
        .fullDiskAccess, .accessibility, .inputMonitoring,
        .filesAndFolders, .photos, .contacts, .automation,
    ]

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
                            Text("正在聚焦应用：\(bundleFilter)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.nsCyan)
                            Button("取消聚焦") {
                                withAnimation(.bouncy(duration: 0.32)) {
                                    appState.clearBundleFilter()
                                }
                            }
                            .controlSize(.mini)
                            .buttonStyle(.glass)
                            Spacer()
                            Button("查看权限档案") {
                                withAnimation(.bouncy(duration: 0.34)) {
                                    appState.openAppInMatrix(bundleID: bundleFilter)
                                }
                            }
                            .controlSize(.mini)
                            .buttonStyle(.glass)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .glassEffect(.clear, in: Capsule())
                    }

                    ForEach(groupedDaySections) { section in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: "calendar.badge.clock")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color.nsCyan)
                                Text(section.title)
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(.white.opacity(0.9))
                                Text("\(section.events.count) 条")
                                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .glassEffect(.regular, in: Capsule())
                            .padding(.leading, 6)

                            VStack(spacing: 5) {
                                ForEach(Array(section.events.enumerated()), id: \.element.id) { idx, event in
                                    TimelineTrackEventRow(
                                        event: event,
                                        isFirst: idx == 0,
                                        isLast: idx == section.events.count - 1,
                                        isSelected: appState.selectedEvent?.id == event.id,
                                        isMuted: appState.settings.mutedBundleIDs.contains(event.appBundleID),
                                        onSelect: {
                                            withAnimation(.bouncy(duration: 0.34, extraBounce: 0.06)) {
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
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
        }
        .scrollContentBackground(.hidden)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .safeAreaBar(edge: .top) {
            VStack(spacing: 8) {
                floatingTopFilterPods
                if !appState.visibleActiveSessions.isEmpty {
                    liveActiveSensorStrip
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 36)
            .padding(.bottom, 6)
        }
        .safeAreaBar(edge: .trailing) {
            GlassEffectContainer(spacing: 12) {
                if let selected = appState.selectedEvent {
                    eventInspectorGlassDrawer(selected)
                        .frame(width: 340)
                        .padding(.top, 36)
                        .padding(.bottom, 14)
                        .padding(.trailing, 16)
                        .glassEffectTransition(.materialize)
                }
            }
        }
        .animation(.bouncy(duration: 0.36, extraBounce: 0.06), value: appState.selectedEvent?.id)
    }

    // MARK: - 1. Floating Liquid Glass Refraction Filter Pods

    private var floatingTopFilterPods: some View {
        VStack(spacing: 8) {
            GlassEffectContainer(spacing: 9) {
                HStack(spacing: 9) {
                    // Floating Search Capsule
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.6))

                        TextField("搜索应用名、Bundle ID、底层服务或摘要…", text: $appState.searchText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5))

                        if !appState.searchText.isEmpty {
                            Button {
                                appState.searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                            .buttonStyle(.plain)
                        }

                        Text("\(appState.timelineEvents.count) 条")
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7.5)
                    .glassEffect(.regular.interactive(), in: Capsule())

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
                            Image(systemName: "clock")
                                .font(.system(size: 11, weight: .semibold))
                            Text(appState.selectedRange.rawValue)
                                .font(.system(size: 11.5, weight: .medium))
                        }
                    }
                    .buttonStyle(.glass)

                    GlassCapsuleToggle(
                        title: "系统进程",
                        symbol: "cpu",
                        isOn: $appState.showSystemProcesses,
                        tint: .nsCyan
                    )

                    GlassCapsuleToggle(
                        title: "原始明细",
                        symbol: "waveform",
                        isOn: $appState.showRawEvents,
                        tint: .nsViolet,
                        helpText: "展开被聚合的底层高频 TCC 校验明细"
                    )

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

            // Single Floating Liquid Glass Category Capsule Strip with Sliding Specular Lens
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    categoryLensButton(
                        title: "全部权限",
                        symbol: "sparkles",
                        tint: .nsCyan,
                        isSelected: appState.selectedCategory == nil
                    ) {
                        withAnimation(.bouncy(duration: 0.34, extraBounce: 0.08)) {
                            appState.selectedCategory = nil
                        }
                    }

                    ForEach(quickCategories) { cat in
                        categoryLensButton(
                            title: cat.shortMatrixTitle,
                            symbol: cat.sfSymbol,
                            tint: cat.tintColor,
                            isSelected: appState.selectedCategory == cat
                        ) {
                            withAnimation(.bouncy(duration: 0.34, extraBounce: 0.08)) {
                                appState.selectedCategory = (appState.selectedCategory == cat) ? nil : cat
                            }
                        }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
            .glassEffect(.regular, in: Capsule())
        }
    }

    private func categoryLensButton(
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
                    .font(.system(size: 11.5, weight: isSelected ? .bold : .medium))
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(isSelected ? tint : .white.opacity(0.72))
            .background {
                if isSelected {
                    Capsule()
                        .fill(tint.opacity(0.20))
                        .overlay(Capsule().strokeBorder(tint.opacity(0.48), lineWidth: 0.85))
                        .matchedGeometryEffect(id: "timelineCategoryLens", in: categoryLensNS)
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
                HStack(spacing: 10) {
                    ForEach(appState.visibleActiveSessions) { session in
                        HStack(spacing: 10) {
                            LivePulseDot(color: session.category.tintColor, size: 7)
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
                            .buttonStyle(.glass)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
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
        VStack(spacing: 14) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Color.nsCyan)
                .frame(width: 68, height: 68)
                .glassEffect(.regular, in: Circle())
            Text("当前筛选条件下暂无权限活动")
                .font(.system(size: 16, weight: .bold))
            Text("当应用调用摄像头、麦克风、录屏、定位或触发 TCC 授权变更时，事件将按时间轴自动展示。")
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.58))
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
                .buttonStyle(.glass)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 4. Floating Right-Side Liquid Glass Event Inspector Drawer

    private func eventInspectorGlassDrawer(_ event: PermissionEvent) -> some View {
        LiquidCard(cornerRadius: 22, padding: 18, density: .regular) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 15) {
                    HStack(alignment: .top, spacing: 11) {
                        AppIconView(bundleID: event.appBundleID, path: event.appPath, size: 42)
                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(event.appName)
                                .font(.system(size: 15.5, weight: .bold))
                                .foregroundStyle(.white)
                            Text(event.appBundleID)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.58))
                                .textSelection(.enabled)
                        }
                        Spacer(minLength: 4)
                        Button {
                            withAnimation(.bouncy(duration: 0.32)) {
                                appState.selectedEvent = nil
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .frame(width: 22, height: 22)
                        }
                        .buttonStyle(.glass)
                    }

                    HStack(spacing: 6) {
                        CategoryPill(category: event.category)
                        OutcomeBadge(outcome: event.outcome)
                    }

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        inspectorTile(title: "事件类型", value: event.kind.displayName)
                        inspectorTile(title: "采集引擎", value: event.source.displayName)
                        inspectorTile(title: "持续时长", value: event.formattedDuration ?? "瞬时事件")
                        inspectorTile(
                            title: "进程 / 聚合",
                            value: event.pid != nil ? "PID \(event.pid!)" : "×\(event.rawEventCount) 次"
                        )
                    }

                    VStack(alignment: .leading, spacing: 9) {
                        inspectorLine("开始时间", TimeFormatters.fullDateTime.string(from: event.timestamp))
                        if let end = event.endTimestamp {
                            inspectorLine("结束时间", TimeFormatters.fullDateTime.string(from: end))
                        }
                        inspectorLine("底层服务", event.rawService, monospaced: true)
                        if let path = event.appPath {
                            inspectorLine("可执行路径", path, monospaced: true)
                        }
                    }
                    .padding(11)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    if !event.details.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("原始审计载荷摘要")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white.opacity(0.6))
                            Text(event.details)
                                .font(.system(size: 11, design: .monospaced))
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .textSelection(.enabled)
                        }
                    }

                    VStack(spacing: 8) {
                        Button {
                            SystemIntegrationService.shared.openSystemSettings(for: event.category)
                        } label: {
                            Label("打开「\(event.category.displayName)」隐私设置", systemImage: "gearshape.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)

                        HStack(spacing: 8) {
                            let isMuted = appState.settings.mutedBundleIDs.contains(event.appBundleID)
                            Button {
                                appState.toggleMute(bundleID: event.appBundleID)
                            } label: {
                                Label(isMuted ? "恢复通知" : "静默通知", systemImage: isMuted ? "bell.fill" : "bell.slash.fill")
                                    .font(.system(size: 11.5))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glass)

                            Button {
                                withAnimation(.bouncy(duration: 0.34)) {
                                    appState.openAppInMatrix(bundleID: event.appBundleID)
                                }
                            } label: {
                                Label("权限矩阵", systemImage: "square.grid.3x3.topleft.filled")
                                    .font(.system(size: 11.5))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glass)
                        }

                        if event.appPath != nil {
                            Button {
                                SystemIntegrationService.shared.revealAppInFinder(path: event.appPath)
                            } label: {
                                Label("在访达中定位应用包", systemImage: "folder.fill")
                                    .font(.system(size: 11.5))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glass)
                        }
                    }
                }
            }
        }
    }

    private func inspectorTile(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
            Text(value)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func inspectorLine(_ title: String, _ value: String, monospaced: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
            Text(value)
                .font(monospaced ? .system(size: 11, design: .monospaced) : .system(size: 11.5))
                .foregroundStyle(.white.opacity(0.88))
                .textSelection(.enabled)
        }
    }
}

// MARK: - Crystal `.glassEffect(.clear)` Timeline Event Row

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
                    .foregroundStyle(isSelected ? .white : .white.opacity(0.55))
                    .frame(width: 56, alignment: .trailing)

                ZStack {
                    VStack(spacing: 0) {
                        Rectangle()
                            .fill(isFirst ? Color.clear : Color.white.opacity(0.14))
                            .frame(width: 1.5)
                        Rectangle()
                            .fill(isLast ? Color.clear : Color.white.opacity(0.14))
                            .frame(width: 1.5)
                    }

                    if event.outcome == .active {
                        LivePulseDot(color: event.category.tintColor, size: 7.5)
                    } else {
                        Circle()
                            .fill(event.category.tintColor)
                            .frame(width: 8, height: 8)
                            .shadow(color: event.category.tintColor.opacity(0.65), radius: 4)
                    }
                }
                .frame(width: 16)
            }

            Button(action: onSelect) {
                LiquidCard(
                    cornerRadius: 15,
                    padding: 12,
                    density: isSelected ? .regular : .clear,
                    subtleTint: isSelected ? event.category.tintColor : nil,
                    interactive: true,
                    isSelected: isSelected
                ) {
                    HStack(spacing: 12) {
                        AppIconView(bundleID: event.appBundleID, path: event.appPath, size: 32)

                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text(event.appName)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)

                                if event.isSystemProcess {
                                    Text("系统")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(Color.white.opacity(0.12), in: Capsule())
                                        .foregroundStyle(.white.opacity(0.68))
                                }

                                if isMuted {
                                    Image(systemName: "bell.slash.fill")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.white.opacity(0.55))
                                }

                                CategoryPill(category: event.category, compact: true)
                                OutcomeBadge(outcome: event.outcome)

                                if event.rawEventCount > 1 {
                                    Text("×\(event.rawEventCount)")
                                        .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(Color.nsCyan.opacity(0.18), in: Capsule())
                                        .foregroundStyle(Color.nsCyan)
                                }

                                Spacer(minLength: 4)

                                GlassEffectContainer(spacing: 6) {
                                    if isHovered || isSelected {
                                        HStack(spacing: 5) {
                                            GlassDropletIconButton(
                                                symbol: isMuted ? "bell.fill" : "bell.slash",
                                                helpText: isMuted ? "恢复通知" : "静默该应用",
                                                action: onToggleMute
                                            )
                                            GlassDropletIconButton(
                                                symbol: "square.grid.3x3.topleft.filled",
                                                helpText: "查看权限档案",
                                                action: onFocusApp
                                            )
                                            GlassDropletIconButton(
                                                symbol: "gearshape.fill",
                                                helpText: "系统隐私设置",
                                                tint: event.category.tintColor,
                                                action: onOpenSettings
                                            )
                                            if event.appPath != nil {
                                                GlassDropletIconButton(
                                                    symbol: "folder",
                                                    helpText: "访达定位",
                                                    action: onRevealFinder
                                                )
                                            }
                                        }
                                    } else {
                                        Text(TimeFormatters.relativeOrShort(event.timestamp))
                                            .font(.system(size: 11).monospacedDigit())
                                            .foregroundStyle(.white.opacity(0.55))
                                    }
                                }
                            }

                            HStack(spacing: 8) {
                                Text(event.kind.displayName)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.58))

                                if let dur = event.formattedDuration, let ratio = durationRatio {
                                    HStack(spacing: 5) {
                                        ZStack(alignment: .leading) {
                                            Capsule()
                                                .fill(Color.white.opacity(0.10))
                                                .frame(width: 72, height: 5)
                                            Capsule()
                                                .fill(event.category.tintColor.gradient)
                                                .frame(width: 72 * ratio, height: 5)
                                        }
                                        Text(dur)
                                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                                            .foregroundStyle(.white.opacity(0.8))
                                    }
                                }

                                if !event.details.isEmpty {
                                    Text("· \(event.details)")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.white.opacity(0.48))
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(.bouncy(duration: 0.24)) {
                    isHovered = hovering
                }
            }
        }
    }
}
