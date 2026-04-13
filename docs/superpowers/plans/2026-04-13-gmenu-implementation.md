# GMenu Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a native macOS menu bar app that monitors multiple Gmail accounts and shows unread Primary email counts with previews.

**Architecture:** SwiftUI MenuBarExtra with `.window` style for a rich popover. Gmail REST API via URLSession with OAuth 2.0 tokens stored in Keychain. 5-minute polling with macOS notifications for new emails.

**Tech Stack:** Swift 5.9+, SwiftUI, macOS 13+ (Ventura), Swift Package Manager, Gmail REST API v1, OAuth 2.0 with PKCE, Security framework (Keychain), UserNotifications framework.

**Spec:** `docs/superpowers/specs/2026-04-13-gmenu-design.md`

---

## File Structure

```
gmenu/
├── Package.swift
├── Sources/GMenu/
│   ├── GMenuApp.swift              # @main entry, MenuBarExtra scene
│   ├── Views/
│   │   ├── AccountListView.swift   # Popover content: account list + footer
│   │   ├── AccountRowView.swift    # Single account row with previews
│   │   └── SettingsView.swift      # Add/remove accounts, colors, launch at login
│   ├── Services/
│   │   ├── GmailService.swift      # @Observable, polling loop, state management
│   │   ├── GmailAPIClient.swift    # Stateless REST API calls
│   │   ├── OAuthManager.swift      # OAuth flow + token refresh
│   │   └── NotificationManager.swift # UNUserNotificationCenter wrapper
│   ├── Models/
│   │   ├── AccountState.swift      # Account model + MessagePreview
│   │   └── OAuthTokens.swift       # Token model (access, refresh, expiry)
│   └── Utilities/
│       └── KeychainManager.swift   # Security framework wrapper
├── Resources/
│   └── Info.plist                  # LSUIElement = true
└── Tests/GMenuTests/
    ├── GmailAPIClientTests.swift
    └── KeychainManagerTests.swift
```

---

### Task 1: Project Scaffold + MenuBarExtra Shell

**Files:**
- Create: `Package.swift`
- Create: `Sources/GMenu/GMenuApp.swift`
- Create: `Resources/Info.plist`

- [ ] **Step 1: Create Package.swift**

```swift
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GMenu",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "GMenu",
            resources: [.copy("../../Resources/Info.plist")]
        ),
        .testTarget(
            name: "GMenuTests",
            dependencies: ["GMenu"]
        )
    ]
)
```

Note: We target macOS 14 to use `@Observable` (Observation framework). macOS 14 Sonoma has been out since Sept 2023 — reasonable minimum.

- [ ] **Step 2: Create Info.plist**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
```

- [ ] **Step 3: Create GMenuApp.swift — minimal menu bar app**

```swift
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
```

- [ ] **Step 4: Build and run**

```bash
cd /Users/dave/Development/cc/gmenu
swift build
```

Expected: builds successfully. Run with `.build/debug/GMenu` — envelope icon with "0" appears in menu bar, clicking shows popover with "GMenu" title and Quit button.

- [ ] **Step 5: Commit**

```bash
git init
echo '.build/\n.swiftpm/\n.superpowers/\n.DS_Store' > .gitignore
git add Package.swift Sources/ Resources/ .gitignore
git commit -m "feat: scaffold GMenu with MenuBarExtra shell"
```

---

### Task 2: Models — AccountState, MessagePreview, OAuthTokens

**Files:**
- Create: `Sources/GMenu/Models/AccountState.swift`
- Create: `Sources/GMenu/Models/OAuthTokens.swift`

- [ ] **Step 1: Create AccountState.swift**

```swift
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
```

- [ ] **Step 2: Create OAuthTokens.swift**

```swift
import Foundation

struct OAuthTokens: Codable {
    let accessToken: String
    let refreshToken: String
    let expiresAt: Date

    var isExpired: Bool {
        Date() >= expiresAt.addingTimeInterval(-60) // refresh 1 min early
    }
}
```

- [ ] **Step 3: Build to verify**

```bash
swift build
```

Expected: compiles cleanly.

- [ ] **Step 4: Commit**

```bash
git add Sources/GMenu/Models/
git commit -m "feat: add AccountState, MessagePreview, OAuthTokens models"
```

---

### Task 3: KeychainManager

**Files:**
- Create: `Sources/GMenu/Utilities/KeychainManager.swift`
- Create: `Tests/GMenuTests/KeychainManagerTests.swift`

- [ ] **Step 1: Write failing tests**

```swift
import Testing
@testable import GMenu

@Suite struct KeychainManagerTests {
    let manager = KeychainManager()
    let testEmail = "test-\(UUID().uuidString)@example.com"

    @Test func saveAndLoadTokens() throws {
        let tokens = OAuthTokens(
            accessToken: "access123",
            refreshToken: "refresh456",
            expiresAt: Date().addingTimeInterval(3600)
        )
        try manager.saveTokens(tokens, for: testEmail)
        let loaded = try manager.loadTokens(for: testEmail)
        #expect(loaded != nil)
        #expect(loaded?.accessToken == "access123")
        #expect(loaded?.refreshToken == "refresh456")
        try manager.deleteTokens(for: testEmail)
    }

    @Test func loadReturnsNilForMissing() throws {
        let result = try manager.loadTokens(for: "nonexistent@example.com")
        #expect(result == nil)
    }

    @Test func deleteTokens() throws {
        let tokens = OAuthTokens(
            accessToken: "a",
            refreshToken: "r",
            expiresAt: Date()
        )
        try manager.saveTokens(tokens, for: testEmail)
        try manager.deleteTokens(for: testEmail)
        let loaded = try manager.loadTokens(for: testEmail)
        #expect(loaded == nil)
    }
}
```

- [ ] **Step 2: Run tests — expect failure**

```bash
swift test --filter KeychainManagerTests
```

Expected: compilation error — `KeychainManager` not defined yet.

- [ ] **Step 3: Implement KeychainManager**

```swift
import Foundation
import Security

struct KeychainManager {
    private let service = "com.gmenu.oauth"

    func saveTokens(_ tokens: OAuthTokens, for email: String) throws {
        let data = try JSONEncoder().encode(tokens)

        // Delete existing first
        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: email,
        ]
        SecItemDelete(deleteQuery as CFDictionary)

        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: email,
            kSecValueData as String: data,
        ]
        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.saveFailed(status)
        }
    }

    func loadTokens(for email: String) throws -> OAuthTokens? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: email,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw KeychainError.loadFailed(status)
        }
        return try JSONDecoder().decode(OAuthTokens.self, from: data)
    }

    func deleteTokens(for email: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: email,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.deleteFailed(status)
        }
    }
}

enum KeychainError: Error {
    case saveFailed(OSStatus)
    case loadFailed(OSStatus)
    case deleteFailed(OSStatus)
}
```

- [ ] **Step 4: Run tests — expect pass**

```bash
swift test --filter KeychainManagerTests
```

Expected: all 3 tests pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/GMenu/Utilities/ Tests/
git commit -m "feat: add KeychainManager with Keychain token storage"
```

---

### Task 4: GmailAPIClient

**Files:**
- Create: `Sources/GMenu/Services/GmailAPIClient.swift`
- Create: `Tests/GMenuTests/GmailAPIClientTests.swift`

- [ ] **Step 1: Write tests using mock URLProtocol**

```swift
import Testing
import Foundation
@testable import GMenu

// Mock URL protocol for testing
final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var mockResponses: [String: (Data, HTTPURLResponse)] = [:]

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let path = request.url?.path ?? ""
        if let (data, response) = Self.mockResponses.first(where: { path.contains($0.key) }) {
            client?.urlProtocol(self, didReceive: response.1, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data.0)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite struct GmailAPIClientTests {
    let client: GmailAPIClient

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        client = GmailAPIClient(session: URLSession(configuration: config))
    }

    @Test func fetchUnreadPrimary() async throws {
        let responseJSON = """
        {
            "messages": [
                {"id": "msg1", "threadId": "t1"},
                {"id": "msg2", "threadId": "t2"}
            ],
            "resultSizeEstimate": 5
        }
        """
        MockURLProtocol.mockResponses["messages"] = (
            responseJSON.data(using: .utf8)!,
            HTTPURLResponse(url: URL(string: "https://gmail.googleapis.com")!,
                          statusCode: 200, httpVersion: nil, headerFields: nil)!
        )

        let result = try await client.fetchUnreadPrimary(accessToken: "fake-token")
        #expect(result.estimatedCount == 5)
        #expect(result.topMessageIds == ["msg1", "msg2"])
    }

    @Test func fetchMessagePreview() async throws {
        let responseJSON = """
        {
            "id": "msg1",
            "payload": {
                "headers": [
                    {"name": "From", "value": "John Smith <john@example.com>"},
                    {"name": "Subject", "value": "Meeting tomorrow"}
                ]
            }
        }
        """
        MockURLProtocol.mockResponses["msg1"] = (
            responseJSON.data(using: .utf8)!,
            HTTPURLResponse(url: URL(string: "https://gmail.googleapis.com")!,
                          statusCode: 200, httpVersion: nil, headerFields: nil)!
        )

        let preview = try await client.fetchMessagePreview(messageId: "msg1", accessToken: "fake-token")
        #expect(preview.sender == "John Smith")
        #expect(preview.subject == "Meeting tomorrow")
    }
}
```

- [ ] **Step 2: Run tests — expect failure**

```bash
swift test --filter GmailAPIClientTests
```

Expected: compilation error — `GmailAPIClient` not defined.

- [ ] **Step 3: Implement GmailAPIClient**

```swift
import Foundation

struct GmailAPIClient: Sendable {
    private let baseURL = "https://gmail.googleapis.com/gmail/v1"
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    struct UnreadResult {
        let estimatedCount: Int
        let topMessageIds: [String]
    }

    func fetchUnreadPrimary(accessToken: String) async throws -> UnreadResult {
        var components = URLComponents(string: "\(baseURL)/users/me/messages")!
        components.queryItems = [
            URLQueryItem(name: "q", value: "category:primary is:unread"),
            URLQueryItem(name: "maxResults", value: "2"),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        try checkHTTPResponse(response)

        let json = try JSONDecoder().decode(MessageListResponse.self, from: data)
        return UnreadResult(
            estimatedCount: json.resultSizeEstimate ?? 0,
            topMessageIds: json.messages?.map(\.id) ?? []
        )
    }

    func fetchMessagePreview(messageId: String, accessToken: String) async throws -> MessagePreview {
        var components = URLComponents(string: "\(baseURL)/users/me/messages/\(messageId)")!
        components.queryItems = [
            URLQueryItem(name: "format", value: "metadata"),
            URLQueryItem(name: "metadataHeaders", value: "From"),
            URLQueryItem(name: "metadataHeaders", value: "Subject"),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        try checkHTTPResponse(response)

        let json = try JSONDecoder().decode(MessageResponse.self, from: data)
        let headers = json.payload.headers
        let from = headers.first(where: { $0.name == "From" })?.value ?? "Unknown"
        let subject = headers.first(where: { $0.name == "Subject" })?.value ?? "(no subject)"

        return MessagePreview(
            id: json.id,
            sender: parseDisplayName(from: from),
            subject: subject
        )
    }

    private func parseDisplayName(from raw: String) -> String {
        // "John Smith <john@example.com>" → "John Smith"
        // "john@example.com" → "john@example.com"
        if let angleBracket = raw.firstIndex(of: "<") {
            let name = raw[raw.startIndex..<angleBracket].trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? raw : name.replacingOccurrences(of: "\"", with: "")
        }
        return raw
    }

    private func checkHTTPResponse(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200...299).contains(http.statusCode) else {
            throw GmailAPIError.httpError(http.statusCode)
        }
    }
}

enum GmailAPIError: Error, LocalizedError {
    case httpError(Int)

    var errorDescription: String? {
        switch self {
        case .httpError(let code): return "Gmail API returned HTTP \(code)"
        }
    }
}

// MARK: - Response Models

struct MessageListResponse: Codable {
    let messages: [MessageRef]?
    let resultSizeEstimate: Int?
}

struct MessageRef: Codable {
    let id: String
    let threadId: String
}

struct MessageResponse: Codable {
    let id: String
    let payload: Payload

    struct Payload: Codable {
        let headers: [Header]
    }

    struct Header: Codable {
        let name: String
        let value: String
    }
}
```

- [ ] **Step 4: Run tests — expect pass**

```bash
swift test --filter GmailAPIClientTests
```

Expected: both tests pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/GMenu/Services/GmailAPIClient.swift Tests/GMenuTests/GmailAPIClientTests.swift
git commit -m "feat: add GmailAPIClient with message list and preview endpoints"
```

---

### Task 5: OAuthManager

**Files:**
- Create: `Sources/GMenu/Services/OAuthManager.swift`

- [ ] **Step 1: Create OAuthManager**

This component uses `ASWebAuthenticationSession` which requires user interaction — not unit-testable in isolation. We'll test it manually in Task 10.

```swift
import AuthenticationServices
import Foundation

@MainActor
final class OAuthManager {
    // User must replace these with their own Google Cloud OAuth credentials
    static let clientId = "YOUR_CLIENT_ID.apps.googleusercontent.com"
    static let redirectURI = "com.googleusercontent.apps.YOUR_CLIENT_ID:/oauth2callback"
    private static let authURL = "https://accounts.google.com/o/oauth2/v2/auth"
    private static let tokenURL = "https://oauth2.googleapis.com/token"
    private static let scope = "https://www.googleapis.com/auth/gmail.readonly email"

    private let keychainManager = KeychainManager()

    func authenticate() async throws -> (email: String, tokens: OAuthTokens) {
        let codeVerifier = generateCodeVerifier()
        let codeChallenge = generateCodeChallenge(from: codeVerifier)

        var components = URLComponents(string: Self.authURL)!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: Self.clientId),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: Self.scope),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
        ]

        let authCode = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            let session = ASWebAuthenticationSession(
                url: components.url!,
                callbackURLScheme: Self.redirectURI.components(separatedBy: ":").first!
            ) { callbackURL, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let url = callbackURL,
                      let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                        .queryItems?.first(where: { $0.name == "code" })?.value else {
                    continuation.resume(throwing: OAuthError.noAuthCode)
                    return
                }
                continuation.resume(returning: code)
            }
            session.prefersEphemeralWebBrowserSession = false
            session.start()
        }

        let tokens = try await exchangeCodeForTokens(code: authCode, codeVerifier: codeVerifier)
        let email = try await fetchUserEmail(accessToken: tokens.accessToken)
        try keychainManager.saveTokens(tokens, for: email)
        return (email, tokens)
    }

    func validAccessToken(for email: String) async throws -> String {
        guard let tokens = try keychainManager.loadTokens(for: email) else {
            throw OAuthError.noTokens
        }
        if !tokens.isExpired {
            return tokens.accessToken
        }
        let newTokens = try await refreshAccessToken(refreshToken: tokens.refreshToken)
        try keychainManager.saveTokens(newTokens, for: email)
        return newTokens.accessToken
    }

    func removeAccount(email: String) throws {
        try keychainManager.deleteTokens(for: email)
    }

    private func exchangeCodeForTokens(code: String, codeVerifier: String) async throws -> OAuthTokens {
        var request = URLRequest(url: URL(string: Self.tokenURL)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let body = [
            "code=\(code)",
            "client_id=\(Self.clientId)",
            "redirect_uri=\(Self.redirectURI)",
            "grant_type=authorization_code",
            "code_verifier=\(codeVerifier)",
        ].joined(separator: "&")
        request.httpBody = body.data(using: .utf8)

        let (data, _) = try await URLSession.shared.data(for: request)
        let response = try JSONDecoder().decode(TokenResponse.self, from: data)

        return OAuthTokens(
            accessToken: response.access_token,
            refreshToken: response.refresh_token ?? "",
            expiresAt: Date().addingTimeInterval(TimeInterval(response.expires_in))
        )
    }

    private func refreshAccessToken(refreshToken: String) async throws -> OAuthTokens {
        var request = URLRequest(url: URL(string: Self.tokenURL)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let body = [
            "refresh_token=\(refreshToken)",
            "client_id=\(Self.clientId)",
            "grant_type=refresh_token",
        ].joined(separator: "&")
        request.httpBody = body.data(using: .utf8)

        let (data, _) = try await URLSession.shared.data(for: request)
        let response = try JSONDecoder().decode(TokenResponse.self, from: data)

        return OAuthTokens(
            accessToken: response.access_token,
            refreshToken: response.refresh_token ?? refreshToken,
            expiresAt: Date().addingTimeInterval(TimeInterval(response.expires_in))
        )
    }

    private func fetchUserEmail(accessToken: String) async throws -> String {
        var request = URLRequest(url: URL(string: "https://www.googleapis.com/oauth2/v2/userinfo")!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, _) = try await URLSession.shared.data(for: request)
        let info = try JSONDecoder().decode(UserInfo.self, from: data)
        return info.email
    }

    private func generateCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func generateCodeChallenge(from verifier: String) -> String {
        import class CryptoKit.SHA256
        let data = Data(verifier.utf8)
        let hash = SHA256.hash(data: data)
        return Data(hash).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

enum OAuthError: Error, LocalizedError {
    case noAuthCode
    case noTokens

    var errorDescription: String? {
        switch self {
        case .noAuthCode: return "No authorization code received"
        case .noTokens: return "No tokens found for account"
        }
    }
}

private struct TokenResponse: Codable {
    let access_token: String
    let refresh_token: String?
    let expires_in: Int
}

private struct UserInfo: Codable {
    let email: String
}
```

Note: The `import class CryptoKit.SHA256` inside the method won't compile — the CryptoKit import must be at the file level. Fix: add `import CryptoKit` at the top of the file and use `SHA256.hash(data:)` directly in the method.

- [ ] **Step 2: Build to verify**

```bash
swift build
```

Expected: compiles. Fix any issues.

- [ ] **Step 3: Commit**

```bash
git add Sources/GMenu/Services/OAuthManager.swift
git commit -m "feat: add OAuthManager with PKCE OAuth flow and token refresh"
```

---

### Task 6: NotificationManager

**Files:**
- Create: `Sources/GMenu/Services/NotificationManager.swift`

- [ ] **Step 1: Implement NotificationManager**

```swift
import UserNotifications

final class NotificationManager: @unchecked Sendable {
    static let shared = NotificationManager()
    private let center = UNUserNotificationCenter.current()

    func requestPermission() {
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func notifyNewEmails(account: String, count: Int) {
        let content = UNMutableNotificationContent()
        content.title = "GMenu"
        content.body = "\(account) — \(count) new in Primary"
        content.sound = .default
        content.threadIdentifier = "com.gmenu.new-email"

        let request = UNNotificationRequest(
            identifier: "gmenu-\(account)-\(Date().timeIntervalSince1970)",
            content: content,
            trigger: nil  // deliver immediately
        )
        center.add(request)
    }
}
```

- [ ] **Step 2: Build to verify**

```bash
swift build
```

- [ ] **Step 3: Commit**

```bash
git add Sources/GMenu/Services/NotificationManager.swift
git commit -m "feat: add NotificationManager for macOS notification banners"
```

---

### Task 7: GmailService — State Management + Polling

**Files:**
- Create: `Sources/GMenu/Services/GmailService.swift`

- [ ] **Step 1: Implement GmailService**

```swift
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
        await withTaskGroup(of: Void.self) { group in
            for account in accounts {
                group.addTask { await self.refreshAccount(account) }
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
```

- [ ] **Step 2: Build to verify**

```bash
swift build
```

- [ ] **Step 3: Commit**

```bash
git add Sources/GMenu/Services/GmailService.swift
git commit -m "feat: add GmailService with polling, state management, and account persistence"
```

---

### Task 8: Views — AccountListView + AccountRowView

**Files:**
- Create: `Sources/GMenu/Views/AccountListView.swift`
- Create: `Sources/GMenu/Views/AccountRowView.swift`
- Modify: `Sources/GMenu/GMenuApp.swift`

- [ ] **Step 1: Create AccountRowView**

```swift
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
```

- [ ] **Step 2: Create AccountListView**

```swift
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
            // Account list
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

            // Footer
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

            // Bottom bar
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
```

- [ ] **Step 3: Update GMenuApp.swift to wire everything together**

Replace the entire file:

```swift
import SwiftUI

@main
struct GMenuApp: App {
    @State private var service = GmailService()

    var body: some Scene {
        MenuBarExtra {
            AccountListView(service: service)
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
```

Note: `SettingsView` doesn't exist yet — it will be created in the next task. For now, create a placeholder so the project compiles.

- [ ] **Step 4: Create placeholder SettingsView**

```swift
// Sources/GMenu/Views/SettingsView.swift
import SwiftUI

struct SettingsView: View {
    let service: GmailService

    var body: some View {
        Text("Settings — coming next")
            .frame(width: 400, height: 300)
    }
}
```

- [ ] **Step 5: Build to verify**

```bash
swift build
```

- [ ] **Step 6: Commit**

```bash
git add Sources/GMenu/
git commit -m "feat: add AccountListView, AccountRowView, and wire up MenuBarExtra"
```

---

### Task 9: SettingsView

**Files:**
- Modify: `Sources/GMenu/Views/SettingsView.swift`

- [ ] **Step 1: Implement full SettingsView**

Replace the placeholder:

```swift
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

            // Accounts list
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

            // Launch at login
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
                            launchAtLogin = !newValue  // revert on failure
                        }
                    }
            }

            Spacer()
        }
        .padding(20)
        .frame(width: 420, height: 360)
    }
}
```

- [ ] **Step 2: Build to verify**

```bash
swift build
```

- [ ] **Step 3: Commit**

```bash
git add Sources/GMenu/Views/SettingsView.swift
git commit -m "feat: add SettingsView with account management and launch at login"
```

---

### Task 10: Integration — Wire GmailService.start() + Manual Testing

**Files:**
- Modify: `Sources/GMenu/GMenuApp.swift`

- [ ] **Step 1: Add .task to start polling on launch**

Update GMenuApp to call `service.start()`:

```swift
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
```

- [ ] **Step 2: Set up Google Cloud OAuth credentials**

Before testing, you need a Google Cloud project:
1. Go to https://console.cloud.google.com
2. Create a project (or use existing)
3. Enable the Gmail API
4. Create OAuth 2.0 credentials → "Desktop app" type
5. Copy the Client ID
6. Update `OAuthManager.swift`: replace `YOUR_CLIENT_ID` with the actual client ID in both `clientId` and `redirectURI`

- [ ] **Step 3: Build and run**

```bash
swift build && .build/debug/GMenu
```

- [ ] **Step 4: Manual test checklist**

1. App icon appears in menu bar (envelope + no count when 0)
2. Click icon → popover opens with "No accounts configured"
3. Click "Add Account" → browser opens Google sign-in
4. Sign in → account appears in list with unread count
5. Email previews show sender + subject for top 2
6. Click account row → Gmail opens in browser
7. Click Refresh → counts update
8. Wait 5 minutes → automatic poll occurs
9. Settings → change account color → updates in popover
10. Settings → remove account → disappears from list

- [ ] **Step 5: Commit**

```bash
git add Sources/GMenu/GMenuApp.swift
git commit -m "feat: wire up GmailService startup and polling on app launch"
```

---

### Task 11: Polish — Empty States, Error Handling, Icon

**Files:**
- Modify: `Sources/GMenu/GMenuApp.swift`
- Modify: `Sources/GMenu/Views/AccountListView.swift`
- Modify: `Sources/GMenu/Services/GmailService.swift`

- [ ] **Step 1: Add error retry and graceful degradation**

In `GmailService.swift`, update `refreshAccount` to keep stale data on error instead of clearing it:

```swift
// In the catch block of refreshAccount, change to:
} catch {
    account.error = error.localizedDescription
    // Keep stale unreadCount and topMessages so the UI isn't blank
}
```

(This should already be the behavior from Task 7's implementation — verify it is.)

- [ ] **Step 2: Add "no internet" handling in AccountRowView**

In `AccountRowView.swift`, the error display is already there from Task 8. Verify it shows under the account when `account.error` is set.

- [ ] **Step 3: Ensure menu bar icon reflects state**

The GMenuApp label already shows `envelope.badge` when unread > 0 and `envelope` when 0. Verify this works.

- [ ] **Step 4: Run full test suite**

```bash
swift test
```

Expected: all tests pass (KeychainManager + GmailAPIClient tests).

- [ ] **Step 5: Final manual test**

1. Kill WiFi → Refresh → error appears per account
2. Restore WiFi → Refresh → counts restore
3. All accounts at 0 → icon shows plain envelope, no count
4. New email arrives → within 5 min notification banner appears

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "feat: polish error handling and edge cases"
```
