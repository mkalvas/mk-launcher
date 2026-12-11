import AppKit

enum Firefox {
    static func command(_ text: String) -> Process? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:"org.mozilla.firefox"),
              let binary = Bundle(url:url)?.executableURL else { return nil }
        let process = Process()
        process.executableURL = binary
        // Keep leading dashes in the query from being parsed as browser options.
        process.arguments = ["--search",text.hasPrefix("-") ? " " + text : text]
        return process
    }

    static func search(_ text: String) {
        guard let process = command(text) else { failure(); return }
        process.terminationHandler = { task in
            if task.terminationStatus != 0 { DispatchQueue.main.async { failure() } }
        }
        do { try process.run() } catch { NSApp.presentError(error) }
    }

    private static func failure() {
        let alert = NSAlert()
        alert.messageText = "Couldn’t search in Firefox"
        alert.informativeText = "Check that Firefox is installed and can open normally."
        alert.runModal()
    }
}
