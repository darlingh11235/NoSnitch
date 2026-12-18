import NoSnitchCore
import SwiftUI

struct MainWindowView: View {
    @Bindable var appState: AppState

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List(SidebarTab.allCases, selection: $appState.selectedTab) { tab in
                    HStack {
                        Label(tab.rawValue, systemImage: tab.sfSymbol)
                        Spacer()
                        if tab == .timeline && !appState.visibleActiveSessions.isEmpty {
                            Text("\(appState.visibleActiveSessions.count)")
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .foregroundStyle(.white)
                                .background(Color.orange, in: Capsule())
                        }
                        if tab == .matrix && !appState.appSummaries.isEmpty {
                            Text("\(appState.appSummaries.count)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tag(tab)
                }
                .listStyle(.sidebar)

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(appState.hasFullDiskAccess ? Color.green : Color.orange)
                            .frame(width: 7, height: 7)
                        Text(appState.hasFullDiskAccess ? "FDA 已就绪" : "FDA 未授予")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Circle()
                            .fill(appState.helperConnected ? Color.blue : Color.secondary.opacity(0.4))
                            .frame(width: 7, height: 7)
                        Text(appState.helperConnected ? "助手已连" : "用户态")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Text("\(appState.cpuBrand) · E-Core 模式")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 215, max: 240)
        } detail: {
            VStack(spacing: 0) {
                if let banner = appState.statusBannerMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(Color.accentColor)
                        Text(banner)
                            .font(.caption)
                            .lineLimit(2)
                        Spacer()
                        Button {
                            appState.statusBannerMessage = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2)
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.accentColor.opacity(0.10))
                    Divider()
                }

                switch appState.selectedTab {
                case .timeline:
                    TimelineAuditView(appState: appState)
                case .matrix:
                    PermissionMatrixView(appState: appState)
                case .settings:
                    SettingsRulesView(appState: appState)
                }
            }
        }
        .frame(minWidth: 880, minHeight: 560)
        .onAppear {
            appState.startIfNeeded()
        }
    }
}
