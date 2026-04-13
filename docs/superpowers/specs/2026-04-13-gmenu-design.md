# GMenu — macOS Menu Bar Gmail Monitor

## Problem

Monitoring multiple Gmail accounts requires opening browser tabs for each account and manually checking for new mail. This is tedious with 4-6 accounts and makes it easy to miss time-sensitive emails.

## Solution

A native macOS menu bar app that polls multiple Gmail accounts via the Gmail REST API, displays a combined unread count in the menu bar, and shows a rich popover with per-account breakdowns and email previews.

## Decisions

| Decision | Choice | Rationale |
|----------|--------|-----------|
| Platform | Swift, SwiftUI, macOS 13+ | Native feel, MenuBarExtra API, small footprint |
| Architecture | SwiftUI MenuBarExtra with `.window` style | Rich popover layout for email previews, ~40% less code than AppKit |
| Auth | OAuth 2.0 via ASWebAuthenticationSession | Only reliable way to query Primary category; tokens in Keychain |
| API | Gmail REST API via URLSession | No heavy Google SDK dependency; just two endpoints needed |
| Menu bar display | Envelope icon + total unread count | Minimal menu bar footprint; per-account detail in dropdown |
| Dropdown | Per-account rows with top 2 email previews | Enables triage without opening browser |
| Notifications | One banner per account on new unreads | Balanced — not per-email noisy, not silent |
| Poll interval | Every 5 minutes | Good freshness vs. API quota balance |
| Click action | Open Gmail in default browser | Simple, no side effects on read state |

## Architecture

```
┌─────────────────────────────┐
│         GMenuApp            │  @main, App protocol
│  MenuBarExtra(.window)      │  envelope icon + count label
├─────────────────────────────┤
│       AccountListView       │  SwiftUI popover content
│  ┌───────────────────────┐  │
│  │   AccountRowView ×N   │  │  color dot, email, badge, previews
│  └───────────────────────┘  │
│       SettingsView          │  add/remove accounts, colors, launch at login
├─────────────────────────────┤
│       GmailService          │  @Observable, owns polling + state
│  ┌───────────────────────┐  │
│  │  AccountState[]       │  │  email, color, unreadCount, topMessages, lastUpdated
│  └───────────────────────┘  │
│  ┌───────────────────────┐  │
│  │  GmailAPIClient       │  │  URLSession, REST calls, token refresh
│  └───────────────────────┘  │
├─────────────────────────────┤
│     KeychainManager         │  Security framework — store/retrieve OAuth tokens
├─────────────────────────────┤
│   NotificationManager       │  UNUserNotificationCenter — banners
├─────────────────────────────┤
│     OAuthManager            │  ASWebAuthenticationSession, token lifecycle
└─────────────────────────────┘
```

## Components

### GMenuApp (Entry Point)

- `@main` struct conforming to `App`
- Single `MenuBarExtra` scene with `.window` rendering style
- Label: SF Symbol `envelope` + total unread count text
- Icon styling: blue tint when unread > 0, gray when 0
- `LSUIElement = true` — no Dock icon
- Instantiates `GmailService` as `@State` and passes via environment

### AccountListView (Popover)

- `List` or `VStack` of `AccountRowView` for each account
- Sorted: accounts with unreads first, then alphabetical
- Footer bar: Refresh button, Settings navigation, "Updated X ago" timestamp
- Refresh button triggers immediate poll via `GmailService.refreshAll()`

### AccountRowView

- Color dot (circle, 8pt, account's assigned color)
- Email address label
- Unread count badge (pill-shaped, colored) — or dimmed "0" if none
- If unread > 0: show top 2 messages below (sender name bold + subject, truncated single line)
- Tap action: open `https://mail.google.com/mail/u/?authuser={email}` via `NSWorkspace.shared.open()`

### SettingsView

- List of configured accounts with color swatches and remove button
- "Add Account" button → triggers OAuth flow
- Color picker per account (preset palette of 6-8 colors)
- Toggle: "Launch at Login" via `SMAppService.mainApp`
- Presented as a separate window via `Window` scene or `.sheet`

### GmailService (@Observable)

- `accounts: [AccountState]` — the core state
- `pollInterval: TimeInterval = 300` (5 minutes)
- `startPolling()` — launches async task with `Task.sleep` loop
- `refreshAll()` — fetches all accounts concurrently with `TaskGroup`
- `refreshAccount(_ account)` — single account fetch
- Per-account fetch flow:
  1. Ensure valid access token (refresh if expired via `OAuthManager`)
  2. `GET gmail/v1/users/me/messages?q=category:primary is:unread` (no maxResults — need full count)
  3. Use `resultSizeEstimate` for unread count (Gmail's estimate is reliable for small counts; for exact count, paginate or use `users.labels.get` on INBOX and cross-reference)
  4. For top 2 message IDs: `GET gmail/v1/users/me/messages/{id}?format=metadata&metadataHeaders=From&metadataHeaders=Subject`
  5. Update `AccountState`
  6. Compare message IDs with previous fetch → if new IDs, trigger notification

### AccountState (Model)

```swift
struct AccountState: Identifiable {
    let id: UUID
    var email: String
    var color: Color          // assigned by user
    var unreadCount: Int
    var topMessages: [MessagePreview]  // max 2
    var lastUpdated: Date
    var lastSeenMessageIds: Set<String>  // for new-email detection
}

struct MessagePreview: Identifiable {
    let id: String            // Gmail message ID
    let sender: String        // parsed From header
    let subject: String
}
```

### GmailAPIClient

- Stateless — takes an access token per request
- `fetchUnreadPrimary(accessToken:) async throws -> (count: Int, messageIds: [String])`
- `fetchMessagePreview(messageId:, accessToken:) async throws -> MessagePreview`
- Uses `URLSession.shared` with `async/await`
- Handles HTTP errors, rate limits (429 → retry with backoff)
- Base URL: `https://gmail.googleapis.com`

### OAuthManager

- `authenticate() async throws -> OAuthTokens` — initiates browser OAuth flow
- `refreshAccessToken(refreshToken:) async throws -> String` — silent refresh
- Uses `ASWebAuthenticationSession` for the initial OAuth consent
- Google OAuth endpoints:
  - Auth: `https://accounts.google.com/o/oauth2/v2/auth`
  - Token: `https://oauth2.googleapis.com/token`
- Scopes: `https://www.googleapis.com/auth/gmail.readonly`
- Requires a Google Cloud project with Gmail API enabled + OAuth client ID (bundled in app)

### KeychainManager

- `saveTokens(_ tokens: OAuthTokens, for email: String) throws`
- `loadTokens(for email: String) throws -> OAuthTokens?`
- `deleteTokens(for email: String) throws`
- Uses Security framework `SecItemAdd` / `SecItemCopyMatching` / `SecItemDelete`
- Keyed by `com.gmenu.oauth.{email}`

### NotificationManager

- `requestPermission()` — called on first launch
- `notifyNewEmails(account: String, count: Int)` — posts banner
- Notification content: title = "GMenu", body = "{email} — {count} new in Primary"
- Category identifier for grouping: `com.gmenu.new-email`
- Tracks delivered notification IDs to avoid duplicates within same poll cycle

## Google Cloud Setup (Pre-requisite)

The app requires a Google Cloud project with:
1. Gmail API enabled
2. OAuth 2.0 Client ID (macOS / iOS type)
3. OAuth consent screen configured (can be "Testing" mode for personal use, or published for distribution)
4. Bundle identifier registered

The client ID and (if needed) client secret will be bundled in the app. For distribution, the consent screen must be verified by Google.

## Project Structure

```
gmenu/
├── Package.swift              # SPM package definition
├── Sources/
│   └── GMenu/
│       ├── GMenuApp.swift          # @main entry point
│       ├── Views/
│       │   ├── AccountListView.swift
│       │   ├── AccountRowView.swift
│       │   └── SettingsView.swift
│       ├── Services/
│       │   ├── GmailService.swift      # @Observable, polling, state
│       │   ├── GmailAPIClient.swift    # REST API calls
│       │   ├── OAuthManager.swift      # OAuth flow + token refresh
│       │   └── NotificationManager.swift
│       ├── Models/
│       │   ├── AccountState.swift
│       │   └── MessagePreview.swift
│       └── Utilities/
│           └── KeychainManager.swift
├── Resources/
│   └── GoogleOAuth.plist       # client ID config
└── Tests/
    └── GMenuTests/
        ├── GmailAPIClientTests.swift
        └── KeychainManagerTests.swift
```

## Build System

Swift Package Manager with an executable target. Built via `swift build` or Xcode. The `Package.swift` will target macOS 13+ and use `.executableTarget` with SwiftUI framework dependency.

## Verification Plan

1. **Build**: `swift build` succeeds with no errors
2. **OAuth flow**: Add one account → browser opens → sign in → token saved to Keychain → account appears in popover
3. **Unread count**: Menu bar shows correct total; popover shows per-account counts matching Gmail Primary inbox
4. **Email previews**: Top 2 sender + subject lines appear for accounts with unreads
5. **Polling**: Wait 5 minutes → counts update automatically
6. **Notifications**: Send a test email to one account → within 5 minutes, macOS banner appears
7. **Click to open**: Click account row → Gmail opens in browser for correct account
8. **Multiple accounts**: Add 2+ accounts → all display correctly, concurrent fetch works
9. **Settings**: Add/remove accounts, change colors, toggle launch at login
10. **Edge cases**: Token expiry → silent refresh; no internet → graceful error; 0 unreads → dimmed rows, icon turns gray
