import NotifierCore
import SwiftUI

struct Panel: View {
    let accounts: Accounts
    let clock: Clock
    let gitHub: GitHub
    let notifications: Notifications
    let settings: Settings
    let updates: Updates
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    private let isManagingAccounts = State(initialValue: false)
    private let showsMoreEvents = State(initialValue: false)
    private let isHoveringSkip = State(initialValue: false)
    /// The refreshes and checks for an update that the title sweeps for.
    private let titleTasks = State(initialValue: 0)
    private let sweepStart = State<Date?>(initialValue: nil)
    /// Follows `optionalRows` with an animation. Animating in place would not resize the window smoothly.
    private let shownRows = State<OptionalRows?>(initialValue: nil)

    static let width: CGFloat = 350
    static let margin: CGFloat = 16

    var body: some View {
        VStack(spacing: 0) {
            header(headerState).padding([.horizontal, .top], Self.margin)
            ScrollView {
                sections.padding(Self.margin)
            }
            .scrollBounceBehavior(.basedOnSize)
            // With a mouse connected, the scroll bar would take up space and make the content narrower.
            .scrollIndicators(.never)
            .frame(maxHeight: (NSScreen.main?.visibleFrame.height ?? 800) - 80)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: Self.width)
        .panelBackground()
        .environment(\.interfaceStyle, settings.interfaceStyle)
        .task {
            settings.refreshOpensAtLogin()
            await notifications.refreshPermission()
        }
        .task { await updates.announceUpdate() }
        .onAppear {
            clock.refresh()
            shownRows.wrappedValue = optionalRows
        }
        .onChange(of: optionalRows) {
            // The code takes a moment to arrive. Showing something in between would make the panel jump.
            if !optionalRows.isRequestingCode { animate { shownRows.wrappedValue = optionalRows } }
        }
        .onDisappear {
            isManagingAccounts.wrappedValue = false
            showsMoreEvents.wrappedValue = false
        }
    }

    private var headerState: HeaderState {
        HeaderState(
            announcement: updates.announcement, showsUpdatePill: showsUpdatePill, installStatus: updates.installStatus,
            warningIcons: shownWarningIcons)
    }

    /// Everything in it keeps its full width. Otherwise the stack gives each side only a share of the space, and text
    /// wraps even when there is room.
    func header(_ state: HeaderState) -> some View {
        HStack {
            title(state.announcement).fixedSize()
            Spacer()
            HStack(spacing: 0) {
                if state.showsUpdatePill { updatePill(state.installStatus) }
                warningIcons(state.warningIcons)
            }
            .fixedSize()
            // The app's usual animation does most of its change in the first moments, which makes a fade look like a jump.
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: state)
            if isManagingAccounts.wrappedValue { doneButton } else { settingsMenu }
        }
    }

    private func title(_ announcement: Updates.Announcement?) -> some View {
        ZStack(alignment: .leading) {
            if let announcement {
                // The check mark comes last, so that the text starts where the title does.
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(announcement.text).font(.headline.weight(.regular))
                    checkmark(lineWidth: 1.4)
                        // Stands on the same line as the letters. Its own line sticks out of its frame a little.
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1 }
                        .accessibilityHidden(true)
                }
                .transition(ComeForward())
            } else {
                titleButton.transition(ComeForward())
            }
        }
        .animation(ComeForward.animation, value: announcement)
    }

    private var titleButton: some View {
        Button(action: refresh) {
            SweepingText(text: "Calendar Notifier", start: sweepStart.wrappedValue)
                .font(.headline)
                .padding(.horizontal, 8)
                .frame(height: 28)
        }
        .buttonStyle(HoverButtonStyle(shape: AnyShape(.capsule)))
        // Only the highlight sticks out, so that the title stays in line with what is below it.
        .padding(.horizontal, -8)
        .padding(.vertical, -6)
        .help("Refresh")
        .accessibilityHint("Refreshes your calendars and GitHub status, and checks for an update")
        .accessibilityValue(sweepStart.wrappedValue == nil ? "" : updates.isChecking ? "Checking for Update" : "Refreshing")
    }

    private var showsUpdatePill: Bool {
        if updates.installStatus != nil { return true }
        // An announcement leaves no room for it beside the warning icons.
        return updates.isUnseen && updates.announcement == nil
    }

    private func updatePill(_ status: Updates.InstallStatus?) -> some View {
        updateButton(status)
            .clipShape(.capsule)
            .surface(.capsule)
            .padding(.vertical, -6)
            // The round button beside it sticks out of its frame by this much.
            .padding(.trailing, 6)
    }

    private var shownWarningIcons: WarningIcons {
        let canCheckGitHub = gitHub.hasAccount && !gitHub.needsSignIn
        return WarningIcons(
            hasNotificationsOff: !notifications.isAllowed && !notifications.explainsOff,
            hasRestriction: canCheckGitHub && gitHub.isStatusRestricted && !gitHub.explainsRestriction,
            recheckStatus: canCheckGitHub ? gitHub.recheckStatus : nil)
    }

    /// What is left of the warnings at the top after you dismiss them, in the same order.
    private func warningIcons(_ icons: WarningIcons) -> some View {
        HStack(spacing: 6) {
            if icons.hasNotificationsOff {
                warningIcon("Notifications Are Off", color: .mutedRed, action: notifications.explainOff) {
                    Image(systemName: "bell.slash.fill").font(.system(size: 10, weight: .bold))
                }
                .surface(.circle, tint: .red.opacity(0.15))
            }
            if icons.hasRestriction || icons.recheckStatus != nil {
                // On the same glass, so that one fades into the other in place.
                ZStack {
                    if let status = icons.recheckStatus {
                        recheckProgress(status)
                    } else {
                        warningIcon(
                            "Check GitHub Status Again", color: .mutedYellow(in: colorScheme), action: recheckGitHub
                        ) {
                            Image(nsImage: Self.gitHubIcon).resizable().frame(width: 12, height: 12)
                        }
                    }
                }
                .surface(.circle, tint: icons.recheckStatus == nil ? .yellowTint(in: colorScheme) : nil)
            }
        }
        // Taller than the title otherwise, which would make the header grow.
        .padding(.vertical, -2)
    }

    private func warningIcon(
        _ label: String, color: Color, action: @escaping () -> Void, @ViewBuilder icon: () -> some View
    ) -> some View {
        Button(action: action) { icon().foregroundStyle(color).frame(width: 20, height: 20) }
            .buttonStyle(HoverButtonStyle(shape: AnyShape(.circle)))
            .help(label)
            .accessibilityLabel(label)
    }

    private func spinnerOrCheckmark(isDone: Bool) -> some View {
        ZStack {
            ProgressView()
                .controlSize(.small)
                .opacity(isDone ? 0 : 1)
            checkmark(lineWidth: 1.75).opacity(isDone ? 1 : 0)
        }
    }

    private func checkmark(lineWidth: CGFloat) -> some View {
        Checkmark()
            .stroke(.secondary, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            .frame(width: 12, height: 8.25)
    }

    private func updateButton(_ status: Updates.InstallStatus?) -> some View {
        Button(action: installUpdate) {
            HStack(spacing: 5) {
                ZStack {
                    if status == nil {
                        Image(nsImage: Self.updateIcon)
                            .overlay(alignment: .bottomTrailing) {
                                // The same dot as on the menu bar icon, to show that the update is the reason for it.
                                if updates.isUnseen { Image(nsImage: Self.updateDot) }
                            }
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(width: 14, height: 14)
                .accessibilityHidden(true)
                Text(status?.rawValue ?? "Update").font(.subheadline.weight(.medium)).contentTransition(.opacity)
            }
            .padding(.leading, 8)
            // Leaves room for the close button, which sits on top so that the highlight fills the whole pill.
            .padding(.trailing, status == nil ? 32 : 10)
            .frame(height: 28)
        }
        .buttonStyle(HoverButtonStyle(shape: AnyShape(.capsule), highlightsOnHover: !isHoveringSkip.wrappedValue))
        .disabled(status != nil)
        .overlay(alignment: .trailing) {
            if status == nil {
                closeButton("Skip This Update") { animate { updates.skip() } }
                    .onHover { isHoveringSkip.wrappedValue = $0 }
                    .onDisappear { isHoveringSkip.wrappedValue = false }
                    .padding(.trailing, 2)
            }
        }
    }

    private var doneButton: some View {
        Button { animate { isManagingAccounts.wrappedValue = false } } label: {
            Checkmark()
                .stroke(style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                .frame(width: 12, height: 8.25)
                .frame(width: 28, height: 28)
        }
        .buttonStyle(HoverButtonStyle(shape: AnyShape(.circle)))
        .surface(.circle)
        .padding(-6)
        .accessibilityLabel("Done")
    }

    private var settingsMenu: some View {
        Menu {
            if gitHub.isNotBusy {
                Button("Set GitHub Busy", action: setBusy).disabled(!gitHub.canSetBusy)
                Divider()
            }
            if hasAccounts {
                Button("Manage Accounts") { animate { isManagingAccounts.wrappedValue = true } }
            }
            Picker("Open Events In", selection: Binding(get: { settings.calendarApp }, set: { settings.calendarApp = $0 })) {
                ForEach(CalendarApp.allCases, id: \.self) { Text($0.label) }
            }
            .pickerStyle(.menu)
            Picker("Style", selection: Binding(get: { settings.interfaceStyle }, set: { settings.interfaceStyle = $0 })) {
                ForEach(InterfaceStyle.allCases, id: \.self) { Text($0.label) }
            }
            .pickerStyle(.menu)
            Menu("Menu Bar") {
                Toggle("Show Next Event", isOn: Binding(get: { settings.showsEvent }, set: { settings.showsEvent = $0 }))
                Toggle(
                    "Include Event Names",
                    isOn: Binding(get: { settings.showsEventName }, set: { settings.showsEventName = $0 }))
                    .disabled(!settings.showsEvent)
            }
            Toggle("Open at Login", isOn: Binding(get: { settings.opensAtLogin }, set: { setOpensAtLogin($0) }))
            Divider()
            Button("Send Test Notification", action: sendTest).disabled(!notifications.isAllowed)
            if let release = updates.available {
                Button(updates.installStatus?.rawValue ?? "Update to \(release.version)", action: installUpdate)
                    .disabled(updates.installStatus != nil)
            } else {
                Button(updates.isChecking ? "Checking for Update…" : "Check for Update", action: checkForUpdate)
                    .disabled(updates.isChecking)
            }
            Link("Privacy Policy", destination: URL(string: "https://sebastienstdenis.github.io/calendar-notifier/privacy")!)
            Divider()
            Button("Quit Calendar Notifier") { NSApplication.shared.terminate(nil) }
        } label: {
            Image(systemName: "gearshape").font(.title3).foregroundStyle(.secondary).frame(width: 28, height: 28)
        }
        .menuIndicator(.hidden)
        .buttonStyle(HoverButtonStyle(shape: AnyShape(.circle)))
        .fixedSize()
        .padding(-6)
        .accessibilityLabel("Settings")
    }

    private var sections: some View {
        let rows = shownRows.wrappedValue ?? optionalRows
        return VStack(alignment: .leading, spacing: 14) {
            if rows.explainsNotificationsOff || rows.explainsRestriction { warnings(rows) }
            if rows.isBusy {
                busyPill
            } else if rows.offersBusy {
                outOfOfficeRow
            }
            upcoming(rows.agenda)
            section("Notifications") {
                types
                    .disabled(!notifications.isAllowed)
                    .allowsHitTesting(notifications.isAllowed)
            }
            section("Accounts") { accountCards(rows) }
        }
    }

    private var optionalRows: OptionalRows {
        OptionalRows(
            agenda: Agenda(accounts.upcomingEvents, now: clock.now),
            explainsNotificationsOff: notifications.explainsOff, explainsRestriction: gitHub.explainsRestriction,
            isRequestingCode: gitHub.isRequestingCode, signInCode: gitHub.signInCode,
            hasGitHub: gitHub.hasAccount, isBusy: gitHub.isBusy, offersBusy: gitHub.offersBusy)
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

    @ViewBuilder
    private func upcoming(_ agenda: Agenda) -> some View {
        if agenda.isToday || !agenda.allDay.isEmpty {
            section("Today") {
                if !agenda.allDay.isEmpty { allDayChips(agenda.allDay) }
                if agenda.isToday { eventList(agenda) }
            }
        }
        if !agenda.isToday, !agenda.events.isEmpty || !agenda.allDayTomorrow.isEmpty {
            section("Tomorrow") {
                if !agenda.allDayTomorrow.isEmpty { allDayChips(agenda.allDayTomorrow) }
                eventList(agenda)
            }
        }
    }

    private func allDayChips(_ events: [UpcomingEvent]) -> some View {
        GlassEffectContainer(spacing: 0) {
            FlowLayout(spacing: 6) {
                ForEach(events) { event in AllDayChip(event: event, calendarApp: settings.calendarApp) { open(event) } }
            }
        }
    }

    @ViewBuilder
    private func eventList(_ agenda: Agenda) -> some View {
        if !agenda.events.isEmpty { eventCards(agenda.events, now: agenda.now) }
        if !agenda.more.isEmpty { moreEvents(agenda) }
    }

    @ViewBuilder
    private func eventCards(_ events: [UpcomingEvent], now: Date) -> some View {
        let cards = ForEach(events) { event in
            EventCard(event: event, now: now, calendarApp: settings.calendarApp, open: { open(event) }, join: join)
        }
        switch settings.interfaceStyle {
        case .grouped: GroupedRows(dividerInset: 24) { cards }
        case .plain: VStack(spacing: 0) { cards }.padding(.horizontal, -EventCard.padding)
        default: GlassEffectContainer(spacing: 0) { VStack(spacing: 8) { cards } }
        }
    }

    @ViewBuilder
    private func moreEvents(_ agenda: Agenda) -> some View {
        if showsMoreEvents.wrappedValue {
            eventCards(agenda.more, now: agenda.now)
        } else {
            Button { animate { showsMoreEvents.wrappedValue = true } } label: {
                Text("\(agenda.more.count) More")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .frame(height: 24)
            }
            .buttonStyle(HoverButtonStyle(shape: AnyShape(.capsule)))
            .surface(.capsule, isInteractive: true)
            .frame(maxWidth: .infinity)
        }
    }

    private func open(_ event: UpcomingEvent) {
        dismiss()
        event.open(in: settings.calendarApp)
    }

    private func join(_ url: URL) {
        dismiss()
        NSWorkspace.shared.open(url)
    }

    private var busyPill: some View {
        HStack(spacing: 4) {
            busyLabel()
            closeButton("Clear GitHub Status", action: clearBusy)
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .frame(height: 32)
        .surface(.capsule)
    }

    private var outOfOfficeRow: some View {
        HStack(spacing: 8) {
            Text("You're out of office").foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Button(action: setBusy) {
                busyLabel(verb: "Set")
                    .padding(.leading, 12)
                    .padding(.trailing, 6)
                    .frame(height: 32)
            }
            .buttonStyle(HoverButtonStyle(shape: AnyShape(.capsule)))
            .surface(.capsule, isInteractive: true)
            .disabled(!gitHub.canSetBusy)
            .accessibilityLabel("Set GitHub Busy")
        }
    }

    private func busyLabel(verb: String? = nil) -> some View {
        HStack(spacing: 6) {
            Image(nsImage: Self.gitHubIcon).accessibilityLabel("GitHub status")
            if let verb { Text(verb).fontWeight(.medium) }
            HStack(spacing: 4) {
                // The emoji has empty space on both sides, which would make the gaps around it look wider.
                Text("🚪").fixedSize().frame(width: 11).accessibilityHidden(true)
                Text("Busy").fontWeight(.semibold).foregroundStyle(Color.busyOrange)
            }
            .font(.caption)
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(.orange.opacity(0.2), in: .capsule)
        }
    }

    private func closeButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).frame(width: 24, height: 24)
        }
        .buttonStyle(HoverButtonStyle(shape: AnyShape(.circle)))
        .help(label)
        .accessibilityLabel(label)
    }

    private static let gitHubIcon = icon("github", size: 16)
    private static let googleIcon = icon("google", size: 16, isTemplate: false)
    private static let updateIcon = icon("update", size: 14)

    /// An image, because the glass behind the pill blends a shape's color with what is under it.
    private static let updateDot = NSImage(size: NSSize(width: 5, height: 5), flipped: false) { rect in
        NSColor.systemRed.setFill()
        NSBezierPath(ovalIn: rect).fill()
        return true
    }

    private static func icon(_ name: String, size: CGFloat, isTemplate: Bool = true) -> NSImage {
        let icon = Bundle.main.image(forResource: name) ?? NSImage()
        icon.isTemplate = isTemplate
        icon.size = NSSize(width: size, height: size)
        return icon
    }

    private func warnings(_ rows: OptionalRows) -> some View {
        GlassEffectContainer(spacing: 0) {
            VStack(spacing: 8) {
                if rows.explainsNotificationsOff { notificationsOffWarning }
                if rows.explainsRestriction { restrictionWarning }
            }
        }
    }

    private var notificationsOffWarning: some View {
        warning(
            "Notifications are off", color: .mutedRed, tint: .red.opacity(0.15), dismiss: notifications.dismissOff
        ) {
            Button {
                openNotificationSettings()
                notifications.dismissOff()
            } label: {
                Text("Open Settings")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.mutedRed)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(.red.opacity(0.15), in: .capsule)
            }
            .buttonStyle(HoverButtonStyle(shape: AnyShape(.capsule)))
        }
    }

    private var restrictionWarning: some View {
        var link = AttributedString("Clear it on GitHub")
        link.link = gitHub.profileURL
        link.swiftUI.underlineStyle = .single
        let text = AttributedString((GitHubError.statusRestricted.explanation ?? "") + " ") + link + AttributedString(".")
        return warning(
            text, color: .mutedYellow(in: colorScheme), tint: .yellowTint(in: colorScheme),
            dismiss: gitHub.dismissRestriction
        ) {}
            .environment(\.openURL, OpenURLAction { _ in
                gitHub.dismissRestriction()
                return .systemAction
            })
    }

    private func warning(
        _ text: AttributedString, color: Color, tint: Color, dismiss: @escaping () -> Void,
        @ViewBuilder button: () -> some View
    ) -> some View {
        HStack(alignment: .top, spacing: 4) {
            HStack(spacing: 4) {
                Text(text)
                    .font(.callout)
                    .foregroundStyle(color)
                    .tint(color)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 4)
                Spacer(minLength: 0)
                button()
            }
            .frame(minHeight: 24)
            closeButton("Dismiss", action: dismiss)
        }
        .padding(.leading, 12)
        .padding([.trailing, .vertical], 4)
        .surface(.rect(cornerRadius: 16), tint: tint, isCard: true)
    }

    private func signInCard(_ code: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Enter this code on GitHub")
                Spacer(minLength: 0)
                closeButton("Cancel", action: gitHub.cancelConnecting).padding(-6)
            }
            HStack {
                Text(code).font(.title2.monospaced().weight(.semibold)).textSelection(.enabled)
                Spacer(minLength: 0)
                Button { openGitHub(copying: code) } label: {
                    Text("Copy & Open GitHub").fontWeight(.medium).padding(.horizontal, 12).frame(height: 28)
                        .background(.quaternary, in: .capsule)
                }
                .buttonStyle(HoverButtonStyle(shape: AnyShape(.capsule)))
            }
        }
        .padding(6)
    }

    private var hasAccounts: Bool { !accounts.states.isEmpty || gitHub.hasAccount }

    private func accountCards(_ rows: OptionalRows) -> some View {
        let isManaging = isManagingAccounts.wrappedValue
        let hasGoogle = !accounts.states.isEmpty
        return VStack(spacing: 8) {
            card {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(accounts.states, id: \.email) { googleAccount($0) }
                }
                addRow("Add Google Account", action: addAccount)
                    .padding(.top, hasGoogle ? 6 : 0)
                    .unfolded(isManaging || !hasGoogle)
            }
            card {
                if rows.hasGitHub { gitHubAccount }
                addRow("Add GitHub Account", action: connectGitHub)
                    .unfolded(!rows.hasGitHub && rows.signInCode == nil)
                if let code = rows.signInCode, !(isManaging && rows.hasGitHub) { signInCard(code).padding(.top, rows.hasGitHub ? 6 : 0) }
            }
        }
    }

    private func card(@ViewBuilder content: () -> some View) -> some View {
        let style = settings.interfaceStyle
        let shape = RoundedRectangle(cornerRadius: style == .grouped ? groupCornerRadius : 16)
        return VStack(alignment: .leading, spacing: 0, content: content)
            .padding(6)
            .clipShape(shape)
            .surface(shape, isCard: true)
            // Without a card, its text lines up with the rest.
            .padding(.horizontal, style == .plain ? -12 : 0)
            .padding(.vertical, style == .plain ? -6 : 0)
    }

    private func googleAccount(_ account: AccountState) -> some View {
        accountEntry(
            account.email, name: account.email, icon: Self.googleIcon, iconLabel: "Google",
            needsSignIn: accounts.needsSignIn(account.email),
            signIn: addAccount, remove: { remove(account.email) }
        ) {
            ForEach(account.calendars, id: \.id) { calendar in
                CheckRow(
                    name: calendar.name == account.email ? "Main Calendar" : calendar.name, isOn: calendar.isOn,
                    color: calendar.color.flatMap(Color.init(hex:)) ?? .accentColor
                ) { toggle(calendar, in: account) }
            }
            statusLine(accounts.problems[account.email], lastChecked: accounts.lastChecked[account.email])
        }
    }

    private static let gitHubID = "github"

    private var gitHubAccount: some View {
        accountEntry(
            Self.gitHubID, name: gitHub.accountName ?? "GitHub", icon: Self.gitHubIcon, iconLabel: "GitHub",
            needsSignIn: gitHub.needsSignIn, signIn: connectGitHub, remove: disconnectGitHub
        ) {
            CheckRow(name: "Sync Busy Status From Calendar OOO", isOn: gitHub.isSyncOn, toggle: toggleGitHubSync)
            statusLine(gitHub.problem, lastChecked: gitHub.lastChecked)
        }
        .task { if gitHub.accountName == nil { await gitHub.loadAccountName() } }
    }

    private func addRow(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "plus").foregroundStyle(.secondary).frame(width: 18)
                Text(title).fontWeight(.medium)
                Spacer(minLength: 0)
            }
            .padding(6)
        }
        .buttonStyle(HoverButtonStyle())
    }

    private func accountEntry(
        _ id: String, name: String, icon: NSImage, iconLabel: String, needsSignIn: Bool,
        signIn: @escaping () -> Void, remove: @escaping () -> Void, @ViewBuilder content: () -> some View
    ) -> some View {
        let isManaging = isManagingAccounts.wrappedValue
        let isCollapsed = settings.collapsedAccounts.contains(id)
        return VStack(alignment: .leading, spacing: 0) {
            Button { animate { settings.toggleCollapsed(id) } } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isCollapsed || isManaging ? 0 : 90))
                        .opacity(isManaging ? 0 : 1)
                        .frame(width: 18)
                    HStack(spacing: 4) {
                        Image(nsImage: icon).resizable().frame(width: 14, height: 14).accessibilityLabel(iconLabel)
                        // Text looks lower than the icons beside it, and more so without capitals.
                        Text(name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                            .offset(y: name == name.lowercased() ? -1 : -0.5)
                    }
                    Spacer(minLength: 0)
                }
                .padding(6)
                .padding(.trailing, needsSignIn ? 26 : 0)
            }
            .buttonStyle(HoverButtonStyle(highlight: .clear))
            .disabled(isManaging)
            .accessibilityValue(isCollapsed || isManaging ? "Collapsed" : "Expanded")
            .overlay(alignment: .trailing) {
                accountIcon("arrow.clockwise", "Sign In Again", isShown: needsSignIn && !isManaging, action: signIn)
            }
            .overlay(alignment: .leading) {
                accountIcon("minus", "Remove \(name)", isShown: isManaging, action: remove)
            }
            VStack(alignment: .leading, spacing: 0, content: content)
                .unfolded(!isManaging && !isCollapsed)
        }
    }

    private func recheckProgress(_ status: GitHub.RecheckStatus) -> some View {
        let isDone = status == .worked
        return spinnerOrCheckmark(isDone: isDone)
            // Leaves some glass around it, like in the larger pill of the update check.
            .scaleEffect(0.75)
            .frame(width: 20, height: 20)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isDone ? "GitHub Status Checked" : "Checking GitHub Status")
    }

    private func accountIcon(_ symbol: String, _ label: String, isShown: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                // The arrowhead sticks out at the top and pushes the ring below the middle.
                .offset(y: symbol == "arrow.clockwise" ? -1 : 0)
                .foregroundStyle(Color.mutedRed)
                .frame(width: 20, height: 20)
                .background(.red.opacity(0.15), in: .circle)
        }
        .buttonStyle(HoverButtonStyle(shape: AnyShape(.circle)))
        .help(label)
        .padding(.horizontal, 5)
        .scaleEffect(isShown ? 1 : 0.5)
        .opacity(isShown ? 1 : 0)
        .disabled(!isShown)
        .allowsHitTesting(isShown)
        .accessibilityHidden(!isShown)
        .accessibilityLabel(label)
    }

    private func statusLine(_ problem: CheckProblem?, lastChecked: Date?) -> some View {
        let text = statusText(problem, lastChecked: lastChecked)
        return Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .help(text)
            .padding(.leading, 7)
            .padding(.top, 2)
            .padding(.bottom, 5)
    }

    private func statusText(_ problem: CheckProblem?, lastChecked: Date?) -> String {
        if case .explained(let text) = problem { return text }
        guard let lastChecked else { return problem == nil ? "Not checked yet" : "Could not check" }
        let isToday = Calendar.current.isDateInToday(lastChecked)
        let time = lastChecked.formatted(date: isToday ? .omitted : .abbreviated, time: .shortened)
        return problem == nil ? "Last checked \(time)" : "Could not check since \(time)"
    }

    private func animate(_ change: () -> Void) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3), change)
    }

    @ViewBuilder
    private var types: some View {
        let tiles = ForEach(NotificationType.allCases, id: \.self) { type in
            TypeTile(type: type, isOn: settings.enabledTypes.contains(type)) { settings.toggle(type) }
        }
        switch settings.interfaceStyle {
        case .grouped: GroupedRows(dividerInset: 42) { tiles }
        case .plain:
            LazyVGrid(columns: [GridItem(spacing: 0), GridItem()], spacing: 0) { tiles }
                .padding(.horizontal, -TypeTile.padding)
                .padding(.vertical, -4)
        default:
            GlassEffectContainer(spacing: 0) {
                // Round corners make the gap between columns look wider than the one between rows.
                LazyVGrid(columns: [GridItem(spacing: 8), GridItem()], spacing: 9) { tiles }
            }
        }
    }

    private func toggle(_ calendar: SavedCalendar, in account: AccountState) {
        do {
            try accounts.toggleCalendar(calendar.id, email: account.email)
        } catch {
            Log.failure("save a calendar setting", error)
            showAlert("Could not save this setting", "Try again later.")
        }
        Task { await accounts.checkAll() }
    }

    private func remove(_ email: String) {
        animate {
            accounts.remove(email)
            if settings.collapsedAccounts.contains(email) { settings.toggleCollapsed(email) }
            if !hasAccounts { isManagingAccounts.wrappedValue = false }
        }
    }

    private func disconnectGitHub() {
        animate {
            gitHub.disconnect()
            shownRows.wrappedValue = optionalRows
            if settings.collapsedAccounts.contains(Self.gitHubID) { settings.toggleCollapsed(Self.gitHubID) }
            if !hasAccounts { isManagingAccounts.wrappedValue = false }
        }
    }

    private func addAccount() {
        dismiss()
        Task {
            do {
                let isFirstAccount = accounts.states.isEmpty
                try await accounts.signIn()
                if isFirstAccount { settings.openAtLoginByDefault() }
                showAlert("Signed in to Google", "Click the calendar icon in the menu bar to choose your calendars.")
                await accounts.checkAll()
            } catch SignInError.cancelled {
            } catch {
                Log.failure("sign in to Google", error)
                showAlert("Could not sign in", error.explanation ?? Self.connectionAdvice)
            }
        }
    }

    private func toggleGitHubSync() {
        Task.immediate { await gitHub.toggleSync() }
    }

    private func setBusy() {
        attempt("Calendar Notifier could not set your GitHub status") { try await gitHub.setBusy() }
    }

    private func clearBusy() {
        attempt("Calendar Notifier could not clear your GitHub status") { try await gitHub.clear() }
    }

    private func connectGitHub() {
        attempt("Could not connect to GitHub") { try await gitHub.connect() }
    }

    private func recheckGitHub() {
        attempt("Calendar Notifier could not access your GitHub status") { try await gitHub.recheck() }
    }

    private func openGitHub(copying code: String) {
        dismiss()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        NSWorkspace.shared.open(URL(string: "https://github.com/login/device")!)
    }

    private static let connectionAdvice = "Check your internet connection or try again later."

    private func attempt(_ failure: String, _ work: @escaping () async throws -> Void) {
        Task.immediate {
            do { try await work() } catch GitHubError.statusRestricted {
                // A warning at the top shows it.
            } catch {
                Log.failure("do what you clicked for GitHub", error)
                showAlert(failure, error.explanation ?? Self.connectionAdvice)
            }
        }
    }

    private func sendTest() {
        dismiss()
        Task {
            if await !accounts.showTest() {
                showAlert(
                    "No event to test with",
                    "Add an upcoming event that isn't all-day or repeating, then try again in a minute.")
            }
        }
    }

    /// Shows no popups. Each account shows its own problems, and the app checks for an update again within the hour.
    private func refresh() {
        guard sweepStart.wrappedValue == nil else { return }
        Task.immediate {
            await sweepTitle {
                async let updateCheck: Void = updates.check()
                await notifications.refreshPermission()
                await accounts.checkAll()
                // Comes after the calendars, which tell whether you are out of office.
                await gitHub.sync()
                do { try await updateCheck } catch { Log.failure("check for an update", error) }
            }
        }
    }

    /// Ends with a whole sweep, also when the work fails. Everything that changed shows at that moment, in the menu and in
    /// the menu bar.
    private func sweepTitle(during work: () async throws -> Void) async rethrows {
        if sweepStart.wrappedValue == nil {
            accounts.holdResults()
            gitHub.holdResults()
            notifications.holdResults()
            updates.holdResults()
        }
        let start = sweepStart.wrappedValue ?? .now
        sweepStart.wrappedValue = start
        titleTasks.wrappedValue += 1
        defer {
            titleTasks.wrappedValue -= 1
            if titleTasks.wrappedValue == 0 {
                sweepStart.wrappedValue = nil
                clock.refresh()
                accounts.releaseResults()
                gitHub.releaseResults()
                notifications.releaseResults()
                updates.releaseResults()
            }
        }
        do { try await work() } catch {
            await SweepingText.finishSweep(since: start)
            throw error
        }
        await SweepingText.finishSweep(since: start)
    }

    /// The title shows the progress and the result, and the header shows the update if there is one.
    private func checkForUpdate() {
        Task.immediate {
            do {
                try await sweepTitle { try await updates.checkNow() }
                await updates.announceUpToDate()
            } catch {
                showAlert("Could not check for an update", Self.connectionAdvice)
            }
        }
    }

    private func installUpdate() {
        Task.immediate {
            do { try await updates.install() } catch {
                showAlert("Could not update", Self.connectionAdvice)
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
            Log.failure("change opening at login", error)
            showAlert("Could not change this setting", "Try again later.")
        }
    }
}

struct HeaderState: Equatable {
    var announcement: Updates.Announcement?
    var showsUpdatePill = false
    var installStatus: Updates.InstallStatus?
    var warningIcons = WarningIcons()
}

struct WarningIcons: Equatable {
    var hasNotificationsOff = false
    var hasRestriction = false
    var recheckStatus: GitHub.RecheckStatus?
}

private struct OptionalRows: Equatable {
    let agenda: Agenda
    let explainsNotificationsOff: Bool
    let explainsRestriction: Bool
    let isRequestingCode: Bool
    let signInCode: String?
    let hasGitHub: Bool
    let isBusy: Bool
    let offersBusy: Bool
}

private struct CheckRow: View {
    let name: String
    let isOn: Bool
    var color = Color.accentColor
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(color)
                    .frame(width: 18)
                Text(name).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
        }
        .buttonStyle(HoverButtonStyle(highlight: .clear))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct TypeTile: View {
    let type: NotificationType
    let isOn: Bool
    let toggle: () -> Void
    @Environment(\.interfaceStyle) private var style
    @Environment(\.isEnabled) private var isEnabled

    static let padding: CGFloat = 10

    var body: some View {
        if style == .grouped { row } else { tile }
    }

    private var row: some View {
        Button(action: toggle) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(color.gradient, in: .rect(cornerRadius: 6))
                Text(type.label)
                Spacer(minLength: 0)
                // Only shows the state. The whole row is the button.
                Toggle("", isOn: .constant(isOn))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Self.padding)
            .frame(height: 36)
            .saturation(isEnabled ? 1 : 0)
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(HoverButtonStyle(shape: AnyShape(.rect)))
        .accessibilityValue(isOn ? "Enabled" : "Disabled")
        .animation(.smooth(duration: 0.2), value: isOn)
    }

    private var tile: some View {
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
            .padding(Self.padding)
            .saturation(isEnabled ? 1 : 0)
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(HoverButtonStyle(shape: AnyShape(.rect(cornerRadius: 16))))
        .surface(.rect(cornerRadius: 16), isInteractive: true, isCard: true)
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

    private var color: Color {
        switch type {
        case .added: .green
        case .changed: .blue
        case .cancelled: .red
        case .replies: .purple
        }
    }
}

private let groupCornerRadius: CGFloat = 12

/// Rows on one card with lines between them, like in System Settings.
private struct GroupedRows<Rows: View>: View {
    let dividerInset: CGFloat
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: rows) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Divider().padding(.leading, dividerInset).padding(.trailing, 10) }
                    row
                }
            }
        }
        .clipShape(.rect(cornerRadius: groupCornerRadius))
        .surface(.rect(cornerRadius: groupCornerRadius), isCard: true)
    }
}

/// Lucide's check, to match the calendar icon.
private struct Checkmark: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 6 / 11))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * 5 / 16, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        }
    }
}

/// Only the new text moves: it comes forward a little as it fades in, and the old one is gone at once. It never starts
/// invisible, because an empty moment would look like a blink.
private struct ComeForward: Transition {
    static let animation = Animation.easeOut(duration: 0.2)

    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .scaleEffect(phase == .willAppear ? 0.97 : 1)
            .opacity(phase == .willAppear ? 0.3 : phase == .didDisappear ? 0 : 1)
            .animation(phase == .didDisappear ? nil : Self.animation, value: phase)
    }
}

/// Text that fades and comes back from left to right, again and again from the start date on.
/// Each sweep starts and ends with the band just outside the text, so that it shows at once and the color never jumps.
private struct SweepingText: View {
    let text: String
    let start: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let duration = 0.95
    /// As a part of the width of the text. A much narrower band would look like a spot that passes over it.
    private static let bandWidth = 1.3
    /// The curve of a cosine, so that the shade changes all the way across and no edge shows.
    private static let band = Gradient(stops: stride(from: 0, through: 1, by: 0.0625).map { position in
        let fade = (1 - cos(2 * .pi * position)) / 2
        return Gradient.Stop(color: .primary.opacity(1 - 0.65 * fade), location: position)
    })

    /// Lets the band leave the text before it stops.
    static func finishSweep(since start: Date) async {
        let elapsed = max(0, Date.now.timeIntervalSince(start))
        // Waking up late would show the start of another sweep.
        try? await Task.sleep(
            for: .seconds(duration - elapsed.truncatingRemainder(dividingBy: duration)), tolerance: .zero)
    }

    var body: some View {
        TimelineView(.animation(paused: start == nil || reduceMotion)) { timeline in
            let center = bandCenter(at: timeline.date)
            Text(text)
                .foregroundStyle(
                    LinearGradient(
                        gradient: Self.band,
                        startPoint: UnitPoint(x: center - Self.bandWidth / 2, y: 0.5),
                        endPoint: UnitPoint(x: center + Self.bandWidth / 2, y: 0.5)))
        }
        // With Reduce Motion on, the text only fades.
        .animation(.easeInOut(duration: 0.35)) { $0.opacity(start != nil && reduceMotion ? 0.5 : 1) }
    }

    private func bandCenter(at date: Date) -> Double {
        let first = -Self.bandWidth / 2
        guard let start, !reduceMotion else { return first }
        let progress = (max(0, date.timeIntervalSince(start)) / Self.duration).truncatingRemainder(dividingBy: 1)
        return first + (1 - 2 * first) * progress
    }
}

struct HoverButtonStyle: ButtonStyle {
    var shape = AnyShape(.rect(cornerRadius: 10))
    var highlight = Color.primary
    var highlightsOnHover = true
    var hoverOpacity = 0.09

    func makeBody(configuration: Configuration) -> some View {
        HoverLabel(
            configuration: configuration, shape: shape, highlight: highlight, highlightsOnHover: highlightsOnHover,
            hoverOpacity: hoverOpacity)
    }
}

private struct HoverLabel: View {
    let configuration: ButtonStyleConfiguration
    let shape: AnyShape
    let highlight: Color
    let highlightsOnHover: Bool
    let hoverOpacity: Double
    private let isHovered = State(initialValue: false)

    var body: some View {
        let isActive = isHovered.wrappedValue && highlightsOnHover || configuration.isPressed
        configuration.label
            .foregroundStyle(.primary)
            .overlay { shape.fill(highlight.opacity(configuration.isPressed ? hoverOpacity + 0.09 : isActive ? hoverOpacity : 0)) }
            .contentShape(shape)
            .onHover { isHovered.wrappedValue = $0 }
            .onDisappear { isHovered.wrappedValue = false }
            .animation(.smooth(duration: 0.15), value: isActive)
            .animation(.smooth(duration: 0.1), value: configuration.isPressed)
    }
}

private extension View {
    func unfolded(_ isUnfolded: Bool) -> some View {
        fixedSize(horizontal: false, vertical: true)
            .frame(height: isUnfolded ? nil : 0, alignment: .top)
            .clipped()
            .opacity(isUnfolded ? 1 : 0)
            .disabled(!isUnfolded)
            .accessibilityHidden(!isUnfolded)
    }
}

extension Color {
    static let mutedRed = Color.red.mix(with: .primary, by: 0.5)
    /// Mixing yellow like the red would turn it into olive.
    static func mutedYellow(in scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 1, green: 0.87, blue: 0.34) : Color(red: 0.48, green: 0.36, blue: 0)
    }
    /// Stronger than the red in light mode, where it would look beige otherwise.
    static func yellowTint(in scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 1, green: 0.84, blue: 0).opacity(0.15) : Color(red: 1, green: 0.88, blue: 0).opacity(0.28)
    }
    static let busyOrange = Color.orange.mix(with: .primary, by: 0.4)

    init?(hex: String) {
        guard hex.count == 7, let value = Int(hex.dropFirst(), radix: 16) else { return nil }
        self.init(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
}
