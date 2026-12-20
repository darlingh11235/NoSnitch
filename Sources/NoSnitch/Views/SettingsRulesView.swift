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
                engineAndPermissionsSection
                notificationRulesSection
                allowlistSection
                storageAndSystemSection
            }
            .frame(maxWidth: 880, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .scrollContentBackground(.hidden)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .safeAreaBar(edge: .top) {
            floatingSettingsHeader
                .frame(maxWidth: 880)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
                .padding(.top, 10)
                .padding(.bottom, 8)
        }
    }

    // MARK: - Floating Liquid Glass Refraction Bar

    private var floatingSettingsHeader: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 12) {
                HStack(spacing: 10) {
                    Text("规则与系统采集设置")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                    EngineTelemetryChip(
                        active: appState.hasFullDiskAccess,
                        label: appState.hasFullDiskAccess ? "FDA 就绪" : "FDA 待授权",
                        activeColor: .nsEmerald
                    )
                    EngineTelemetryChip(
                        active: appState.helperConnected,
                        label: appState.helperConnected ? "Root 守护" : "用户态",
                        activeColor: .nsCyan
                    )
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .glassEffect(.regular, in: Capsule())

                Spacer()

                Button {
                    appState.refreshSystemDiagnostics()
                } label: {
                    Label("重新检测权限", systemImage: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.glass)
            }
        }
    }

    // MARK: - 1. System Permissions & Optional Privileged Helper

    private var engineAndPermissionsSection: some View {
        GlassBentoCard(cornerRadius: 20, padding: 18, prominence: .clear) {
            VStack(alignment: .leading, spacing: 16) {
                sectionHeader(title: "系统权限与采集引擎健康舱", symbol: "lock.shield.fill", tint: .nsCyan)

                // Full Disk Access Card
                HStack(alignment: .center, spacing: 14) {
                    let fdaColor: Color = appState.hasFullDiskAccess ? .nsEmerald : .nsAmber
                    Image(systemName: appState.hasFullDiskAccess ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(fdaColor)
                        .frame(width: 44, height: 44)
                        .glassEffect(
                            .clear.tint(fdaColor.opacity(0.24)),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )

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
                        if appState.hasFullDiskAccess {
                            Button("打开系统设置") {
                                SystemIntegrationService.shared.openFullDiskAccessSettings()
                            }
                            .controlSize(.small)
                            .buttonStyle(.glass)
                        } else {
                            Button("打开系统设置") {
                                SystemIntegrationService.shared.openFullDiskAccessSettings()
                            }
                            .controlSize(.small)
                            .buttonStyle(.glassProminent)
                        }
                    }
                }
                .padding(12)
                .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                // Optional Privileged LaunchDaemon Helper Card
                HStack(alignment: .center, spacing: 14) {
                    let helperColor: Color = appState.helperConnected ? .nsCyan : .secondary
                    Image(systemName: appState.helperConnected ? "bolt.shield.fill" : "shield.lefthalf.filled")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(helperColor)
                        .frame(width: 44, height: 44)
                        .glassEffect(
                            .clear.tint(appState.helperConnected ? Color.nsCyan.opacity(0.24) : nil),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )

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
                        .buttonStyle(.glass)
                    } else {
                        Button("一键安装助手") {
                            appState.installHelper()
                        }
                        .controlSize(.small)
                        .buttonStyle(.glassProminent)
                    }
                }
                .padding(12)
                .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                // Engine Diagnostics Strip
                HStack(spacing: 14) {
                    HStack(spacing: 6) {
                        Image(systemName: "cpu.fill")
                            .foregroundStyle(Color.nsCyan)
                        Text("芯片架构：\(appState.cpuBrand)（原生 macOS 26 arm64 · .utility 能效核低功耗调度）")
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
        GlassBentoCard(cornerRadius: 20, padding: 18, prominence: .clear) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    sectionHeader(title: "桌面告警与通知规则", symbol: "bell.badge.fill", tint: .nsAmber)
                    Spacer()
                    if appState.settings.notificationsEnabled {
                        GlassEffectContainer(spacing: 6) {
                            HStack(spacing: 6) {
                                Button("高敏推荐预设") {
                                    withAnimation(.bouncy(duration: 0.34)) {
                                        appState.applyHighRiskNotificationPreset()
                                    }
                                }
                                .controlSize(.small)
                                .buttonStyle(.glass)

                                Button("全选类别") {
                                    withAnimation(.bouncy(duration: 0.34)) {
                                        appState.applyAllCategoriesNotificationPreset(from: alertCategories)
                                    }
                                }
                                .controlSize(.small)
                                .buttonStyle(.glass)
                            }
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
                    .opacity(0.35)

                Text("触发桌面弹窗告警的敏感权限类型（点击液态胶囊切换开关）：")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                GlassEffectContainer(spacing: 8) {
                    FlowLayout(spacing: 8) {
                        ForEach(alertCategories) { category in
                            let enabled = appState.settings.notifiedCategories.contains(category)
                            Button {
                                withAnimation(.bouncy(duration: 0.32, extraBounce: 0.08)) {
                                    appState.toggleNotifiedCategory(category)
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 11, weight: .semibold))
                                        .contentTransition(.symbolEffect(.replace))
                                    Image(systemName: category.sfSymbol)
                                        .font(.system(size: 10.5, weight: .semibold))
                                    Text(category.displayName)
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .padding(.horizontal, 11.5)
                                .padding(.vertical, 6.5)
                                .foregroundStyle(enabled ? category.tintColor : .secondary)
                                .glassEffect(
                                    enabled
                                        ? .regular.tint(category.tintColor.opacity(0.30)).interactive()
                                        : .clear.interactive(),
                                    in: Capsule()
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
    }

    // MARK: - 3. Per-App Allowlist

    private var allowlistSection: some View {
        let candidateApps = appState.appSummaries.filter {
            !$0.isSystemProcess && !appState.settings.mutedBundleIDs.contains($0.bundleID)
        }

        return GlassBentoCard(cornerRadius: 20, padding: 18, prominence: .clear) {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    sectionHeader(title: "通知白名单（静默指定应用）", symbol: "bell.slash.fill", tint: .nsViolet)
                    Spacer()
                    if !candidateApps.isEmpty {
                        Menu {
                            ForEach(candidateApps.prefix(25)) { summary in
                                Button("\(summary.appName) (\(summary.bundleID))") {
                                    withAnimation(.bouncy(duration: 0.34)) {
                                        appState.toggleMute(bundleID: summary.bundleID)
                                    }
                                }
                            }
                        } label: {
                            Label("从已发现应用中选择…", systemImage: "plus.app")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .buttonStyle(.glass)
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
                    .padding(.vertical, 7.5)
                    .glassEffect(.clear.interactive(), in: Capsule())

                    Button("加入白名单") {
                        let trimmed = manualMuteBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        if !appState.settings.mutedBundleIDs.contains(trimmed) {
                            withAnimation(.bouncy(duration: 0.34)) {
                                appState.toggleMute(bundleID: trimmed)
                            }
                        }
                        manualMuteBundleID = ""
                    }
                    .controlSize(.small)
                    .buttonStyle(.glassProminent)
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
                    GlassEffectContainer(spacing: 8) {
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
                                        withAnimation(.bouncy(duration: 0.32)) {
                                            appState.toggleMute(bundleID: bundleID)
                                        }
                                    }
                                    .controlSize(.mini)
                                    .buttonStyle(.glass)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                .glassEffectTransition(.materialize)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 4. Local Storage & Launch at Login

    private var storageAndSystemSection: some View {
        GlassBentoCard(cornerRadius: 20, padding: 18, prominence: .clear) {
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
                    .opacity(0.35)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("历史记录滚动保留周期")
                            .font(.system(size: 13, weight: .semibold))
                        Text("超过保留周期的旧审计记录将自动从本地 SQLite 数据库清理")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Menu {
                        ForEach([30, 90, 180, 365], id: \.self) { days in
                            Button {
                                appState.updateRetentionDays(days)
                            } label: {
                                let labelText = days == 90 ? "90 天（推荐）" : "\(days) 天"
                                if appState.settings.retentionDays == days {
                                    Label(labelText, systemImage: "checkmark")
                                } else {
                                    Text(labelText)
                                }
                            }
                        }
                    } label: {
                        Text(appState.settings.retentionDays == 90 ? "90 天（推荐）" : "\(appState.settings.retentionDays) 天")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.glass)

                    Button("立即清理过期数据") {
                        appState.pruneNow()
                    }
                    .controlSize(.small)
                    .buttonStyle(.glass)
                }

                HStack(spacing: 12) {
                    Image(systemName: "cylinder.split.1x2.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(Color.nsEmerald)
                        .frame(width: 38, height: 38)
                        .glassEffect(.clear.tint(Color.nsEmerald.opacity(0.24)), in: Circle())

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
                .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    private func sectionHeader(title: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .glassEffect(.clear.tint(tint.opacity(0.26)), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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
            .padding(.horizontal, 8.5)
            .padding(.vertical, 2.5)
            .foregroundStyle(color)
            .glassEffect(.clear.tint(color.opacity(0.24)), in: Capsule())
    }
}
