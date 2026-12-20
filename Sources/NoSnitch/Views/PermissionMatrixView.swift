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
        ScrollView(.vertical) {
            if !appState.hasFullDiskAccess && appState.appSummaries.isEmpty {
                fdaPromptEmptyState
                    .padding(.top, 70)
            } else if appState.filteredAppSummaries.isEmpty {
                emptyFilteredState
                    .padding(.top, 80)
            } else {
                Group {
                    switch appState.matrixMode {
                    case .crossGrid:
                        crossMatrixTableContent
                            .transition(.opacity.combined(with: .scale(scale: 0.985)))
                    case .cards:
                        privacyCardsGridContent
                            .transition(.opacity.combined(with: .scale(scale: 0.985)))
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 28)
                .animation(.bouncy(duration: 0.36, extraBounce: 0.05), value: appState.matrixMode)
            }
        }
        .scrollContentBackground(.hidden)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .safeAreaBar(edge: .top) {
            VStack(spacing: 8) {
                floatingMatrixRefractionHeader
                if appState.matrixMode == .crossGrid && !appState.filteredAppSummaries.isEmpty {
                    floatingCrossMatrixColumnHeader
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 10)
            .padding(.bottom, 6)
            .animation(.bouncy(duration: 0.32), value: appState.matrixMode)
        }
        .safeAreaBar(edge: .trailing) {
            GlassEffectContainer(spacing: 12) {
                if let summary = appState.selectedAppSummary {
                    appPrivacyDrawer(summary)
                        .frame(width: 348)
                        .padding(.vertical, 12)
                        .padding(.trailing, 18)
                        .glassEffectTransition(.materialize)
                }
            }
        }
        .animation(.bouncy(duration: 0.36, extraBounce: 0.06), value: appState.selectedAppSummary?.id)
    }

    // MARK: - 1. Floating Top Liquid Glass Refraction Header

    private var floatingMatrixRefractionHeader: some View {
        GlassBentoCard(cornerRadius: 20, padding: 13, prominence: .regular) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("应用权限全景矩阵")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        Text("共盘点 \(appState.appSummaries.count) 个应用档案 · \(appState.highRiskGrantedAppsCount) 个持有高敏感硬件或全盘授权")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    // Fluid Droplet Dual-Mode Switcher
                    LiquidSegmentedPicker(
                        items: MatrixViewMode.allCases,
                        selection: $appState.matrixMode,
                        tint: .accentColor,
                        title: { $0.rawValue },
                        symbol: { $0.sfSymbol }
                    )
                }

                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        // Search Capsule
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
                        .glassEffect(.clear.interactive(), in: Capsule())
                        .frame(maxWidth: 280)

                        // Fluid Droplet Scope Filter Switcher
                        LiquidSegmentedPicker(
                            items: MatrixFilterScope.allCases,
                            selection: $appState.matrixFilterScope,
                            tint: .nsCyan,
                            title: { $0.rawValue }
                        )

                        Spacer(minLength: 4)

                        LiquidPillToggle(
                            title: "系统进程",
                            symbol: "cpu",
                            isOn: $appState.showSystemProcesses,
                            tint: .nsCyan
                        )

                        Button {
                            appState.refreshSystemDiagnostics()
                            Task { await appState.reloadAppSummaries() }
                        } label: {
                            Label("刷新", systemImage: "arrow.clockwise")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .controlSize(.small)
                        .buttonStyle(.glass)
                    }
                }
            }
        }
    }

    // Floating 2D Matrix Column Header inside `.safeAreaBar(edge: .top)` so scrolling cells refract underneath!
    private var floatingCrossMatrixColumnHeader: some View {
        HStack(spacing: 0) {
            Text("应用 / Bundle ID")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 14)

            ForEach(matrixColumns) { col in
                Button {
                    SystemIntegrationService.shared.openSystemSettings(for: col)
                } label: {
                    VStack(spacing: 3.5) {
                        Image(systemName: col.sfSymbol)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(col.tintColor)
                            .frame(width: 22, height: 22)
                            .glassEffect(.clear.tint(col.tintColor.opacity(0.24)), in: Circle())
                        Text(col.shortMatrixTitle)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(width: 48)
                }
                .buttonStyle(.plain)
                .help("点击打开「\(col.displayName)」系统隐私设置")
            }

            Text("最近调用")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 88, alignment: .trailing)
                .padding(.trailing, 14)
        }
        .padding(.vertical, 8)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - 2A. True 2D Cross-Matrix Rows

    private var crossMatrixTableContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVStack(spacing: 6) {
                ForEach(appState.filteredAppSummaries) { summary in
                    CrossMatrixAppRow(
                        summary: summary,
                        columns: matrixColumns,
                        isSelected: appState.selectedAppSummary?.bundleID == summary.bundleID,
                        isMuted: appState.settings.mutedBundleIDs.contains(summary.bundleID)
                    ) {
                        withAnimation(.bouncy(duration: 0.36, extraBounce: 0.06)) {
                            if appState.selectedAppSummary?.bundleID == summary.bundleID {
                                appState.selectedAppSummary = nil
                            } else {
                                appState.selectedAppSummary = summary
                            }
                        }
                    }
                }
            }

            HStack(spacing: 16) {
                legendItem(color: .nsEmerald, symbol: "checkmark", text: "已授予权限")
                legendItem(color: .nsCyan, symbol: "circle.fill", text: "含系统级 (Root TCC) 授权")
                legendItem(color: .nsCrimson, symbol: "xmark", text: "已明确拒绝")
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.secondary.opacity(0.28))
                        .frame(width: 5, height: 5)
                    Text("未请求该权限")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("点击任意应用行滑出右侧液态玻璃详情抽屉")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .glassEffect(.clear, in: Capsule())
            .padding(.top, 4)
        }
    }

    private func legendItem(color: Color, symbol: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 18, height: 18)
                .glassEffect(.clear.tint(color.opacity(0.24)), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 2B. App Privacy Bento Cards Grid

    private var privacyCardsGridContent: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 290, maximum: 410), spacing: 14)],
            spacing: 14
        ) {
            ForEach(appState.filteredAppSummaries) { summary in
                let isSelected = appState.selectedAppSummary?.bundleID == summary.bundleID
                let isMuted = appState.settings.mutedBundleIDs.contains(summary.bundleID)

                Button {
                    withAnimation(.bouncy(duration: 0.36, extraBounce: 0.06)) {
                        appState.selectedAppSummary = isSelected ? nil : summary
                    }
                } label: {
                    GlassBentoCard(
                        cornerRadius: 18,
                        padding: 15,
                        prominence: isSelected ? .regular : .clear,
                        tint: isSelected ? summary.exposureLevel.tint : nil,
                        interactive: true,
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
                                    .padding(.horizontal, 8.5)
                                    .padding(.vertical, 3)
                                    .foregroundStyle(summary.exposureLevel.tint)
                                    .glassEffect(.clear.tint(summary.exposureLevel.tint.opacity(0.24)), in: Capsule())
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
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .foregroundStyle(perm.authValue.isGranted ? perm.category.tintColor : .secondary)
                                        .glassEffect(
                                            .clear.tint(perm.authValue.isGranted ? perm.category.tintColor.opacity(0.22) : nil),
                                            in: Capsule()
                                        )
                                    }
                                    if summary.permissions.count > 8 {
                                        Text("+\(summary.permissions.count - 8)")
                                            .font(.system(size: 10, weight: .bold))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .glassEffect(.clear, in: Capsule())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }

                            Divider()
                                .opacity(0.35)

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
    }

    // MARK: - 3. Floating Liquid Glass App Privacy Drawer

    private func appPrivacyDrawer(_ summary: AppPermissionSummary) -> some View {
        let appEvents = appState.recentEvents(forBundleID: summary.bundleID, limit: 6)
        let isMuted = appState.settings.mutedBundleIDs.contains(summary.bundleID)

        return GlassBentoCard(
            cornerRadius: 22,
            padding: 18,
            prominence: .regular,
            tint: summary.exposureLevel.tint
        ) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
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
                            withAnimation(.bouncy(duration: 0.34)) {
                                appState.selectedAppSummary = nil
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        Text(summary.exposureLevel.label)
                            .font(.system(size: 10.5, weight: .bold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .foregroundStyle(summary.exposureLevel.tint)
                            .glassEffect(.clear.tint(summary.exposureLevel.tint.opacity(0.24)), in: Capsule())

                        Text("已获权 \(summary.grantedPermissions.count) 项")
                            .font(.system(size: 10.5, weight: .semibold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .glassEffect(.clear, in: Capsule())

                        if summary.isSystemProcess {
                            Text("Apple / 系统")
                                .font(.system(size: 10.5, weight: .medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .glassEffect(.clear, in: Capsule())
                                .foregroundStyle(.secondary)
                        }
                    }

                    VStack(spacing: 8) {
                        Button {
                            withAnimation(.bouncy(duration: 0.34)) {
                                appState.filterTimeline(forBundleID: summary.bundleID)
                            }
                        } label: {
                            Label("在时间线中查看全部 \(summary.totalEventCount) 条记录", systemImage: "waveform.path.ecg.rectangle")
                                .font(.system(size: 12.5, weight: .semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)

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
                            .buttonStyle(.glass)

                            if summary.appPath != nil {
                                Button {
                                    SystemIntegrationService.shared.revealAppInFinder(path: summary.appPath)
                                } label: {
                                    Label("访达定位", systemImage: "folder.fill")
                                        .font(.system(size: 12, weight: .medium))
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.glass)
                            }
                        }
                    }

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
                                        Image(systemName: perm.category.sfSymbol)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(perm.category.tintColor)
                                            .frame(width: 26, height: 26)
                                            .glassEffect(
                                                .clear.tint(perm.category.tintColor.opacity(0.24)),
                                                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            )

                                        VStack(alignment: .leading, spacing: 1.5) {
                                            HStack(spacing: 5) {
                                                Text(perm.category.displayName)
                                                    .font(.system(size: 12, weight: .semibold))
                                                if perm.scope == .system {
                                                    Text("系统级")
                                                        .font(.system(size: 9, weight: .bold))
                                                        .padding(.horizontal, 5.5)
                                                        .padding(.vertical, 1)
                                                        .glassEffect(.clear.tint(Color.nsCyan.opacity(0.26)), in: Capsule())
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
                                    .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                }
                            }
                        }
                    }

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
                                        withAnimation(.bouncy(duration: 0.34)) {
                                            appState.selectedEvent = ev
                                            appState.selectedTab = .timeline
                                        }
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
                                        .glassEffect(.clear.interactive(), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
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
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Color.nsAmber)
                .frame(width: 74, height: 74)
                .glassEffect(.regular.tint(Color.nsAmber.opacity(0.24)), in: Circle())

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
                .buttonStyle(.glassProminent)

                Button("重新检测状态") {
                    appState.refreshSystemDiagnostics()
                }
                .buttonStyle(.glass)
            }
        }
        .frame(maxWidth: .infinity)
        .padding()
    }

    private var emptyFilteredState: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.grid.3x3.topleft.filled")
                .font(.system(size: 32))
                .foregroundStyle(.secondary)
                .frame(width: 64, height: 64)
                .glassEffect(.regular, in: Circle())
            Text("没有符合当前筛选条件的应用档案")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.secondary)
            Button("重置筛选条件") {
                withAnimation(.bouncy(duration: 0.34)) {
                    appState.matrixFilterScope = .all
                    appState.matrixSearchText = ""
                }
            }
            .controlSize(.small)
            .buttonStyle(.glassProminent)
        }
        .frame(maxWidth: .infinity)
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
                cornerRadius: 14,
                padding: 0,
                prominence: isSelected ? .regular : .clear,
                tint: (isSelected || isHovered) ? summary.exposureLevel.tint : nil,
                interactive: true,
                isSelected: isSelected
            ) {
                HStack(spacing: 0) {
                    // Flexible Leading App Identity Column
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
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 14)

                    // 11 Matrix Permission Cells (48pt each, matching floating header)
                    ForEach(columns) { col in
                        matrixCellView(category: col, state: cellState(for: col))
                            .frame(width: 48, height: 40)
                    }

                    // Trailing Last Activity Column (88pt)
                    VStack(alignment: .trailing, spacing: 1.5) {
                        if let lastUsed = summary.lastUsedAt {
                            Text(TimeFormatters.relativeOrShort(lastUsed))
                                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(.primary)
                                .lineLimit(1)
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
                    .frame(width: 88, alignment: .trailing)
                    .padding(.trailing, 14)
                }
                .padding(.vertical, 6)
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.bouncy(duration: 0.22)) {
                isHovered = hovering
            }
        }
    }

    @ViewBuilder
    private func matrixCellView(category: PermissionCategory, state: CellState) -> some View {
        switch state {
        case .none:
            Circle()
                .fill(Color.secondary.opacity(0.20))
                .frame(width: 4, height: 4)

        case .granted(let hasSystemScope):
            ZStack(alignment: .topTrailing) {
                Image(systemName: "checkmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(category.tintColor)
                    .frame(width: 26, height: 24)
                    .glassEffect(
                        .clear.tint(category.tintColor.opacity(0.32)),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )

                if hasSystemScope {
                    Circle()
                        .fill(Color.nsCyan)
                        .frame(width: 6, height: 6)
                        .offset(x: 2, y: -2)
                }
            }

        case .denied:
            Image(systemName: "xmark")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(Color.nsCrimson.opacity(0.85))
                .frame(width: 24, height: 22)
                .glassEffect(
                    .clear.tint(Color.nsCrimson.opacity(0.20)),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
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
