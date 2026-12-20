import AppKit
import NoSnitchCore
import SwiftUI

struct MenuBarView: View {
    @Bindable var appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerSection

            if !appState.visibleActiveSessions.isEmpty {
                activeRadarSection
            }

            if !appState.hasFullDiskAccess {
                fdaMiniStrip
            }

            miniSparklineSection

            recentDynamicsSection

            Divider()
                .opacity(0.4)

            footerSection
        }
        .padding(12)
        .frame(width: 376)
        .onAppear {
            appState.startIfNeeded()
        }
    }

    // MARK: - 1. Clean Popover Header

    private var headerSection: some View {
        HStack(spacing: 10) {
            let alerting = !appState.visibleActiveSessions.isEmpty
            Image(systemName: alerting ? "eye.trianglebadge.exclamationmark.fill" : "shield.lefthalf.filled")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(alerting ? Color.nsAmber : Color.nsCyan)
                .frame(width: 32, height: 32)
                .background((alerting ? Color.nsAmber : Color.nsCyan).opacity(0.13), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 6) {
                    Text("No Snitch")
                        .font(.system(size: 13.5, weight: .bold))
                    if alerting {
                        LivePulseDot(color: .nsAmber, size: 5.5)
                    }
                }
                Text(
                    alerting
                        ? "当前有 \(appState.visibleActiveSessions.count) 项敏感硬件正在运行"
                        : "静默守护中 · \(appState.cpuBrand) 能效核"
                )
                .font(.system(size: 11))
                .foregroundStyle(alerting ? Color.nsAmber : Color.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 4)

            HStack(spacing: 5) {
                miniStatusDot(ok: appState.hasFullDiskAccess, label: "FDA")
                miniStatusDot(ok: appState.helperConnected, label: appState.helperConnected ? "Root" : "用户态")
            }
        }
    }

    private func miniStatusDot(ok: Bool, label: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(ok ? Color.nsEmerald : Color.secondary.opacity(0.4))
                .frame(width: 5.5, height: 5.5)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(ok ? .primary : .secondary)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Color.primary.opacity(0.05), in: Capsule())
    }

    // MARK: - 2. Active Hardware Sensor Section

    private var activeRadarSection: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    LivePulseDot(color: .nsAmber, size: 6)
                    Text("正在使用敏感硬件")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.nsAmber)
                    Spacer()
                }

                ForEach(appState.visibleActiveSessions) { session in
                    let isMuted = appState.settings.mutedBundleIDs.contains(session.appBundleID)
                    HStack(spacing: 9) {
                        AppIconView(bundleID: session.appBundleID, path: session.appPath, size: 26)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.appName)
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                CategoryPill(category: session.category, compact: true)
                                Text(TimeFormatters.liveElapsed(since: session.startedAt, now: context.date))
                                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(session.category.tintColor)
                            }
                        }

                        Spacer()

                        CompactActionIconButton(
                            symbol: isMuted ? "bell.fill" : "bell.slash",
                            helpText: isMuted ? "恢复通知" : "静默通知"
                        ) {
                            appState.toggleMute(bundleID: session.appBundleID)
                        }

                        CompactActionIconButton(
                            symbol: "gearshape",
                            helpText: "系统隐私设置",
                            tint: session.category.tintColor
                        ) {
                            SystemIntegrationService.shared.openSystemSettings(for: session.category)
                        }
                    }
                    .padding(8)
                    .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }
            .padding(10)
            .background(Color.nsAmber.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.nsAmber.opacity(0.25), lineWidth: 0.8)
            )
        }
    }

    // MARK: - 3. Compact FDA Strip

    private var fdaMiniStrip: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.shield")
                .font(.system(size: 13))
                .foregroundStyle(Color.nsAmber)
            Text("开启「完全磁盘访问」可盘点全部静态授权")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            Button("去开启") {
                SystemIntegrationService.shared.openFullDiskAccessSettings()
            }
            .controlSize(.mini)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    // MARK: - 4. 24-Hour Mini Sparkline

    private var miniSparklineSection: some View {
        let buckets = appState.hourlySparkBuckets24h
        let maxVal = max(1, buckets.map(\.totalCount).max() ?? 1)
        let total24h = buckets.reduce(0) { $0 + $1.totalCount }

        return Button {
            appState.dashboardRange = .last24Hours
            openMainWindow(tab: .overview)
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("24h 隐私活动节律")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(total24h) 次调用 · \(appState.appSummaries.count) 个应用")
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(buckets) { bucket in
                        let ratio = bucket.totalCount == 0
                            ? 0.14
                            : max(0.24, CGFloat(bucket.totalCount) / CGFloat(maxVal))
                        let hasHigh = bucket.highSensitivityCount > 0

                        Capsule()
                            .fill(
                                bucket.totalCount == 0
                                    ? AnyShapeStyle(Color.primary.opacity(0.10))
                                    : (hasHigh
                                        ? AnyShapeStyle(Color.nsAmber.gradient)
                                        : AnyShapeStyle(Color.nsCyan.gradient))
                            )
                            .frame(maxWidth: .infinity)
                            .frame(height: 24 * ratio)
                    }
                }
                .frame(height: 24, alignment: .bottom)
            }
            .padding(10)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 5. Recent Dynamics List

    private var recentDynamicsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("最近权限动态")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Toggle("系统进程", isOn: $appState.showSystemProcesses)
                    .toggleStyle(.checkbox)
                    .controlSize(.mini)
                    .font(.system(size: 10.5))
            }
            .padding(.horizontal, 2)

            if appState.recentMenuEvents.isEmpty {
                Text("一切静默 · 暂无权限调用记录")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 2) {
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
                .frame(maxHeight: 215)
            }
        }
    }

    // MARK: - 6. Footer Bar

    private var footerSection: some View {
        HStack(spacing: 8) {
            Button {
                openMainWindow(tab: .overview)
            } label: {
                Label("打开主面板", systemImage: "macwindow")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            CompactActionIconButton(symbol: "waveform.path.ecg.rectangle", helpText: "实时时间线") {
                openMainWindow(tab: .timeline)
            }
            CompactActionIconButton(symbol: "square.grid.3x3.topleft.filled", helpText: "应用权限矩阵") {
                openMainWindow(tab: .matrix)
            }
            CompactActionIconButton(symbol: "slider.horizontal.3", helpText: "规则与系统设置") {
                openMainWindow(tab: .settings)
            }

            Spacer()

            Button("退出") {
                appState.stopAll()
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.borderless)
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
        }
    }

    private func openMainWindow(tab: SidebarTab) {
        appState.selectedTab = tab
        openWindow(id: "audit")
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
        HStack(spacing: 8) {
            Button(action: onOpenDetail) {
                HStack(spacing: 9) {
                    AppIconView(bundleID: event.appBundleID, path: event.appPath, size: 24)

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
                                    .font(.system(size: 10).monospacedDigit())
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
                    CompactActionIconButton(
                        symbol: isMuted ? "bell.fill" : "bell.slash",
                        helpText: isMuted ? "恢复通知" : "静默通知",
                        action: onToggleMute
                    )
                    CompactActionIconButton(
                        symbol: "gearshape",
                        helpText: "系统隐私设置",
                        tint: event.category.tintColor,
                        action: onOpenSettings
                    )
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5.5)
        .background(
            isHovered ? Color.primary.opacity(0.055) : Color.clear,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .onHover { isHovered = $0 }
    }
}
