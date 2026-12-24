import NotifierCore
import SwiftUI

struct Panel: View {
    let accounts: Accounts
    let notifications: Notifications
    let settings: Settings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            header.padding([.horizontal, .top], 16)
            ScrollView {
                sections.padding(16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: (NSScreen.main?.visibleFrame.height ?? 800) - 80)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 330)
        .task {
            settings.refreshOpensAtLogin()
            await notifications.refreshPermission()
        }
    }

    private var header: some View {
        HStack {
            Text("Calendar Notifier").font(.headline)
            Spacer()
            Menu {
                Button("Add Google Account", action: addAccount)
                if !accounts.states.isEmpty {
                    Menu("Remove Account") {
                        ForEach(accounts.states, id: \.email) { account in
                            Menu(account.email) {
                                Button("Remove", role: .destructive) { remove(account.email) }
                            }
                        }
                    }
                }
                Divider()
                Button("Send Test Notification", action: sendTest).disabled(!notifications.isAllowed)
                Toggle("Open at Login", isOn: Binding(get: { settings.opensAtLogin }, set: setOpensAtLogin))
                Divider()
                if let date = accounts.lastChecked {
                    Text("Last checked at \(date.formatted(date: .omitted, time: .shortened))")
                }
                Button("Quit Calendar Notifier") { NSApplication.shared.terminate(nil) }
            } label: {
                Image(systemName: "gearshape").font(.title3).frame(width: 28, height: 28)
            }
            .menuIndicator(.hidden)
            .buttonStyle(HoverButtonStyle(shape: AnyShape(.circle), iconColor: .primary))
            .fixedSize()
            .padding(-6)
            .accessibilityLabel("Settings")
        }
    }

    private var sections: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !notifications.isAllowed { enableNotifications }
            section("Notifications") {
                types
                    .disabled(!notifications.isAllowed)
                    .allowsHitTesting(notifications.isAllowed)
            }
            section("Accounts") { accountList }
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private var enableNotifications: some View {
        Button(action: openNotificationSettings) {
            Text("Enable System Notifications").fontWeight(.medium).frame(maxWidth: .infinity).padding(8).redCapsule()
        }
        .buttonStyle(HoverButtonStyle(shape: AnyShape(.capsule)))
    }

    private var signInAgain: some View {
        Button(action: addAccount) {
            Text("Sign In Again")
                .font(.caption.weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .redCapsule()
        }
        .buttonStyle(HoverButtonStyle(shape: AnyShape(.capsule)))
    }

    private var accountList: some View {
        VStack(alignment: .leading, spacing: 6) {
            if accounts.states.isEmpty {
                Button(action: addAccount) {
                    HStack(spacing: 8) {
                        Image(systemName: "plus").foregroundStyle(.secondary).frame(width: 18)
                        Text("Add Google Account").fontWeight(.medium)
                        Spacer(minLength: 0)
                    }
                    .padding(6)
                }
                .buttonStyle(HoverButtonStyle())
            }
            ForEach(accounts.states, id: \.email) { account in
                VStack(alignment: .leading, spacing: 0) {
                    accountHeader(account.email)
                    if !settings.collapsedAccounts.contains(account.email) {
                        ForEach(account.calendars, id: \.id) { calendar in
                            CalendarRow(calendar: calendar, name: calendar.name == account.email ? "Main Calendar" : calendar.name) { toggle(calendar, in: account) }
                        }
                    }
                }
                .clipped()
            }
        }
        .padding(6)
        .glassEffect(in: .rect(cornerRadius: 16))
    }

    @ViewBuilder
    private func accountHeader(_ email: String) -> some View {
        let isCollapsed = settings.collapsedAccounts.contains(email)
        Button { animate { settings.toggleCollapsed(email) } } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                    .frame(width: 18)
                Text(email).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(6)
        }
        .buttonStyle(HoverButtonStyle())
        .accessibilityValue(isCollapsed ? "Collapsed" : "Expanded")
        Group {
            if accounts.needsSignIn(email) {
                signInAgain
            } else if let problem = accounts.problems[email] {
                Text(problem).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(problem)
            }
        }
        .padding(.leading, 32)
        .padding(.bottom, 5)
    }

    private func animate(_ change: () -> Void) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3), change)
    }

    private var types: some View {
        GlassEffectContainer(spacing: 0) {
            // Round corners make the gap between columns look wider than the one between rows.
            LazyVGrid(columns: [GridItem(spacing: 8), GridItem()], spacing: 9) {
                ForEach(NotificationType.allCases, id: \.self) { type in
                    TypeTile(type: type, isOn: settings.enabledTypes.contains(type)) { settings.toggle(type) }
                }
            }
        }
    }

    private func toggle(_ calendar: SavedCalendar, in account: AccountState) {
        do {
            try accounts.toggleCalendar(calendar.id, email: account.email)
        } catch {
            showAlert("Could not save this setting", error.localizedDescription)
        }
        Task { await accounts.checkAll() }
    }

    private func remove(_ email: String) {
        animate {
            accounts.remove(email)
            if settings.collapsedAccounts.contains(email) { settings.toggleCollapsed(email) }
        }
    }

    private func addAccount() {
        Task {
            do {
                try await accounts.signIn()
            } catch SignInError.cancelled {
            } catch {
                showAlert("Could not sign in", error.localizedDescription)
            }
        }
    }

    private func sendTest() {
        dismiss()
        Task {
            if await !accounts.showTest() {
                showAlert("No event to test with", "The test needs an upcoming event that has a set time and does not repeat.")
            }
        }
    }

    private func openNotificationSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)")!)
    }

    private func setOpensAtLogin(_ isOn: Bool) {
        do {
            try settings.setOpensAtLogin(isOn)
        } catch {
            showAlert("Could not change this setting", error.localizedDescription)
        }
    }
}

private struct CalendarRow: View {
    let calendar: SavedCalendar
    let name: String
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Image(systemName: calendar.isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(calendar.color.flatMap(Color.init(hex:)) ?? .accentColor)
                    .frame(width: 18)
                Text(name).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
        }
        .buttonStyle(HoverButtonStyle())
        .accessibilityAddTraits(calendar.isOn ? .isSelected : [])
    }
}

private struct TypeTile: View {
    let type: NotificationType
    let isOn: Bool
    let toggle: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isOn ? .white : .secondary)
                    .frame(width: 32, height: 32)
                    .background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: .circle)
                VStack(alignment: .leading, spacing: 1) {
                    Text(type.label).fontWeight(.medium).lineLimit(1)
                    Text(isOn ? "Enabled" : "Disabled").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .saturation(isEnabled ? 1 : 0)
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(HoverButtonStyle(shape: AnyShape(.rect(cornerRadius: 16))))
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16))
        .animation(.smooth(duration: 0.2), value: isOn)
    }

    private var symbol: String {
        switch type {
        case .added: "plus"
        case .changed: "pencil"
        case .cancelled: "xmark"
        case .replies: "arrowshape.turn.up.left.fill"
        }
    }
}

private struct HoverButtonStyle: ButtonStyle {
    var shape = AnyShape(.rect(cornerRadius: 10))
    var iconColor: Color?

    func makeBody(configuration: Configuration) -> some View {
        HoverLabel(configuration: configuration, shape: shape, iconColor: iconColor)
    }
}

private struct HoverLabel: View {
    let configuration: ButtonStyleConfiguration
    let shape: AnyShape
    let iconColor: Color?
    private let isHovered = State(initialValue: false)

    var body: some View {
        let isActive = isHovered.wrappedValue || configuration.isPressed
        configuration.label
            .foregroundStyle(iconColor.map { isActive ? AnyShapeStyle($0) : AnyShapeStyle(.secondary) } ?? AnyShapeStyle(.primary))
            .overlay { shape.fill((iconColor ?? .primary).opacity(configuration.isPressed ? 0.18 : isActive ? 0.09 : 0)) }
            .contentShape(shape)
            .onHover { isHovered.wrappedValue = $0 }
            .onDisappear { isHovered.wrappedValue = false }
            .animation(.smooth(duration: 0.15), value: isActive)
            .animation(.smooth(duration: 0.1), value: configuration.isPressed)
    }
}

private extension View {
    func redCapsule() -> some View {
        foregroundStyle(.red).background(.red.opacity(0.15), in: .capsule)
    }
}

private extension Color {
    init?(hex: String) {
        guard hex.count == 7, let value = Int(hex.dropFirst(), radix: 16) else { return nil }
        self.init(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
}
