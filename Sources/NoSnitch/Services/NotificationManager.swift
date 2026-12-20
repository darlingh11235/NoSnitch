import AppKit
import Foundation
import NoSnitchCore
import UserNotifications

@MainActor
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    private var lastNotificationTimes: [String: Date] = [:]
    private let isBundledApp: Bool

    override init() {
        self.isBundledApp = Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
        super.init()
        if isBundledApp {
            let center = UNUserNotificationCenter.current()
            center.delegate = self
            registerCategories(center: center)
        }
    }

    func requestAuthorizationIfNeeded() {
        guard isBundledApp else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func notifyIfEligible(event: PermissionEvent, settings: AppSettings) {
        guard isBundledApp else { return }
        guard settings.shouldNotify(for: event) else { return }

        let key = "\(event.appBundleID)|\(event.category.rawValue)|\(event.kind.rawValue)"
        let now = Date()
        if let last = lastNotificationTimes[key],
           now.timeIntervalSince(last) < Double(settings.notificationCooldownSeconds)
        {
            return
        }
        lastNotificationTimes[key] = now

        let content = UNMutableNotificationContent()
        switch event.kind {
        case .sensorSession:
            content.title = "\(event.appName) 正在使用\(event.category.displayName)"
            content.body = event.details.isEmpty
                ? "检测到实时传感器调用，点击可前往系统隐私设置查看。"
                : event.details
        case .tccGrantChanged:
            content.title = "\(event.appName) 的\(event.category.displayName)授权已变更"
            content.body = event.details
        case .tccAccess:
            content.title = "\(event.appName) 请求访问\(event.category.displayName)"
            content.body = "结果：\(event.outcome.displayName) · \(event.rawService)"
        case .tccPreflight:
            return
        }
        content.sound = .default
        content.categoryIdentifier = "NOSNITCH_ALERT"
        content.userInfo = [
            "settingsURL": event.category.systemSettingsURL.absoluteString,
            "bundleID": event.appBundleID,
        ]

        let request = UNNotificationRequest(
            identifier: "nosnitch-\(event.id)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    private func registerCategories(center: UNUserNotificationCenter) {
        let openSettings = UNNotificationAction(
            identifier: "OPEN_PRIVACY_SETTINGS",
            title: "打开系统隐私设置",
            options: [.foreground]
        )
        let category = UNNotificationCategory(
            identifier: "NOSNITCH_ALERT",
            actions: [openSettings],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let urlString = response.notification.request.content.userInfo["settingsURL"] as? String
        if let urlString, let url = URL(string: urlString) {
            _ = await MainActor.run {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
