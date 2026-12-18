import NoSnitchCore
import SwiftUI

struct PermissionMatrixView: View {
    @Bindable var appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if !appState.hasFullDiskAccess && appState.appSummaries.isEmpty {
                fdaPromptEmptyState
            } else if appState.filteredAppSummaries.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 36))
                        .foregroundStyle(.tertiary)
                    Text("未找到匹配的应用权限记录")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(appState.filteredAppSummaries) { summary in
                    appSummaryRow(summary)
                }
                .listStyle(.inset)
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("搜索应用名、Bundle ID 或权限类型…", text: $appState.matrixSearchText)
                    .textFieldStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))

            Toggle("包含系统进程", isOn: $appState.showSystemProcesses)
                .toggleStyle(.checkbox)
                .controlSize(.small)

            Button {
                appState.refreshSystemDiagnostics()
                Task { await appState.reloadAppSummaries() }
            } label: {
                Label("刷新快照", systemImage: "arrow.clockwise")
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var fdaPromptEmptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.shield")
                .font(.system(size: 42))
                .foregroundStyle(.orange)
            Text("需要授予“完全磁盘访问权限”以构建应用权限矩阵")
                .font(.headline)
            Text("macOS 将应用隐私授权清单存储在受保护的 TCC.db 中。授权后 No Snitch 将以只读方式展示每个应用持有的全部权限与最近一次实际使用时间。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            HStack(spacing: 10) {
                Button("打开系统设置授权") {
                    SystemIntegrationService.shared.openFullDiskAccessSettings()
                }
                .buttonStyle(.borderedProminent)
                Button("重新检测") {
                    appState.refreshSystemDiagnostics()
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private func appSummaryRow(_ summary: AppPermissionSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                AppIconView(bundleID: summary.bundleID, path: summary.appPath, size: 34)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(summary.appName)
                            .font(.headline)
                        if summary.isSystemProcess {
                            Text("Apple / 系统")
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.15), in: Capsule())
                                .foregroundStyle(.secondary)
                        }
                        if appState.settings.mutedBundleIDs.contains(summary.bundleID) {
                            Label("已静默", systemImage: "bell.slash.fill")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(summary.bundleID)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    if let lastUsed = summary.lastUsedAt {
                        Text("最近使用：\(TimeFormatters.relativeOrShort(lastUsed))")
                            .font(.caption)
                            .foregroundStyle(.primary)
                    } else {
                        Text("尚无调用记录")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    Text("已授权 \(summary.grantedPermissions.count) 项 · 累计记录 \(summary.totalEventCount) 条")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Button("查看时间线") {
                    appState.filterTimeline(forBundleID: summary.bundleID)
                }
                .controlSize(.small)
            }

            if !summary.permissions.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(summary.permissions) { perm in
                        Button {
                            SystemIntegrationService.shared.openSystemSettings(for: perm.category)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: perm.category.sfSymbol)
                                    .font(.system(size: 10))
                                Text(perm.category.displayName)
                                    .font(.caption2.weight(.medium))
                                if perm.scope == .system {
                                    Text("系统")
                                        .font(.system(size: 9))
                                        .opacity(0.75)
                                }
                                if !perm.authValue.isGranted {
                                    Text("(\(perm.authValue.displayName))")
                                        .font(.system(size: 9))
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .foregroundStyle(perm.authValue.isGranted ? perm.category.tintColor : Color.secondary)
                            .background(
                                (perm.authValue.isGranted ? perm.category.tintColor : Color.secondary).opacity(0.12),
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                        .help("点击打开“\(perm.category.displayName)”系统隐私设置（\(perm.rawService)）")
                    }
                }
                .padding(.leading, 46)
            }
        }
        .padding(.vertical, 6)
    }
}

/// Simple responsive wrapping horizontal layout for permission badges.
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
