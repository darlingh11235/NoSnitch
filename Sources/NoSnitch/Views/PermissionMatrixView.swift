import NoSnitchCore
import SwiftUI

/// Groups all 17 `PermissionCategory` cases into 9 crisp, high-signal matrix columns
/// so app names always keep 240pt+ of full readable space while zero permission activity is ever hidden.
private struct MatrixColumnSpec: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let tint: Color
    let categories: Set<PermissionCategory>
    let primaryCategory: PermissionCategory

    static let allColumns: [MatrixColumnSpec] = [
        MatrixColumnSpec(
            id: "camera", title: "摄像头", symbol: "video.fill",
            tint: .nsEmerald, categories: [.camera], primaryCategory: .camera
        ),
        MatrixColumnSpec(
            id: "mic", title: "麦克风", symbol: "mic.fill",
            tint: .nsAmber, categories: [.microphone], primaryCategory: .microphone
        ),
        MatrixColumnSpec(
            id: "screen", title: "录屏", symbol: "rectangle.dashed.badge.record",
            tint: .nsViolet, categories: [.screenRecording], primaryCategory: .screenRecording
        ),
        MatrixColumnSpec(
            id: "location", title: "定位", symbol: "location.fill",
            tint: .nsCyan, categories: [.location], primaryCategory: .location
        ),
        MatrixColumnSpec(
            id: "disk", title: "全盘/文件", symbol: "folder.fill",
            tint: .nsCrimson, categories: [.fullDiskAccess, .filesAndFolders], primaryCategory: .fullDiskAccess
        ),
        MatrixColumnSpec(
            id: "input", title: "辅助/键鼠", symbol: "keyboard.fill",
            tint: .nsCrimson, categories: [.accessibility, .inputMonitoring], primaryCategory: .accessibility
        ),
        MatrixColumnSpec(
            id: "personal", title: "个人数据", symbol: "person.crop.circle.fill",
            tint: .teal, categories: [.photos, .contacts, .calendar, .reminders], primaryCategory: .contacts
        ),
        MatrixColumnSpec(
            id: "automation", title: "自动化", symbol: "gearshape.2.fill",
            tint: .indigo, categories: [.automation], primaryCategory: .automation
        ),
        MatrixColumnSpec(
            id: "net", title: "网络/外设", symbol: "network",
            tint: .blue, categories: [.localNetwork, .bluetooth, .speechRecognition, .other], primaryCategory: .localNetwork
        ),
    ]
}

struct PermissionMatrixView: View {
    @Bindable var appState: AppState

    private var isInspectorPresented: Binding<Bool> {
        Binding(
            get: { appState.selectedAppSummary != nil },
            set: { if !$0 { appState.selectedAppSummary = nil } }
        )
    }

    var body: some View {
        Group {
            if appState.filteredAppSummaries.isEmpty {
                if !appState.hasFullDiskAccess && appState.appSummaries.isEmpty {
                    fdaPromptEmptyState
                } else {
                    emptyFilteredState
                }
            } else {
                switch appState.matrixMode {
                case .crossGrid:
                    crossMatrixScrollView
                case .cards:
                    privacyCardsScrollView
                }
            }
        }
        .navigationTitle("应用权限矩阵")
        .navigationSubtitle("已盘点 \(appState.appSummaries.count) 个应用档案 · \(appState.highRiskGrantedAppsCount) 个涉及高敏权限")
        .searchable(
            text: $appState.matrixSearchText,
            placement: .toolbar,
            prompt: "搜索应用、Bundle ID 或权限"
        )
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("筛选", selection: $appState.matrixFilterScope) {
                    ForEach(MatrixFilterScope.allCases) { scope in
                        Text(scope.rawValue).tag(scope)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 268)

                Picker("视图模式", selection: $appState.matrixMode) {
                    ForEach(MatrixViewMode.allCases) { mode in
                        Label(mode.rawValue, systemImage: mode.sfSymbol).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 196)

                Toggle(isOn: $appState.showSystemProcesses) {
                    Label("系统进程", systemImage: "cpu")
                }
                .help("显示或隐藏 macOS 系统内置进程")

                Button {
                    appState.refreshSystemDiagnostics()
                    Task { await appState.reloadAppSummaries() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .help("刷新 TCC 授权快照")
            }
        }
        .inspector(isPresented: isInspectorPresented) {
            if let summary = appState.selectedAppSummary {
                appInspectorContent(summary)
                    .inspectorColumnWidth(min: 295, ideal: 325, max: 375)
            }
        }
    }

    // MARK: - 1. Cohesive 2D Cross-Matrix View (Guaranteed Full App Names!)

    private var crossMatrixScrollView: some View {
        GeometryReader { geo in
            let naturalMinWidth: CGFloat = 820
            let needsHorizontalScroll = geo.size.width < naturalMinWidth

            ScrollView(needsHorizontalScroll ? [.vertical, .horizontal] : [.vertical]) {
                VStack(alignment: .leading, spacing: 10) {
                    if !appState.hasFullDiskAccess {
                        HStack(spacing: 8) {
                            Image(systemName: "waveform.badge.magnifyingglass")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.nsCyan)
                            Text("当前尚未开启「完全磁盘访问」，矩阵正在展示实时监听捕获到的权限调用足迹；授权 FDA 后将补全所有静态 TCC 授权勾选项。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("开启 FDA") {
                                SystemIntegrationService.shared.openFullDiskAccessSettings()
                            }
                            .controlSize(.mini)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.nsCyan.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    // Unified Matrix Table Surface
                    SurfaceCard(cornerRadius: 14, padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(appState.filteredAppSummaries.enumerated()), id: \.element.id) { idx, summary in
                                CrossMatrixTableRow(
                                    summary: summary,
                                    columns: MatrixColumnSpec.allColumns,
                                    isEvenRow: idx % 2 == 1,
                                    isSelected: appState.selectedAppSummary?.bundleID == summary.bundleID,
                                    isMuted: appState.settings.mutedBundleIDs.contains(summary.bundleID)
                                ) {
                                    if appState.selectedAppSummary?.bundleID == summary.bundleID {
                                        appState.selectedAppSummary = nil
                                    } else {
                                        appState.selectedAppSummary = summary
                                    }
                                }

                                if idx < appState.filteredAppSummaries.count - 1 {
                                    Divider()
                                        .opacity(0.35)
                                        .padding(.leading, 54)
                                }
                            }
                        }
                    }

                    // Clean Legend Strip
                    HStack(spacing: 18) {
                        legendBadge(color: .nsEmerald, symbol: "checkmark", label: "TCC 已静态授权")
                        legendBadge(color: .nsCyan, symbol: "waveform", label: "实时捕获到调用活动")
                        legendBadge(color: .nsCrimson, symbol: "xmark", label: "已拒绝")
                        HStack(spacing: 5) {
                            Circle()
                                .fill(Color.nsCyan)
                                .frame(width: 5.5, height: 5.5)
                            Text("右上角蓝点代表系统级 (Root) 授权")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("点击任意应用行在右侧检查器查看完整权限明细")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 6)
                }
                .frame(minWidth: needsHorizontalScroll ? naturalMinWidth : nil)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .safeAreaBar(edge: .top) {
                if !needsHorizontalScroll {
                    floatingColumnHeaderBar
                        .padding(.horizontal, 20)
                        .padding(.top, 6)
                        .padding(.bottom, 4)
                }
            }
        }
    }

    /// Floating untinted Liquid Glass Column Header Bar — scrolling matrix rows refract cleanly underneath!
    private var floatingColumnHeaderBar: some View {
        FloatingLiquidBar(cornerRadius: 14, hPadding: 0, vPadding: 8) {
            HStack(spacing: 0) {
                Text("应用名称 / Bundle ID")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 230, maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 14)

                ForEach(MatrixColumnSpec.allColumns) { col in
                    Button {
                        SystemIntegrationService.shared.openSystemSettings(for: col.primaryCategory)
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: col.symbol)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(col.tint)
                            Text(col.title)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(width: 54)
                    }
                    .buttonStyle(.plain)
                    .help("点击打开「\(col.title)」系统隐私设置")
                }

                Text("最近活跃")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 96, alignment: .trailing)
                    .padding(.trailing, 14)
            }
        }
    }

    private func legendBadge(color: Color, symbol: String, label: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 18, height: 18)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 2. App Privacy Bento Cards Grid Mode

    private var privacyCardsScrollView: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 290, maximum: 400), spacing: 12)],
                spacing: 12
            ) {
                ForEach(appState.filteredAppSummaries) { summary in
                    let isSelected = appState.selectedAppSummary?.bundleID == summary.bundleID
                    let isMuted = appState.settings.mutedBundleIDs.contains(summary.bundleID)

                    Button {
                        appState.selectedAppSummary = isSelected ? nil : summary
                    } label: {
                        SurfaceCard(
                            cornerRadius: 14,
                            padding: 15,
                            accentBorder: summary.exposureLevel.tint,
                            isSelected: isSelected
                        ) {
                            VStack(alignment: .leading, spacing: 11) {
                                HStack(spacing: 11) {
                                    AppIconView(bundleID: summary.bundleID, path: summary.appPath, size: 36)

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 5) {
                                            Text(summary.appName)
                                                .font(.system(size: 13.5, weight: .bold))
                                                .lineLimit(1)
                                            if isMuted {
                                                Image(systemName: "bell.slash.fill")
                                                    .font(.system(size: 10))
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Text(summary.bundleID)
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }

                                    Spacer(minLength: 4)

                                    Text(summary.exposureLevel.label)
                                        .font(.system(size: 10, weight: .semibold))
                                        .padding(.horizontal, 7.5)
                                        .padding(.vertical, 2.5)
                                        .foregroundStyle(summary.exposureLevel.tint)
                                        .background(summary.exposureLevel.tint.opacity(0.11), in: Capsule())
                                }

                                if summary.permissions.isEmpty {
                                    Text("暂无权限条目")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.tertiary)
                                        .padding(.vertical, 3)
                                } else {
                                    FlowLayout(spacing: 5) {
                                        ForEach(summary.permissions.prefix(7)) { perm in
                                            HStack(spacing: 3.5) {
                                                Image(systemName: perm.isObservedFromLiveEvents ? "waveform" : perm.category.sfSymbol)
                                                    .font(.system(size: 9.5, weight: .semibold))
                                                Text(perm.category.shortMatrixTitle)
                                                    .font(.system(size: 10.5, weight: .semibold))
                                                if !perm.authValue.isGranted {
                                                    Text("拒")
                                                        .font(.system(size: 9, weight: .bold))
                                                }
                                            }
                                            .padding(.horizontal, 7.5)
                                            .padding(.vertical, 2.5)
                                            .foregroundStyle(perm.authValue.isGranted ? perm.category.tintColor : .secondary)
                                            .background(
                                                (perm.authValue.isGranted ? perm.category.tintColor : Color.secondary).opacity(0.11),
                                                in: Capsule()
                                            )
                                        }
                                        if summary.permissions.count > 7 {
                                            Text("+\(summary.permissions.count - 7)")
                                                .font(.system(size: 10, weight: .bold))
                                                .padding(.horizontal, 6.5)
                                                .padding(.vertical, 2.5)
                                                .background(Color.secondary.opacity(0.12), in: Capsule())
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }

                                Divider()
                                    .opacity(0.35)

                                HStack {
                                    if let lastUsed = summary.lastUsedAt {
                                        Text("最近活跃：\(TimeFormatters.relativeOrShort(lastUsed))")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text("尚无活跃记录")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.tertiary)
                                    }
                                    Spacer()
                                    Text("\(summary.permissions.count) 项权限 · \(summary.totalEventCount) 条动态")
                                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
    }

    // MARK: - 3. Native macOS 26 Right-Side Inspector Content

    private func appInspectorContent(_ summary: AppPermissionSummary) -> some View {
        let appEvents = appState.recentEvents(forBundleID: summary.bundleID, limit: 6)
        let isMuted = appState.settings.mutedBundleIDs.contains(summary.bundleID)

        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    AppIconView(bundleID: summary.bundleID, path: summary.appPath, size: 42)

                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(summary.appName)
                            .font(.system(size: 15, weight: .bold))
                        Text(summary.bundleID)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }

                HStack(spacing: 6) {
                    Text(summary.exposureLevel.label)
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .foregroundStyle(summary.exposureLevel.tint)
                        .background(summary.exposureLevel.tint.opacity(0.12), in: Capsule())

                    Text("共 \(summary.permissions.count) 项权限记录")
                        .font(.system(size: 10.5, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(Color.primary.opacity(0.06), in: Capsule())

                    if summary.isSystemProcess {
                        Text("系统进程")
                            .font(.system(size: 10.5))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2.5)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(spacing: 7) {
                    Button {
                        appState.filterTimeline(forBundleID: summary.bundleID)
                    } label: {
                        Label("在时间线中查看全部 \(summary.totalEventCount) 条记录", systemImage: "waveform.path.ecg.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)

                    HStack(spacing: 8) {
                        Button {
                            appState.toggleMute(bundleID: summary.bundleID)
                        } label: {
                            Label(
                                isMuted ? "取消静默" : "静默通知",
                                systemImage: isMuted ? "bell.fill" : "bell.slash"
                            )
                            .frame(maxWidth: .infinity)
                        }

                        if summary.appPath != nil {
                            Button {
                                SystemIntegrationService.shared.revealAppInFinder(path: summary.appPath)
                            } label: {
                                Label("访达定位", systemImage: "folder")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .controlSize(.small)
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("权限清单与观测记录 (\(summary.permissions.count))")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.secondary)

                    if summary.permissions.isEmpty {
                        Text("尚未发现该应用的静态授权或活动记录")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                    } else {
                        VStack(spacing: 6) {
                            ForEach(summary.permissions) { perm in
                                HStack(spacing: 9) {
                                    Image(systemName: perm.category.sfSymbol)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(perm.category.tintColor)
                                        .frame(width: 24, height: 24)
                                        .background(perm.category.tintColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                                    VStack(alignment: .leading, spacing: 1.5) {
                                        HStack(spacing: 5) {
                                            Text(perm.category.displayName)
                                                .font(.system(size: 12, weight: .semibold))
                                            if perm.isObservedFromLiveEvents {
                                                Text("实时观测")
                                                    .font(.system(size: 9, weight: .semibold))
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 1)
                                                    .background(Color.nsCyan.opacity(0.14), in: Capsule())
                                                    .foregroundStyle(Color.nsCyan)
                                            } else if perm.scope == .system {
                                                Text("系统级")
                                                    .font(.system(size: 9, weight: .semibold))
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 1)
                                                    .background(Color.nsCyan.opacity(0.14), in: Capsule())
                                                    .foregroundStyle(Color.nsCyan)
                                            }
                                        }
                                        Text(perm.rawService)
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                    }

                                    Spacer()

                                    Text(perm.isObservedFromLiveEvents ? "已调用" : perm.authValue.displayName)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(perm.authValue.isGranted ? Color.nsEmerald : Color.nsCrimson)

                                    CompactActionIconButton(
                                        symbol: "arrow.up.forward.app",
                                        helpText: "打开系统隐私设置",
                                        tint: perm.category.tintColor
                                    ) {
                                        SystemIntegrationService.shared.openSystemSettings(for: perm.category)
                                    }
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                        }
                    }
                }

                if !appEvents.isEmpty {
                    Divider()

                    VStack(alignment: .leading, spacing: 8) {
                        Text("最近调用活动")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.secondary)

                        ForEach(appEvents) { ev in
                            Button {
                                appState.selectedEvent = ev
                                appState.selectedTab = .timeline
                            } label: {
                                HStack(spacing: 8) {
                                    CategoryPill(category: ev.category, compact: true)
                                    if let dur = ev.formattedDuration, ev.kind == .sensorSession {
                                        Text(dur)
                                            .font(.system(size: 10.5).monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text(ev.outcome.displayName)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(ev.outcome.tintColor)
                                    }
                                    Spacer()
                                    Text(TimeFormatters.relativeOrShort(ev.timestamp))
                                        .font(.system(size: 10.5).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    // MARK: - 4. Empty States

    private var fdaPromptEmptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.shield")
                .font(.system(size: 36, weight: .semibold))
                .foregroundStyle(Color.nsAmber)
            Text("授予「完全磁盘访问权限」以盘点全部静态 TCC 授权")
                .font(.system(size: 16, weight: .bold))
            Text("授权后 No Snitch 将只读扫描 TCC.db，完整呈现每个应用持有的敏感权限矩阵。")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            HStack(spacing: 10) {
                Button("前往系统设置授权") {
                    SystemIntegrationService.shared.openFullDiskAccessSettings()
                }
                .buttonStyle(.borderedProminent)
                Button("重新检测") {
                    appState.refreshSystemDiagnostics()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyFilteredState: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.grid.3x3.topleft.filled")
                .font(.system(size: 30))
                .foregroundStyle(.tertiary)
            Text("没有匹配当前筛选条件的应用")
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(.secondary)
            Button("重置筛选条件") {
                appState.matrixFilterScope = .all
                appState.matrixSearchText = ""
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Cohesive 2D Cross-Matrix Row (Full 230pt+ App Name + 9 Crisp Columns)

private struct CrossMatrixTableRow: View {
    let summary: AppPermissionSummary
    let columns: [MatrixColumnSpec]
    let isEvenRow: Bool
    let isSelected: Bool
    let isMuted: Bool
    let onSelect: () -> Void

    @State private var hovered = false

    private enum CellVisual {
        case none
        case tccGranted(systemScope: Bool)
        case liveObserved
        case denied
    }

    private func resolveCell(for col: MatrixColumnSpec) -> CellVisual {
        let matches = summary.permissions.filter { col.categories.contains($0.category) }
        guard !matches.isEmpty else { return .none }

        let tccGranted = matches.filter { !$0.isObservedFromLiveEvents && $0.authValue.isGranted }
        if !tccGranted.isEmpty {
            let hasSys = tccGranted.contains { $0.scope == .system }
            return .tccGranted(systemScope: hasSys)
        }

        let liveGranted = matches.filter { $0.isObservedFromLiveEvents && $0.authValue.isGranted }
        if !liveGranted.isEmpty {
            return .liveObserved
        }

        if matches.contains(where: { $0.authValue == .denied }) {
            return .denied
        }
        return .none
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 0) {
                // Guaranteed >= 230pt App Name & Bundle ID Column — NEVER truncated to "N..."!
                HStack(spacing: 11) {
                    AppIconView(bundleID: summary.bundleID, path: summary.appPath, size: 28)

                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 5) {
                            Text(summary.appName)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            if isMuted {
                                Image(systemName: "bell.slash.fill")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Text(summary.bundleID)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(minWidth: 230, maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 14)

                // 9 Comprehensive Semantic Permission Cells (54pt each)
                ForEach(columns) { col in
                    cellView(col: col, state: resolveCell(for: col))
                        .frame(width: 54, height: 42)
                }

                // Trailing Activity Column (96pt)
                VStack(alignment: .trailing, spacing: 1.5) {
                    if let lastUsed = summary.lastUsedAt {
                        Text(TimeFormatters.relativeOrShort(lastUsed))
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    } else {
                        Text("静态授权")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    }
                    if summary.totalEventCount > 0 {
                        Text("\(summary.totalEventCount) 条动态")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 96, alignment: .trailing)
                .padding(.trailing, 14)
            }
            .padding(.vertical, 5)
            .background(rowBackground)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }

    private var rowBackground: Color {
        if isSelected {
            return Color.accentColor.opacity(0.14)
        }
        if hovered {
            return Color.primary.opacity(0.045)
        }
        if isEvenRow {
            return Color.primary.opacity(0.015)
        }
        return .clear
    }

    @ViewBuilder
    private func cellView(col: MatrixColumnSpec, state: CellVisual) -> some View {
        switch state {
        case .none:
            Text("—")
                .font(.system(size: 10, weight: .light))
                .foregroundStyle(Color.secondary.opacity(0.24))

        case .tccGranted(let systemScope):
            ZStack(alignment: .topTrailing) {
                Image(systemName: "checkmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(col.tint)
                    .frame(width: 24, height: 22)
                    .background(col.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(col.tint.opacity(0.28), lineWidth: 0.8)
                    )

                if systemScope {
                    Circle()
                        .fill(Color.nsCyan)
                        .frame(width: 5.5, height: 5.5)
                        .offset(x: 2, y: -2)
                }
            }

        case .liveObserved:
            Image(systemName: "waveform")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(col.tint)
                .frame(width: 24, height: 22)
                .background(col.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(col.tint.opacity(0.25), style: StrokeStyle(lineWidth: 0.8, dash: [2, 1.5]))
                )

        case .denied:
            Image(systemName: "xmark")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(Color.nsCrimson)
                .frame(width: 22, height: 20)
                .background(Color.nsCrimson.opacity(0.11), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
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
