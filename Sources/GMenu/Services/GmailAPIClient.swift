import Foundation

struct GmailAPIClient: Sendable {
    private let baseURL = "https://gmail.googleapis.com/gmail/v1"
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    struct UnreadResult: Sendable {
        let count: Int
        let topMessageIds: [String]
    }

    func fetchUnreadPrimary(accessToken: String) async throws -> UnreadResult {
        // Paginate to get the real count — resultSizeEstimate is unreliable.
        // Each page returns only message id+threadId so this is lightweight.
        var allIds: [String] = []
        var pageToken: String? = nil

        repeat {
            var components = URLComponents(string: "\(baseURL)/users/me/messages")!
            var queryItems = [
                URLQueryItem(name: "q", value: "category:primary is:unread"),
                URLQueryItem(name: "maxResults", value: "500"),
            ]
            if let token = pageToken {
                queryItems.append(URLQueryItem(name: "pageToken", value: token))
            }
            components.queryItems = queryItems

            var request = URLRequest(url: components.url!)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

            let (data, response) = try await session.data(for: request)
            try checkHTTPResponse(response)

            let json = try JSONDecoder().decode(MessageListResponse.self, from: data)
            allIds.append(contentsOf: json.messages?.map(\.id) ?? [])
            pageToken = json.nextPageToken
        } while pageToken != nil

        return UnreadResult(
            count: allIds.count,
            topMessageIds: Array(allIds.prefix(2))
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
    let nextPageToken: String?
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
