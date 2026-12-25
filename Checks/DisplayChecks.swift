import Foundation

@main struct DisplayChecks {
    static func main() {
        var sensor = DisplayChanges()
        precondition(DisplayCue.allCases == [.lidUp, .login])
        for value in [104, 106, 103, 95, 83, 76, 71, 83, 96, 92, 71, 42, 21, 0, 0, 21, 57, 79, 80] {
            precondition(!sensor.opened(Double(value)))
        }
        precondition(sensor.opened(81))
        precondition(!sensor.opened(105) && !sensor.opened(.nan) && !sensor.opened(200))
        var cadence = HingeCadence()
        precondition(cadence.interval(degrees: 105, now: 1) == 0.25)
        precondition(cadence.interval(degrees: 97, now: 1.25) == 0.035)
        precondition(cadence.interval(degrees: 60, now: 1.29) == 0.035)
        precondition(cadence.interval(degrees: 60, now: 2) == 0.125)
        precondition(cadence.interval(degrees: 82, now: 2.125) == 0.035)
        precondition(cadence.interval(degrees: 101, now: 2.30) == 0.035)
        precondition(cadence.interval(degrees: 101, now: 3) == 0.25)
        precondition(cadence.interval(degrees: nil, now: 4) == 2)
        print("Hinge cadence, opening thresholds and missing sensor passed")
        var session = DesktopArrival()
        func next(lid: Bool = true, greet: Bool = true, reduced: Bool = false, available: Bool = true)
            -> DisplayCue?
        {
            session.next(lid: lid, greet: greet, reducedMotion: reduced, available: available)
        }
        func expectOnce(_ cue: DisplayCue) {
            precondition(next() == cue)
            session.didPresent(cue)
            precondition(next() == nil)
        }

        session.launch()
        expectOnce(.login)
        // Sign-in can start behind the lock screen. The user may be interacting
        // with the menu or the display may not yet be ready at first delivery.
        session.launch()
        session.lock()
        precondition(session.blocked && next() == nil)
        session.unlock()
        precondition(next(available: false) == nil)
        precondition(next() == .login)
        // Failed presentation leaves the same cue available on the next event.
        expectOnce(.login)
        session.lock()
        session.lock()
        session.unlock()
        session.unlock()
        expectOnce(.login)
        session.unlock()
        session.wake()
        precondition(next() == nil)

        for wakeFirst in [true, false] {
            session.sleep()
            session.lock()
            if wakeFirst { session.wake() } else { session.unlock() }
            precondition(session.blocked && next() == nil)
            if wakeFirst { session.unlock() } else { session.wake() }
            session.wake()
            expectOnce(.lidUp)
            session.unlock()
            precondition(next() == nil)
        }

        session.lock()
        session.unlock()
        session.sleep()
        session.wake()
        precondition(next(lid: false) == nil && next() == nil)
        session.launch()
        precondition(next(greet: false) == nil && next() == nil)
        session.lock()
        session.unlock()
        precondition(next(reduced: true) == nil && next() == nil)
        print(
            "Sign-in, awake unlock, deferred display, duplicate notifications, both wake orders and disabled effects passed"
        )
    }
}
