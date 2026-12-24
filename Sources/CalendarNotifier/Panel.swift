import NotifierCore
import SwiftUI

struct Panel: View {
    let accounts: Accounts
    let notifications: Notifications
    let settings: Settings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if !notifications.isAllowed { notificationsOff }
            if accounts.states.isEmpty {
                Button(action: addAccount) {
                    Label("Add Google account", systemImage: "plus").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
            } else {
                types
                calendars
            }
        }
        .padding(16)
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
                Button("Add Google account", action: addAccount)
                Button("Send a test notification", action: sendTest)
                Toggle("Open at login", isOn: Binding(get: { settings.opensAtLogin }, set: setOpensAtLogin))
                Divider()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            } label: {
                Image(systemName: "gearshape").font(.title3)
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .fixedSize()
            .accessibilityLabel("Settings")
        }
    }

    private var notificationsOff: some View {
        Button {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
        } label: {
            Label("Notifications are off. Open System Settings", systemImage: "bell.slash").frame(maxWidth: .infinity)
        }
        .buttonStyle(.glass)
        .controlSize(.large)
    }

    private var calendars: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(accounts.states, id: \.email) { account in
                    VStack(alignment: .leading, spacing: 2) {
                        accountHeader(account.email)
                        ForEach(account.calendars, id: \.id) { calendar in
                            CalendarRow(calendar: calendar, name: calendar.name == account.email ? "Main calendar" : calendar.name) { toggle(calendar, in: account) }
                        }
                    }
                }
            }
            .padding(12)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: 280)
        .fixedSize(horizontal: false, vertical: true)
        .glassEffect(in: .rect(cornerRadius: 16))
    }

    private func accountHeader(_ email: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(email).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text(accounts.statusText[email] ?? "Not checked yet").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if accounts.needsSignIn(email) {
                Button("Sign in again", action: addAccount).controlSize(.small)
            }
            Menu {
                Button("Remove account") { accounts.remove(email) }
            } label: {
                Image(systemName: "gearshape")
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .fixedSize()
            .accessibilityLabel("Settings for \(email)")
        }
        .padding(.bottom, 4)
    }

    private var types: some View {
        GlassEffectContainer(spacing: 0) {
            LazyVGrid(columns: [GridItem(spacing: 10), GridItem()], spacing: 10) {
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
        guard notifications.isAllowed else {
            return showAlert("Notifications are off", "Turn them on for Calendar Notifier in System Settings.")
        }
        Task {
            if await !accounts.showTest() {
                showAlert("No event to test with", "The test needs an upcoming event that has a set time and does not repeat.")
            }
        }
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
                Text(name).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 3)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(calendar.isOn ? .isSelected : [])
    }
}

private struct TypeTile: View {
    let type: NotificationType
    let isOn: Bool
    let toggle: () -> Void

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
                    Text(isOn ? "On" : "Off").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 18))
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

private extension Color {
    init?(hex: String) {
        guard hex.count == 7, let value = Int(hex.dropFirst(), radix: 16) else { return nil }
        self.init(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
}
