import AppKit
import Testing
@testable import Trove

/// After the panel closes on a copy it says so; a paste that worked says nothing.
@MainActor
struct CopiedNoticeTests {
    @Test func onlyAPasteThatCouldOnlyCopySaysHowToPaste() {
        #expect(CopiedNotice.afterPaste(.noTarget, welcomeShown: false) == .copiedPressToPaste)
        #expect(CopiedNotice.afterPaste(.pasteboardOnly, welcomeShown: false) == .copiedPressToPaste)
        for strategy in [PasteStrategy.accessibilitySelectedText, .accessibilityValueRange, .pasteboardKeystroke] {
            #expect(CopiedNotice.afterPaste(strategy, welcomeShown: false) == nil)
        }
    }

    // The welcome window that comes up for the missing permission already says the clip is copied.
    @Test func theWelcomeWindowSpeaksForItself() {
        #expect(CopiedNotice.afterPaste(.pasteboardOnly, welcomeShown: true) == nil)
    }

    @Test func eachNoticeHasItsOwnWords() {
        #expect(CopiedNotice.copied.message != CopiedNotice.copiedPressToPaste.message)
        #expect(CopiedNotice.copiedPressToPaste.message.contains("⌘V"))
    }
}

/// The notice's window takes the capsule's size and centers it where the panel was. Laid out without
/// showing it.
@MainActor
struct NoticeWindowTests {
    @Test func theWindowIsTheCapsuleCenteredInThePanel() {
        _ = NSApplication.shared
        let notice = NoticeWindow()
        let panel = NSRect(x: 8, y: 20, width: 1700, height: 264)
        let short = notice.place(CopiedNotice.copied.message, centeredIn: panel)
        let long = notice.place(CopiedNotice.copiedPressToPaste.message, centeredIn: panel)

        for frame in [short, long] {
            #expect(frame.height == ControlButtonStyle.height)
            #expect(abs(frame.midX - panel.midX) <= 0.5)
            #expect(abs(frame.midY - panel.midY) <= 0.5)
        }
        #expect(short.width > 2 * ControlButtonStyle.padding)
        #expect(long.width > short.width)
    }
}
