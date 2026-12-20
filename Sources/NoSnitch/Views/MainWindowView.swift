import NoSnitchCore
import SwiftUI

struct MainWindowView: View {
    @Bindable var appState: AppState
    @Namespace private var sidebarGlassNS

    var body: some View {
        NavigationSplitView {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 220, ideal: 236, max: 265)
        } detail: {
            ZStack(alignment: .top) {
                TranslucentAmbientAura(hasActiveSensors: !appState.visibleActiveSessions.isEmpty)

                Group {
                    switch appState.selectedTab {
                    case .overview:
                        OverviewDashboardView(appState: appState)
                            .transition(.opacity.combined(with: .scale(scale: 0.985)))
                    case .timeline:
                        TimelineAuditView(appState: appState)
                            .transition(.opacity.combined(with: .scale(scale: 0.985)))
                    case .matrix:
                        PermissionMatrixView(appState: appState)
                            .transition(.opacity.combined(with: .scale(scale: 0.985)))
                    case .settings:
                        SettingsRulesView(appState: appState)
                            .transition(.opacity.combined(with: .scale(scale: 0.985)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.bouncy(duration: 0.34, extraBounce: 0.04), value: appState.selectedTab)

                // Floating Materialized Liquid Glass Toast over scrolling content
                GlassEffectContainer(spacing: 10) {
                    if let banner = appState.statusBannerMessage {
                        floatingStatusBanner(banner)
                            .padding(.horizontal, 24)
                            .padding(.top, 8)
                            .glassEffectTransition(.materialize)
                    }
                }
                .zIndex(10)
            }
            .animation(.bouncy(duration: 0.36, extraBounce: 0.08), value: appState.statusBannerMessage)
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        }
        .containerBackground(.ultraThinMaterial, for: .window)
        .frame(minWidth: 980, minHeight: 640)
        .onAppear {
            appState.startIfNeeded()
        }
    }

    // MARK: - Native Liquid Glass Sidebar

    private var sidebarContent: some View {
        VStack(spacing: 10) {
            // Brand Identity Header
            HStack(spacing: 11) {
                BrandShieldMark(
                    isAlerting: !appState.visibleActiveSessions.isEmpty,
                    size: 36
                )

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 6) {
                        Text("No Snitch")
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                        if !appState.visibleActiveSessions.isEmpty {
                            LivePulseDot(color: .nsAmber, size: 6)
                        }
                    }
                    Text(appState.visibleActiveSessions.isEmpty ? "macOS 26 隐私哨兵" : "\(appState.visibleActiveSessions.count) 项硬件占用中")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(appState.visibleActiveSessions.isEmpty ? Color.secondary : Color.nsAmber)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            // Liquid Morphing Sidebar Navigation Pods
            GlassEffectContainer(spacing: 6) {
                VStack(spacing: 4) {
                    ForEach(SidebarTab.allCases) { tab in
                        let isSelected = appState.selectedTab == tab
                        Button {
                            withAnimation(.bouncy(duration: 0.36, extraBounce: 0.08)) {
                                appState.selectedTab = tab
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: tab.sfSymbol)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                                    .frame(width: 20)

                                Text(tab.rawValue)
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.82))

                                Spacer(minLength: 4)

                                if tab == .timeline && !appState.visibleActiveSessions.isEmpty {
                                    Text("\(appState.visibleActiveSessions.count)")
                                        .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                                        .padding(.horizontal, 6.5)
                                        .padding(.vertical, 2)
                                        .foregroundStyle(Color.nsAmber)
                                        .glassEffect(.regular.tint(Color.nsAmber.opacity(0.32)), in: Capsule())
                                } else if tab == .matrix && !appState.appSummaries.isEmpty {
                                    Text("\(appState.appSummaries.count)")
                                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                        .padding(.horizontal, 6.5)
                                        .padding(.vertical, 1.5)
                                        .foregroundStyle(.secondary)
                                        .glassEffect(.clear, in: Capsule())
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(.clear)
                                        .glassEffect(
                                            .regular.tint(Color.accentColor.opacity(0.24)).interactive(),
                                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        )
                                        .glassEffectID("sidebarActiveTab", in: sidebarGlassNS)
                                        .glassEffectTransition(.matchedGeometry)
                                }
                            }
                            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
            }

            Spacer()

            // Bottom Engine Telemetry Liquid Glass Pod
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "cpu.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.nsCyan)
                    Text("\(appState.cpuBrand) · E-Core 守护")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                    Spacer()
                }

                VStack(spacing: 5) {
                    sidebarStatusRow(
                        ok: appState.hasFullDiskAccess,
                        title: "完全磁盘访问",
                        value: appState.hasFullDiskAccess ? "已就绪" : "待授权",
                        okColor: .nsEmerald,
                        warnColor: .nsAmber
                    )
                    sidebarStatusRow(
                        ok: appState.unifiedLogRunning || appState.helperConnected,
                        title: "统一日志引擎",
                        value: appState.helperConnected ? "Root 增强" : (appState.unifiedLogRunning ? "实时监听" : "待机"),
                        okColor: appState.helperConnected ? .nsCyan : .nsEmerald,
                        warnColor: .secondary
                    )
                }

                if !appState.hasFullDiskAccess {
                    Button {
                        SystemIntegrationService.shared.openFullDiskAccessSettings()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "lock.open.shield")
                            Text("开启 FDA 完整审计")
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.small)
                    .buttonStyle(.glassProminent)
                    .padding(.top, 2)
                }
            }
            .padding(12)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
    }

    private func sidebarStatusRow(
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
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(ok ? .primary : warnColor)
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
                withAnimation(.bouncy(duration: 0.32)) {
                    appState.statusBannerMessage = nil
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.glass)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect(.regular.tint(Color.nsCyan.opacity(0.22)).interactive(), in: Capsule())
    }
}
