import AppKit

enum BrowserHelper {
    /// Try to activate an existing Gmail tab for this account, or open a new one.
    static func openGmail(for email: String) {
        let gmailURL = "https://mail.google.com/mail/u/?authuser=\(email)"

        // Detect default browser
        let defaultBrowser = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
        let browserName = defaultBrowser?.lastPathComponent.replacingOccurrences(of: ".app", with: "") ?? ""

        switch browserName {
        case "Google Chrome", "Google Chrome Canary":
            activateOrOpen(chromeApp: "Google Chrome", email: email, url: gmailURL)
        case "Chromium":
            activateOrOpen(chromeApp: "Chromium", email: email, url: gmailURL)
        case "Arc":
            activateOrOpen(chromeApp: "Arc", email: email, url: gmailURL)
        case "Brave Browser":
            activateOrOpen(chromeApp: "Brave Browser", email: email, url: gmailURL)
        case "Microsoft Edge":
            activateOrOpen(chromeApp: "Microsoft Edge", email: email, url: gmailURL)
        case "Safari":
            activateOrOpenSafari(email: email, url: gmailURL)
        default:
            // Unknown browser — just open a new tab
            if let url = URL(string: gmailURL) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    /// Chrome-based browsers all use the same AppleScript dictionary
    private static func activateOrOpen(chromeApp: String, email: String, url: String) {
        let script = """
        tell application "\(chromeApp)"
            set found to false
            repeat with w in windows
                set tabIndex to 0
                repeat with t in tabs of w
                    set tabIndex to tabIndex + 1
                    if URL of t contains "mail.google.com" and URL of t contains "\(email)" then
                        set active tab index of w to tabIndex
                        set index of w to 1
                        set found to true
                        exit repeat
                    end if
                end repeat
                if found then exit repeat
            end repeat
            if not found then
                if (count of windows) > 0 then
                    tell front window to make new tab with properties {URL:"\(url)"}
                else
                    open location "\(url)"
                end if
            end if
            activate
        end tell
        """
        runAppleScript(script, fallbackURL: url)
    }

    private static func activateOrOpenSafari(email: String, url: String) {
        let script = """
        tell application "Safari"
            set found to false
            repeat with w in windows
                set tabIndex to 0
                repeat with t in tabs of w
                    set tabIndex to tabIndex + 1
                    if URL of t contains "mail.google.com" and URL of t contains "\(email)" then
                        set current tab of w to t
                        set index of w to 1
                        set found to true
                        exit repeat
                    end if
                end repeat
                if found then exit repeat
            end repeat
            if not found then
                tell front window to set current tab to (make new tab with properties {URL:"\(url)"})
            end if
            activate
        end tell
        """
        runAppleScript(script, fallbackURL: url)
    }

    private static func runAppleScript(_ source: String, fallbackURL: String) {
        if let script = NSAppleScript(source: source) {
            var error: NSDictionary?
            script.executeAndReturnError(&error)
            if error != nil {
                // AppleScript failed (e.g. no permission) — fall back to open
                if let url = URL(string: fallbackURL) {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }
}
