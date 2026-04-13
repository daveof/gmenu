import UserNotifications

final class NotificationManager: @unchecked Sendable {
    static let shared = NotificationManager()

    private var center: UNUserNotificationCenter? {
        // UNUserNotificationCenter requires a valid app bundle.
        // When running as a bare SPM executable there's no bundle proxy,
        // so .current() throws. Guard against that.
        guard Bundle.main.bundleIdentifier != nil else { return nil }
        return UNUserNotificationCenter.current()
    }

    func requestPermission() {
        center?.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func notifyNewEmails(account: String, count: Int) {
        guard let center else { return }

        let content = UNMutableNotificationContent()
        content.title = "GMenu"
        content.body = "\(account) — \(count) new in Primary"
        content.sound = .default
        content.threadIdentifier = "com.gmenu.new-email"

        let request = UNNotificationRequest(
            identifier: "gmenu-\(account)-\(Date().timeIntervalSince1970)",
            content: content,
            trigger: nil
        )
        center.add(request)
    }
}
