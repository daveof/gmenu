import SwiftUI

@main
struct GMenuApp: App {
    var body: some Scene {
        MenuBarExtra {
            VStack(spacing: 0) {
                Text("GMenu")
                    .font(.headline)
                    .padding()
                Divider()
                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
                .keyboardShortcut("q")
                .padding(8)
            }
            .frame(width: 300)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "envelope")
                Text("0")
            }
        }
        .menuBarExtraStyle(.window)
    }
}
