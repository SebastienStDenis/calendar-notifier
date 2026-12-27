import AppKit

/// Runs from the run loop, because a modal alert inside a task stops every other task on the main actor.
@MainActor
func showAlert(_ title: String, _ text: String, link: (title: String, url: URL)? = nil) {
    RunLoop.main.perform {
        MainActor.assumeIsolated {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = text
            if let link {
                alert.addButton(withTitle: link.title)
                alert.addButton(withTitle: "Close").keyEquivalent = "\u{1b}"
            }
            NSApplication.shared.activate()
            let answer = alert.runModal()
            if let link, answer == .alertFirstButtonReturn { NSWorkspace.shared.open(link.url) }
        }
    }
}
