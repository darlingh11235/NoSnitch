import AppKit
import NoSnitchCore
import SwiftUI

// MARK: - Semantic Color Palette

extension Color {
    static let nsAmber = Color(red: 0.96, green: 0.62, blue: 0.14)
    static let nsEmerald = Color(red: 0.12, green: 0.82, blue: 0.58)
    static let nsCyan = Color(red: 0.10, green: 0.74, blue: 0.95)
    static let nsViolet = Color(red: 0.55, green: 0.38, blue: 0.98)
    static let nsCrimson = Color(red: 0.95, green: 0.28, blue: 0.38)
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
            case .high: return "高敏感授权"
            case .moderate: return "常规授权"
            case .minimal: return "仅基础/无授权"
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

// MARK: - Native macOS 26 Translucent Window Vibrancy & Liquid Glass System

/// 100% transparent-base chromatic aura (zero opaque fill) layered over native macOS behind-window translucency.
struct TranslucentAmbientAura: View {
    var hasActiveSensors: Bool = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.clear

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                (hasActiveSensors ? Color.nsAmber : Color.nsCyan).opacity(0.11),
                                .clear,
                            ],
                            center: .center,
                            startRadius: 8,
                            endRadius: max(260, geo.size.width * 0.42)
                        )
                    )
                    .frame(width: geo.size.width * 0.72, height: geo.size.width * 0.72)
                    .offset(x: -geo.size.width * 0.22, y: -geo.size.height * 0.28)

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color.nsViolet.opacity(0.09),
                                .clear,
                            ],
                            center: .center,
                            startRadius: 8,
                            endRadius: max(260, geo.size.width * 0.44)
                        )
                    )
                    .frame(width: geo.size.width * 0.76, height: geo.size.width * 0.76)
                    .offset(x: geo.size.width * 0.28, y: geo.size.height * 0.28)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.6), value: hasActiveSensors)
    }
}

enum LiquidGlassProminence {
    /// Stronger optical refraction & frosting for floating navigation bars, drawers, and active alert banners.
    case regular
    /// High-transmittance clear Liquid Glass for scrollable content cards, letting desktop translucency & underlying light shine through.
    case clear
}

/// Pure native macOS 26 `.glassEffect` container card with optional interactive squish & specular selection rim.
struct GlassBentoCard<Content: View>: View {
    var cornerRadius: CGFloat = 18
    var padding: CGFloat = 16
    var prominence: LiquidGlassProminence = .clear
    var tint: Color? = nil
    var interactive: Bool = false
    var isSelected: Bool = false
    @ViewBuilder var content: () -> Content

    private var configuredGlass: Glass {
        let base: Glass = (prominence == .regular) ? .regular : .clear
        let tinted: Glass = if let tint {
            base.tint(tint.opacity(prominence == .regular ? 0.22 : 0.16))
        } else {
            base
        }
        return interactive ? tinted.interactive(true) : tinted
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content()
            .padding(padding)
            .glassEffect(configuredGlass, in: shape)
            .overlay(
                shape.strokeBorder(
                    isSelected
                        ? (tint ?? Color.accentColor).opacity(0.75)
                        : Color.white.opacity(0.10),
                    lineWidth: isSelected ? 1.5 : 0.6
                )
            )
    }
}

/// Fluid morphing Liquid Glass segmented switcher using `GlassEffectContainer` + `.glassEffectID` + `.matchedGeometry`.
struct LiquidSegmentedPicker<Item: Identifiable & Equatable>: View where Item.ID: Hashable & Sendable {
    let items: [Item]
    @Binding var selection: Item
    var tint: Color = .accentColor
    var title: (Item) -> String
    var symbol: ((Item) -> String?)? = nil

    @Namespace private var morphNamespace

    var body: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 4) {
                ForEach(items) { item in
                    let isSelected = selection == item
                    Button {
                        withAnimation(.bouncy(duration: 0.36, extraBounce: 0.08)) {
                            selection = item
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if let iconName = symbol?(item) {
                                Image(systemName: iconName)
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            Text(title(item))
                                .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6.5)
                        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(.clear)
                                    .glassEffect(
                                        .regular.tint(tint.opacity(0.28)).interactive(),
                                        in: Capsule()
                                    )
                                    .glassEffectID("selectedSegment", in: morphNamespace)
                                    .glassEffectTransition(.matchedGeometry)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3.5)
            .glassEffect(.clear, in: Capsule())
        }
    }
}

/// Interactive Liquid Glass pill toggle that morphs tint and bounce on click.
struct LiquidPillToggle: View {
    let title: String
    let symbol: String
    @Binding var isOn: Bool
    var tint: Color = .nsCyan
    var helpText: String = ""

    var body: some View {
        Button {
            withAnimation(.bouncy(duration: 0.32, extraBounce: 0.08)) {
                isOn.toggle()
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: isOn ? "\(symbol).fill" : symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                Text(title)
                    .font(.system(size: 11.5, weight: isOn ? .semibold : .medium))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6.5)
            .foregroundStyle(isOn ? tint : .secondary)
            .glassEffect(
                isOn
                    ? .regular.tint(tint.opacity(0.26)).interactive()
                    : .clear.interactive(),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .help(helpText)
    }
}

// MARK: - Micro-Animated & Branded Liquid Glass Atoms

struct LivePulseDot: View {
    var color: Color = .nsAmber
    var size: CGFloat = 8
    @State private var pulsing = false

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.34))
                .frame(width: size * 2.2, height: size * 2.2)
                .scaleEffect(pulsing ? 1.18 : 0.55)
                .opacity(pulsing ? 0.0 : 0.85)

            Circle()
                .fill(color)
                .frame(width: size, height: size)
                .shadow(color: color.opacity(0.65), radius: 4)
        }
        .frame(width: size * 2.2, height: size * 2.2)
        .onAppear {
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) {
                pulsing = true
            }
        }
    }
}

struct BrandShieldMark: View {
    var isAlerting: Bool = false
    var size: CGFloat = 32

    var body: some View {
        let tint: Color = isAlerting ? .nsAmber : .nsCyan
        ZStack {
            Image(systemName: isAlerting ? "eye.trianglebadge.exclamationmark.fill" : "shield.lefthalf.filled")
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: size, height: size)
        .glassEffect(
            .regular.tint(tint.opacity(0.30)).interactive(),
            in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        )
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
            .clipShape(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
            .shadow(color: .black.opacity(0.16), radius: 2.5, y: 1)
    }
}

struct CategoryPill: View {
    let category: PermissionCategory
    var compact: Bool = false

    var body: some View {
        HStack(spacing: compact ? 3.5 : 4.5) {
            Image(systemName: category.sfSymbol)
                .font(.system(size: compact ? 9.5 : 11, weight: .semibold))
            Text(category.displayName)
                .font(.system(size: compact ? 10 : 11, weight: .semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, compact ? 7.5 : 9.5)
        .padding(.vertical, compact ? 2.5 : 3.5)
        .foregroundStyle(category.tintColor)
        .glassEffect(.clear.tint(category.tintColor.opacity(0.24)), in: Capsule())
    }
}

struct OutcomeBadge: View {
    let outcome: AccessOutcome

    var body: some View {
        HStack(spacing: 4) {
            if outcome == .active {
                LivePulseDot(color: outcome.tintColor, size: 5.5)
            } else {
                Circle()
                    .fill(outcome.tintColor)
                    .frame(width: 5.5, height: 5.5)
            }
            Text(outcome.displayName)
                .font(.system(size: 10.5, weight: .semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2.5)
        .foregroundStyle(outcome.tintColor)
        .glassEffect(.clear.tint(outcome.tintColor.opacity(0.22)), in: Capsule())
    }
}

struct EngineTelemetryChip: View {
    let active: Bool
    let label: String
    var symbol: String? = nil
    var activeColor: Color = .nsEmerald

    var body: some View {
        HStack(spacing: 4.5) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(active ? activeColor : .secondary)
            } else {
                Circle()
                    .fill(active ? activeColor : Color.secondary.opacity(0.45))
                    .frame(width: 6, height: 6)
            }
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(active ? .primary : .secondary)
        }
        .padding(.horizontal, 8.5)
        .padding(.vertical, 3.5)
        .glassEffect(
            .regular.tint(active ? activeColor.opacity(0.20) : nil),
            in: Capsule()
        )
    }
}

struct GlassIconActionButton: View {
    let symbol: String
    let helpText: String
    var tint: Color = .primary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(
            .regular.tint(tint == .primary ? nil : tint.opacity(0.22)).interactive(),
            in: Circle()
        )
        .glassEffectTransition(.materialize)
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
