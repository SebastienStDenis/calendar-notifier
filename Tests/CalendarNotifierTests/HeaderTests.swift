import AppKit
import SwiftUI
import Testing
@testable import CalendarNotifier

@MainActor
@Suite struct HeaderTests {
    /// With both warning icons, which leave the least room.
    @Test(arguments: [
        HeaderState(),
        HeaderState(announcement: .upToDate(version: "1.1000")),
        HeaderState(announcement: .updated(version: "1.1000")),
        HeaderState(showsUpdatePill: true),
        HeaderState(showsUpdatePill: true, installStatus: .updating),
        HeaderState(showsUpdatePill: true, installStatus: .restarting),
    ])
    func textIsNeverWrappedOrCutOff(state: HeaderState) {
        var state = state
        state.warningIcons = WarningIcons(hasNotificationsOff: true, hasRestriction: true)
        _ = NSApplication.shared
        let notifications = Notifications()
        let settings = Settings()
        let accounts = Accounts(notifications: notifications, settings: settings)
        let panel = Panel(
            accounts: accounts, clock: Clock(), gitHub: GitHub(accounts: accounts), notifications: notifications,
            settings: settings, updates: Updates())

        let full = width(of: panel.header(state).fixedSize(), offered: 1000)
        // The title and both icons alone take more than this, so the header was really measured.
        #expect(full > 150)
        // The highlight of the title sticks out by 8 points, and must not touch what is beside it.
        #expect(full + 10 <= Panel.width - 2 * Panel.margin)
        // Text that can wrap would get narrower.
        #expect(abs(width(of: panel.header(state), offered: 1) - full) < 1)
    }

    private func width(of view: some View, offered: CGFloat) -> CGFloat {
        NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: offered, height: 100)).width
    }
}
