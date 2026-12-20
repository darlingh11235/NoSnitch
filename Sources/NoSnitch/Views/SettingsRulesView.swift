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
            VStack(alignment: .leading, spacing: 18) {
                pageHeader
                engineAndPermissionsSection
                notificationRulesSection
                allowlistSection
                storageAndSystemSection
            }
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
    }

    private var pageHeader: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("规则与系统采集设置")
                .font(.system(size: 22, weight: .bold, design: .rounded))
            Text("配置采集引擎权限边界、桌面实时通知策略、应用静默白名单与本地 SQLite 归档周期")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 1. System Permissions & Optional Privileged Helper

    private var engineAndPermissionsSection: some View {
        GlassBentoCard(cornerRadius: 18, padding: 18) {
            VStack(alignment: .leading, spacing: 16) {
                sectionHeader(title: "系统权限与采集引擎健康舱", symbol: "lock.shield.fill", tint: .nsCyan)

                // Full Disk Access Card
                HStack(alignment: .center, spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill((appState.hasFullDiskAccess ? Color.nsEmerald : Color.nsAmber).opacity(0.15))
                            .frame(width: 44, height: 44)
                        Image(systemName: appState.hasFullDiskAccess ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(appState.hasFullDiskAccess ? Color.nsEmerald : Color.nsAmber)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("完全磁盘访问权限 (Full Disk Access)")
                                .font(.system(size: 13.5, weight: .bold))
                            statusCapsule(
                                ok: appState.hasFullDiskAccess,
                                okText: "已授予 · TCC 只读就绪",
                                offText: "未授予"
                            )
                        }
                        Text("只读监控 ~/Library/Application Support/com.apple.TCC/TCC.db，构建二维权限矩阵与捕获授权篡改。全程保持 macOS SIP 开启。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 12)

                    HStack(spacing: 8) {
                        Button("打开系统设置") {
                            SystemIntegrationService.shared.openFullDiskAccessSettings()
                        }
                        .controlSize(.small)
                        .liquidGlassButton(prominent: !appState.hasFullDiskAccess)

                        Button("重新检测") {
                            appState.refreshSystemDiagnostics()
                        }
                        .controlSize(.small)
                        .liquidGlassButton()
                    }
                }
                .padding(12)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 13, style: .continuous))

                // Optional Privileged LaunchDaemon Helper Card
                HStack(alignment: .center, spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill((appState.helperConnected ? Color.nsCyan : Color.secondary).opacity(0.15))
                            .frame(width: 44, height: 44)
                        Image(systemName: appState.helperConnected ? "bolt.shield.fill" : "shield.lefthalf.filled")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(appState.helperConnected ? Color.nsCyan : .secondary)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("可选本地 Root 遥测守护助手 (NoSnitchHelper)")
                                .font(.system(size: 13.5, weight: .bold))
                            statusCapsule(
                                ok: appState.helperConnected,
                                okText: appState.helperSystemTCCReadable ? "已连接 · 系统级 TCC 就绪" : "已连接（需给助手授 FDA）",
                                offText: appState.helperInstalled ? "已安装待连接" : "未安装（用户态运行）",
                                okTint: .nsCyan,
                                offTint: .secondary
                            )
                        }
                        Text("单向只读 Unix Socket 守护进程（不接收任何外部控制指令）。安装后可额外读取系统级 TCC.db（录屏、全盘访问、辅助功能、输入监控）与全局统一日志。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 12)

                    if appState.helperInstalled {
                        Button("卸载助手", role: .destructive) {
                            appState.uninstallHelper()
                        }
                        .controlSize(.small)
                        .liquidGlassButton()
                    } else {
                        Button("一键安装助手") {
                            appState.installHelper()
                        }
                        .controlSize(.small)
                        .liquidGlassButton(prominent: true)
                    }
                }
                .padding(12)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 13, style: .continuous))

                // Engine Diagnostics Strip
                HStack(spacing: 14) {
                    HStack(spacing: 6) {
                        Image(systemName: "cpu.fill")
                            .foregroundStyle(Color.nsCyan)
                        Text("芯片架构：\(appState.cpuBrand)（原生 arm64 · .utility 能效核低功耗调度）")
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)

                    Spacer()

                    HStack(spacing: 6) {
                        if appState.unifiedLogRunning || appState.helperConnected {
                            LivePulseDot(color: .nsEmerald, size: 6)
                        } else {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(Color.nsAmber)
                        }
                        Text(
                            appState.unifiedLogRunning || appState.helperConnected
                                ? "Unified Log 实时流运行中"
                                : (appState.unifiedLogError ?? "Unified Log 待启动")
                        )
                    }
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(appState.unifiedLogRunning || appState.helperConnected ? Color.nsEmerald : Color.nsAmber)
                }
                .padding(.horizontal, 4)
            }
        }
    }

    // MARK: - 2. Notification Rules

    private var notificationRulesSection: some View {
        GlassBentoCard(cornerRadius: 18, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    sectionHeader(title: "桌面告警与通知规则", symbol: "bell.badge.fill", tint: .nsAmber)
                    Spacer()
                    if appState.settings.notificationsEnabled {
                        HStack(spacing: 6) {
                            Button("高敏推荐预设") {
                                appState.applyHighRiskNotificationPreset()
                            }
                            .controlSize(.mini)
                            .liquidGlassButton()

                            Button("全选类别") {
                                appState.applyAllCategoriesNotificationPreset(from: alertCategories)
                            }
                            .controlSize(.mini)
                            .liquidGlassButton()
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Toggle("启用 macOS 桌面实时告警通知", isOn: Binding(
                        get: { appState.settings.notificationsEnabled },
                        set: {
                            appState.settings.notificationsEnabled = $0
                            appState.saveSettings()
                        }
                    ))
                    .font(.system(size: 13, weight: .medium))

                    Toggle("检测到应用新增、修改或撤销 TCC 授权时立即推送通知", isOn: Binding(
                        get: { appState.settings.notifyOnGrantChanges },
                        set: {
                            appState.settings.notifyOnGrantChanges = $0
                            appState.saveSettings()
                        }
                    ))
                    .font(.system(size: 13, weight: .medium))
                    .disabled(!appState.settings.notificationsEnabled)
                }

                Divider()
                    .opacity(0.45)

                Text("触发桌面弹窗告警的敏感权限类型（点击切换开关）：")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                FlowLayout(spacing: 8) {
                    ForEach(alertCategories) { category in
                        let enabled = appState.settings.notifiedCategories.contains(category)
                        Button {
                            appState.toggleNotifiedCategory(category)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 11, weight: .semibold))
                                Image(systemName: category.sfSymbol)
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text(category.displayName)
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .foregroundStyle(enabled ? .white : .primary)
                            .background(
                                enabled
                                    ? AnyShapeStyle(category.tintColor.gradient)
                                    : AnyShapeStyle(Color.primary.opacity(0.055)),
                                in: Capsule()
                            )
                            .shadow(color: enabled ? category.tintColor.opacity(0.25) : .clear, radius: 4, y: 2)
                        }
                        .buttonStyle(.plain)
                        .disabled(!appState.settings.notificationsEnabled)
                        .opacity(appState.settings.notificationsEnabled ? 1 : 0.45)
                    }
                }
            }
        }
    }

    // MARK: - 3. Per-App Allowlist (Mute Notifications)

    private var allowlistSection: some View {
        let candidateApps = appState.appSummaries.filter {
            !$0.isSystemProcess && !appState.settings.mutedBundleIDs.contains($0.bundleID)
        }

        return GlassBentoCard(cornerRadius: 18, padding: 18) {
            VStack(alignment: .leading, spacing: 13) {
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
                            Label("从已发现应用中选择…", systemImage: "plus.app")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .menuStyle(.borderedButton)
                        .controlSize(.small)
                    }
                }

                Text("加入白名单的应用仍会如实记入审计时间线与趋势图表，但不会弹出桌面告警通知打扰日常会议或工作。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    HStack(spacing: 7) {
                        Image(systemName: "shippingbox")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        TextField("手动输入应用 Bundle ID（例如 us.zoom.xos 或 com.tencent.meeting）", text: $manualMuteBundleID)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.primary.opacity(0.045), in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                    )

                    Button("加入白名单") {
                        let trimmed = manualMuteBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        if !appState.settings.mutedBundleIDs.contains(trimmed) {
                            appState.toggleMute(bundleID: trimmed)
                        }
                        manualMuteBundleID = ""
                    }
                    .controlSize(.small)
                    .liquidGlassButton(prominent: true)
                    .disabled(manualMuteBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if appState.settings.mutedBundleIDs.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(.tertiary)
                        Text("当前没有静默应用。你也可以在菜单栏、时间线或权限矩阵中一键静默任意应用。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 4)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 420), spacing: 8)], spacing: 8) {
                        ForEach(Array(appState.settings.mutedBundleIDs).sorted(), id: \.self) { bundleID in
                            let knownSummary = appState.appSummaries.first { $0.bundleID == bundleID }
                            HStack(spacing: 9) {
                                AppIconView(bundleID: bundleID, path: knownSummary?.appPath, size: 24)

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
                                .liquidGlassButton()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
            }
        }
    }

    // MARK: - 4. Local Storage & Launch at Login

    private var storageAndSystemSection: some View {
        GlassBentoCard(cornerRadius: 18, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                sectionHeader(title: "本地数据库存储与启动偏好", symbol: "externaldrive.fill.badge.checkmark", tint: .nsEmerald)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("登录 macOS 时自动在菜单栏启动 No Snitch")
                            .font(.system(size: 13, weight: .semibold))
                        Text("通过用户级 LaunchAgent 轻量驻留菜单栏，无需手动打开应用")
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
                    .opacity(0.45)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("历史记录滚动保留周期")
                            .font(.system(size: 13, weight: .semibold))
                        Text("超过保留周期的旧审计记录将自动从本地 SQLite 数据库清理")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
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
                    .liquidGlassButton()
                }

                // Database Telemetry Pod
                HStack(spacing: 12) {
                    Image(systemName: "cylinder.split.1x2.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(Color.nsEmerald)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("纯本地 SQLite WAL 审计存储（零云端同步 · 零遥测）")
                            .font(.system(size: 12, weight: .semibold))
                        Text(appState.databasePathDisplay)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(appState.totalEventCount) 条事件")
                            .font(.system(size: 12, weight: .bold).monospacedDigit())
                        Text(TimeFormatters.formatBytes(appState.databaseSizeBytes))
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    GlassIconActionButton(symbol: "folder.fill", helpText: "在访达中定位数据库文件") {
                        let url = URL(fileURLWithPath: appState.databasePathDisplay)
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
                .padding(12)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private func sectionHeader(title: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(tint.opacity(0.16))
                    .frame(width: 26, height: 26)
                Image(systemName: symbol)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(tint)
            }
            Text(title)
                .font(.system(size: 15, weight: .bold))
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
            .font(.system(size: 10.5, weight: .bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 2.5)
            .foregroundStyle(color)
            .background(color.opacity(0.14), in: Capsule())
    }
}
