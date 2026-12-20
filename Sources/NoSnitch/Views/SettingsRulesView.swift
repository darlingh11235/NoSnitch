import AppKit
import NoSnitchCore
import SwiftUI

struct SettingsRulesView: View {
    @Bindable var appState: AppState
    @State private var manualMuteBundleID: String = ""

    private let alertCategories: [PermissionCategory] = [
        .camera, .microphone, .screenRecording, .location,
        .fullDiskAccess, .accessibility, .inputMonitoring,
        .photos, .contacts, .calendar, .filesAndFolders, .automation,
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                engineAndPermissionsSection
                notificationRulesSection
                allowlistSection
                storageAndSystemSection
            }
            .frame(maxWidth: 840, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle("规则与系统设置")
        .navigationSubtitle("采集权限边界 · 桌面通知策略 · 本地 SQLite 归档")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    appState.refreshSystemDiagnostics()
                } label: {
                    Label("重新检测权限", systemImage: "arrow.clockwise")
                }
            }
        }
    }

    // MARK: - 1. System Permissions & Optional Privileged Helper

    private var engineAndPermissionsSection: some View {
        SurfaceCard(cornerRadius: 14, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                sectionHeader(title: "系统权限与采集引擎状态", symbol: "lock.shield.fill", tint: .nsCyan)

                // Full Disk Access Row
                HStack(alignment: .center, spacing: 13) {
                    let fdaColor: Color = appState.hasFullDiskAccess ? .nsEmerald : .nsAmber
                    Image(systemName: appState.hasFullDiskAccess ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(fdaColor)
                        .frame(width: 38, height: 38)
                        .background(fdaColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text("完全磁盘访问权限 (Full Disk Access)")
                                .font(.system(size: 13, weight: .bold))
                            statusCapsule(
                                ok: appState.hasFullDiskAccess,
                                okText: "已授予",
                                offText: "未授予"
                            )
                        }
                        Text("用于只读监控 ~/Library/Application Support/com.apple.TCC/TCC.db，盘点静态权限清单与捕获提权变更。无需关闭 SIP。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 12)

                    if appState.hasFullDiskAccess {
                        Button("打开系统设置") {
                            SystemIntegrationService.shared.openFullDiskAccessSettings()
                        }
                        .controlSize(.small)
                    } else {
                        Button("前往系统设置授权") {
                            SystemIntegrationService.shared.openFullDiskAccessSettings()
                        }
                        .controlSize(.small)
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(11)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                // Optional Privileged Helper Row
                HStack(alignment: .center, spacing: 13) {
                    let helperColor: Color = appState.helperConnected ? .nsCyan : .secondary
                    Image(systemName: appState.helperConnected ? "bolt.shield.fill" : "shield.lefthalf.filled")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(helperColor)
                        .frame(width: 38, height: 38)
                        .background(helperColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text("可选本地 Root 遥测助手 (NoSnitchHelper)")
                                .font(.system(size: 13, weight: .bold))
                            statusCapsule(
                                ok: appState.helperConnected,
                                okText: appState.helperSystemTCCReadable ? "已连接 · 系统级 TCC 就绪" : "已连接（需授 FDA）",
                                offText: appState.helperInstalled ? "已安装待连接" : "未安装（用户态运行）",
                                okTint: .nsCyan,
                                offTint: .secondary
                            )
                        }
                        Text("单向只读 Unix Socket 守护进程（不接收外部控制指令），可额外补全系统级 TCC.db（录屏、全盘访问、辅助功能、输入监控）。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 12)

                    if appState.helperInstalled {
                        Button("卸载助手", role: .destructive) {
                            appState.uninstallHelper()
                        }
                        .controlSize(.small)
                    } else {
                        Button("安装助手") {
                            appState.installHelper()
                        }
                        .controlSize(.small)
                    }
                }
                .padding(11)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                HStack(spacing: 12) {
                    Label("\(appState.cpuBrand)（原生 arm64 · .utility 能效核低功耗调度）", systemImage: "cpu")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    HStack(spacing: 5) {
                        Circle()
                            .fill(appState.unifiedLogRunning || appState.helperConnected ? Color.nsEmerald : Color.nsAmber)
                            .frame(width: 6, height: 6)
                        Text(
                            appState.unifiedLogRunning || appState.helperConnected
                                ? "Unified Log 实时流运行中"
                                : (appState.unifiedLogError ?? "Unified Log 待机")
                        )
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - 2. Notification Rules

    private var notificationRulesSection: some View {
        SurfaceCard(cornerRadius: 14, padding: 18) {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    sectionHeader(title: "桌面告警与通知策略", symbol: "bell.badge.fill", tint: .nsAmber)
                    Spacer()
                    if appState.settings.notificationsEnabled {
                        HStack(spacing: 6) {
                            Button("高敏推荐预设") {
                                appState.applyHighRiskNotificationPreset()
                            }
                            .controlSize(.small)

                            Button("全选") {
                                appState.applyAllCategoriesNotificationPreset(from: alertCategories)
                            }
                            .controlSize(.small)
                        }
                    }
                }

                Toggle("启用 macOS 桌面实时告警通知", isOn: Binding(
                    get: { appState.settings.notificationsEnabled },
                    set: {
                        appState.settings.notificationsEnabled = $0
                        appState.saveSettings()
                    }
                ))
                .font(.system(size: 13))

                Toggle("检测到应用新增、修改或撤销 TCC 授权时立即推送通知", isOn: Binding(
                    get: { appState.settings.notifyOnGrantChanges },
                    set: {
                        appState.settings.notifyOnGrantChanges = $0
                        appState.saveSettings()
                    }
                ))
                .font(.system(size: 13))
                .disabled(!appState.settings.notificationsEnabled)

                Divider()
                    .opacity(0.35)

                Text("触发桌面通知的敏感权限类型：")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                FlowLayout(spacing: 7) {
                    ForEach(alertCategories) { category in
                        let enabled = appState.settings.notifiedCategories.contains(category)
                        Button {
                            appState.toggleNotifiedCategory(category)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 11))
                                Image(systemName: category.sfSymbol)
                                    .font(.system(size: 10.5))
                                Text(category.displayName)
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .padding(.horizontal, 10.5)
                            .padding(.vertical, 5.5)
                            .foregroundStyle(enabled ? category.tintColor : .secondary)
                            .background(
                                enabled ? category.tintColor.opacity(0.13) : Color.primary.opacity(0.04),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(enabled ? category.tintColor.opacity(0.30) : Color.primary.opacity(0.08), lineWidth: 0.8)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(!appState.settings.notificationsEnabled)
                        .opacity(appState.settings.notificationsEnabled ? 1 : 0.45)
                    }
                }
            }
        }
    }

    // MARK: - 3. Per-App Allowlist

    private var allowlistSection: some View {
        let candidateApps = appState.appSummaries.filter {
            !$0.isSystemProcess && !appState.settings.mutedBundleIDs.contains($0.bundleID)
        }

        return SurfaceCard(cornerRadius: 14, padding: 18) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    sectionHeader(title: "通知白名单（静默指定应用）", symbol: "bell.slash.fill", tint: .nsViolet)
                    Spacer()
                    if !candidateApps.isEmpty {
                        Menu {
                            ForEach(candidateApps.prefix(25)) { summary in
                                Button("\(summary.appName) (\(summary.bundleID))") {
                                    appState.toggleMute(bundleID: summary.bundleID)
                                }
                            }
                        } label: {
                            Label("从已发现应用中选择", systemImage: "plus")
                        }
                        .controlSize(.small)
                    }
                }

                Text("白名单内的应用仍会记入审计时间线与趋势图表，但不会弹出桌面告警打扰。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    TextField("输入要静默的 Bundle ID（如 us.zoom.xos）", text: $manualMuteBundleID)
                        .textFieldStyle(.roundedBorder)

                    Button("添加白名单") {
                        let trimmed = manualMuteBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        if !appState.settings.mutedBundleIDs.contains(trimmed) {
                            appState.toggleMute(bundleID: trimmed)
                        }
                        manualMuteBundleID = ""
                    }
                    .disabled(manualMuteBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if appState.settings.mutedBundleIDs.isEmpty {
                    Text("当前没有静默应用。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 240, maximum: 400), spacing: 8)], spacing: 8) {
                        ForEach(Array(appState.settings.mutedBundleIDs).sorted(), id: \.self) { bundleID in
                            let knownSummary = appState.appSummaries.first { $0.bundleID == bundleID }
                            HStack(spacing: 8) {
                                AppIconView(bundleID: bundleID, path: knownSummary?.appPath, size: 22)
                                VStack(alignment: .leading, spacing: 1) {
                                    if let name = knownSummary?.appName, name != bundleID {
                                        Text(name)
                                            .font(.system(size: 12, weight: .semibold))
                                            .lineLimit(1)
                                    }
                                    Text(bundleID)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button("移除") {
                                    appState.toggleMute(bundleID: bundleID)
                                }
                                .controlSize(.mini)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
            }
        }
    }

    // MARK: - 4. Storage & Launch Preferences

    private var storageAndSystemSection: some View {
        SurfaceCard(cornerRadius: 14, padding: 18) {
            VStack(alignment: .leading, spacing: 13) {
                sectionHeader(title: "数据存储与启动偏好", symbol: "externaldrive.fill.badge.checkmark", tint: .nsEmerald)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("登录 macOS 时自动在菜单栏启动 No Snitch")
                            .font(.system(size: 13, weight: .medium))
                        Text("通过用户级 LaunchAgent 静默驻留菜单栏")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { appState.settings.launchAtLogin },
                        set: { appState.updateLaunchAtLogin($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }

                Divider()
                    .opacity(0.35)

                HStack {
                    Text("本地历史保留周期")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Picker("", selection: Binding(
                        get: { appState.settings.retentionDays },
                        set: { appState.updateRetentionDays($0) }
                    )) {
                        Text("30 天").tag(30)
                        Text("90 天（推荐）").tag(90)
                        Text("180 天").tag(180)
                        Text("365 天").tag(365)
                    }
                    .labelsHidden()
                    .frame(width: 136)

                    Button("立即清理过期数据") {
                        appState.pruneNow()
                    }
                    .controlSize(.small)
                }

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本地 SQLite WAL 数据库（零网络上传）")
                            .font(.system(size: 12, weight: .semibold))
                        Text(appState.databasePathDisplay)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    Text("\(appState.totalEventCount) 条记录 · \(TimeFormatters.formatBytes(appState.databaseSizeBytes))")
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                    CompactActionIconButton(symbol: "folder", helpText: "在访达中显示数据库") {
                        let url = URL(fileURLWithPath: appState.databasePathDisplay)
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
                .padding(11)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private func sectionHeader(title: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            Text(title)
                .font(.system(size: 14, weight: .bold))
        }
    }

    private func statusCapsule(
        ok: Bool,
        okText: String,
        offText: String,
        okTint: Color = .nsEmerald,
        offTint: Color = .nsAmber
    ) -> some View {
        let color = ok ? okTint : offTint
        return Text(ok ? okText : offText)
            .font(.system(size: 10.5, weight: .semibold))
            .padding(.horizontal, 7.5)
            .padding(.vertical, 2)
            .foregroundStyle(color)
            .background(color.opacity(0.12), in: Capsule())
    }
}
