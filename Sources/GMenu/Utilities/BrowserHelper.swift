import AppKit

enum BrowserHelper {
    static func openGmail(for email: String) {
        let gmailURL = "https://mail.google.com/mail/u/?authuser=\(email)"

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
            if let url = URL(string: gmailURL) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    /// Chrome-based: each account gets its own tab. We tag tabs by navigating
    /// to authuser=email, which Gmail resolves to /mail/u/N/. On subsequent
    /// clicks we find the tab whose URL contains /mail/u/ for that account
    /// by storing a mapping, OR we look for the title which contains the
    /// account name. Simplest reliable approach: use the page title, which
    /// Gmail sets to "Inbox (N) - email@domain.com - Gmail".
    private static func activateOrOpen(chromeApp: String, email: String, url: String) {
        let script = """
        tell application "\(chromeApp)"
            set found to false
            repeat with w in windows
                set tabIndex to 0
                repeat with t in tabs of w
                    set tabIndex to tabIndex + 1
                    if URL of t contains "mail.google.com" and title of t contains "\(email)" then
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
                repeat with t in tabs of w
                    if URL of t contains "mail.google.com" and name of t contains "\(email)" then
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
        // Use osascript subprocess instead of NSAppleScript — osascript has
        // its own stable Automation TCC entry that survives app re-signing.
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = ["-e", source]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
            task.waitUntilExit()
            if task.terminationStatus != 0 {
                if let url = URL(string: fallbackURL) {
                    NSWorkspace.shared.open(url)
                }
            }
        } catch {
            if let url = URL(string: fallbackURL) {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
