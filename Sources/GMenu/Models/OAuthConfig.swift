import Foundation

struct OAuthConfig: Codable {
    let clientId: String
    let clientSecret: String

    private static var configFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("GMenu", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("oauth-config.json")
    }

    static func load() -> OAuthConfig {
        if let data = try? Data(contentsOf: configFileURL),
           let config = try? JSONDecoder().decode(OAuthConfig.self, from: data) {
            return config
        }
        // Return placeholder — user needs to configure
        return OAuthConfig(clientId: "UNCONFIGURED", clientSecret: "UNCONFIGURED")
    }

    func save() throws {
        let data = try JSONEncoder().encode(self)
        try data.write(to: Self.configFileURL, options: .atomic)
    }
}
