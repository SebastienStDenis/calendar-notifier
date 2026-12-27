import Testing
@testable import CalendarNotifier

@Suite struct ResultsTests {
    @Test func showsChangesRightAwayUnlessHeld() {
        var results = Results(1)
        results.latest = 2
        #expect(results.shown == 2)
    }

    @Test func holdsChangesUntilReleased() {
        var results = Results(1)
        results.hold()
        results.latest = 2
        #expect(results.shown == 1)
        #expect(results.latest == 2)
        // Holding again must not let the change through.
        results.hold()
        #expect(results.shown == 1)
        results.release()
        #expect(results.shown == 2)
        results.latest = 3
        #expect(results.shown == 3)
    }
}
