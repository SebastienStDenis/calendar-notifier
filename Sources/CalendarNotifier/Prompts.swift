import AppKit

@MainActor
func showAlert(_ title: String, _ text: String) {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = text
    NSApplication.shared.activate()
    alert.runModal()
}
