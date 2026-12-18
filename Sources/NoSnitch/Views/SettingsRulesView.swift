import NoSnitchCore
import SwiftUI

struct SettingsRulesView: View {
    @Bindable var appState: AppState
    @State private var manualMuteBundleID: String = ""

    private let alertCategories: [PermissionCategory] = [
        .camera, .microphone, .screenRecording, .location,
        .fullDiskAccess, .accessibility, .inputMonitoring,
        .photos, .contacts, .calendar, .filesAndFolders,
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                permissionsAndDaemonSection
                notificationRulesSection
                allowlistSection
                storageAndSystemSection
            }
            .padding(20)
        }
    }

    // MARK: - 1. System Permissions & Optional Privileged Helper

    private var permissionsAndDaemonSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                // Full Disk Access Card
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: appState.hasFullDiskAccess ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                        .font(.title2)
                        .foregroundStyle(appState.hasFullDiskAccess ? .green : .orange)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("完全磁盘访问权限 (Full Disk Access)")
                                .font(.subheadline.weight(.semibold))
                            statusPill(
                                ok: appState.hasFullDiskAccess,
                                okText: "已授予",
                                offText: "未授予"
                            )
                        }
                        Text("用于只读监控 ~/Library/Application Support/com.apple.TCC/TCC.db，追踪应用权限授权清单与授权变化。保持 SIP 开启即可。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    HStack(spacing: 8) {
                        Button("打开系统设置") {
                            SystemIntegrationService.shared.openFullDiskAccessSettings()
                        }
                        .controlSize(.small)
                        Button("重新检测") {
                            appState.refreshSystemDiagnostics()
                        }
                        .controlSize(.small)
                    }
                }

                Divider()

                // Optional Privileged LaunchDaemon Helper Card
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: appState.helperConnected ? "bolt.shield.fill" : "shield.slash")
                        .font(.title2)
                        .foregroundStyle(appState.helperConnected ? .blue : .secondary)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("可选本地 root 后台助手 (NoSnitchHelper)")
                                .font(.subheadline.weight(.semibold))
                            statusPill(
                                ok: appState.helperConnected,
                                okText: appState.helperSystemTCCReadable ? "已连接 · 系统级 TCC 已就绪" : "已连接（需给助手授 FDA）",
                                offText: appState.helperInstalled ? "已安装未连接" : "未安装（用户态运行）"
                            )
                        }
                        Text("单向只读遥测守护进程（LaunchDaemon，以低优先级 E-Core 模式运行），不接受任何控制指令。安装后可额外捕获系统级 TCC.db（录屏、完全磁盘访问、辅助功能、输入监控）及更完整的系统日志。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    HStack(spacing: 8) {
                        if appState.helperInstalled {
                            Button("卸载助手", role: .destructive) {
                                appState.uninstallHelper()
                            }
                            .controlSize(.small)
                        } else {
                            Button("一键安装助手") {
                                appState.installHelper()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                }

                Divider()

                // Apple Silicon & Unified Log diagnostics
                HStack(spacing: 16) {
                    Label("处理器：\(appState.cpuBrand)（原生 arm64 · .utility E-Core 调度）", systemImage: "cpu")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Label(
                        appState.unifiedLogRunning || appState.helperConnected
                            ? "统一日志流运行中"
                            : (appState.unifiedLogError ?? "统一日志流待启动"),
                        systemImage: appState.unifiedLogRunning || appState.helperConnected ? "waveform.circle.fill" : "exclamationmark.triangle"
                    )
                    .font(.caption)
                    .foregroundStyle(appState.unifiedLogRunning || appState.helperConnected ? .green : .orange)
                }
            }
            .padding(8)
        } label: {
            Label("系统权限与采集引擎", systemImage: "lock.shield")
                .font(.headline)
        }
    }

    // MARK: - 2. Notification Rules

    private var notificationRulesSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("启用 macOS 桌面告警通知", isOn: Binding(
                    get: { appState.settings.notificationsEnabled },
                    set: {
                        appState.settings.notificationsEnabled = $0
                        appState.saveSettings()
                    }
                ))

                Toggle("检测到应用新增、修改或撤销 TCC 授权时立即通知", isOn: Binding(
                    get: { appState.settings.notifyOnGrantChanges },
                    set: {
                        appState.settings.notifyOnGrantChanges = $0
                        appState.saveSettings()
                    }
                ))
                .disabled(!appState.settings.notificationsEnabled)

                Divider()

                Text("触发桌面通知的敏感权限类型：")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                FlowLayout(spacing: 8) {
                    ForEach(alertCategories) { category in
                        let enabled = appState.settings.notifiedCategories.contains(category)
                        Button {
                            appState.toggleNotifiedCategory(category)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                                    .font(.caption)
                                Image(systemName: category.sfSymbol)
                                    .font(.caption2)
                                Text(category.displayName)
                                    .font(.caption.weight(.medium))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .foregroundStyle(enabled ? Color.white : .primary)
                            .background(enabled ? category.tintColor : Color.secondary.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(!appState.settings.notificationsEnabled)
                        .opacity(appState.settings.notificationsEnabled ? 1 : 0.45)
                    }
                }
            }
            .padding(8)
        } label: {
            Label("告警与通知规则", systemImage: "bell.badge")
                .font(.headline)
        }
    }

    // MARK: - 3. Per-App Allowlist

    private var allowlistSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("加入白名单的应用仍会正常记入历史时间线，但不会弹出桌面通知打扰。")
                    .font(.caption)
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
                    Text("当前没有静默应用。你也可以在时间线详情栏中一键将任意应用加入白名单。")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 4)
                } else {
                    VStack(spacing: 6) {
                        ForEach(Array(appState.settings.mutedBundleIDs).sorted(), id: \.self) { bundleID in
                            HStack {
                                AppIconView(bundleID: bundleID, path: nil, size: 20)
                                Text(bundleID)
                                    .font(.caption.monospaced())
                                Spacer()
                                Button("移除") {
                                    appState.toggleMute(bundleID: bundleID)
                                }
                                .controlSize(.mini)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            }
            .padding(8)
        } label: {
            Label("通知白名单（静默应用）", systemImage: "bell.slash")
                .font(.headline)
        }
    }

    // MARK: - 4. Local Storage & Launch at Login

    private var storageAndSystemSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("开机登录时自动启动 No Snitch", isOn: Binding(
                    get: { appState.settings.launchAtLogin },
                    set: { appState.updateLaunchAtLogin($0) }
                ))

                Divider()

                HStack {
                    Text("本地历史保留周期")
                        .font(.subheadline)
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
                    .frame(width: 140)

                    Button("立即清理过期数据") {
                        appState.pruneNow()
                    }
                    .controlSize(.small)
                }

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本地 SQLite WAL 数据库（零网络上传）")
                            .font(.caption.weight(.medium))
                        Text(appState.databasePathDisplay)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    Text("\(appState.totalEventCount) 条记录 · \(TimeFormatters.formatBytes(appState.databaseSizeBytes))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(8)
        } label: {
            Label("数据存储与运行偏好", systemImage: "externaldrive.fill")
                .font(.headline)
        }
    }

    private func statusPill(ok: Bool, okText: String, offText: String) -> some View {
        Text(ok ? okText : offText)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .foregroundStyle(ok ? Color.green : Color.orange)
            .background((ok ? Color.green : Color.orange).opacity(0.14), in: Capsule())
    }
}
