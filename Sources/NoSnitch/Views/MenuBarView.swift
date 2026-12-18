import AppKit
import NoSnitchCore
import SwiftUI

struct MenuBarView: View {
    @Bindable var appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection

            Divider()

            if !appState.visibleActiveSessions.isEmpty {
                activeSensorsSection
                Divider()
            }

            if !appState.hasFullDiskAccess {
                fdaWarningStrip
                Divider()
            }

            recentEventsSection

            Divider()

            footerSection
        }
        .frame(width: 360)
        .onAppear {
            appState.startIfNeeded()
        }
    }

    private var headerSection: some View {
        HStack(spacing: 10) {
            Image(systemName: appState.visibleActiveSessions.isEmpty ? "shield.lefthalf.filled" : "eye.trianglebadge.exclamationmark.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(appState.visibleActiveSessions.isEmpty ? Color.accentColor : Color.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text("No Snitch")
                    .font(.headline)
                Text(statusSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 6) {
                statusDot(active: appState.hasFullDiskAccess, label: "FDA")
                statusDot(active: appState.helperConnected, label: "助手")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var statusSubtitle: String {
        let count = appState.visibleActiveSessions.count
        if count > 0 {
            return "当前有 \(count) 项敏感传感器正在被调用"
        }
        return "静默守护中 · \(appState.cpuBrand) 能效核"
    }

    private func statusDot(active: Bool, label: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(active ? Color.green : Color.secondary.opacity(0.4))
                .frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(active ? .primary : .secondary)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(.quaternary.opacity(0.6), in: Capsule())
    }

    private var activeSensorsSection: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("正在使用中", systemImage: "record.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                    Spacer()
                }

                ForEach(appState.visibleActiveSessions) { session in
                    HStack(spacing: 10) {
                        AppIconView(bundleID: session.appBundleID, path: session.appPath, size: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.appName)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                CategoryPill(category: session.category, compact: true)
                                Text(TimeFormatters.liveElapsed(since: session.startedAt, now: context.date))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Spacer()

                        Button {
                            SystemIntegrationService.shared.openSystemSettings(for: session.category)
                        } label: {
                            Image(systemName: "gearshape")
                                .font(.caption)
                        }
                        .buttonStyle(.borderless)
                        .help("打开系统隐私设置")
                    }
                    .padding(8)
                    .background(session.category.tintColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    private var fdaWarningStrip: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.shield.fill")
                .foregroundStyle(Color.amber)
            Text("尚未授予“完全磁盘访问权限”，无法读取完整 TCC 授权库")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("去授权") {
                SystemIntegrationService.shared.openFullDiskAccessSettings()
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.08))
    }

    private var recentEventsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("最近权限动态")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Toggle("含系统进程", isOn: $appState.showSystemProcesses)
                    .toggleStyle(.checkbox)
                    .controlSize(.mini)
                    .font(.caption2)
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)

            if appState.recentMenuEvents.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.shield")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text("暂无权限调用记录")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(appState.recentMenuEvents.prefix(8)) { event in
                            Button {
                                appState.selectedEvent = event
                                appState.selectedTab = .timeline
                                openMainWindow()
                            } label: {
                                HStack(spacing: 8) {
                                    AppIconView(bundleID: event.appBundleID, path: event.appPath, size: 22)
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 4) {
                                            Text(event.appName)
                                                .font(.caption.weight(.medium))
                                                .lineLimit(1)
                                            Spacer()
                                            Text(TimeFormatters.relativeOrShort(event.timestamp))
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        HStack(spacing: 6) {
                                            CategoryPill(category: event.category, compact: true)
                                            if let dur = event.formattedDuration, event.kind == .sensorSession {
                                                Text(dur)
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            } else {
                                                Text(event.outcome.displayName)
                                                    .font(.caption2)
                                                    .foregroundStyle(event.outcome.tintColor)
                                            }
                                        }
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 8)
                }
                .frame(maxHeight: 260)
            }
        }
    }

    private var footerSection: some View {
        HStack {
            Button {
                openMainWindow()
            } label: {
                Label("打开完整审计面板", systemImage: "macwindow")
                    .font(.subheadline.weight(.medium))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            Spacer()

            Button("退出") {
                appState.stopAll()
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func openMainWindow() {
        openWindow(id: "main")
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}

private extension Color {
    static let amber = Color(red: 0.95, green: 0.62, blue: 0.12)
}
