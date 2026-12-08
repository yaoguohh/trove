import AppKit
import Carbon  // ProcessSerialNumber (Process Manager) for front-window-only activation

enum PasteStrategy: String {
    case accessibilitySelectedText
    case accessibilityValueRange
    /// Accessibility isn't granted: only copied, and the app offers the permission guide.
    case pasteboardOnly
    /// No app to paste into: only copied.
    case noTarget
    case pasteboardKeystroke
}

struct PasteExecutionResult {
    let strategy: PasteStrategy
    let success: Bool
    let detail: String
}

@MainActor
final class PasteExecutor {
    static let shared = PasteExecutor()

    /// Delivers what is already on the pasteboard into `target`. `text` is the clip's full text, or nil
    /// for an image (which can only arrive by ⌘V).
    func paste(text: String?, target snapshot: PasteTargetSnapshot?) async -> PasteExecutionResult {
        let target: PasteTargetSnapshot
        switch PasteDestination.resolve(trusted: AccessibilityPermission.isTrusted, target: snapshot) {
        case .clipboardOnly:
            return PasteExecutionResult(
                strategy: .pasteboardOnly,
                success: false,
                detail: "Accessibility permission is not granted; copied item to pasteboard only."
            )
        case .clipboard:
            return PasteExecutionResult(
                strategy: .noTarget,
                success: false,
                detail: "No app to paste into; copied item to pasteboard only."
            )
        case .app(let app):
            target = app
        }

        guard target.isFresh else {
            // Its focused element may be out of date by now: the app still gets the clip, by ⌘V.
            await bringTargetToFront(target)
            return keystrokeResult(target: "\(target.localizedName) (snapshot older than 90s)")
        }

        let targetIsFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier
        if Self.triesAccessibilityFirst(hasText: text != nil, targetIsFrontmost: targetIsFrontmost),
           let text, let result = await accessibilityInsert(text, into: target) {
            return result
        }

        // Front-window-only, so the app's OTHER windows are not raised; a no-op for window order when the
        // target is already frontmost.
        await bringTargetToFront(target)
        return keystrokeResult(target: target.localizedName)
    }

    /// Whether to try Accessibility insertion before ⌘V. Only when the target is NOT frontmost (Trove
    /// itself became active, e.g. the inspector is open): reaching it by ⌘V would mean activating it,
    /// and activation raises the app's windows; AX insertion doesn't need it frontmost. In the usual
    /// case the panel never took activation (docs/adr/panel.md), the target is still frontmost, and ⌘V — the
    /// app's own paste, with its undo and editor handling — reaches it with no window raised. AX there
    /// would gain nothing and is unreliable: Chromium/Electron text areas report success for
    /// AXSelectedText without writing anything.
    nonisolated static func triesAccessibilityFirst(hasText: Bool, targetIsFrontmost: Bool) -> Bool {
        hasText && !targetIsFrontmost
    }

    /// Synthesize ⌘V into whatever is frontmost now.
    private func keystrokeResult(target: String) -> PasteExecutionResult {
        let sent = sendPasteKeystroke()
        return PasteExecutionResult(
            strategy: .pasteboardKeystroke,
            success: sent,
            detail: sent
                ? "Sent fallback Cmd+V to \(target)."
                : "Failed to synthesize Cmd+V; left content on the pasteboard only."
        )
    }

    /// Insert `full` into the target's focused element via Accessibility, returning a successful result
    /// or nil if there's no focused element / AX couldn't insert (the caller then escalates). It does NOT
    /// activate the app or change window order.
    ///
    /// A write counts only once the field's value has actually changed: the AX success code alone is not
    /// proof (Chromium/Electron return success for AXSelectedText and write nothing). A field whose value
    /// can't be read can't be checked, so it isn't written to at all — the ⌘V fallback then can't paste
    /// on top of a write that did land.
    private func accessibilityInsert(_ full: String, into target: PasteTargetSnapshot) async -> PasteExecutionResult? {
        guard let element = target.resolvedFocusedElement() else {
            debugLog("Trove AX paste skipped for \(target.localizedName): no focused element")
            return nil
        }
        guard let before = stringValue(of: element) else {
            debugLog("Trove AX paste skipped for \(target.localizedName): value is unreadable, a write could not be verified")
            return nil
        }
        // Prefer replacing the current selection (AXSelectedText) over rewriting the entire field value
        // (AXValue), which is heavier and can clobber rich formatting in capable text controls.
        let selectedTextResult = insertViaSelectedText(full, into: element)
        if selectedTextResult == .success, await valueChanged(of: element, from: before) {
            return PasteExecutionResult(
                strategy: .accessibilitySelectedText,
                success: true,
                detail: "Inserted text through AXSelectedText into \(target.localizedName)."
            )
        }

        let valueRangeResult = insertViaValueRange(full, into: element, currentValue: before)
        if valueRangeResult == .success, await valueChanged(of: element, from: before) {
            return PasteExecutionResult(
                strategy: .accessibilityValueRange,
                success: true,
                detail: "Inserted text through AXValue/AXSelectedTextRange into \(target.localizedName)."
            )
        }

        debugLog("Trove AX paste failed for \(target.localizedName): selectedText=\(selectedTextResult.rawValue), valueRange=\(valueRangeResult.rawValue) (success without a value change counts as failed)")
        return nil
    }

    /// Whether the element's value differs from `before`, re-read a few times over ~150 ms for apps that
    /// apply an AX write a moment later. Replacing a selection with identical text reads as unchanged;
    /// the ⌘V fallback then writes the same text again, so the result is the same.
    private func valueChanged(of element: AXUIElement, from before: String) async -> Bool {
        for attempt in 0..<4 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 50_000_000) }
            if let now = stringValue(of: element), now != before { return true }
        }
        return false
    }

    private func stringValue(of element: AXUIElement) -> String? {
        var valueRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &valueRef) == .success else {
            return nil
        }
        return valueRef as? String
    }

    private func bringTargetToFront(_ target: PasteTargetSnapshot) async {
        // NSRunningApplication.activate(options:[]) has a Big-Sur-onward regression: it raises ALL of
        // the app's windows (as if .activateAllWindows were always set) instead of just the main/key
        // window. That is what makes a user's OTHER browser windows jump to the top when Trove must
        // activate to deliver a Cmd+V. Use the Carbon Process Manager's front-window-only activation, which makes
        // the app key for keyboard input but raises ONLY its frontmost window — the documented community
        // workaround for this exact bug. (Setting the app-level kAXFrontmostAttribute has the same
        // raise-everything side effect, so it isn't used.) Falls back to NSRunningApplication if unavailable.
        if !activateFrontWindowOnly(pid: target.processIdentifier) {
            target.application.activate(options: [])
        }

        let deadline = Date().addingTimeInterval(0.60)
        while Date() < deadline {
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier {
                break
            }
            try? await Task.sleep(nanoseconds: 40_000_000)
        }

        if let element = target.resolvedFocusedElement() {
            focus(element)
        }
    }

    private func focus(_ element: AXUIElement) {
        AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    }

    /// Activate `pid`'s app for keyboard input while raising ONLY its frontmost window (not every window
    /// the app owns) — the standard workaround for the `NSRunningApplication.activate` "raises all
    /// windows" regression. The Carbon Process Manager calls it needs (`GetProcessForPID`,
    /// `SetFrontProcessWithOptions`) are marked *unavailable* in Swift (not merely deprecated), so they
    /// are resolved at runtime via `dlsym` — Carbon is linked into the process, so the symbols are
    /// present. Returns false on any failure so the caller can fall back to `NSRunningApplication`.
    private func activateFrontWindowOnly(pid: pid_t) -> Bool {
        typealias GetProcessForPIDFn = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
        typealias SetFrontProcessFn = @convention(c) (UnsafePointer<ProcessSerialNumber>, UInt32) -> OSStatus
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT: search all loaded images
        guard let getSym = dlsym(rtldDefault, "GetProcessForPID"),
              let setSym = dlsym(rtldDefault, "SetFrontProcessWithOptions") else {
            return false
        }
        let getProcessForPID = unsafeBitCast(getSym, to: GetProcessForPIDFn.self)
        let setFrontProcess = unsafeBitCast(setSym, to: SetFrontProcessFn.self)
        var psn = ProcessSerialNumber()
        guard getProcessForPID(pid, &psn) == noErr else { return false }
        // kSetFrontProcessFrontWindowOnly == 1: activate for input, raise only the frontmost window.
        return setFrontProcess(&psn, 1) == noErr
    }

    private func insertViaSelectedText(_ text: String, into element: AXUIElement) -> AXError {
        guard isAttributeSettable(kAXSelectedTextAttribute as CFString, in: element) else {
            return .attributeUnsupported
        }
        focus(element)
        return AXUIElementSetAttributeValue(
            element,
            kAXSelectedTextAttribute as CFString,
            text as CFString
        )
    }

    private func insertViaValueRange(_ text: String, into element: AXUIElement, currentValue: String) -> AXError {
        guard isAttributeSettable(kAXValueAttribute as CFString, in: element) else {
            return .attributeUnsupported
        }

        let selectedRange = selectedTextRange(in: element) ?? CFRange(location: currentValue.utf16.count, length: 0)
        guard let nextValue = Self.replacingText(in: currentValue, selectedRange: selectedRange, with: text) else {
            return .illegalArgument
        }

        focus(element)
        let setValueResult = AXUIElementSetAttributeValue(
            element,
            kAXValueAttribute as CFString,
            nextValue as CFString
        )
        guard setValueResult == .success else { return setValueResult }

        let nextCursorLocation = selectedRange.location + text.utf16.count
        var nextRange = CFRange(location: nextCursorLocation, length: 0)
        if let rangeValue = AXValueCreate(.cfRange, &nextRange) {
            AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, rangeValue)
        }

        return .success
    }

    private func selectedTextRange(in element: AXUIElement) -> CFRange? {
        var rangeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
              let rangeValue = rangeRef,
              CFGetTypeID(rangeValue) == AXValueGetTypeID() else {
            return nil
        }

        var range = CFRange()
        // Safe: the type-id check above guarantees `rangeValue` is an AXValue (CF types can't `as?`).
        guard AXValueGetValue((rangeValue as! AXValue), .cfRange, &range) else {
            return nil
        }
        return range
    }

    private func isAttributeSettable(_ attribute: CFString, in element: AXUIElement) -> Bool {
        var isSettable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, attribute, &isSettable) == .success && isSettable.boolValue
    }

    @discardableResult
    private func sendPasteKeystroke() -> Bool {
        // Aligned with Maccy/Clipy's approach: a .combinedSessionState source, the Flycut/Maccy
        // command+0x8 compatibility flag, posted to the session event tap (the current session's focus).
        //
        // Crucially we do NOT suppress the user's real keyboard around the synthesized ⌘V. The events
        // below carry explicit, clean flags, so held modifiers can't pollute them — whereas the default
        // ~0.25s suppression interval would DROP a real ⌘C the user presses just after pasting from
        // Trove, silently losing their copy. So permit local keyboard events AND zero the interval.
        let source = CGEventSource(stateID: .combinedSessionState)
        source?.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents],
            state: .eventSuppressionStateSuppressionInterval
        )
        source?.localEventsSuppressionInterval = 0
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: KeyCode.v, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: KeyCode.v, keyDown: false) else {
            return false
        }
        let commandFlags = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x0000_0008)
        keyDown.flags = commandFlags
        keyUp.flags = commandFlags
        keyDown.post(tap: .cgSessionEventTap)
        keyUp.post(tap: .cgSessionEventTap)
        return true
    }

    private func debugLog(_ message: @autoclosure () -> String) {
        // Evaluate before interpolating: Logger's own autoclosure may not capture this one.
        let text = message()
        Log.paste.debug("\(text, privacy: .public)")
    }

    nonisolated static func replacingText(in value: String, selectedRange: CFRange, with replacement: String) -> String? {
        guard selectedRange.location >= 0, selectedRange.length >= 0 else { return nil }

        let utf16 = value.utf16
        guard let startUTF16 = utf16.index(
            utf16.startIndex,
            offsetBy: selectedRange.location,
            limitedBy: utf16.endIndex
        ),
              let endUTF16 = utf16.index(
                startUTF16,
                offsetBy: selectedRange.length,
                limitedBy: utf16.endIndex
              ),
              let start = String.Index(startUTF16, within: value),
              let end = String.Index(endUTF16, within: value) else {
            return nil
        }

        var nextValue = value
        nextValue.replaceSubrange(start..<end, with: replacement)
        return nextValue
    }
}
