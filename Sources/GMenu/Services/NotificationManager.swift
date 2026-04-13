import UserNotifications

final class NotificationManager: @unchecked Sendable {
    static let shared = NotificationManager()
    private let center = UNUserNotificationCenter.current()

    func requestPermission() {
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func notifyNewEmails(account: String, count: Int) {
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
