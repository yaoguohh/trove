import Testing
@testable import Trove

/// How Sparkle's reports of an update session move the status menu's update reminder (docs/adr/distribution.md). The
/// reports are replayed in the order Sparkle's standard user driver sends them; no network, no Sparkle.
struct UpdateReminderTests {
    @Test func startsWithNothingToOffer() {
        #expect(UpdateReminder().version == nil)
    }

    @Test func aScheduledCheckLeavesTheUpdateToTheMenu() {
        var reminder = UpdateReminder()
        reminder.willShow(version: "1.3.1", bySparkle: false)
        #expect(reminder.version == "1.3.1")
    }

    @Test func aCheckTheUserAskedForIsShownBySparkleAlone() {
        var reminder = UpdateReminder()
        reminder.willShow(version: "1.3.1", bySparkle: true)
        #expect(reminder.version == nil)
    }

    @Test func seeingTheUpdateClearsIt() {
        // The pill (or the footer's check) brought Sparkle's window to the front.
        var reminder = UpdateReminder()
        reminder.willShow(version: "1.3.1", bySparkle: false)
        reminder.userAttended()
        #expect(reminder.version == nil)
        // Answering the window ends the session too.
        reminder.sessionFinished()
        #expect(reminder.version == nil)
    }

    @Test func theSessionEndingClearsIt() {
        // Without the user ever looking: the session failed, say.
        var reminder = UpdateReminder()
        reminder.willShow(version: "1.3.1", bySparkle: false)
        reminder.sessionFinished()
        #expect(reminder.version == nil)
    }

    @Test func aLaterScheduledCheckOffersItAgain() {
        // "Remind me later" ends the session; Sparkle's next scheduled check finds the update again.
        var reminder = UpdateReminder()
        reminder.willShow(version: "1.3.1", bySparkle: false)
        reminder.userAttended()
        reminder.sessionFinished()
        reminder.willShow(version: "1.3.2", bySparkle: false)
        #expect(reminder.version == "1.3.2")
    }
}
