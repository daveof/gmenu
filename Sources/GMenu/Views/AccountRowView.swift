import SwiftUI

struct AccountRowView: View {
    let account: AccountState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Circle()
                    .fill(account.config.color)
                    .frame(width: 8, height: 8)

                Text(account.config.email)
                    .font(.system(size: 13, weight: account.unreadCount > 0 ? .medium : .regular))
                    .foregroundStyle(account.unreadCount > 0 ? .primary : .secondary)
                    .lineLimit(1)

                Spacer()

                if account.isLoading {
                    ProgressView()
                        .scaleEffect(0.5)
                        .frame(width: 20, height: 20)
                } else if account.unreadCount > 0 {
                    Text("\(account.unreadCount)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(account.config.color, in: Capsule())
                }
            }

            if account.unreadCount > 0 && !account.topMessages.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(account.topMessages) { message in
                        HStack(spacing: 0) {
                            Text(message.sender)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            Text(" — ")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                            Text(message.subject)
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                        .lineLimit(1)
                        .truncationMode(.tail)
                    }
                }
                .padding(.leading, 16)
                .padding(.top, 4)
            }

            if let error = account.error {
                Text(error)
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
                    .padding(.leading, 16)
                    .padding(.top, 2)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 12)
        .contentShape(Rectangle())
        .opacity(account.unreadCount > 0 ? 1.0 : 0.5)
        .onTapGesture {
            let urlString = "https://mail.google.com/mail/u/?authuser=\(account.config.email)"
            if let url = URL(string: urlString) {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
