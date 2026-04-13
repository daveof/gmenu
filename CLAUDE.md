# GMenu

macOS menu bar app for monitoring multiple Gmail accounts. Shows unread Primary email counts and message previews without opening a browser.

## Tech Stack

- **Language:** Swift 6.0 (strict concurrency)
- **UI:** SwiftUI with `MenuBarExtra(.window)` for rich popover
- **Target:** macOS 14+ (Sonoma)
- **Build:** Swift Package Manager (`swift build`) + `scripts/build-app.sh` for .app bundle
- **API:** Gmail REST API v1 via URLSession
- **Auth:** Google OAuth 2.0 with PKCE, loopback redirect server

## Architecture

```
Sources/GMenu/
├── GMenuApp.swift              # @main entry, MenuBarExtra + Settings scenes
├── Models/
│   ├── AccountState.swift      # @Observable AccountState, AccountConfig, MessagePreview
│   ├── OAuthTokens.swift       # Token model with expiry check
│   └── OAuthConfig.swift       # Loads client_id/secret from Application Support
├── Views/
│   ├── AccountListView.swift   # Popover: account list, refresh, settings link
│   ├── AccountRowView.swift    # Single account row with email previews
│   └── SettingsView.swift      # Account management, colors, launch at login
├── Services/
│   ├── GmailService.swift      # @Observable @MainActor — polling, state, persistence
│   ├── GmailAPIClient.swift    # Stateless Sendable REST client
│   ├── OAuthManager.swift      # Loopback OAuth flow + token refresh
│   └── NotificationManager.swift # UNUserNotificationCenter wrapper
└── Utilities/
    ├── KeychainManager.swift   # File-based token storage in Application Support
    └── BrowserHelper.swift     # AppleScript tab reuse via osascript
```

## Key Design Decisions

- **File-based token storage** instead of Keychain — avoids password prompts for unsigned/ad-hoc signed builds
- **Loopback HTTP server for OAuth** instead of ASWebAuthenticationSession — avoids Swift 6 actor isolation crashes on the callback thread
- **Sequential account refresh** instead of TaskGroup — AccountState is not Sendable, and for 4-6 accounts the latency difference is negligible
- **osascript subprocess** for browser tab control instead of NSAppleScript — stable TCC entry that persists across app re-signing
- **NotificationManager guards on bundle identifier** — UNUserNotificationCenter crashes without a proper app bundle; notifications silently no-op when running as bare SPM executable
- **OAuth credentials loaded from external config** — `~/Library/Application Support/GMenu/oauth-config.json`, never committed to git

## Building

### Development (debug)

```bash
swift build
.build/debug/GMenu
```

### Tests

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
```

The `DEVELOPER_DIR` override is required — the Command Line Tools lack Swift Testing framework.

### Production (.app bundle)

```bash
./scripts/build-app.sh
```

This builds release, creates `build/GMenu.app` with proper Info.plist and code signing, and installs to `/Applications/`.

### Xcode

Open the project in Xcode:
```bash
open GMenu.xcodeproj
```

Set the scheme to `GMenu` and run. The Xcode project mirrors the SPM package configuration.

## Setup

### Google Cloud OAuth (required)

1. Go to https://console.cloud.google.com
2. Create a project → Enable the **Gmail API**
3. Create **OAuth 2.0 credentials** → "Desktop app" type
4. Create the config file:

```bash
mkdir -p ~/Library/Application\ Support/GMenu
cat > ~/Library/Application\ Support/GMenu/oauth-config.json << 'EOF'
{
  "clientId": "YOUR_CLIENT_ID.apps.googleusercontent.com",
  "clientSecret": "YOUR_CLIENT_SECRET"
}
EOF
```

### Browser Tab Reuse

When clicking an account, GMenu uses AppleScript (via osascript) to find and activate existing Gmail tabs. macOS will prompt for Automation permission on first use — allow it. Supports Chrome, Arc, Brave, Edge, Safari.

## Data Storage

All data lives in `~/Library/Application Support/GMenu/`:

- `accounts.json` — account configs (email, color)
- `tokens/` — OAuth tokens per account (0700 permissions)
- `oauth-config.json` — Google OAuth client credentials

## Conventions

- All `@MainActor` isolation for UI-bound state
- Swift 6 strict concurrency throughout
- `@Observable` for reactive state (not ObservableObject)
- No third-party dependencies — only Apple frameworks + URLSession
- Bundle ID: `ai.gmtlabs.gmenu`
