import AppKit
import NoSnitchCore
import SwiftUI

// MARK: - Precision Luminous Accent Palette (Optimized for Dark Optical Liquid Glass)

extension Color {
    static let nsAmber = Color(red: 1.00, green: 0.68, blue: 0.20)
    static let nsEmerald = Color(red: 0.18, green: 0.90, blue: 0.64)
    static let nsCyan = Color(red: 0.22, green: 0.80, blue: 1.00)
    static let nsViolet = Color(red: 0.64, green: 0.46, blue: 1.00)
    static let nsCrimson = Color(red: 1.00, green: 0.36, blue: 0.46)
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

// MARK: - Native AppKit Behind-Window Smoked Glass Vibrancy + Window Transparency Configurator

/// Configures the hosting `NSWindow` for full-bleed transparent titlebar and genuine behind-window desktop blur.
/// Automatically switches to an opaque deep smoked surface during macOS Full Screen Space transitions so
/// WindowServer does not stall recompositing behind-window desktop vibrancy over an empty fullscreen Space.
struct TransparentGlassWindowConfigurator: NSViewRepresentable {
    var isMenuBarPopover: Bool = false

    @MainActor
    final class Coordinator {
        var configuredWindowNumber: Int?
        nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

        func attachFullScreenObservers(to window: NSWindow, effectView: NSVisualEffectView) {
            removeObservers()
            let nc = NotificationCenter.default
            let deepBg = NSColor(red: 0.04, green: 0.06, blue: 0.11, alpha: 1.0)

            let willEnter = nc.addObserver(
                forName: NSWindow.willEnterFullScreenNotification,
                object: window,
                queue: .main
            ) { [weak window, weak effectView] _ in
                MainActor.assumeIsolated {
                    effectView?.isHidden = true
                    window?.backgroundColor = deepBg
                    window?.isOpaque = true
                }
            }

            let didExit = nc.addObserver(
                forName: NSWindow.didExitFullScreenNotification,
                object: window,
                queue: .main
            ) { [weak window, weak effectView] _ in
                MainActor.assumeIsolated {
                    window?.isOpaque = false
                    window?.backgroundColor = .clear
                    effectView?.isHidden = false
                    effectView?.state = .active
                }
            }

            observers = [willEnter, didExit]
        }

        func removeObservers() {
            let nc = NotificationCenter.default
            for token in observers {
                nc.removeObserver(token)
            }
            observers.removeAll()
        }

        deinit {
            let tokens = observers
            for token in tokens {
                NotificationCenter.default.removeObserver(token)
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSVisualEffectView {
        let effectView = NSVisualEffectView()
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.appearance = NSAppearance(named: .darkAqua)
        effectView.isEmphasized = true
        let coordinator = context.coordinator
        DispatchQueue.main.async {
            configureWindowIfNeeded(for: effectView, coordinator: coordinator)
        }
        return effectView
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.window == nil || context.coordinator.configuredWindowNumber != nsView.window?.windowNumber {
            let coordinator = context.coordinator
            DispatchQueue.main.async {
                configureWindowIfNeeded(for: nsView, coordinator: coordinator)
            }
        }
    }

    private func configureWindowIfNeeded(for effectView: NSVisualEffectView, coordinator: Coordinator) {
        guard let window = effectView.window else { return }
        guard coordinator.configuredWindowNumber != window.windowNumber else { return }
        coordinator.configuredWindowNumber = window.windowNumber

        let isFullScreen = window.styleMask.contains(.fullScreen)
        window.appearance = NSAppearance(named: .darkAqua)
        if isFullScreen {
            window.isOpaque = true
            window.backgroundColor = NSColor(red: 0.04, green: 0.06, blue: 0.11, alpha: 1.0)
            effectView.isHidden = true
        } else {
            window.isOpaque = false
            window.backgroundColor = .clear
        }

        if !isMenuBarPopover {
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            window.styleMask.insert(.fullSizeContentView)
            window.isMovableByWindowBackground = true
            coordinator.attachFullScreenObservers(to: window, effectView: effectView)
        }
    }
}

/// GPU-scaled pre-rendered caustic light layer (`640×400` CGImage rendered once per mode).
/// Replaces per-frame `GeometryReader` + three 5000px `RadialGradient` reallocations during fullscreen/live resize.
private struct PreRenderedCausticLayerView: NSViewRepresentable {
    var hasActiveSensors: Bool

    private static let normalCausticImage: CGImage? = renderCausticImage(alerting: false)
    private static let alertCausticImage: CGImage? = renderCausticImage(alerting: true)

    final class Coordinator {
        var lastAlertState: Bool?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        if let layer = view.layer {
            layer.contentsGravity = .resize
            layer.minificationFilter = .trilinear
            layer.magnificationFilter = .trilinear
            layer.contents = hasActiveSensors ? Self.alertCausticImage : Self.normalCausticImage
        }
        context.coordinator.lastAlertState = hasActiveSensors
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard context.coordinator.lastAlertState != hasActiveSensors else { return }
        context.coordinator.lastAlertState = hasActiveSensors
        guard let layer = nsView.layer else { return }

        let target = hasActiveSensors ? Self.alertCausticImage : Self.normalCausticImage
        let transition = CATransition()
        transition.type = .fade
        transition.duration = 0.45
        layer.add(transition, forKey: "causticFade")
        layer.contents = target
    }

    private static func renderCausticImage(alerting: Bool) -> CGImage? {
        let width = 640
        let height = 400
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        let w = CGFloat(width)
        let h = CGFloat(height)

        // Subtle dark smoked veil (semi-transparent so desktop wallpaper bleeds through in windowed mode)
        ctx.setFillColor(CGColor(red: 0.04, green: 0.06, blue: 0.11, alpha: 0.54))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        func drawOrb(center: CGPoint, radius: CGFloat, stops: [(CGColor, CGFloat)]) {
            let colors = stops.map(\.0) as CFArray
            let locs = stops.map(\.1)
            guard let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locs) else { return }
            ctx.drawRadialGradient(
                grad,
                startCenter: center,
                startRadius: 4,
                endCenter: center,
                endRadius: radius,
                options: []
            )
        }

        // CoreGraphics origin is bottom-left; top-left is y ~ 0.82 * h
        let primaryRGB: (CGFloat, CGFloat, CGFloat) = alerting ? (1.00, 0.68, 0.20) : (0.22, 0.80, 1.00)
        drawOrb(
            center: CGPoint(x: w * 0.26, y: h * 0.80),
            radius: w * 0.45,
            stops: [
                (CGColor(red: primaryRGB.0, green: primaryRGB.1, blue: primaryRGB.2, alpha: 0.24), 0.0),
                (CGColor(red: primaryRGB.0, green: primaryRGB.1, blue: primaryRGB.2, alpha: 0.06), 0.52),
                (CGColor(red: primaryRGB.0, green: primaryRGB.1, blue: primaryRGB.2, alpha: 0.0), 1.0),
            ]
        )

        // Bottom-right Deep Indigo-Violet Caustic Orb
        drawOrb(
            center: CGPoint(x: w * 0.78, y: h * 0.22),
            radius: w * 0.48,
            stops: [
                (CGColor(red: 0.64, green: 0.46, blue: 1.00, alpha: 0.22), 0.0),
                (CGColor(red: 0.22, green: 0.30, blue: 0.88, alpha: 0.07), 0.55),
                (CGColor(red: 0.22, green: 0.30, blue: 0.88, alpha: 0.0), 1.0),
            ]
        )

        // Upper-right Emerald Rim Light
        drawOrb(
            center: CGPoint(x: w * 0.66, y: h * 0.68),
            radius: w * 0.32,
            stops: [
                (CGColor(red: 0.18, green: 0.90, blue: 0.64, alpha: 0.14), 0.0),
                (CGColor(red: 0.18, green: 0.90, blue: 0.64, alpha: 0.0), 1.0),
            ]
        )

        return ctx.makeImage()
    }
}

/// Translucent behind-window smoked glass canvas + pre-rendered GPU-scaled chromatic caustics
/// so `.glassEffect(.clear)` and `.glassEffect(.regular)` refract vivid color gradients and desktop wallpaper
/// with zero resize/fullscreen layout or texture-reallocation overhead.
struct LiquidGlassWindowBackdrop: View {
    var hasActiveSensors: Bool = false
    var isMenuBarPopover: Bool = false

    var body: some View {
        ZStack {
            TransparentGlassWindowConfigurator(isMenuBarPopover: isMenuBarPopover)
            PreRenderedCausticLayerView(hasActiveSensors: hasActiveSensors)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// MARK: - Pure Native macOS 26 `.glassEffect` Surfaces (Zero Pastel Wash, Zero Blurred-Text Z-Order Bug!)

enum GlassDensity {
    /// Crystal-clear optical Liquid Glass (`.clear`) for Bento data cards — lets caustics & wallpaper refract through with bright white specular rims.
    case clear
    /// Frosted optical Liquid Glass (`.regular`) for floating bars, floating sidebar island, and floating inspector drawers.
    case regular
}

/// Genuine macOS 26 `.glassEffect` card — untinted crystal glass by default so it NEVER looks like pastel plastic.
struct LiquidCard<Content: View>: View {
    var cornerRadius: CGFloat = 18
    var padding: CGFloat = 16
    var density: GlassDensity = .clear
    var subtleTint: Color? = nil
    var interactive: Bool = false
    var isSelected: Bool = false
    @ViewBuilder var content: () -> Content

    private var glassValue: Glass {
        let base: Glass = (density == .regular) ? .regular : .clear
        let tinted: Glass = if let subtleTint {
            base.tint(subtleTint.opacity(0.14))
        } else {
            base
        }
        return interactive ? tinted.interactive(true) : tinted
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content()
            .padding(padding)
            .glassEffect(glassValue, in: shape)
            .overlay {
                if isSelected {
                    shape.strokeBorder(
                        (subtleTint ?? Color.nsCyan).opacity(0.75),
                        lineWidth: 1.4
                    )
                }
            }
    }
}

/// Pure SwiftUI GPU-composited smoked-crystal card for high-count scrolling rows (Timeline & Cards Grid).
/// Avoids creating hundreds of heavy AppKit `NSGlassEffectView` / `CABackdropLayer` bridges inside `LazyVStack`,
/// keeping tab switching and 120Hz ProMotion scrolling completely jank-free while preserving optical glass aesthetics.
struct CrystalRowCard<Content: View>: View {
    var cornerRadius: CGFloat = 15
    var padding: CGFloat = 12
    var accent: Color? = nil
    var isSelected: Bool = false
    var isHovered: Bool = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content()
            .padding(padding)
            .background {
                shape.fill(
                    LinearGradient(
                        colors: isSelected
                            ? [(accent ?? .nsCyan).opacity(0.20), Color.white.opacity(0.06)]
                            : (isHovered
                                ? [Color.white.opacity(0.095), Color.white.opacity(0.045)]
                                : [Color.white.opacity(0.062), Color.white.opacity(0.025)]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: isSelected
                            ? [(accent ?? .nsCyan).opacity(0.78), (accent ?? .nsCyan).opacity(0.32)]
                            : (isHovered
                                ? [Color.white.opacity(0.34), (accent ?? .white).opacity(0.16)]
                                : [Color.white.opacity(0.19), Color.white.opacity(0.05)]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: isSelected ? 1.4 : 0.85
                )
            }
    }
}

/// Lightweight GPU-composited circular icon button for row hover actions (zero `NSGlassEffectView` instantiation spike on hover).
struct FastGlassIconButton: View {
    let symbol: String
    let helpText: String
    var tint: Color = .white
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .background(
                    hovered ? Color.white.opacity(0.20) : Color.white.opacity(0.10),
                    in: Circle()
                )
                .overlay(
                    Circle()
                        .strokeBorder(Color.white.opacity(hovered ? 0.42 : 0.20), lineWidth: 0.75)
                )
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(helpText)
    }
}

/// Liquid Glass Segmented Switcher — NEVER puts `.glassEffect` inside `.background` inside `GlassEffectContainer`
/// (which caused `NSGlassEffectContainerView` z-order elevation to blur text). Instead applies `.glassEffect`
/// directly to the active pill or uses clean `matchedGeometryEffect` specular lens inside a `.glassEffect(.regular)` capsule!
struct GlassSegmentedControl<Item: Identifiable & Equatable>: View where Item.ID: Hashable {
    let items: [Item]
    @Binding var selection: Item
    var accent: Color = .nsCyan
    var title: (Item) -> String
    var symbol: ((Item) -> String?)? = nil

    @Namespace private var dropletNS

    var body: some View {
        HStack(spacing: 3) {
            ForEach(items) { item in
                let isSelected = selection == item
                Button {
                    withAnimation(.bouncy(duration: 0.34, extraBounce: 0.08)) {
                        selection = item
                    }
                } label: {
                    HStack(spacing: 5) {
                        if let icon = symbol?(item) {
                            Image(systemName: icon)
                                .font(.system(size: 11, weight: .semibold))
                        }
                        Text(title(item))
                            .font(.system(size: 11.5, weight: isSelected ? .bold : .medium))
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.68))
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(0.24),
                                            accent.opacity(0.26),
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(Color.white.opacity(0.45), lineWidth: 0.8)
                                )
                                .shadow(color: accent.opacity(0.28), radius: 6, y: 1)
                                .matchedGeometryEffect(id: "activeDroplet", in: dropletNS)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3.5)
        .glassEffect(.regular.interactive(), in: Capsule())
    }
}

/// Interactive Liquid Glass Capsule Toggle — `.glassEffect` applied directly to the button content view (100% sharp text!).
struct GlassCapsuleToggle: View {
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
                    .font(.system(size: 11.5, weight: isOn ? .bold : .medium))
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6.5)
            .foregroundStyle(isOn ? tint : Color.white.opacity(0.75))
            .glassEffect(
                isOn
                    ? .regular.tint(tint.opacity(0.22)).interactive()
                    : .regular.interactive(),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .help(helpText)
    }
}

// MARK: - Luminous UI Atoms

struct LivePulseDot: View {
    var color: Color = .nsAmber
    var size: CGFloat = 7.5
    @State private var pulsing = false

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.36))
                .frame(width: size * 2.2, height: size * 2.2)
                .scaleEffect(pulsing ? 1.2 : 0.55)
                .opacity(pulsing ? 0.0 : 0.85)

            Circle()
                .fill(color)
                .frame(width: size, height: size)
                .shadow(color: color.opacity(0.7), radius: 4)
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
    var size: CGFloat = 34

    var body: some View {
        let tint: Color = isAlerting ? .nsAmber : .nsCyan
        Image(systemName: isAlerting ? "eye.trianglebadge.exclamationmark.fill" : "shield.lefthalf.filled")
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .glassEffect(
                .regular.tint(tint.opacity(0.22)).interactive(),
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
            .shadow(color: .black.opacity(0.28), radius: 3, y: 1.5)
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
        .padding(.horizontal, compact ? 7.5 : 9)
        .padding(.vertical, compact ? 2.5 : 3.5)
        .foregroundStyle(category.tintColor)
        .background(category.tintColor.opacity(0.16), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(category.tintColor.opacity(0.32), lineWidth: 0.75)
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
        .padding(.horizontal, 8)
        .padding(.vertical, 2.5)
        .foregroundStyle(outcome.tintColor)
        .background(outcome.tintColor.opacity(0.15), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(outcome.tintColor.opacity(0.28), lineWidth: 0.75)
        )
    }
}

/// Pure Liquid Glass circular droplet icon button with `.glassEffectTransition(.materialize)`.
struct GlassDropletIconButton: View {
    let symbol: String
    let helpText: String
    var tint: Color = .white
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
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
