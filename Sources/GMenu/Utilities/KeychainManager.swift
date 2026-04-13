import Foundation

struct KeychainManager {
    private var storageDir: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("GMenu/tokens", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [
            .posixPermissions: 0o700  // owner-only access
        ])
        return dir
    }

    private func fileURL(for email: String) -> URL {
        // Sanitize email for use as filename
        let safe = email.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        return storageDir.appendingPathComponent("\(safe).json")
    }

    func saveTokens(_ tokens: OAuthTokens, for email: String) throws {
        let data = try JSONEncoder().encode(tokens)
        try data.write(to: fileURL(for: email), options: [.atomic, .completeFileProtection])
    }

    func loadTokens(for email: String) throws -> OAuthTokens? {
        let url = fileURL(for: email)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(OAuthTokens.self, from: data)
    }

    func deleteTokens(for email: String) throws {
        let url = fileURL(for: email)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}
