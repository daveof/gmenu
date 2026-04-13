import SwiftUI

struct AccountListView: View {
    let service: GmailService

    private var sortedAccounts: [AccountState] {
        service.accounts.sorted { a, b in
            if a.unreadCount > 0 && b.unreadCount == 0 { return true }
            if a.unreadCount == 0 && b.unreadCount > 0 { return false }
            return a.config.email < b.config.email
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if service.accounts.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "envelope.badge")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text("No accounts configured")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    Text("Add a Gmail account to get started")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(sortedAccounts) { account in
                            AccountRowView(account: account)
                            if account.id != sortedAccounts.last?.id {
                                Divider().padding(.horizontal, 12)
                            }
                        }
                    }
                }
                .frame(maxHeight: 400)
            }

            Divider()

            HStack {
                Button {
                    Task { await service.refreshAll() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10))
                        Text("Refresh")
                            .font(.system(size: 11))
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.blue)
                .disabled(service.isRefreshing)

                Button {
                    Task { try? await service.addAccount() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 10))
                        Text("Add Account")
                            .font(.system(size: 11))
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.blue)

                Spacer()

                if let latest = service.accounts.compactMap(\.lastUpdated).max() {
                    Text("Updated \(latest, style: .relative) ago")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            HStack {
                SettingsLink {
                    Text("Settings...")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)

                Spacer()

                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .keyboardShortcut("q")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .frame(width: 340)
    }
}
