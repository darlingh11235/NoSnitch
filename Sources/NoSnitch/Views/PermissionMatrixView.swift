import NoSnitchCore
import SwiftUI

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

    var body: some View {
        GeometryReader { geo in
            let naturalTableMinWidth: CGFloat = 820
            let needsHorizontalScroll = appState.matrixMode == .crossGrid && geo.size.width < (naturalTableMinWidth + 40)

            ScrollView(needsHorizontalScroll ? [.vertical, .horizontal] : [.vertical]) {
                if appState.filteredAppSummaries.isEmpty {
                    if !appState.hasFullDiskAccess && appState.appSummaries.isEmpty {
                        fdaPromptEmptyState
                            .frame(minWidth: geo.size.width - 40)
                            .padding(.top, 70)
                    } else {
                        emptyFilteredState
                            .frame(minWidth: geo.size.width - 40)
                            .padding(.top, 80)
                    }
                } else {
                    Group {
                        switch appState.matrixMode {
                        case .crossGrid:
                            crossMatrixContent(needsHorizontalScroll: needsHorizontalScroll, minWidth: naturalTableMinWidth)
                                .transition(.opacity.combined(with: .scale(scale: 0.985)))
                        case .cards:
                            privacyCardsGridContent
                                .transition(.opacity.combined(with: .scale(scale: 0.985)))
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                    .animation(.bouncy(duration: 0.34, extraBounce: 0.05), value: appState.matrixMode)
                }
            }
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .safeAreaBar(edge: .top) {
                VStack(spacing: 8) {
                    floatingTopControlPods
                    if appState.matrixMode == .crossGrid && !appState.filteredAppSummaries.isEmpty && !needsHorizontalScroll {
                        floatingColumnHeaderPod
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 36)
                .padding(.bottom, 6)
            }
            .safeAreaBar(edge: .trailing) {
                GlassEffectContainer(spacing: 12) {
                    if let summary = appState.selectedAppSummary {
                        appPrivacyGlassDrawer(summary)
                            .frame(width: 344)
                            .padding(.top, 36)
                            .padding(.bottom, 14)
                            .padding(.trailing, 16)
                            .glassEffectTransition(.materialize)
                    }
                }
            }
            .animation(.bouncy(duration: 0.36, extraBounce: 0.06), value: appState.selectedAppSummary?.id)
        }
    }

    // MARK: - 1. Floating Liquid Glass Top Control Pods (Zero Wrapping, Zero Text Blur!)

    private var floatingTopControlPods: some View {
        VStack(spacing: 8) {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    HStack(spacing: 10) {
                        Text("应用权限矩阵")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)

                        Text("\(appState.appSummaries.count) 个应用 · \(appState.highRiskGrantedAppsCount) 高敏")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.nsCyan)
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 2.5)
                            .background(Color.nsCyan.opacity(0.16), in: Capsule())
                    }
                    .padding(.horizontal, 15)
                    .padding(.vertical, 8)
                    .glassEffect(.regular, in: Capsule())

                    Spacer(minLength: 6)

                    GlassSegmentedControl(
                        items: MatrixViewMode.allCases,
                        selection: $appState.matrixMode,
                        accent: .nsCyan,
                        title: { $0.rawValue },
                        symbol: { $0.sfSymbol }
                    )

                    GlassCapsuleToggle(
                        title: "系统进程",
                        symbol: "cpu",
                        isOn: $appState.showSystemProcesses,
                        tint: .nsCyan
                    )

                    GlassDropletIconButton(symbol: "arrow.clockwise", helpText: "刷新 TCC 授权快照") {
                        appState.refreshSystemDiagnostics()
                        Task { await appState.reloadAppSummaries() }
                    }
                }
            }

            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    // Floating Liquid Glass Search Capsule
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.6))
                        TextField("搜索应用名、Bundle ID 或权限类型…", text: $appState.matrixSearchText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5))
                        if !appState.matrixSearchText.isEmpty {
                            Button {
                                appState.matrixSearchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .glassEffect(.regular.interactive(), in: Capsule())

                    GlassSegmentedControl(
                        items: MatrixFilterScope.allCases,
                        selection: $appState.matrixFilterScope,
                        accent: .nsViolet,
                        title: { $0.rawValue }
                    )
                }
            }
        }
    }

    /// Floating 9-Column Liquid Glass Header Bar — scrolling rows refract smoothly underneath!
    private var floatingColumnHeaderPod: some View {
        HStack(spacing: 0) {
            Text("应用名称 / Bundle ID")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(.white.opacity(0.75))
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
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    .frame(width: 52)
                }
                .buttonStyle(.plain)
                .help("点击打开「\(col.title)」系统隐私设置")
            }

            Text("最近活跃")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 92, alignment: .trailing)
                .padding(.trailing, 14)
        }
        .padding(.vertical, 8)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    // MARK: - 2A. Cohesive `.glassEffect(.clear)` 2D Cross-Matrix Table

    private func crossMatrixContent(needsHorizontalScroll: Bool, minWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if needsHorizontalScroll {
                floatingColumnHeaderPod
            }

            if !appState.hasFullDiskAccess {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.badge.magnifyingglass")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.nsCyan)
                    Text("尚未开启「完全磁盘访问」，当前展示实时捕获到的权限调用足迹（波形图标）；授权 FDA 后将自动补全所有静态 TCC 授权勾选项。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.72))
                    Spacer()
                    Button("开启 FDA") {
                        SystemIntegrationService.shared.openFullDiskAccessSettings()
                    }
                    .controlSize(.mini)
                    .buttonStyle(.glass)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            }

            // Unified Crystal-Clear `.glassEffect(.clear)` Matrix Table
            LiquidCard(cornerRadius: 18, padding: 0, density: .clear) {
                VStack(spacing: 0) {
                    ForEach(Array(appState.filteredAppSummaries.enumerated()), id: \.element.id) { idx, summary in
                        CrossMatrixGlassRow(
                            summary: summary,
                            columns: MatrixColumnSpec.allColumns,
                            isEvenRow: idx % 2 == 1,
                            isSelected: appState.selectedAppSummary?.bundleID == summary.bundleID,
                            isMuted: appState.settings.mutedBundleIDs.contains(summary.bundleID)
                        ) {
                            withAnimation(.bouncy(duration: 0.34, extraBounce: 0.06)) {
                                if appState.selectedAppSummary?.bundleID == summary.bundleID {
                                    appState.selectedAppSummary = nil
                                } else {
                                    appState.selectedAppSummary = summary
                                }
                            }
                        }

                        if idx < appState.filteredAppSummaries.count - 1 {
                            Divider()
                                .overlay(Color.white.opacity(0.07))
                                .padding(.leading, 54)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }

            // Legend Footer
            HStack(spacing: 18) {
                legendBadge(color: .nsEmerald, symbol: "checkmark", label: "TCC 静态已授权")
                legendBadge(color: .nsCyan, symbol: "waveform", label: "实时捕获调用活动")
                legendBadge(color: .nsCrimson, symbol: "xmark", label: "已拒绝")
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.nsCyan)
                        .frame(width: 5.5, height: 5.5)
                    Text("右上角蓝点为系统级 (Root) 授权")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.58))
                }
                Spacer()
                Text("点击任意应用行滑出右侧液态玻璃详情抽屉")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .padding(.horizontal, 6)
        }
        .frame(minWidth: needsHorizontalScroll ? minWidth : nil)
    }

    private func legendBadge(color: Color, symbol: String, label: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 18, height: 18)
                .background(color.opacity(0.18), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.65))
        }
    }

    // MARK: - 2B. App Privacy Crystal `.glassEffect(.clear)` Cards Grid

    private var privacyCardsGridContent: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 285, maximum: 400), spacing: 12)],
            spacing: 12
        ) {
            ForEach(appState.filteredAppSummaries) { summary in
                let isSelected = appState.selectedAppSummary?.bundleID == summary.bundleID
                let isMuted = appState.settings.mutedBundleIDs.contains(summary.bundleID)

                Button {
                    withAnimation(.bouncy(duration: 0.34, extraBounce: 0.06)) {
                        appState.selectedAppSummary = isSelected ? nil : summary
                    }
                } label: {
                    LiquidCard(
                        cornerRadius: 18,
                        padding: 15,
                        density: isSelected ? .regular : .clear,
                        subtleTint: isSelected ? summary.exposureLevel.tint : nil,
                        interactive: true,
                        isSelected: isSelected
                    ) {
                        VStack(alignment: .leading, spacing: 11) {
                            HStack(spacing: 11) {
                                AppIconView(bundleID: summary.bundleID, path: summary.appPath, size: 36)

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 5) {
                                        Text(summary.appName)
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        if isMuted {
                                            Image(systemName: "bell.slash.fill")
                                                .font(.system(size: 10))
                                                .foregroundStyle(.white.opacity(0.55))
                                        }
                                    }
                                    Text(summary.bundleID)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.white.opacity(0.55))
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 4)

                                Text(summary.exposureLevel.label)
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .foregroundStyle(summary.exposureLevel.tint)
                                    .background(summary.exposureLevel.tint.opacity(0.16), in: Capsule())
                            }

                            if summary.permissions.isEmpty {
                                Text("暂无权限条目")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.42))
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
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .foregroundStyle(perm.authValue.isGranted ? perm.category.tintColor : .white.opacity(0.55))
                                        .background(
                                            (perm.authValue.isGranted ? perm.category.tintColor : Color.white).opacity(0.14),
                                            in: Capsule()
                                        )
                                    }
                                    if summary.permissions.count > 7 {
                                        Text("+\(summary.permissions.count - 7)")
                                            .font(.system(size: 10, weight: .bold))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(Color.white.opacity(0.12), in: Capsule())
                                            .foregroundStyle(.white.opacity(0.7))
                                    }
                                }
                            }

                            Divider()
                                .overlay(Color.white.opacity(0.09))

                            HStack {
                                if let lastUsed = summary.lastUsedAt {
                                    Text("最近活跃：\(TimeFormatters.relativeOrShort(lastUsed))")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.white.opacity(0.62))
                                } else {
                                    Text("静态授权")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.white.opacity(0.42))
                                }
                                Spacer()
                                Text("\(summary.permissions.count) 项权限 · \(summary.totalEventCount) 条动态")
                                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.62))
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 3. Floating Right-Side Liquid Glass App Privacy Drawer

    private func appPrivacyGlassDrawer(_ summary: AppPermissionSummary) -> some View {
        let appEvents = appState.recentEvents(forBundleID: summary.bundleID, limit: 6)
        let isMuted = appState.settings.mutedBundleIDs.contains(summary.bundleID)

        return LiquidCard(cornerRadius: 22, padding: 18, density: .regular) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 15) {
                    HStack(alignment: .top, spacing: 11) {
                        AppIconView(bundleID: summary.bundleID, path: summary.appPath, size: 42)

                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(summary.appName)
                                .font(.system(size: 15.5, weight: .bold))
                                .foregroundStyle(.white)
                            Text(summary.bundleID)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.58))
                                .textSelection(.enabled)
                        }

                        Spacer(minLength: 4)

                        Button {
                            withAnimation(.bouncy(duration: 0.32)) {
                                appState.selectedAppSummary = nil
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .frame(width: 22, height: 22)
                        }
                        .buttonStyle(.glass)
                    }

                    HStack(spacing: 6) {
                        Text(summary.exposureLevel.label)
                            .font(.system(size: 10.5, weight: .bold))
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 3)
                            .foregroundStyle(summary.exposureLevel.tint)
                            .background(summary.exposureLevel.tint.opacity(0.16), in: Capsule())

                        Text("共 \(summary.permissions.count) 项权限")
                            .font(.system(size: 10.5, weight: .semibold))
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 3)
                            .background(Color.white.opacity(0.10), in: Capsule())
                    }

                    VStack(spacing: 8) {
                        Button {
                            withAnimation(.bouncy(duration: 0.34)) {
                                appState.filterTimeline(forBundleID: summary.bundleID)
                            }
                        } label: {
                            Label("在时间线查看全部 \(summary.totalEventCount) 条记录", systemImage: "waveform.path.ecg.rectangle")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)

                        HStack(spacing: 8) {
                            Button {
                                appState.toggleMute(bundleID: summary.bundleID)
                            } label: {
                                Label(
                                    isMuted ? "取消静默" : "静默通知",
                                    systemImage: isMuted ? "bell.fill" : "bell.slash.fill"
                                )
                                .font(.system(size: 11.5, weight: .medium))
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glass)

                            if summary.appPath != nil {
                                Button {
                                    SystemIntegrationService.shared.revealAppInFinder(path: summary.appPath)
                                } label: {
                                    Label("访达定位", systemImage: "folder.fill")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.glass)
                            }
                        }
                    }

                    Divider()
                        .overlay(Color.white.opacity(0.10))

                    VStack(alignment: .leading, spacing: 8) {
                        Text("权限清单与观测足迹 (\(summary.permissions.count))")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.white.opacity(0.65))

                        ForEach(summary.permissions) { perm in
                            HStack(spacing: 9) {
                                Image(systemName: perm.category.sfSymbol)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(perm.category.tintColor)
                                    .frame(width: 24, height: 24)
                                    .background(perm.category.tintColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                                VStack(alignment: .leading, spacing: 1.5) {
                                    HStack(spacing: 5) {
                                        Text(perm.category.displayName)
                                            .font(.system(size: 12, weight: .semibold))
                                        if perm.isObservedFromLiveEvents {
                                            Text("实时观测")
                                                .font(.system(size: 9, weight: .bold))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.nsCyan.opacity(0.18), in: Capsule())
                                                .foregroundStyle(Color.nsCyan)
                                        } else if perm.scope == .system {
                                            Text("系统级")
                                                .font(.system(size: 9, weight: .bold))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.nsCyan.opacity(0.18), in: Capsule())
                                                .foregroundStyle(Color.nsCyan)
                                        }
                                    }
                                    Text(perm.rawService)
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.white.opacity(0.45))
                                        .lineLimit(1)
                                }

                                Spacer()

                                Text(perm.isObservedFromLiveEvents ? "已调用" : perm.authValue.displayName)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(perm.authValue.isGranted ? Color.nsEmerald : Color.nsCrimson)

                                Button {
                                    SystemIntegrationService.shared.openSystemSettings(for: perm.category)
                                } label: {
                                    Image(systemName: "arrow.up.forward.app")
                                        .font(.system(size: 10.5))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(perm.category.tintColor)
                                .help("跳转系统隐私设置")
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6.5)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }

                    if !appEvents.isEmpty {
                        Divider()
                            .overlay(Color.white.opacity(0.10))

                        VStack(alignment: .leading, spacing: 7) {
                            Text("最近活动摘要")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(.white.opacity(0.65))

                            ForEach(appEvents) { ev in
                                Button {
                                    withAnimation(.bouncy(duration: 0.34)) {
                                        appState.selectedEvent = ev
                                        appState.selectedTab = .timeline
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        CategoryPill(category: ev.category, compact: true)
                                        Text(ev.formattedDuration ?? ev.outcome.displayName)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.white.opacity(0.65))
                                        Spacer()
                                        Text(TimeFormatters.relativeOrShort(ev.timestamp))
                                            .font(.system(size: 10.5).monospacedDigit())
                                            .foregroundStyle(.white.opacity(0.55))
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6)
                                    .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 4. Empty States

    private var fdaPromptEmptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 36, weight: .semibold))
                .foregroundStyle(Color.nsAmber)
            Text("授予「完全磁盘访问权限」以盘点全部静态 TCC 授权")
                .font(.system(size: 16, weight: .bold))
            Text("授权后 No Snitch 将只读扫描 TCC.db，完整构建「应用 × 敏感权限」交叉矩阵。")
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.62))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            HStack(spacing: 10) {
                Button("前往系统设置授权") {
                    SystemIntegrationService.shared.openFullDiskAccessSettings()
                }
                .buttonStyle(.glass)
                Button("重新检测") {
                    appState.refreshSystemDiagnostics()
                }
                .buttonStyle(.glass)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var emptyFilteredState: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.grid.3x3.topleft.filled")
                .font(.system(size: 32))
                .foregroundStyle(.white.opacity(0.45))
            Text("没有匹配当前筛选条件的应用档案")
                .font(.system(size: 15, weight: .bold))
            Button("重置筛选条件") {
                withAnimation(.bouncy(duration: 0.34)) {
                    appState.matrixFilterScope = .all
                    appState.matrixSearchText = ""
                }
            }
            .buttonStyle(.glass)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Cohesive 2D Cross-Matrix Row (Guaranteed Full 230pt+ App Name!)

private struct CrossMatrixGlassRow: View {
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
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            if isMuted {
                                Image(systemName: "bell.slash.fill")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                        }
                        Text(summary.bundleID)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.52))
                            .lineLimit(1)
                    }
                }
                .frame(minWidth: 230, maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 14)

                ForEach(columns) { col in
                    cellView(col: col, state: resolveCell(for: col))
                        .frame(width: 52, height: 42)
                }

                VStack(alignment: .trailing, spacing: 1.5) {
                    if let lastUsed = summary.lastUsedAt {
                        Text(TimeFormatters.relativeOrShort(lastUsed))
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)
                    } else {
                        Text("静态授权")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.38))
                    }
                    if summary.totalEventCount > 0 {
                        Text("\(summary.totalEventCount) 条动态")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.52))
                    }
                }
                .frame(width: 92, alignment: .trailing)
                .padding(.trailing, 14)
            }
            .padding(.vertical, 5.5)
            .background(rowFill)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }

    private var rowFill: Color {
        if isSelected { return Color.nsCyan.opacity(0.18) }
        if hovered { return Color.white.opacity(0.065) }
        if isEvenRow { return Color.white.opacity(0.02) }
        return .clear
    }

    @ViewBuilder
    private func cellView(col: MatrixColumnSpec, state: CellVisual) -> some View {
        switch state {
        case .none:
            Circle()
                .fill(Color.white.opacity(0.12))
                .frame(width: 3.5, height: 3.5)

        case .tccGranted(let systemScope):
            ZStack(alignment: .topTrailing) {
                Image(systemName: "checkmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(col.tint)
                    .frame(width: 24, height: 22)
                    .background(col.tint.opacity(0.18), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(col.tint.opacity(0.38), lineWidth: 0.8)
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
                .background(col.tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(col.tint.opacity(0.35), lineWidth: 0.8)
                )

        case .denied:
            Image(systemName: "xmark")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(Color.nsCrimson)
                .frame(width: 22, height: 20)
                .background(Color.nsCrimson.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }
}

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
