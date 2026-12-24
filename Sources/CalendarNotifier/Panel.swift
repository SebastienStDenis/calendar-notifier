import NotifierCore
import SwiftUI

struct Panel: View {
    let accounts: Accounts
    let notifications: Notifications
    let settings: Settings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let accountToRemove = State<String?>(initialValue: nil)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if !notifications.isAllowed { notificationsOff }
            if accounts.states.isEmpty {
                Button(action: addAccount) {
                    Label("Add Google account", systemImage: "plus")
                        .fontWeight(.medium)
                        .frame(maxWidth: .infinity)
                        .padding(8)
                        .foregroundStyle(.white)
                        .background(.tint, in: .capsule)
                }
                .buttonStyle(HoverButtonStyle(shape: AnyShape(.capsule)))
            } else {
                section("Notifications") { types }
                section("Accounts") { ScrollViewReader(content: calendars) }
            }
        }
        .padding(16)
        .frame(width: 330)
        .task {
            settings.refreshOpensAtLogin()
            await notifications.refreshPermission()
        }
        .onDisappear { accountToRemove.wrappedValue = nil }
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
                Image(systemName: "gearshape").font(.title3).frame(width: 28, height: 28)
            }
            .menuIndicator(.hidden)
            .buttonStyle(HoverButtonStyle(shape: AnyShape(.circle), iconColor: .primary))
            .fixedSize()
            .padding(-6)
            .accessibilityLabel("Settings")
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

    private var notificationsOff: some View {
        Button {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
        } label: {
            Label("Notifications are off. Open System Settings", systemImage: "bell.slash").frame(maxWidth: .infinity).padding(8)
        }
        .buttonStyle(HoverButtonStyle(shape: AnyShape(.capsule)))
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private func calendars(_ scroll: ScrollViewProxy) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(accounts.states, id: \.email) { account in
                    VStack(alignment: .leading, spacing: 0) {
                        accountHeader(account.email)
                        if accountToRemove.wrappedValue == account.email {
                            confirmRemoval(account.email)
                                .id("remove \(account.email)")
                                .onAppear { animate { scroll.scrollTo("remove \(account.email)") } }
                        }
                        if !settings.collapsedAccounts.contains(account.email) {
                            ForEach(account.calendars, id: \.id) { calendar in
                                CalendarRow(calendar: calendar, name: calendar.name == account.email ? "Main calendar" : calendar.name) { toggle(calendar, in: account) }
                            }
                        }
                    }
                    .clipped()
                }
            }
            .padding(6)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: 280)
        .fixedSize(horizontal: false, vertical: true)
        .glassEffect(in: .rect(cornerRadius: 16))
    }

    private func accountHeader(_ email: String) -> some View {
        let isCollapsed = settings.collapsedAccounts.contains(email)
        return HStack(spacing: 6) {
            Button {
                animate {
                    accountToRemove.wrappedValue = nil
                    settings.toggleCollapsed(email)
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(email).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                        Text(accounts.statusText[email] ?? "Not checked yet").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(6)
            }
            .buttonStyle(HoverButtonStyle())
            .accessibilityValue(isCollapsed ? "Collapsed" : "Expanded")
            if accounts.needsSignIn(email) {
                Button(action: addAccount) { pill("Sign in").background(.quaternary, in: .capsule) }
                    .buttonStyle(HoverButtonStyle(shape: AnyShape(.capsule)))
            }
            if !isCollapsed {
                Button { animate { accountToRemove.wrappedValue = email } } label: {
                    Image(systemName: "trash").frame(width: 28, height: 28)
                }
                .buttonStyle(HoverButtonStyle(shape: AnyShape(.circle), iconColor: .red))
                .help("Remove account")
                .accessibilityLabel("Remove account \(email)")
            }
        }
    }

    private func confirmRemoval(_ email: String) -> some View {
        HStack(spacing: 6) {
            Text("Remove account?")
            Spacer(minLength: 0)
            Button { animate { accountToRemove.wrappedValue = nil } } label: {
                pill("Cancel").background(.quaternary, in: .capsule)
            }
            .keyboardShortcut(.cancelAction)
            Button {
                animate {
                    accountToRemove.wrappedValue = nil
                    accounts.remove(email)
                }
            } label: {
                pill("Remove").foregroundStyle(.white).background(Color(nsColor: .systemRed), in: .capsule)
            }
            .accessibilityLabel("Confirm removing \(email)")
        }
        .buttonStyle(HoverButtonStyle(shape: AnyShape(.capsule)))
        .padding(.leading, 32)
        .padding(.trailing, 6)
        .padding(.vertical, 5)
    }

    private func pill(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.medium)).padding(.horizontal, 10).padding(.vertical, 4)
    }

    private func animate(_ change: () -> Void) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3), change)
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
        dismiss()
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
                    .contentTransition(.symbolEffect(.replace))
                    .animation(.smooth(duration: 0.2), value: calendar.isOn)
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
        }
        .buttonStyle(HoverButtonStyle(shape: AnyShape(.rect(cornerRadius: 18))))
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

private extension Color {
    init?(hex: String) {
        guard hex.count == 7, let value = Int(hex.dropFirst(), radix: 16) else { return nil }
        self.init(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
}
