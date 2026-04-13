import SwiftUI

@main
struct GMenuApp: App {
    @State private var service = GmailService()
    @State private var showSettings = false

    var body: some Scene {
        MenuBarExtra {
            AccountListView(service: service, showSettings: $showSettings)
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

        Window("GMenu Settings", id: "settings") {
            SettingsView(service: service)
                .onAppear {
                    // Make settings window float on top
                    DispatchQueue.main.async {
                        for window in NSApplication.shared.windows where window.title == "GMenu Settings" {
                            window.level = .floating
                        }
                    }
                }
        }
        .windowResizability(.contentSize)
    }
}
