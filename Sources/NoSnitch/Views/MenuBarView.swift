import AppKit
import NoSnitchCore
import SwiftUI

struct MenuBarView: View {
    @Bindable var appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ZStack {
            AmbientGlassBackdrop(hasActiveSensors: !appState.visibleActiveSessions.isEmpty)

            VStack(alignment: .leading, spacing: 10) {
                headerPod

                if !appState.visibleActiveSessions.isEmpty {
                    activeRadarSection
                }

                if !appState.hasFullDiskAccess {
                    fdaQuickBanner
                }

                miniSparklineCard

                recentDynamicsCard

                footerDock
            }
            .padding(12)
        }
        .frame(width: 388)
        .onAppear {
            appState.startIfNeeded()
        }
    }

    // MARK: - 1. Control-Center Header

    private var headerPod: some View {
        HStack(spacing: 10) {
            BrandShieldMark(
                isAlerting: !appState.visibleActiveSessions.isEmpty,
                size: 34
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("No Snitch")
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    if !appState.visibleActiveSessions.isEmpty {
                        LivePulseDot(color: .nsAmber, size: 6)
                    }
                }
                Text(statusSubtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(appState.visibleActiveSessions.isEmpty ? Color.secondary : Color.nsAmber)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            HStack(spacing: 5) {
                EngineTelemetryChip(
                    active: appState.hasFullDiskAccess,
                    label: "FDA",
                    activeColor: .nsEmerald
                )
                EngineTelemetryChip(
                    active: appState.helperConnected,
                    label: appState.helperConnected ? "Root" : "用户态",
                    activeColor: .nsCyan
                )
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }

    private var statusSubtitle: String {
        let count = appState.visibleActiveSessions.count
        if count > 0 {
            return "当前有 \(count) 项敏感传感器正在运行"
        }
        return "静默守护中 · \(appState.cpuBrand) 能效核"
    }

    // MARK: - 2. Breathing Live Sensor Radar Section

    private var activeRadarSection: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            GlassBentoCard(cornerRadius: 14, padding: 11, tint: .nsAmber, useNativeLiquidGlass: true) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        LivePulseDot(color: .nsAmber, size: 6.5)
                        Text("正在实时占用敏感硬件")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(Color.nsAmber)
                        Spacer()
                    }

                    ForEach(appState.visibleActiveSessions) { session in
                        let isMuted = appState.settings.mutedBundleIDs.contains(session.appBundleID)
                        HStack(spacing: 9) {
                            AppIconView(bundleID: session.appBundleID, path: session.appPath, size: 28)

                            VStack(alignment: .leading, spacing: 2.5) {
                                Text(session.appName)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    CategoryPill(category: session.category, compact: true)
                                    Text(TimeFormatters.liveElapsed(since: session.startedAt, now: context.date))
                                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(session.category.tintColor)
                                }
                            }

                            Spacer(minLength: 4)

                            HStack(spacing: 5) {
                                GlassIconActionButton(
                                    symbol: isMuted ? "bell.fill" : "bell.slash",
                                    helpText: isMuted ? "恢复通知" : "静默该应用桌面通知"
                                ) {
                                    appState.toggleMute(bundleID: session.appBundleID)
                                }

                                GlassIconActionButton(
                                    symbol: "gearshape.fill",
                                    helpText: "打开系统隐私设置",
                                    tint: session.category.tintColor
                                ) {
                                    SystemIntegrationService.shared.openSystemSettings(for: session.category)
                                }
                            }
                        }
                        .padding(8)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
        }
    }

    // MARK: - 3. FDA Onboarding Mini Strip

    private var fdaQuickBanner: some View {
        GlassBentoCard(cornerRadius: 13, padding: 10, tint: .nsAmber) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.shield.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.nsAmber)

                Text("尚未授予「完全磁盘访问」，无法盘点完整 TCC 授权矩阵")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 4)

                Button("去授权") {
                    SystemIntegrationService.shared.openFullDiskAccessSettings()
                }
                .controlSize(.mini)
                .liquidGlassButton(prominent: true)
            }
        }
    }

    // MARK: - 4. 24-Hour Mini Activity Sparkline Pod

    private var miniSparklineCard: some View {
        let buckets = appState.hourlySparkBuckets24h
        let maxVal = max(1, buckets.map(\.totalCount).max() ?? 1)
        let total24h = buckets.reduce(0) { $0 + $1.totalCount }

        return Button {
            appState.dashboardRange = .last24Hours
            openMainWindow(tab: .overview)
        } label: {
            GlassBentoCard(cornerRadius: 14, padding: 11) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("24h 隐私活动节律", systemImage: "chart.bar.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(total24h) 次记录 · \(appState.highRiskGrantedAppsCount) 个高敏应用")
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    HStack(alignment: .bottom, spacing: 3.5) {
                        ForEach(buckets) { bucket in
                            let ratio = bucket.totalCount == 0
                                ? 0.12
                                : max(0.22, CGFloat(bucket.totalCount) / CGFloat(maxVal))
                            let hasHigh = bucket.highSensitivityCount > 0

                            Capsule()
                                .fill(
                                    bucket.totalCount == 0
                                        ? AnyShapeStyle(Color.secondary.opacity(0.16))
                                        : (hasHigh
                                            ? AnyShapeStyle(Color.nsAmber.gradient)
                                            : AnyShapeStyle(Color.nsCyan.gradient))
                                )
                                .frame(maxWidth: .infinity)
                                .frame(height: 28 * ratio)
                        }
                    }
                    .frame(height: 28, alignment: .bottom)

                    HStack {
                        Text("24 小时前")
                        Spacer()
                        Text("12 小时前")
                        Spacer()
                        Text("现在")
                    }
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - 5. Hover-Interactive Recent Dynamics Feed

    private var recentDynamicsCard: some View {
        GlassBentoCard(cornerRadius: 15, padding: 10) {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("最近权限动态")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        appState.showSystemProcesses.toggle()
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: appState.showSystemProcesses ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 9.5))
                            Text("含系统进程")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundStyle(appState.showSystemProcesses ? Color.nsCyan : .secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 4)

                if appState.recentMenuEvents.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(Color.nsEmerald.opacity(0.8))
                        Text("一切静默 · 暂无敏感调用记录")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                } else {
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 3) {
                            ForEach(appState.recentMenuEvents.prefix(8)) { event in
                                MenuBarEventRow(
                                    event: event,
                                    isMuted: appState.settings.mutedBundleIDs.contains(event.appBundleID),
                                    onOpenDetail: {
                                        appState.selectedEvent = event
                                        openMainWindow(tab: .timeline)
                                    },
                                    onToggleMute: {
                                        appState.toggleMute(bundleID: event.appBundleID)
                                    },
                                    onOpenSettings: {
                                        SystemIntegrationService.shared.openSystemSettings(for: event.category)
                                    }
                                )
                            }
                        }
                    }
                    .frame(maxHeight: 236)
                }
            }
        }
    }

    // MARK: - 6. Liquid Glass Quick-Launch Dock Footer

    private var footerDock: some View {
        LiquidGlassContainer(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    openMainWindow(tab: .overview)
                } label: {
                    Label("打开态势面板", systemImage: "macwindow")
                        .font(.system(size: 12, weight: .semibold))
                }
                .controlSize(.small)
                .liquidGlassButton(prominent: true)

                GlassIconActionButton(symbol: "waveform.path.ecg.rectangle", helpText: "直达实时时间线") {
                    openMainWindow(tab: .timeline)
                }

                GlassIconActionButton(symbol: "square.grid.3x3.topleft.filled", helpText: "直达二维权限矩阵") {
                    openMainWindow(tab: .matrix)
                }

                GlassIconActionButton(symbol: "slider.horizontal.3", helpText: "直达规则与系统设置") {
                    openMainWindow(tab: .settings)
                }

                Spacer()

                Button("退出") {
                    appState.stopAll()
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
            }
        }
        .padding(.horizontal, 2)
    }

    private func openMainWindow(tab: SidebarTab) {
        appState.selectedTab = tab
        openWindow(id: "main")
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}

private struct MenuBarEventRow: View {
    let event: PermissionEvent
    let isMuted: Bool
    let onOpenDetail: () -> Void
    let onToggleMute: () -> Void
    let onOpenSettings: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 9) {
            Button(action: onOpenDetail) {
                HStack(spacing: 9) {
                    AppIconView(bundleID: event.appBundleID, path: event.appPath, size: 25)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(event.appName)
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(1)
                            if isMuted {
                                Image(systemName: "bell.slash.fill")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            if !isHovered {
                                Text(TimeFormatters.relativeOrShort(event.timestamp))
                                    .font(.system(size: 10).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }

                        HStack(spacing: 6) {
                            CategoryPill(category: event.category, compact: true)
                            if let dur = event.formattedDuration, event.kind == .sensorSession {
                                Text(dur)
                                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(event.outcome.displayName)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(event.outcome.tintColor)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isHovered {
                HStack(spacing: 4) {
                    GlassIconActionButton(
                        symbol: isMuted ? "bell.fill" : "bell.slash",
                        helpText: isMuted ? "恢复通知" : "静默该应用"
                    ) {
                        onToggleMute()
                    }
                    GlassIconActionButton(
                        symbol: "gearshape.fill",
                        helpText: "系统隐私设置",
                        tint: event.category.tintColor
                    ) {
                        onOpenSettings()
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            isHovered ? event.category.tintColor.opacity(0.10) : Color.clear,
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }
}
