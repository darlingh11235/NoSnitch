import NoSnitchCore
import SwiftUI

struct MainWindowView: View {
    @Bindable var appState: AppState

    var body: some View {
        // Pure idiomatic macOS 26 NavigationSplitView + List(.sidebar) unlocks Apple's genuine
        // Floating Liquid Glass Sidebar Island and native Floating Liquid Glass Toolbar capsules!
        NavigationSplitView {
            List(selection: $appState.selectedTab) {
                Section("隐私审计") {
                    ForEach(SidebarTab.allCases) { tab in
                        Label(tab.rawValue, systemImage: tab.sfSymbol)
                            .badge(badgeCount(for: tab))
                            .tag(tab)
                    }
                }
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .bottom) {
                sidebarEngineFooter
            }
            .navigationSplitViewColumnWidth(min: 205, ideal: 220, max: 248)
        } detail: {
            ZStack(alignment: .top) {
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

                if let banner = appState.statusBannerMessage {
                    floatingStatusToast(banner)
                        .padding(.top, 10)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .zIndex(20)
                }
            }
            .animation(.spring(response: 0.30, dampingFraction: 0.86), value: appState.statusBannerMessage)
        }
        .frame(minWidth: 1060, minHeight: 680)
        .onAppear {
            appState.startIfNeeded()
        }
    }

    private func badgeCount(for tab: SidebarTab) -> Int {
        switch tab {
        case .timeline:
            return appState.visibleActiveSessions.count
        case .matrix:
            return appState.appSummaries.count
        case .overview, .settings:
            return 0
        }
    }

    private var sidebarEngineFooter: some View {
        VStack(alignment: .leading, spacing: 7) {
            Divider()
                .opacity(0.4)

            HStack(spacing: 6) {
                Circle()
                    .fill(appState.hasFullDiskAccess ? Color.nsEmerald : Color.nsAmber)
                    .frame(width: 6.5, height: 6.5)
                Text(appState.hasFullDiskAccess ? "FDA 已授权" : "FDA 待授权")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)

                Spacer()

                Circle()
                    .fill(appState.unifiedLogRunning || appState.helperConnected ? Color.nsEmerald : Color.secondary.opacity(0.4))
                    .frame(width: 6.5, height: 6.5)
                Text(appState.helperConnected ? "Root 守护" : "实时日志")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text("\(appState.cpuBrand) · E-Core")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                Spacer()
                if !appState.hasFullDiskAccess {
                    Button("去授权") {
                        SystemIntegrationService.shared.openFullDiskAccessSettings()
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 10.5, weight: .semibold))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .padding(.top, 4)
    }

    private func floatingStatusToast(_ message: String) -> some View {
        FloatingLiquidBar(cornerRadius: 999, hPadding: 16, vPadding: 9) {
            HStack(spacing: 10) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.nsCyan)
                Text(message)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(2)
                Button {
                    appState.statusBannerMessage = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
