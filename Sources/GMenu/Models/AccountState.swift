import SwiftUI

struct MessagePreview: Identifiable, Codable, Equatable {
    let id: String
    let sender: String
    let subject: String
}

struct AccountConfig: Codable, Identifiable, Equatable {
    let id: UUID
    var email: String
    var colorName: String  // "blue", "teal", "red", "yellow", "purple", "orange"

    var color: Color {
        switch colorName {
        case "blue": return .blue
        case "teal": return .teal
        case "red": return .red
        case "yellow": return .yellow
        case "purple": return .purple
        case "orange": return .orange
        default: return .gray
        }
    }

    static let availableColors = ["blue", "teal", "red", "yellow", "purple", "orange"]
}

@Observable
final class AccountState: Identifiable {
    let id: UUID
    var config: AccountConfig
    var unreadCount: Int = 0
    var topMessages: [MessagePreview] = []
    var lastUpdated: Date? = nil
    var lastSeenMessageIds: Set<String> = []
    var isLoading: Bool = false
    var error: String? = nil

    init(config: AccountConfig) {
        self.id = config.id
        self.config = config
    }
}
