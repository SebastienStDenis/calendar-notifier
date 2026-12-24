import AppKit

/// Runs from the run loop, because a modal alert inside a task stops every other task on the main actor.
@MainActor
func showAlert(_ title: String, _ text: String) {
    RunLoop.main.perform {
        MainActor.assumeIsolated {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = text
            NSApplication.shared.activate()
            alert.runModal()
        }
    }
}
