import AppKit
import NoSnitchCore
import SwiftUI

// MARK: - Semantic Precision Accent Palette

extension Color {
    static let nsAmber = Color(red: 0.94, green: 0.58, blue: 0.10)
    static let nsEmerald = Color(red: 0.08, green: 0.72, blue: 0.48)
    static let nsCyan = Color(red: 0.06, green: 0.60, blue: 0.88)
    static let nsViolet = Color(red: 0.49, green: 0.34, blue: 0.92)
    static let nsCrimson = Color(red: 0.90, green: 0.24, blue: 0.34)
}

extension PermissionCategory {
    var tintColor: Color {
        switch self {
        case .camera: return .nsEmerald
        case .microphone: return .nsAmber
        case .screenRecording: return .nsViolet
        case .location: return .nsCyan
        case .fullDiskAccess, .accessibility, .inputMonitoring: return .nsCrimson
        case .photos, .contacts, .calendar, .reminders: return .teal
        case .filesAndFolders, .automation: return .indigo
        case .bluetooth, .localNetwork: return .blue
        case .speechRecognition: return .pink
        case .other: return .secondary
        }
    }

    var shortMatrixTitle: String {
        switch self {
        case .camera: return "摄像头"
        case .microphone: return "麦克风"
        case .screenRecording: return "录屏"
        case .location: return "定位"
        case .fullDiskAccess: return "全盘访问"
        case .accessibility: return "辅助功能"
        case .inputMonitoring: return "输入监控"
        case .filesAndFolders: return "文件夹"
        case .photos: return "相册"
        case .contacts: return "通讯录"
        case .automation: return "自动化"
        case .calendar: return "日历"
        case .reminders: return "提醒"
        case .bluetooth: return "蓝牙"
        case .localNetwork: return "局域网"
        case .speechRecognition: return "语音"
        case .other: return "其他"
        }
    }
}

extension AccessOutcome {
    var tintColor: Color {
        switch self {
        case .active: return .nsAmber
        case .ended: return .secondary
        case .allowed: return .nsEmerald
        case .denied: return .nsCrimson
        case .revoked: return .pink
        case .unknown: return .secondary
        }
    }
}

extension AppPermissionSummary {
    enum PrivacyExposureLevel {
        case high
        case moderate
        case minimal

        var label: String {
            switch self {
            case .high: return "高敏权限"
            case .moderate: return "常规权限"
            case .minimal: return "低风险"
            }
        }

        var tint: Color {
            switch self {
            case .high: return .nsCrimson
            case .moderate: return .nsCyan
            case .minimal: return .secondary
            }
        }
    }

    var exposureLevel: PrivacyExposureLevel {
        if grantedCategories.contains(where: { $0.isHighSensitivity }) {
            return .high
        }
        if !grantedCategories.isEmpty {
            return .moderate
        }
        return .minimal
    }
}

// MARK: - Content Layer: Neutral Architectural Surface Card
// Follows Apple WWDC25 Liquid Glass HIG: content surfaces are crisp, neutral, and untinted
// (never drenched in pastel colors and never stacking glass-on-glass), while floating bars use untinted Liquid Glass.

struct SurfaceCard<Content: View>: View {
    var cornerRadius: CGFloat = 14
    var padding: CGFloat = 16
    var accentBorder: Color? = nil
    var isSelected: Bool = false
    var isHovered: Bool = false
    @ViewBuilder var content: () -> Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content()
            .padding(padding)
            .background {
                shape.fill(
                    colorScheme == .dark
                        ? Color.white.opacity(isSelected ? 0.085 : (isHovered ? 0.065 : 0.045))
                        : Color(nsColor: .controlBackgroundColor).opacity(isSelected ? 0.96 : 0.86)
                )
            }
            .overlay {
                if isSelected, let accent = accentBorder {
                    shape.strokeBorder(accent.opacity(0.65), lineWidth: 1.5)
                } else if isHovered, let accent = accentBorder {
                    shape.strokeBorder(accent.opacity(0.32), lineWidth: 1)
                } else {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [Color.white.opacity(0.14), Color.white.opacity(0.05)]
                                : [Color.black.opacity(0.06), Color.black.opacity(0.10)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.8
                    )
                }
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.24 : 0.035),
                radius: isHovered ? 10 : 6,
                x: 0,
                y: 2
            )
    }
}

/// Pure untinted macOS 26 Liquid Glass floating bar for secondary controls floating directly above scrolling content.
struct FloatingLiquidBar<Content: View>: View {
    var cornerRadius: CGFloat = 999
    var hPadding: CGFloat = 12
    var vPadding: CGFloat = 7
    @ViewBuilder var content: () -> Content

    var body: some View {
        if cornerRadius >= 100 {
            content()
                .padding(.horizontal, hPadding)
                .padding(.vertical, vPadding)
                .glassEffect(.regular, in: Capsule())
        } else {
            content()
                .padding(.horizontal, hPadding)
                .padding(.vertical, vPadding)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}

// MARK: - Crisp UI Atoms (Zero Nested Glass-on-Glass)

struct LivePulseDot: View {
    var color: Color = .nsAmber
    var size: CGFloat = 7
    @State private var pulsing = false

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.32))
                .frame(width: size * 2.1, height: size * 2.1)
                .scaleEffect(pulsing ? 1.18 : 0.55)
                .opacity(pulsing ? 0.0 : 0.85)

            Circle()
                .fill(color)
                .frame(width: size, height: size)
        }
        .frame(width: size * 2.1, height: size * 2.1)
        .onAppear {
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) {
                pulsing = true
            }
        }
    }
}

struct AppIconView: View {
    let bundleID: String
    let path: String?
    var size: CGFloat = 28

    var body: some View {
        Image(nsImage: SystemIntegrationService.shared.appIcon(bundleID: bundleID, path: path))
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            .shadow(color: .black.opacity(0.10), radius: 1.5, y: 1)
    }
}

struct CategoryPill: View {
    let category: PermissionCategory
    var compact: Bool = false

    var body: some View {
        HStack(spacing: compact ? 3.5 : 4.5) {
            Image(systemName: category.sfSymbol)
                .font(.system(size: compact ? 9.5 : 10.5, weight: .semibold))
            Text(category.shortMatrixTitle)
                .font(.system(size: compact ? 10 : 11, weight: .semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, compact ? 7 : 8.5)
        .padding(.vertical, compact ? 2 : 3)
        .foregroundStyle(category.tintColor)
        .background(category.tintColor.opacity(0.11), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(category.tintColor.opacity(0.20), lineWidth: 0.7)
        )
    }
}

struct OutcomeBadge: View {
    let outcome: AccessOutcome

    var body: some View {
        HStack(spacing: 4) {
            if outcome == .active {
                LivePulseDot(color: outcome.tintColor, size: 5)
            } else {
                Circle()
                    .fill(outcome.tintColor)
                    .frame(width: 5, height: 5)
            }
            Text(outcome.displayName)
                .font(.system(size: 10.5, weight: .semibold))
        }
        .padding(.horizontal, 7.5)
        .padding(.vertical, 2)
        .foregroundStyle(outcome.tintColor)
        .background(outcome.tintColor.opacity(0.10), in: Capsule())
    }
}

struct CompactActionIconButton: View {
    let symbol: String
    let helpText: String
    var tint: Color = .secondary
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hovered ? Color.primary : tint)
                .frame(width: 24, height: 24)
                .background(
                    hovered ? Color.primary.opacity(0.09) : Color.primary.opacity(0.045),
                    in: Circle()
                )
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(helpText)
    }
}

// MARK: - Time & Metric Formatters

enum TimeFormatters {
    static let shortTime: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    static let hourMinute: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    static let fullDateTime: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static let daySectionFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        return f
    }()

    static func daySectionTitle(for date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) {
            return "今天 · \(daySectionFormatter.string(from: date))"
        }
        if cal.isDateInYesterday(date) {
            return "昨天 · \(daySectionFormatter.string(from: date))"
        }
        return daySectionFormatter.string(from: date)
    }

    static func relativeOrShort(_ date: Date) -> String {
        let now = Date()
        let diff = now.timeIntervalSince(date)
        if diff < 60 { return "刚刚" }
        if diff < 3600 { return "\(Int(diff / 60)) 分钟前" }
        if Calendar.current.isDateInToday(date) {
            return "今天 \(shortTime.string(from: date))"
        }
        if Calendar.current.isDateInYesterday(date) {
            return "昨天 \(hourMinute.string(from: date))"
        }
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: date)
    }

    static func liveElapsed(since date: Date, now: Date) -> String {
        let total = max(0, Int(now.timeIntervalSince(date)))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    static func formatDurationCompact(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        if total <= 0 { return "0 秒" }
        if total < 60 { return "\(total) 秒" }
        if total < 3600 {
            let m = total / 60
            let s = total % 60
            return s == 0 ? "\(m) 分钟" : "\(m)分\(s)秒"
        }
        let h = total / 3600
        let m = (total % 3600) / 60
        return m == 0 ? "\(h) 小时" : "\(h)小时\(m)分"
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
