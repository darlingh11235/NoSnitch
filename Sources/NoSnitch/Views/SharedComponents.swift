import AppKit
import NoSnitchCore
import SwiftUI

extension PermissionCategory {
    var tintColor: Color {
        switch self {
        case .camera: return .green
        case .microphone: return .orange
        case .screenRecording: return .purple
        case .location: return .blue
        case .fullDiskAccess, .accessibility, .inputMonitoring: return .red
        case .photos, .contacts, .calendar, .reminders: return .teal
        case .filesAndFolders, .automation: return .indigo
        case .bluetooth, .localNetwork: return .cyan
        case .speechRecognition: return .pink
        case .other: return .secondary
        }
    }
}

extension AccessOutcome {
    var tintColor: Color {
        switch self {
        case .active: return .orange
        case .ended: return .secondary
        case .allowed: return .green
        case .denied: return .red
        case .revoked: return .pink
        case .unknown: return .secondary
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
    }
}

struct CategoryPill: View {
    let category: PermissionCategory
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: category.sfSymbol)
                .font(.system(size: compact ? 10 : 11, weight: .semibold))
            Text(category.displayName)
                .font(.system(size: compact ? 10 : 11, weight: .medium))
                .lineLimit(1)
        }
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, compact ? 2 : 3)
        .foregroundStyle(category.tintColor)
        .background(category.tintColor.opacity(0.13), in: Capsule())
    }
}

struct OutcomeBadge: View {
    let outcome: AccessOutcome

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(outcome.tintColor)
                .frame(width: 6, height: 6)
            Text(outcome.displayName)
                .font(.system(size: 11, weight: .medium))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .foregroundStyle(outcome.tintColor)
        .background(outcome.tintColor.opacity(0.12), in: Capsule())
    }
}

enum TimeFormatters {
    static let shortTime: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    static let fullDateTime: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static func relativeOrShort(_ date: Date) -> String {
        let now = Date()
        let diff = now.timeIntervalSince(date)
        if diff < 60 { return "刚刚" }
        if diff < 3600 { return "\(Int(diff / 60)) 分钟前" }
        if Calendar.current.isDateInToday(date) {
            return "今天 \(shortTime.string(from: date))"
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

    static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
