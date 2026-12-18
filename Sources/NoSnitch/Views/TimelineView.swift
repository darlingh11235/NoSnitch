import NoSnitchCore
import SwiftUI

struct TimelineAuditView: View {
    @Bindable var appState: AppState

    private let quickCategories: [PermissionCategory] = [
        .camera, .microphone, .screenRecording, .location,
        .fullDiskAccess, .filesAndFolders, .photos, .contacts, .accessibility,
    ]

    var body: some View {
        VStack(spacing: 0) {
            toolbarHeader

            Divider()

            if !appState.visibleActiveSessions.isEmpty {
                liveActiveBanner
                Divider()
            }

            HSplitView {
                eventsListPane
                    .frame(minWidth: 420)

                if let selected = appState.selectedEvent {
                    eventInspectorPane(selected)
                        .frame(minWidth: 280, idealWidth: 310, maxWidth: 360)
                }
            }
        }
    }

    private var toolbarHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("搜索应用名、Bundle ID、服务或详情…", text: $appState.searchText)
                        .textFieldStyle(.plain)
                    if !appState.searchText.isEmpty {
                        Button {
                            appState.searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))

                Picker("时间范围", selection: $appState.selectedRange) {
                    ForEach(TimelineRange.allCases) { range in
                        Text(range.rawValue).tag(range)
                    }
                }
                .labelsHidden()
                .frame(width: 120)

                Menu {
                    Button("导出 CSV 审计报告") {
                        appState.exportAuditReport(format: .csv)
                    }
                    Button("导出 JSON 审计报告") {
                        appState.exportAuditReport(format: .json)
                    }
                } label: {
                    Label("导出", systemImage: "square.and.arrow.up")
                }
                .menuStyle(.borderedButton)
                .frame(width: 82)
            }

            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        filterChip(title: "全部权限", isSelected: appState.selectedCategory == nil) {
                            appState.selectedCategory = nil
                        }
                        ForEach(quickCategories) { cat in
                            filterChip(
                                title: cat.displayName,
                                symbol: cat.sfSymbol,
                                tint: cat.tintColor,
                                isSelected: appState.selectedCategory == cat
                            ) {
                                appState.selectedCategory = (appState.selectedCategory == cat) ? nil : cat
                            }
                        }
                    }
                }

                Divider()
                    .frame(height: 16)

                Toggle("系统进程", isOn: $appState.showSystemProcesses)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)

                Toggle("原始明细", isOn: $appState.showRawEvents)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .help("展开被聚合的底层高频 TCC 校验明细")
            }

            if let bundleFilter = appState.selectedBundleFilter {
                HStack(spacing: 6) {
                    Label("当前筛选应用：\(bundleFilter)", systemImage: "line.3.horizontal.decrease.circle.fill")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                    Button("清除") {
                        appState.clearBundleFilter()
                    }
                    .controlSize(.mini)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func filterChip(
        title: String,
        symbol: String? = nil,
        tint: Color = .accentColor,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 10))
                }
                Text(title)
                    .font(.caption.weight(isSelected ? .semibold : .regular))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundStyle(isSelected ? Color.white : .primary)
            .background(isSelected ? tint : Color.secondary.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var liveActiveBanner: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(appState.visibleActiveSessions) { session in
                        HStack(spacing: 10) {
                            AppIconView(bundleID: session.appBundleID, path: session.appPath, size: 28)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(session.appName)
                                        .font(.subheadline.weight(.semibold))
                                    CategoryPill(category: session.category, compact: true)
                                }
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(Color.orange)
                                        .frame(width: 6, height: 6)
                                    Text("实时占用 \(TimeFormatters.liveElapsed(since: session.startedAt, now: context.date))")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    if let dev = session.deviceName {
                                        Text("· \(dev)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            Button("隐私设置") {
                                SystemIntegrationService.shared.openSystemSettings(for: session.category)
                            }
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(session.category.tintColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(session.category.tintColor.opacity(0.25), lineWidth: 1)
                        )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
    }

    private var eventsListPane: some View {
        Group {
            if appState.timelineEvents.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 36))
                        .foregroundStyle(.tertiary)
                    Text("当前筛选条件下暂无权限使用记录")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    Text("当应用开启摄像头、麦克风、录屏、定位或触发 TCC 授权变更时，这里会自动记录并展示。")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 340)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(appState.timelineEvents, selection: Binding(
                    get: { appState.selectedEvent?.id },
                    set: { id in
                        appState.selectedEvent = appState.timelineEvents.first { $0.id == id }
                    }
                )) { event in
                    eventRow(event)
                        .tag(event.id)
                }
                .listStyle(.inset)
            }
        }
    }

    private func eventRow(_ event: PermissionEvent) -> some View {
        HStack(spacing: 12) {
            AppIconView(bundleID: event.appBundleID, path: event.appPath, size: 30)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(event.appName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)

                    if event.isSystemProcess {
                        Text("系统")
                            .font(.system(size: 9, weight: .semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.18), in: Capsule())
                            .foregroundStyle(.secondary)
                    }

                    CategoryPill(category: event.category, compact: true)
                    OutcomeBadge(outcome: event.outcome)

                    if event.rawEventCount > 1 {
                        Text("×\(event.rawEventCount)")
                            .font(.caption2.monospacedDigit())
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }

                    Spacer()

                    Text(TimeFormatters.relativeOrShort(event.timestamp))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 8) {
                    Text(event.kind.displayName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    if let dur = event.formattedDuration, event.kind == .sensorSession {
                        Label("持续 \(dur)", systemImage: "clock")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    if !event.details.isEmpty {
                        Text(event.details)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func eventInspectorPane(_ event: PermissionEvent) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    AppIconView(bundleID: event.appBundleID, path: event.appPath, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.appName)
                            .font(.headline)
                        Text(event.appBundleID)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    Button {
                        appState.selectedEvent = nil
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                }

                HStack(spacing: 8) {
                    CategoryPill(category: event.category)
                    OutcomeBadge(outcome: event.outcome)
                }

                Divider()

                Group {
                    inspectorRow("事件类型", event.kind.displayName)
                    inspectorRow("开始时间", TimeFormatters.fullDateTime.string(from: event.timestamp))
                    if let end = event.endTimestamp {
                        inspectorRow("结束时间", TimeFormatters.fullDateTime.string(from: end))
                    }
                    if let dur = event.formattedDuration {
                        inspectorRow("持续时长", dur)
                    }
                    inspectorRow("原始服务名", event.rawService)
                    inspectorRow("采集来源", event.source.displayName)
                    if let pid = event.pid {
                        inspectorRow("进程 PID", "\(pid)")
                    }
                    if event.rawEventCount > 1 {
                        inspectorRow("聚合次数", "\(event.rawEventCount) 次同类校验")
                    }
                    if let path = event.appPath {
                        inspectorRow("应用路径", path)
                    }
                }

                if !event.details.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("原始摘要")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(event.details)
                            .font(.caption.monospaced())
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
                            .textSelection(.enabled)
                    }
                }

                Divider()

                VStack(spacing: 8) {
                    Button {
                        SystemIntegrationService.shared.openSystemSettings(for: event.category)
                    } label: {
                        Label("打开系统隐私设置（\(event.category.displayName)）", systemImage: "gearshape.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    let isMuted = appState.settings.mutedBundleIDs.contains(event.appBundleID)
                    Button {
                        appState.toggleMute(bundleID: event.appBundleID)
                    } label: {
                        Label(
                            isMuted ? "移出通知白名单" : "加入通知白名单（静默该应用）",
                            systemImage: isMuted ? "bell.fill" : "bell.slash"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    if event.appPath != nil {
                        Button {
                            SystemIntegrationService.shared.revealAppInFinder(path: event.appPath)
                        } label: {
                            Label("在访达中显示应用", systemImage: "folder")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .padding(16)
        }
        .background(.background.secondary)
    }

    private func inspectorRow(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption)
                .textSelection(.enabled)
        }
    }
}
