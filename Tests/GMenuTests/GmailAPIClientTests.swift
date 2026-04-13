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
        if let (_, (data, response)) = Self.mockResponses.first(where: { path.contains($0.key) }) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite(.serialized) struct GmailAPIClientTests {
    let client: GmailAPIClient

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        client = GmailAPIClient(session: URLSession(configuration: config))
    }

    @Test func fetchUnreadPrimary() async throws {
        MockURLProtocol.mockResponses = [:]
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
        #expect(result.count == 2)  // actual message count, not resultSizeEstimate
        #expect(result.topMessageIds == ["msg1", "msg2"])
    }

    @Test func fetchMessagePreview() async throws {
        MockURLProtocol.mockResponses = [:]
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
