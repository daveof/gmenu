import AppKit
import CryptoKit
import Foundation

@MainActor
final class OAuthManager {
    static let clientId: String = OAuthConfig.load().clientId
    static let clientSecret: String = OAuthConfig.load().clientSecret
    private static let tokenURL = "https://oauth2.googleapis.com/token"
    private static let scope = "https://www.googleapis.com/auth/gmail.readonly email"

    private let keychainManager = KeychainManager()

    func authenticate() async throws -> (email: String, tokens: OAuthTokens) {
        let codeVerifier = generateCodeVerifier()
        let codeChallenge = generateCodeChallenge(from: codeVerifier)

        // Start a local HTTP server to receive the OAuth callback
        let server = LoopbackServer()
        let port = try await server.start()
        let redirectURI = "http://127.0.0.1:\(port)"

        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: Self.clientId),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: Self.scope),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
        ]

        // Open the auth URL in the default browser
        NSWorkspace.shared.open(components.url!)

        // Wait for Google to redirect back to our local server
        let authCode = try await server.waitForAuthCode()

        let tokens = try await exchangeCodeForTokens(
            code: authCode, codeVerifier: codeVerifier, redirectURI: redirectURI
        )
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

    private func exchangeCodeForTokens(code: String, codeVerifier: String, redirectURI: String) async throws -> OAuthTokens {
        var request = URLRequest(url: URL(string: Self.tokenURL)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let body = [
            "code=\(code)",
            "client_id=\(Self.clientId)",
            "client_secret=\(Self.clientSecret)",
            "redirect_uri=\(redirectURI)",
            "grant_type=authorization_code",
            "code_verifier=\(codeVerifier)",
        ].joined(separator: "&")
        request.httpBody = body.data(using: .utf8)

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let response = try? JSONDecoder().decode(TokenResponse.self, from: data) else {
            let errorBody = String(data: data, encoding: .utf8) ?? "unknown"
            print("Token exchange failed: \(errorBody)")
            throw OAuthError.tokenExchangeFailed(errorBody)
        }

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
            "client_secret=\(Self.clientSecret)",
            "grant_type=refresh_token",
        ].joined(separator: "&")
        request.httpBody = body.data(using: .utf8)

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let response = try? JSONDecoder().decode(TokenResponse.self, from: data) else {
            let errorBody = String(data: data, encoding: .utf8) ?? "unknown"
            print("Token refresh failed: \(errorBody)")
            throw OAuthError.tokenRefreshFailed(errorBody)
        }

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
        let data = Data(verifier.utf8)
        let hash = SHA256.hash(data: data)
        return Data(hash).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

// MARK: - Loopback HTTP Server

/// Minimal HTTP server that listens on 127.0.0.1 for the OAuth redirect.
/// Google allows http://127.0.0.1 with any port for "Desktop" OAuth clients.
private final class LoopbackServer: @unchecked Sendable {
    private var listener: (any NSObjectProtocol)?
    private var fileHandle: FileHandle?
    private var socketFD: Int32 = -1
    private var continuation: CheckedContinuation<String, Error>?

    func start() async throws -> Int {
        socketFD = socket(AF_INET, SOCK_STREAM, 0)
        guard socketFD >= 0 else { throw OAuthError.serverFailed }

        var reuse: Int32 = 1
        setsockopt(socketFD, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0  // let OS pick a port
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(socketFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bindResult == 0 else { close(socketFD); throw OAuthError.serverFailed }

        listen(socketFD, 1)

        // Get the assigned port
        var assignedAddr = sockaddr_in()
        var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        getsockname(socketFD, withUnsafeMutablePointer(to: &assignedAddr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { $0 }
        }, &addrLen)

        return Int(UInt16(bigEndian: assignedAddr.sin_port))
    }

    func waitForAuthCode() async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation

            // Accept connection on a background thread
            DispatchQueue.global().async { [self] in
                let clientFD = accept(self.socketFD, nil, nil)
                guard clientFD >= 0 else {
                    continuation.resume(throwing: OAuthError.serverFailed)
                    return
                }

                // Read the HTTP request
                var buffer = [UInt8](repeating: 0, count: 4096)
                let bytesRead = read(clientFD, &buffer, buffer.count)
                let requestString = bytesRead > 0 ? String(bytes: buffer[0..<bytesRead], encoding: .utf8) ?? "" : ""

                // Parse the auth code from GET /?code=XXX&...
                var code: String?
                if let firstLine = requestString.split(separator: "\r\n").first {
                    // "GET /?code=abc&scope=... HTTP/1.1"
                    let parts = firstLine.split(separator: " ")
                    if parts.count >= 2, let url = URL(string: "http://localhost\(parts[1])"),
                       let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                        code = components.queryItems?.first(where: { $0.name == "code" })?.value
                    }
                }

                // Send a response page
                let html = """
                    <html><body style="font-family:system-ui;display:flex;justify-content:center;align-items:center;height:80vh">
                    <div style="text-align:center"><h2>\(code != nil ? "✓ Signed in!" : "✗ Error")</h2>
                    <p>\(code != nil ? "You can close this tab and return to GMenu." : "No authorization code received.")</p></div>
                    </body></html>
                    """
                let response = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\n\r\n\(html)"
                _ = response.withCString { write(clientFD, $0, strlen($0)) }
                Darwin.close(clientFD)
                Darwin.close(self.socketFD)

                if let code {
                    continuation.resume(returning: code)
                } else {
                    continuation.resume(throwing: OAuthError.noAuthCode)
                }
            }
        }
    }
}

enum OAuthError: Error, LocalizedError {
    case noAuthCode
    case noTokens
    case serverFailed
    case tokenExchangeFailed(String)
    case tokenRefreshFailed(String)

    var errorDescription: String? {
        switch self {
        case .noAuthCode: return "No authorization code received"
        case .noTokens: return "No tokens found for account"
        case .serverFailed: return "Failed to start local auth server"
        case .tokenExchangeFailed(let detail): return "Token exchange failed: \(detail)"
        case .tokenRefreshFailed(let detail): return "Token refresh failed: \(detail)"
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
