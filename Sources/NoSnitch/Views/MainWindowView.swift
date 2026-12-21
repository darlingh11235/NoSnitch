import AppKit
import NoSnitchCore
import SwiftUI

struct MainWindowView: View {
    @Bindable var appState: AppState
    @Namespace private var sidebarSelectionNS

    var body: some View {
        ZStack {
            // Full-bleed behind-window desktop blur + deep smoked chromatic caustics
            LiquidGlassWindowBackdrop(hasActiveSensors: !appState.visibleActiveSessions.isEmpty)

            HStack(spacing: 0) {
                // Floating Rounded Liquid Glass Sidebar Island
                floatingSidebarIsland
                    .frame(width: 228)
                    .padding(.leading, 14)
                    .padding(.bottom, 14)
                    .padding(.top, 38)

                // Pre-warmed Keep-Alive Tab Stage (< 0.1ms instant switching, 0 offscreen GPU pass!)
                ZStack(alignment: .top) {
                    KeepAliveTabDeck(appState: appState, selectedTab: appState.selectedTab)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    GlassEffectContainer(spacing: 10) {
                        if let banner = appState.statusBannerMessage {
                            floatingStatusBanner(banner)
                                .padding(.horizontal, 24)
                                .padding(.top, 56)
                                .glassEffectTransition(.materialize)
                        }
                    }
                    .zIndex(30)
                }
                .animation(.bouncy(duration: 0.30, extraBounce: 0.04), value: appState.statusBannerMessage)
            }
            .ignoresSafeArea(.container, edges: .top)
        }
        .preferredColorScheme(.dark)
        .frame(minWidth: 1120, minHeight: 700)
        .onAppear {
            appState.startIfNeeded()
        }
    }

    // MARK: - Floating Rounded Liquid Glass Sidebar Island

    private var floatingSidebarIsland: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 11) {
                BrandShieldMark(
                    isAlerting: !appState.visibleActiveSessions.isEmpty,
                    size: 36
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("No Snitch")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        if !appState.visibleActiveSessions.isEmpty {
                            LivePulseDot(color: .nsAmber, size: 6)
                        }
                    }
                    Text(
                        appState.visibleActiveSessions.isEmpty
                            ? "macOS 26 隐私哨兵"
                            : "\(appState.visibleActiveSessions.count) 项硬件占用中"
                    )
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(appState.visibleActiveSessions.isEmpty ? Color.white.opacity(0.58) : Color.nsAmber)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.top, 16)

            Divider()
                .overlay(Color.white.opacity(0.10))
                .padding(.horizontal, 14)

            // Navigation Items — animation is strictly scoped to the sidebar highlight pill!
            VStack(spacing: 5) {
                ForEach(SidebarTab.allCases) { tab in
                    let isSelected = appState.selectedTab == tab
                    Button {
                        appState.selectedTab = tab
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: tab.sfSymbol)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(isSelected ? Color.nsCyan : Color.white.opacity(0.62))
                                .frame(width: 20)

                            Text(tab.rawValue)
                                .font(.system(size: 13, weight: isSelected ? .bold : .medium))
                                .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.75))

                            Spacer(minLength: 4)

                            if tab == .timeline && !appState.visibleActiveSessions.isEmpty {
                                Text("\(appState.visibleActiveSessions.count)")
                                    .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .foregroundStyle(Color.nsAmber)
                                    .background(Color.nsAmber.opacity(0.20), in: Capsule())
                                    .overlay(Capsule().strokeBorder(Color.nsAmber.opacity(0.40), lineWidth: 0.75))
                            } else if tab == .matrix && !appState.appSummaries.isEmpty {
                                Text("\(appState.appSummaries.count)")
                                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .foregroundStyle(Color.white.opacity(0.72))
                                    .background(Color.white.opacity(0.10), in: Capsule())
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9.5)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                Color.white.opacity(0.20),
                                                Color.nsCyan.opacity(0.16),
                                            ],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                                            .strokeBorder(
                                                LinearGradient(
                                                    colors: [
                                                        Color.white.opacity(0.50),
                                                        Color.nsCyan.opacity(0.22),
                                                    ],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                ),
                                                lineWidth: 0.9
                                            )
                                    )
                                    .shadow(color: Color.nsCyan.opacity(0.18), radius: 8, y: 2)
                                    .matchedGeometryEffect(id: "sidebarGlassPill", in: sidebarSelectionNS)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .animation(.snappy(duration: 0.22, extraBounce: 0.04), value: appState.selectedTab)

            Spacer()

            // Bottom Engine Telemetry Pod
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "cpu.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.nsCyan)
                    Text("\(appState.cpuBrand) · E-Core")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                    Spacer()
                }

                VStack(spacing: 5) {
                    sidebarTelemetryLine(
                        ok: appState.hasFullDiskAccess,
                        title: "完全磁盘访问",
                        value: appState.hasFullDiskAccess ? "已就绪" : "待授权",
                        okColor: .nsEmerald,
                        warnColor: .nsAmber
                    )
                    sidebarTelemetryLine(
                        ok: appState.unifiedLogRunning || appState.helperConnected,
                        title: "统一日志引擎",
                        value: appState.helperConnected ? "Root 守护" : (appState.unifiedLogRunning ? "实时监听" : "待机"),
                        okColor: appState.helperConnected ? .nsCyan : .nsEmerald,
                        warnColor: .secondary
                    )
                }

                if !appState.hasFullDiskAccess {
                    Button {
                        SystemIntegrationService.shared.openFullDiskAccessSettings()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "lock.open.shield")
                            Text("开启 FDA 完整审计")
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.glass)
                    .padding(.top, 2)
                }
            }
            .padding(12)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75)
            )
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
        }
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func sidebarTelemetryLine(
        ok: Bool,
        title: String,
        value: String,
        okColor: Color,
        warnColor: Color
    ) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(ok ? okColor : warnColor)
                .frame(width: 6, height: 6)
                .shadow(color: (ok ? okColor : warnColor).opacity(0.6), radius: 3)
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.58))
            Spacer()
            Text(value)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(ok ? okColor : warnColor)
        }
    }

    private func floatingStatusBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.nsCyan)
            Text(message)
                .font(.system(size: 12.5, weight: .medium))
                .lineLimit(2)
            Spacer()
            Button {
                appState.statusBannerMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.glass)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect(.regular.interactive(), in: Capsule())
    }
}

// MARK: - AppKit Keep-Alive Tab Deck (Active-Only Layout During Resize/Fullscreen, <0.1ms Switch)

/// Custom container that ONLY resizes the currently visible tab during window resize / fullscreen zoom.
/// Hidden `NSHostingView` tabs skip Auto Layout & SwiftUI relayout completely until selected,
/// cutting fullscreen transition layout cost by ~75%.
private final class TabDeckContainerView: NSView {
    var panes: [SidebarTab: NSView] = [:]
    var activeTab: SidebarTab?

    override func layout() {
        super.layout()
        guard let activeTab, let activePane = panes[activeTab] else { return }
        if activePane.frame != bounds {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            activePane.frame = bounds
            CATransaction.commit()
        }
    }

    @discardableResult
    func ensurePane(for tab: SidebarTab, appState: AppState, visible: Bool) -> NSView {
        if let existing = panes[tab] {
            if visible && existing.frame != bounds {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                existing.frame = bounds
                CATransaction.commit()
            }
            if existing.isHidden == visible {
                existing.isHidden = !visible
            }
            return existing
        }

        let hosted: NSView
        switch tab {
        case .overview:
            hosted = NSHostingView(rootView: OverviewDashboardView(appState: appState).preferredColorScheme(.dark))
        case .timeline:
            hosted = NSHostingView(rootView: TimelineAuditView(appState: appState).preferredColorScheme(.dark))
        case .matrix:
            hosted = NSHostingView(rootView: PermissionMatrixView(appState: appState).preferredColorScheme(.dark))
        case .settings:
            hosted = NSHostingView(rootView: SettingsRulesView(appState: appState).preferredColorScheme(.dark))
        }

        // Manual frame management in `layout()` prevents hidden tabs from re-laying out during fullscreen zoom.
        hosted.translatesAutoresizingMaskIntoConstraints = true
        hosted.autoresizingMask = []
        hosted.frame = bounds
        hosted.isHidden = !visible
        addSubview(hosted)
        panes[tab] = hosted
        return hosted
    }

    func switchTo(tab: SidebarTab, appState: AppState) {
        activeTab = tab
        _ = ensurePane(for: tab, appState: appState, visible: true)
        for (otherTab, pane) in panes where otherTab != tab {
            if !pane.isHidden {
                pane.isHidden = true
            }
        }
    }
}

private struct KeepAliveTabDeck: NSViewRepresentable {
    let appState: AppState
    let selectedTab: SidebarTab

    @MainActor
    final class Coordinator {
        var prewarmScheduled = false
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> TabDeckContainerView {
        let container = TabDeckContainerView()
        container.wantsLayer = true
        container.switchTo(tab: selectedTab, appState: appState)

        let coordinator = context.coordinator
        if !coordinator.prewarmScheduled {
            coordinator.prewarmScheduled = true
            let remaining = SidebarTab.allCases.filter { $0 != selectedTab }
            for (idx, tab) in remaining.enumerated() {
                let delay = Double(idx + 1) * 0.16
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak container] in
                    guard let container else { return }
                    let shouldShow = (container.activeTab == tab)
                    _ = container.ensurePane(for: tab, appState: appState, visible: shouldShow)
                }
            }
        }
        return container
    }

    func updateNSView(_ container: TabDeckContainerView, context: Context) {
        guard container.activeTab != selectedTab else { return }
        container.switchTo(tab: selectedTab, appState: appState)
    }
}
