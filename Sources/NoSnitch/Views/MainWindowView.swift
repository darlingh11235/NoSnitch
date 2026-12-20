import NoSnitchCore
import SwiftUI

struct MainWindowView: View {
    @Bindable var appState: AppState

    var body: some View {
        NavigationSplitView {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 215, ideal: 232, max: 260)
        } detail: {
            ZStack(alignment: .top) {
                AmbientGlassBackdrop(hasActiveSensors: !appState.visibleActiveSessions.isEmpty)

                VStack(spacing: 0) {
                    if let banner = appState.statusBannerMessage {
                        floatingStatusBanner(banner)
                            .padding(.horizontal, 20)
                            .padding(.top, 10)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    Group {
                        switch appState.selectedTab {
                        case .overview:
                            OverviewDashboardView(appState: appState)
                        case .timeline:
                            TimelineAuditView(appState: appState)
                        case .matrix:
                            PermissionMatrixView(appState: appState)
                        case .settings:
                            SettingsRulesView(appState: appState)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.86), value: appState.statusBannerMessage)
        }
        .frame(minWidth: 960, minHeight: 620)
        .onAppear {
            appState.startIfNeeded()
        }
    }

    // MARK: - Sidebar

    private var sidebarContent: some View {
        VStack(spacing: 0) {
            // Brand Identity Pod
            HStack(spacing: 11) {
                BrandShieldMark(
                    isAlerting: !appState.visibleActiveSessions.isEmpty,
                    size: 34
                )

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 6) {
                        Text("No Snitch")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                        if !appState.visibleActiveSessions.isEmpty {
                            LivePulseDot(color: .nsAmber, size: 6)
                        }
                    }
                    Text(appState.visibleActiveSessions.isEmpty ? "实时隐私态势哨兵" : "\(appState.visibleActiveSessions.count) 项硬件占用中")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(appState.visibleActiveSessions.isEmpty ? Color.secondary : Color.nsAmber)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            List(SidebarTab.allCases, selection: $appState.selectedTab) { tab in
                HStack(spacing: 9) {
                    Image(systemName: tab.sfSymbol)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(appState.selectedTab == tab ? Color.accentColor : Color.secondary)
                        .frame(width: 20)

                    Text(tab.rawValue)
                        .font(.system(size: 13, weight: appState.selectedTab == tab ? .semibold : .regular))

                    Spacer(minLength: 4)

                    if tab == .timeline && !appState.visibleActiveSessions.isEmpty {
                        Text("\(appState.visibleActiveSessions.count)")
                            .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .foregroundStyle(.white)
                            .background(Color.nsAmber, in: Capsule())
                    } else if tab == .matrix && !appState.appSummaries.isEmpty {
                        Text("\(appState.appSummaries.count)")
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .foregroundStyle(.secondary)
                            .background(Color.secondary.opacity(0.14), in: Capsule())
                    }
                }
                .padding(.vertical, 3)
                .tag(tab)
            }
            .listStyle(.sidebar)

            // Bottom Engine Telemetry Glass Card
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
                            Text("一键开启 FDA 完整审计")
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.small)
                    .liquidGlassButton(prominent: true)
                    .padding(.top, 2)
                }
            }
            .padding(12)
            .liquidGlass(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                appState.statusBannerMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .liquidGlass(in: Capsule(), tint: Color.nsCyan.opacity(0.16))
    }
}
