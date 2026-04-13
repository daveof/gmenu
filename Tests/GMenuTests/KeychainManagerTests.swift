import Foundation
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
