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
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .scrollContentBackground(.hidden)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .safeAreaBar(edge: .top) {
            floatingSettingsHeader
                .frame(maxWidth: 860)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.top, 36)
                .padding(.bottom, 6)
        }
    }

    private var floatingSettingsHeader: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 12) {
                HStack(spacing: 10) {
                    Text("规则与系统采集设置")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)

                    statusCapsule(
                        ok: appState.hasFullDiskAccess,
                        okText: "FDA 已就绪",
                        offText: "FDA 待授权"
                    )
                }
                .padding(.horizontal, 15)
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
        LiquidCard(cornerRadius: 20, padding: 18, density: .clear) {
            VStack(alignment: .leading, spacing: 15) {
                sectionHeader(title: "系统权限与采集引擎状态", symbol: "lock.shield.fill", tint: .nsCyan)

                // Full Disk Access Card
                HStack(alignment: .center, spacing: 14) {
                    let fdaColor: Color = appState.hasFullDiskAccess ? .nsEmerald : .nsAmber
                    Image(systemName: appState.hasFullDiskAccess ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(fdaColor)
                        .frame(width: 42, height: 42)
                        .background(fdaColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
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
                            .foregroundStyle(.white.opacity(0.62))
                    }

                    Spacer(minLength: 12)

                    Button("打开系统设置") {
                        SystemIntegrationService.shared.openFullDiskAccessSettings()
                    }
                    .controlSize(.small)
                    .buttonStyle(.glass)
                }
                .padding(12)
                .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 13, style: .continuous))

                // Optional Privileged Helper Card
                HStack(alignment: .center, spacing: 14) {
                    let helperColor: Color = appState.helperConnected ? .nsCyan : .white.opacity(0.6)
                    Image(systemName: appState.helperConnected ? "bolt.shield.fill" : "shield.lefthalf.filled")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(helperColor)
                        .frame(width: 42, height: 42)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text("可选本地 Root 遥测守护助手 (NoSnitchHelper)")
                                .font(.system(size: 13.5, weight: .bold))
                            statusCapsule(
                                ok: appState.helperConnected,
                                okText: appState.helperSystemTCCReadable ? "已连接 · 系统级 TCC 就绪" : "已连接（需授 FDA）",
                                offText: appState.helperInstalled ? "已安装待连接" : "未安装（用户态运行）",
                                okTint: .nsCyan,
                                offTint: .white.opacity(0.6)
                            )
                        }
                        Text("单向只读 Unix Socket 守护进程（不接收任何外部控制指令）。安装后可额外读取系统级 TCC.db（录屏、全盘访问、辅助功能、输入监控）与全局统一日志。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.62))
                    }

                    Spacer(minLength: 12)

                    if appState.helperInstalled {
                        Button(appState.isManagingHelper ? "正在卸载…" : "卸载助手", role: .destructive) {
                            appState.uninstallHelper()
                        }
                        .controlSize(.small)
                        .buttonStyle(.glass)
                        .disabled(appState.isManagingHelper)
                    } else {
                        Button(appState.isManagingHelper ? "等待授权…" : "一键安装助手") {
                            appState.installHelper()
                        }
                        .controlSize(.small)
                        .buttonStyle(.glass)
                        .disabled(appState.isManagingHelper)
                    }
                }
                .padding(12)
                .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 13, style: .continuous))

                HStack(spacing: 12) {
                    Label("\(appState.cpuBrand)（原生 macOS 26 arm64 · .utility 能效核调度）", systemImage: "cpu")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.58))
                    Spacer()
                    HStack(spacing: 6) {
                        if appState.unifiedLogRunning || appState.helperConnected {
                            LivePulseDot(color: .nsEmerald, size: 6)
                        } else {
                            Circle()
                                .fill(Color.nsAmber)
                                .frame(width: 6, height: 6)
                        }
                        Text(
                            appState.unifiedLogRunning || appState.helperConnected
                                ? "Unified Log 实时流运行中"
                                : (appState.unifiedLogError ?? "Unified Log 待机")
                        )
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(appState.unifiedLogRunning || appState.helperConnected ? Color.nsEmerald : Color.nsAmber)
                    }
                }
            }
        }
    }

    // MARK: - 2. Notification Rules

    private var notificationRulesSection: some View {
        LiquidCard(cornerRadius: 20, padding: 18, density: .clear) {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    sectionHeader(title: "桌面告警与通知策略", symbol: "bell.badge.fill", tint: .nsAmber)
                    Spacer()
                    if appState.settings.notificationsEnabled {
                        HStack(spacing: 6) {
                            Button("高敏推荐预设") {
                                withAnimation(.bouncy(duration: 0.32)) {
                                    appState.applyHighRiskNotificationPreset()
                                }
                            }
                            .controlSize(.small)
                            .buttonStyle(.glass)

                            Button("全选类别") {
                                withAnimation(.bouncy(duration: 0.32)) {
                                    appState.applyAllCategoriesNotificationPreset(from: alertCategories)
                                }
                            }
                            .controlSize(.small)
                            .buttonStyle(.glass)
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
                    .overlay(Color.white.opacity(0.10))

                Text("触发桌面弹窗告警的敏感权限类型（点击切换）：")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.62))

                FlowLayout(spacing: 8) {
                    ForEach(alertCategories) { category in
                        let enabled = appState.settings.notifiedCategories.contains(category)
                        Button {
                            withAnimation(.bouncy(duration: 0.28)) {
                                appState.toggleNotifiedCategory(category)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 11))
                                Image(systemName: category.sfSymbol)
                                    .font(.system(size: 10.5))
                                Text(category.displayName)
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .foregroundStyle(enabled ? category.tintColor : .white.opacity(0.55))
                            .background(
                                enabled ? category.tintColor.opacity(0.18) : Color.white.opacity(0.06),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(enabled ? category.tintColor.opacity(0.45) : Color.white.opacity(0.10), lineWidth: 0.85)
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

        return LiquidCard(cornerRadius: 20, padding: 18, density: .clear) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    sectionHeader(title: "通知白名单（静默指定应用）", symbol: "bell.slash.fill", tint: .nsViolet)
                    Spacer()
                    if !candidateApps.isEmpty {
                        Menu {
                            ForEach(candidateApps.prefix(25)) { summary in
                                Button("\(summary.appName) (\(summary.bundleID))") {
                                    withAnimation(.bouncy(duration: 0.32)) {
                                        appState.toggleMute(bundleID: summary.bundleID)
                                    }
                                }
                            }
                        } label: {
                            Label("从已发现应用中选择", systemImage: "plus.app")
                                .font(.system(size: 11.5))
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                    }
                }

                Text("白名单内的应用仍会记入审计时间线与趋势图表，但不会弹出桌面告警打扰日常会议或工作。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.62))

                HStack(spacing: 10) {
                    HStack(spacing: 7) {
                        Image(systemName: "shippingbox")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.55))
                        TextField("输入要静默的 Bundle ID（如 us.zoom.xos）", text: $manualMuteBundleID)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7.5)
                    .background(Color.white.opacity(0.06), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))

                    Button("加入白名单") {
                        let trimmed = manualMuteBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        if !appState.settings.mutedBundleIDs.contains(trimmed) {
                            withAnimation(.bouncy(duration: 0.32)) {
                                appState.toggleMute(bundleID: trimmed)
                            }
                        }
                        manualMuteBundleID = ""
                    }
                    .controlSize(.small)
                    .buttonStyle(.glass)
                    .disabled(manualMuteBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if appState.settings.mutedBundleIDs.isEmpty {
                    Text("当前没有静默应用。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.42))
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
                                        .foregroundStyle(.white.opacity(0.55))
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button("移除") {
                                    withAnimation(.bouncy(duration: 0.30)) {
                                        appState.toggleMute(bundleID: bundleID)
                                    }
                                }
                                .controlSize(.mini)
                                .buttonStyle(.glass)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6.5)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
            }
        }
    }

    // MARK: - 4. Storage & Launch Preferences

    private var storageAndSystemSection: some View {
        LiquidCard(cornerRadius: 20, padding: 18, density: .clear) {
            VStack(alignment: .leading, spacing: 13) {
                sectionHeader(title: "本地数据库存储与启动偏好", symbol: "externaldrive.fill.badge.checkmark", tint: .nsEmerald)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("登录 macOS 时自动在菜单栏启动 No Snitch")
                            .font(.system(size: 13, weight: .semibold))
                        Text("通过用户级 LaunchAgent 静默驻留菜单栏")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.60))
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
                    .overlay(Color.white.opacity(0.10))

                HStack {
                    Text("历史记录滚动保留周期")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Menu {
                        ForEach([30, 90, 180, 365], id: \.self) { days in
                            Button {
                                appState.updateRetentionDays(days)
                            } label: {
                                let txt = days == 90 ? "90 天（推荐）" : "\(days) 天"
                                if appState.settings.retentionDays == days {
                                    Label(txt, systemImage: "checkmark")
                                } else {
                                    Text(txt)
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

                HStack(spacing: 11) {
                    Image(systemName: "cylinder.split.1x2.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(Color.nsEmerald)
                        .frame(width: 34, height: 34)
                        .background(Color.nsEmerald.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("纯本地 SQLite WAL 审计存储（零云端同步 · 零遥测）")
                            .font(.system(size: 12, weight: .semibold))
                        Text(appState.databasePathDisplay)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.55))
                            .textSelection(.enabled)
                    }
                    Spacer()
                    Text("\(appState.totalEventCount) 条 · \(TimeFormatters.formatBytes(appState.databaseSizeBytes))")
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.75))

                    Button {
                        let url = URL(fileURLWithPath: appState.databasePathDisplay)
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } label: {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                }
                .padding(12)
                .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
        }
    }

    private func sectionHeader(title: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(title)
                .font(.system(size: 14.5, weight: .bold))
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
            .background(color.opacity(0.16), in: Capsule())
    }
}
