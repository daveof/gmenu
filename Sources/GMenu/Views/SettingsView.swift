import SwiftUI
import ServiceManagement

struct SettingsView: View {
    let service: GmailService
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("GMenu Settings")
                .font(.title2)
                .fontWeight(.semibold)

            GroupBox("Accounts") {
                if service.accounts.isEmpty {
                    Text("No accounts added yet.")
                        .foregroundStyle(.secondary)
                        .padding(8)
                } else {
                    VStack(spacing: 0) {
                        ForEach(service.accounts) { account in
                            HStack {
                                Menu {
                                    ForEach(AccountConfig.availableColors, id: \.self) { colorName in
                                        Button {
                                            service.updateColor(for: account, to: colorName)
                                        } label: {
                                            HStack {
                                                Image(systemName: "circle.fill")
                                                Text(colorName.capitalized)
                                            }
                                        }
                                    }
                                } label: {
                                    Circle()
                                        .fill(account.config.color)
                                        .frame(width: 12, height: 12)
                                }
                                .menuStyle(.borderlessButton)
                                .frame(width: 24)

                                Text(account.config.email)
                                    .font(.system(size: 13))

                                Spacer()

                                Button(role: .destructive) {
                                    service.removeAccount(account)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 12))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.red)
                            }
                            .padding(.vertical, 6)
                            .padding(.horizontal, 8)
                        }
                    }
                }

                Button {
                    Task { try? await service.addAccount() }
                } label: {
                    Label("Add Account", systemImage: "plus")
                }
                .padding(.top, 4)
            }

            GroupBox("General") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, newValue in
                        do {
                            if newValue {
                                try SMAppService.mainApp.register()
                            } else {
                                try SMAppService.mainApp.unregister()
                            }
                        } catch {
                            launchAtLogin = !newValue
                        }
                    }
            }

            Spacer()
        }
        .padding(20)
        .frame(width: 420, height: 360)
    }
}
