import CoreGraphics
import Foundation
import IOKit.pwr_mgt

/// v0.96.3 keep-awake / mouse jiggler (Glenn's AutoHotkey pair).
/// Holds a real IOPMAssertion — kIOPMAssertPreventUserIdleDisplaySleep
/// ("PreventUserIdleDisplaySleep", grounded in the iMac SDK's
/// IOKit/pwr_mgt/IOPMLib.h: IOPMAssertionCreateWithName /
/// IOPMAssertionRelease, kIOPMAssertionLevelOn = 255) — so the
/// display does not idle-sleep or lock while it runs. Optional
/// 1px CGEvent mouse jiggle every 30s for apps that watch input
/// instead of power assertions. Auto-stops at the chosen duration;
/// the helper is long-lived, so the assertion lives here.

private var keepAwakeAssertion: IOPMAssertionID = 0
private var keepAwakeEndsAt: Date?
private var keepAwakeJiggle = false
private var keepAwakeTimer: DispatchSourceTimer?
private var jiggleDirection: CGFloat = 1

func keepAwakeStatus() -> [String: Any] {
    if let ends = keepAwakeEndsAt, ends > Date(), keepAwakeAssertion != 0 {
        let mins = max(1, Int(ends.timeIntervalSinceNow / 60))
        return [
            "active": true, "jiggle": keepAwakeJiggle,
            "endsAt": ends.timeIntervalSince1970 * 1000,
            "detail": "Keep-awake ON — this Mac will not display-sleep or lock for about \(mins) more minute(s)\(keepAwakeJiggle ? ", with a 1px mouse jiggle every 30s" : ""). It auto-stops.",
        ]
    }
    return [
        "active": false, "jiggle": false,
        "detail": "Keep-awake is off. While on, it prevents display sleep and screen lock on this Mac.",
    ]
}

func keepAwakeStop() -> [String: Any] {
    keepAwakeTimer?.cancel()
    keepAwakeTimer = nil
    if keepAwakeAssertion != 0 {
        IOPMAssertionRelease(keepAwakeAssertion)
        keepAwakeAssertion = 0
    }
    keepAwakeEndsAt = nil
    keepAwakeJiggle = false
    return keepAwakeStatus()
}

func keepAwakeStart(minutes: Int, jiggle: Bool) throws -> [String: Any] {
    _ = keepAwakeStop()
    var assertion: IOPMAssertionID = 0
    let result = IOPMAssertionCreateWithName(
        "PreventUserIdleDisplaySleep" as CFString,
        IOPMAssertionLevel(kIOPMAssertionLevelOn),
        "GUS keep-awake (operator-requested)" as CFString,
        &assertion
    )
    guard result == kIOReturnSuccess, assertion != 0 else {
        throw HostError.message("macOS refused the keep-awake power assertion (IOReturn \(result)) — nothing is holding the display awake")
    }
    keepAwakeAssertion = assertion
    keepAwakeJiggle = jiggle
    keepAwakeEndsAt = Date().addingTimeInterval(TimeInterval(minutes * 60))
    let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
    // Tick every 30s: jiggle if asked; stop at the deadline.
    timer.schedule(deadline: .now() + 30, repeating: 30)
    timer.setEventHandler {
        if let ends = keepAwakeEndsAt, Date() >= ends {
            _ = keepAwakeStop()
            return
        }
        if keepAwakeJiggle { jiggleMouseOnce() }
    }
    timer.resume()
    keepAwakeTimer = timer
    return keepAwakeStatus()
}

/// One 1px move and back — invisible in use, visible to idle timers.
private func jiggleMouseOnce() {
    guard let current = CGEvent(source: nil)?.location else { return }
    jiggleDirection = -jiggleDirection
    let moved = CGPoint(x: current.x + jiggleDirection, y: current.y)
    let source = CGEventSource(stateID: .hidSystemState)
    CGEvent(mouseEventSource: source, mouseType: .mouseMoved,
            mouseCursorPosition: moved, mouseButton: .left)?.post(tap: .cghidEventTap)
    usleep(50_000)
    CGEvent(mouseEventSource: source, mouseType: .mouseMoved,
            mouseCursorPosition: current, mouseButton: .left)?.post(tap: .cghidEventTap)
}
