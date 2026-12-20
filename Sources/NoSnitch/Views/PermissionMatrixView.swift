import NoSnitchCore
import SwiftUI

struct PermissionMatrixView: View {
    @Bindable var appState: AppState

    /// Core high-signal columns displayed in the 2D Cross-Matrix table.
    private let matrixColumns: [PermissionCategory] = [
        .camera,
        .microphone,
        .screenRecording,
        .location,
        .fullDiskAccess,
        .accessibility,
        .inputMonitoring,
        .filesAndFolders,
        .photos,
        .contacts,
        .automation,
    ]

    var body: some View {
        VStack(spacing: 0) {
            matrixHeaderPod
                .padding(.horizontal, 22)
                .padding(.top, 16)
                .padding(.bottom, 12)

            if !appState.hasFullDiskAccess && appState.appSummaries.isEmpty {
                fdaPromptEmptyState
            } else if appState.filteredAppSummaries.isEmpty {
                emptyFilteredState
            } else {
                HStack(spacing: 0) {
                    Group {
                        switch appState.matrixMode {
                        case .crossGrid:
                            crossMatrixTableCanvas
                        case .cards:
                            privacyCardsGridCanvas
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if let summary = appState.selectedAppSummary {
                        appPrivacyDrawer(summary)
                            .frame(width: 348)
                            .padding(.vertical, 8)
                            .padding(.trailing, 18)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .animation(.spring(response: 0.30, dampingFraction: 0.86), value: appState.selectedAppSummary?.id)
            }
        }
    }

    // MARK: - 1. Floating Liquid Glass Control Header

    private var matrixHeaderPod: some View {
        GlassBentoCard(cornerRadius: 18, padding: 14, useNativeLiquidGlass: true) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("应用权限全景矩阵")
                            .font(.system(size: 16, weight: .bold))
                        Text("共盘点 \(appState.appSummaries.count) 个应用档案 · \(appState.highRiskGrantedAppsCount) 个持有高敏感硬件或全盘授权")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    // Dual-Mode Switcher (2D Cross-Grid vs App Privacy Cards)
                    LiquidGlassContainer(spacing: 6) {
                        HStack(spacing: 3) {
                            ForEach(MatrixViewMode.allCases) { mode in
                                let selected = appState.matrixMode == mode
                                Button {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                        appState.matrixMode = mode
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: mode.sfSymbol)
                                            .font(.system(size: 11, weight: .semibold))
                                        Text(mode.rawValue)
                                            .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .foregroundStyle(selected ? Color.primary : Color.secondary)
                                    .background(
                                        selected ? Color.accentColor.opacity(0.20) : Color.clear,
                                        in: Capsule()
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                        .liquidGlass(in: Capsule(), interactive: true)
                    }
                }

                HStack(spacing: 10) {
                    // Search Field
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                        TextField("搜索应用名、Bundle ID 或权限类型…", text: $appState.matrixSearchText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5))
                        if !appState.matrixSearchText.isEmpty {
                            Button {
                                appState.matrixSearchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6.5)
                    .background(Color.primary.opacity(0.045), in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                    )
                    .frame(maxWidth: 320)

                    // Scope Filter Pills
                    HStack(spacing: 6) {
                        ForEach(MatrixFilterScope.allCases) { scope in
                            let selected = appState.matrixFilterScope == scope
                            Button {
                                appState.matrixFilterScope = scope
                            } label: {
                                Text(scope.rawValue)
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .foregroundStyle(selected ? .white : .primary)
                                    .background(
                                        selected
                                            ? AnyShapeStyle(Color.accentColor.gradient)
                                            : AnyShapeStyle(Color.primary.opacity(0.05)),
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Spacer()

                    Button {
                        appState.showSystemProcesses.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: appState.showSystemProcesses ? "cpu.fill" : "cpu")
                                .font(.system(size: 10.5))
                            Text("系统进程")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
                        .foregroundStyle(appState.showSystemProcesses ? Color.nsCyan : .secondary)
                        .background(
                            appState.showSystemProcesses ? Color.nsCyan.opacity(0.16) : Color.primary.opacity(0.045),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        appState.refreshSystemDiagnostics()
                        Task { await appState.reloadAppSummaries() }
                    } label: {
                        Label("刷新快照", systemImage: "arrow.clockwise")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .controlSize(.small)
                    .liquidGlassButton()
                }
            }
        }
    }

    // MARK: - 2A. True 2D Cross-Matrix Grid (Apps × Core Permissions)

    private var crossMatrixTableCanvas: some View {
        ScrollView([.horizontal, .vertical]) {
            VStack(alignment: .leading, spacing: 8) {
                // Sticky-style Column Header Card
                HStack(spacing: 0) {
                    Text("应用 / Bundle ID")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 224, alignment: .leading)
                        .padding(.leading, 14)

                    ForEach(matrixColumns) { col in
                        Button {
                            SystemIntegrationService.shared.openSystemSettings(for: col)
                        } label: {
                            VStack(spacing: 4) {
                                ZStack {
                                    Circle()
                                        .fill(col.tintColor.opacity(0.15))
                                        .frame(width: 24, height: 24)
                                    Image(systemName: col.sfSymbol)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(col.tintColor)
                                }
                                Text(col.shortMatrixTitle)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(width: 58)
                        }
                        .buttonStyle(.plain)
                        .help("点击打开「\(col.displayName)」系统隐私设置")
                    }

                    Text("最近调用")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 104, alignment: .trailing)
                        .padding(.trailing, 14)
                }
                .padding(.vertical, 10)
                .liquidGlass(in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                // Matrix Rows
                LazyVStack(spacing: 6) {
                    ForEach(appState.filteredAppSummaries) { summary in
                        CrossMatrixAppRow(
                            summary: summary,
                            columns: matrixColumns,
                            isSelected: appState.selectedAppSummary?.bundleID == summary.bundleID,
                            isMuted: appState.settings.mutedBundleIDs.contains(summary.bundleID)
                        ) {
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                                if appState.selectedAppSummary?.bundleID == summary.bundleID {
                                    appState.selectedAppSummary = nil
                                } else {
                                    appState.selectedAppSummary = summary
                                }
                            }
                        }
                    }
                }

                // Legend Footer
                HStack(spacing: 16) {
                    legendItem(color: .nsEmerald, symbol: "checkmark", text: "已授予权限")
                    legendItem(color: .nsCyan, symbol: "shield.fill", text: "含系统级 (Root TCC) 授权")
                    legendItem(color: .nsCrimson, symbol: "xmark", text: "已明确拒绝")
                    HStack(spacing: 5) {
                        Circle()
                            .fill(Color.secondary.opacity(0.25))
                            .frame(width: 5, height: 5)
                        Text("未请求该权限")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("点击任意应用行可滑出完整权限清单与最近活动档案")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 10)
                .padding(.top, 6)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 24)
        }
    }

    private func legendItem(color: Color, symbol: String, text: String) -> some View {
        HStack(spacing: 5) {
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(color.opacity(0.18))
                    .frame(width: 18, height: 18)
                Image(systemName: symbol)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(color)
            }
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 2B. App Privacy Bento Cards Grid

    private var privacyCardsGridCanvas: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 295, maximum: 410), spacing: 14)],
                spacing: 14
            ) {
                ForEach(appState.filteredAppSummaries) { summary in
                    let isSelected = appState.selectedAppSummary?.bundleID == summary.bundleID
                    let isMuted = appState.settings.mutedBundleIDs.contains(summary.bundleID)

                    Button {
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                            appState.selectedAppSummary = isSelected ? nil : summary
                        }
                    } label: {
                        GlassBentoCard(
                            cornerRadius: 16,
                            padding: 15,
                            tint: isSelected ? summary.exposureLevel.tint : nil,
                            isSelected: isSelected
                        ) {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack(spacing: 11) {
                                    AppIconView(bundleID: summary.bundleID, path: summary.appPath, size: 38)

                                    VStack(alignment: .leading, spacing: 2.5) {
                                        HStack(spacing: 6) {
                                            Text(summary.appName)
                                                .font(.system(size: 14, weight: .bold))
                                                .lineLimit(1)
                                            if isMuted {
                                                Image(systemName: "bell.slash.fill")
                                                    .font(.system(size: 10))
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Text(summary.bundleID)
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }

                                    Spacer(minLength: 4)

                                    Text(summary.exposureLevel.label)
                                        .font(.system(size: 10, weight: .bold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .foregroundStyle(summary.exposureLevel.tint)
                                        .background(summary.exposureLevel.tint.opacity(0.14), in: Capsule())
                                }

                                if summary.permissions.isEmpty {
                                    Text("暂无 TCC 静态授权条目（仅通过实时传感器捕获活动）")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.tertiary)
                                        .padding(.vertical, 4)
                                } else {
                                    FlowLayout(spacing: 6) {
                                        ForEach(summary.permissions.prefix(8)) { perm in
                                            HStack(spacing: 4) {
                                                Image(systemName: perm.category.sfSymbol)
                                                    .font(.system(size: 9.5, weight: .semibold))
                                                Text(perm.category.shortMatrixTitle)
                                                    .font(.system(size: 10.5, weight: .semibold))
                                                if !perm.authValue.isGranted {
                                                    Text("拒")
                                                        .font(.system(size: 9, weight: .bold))
                                                }
                                            }
                                            .padding(.horizontal, 7.5)
                                            .padding(.vertical, 3)
                                            .foregroundStyle(perm.authValue.isGranted ? perm.category.tintColor : .secondary)
                                            .background(
                                                (perm.authValue.isGranted ? perm.category.tintColor : Color.secondary).opacity(0.13),
                                                in: Capsule()
                                            )
                                        }
                                        if summary.permissions.count > 8 {
                                            Text("+\(summary.permissions.count - 8)")
                                                .font(.system(size: 10, weight: .bold))
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 3)
                                                .background(Color.secondary.opacity(0.14), in: Capsule())
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }

                                Divider()
                                    .opacity(0.45)

                                HStack {
                                    if let lastUsed = summary.lastUsedAt {
                                        Label(TimeFormatters.relativeOrShort(lastUsed), systemImage: "clock")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text("尚无调用记录")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.tertiary)
                                    }

                                    Spacer()

                                    Text("授权 \(summary.grantedPermissions.count) 项 · 记录 \(summary.totalEventCount) 条")
                                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 24)
        }
    }

    // MARK: - 3. Slide-Over Liquid Glass App Privacy Drawer

    private func appPrivacyDrawer(_ summary: AppPermissionSummary) -> some View {
        let appEvents = appState.recentEvents(forBundleID: summary.bundleID, limit: 6)
        let isMuted = appState.settings.mutedBundleIDs.contains(summary.bundleID)

        return GlassBentoCard(
            cornerRadius: 20,
            padding: 18,
            tint: summary.exposureLevel.tint,
            useNativeLiquidGlass: true
        ) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    // Header
                    HStack(alignment: .top, spacing: 12) {
                        AppIconView(bundleID: summary.bundleID, path: summary.appPath, size: 44)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(summary.appName)
                                .font(.system(size: 16, weight: .bold))
                            Text(summary.bundleID)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }

                        Spacer(minLength: 4)

                        GlassIconActionButton(symbol: "xmark", helpText: "关闭应用详情抽屉") {
                            appState.selectedAppSummary = nil
                        }
                    }

                    HStack(spacing: 8) {
                        Text(summary.exposureLevel.label)
                            .font(.system(size: 10.5, weight: .bold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .foregroundStyle(summary.exposureLevel.tint)
                            .background(summary.exposureLevel.tint.opacity(0.15), in: Capsule())

                        Text("已获权 \(summary.grantedPermissions.count) 项")
                            .font(.system(size: 10.5, weight: .semibold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.06), in: Capsule())

                        if summary.isSystemProcess {
                            Text("Apple / 系统")
                                .font(.system(size: 10.5, weight: .medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.secondary.opacity(0.15), in: Capsule())
                                .foregroundStyle(.secondary)
                        }
                    }

                    // Action Buttons
                    VStack(spacing: 8) {
                        Button {
                            appState.filterTimeline(forBundleID: summary.bundleID)
                        } label: {
                            Label("在时间线中查看全部 \(summary.totalEventCount) 条记录", systemImage: "waveform.path.ecg.rectangle")
                                .font(.system(size: 12.5, weight: .semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .liquidGlassButton(prominent: true)

                        HStack(spacing: 8) {
                            Button {
                                appState.toggleMute(bundleID: summary.bundleID)
                            } label: {
                                Label(
                                    isMuted ? "取消静默" : "静默通知",
                                    systemImage: isMuted ? "bell.fill" : "bell.slash.fill"
                                )
                                .font(.system(size: 12, weight: .medium))
                                .frame(maxWidth: .infinity)
                            }
                            .liquidGlassButton()

                            if summary.appPath != nil {
                                Button {
                                    SystemIntegrationService.shared.revealAppInFinder(path: summary.appPath)
                                } label: {
                                    Label("访达定位", systemImage: "folder.fill")
                                        .font(.system(size: 12, weight: .medium))
                                        .frame(maxWidth: .infinity)
                                }
                                .liquidGlassButton()
                            }
                        }
                    }

                    // Permission Inventory Section
                    VStack(alignment: .leading, spacing: 8) {
                        Text("TCC 隐私授权清单 (\(summary.permissions.count))")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.secondary)

                        if summary.permissions.isEmpty {
                            Text("尚未在 TCC 数据库中发现静态授权条目")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.tertiary)
                                .padding(.vertical, 6)
                        } else {
                            VStack(spacing: 6) {
                                ForEach(summary.permissions) { perm in
                                    HStack(spacing: 9) {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .fill(perm.category.tintColor.opacity(0.15))
                                                .frame(width: 26, height: 26)
                                            Image(systemName: perm.category.sfSymbol)
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundStyle(perm.category.tintColor)
                                        }

                                        VStack(alignment: .leading, spacing: 1.5) {
                                            HStack(spacing: 5) {
                                                Text(perm.category.displayName)
                                                    .font(.system(size: 12, weight: .semibold))
                                                if perm.scope == .system {
                                                    Text("系统级")
                                                        .font(.system(size: 9, weight: .bold))
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 1)
                                                        .background(Color.nsCyan.opacity(0.16), in: Capsule())
                                                        .foregroundStyle(Color.nsCyan)
                                                }
                                            }
                                            Text(perm.rawService)
                                                .font(.system(size: 9.5, design: .monospaced))
                                                .foregroundStyle(.tertiary)
                                                .lineLimit(1)
                                        }

                                        Spacer()

                                        Text(perm.authValue.displayName)
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(perm.authValue.isGranted ? Color.nsEmerald : Color.nsCrimson)

                                        GlassIconActionButton(
                                            symbol: "arrow.up.forward.app",
                                            helpText: "跳转系统隐私设置修改此权限",
                                            tint: perm.category.tintColor
                                        ) {
                                            SystemIntegrationService.shared.openSystemSettings(for: perm.category)
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                            }
                        }
                    }

                    // Mini Activity Feed for Selected App
                    VStack(alignment: .leading, spacing: 8) {
                        Text("近期敏感活动摘要")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.secondary)

                        if appEvents.isEmpty {
                            Text("过去 7 天内未捕获到该应用的权限调用事件")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.tertiary)
                                .padding(.vertical, 4)
                        } else {
                            VStack(spacing: 6) {
                                ForEach(appEvents) { ev in
                                    Button {
                                        appState.selectedEvent = ev
                                        appState.selectedTab = .timeline
                                    } label: {
                                        HStack(spacing: 8) {
                                            CategoryPill(category: ev.category, compact: true)
                                            if let dur = ev.formattedDuration, ev.kind == .sensorSession {
                                                Text(dur)
                                                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                            } else {
                                                Text(ev.outcome.displayName)
                                                    .font(.system(size: 10.5, weight: .medium))
                                                    .foregroundStyle(ev.outcome.tintColor)
                                            }
                                            Spacer()
                                            Text(TimeFormatters.relativeOrShort(ev.timestamp))
                                                .font(.system(size: 10.5).monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 4. Empty States

    private var fdaPromptEmptyState: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(Color.nsAmber.opacity(0.14))
                    .frame(width: 74, height: 74)
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Color.nsAmber)
            }
            Text("需要授予「完全磁盘访问权限」以构建二维权限矩阵")
                .font(.system(size: 17, weight: .bold))
            Text("macOS 将所有应用的隐私授权清单保存在受保护的 TCC.db 数据库中。授权后 No Snitch 将以纯本地只读方式构建完整的「应用 × 敏感权限」交叉矩阵。无需关闭 SIP。")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)

            HStack(spacing: 12) {
                Button("打开系统设置授权") {
                    SystemIntegrationService.shared.openFullDiskAccessSettings()
                }
                .liquidGlassButton(prominent: true)

                Button("重新检测状态") {
                    appState.refreshSystemDiagnostics()
                }
                .liquidGlassButton()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private var emptyFilteredState: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.grid.3x3.topleft.filled")
                .font(.system(size: 34))
                .foregroundStyle(.tertiary)
            Text("没有符合当前筛选条件的应用档案")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.secondary)
            Button("重置筛选条件") {
                appState.matrixFilterScope = .all
                appState.matrixSearchText = ""
            }
            .controlSize(.small)
            .liquidGlassButton()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 2D Cross-Matrix Single Row Component

private struct CrossMatrixAppRow: View {
    let summary: AppPermissionSummary
    let columns: [PermissionCategory]
    let isSelected: Bool
    let isMuted: Bool
    let onSelect: () -> Void

    @State private var isHovered = false

    private enum CellState {
        case none
        case granted(hasSystemScope: Bool)
        case denied
    }

    private func cellState(for category: PermissionCategory) -> CellState {
        let matches = summary.permissions.filter { $0.category == category }
        guard !matches.isEmpty else { return .none }
        let grantedEntries = matches.filter { $0.authValue.isGranted }
        if !grantedEntries.isEmpty {
            let hasSys = grantedEntries.contains { $0.scope == .system }
            return .granted(hasSystemScope: hasSys)
        }
        if matches.contains(where: { $0.authValue == .denied }) {
            return .denied
        }
        return .none
    }

    var body: some View {
        Button(action: onSelect) {
            GlassBentoCard(
                cornerRadius: 12,
                padding: 0,
                tint: (isSelected || isHovered) ? summary.exposureLevel.tint : nil,
                isSelected: isSelected
            ) {
                HStack(spacing: 0) {
                    // App Identity Leading Column (224pt)
                    HStack(spacing: 10) {
                        AppIconView(bundleID: summary.bundleID, path: summary.appPath, size: 28)

                        VStack(alignment: .leading, spacing: 1.5) {
                            HStack(spacing: 5) {
                                Text(summary.appName)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .lineLimit(1)
                                if isMuted {
                                    Image(systemName: "bell.slash.fill")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Text(summary.bundleID)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(width: 224, alignment: .leading)
                    .padding(.leading, 14)

                    // 11 Matrix Permission Cells (58pt each)
                    ForEach(columns) { col in
                        matrixCellView(category: col, state: cellState(for: col))
                            .frame(width: 58, height: 40)
                    }

                    // Trailing Last Activity Column (104pt)
                    VStack(alignment: .trailing, spacing: 1.5) {
                        if let lastUsed = summary.lastUsedAt {
                            Text(TimeFormatters.relativeOrShort(lastUsed))
                                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(.primary)
                        } else {
                            Text("无记录")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.tertiary)
                        }
                        if summary.totalEventCount > 0 {
                            Text("\(summary.totalEventCount) 条动态")
                                .font(.system(size: 9.5).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 104, alignment: .trailing)
                    .padding(.trailing, 14)
                }
                .padding(.vertical, 6)
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }

    @ViewBuilder
    private func matrixCellView(category: PermissionCategory, state: CellState) -> some View {
        switch state {
        case .none:
            Circle()
                .fill(Color.secondary.opacity(0.18))
                .frame(width: 4, height: 4)

        case .granted(let hasSystemScope):
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(category.tintColor.opacity(0.18))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(category.tintColor.opacity(0.42), lineWidth: 1)
                    )
                    .frame(width: 26, height: 24)

                Image(systemName: "checkmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(category.tintColor)
                    .frame(width: 26, height: 24)

                if hasSystemScope {
                    Circle()
                        .fill(Color.nsCyan)
                        .frame(width: 6, height: 6)
                        .offset(x: 2, y: -2)
                }
            }

        case .denied:
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.nsCrimson.opacity(0.10))
                    .frame(width: 24, height: 22)
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(Color.nsCrimson.opacity(0.75))
            }
        }
    }
}

/// Responsive wrapping horizontal layout for permission capsules.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 600
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
