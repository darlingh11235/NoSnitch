import AppKit
import NoSnitchCore
import SwiftUI

// MARK: - Semantic Color Palette

extension Color {
    static let nsAmber = Color(red: 0.96, green: 0.62, blue: 0.14)
    static let nsEmerald = Color(red: 0.12, green: 0.80, blue: 0.56)
    static let nsCyan = Color(red: 0.10, green: 0.72, blue: 0.92)
    static let nsViolet = Color(red: 0.54, green: 0.36, blue: 0.96)
    static let nsCrimson = Color(red: 0.94, green: 0.28, blue: 0.36)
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

// MARK: - Apple macOS 26 Liquid Glass Design System (+ macOS 15 Graceful Fallback)

struct LiquidGlassContainer<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

struct LiquidGlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    var tint: Color? = nil
    var isClear: Bool = false
    var interactive: Bool = false
    var shape: S

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            let base: Glass = isClear ? .clear : .regular
            let tinted: Glass = tint != nil ? base.tint(tint) : base
            let configured: Glass = interactive ? tinted.interactive(true) : tinted
            content.glassEffect(configured, in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background((tint ?? .clear).opacity(0.10), in: shape)
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.32), .white.opacity(0.06)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                )
        }
    }
}

struct LiquidGlassButtonModifier: ViewModifier {
    var prominent: Bool = false

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            if prominent {
                content.buttonStyle(.glassProminent)
            } else {
                content.buttonStyle(.glass)
            }
        } else {
            if prominent {
                content.buttonStyle(.borderedProminent)
            } else {
                content.buttonStyle(.bordered)
            }
        }
    }
}

extension View {
    func liquidGlass<S: InsettableShape>(
        in shape: S,
        tint: Color? = nil,
        isClear: Bool = false,
        interactive: Bool = false
    ) -> some View {
        modifier(
            LiquidGlassSurfaceModifier(
                tint: tint,
                isClear: isClear,
                interactive: interactive,
                shape: shape
            )
        )
    }

    func liquidGlassButton(prominent: Bool = false) -> some View {
        modifier(LiquidGlassButtonModifier(prominent: prominent))
    }
}

// MARK: - Ambient Aurora Backdrop & Bento Card Containers

struct AmbientGlassBackdrop: View {
    var hasActiveSensors: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            ZStack {
                (colorScheme == .dark
                    ? Color(red: 0.055, green: 0.065, blue: 0.095)
                    : Color(red: 0.955, green: 0.965, blue: 0.985))

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                (hasActiveSensors ? Color.nsAmber : Color.nsCyan)
                                    .opacity(colorScheme == .dark ? 0.18 : 0.14),
                                .clear,
                            ],
                            center: .center,
                            startRadius: 10,
                            endRadius: max(260, geo.size.width * 0.42)
                        )
                    )
                    .frame(width: geo.size.width * 0.75, height: geo.size.width * 0.75)
                    .offset(x: -geo.size.width * 0.24, y: -geo.size.height * 0.30)

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color.nsViolet.opacity(colorScheme == .dark ? 0.15 : 0.10),
                                .clear,
                            ],
                            center: .center,
                            startRadius: 10,
                            endRadius: max(260, geo.size.width * 0.45)
                        )
                    )
                    .frame(width: geo.size.width * 0.80, height: geo.size.width * 0.80)
                    .offset(x: geo.size.width * 0.28, y: geo.size.height * 0.28)

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color.nsEmerald.opacity(colorScheme == .dark ? 0.10 : 0.08),
                                .clear,
                            ],
                            center: .center,
                            startRadius: 10,
                            endRadius: max(200, geo.size.width * 0.32)
                        )
                    )
                    .frame(width: geo.size.width * 0.55, height: geo.size.width * 0.55)
                    .offset(x: geo.size.width * 0.16, y: -geo.size.height * 0.26)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Tactile translucent glass card with specular bevel rim and optional native Liquid Glass refraction.
struct GlassBentoCard<Content: View>: View {
    var cornerRadius: CGFloat = 16
    var padding: CGFloat = 16
    var tint: Color? = nil
    var useNativeLiquidGlass: Bool = false
    var isSelected: Bool = false
    @ViewBuilder var content: () -> Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if useNativeLiquidGlass {
            content()
                .padding(padding)
                .liquidGlass(in: shape, tint: tint?.opacity(0.18))
                .overlay(
                    shape.strokeBorder(
                        isSelected ? (tint ?? Color.accentColor).opacity(0.65) : .clear,
                        lineWidth: 1.5
                    )
                )
        } else {
            content()
                .padding(padding)
                .background {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        if let tint {
                            shape.fill(
                                LinearGradient(
                                    colors: [
                                        tint.opacity(colorScheme == .dark ? 0.14 : 0.09),
                                        tint.opacity(0.02),
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        } else {
                            shape.fill(
                                colorScheme == .dark
                                    ? Color.white.opacity(0.03)
                                    : Color.white.opacity(0.55)
                            )
                        }
                    }
                }
                .overlay(
                    shape.strokeBorder(
                        isSelected
                            ? LinearGradient(
                                colors: [
                                    (tint ?? Color.accentColor).opacity(0.85),
                                    (tint ?? Color.accentColor).opacity(0.35),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            : LinearGradient(
                                colors: [
                                    Color.white.opacity(colorScheme == .dark ? 0.22 : 0.75),
                                    Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                        lineWidth: isSelected ? 1.5 : 1
                    )
                )
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.05),
                    radius: 10,
                    x: 0,
                    y: 4
                )
        }
    }
}

// MARK: - Reusable Micro-Animated & Branded UI Atoms

struct LivePulseDot: View {
    var color: Color = .nsAmber
    var size: CGFloat = 8
    @State private var pulsing = false

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.32))
                .frame(width: size * 2.2, height: size * 2.2)
                .scaleEffect(pulsing ? 1.15 : 0.55)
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
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: isAlerting
                            ? [Color.nsAmber, Color(red: 0.92, green: 0.36, blue: 0.16)]
                            : [Color.nsCyan, Color(red: 0.24, green: 0.34, blue: 0.88)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.38), lineWidth: 1)
                )
                .shadow(
                    color: (isAlerting ? Color.nsAmber : Color.nsCyan).opacity(0.32),
                    radius: 6,
                    y: 2
                )

            Image(systemName: isAlerting ? "eye.trianglebadge.exclamationmark.fill" : "shield.lefthalf.filled")
                .font(.system(size: size * 0.50, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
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
            .shadow(color: .black.opacity(0.14), radius: 2, y: 1)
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
        .padding(.horizontal, compact ? 7 : 9)
        .padding(.vertical, compact ? 2.5 : 3.5)
        .foregroundStyle(category.tintColor)
        .background(category.tintColor.opacity(0.14), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(category.tintColor.opacity(0.24), lineWidth: 0.75)
        )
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
        .padding(.horizontal, 7.5)
        .padding(.vertical, 2.5)
        .foregroundStyle(outcome.tintColor)
        .background(outcome.tintColor.opacity(0.13), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(outcome.tintColor.opacity(0.22), lineWidth: 0.75)
        )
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
                    .fill(active ? activeColor : Color.secondary.opacity(0.42))
                    .frame(width: 6, height: 6)
            }
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(active ? .primary : .secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .liquidGlass(in: Capsule(), tint: active ? activeColor.opacity(0.15) : nil)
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
                .frame(width: 24, height: 24)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .liquidGlass(in: Circle(), interactive: true)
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
