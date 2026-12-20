import AppKit
import NoSnitchCore
import SwiftUI

struct MenuBarView: View {
    @Bindable var appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ZStack {
            LiquidGlassWindowBackdrop(
                hasActiveSensors: !appState.visibleActiveSessions.isEmpty,
                isMenuBarPopover: true
            )

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    GlassEffectContainer(spacing: 10) {
                        VStack(alignment: .leading, spacing: 10) {
                            if !appState.visibleActiveSessions.isEmpty {
                                activeRadarSection
                                    .glassEffectTransition(.materialize)
                            }

                            if !appState.hasFullDiskAccess {
                                fdaMiniGlassBanner
                                    .glassEffectTransition(.materialize)
                            }
                        }
                    }

                    miniSparklineCard

                    recentDynamicsCard
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .vertical)
            .safeAreaBar(edge: .top) {
                headerPod
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .padding(.bottom, 4)
            }
            .safeAreaBar(edge: .bottom) {
                footerDock
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                    .padding(.bottom, 10)
            }
        }
        .preferredColorScheme(.dark)
        .frame(width: 388, height: 496)
        .onAppear {
            appState.startIfNeeded()
        }
    }

    // MARK: - 1. Floating Top Liquid Glass Header

    private var headerPod: some View {
        HStack(spacing: 10) {
            BrandShieldMark(
                isAlerting: !appState.visibleActiveSessions.isEmpty,
                size: 32
            )

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 6) {
                    Text("No Snitch")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    if !appState.visibleActiveSessions.isEmpty {
                        LivePulseDot(color: .nsAmber, size: 6)
                    }
                }
                Text(
                    appState.visibleActiveSessions.isEmpty
                        ? "静默守护中 · \(appState.cpuBrand) 能效核"
                        : "当前有 \(appState.visibleActiveSessions.count) 项敏感硬件正在运行"
                )
                .font(.system(size: 10.5))
                .foregroundStyle(appState.visibleActiveSessions.isEmpty ? .white.opacity(0.60) : Color.nsAmber)
                .lineLimit(1)
            }

            Spacer(minLength: 4)

            HStack(spacing: 5) {
                miniChip(ok: appState.hasFullDiskAccess, label: "FDA", okColor: .nsEmerald)
                miniChip(ok: appState.helperConnected, label: appState.helperConnected ? "Root" : "用户态", okColor: .nsCyan)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func miniChip(ok: Bool, label: String, okColor: Color) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(ok ? okColor : Color.white.opacity(0.32))
                .frame(width: 5.5, height: 5.5)
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(ok ? .white : .white.opacity(0.6))
        }
        .padding(.horizontal, 7.5)
        .padding(.vertical, 3)
        .background(Color.white.opacity(0.08), in: Capsule())
    }

    // MARK: - 2. Breathing Live Sensor Radar

    private var activeRadarSection: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            LiquidCard(cornerRadius: 16, padding: 11, density: .regular, subtleTint: .nsAmber, isSelected: true) {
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
                            AppIconView(bundleID: session.appBundleID, path: session.appPath, size: 26)

                            VStack(alignment: .leading, spacing: 2) {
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

                            Spacer()

                            GlassDropletIconButton(
                                symbol: isMuted ? "bell.fill" : "bell.slash",
                                helpText: isMuted ? "恢复通知" : "静默通知"
                            ) {
                                appState.toggleMute(bundleID: session.appBundleID)
                            }

                            GlassDropletIconButton(
                                symbol: "gearshape.fill",
                                helpText: "系统隐私设置",
                                tint: session.category.tintColor
                            ) {
                                SystemIntegrationService.shared.openSystemSettings(for: session.category)
                            }
                        }
                        .padding(8)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                }
            }
        }
    }

    // MARK: - 3. FDA Mini Glass Banner

    private var fdaMiniGlassBanner: some View {
        LiquidCard(cornerRadius: 14, padding: 10, density: .clear) {
            HStack(spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.nsAmber)
                Text("开启「完全磁盘访问」可补全静态 TCC 授权")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
                Spacer()
                Button("去授权") {
                    SystemIntegrationService.shared.openFullDiskAccessSettings()
                }
                .controlSize(.mini)
                .buttonStyle(.glass)
            }
        }
    }

    // MARK: - 4. 24-Hour Mini Sparkline Crystal Card

    private var miniSparklineCard: some View {
        let buckets = appState.hourlySparkBuckets24h
        let maxVal = max(1, buckets.map(\.totalCount).max() ?? 1)
        let total24h = buckets.reduce(0) { $0 + $1.totalCount }

        return Button {
            appState.dashboardRange = .last24Hours
            openMainWindow(tab: .overview)
        } label: {
            LiquidCard(cornerRadius: 16, padding: 12, density: .clear, interactive: true) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("24h 隐私活动节律", systemImage: "chart.bar.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white.opacity(0.7))
                        Spacer()
                        Text("\(total24h) 次调用 · \(appState.appSummaries.count) 个应用")
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.6))
                    }

                    HStack(alignment: .bottom, spacing: 3.5) {
                        ForEach(buckets) { bucket in
                            let ratio = bucket.totalCount == 0
                                ? 0.14
                                : max(0.24, CGFloat(bucket.totalCount) / CGFloat(maxVal))
                            let hasHigh = bucket.highSensitivityCount > 0

                            Capsule()
                                .fill(
                                    bucket.totalCount == 0
                                        ? AnyShapeStyle(Color.white.opacity(0.12))
                                        : (hasHigh
                                            ? AnyShapeStyle(Color.nsAmber.gradient)
                                            : AnyShapeStyle(Color.nsCyan.gradient))
                                )
                                .frame(maxWidth: .infinity)
                                .frame(height: 26 * ratio)
                        }
                    }
                    .frame(height: 26, alignment: .bottom)

                    HStack {
                        Text("24 小时前")
                        Spacer()
                        Text("12 小时前")
                        Spacer()
                        Text("现在")
                    }
                    .font(.system(size: 9.5))
                    .foregroundStyle(.white.opacity(0.4))
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - 5. Recent Dynamics Crystal Card

    private var recentDynamicsCard: some View {
        LiquidCard(cornerRadius: 16, padding: 11, density: .clear) {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("最近权限动态")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer()
                    Toggle("系统进程", isOn: $appState.showSystemProcesses)
                        .toggleStyle(.checkbox)
                        .controlSize(.mini)
                        .font(.system(size: 10.5))
                }
                .padding(.horizontal, 4)

                if appState.recentMenuEvents.isEmpty {
                    Text("一切静默 · 暂无敏感调用记录")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.45))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 22)
                } else {
                    VStack(spacing: 3) {
                        ForEach(appState.recentMenuEvents.prefix(10)) { event in
                            MenuBarGlassEventRow(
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
            }
        }
    }

    // MARK: - 6. Floating Bottom Liquid Glass Dock

    private var footerDock: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 7) {
                Button {
                    openMainWindow(tab: .overview)
                } label: {
                    Label("打开态势面板", systemImage: "macwindow")
                        .font(.system(size: 12, weight: .semibold))
                }
                .controlSize(.small)
                .buttonStyle(.glass)

                GlassDropletIconButton(symbol: "waveform.path.ecg.rectangle", helpText: "实时时间线") {
                    openMainWindow(tab: .timeline)
                }

                GlassDropletIconButton(symbol: "square.grid.3x3.topleft.filled", helpText: "应用权限矩阵") {
                    openMainWindow(tab: .matrix)
                }

                GlassDropletIconButton(symbol: "slider.horizontal.3", helpText: "规则与系统设置") {
                    openMainWindow(tab: .settings)
                }

                Spacer()

                Button("退出") {
                    appState.stopAll()
                    NSApplication.shared.terminate(nil)
                }
                .controlSize(.small)
                .buttonStyle(.glass)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: Capsule())
        }
    }

    private func openMainWindow(tab: SidebarTab) {
        withAnimation(.bouncy(duration: 0.34)) {
            appState.selectedTab = tab
        }
        openWindow(id: "audit")
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}

private struct MenuBarGlassEventRow: View {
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
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            if isMuted {
                                Image(systemName: "bell.slash.fill")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                            Spacer(minLength: 4)
                            if !isHovered {
                                Text(TimeFormatters.relativeOrShort(event.timestamp))
                                    .font(.system(size: 10).monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.5))
                            }
                        }

                        HStack(spacing: 6) {
                            CategoryPill(category: event.category, compact: true)
                            if let dur = event.formattedDuration, event.kind == .sensorSession {
                                Text(dur)
                                    .font(.system(size: 10).monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.6))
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

            GlassEffectContainer(spacing: 5) {
                if isHovered {
                    HStack(spacing: 4) {
                        GlassDropletIconButton(
                            symbol: isMuted ? "bell.fill" : "bell.slash",
                            helpText: isMuted ? "恢复通知" : "静默通知",
                            action: onToggleMute
                        )
                        GlassDropletIconButton(
                            symbol: "gearshape.fill",
                            helpText: "系统隐私设置",
                            tint: event.category.tintColor,
                            action: onOpenSettings
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            isHovered ? Color.white.opacity(0.08) : Color.clear,
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .onHover { hovering in
            withAnimation(.bouncy(duration: 0.22)) {
                isHovered = hovering
            }
        }
    }
}
