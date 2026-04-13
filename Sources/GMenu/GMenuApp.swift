import SwiftUI

@main
struct GMenuApp: App {
    @State private var service = GmailService()

    var body: some Scene {
        MenuBarExtra {
            AccountListView(service: service)
                .task {
                    service.start()
                }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: service.totalUnread > 0 ? "envelope.badge" : "envelope")
                if service.totalUnread > 0 {
                    Text("\(service.totalUnread)")
                }
            }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(service: service)
        }
    }
}
