import AppKit

@MainActor
func showAlert(_ title: String, _ text: String) {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = text
    NSApplication.shared.activate()
    alert.runModal()
}

@MainActor
func askForGitHubToken() -> String? {
    let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
    field.placeholderString = "Token"
    let alert = NSAlert()
    alert.messageText = "Connect to GitHub"
    alert.informativeText = "Create a token with the \"user\" permission, then paste it here."
    alert.accessoryView = field
    ["Connect", "Create Token", "Cancel"].forEach { alert.addButton(withTitle: $0) }
    alert.window.initialFirstResponder = field
    while true {
        NSApplication.shared.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            let token = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !token.isEmpty { return token }
        case .alertSecondButtonReturn:
            NSWorkspace.shared.open(
                URL(string: "https://github.com/settings/tokens/new?scopes=user&description=Calendar%20Notifier")!)
        default: return nil
        }
    }
}
