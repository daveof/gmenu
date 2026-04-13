import SwiftUI

@Observable
@MainActor
final class GmailService {
    var accounts: [AccountState] = []
    var isRefreshing: Bool = false
    private let apiClient = GmailAPIClient()
    private let oauthManager = OAuthManager()
    private let notificationManager = NotificationManager.shared
    private var pollingTask: Task<Void, Never>?
    private let pollInterval: TimeInterval = 300  // 5 minutes

    // Persistence for account configs
    private var configFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("GMenu", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("accounts.json")
    }

    var totalUnread: Int {
        accounts.reduce(0) { $0 + $1.unreadCount }
    }

    func start() {
        notificationManager.requestPermission()
        loadConfigs()
        startPolling()
    }

    func addAccount() async throws {
        let (email, _) = try await oauthManager.authenticate()

        // Don't add duplicates
        guard !accounts.contains(where: { $0.config.email == email }) else { return }

        let usedColors = Set(accounts.map(\.config.colorName))
        let nextColor = AccountConfig.availableColors.first(where: { !usedColors.contains($0) }) ?? "blue"

        let config = AccountConfig(id: UUID(), email: email, colorName: nextColor)
        let state = AccountState(config: config)
        accounts.append(state)
        saveConfigs()

        await refreshAccount(state)
    }

    func removeAccount(_ account: AccountState) {
        try? oauthManager.removeAccount(email: account.config.email)
        accounts.removeAll { $0.id == account.id }
        saveConfigs()
    }

    func updateColor(for account: AccountState, to colorName: String) {
        account.config.colorName = colorName
        saveConfigs()
    }

    func refreshAll() async {
        isRefreshing = true
        // Capture IDs so task group closures don't capture AccountState directly
        // (AccountState is not Sendable). We look up by ID on the main actor.
        let accountIds = accounts.map(\.id)
        await withTaskGroup(of: Void.self) { group in
            for accountId in accountIds {
                group.addTask {
                    await MainActor.run {
                        guard let account = self.accounts.first(where: { $0.id == accountId }) else { return }
                        // Kick off the async refresh from main actor context
                        Task { await self.refreshAccount(account) }
                    }
                }
            }
        }
        isRefreshing = false
    }

    func refreshAccount(_ account: AccountState) async {
        account.isLoading = true
        account.error = nil
        do {
            let token = try await oauthManager.validAccessToken(for: account.config.email)
            let result = try await apiClient.fetchUnreadPrimary(accessToken: token)

            // Fetch previews for top 2
            var previews: [MessagePreview] = []
            for msgId in result.topMessageIds.prefix(2) {
                let preview = try await apiClient.fetchMessagePreview(messageId: msgId, accessToken: token)
                previews.append(preview)
            }

            // Detect new messages for notifications
            let currentIds = Set(result.topMessageIds)
            let previousIds = account.lastSeenMessageIds
            if !previousIds.isEmpty {
                let newIds = currentIds.subtracting(previousIds)
                if !newIds.isEmpty && result.estimatedCount > 0 {
                    let newCount = result.estimatedCount - account.unreadCount
                    if newCount > 0 {
                        notificationManager.notifyNewEmails(
                            account: account.config.email,
                            count: newCount
                        )
                    }
                }
            }

            account.unreadCount = result.estimatedCount
            account.topMessages = previews
            account.lastSeenMessageIds = currentIds
            account.lastUpdated = Date()
        } catch {
            account.error = error.localizedDescription
            // Keep stale unreadCount and topMessages so the UI isn't blank
        }
        account.isLoading = false
    }

    private func startPolling() {
        pollingTask?.cancel()
        pollingTask = Task {
            while !Task.isCancelled {
                await refreshAll()
                try? await Task.sleep(for: .seconds(pollInterval))
            }
        }
    }

    private func loadConfigs() {
        guard let data = try? Data(contentsOf: configFileURL),
              let configs = try? JSONDecoder().decode([AccountConfig].self, from: data) else { return }
        accounts = configs.map { AccountState(config: $0) }
    }

    private func saveConfigs() {
        let configs = accounts.map(\.config)
        guard let data = try? JSONEncoder().encode(configs) else { return }
        try? data.write(to: configFileURL)
    }
}
