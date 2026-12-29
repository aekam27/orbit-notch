import Foundation

/// A civil day at the display, independent of the user's preferred calendar.
/// Use a single snapshot for both the date and its illustration.
struct LocalDay: Equatable {
    let year: Int
    let month: Int
    let day: Int
    let weekday: Int

    init(_ instant: Date = Date(), zone: TimeZone = .autoupdatingCurrent) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        year = calendar.component(.year, from: instant)
        month = calendar.component(.month, from: instant)
        day = calendar.component(.day, from: instant)
        weekday = calendar.component(.weekday, from: instant)
    }

    var heading: String {
        let weeks = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "\(weeks[weekday - 1]), \(months[month - 1]) \(day)"
    }

    var holiday: Landscape? {
        switch (month, day) {
        case (1, 1): return .newYear
        case (2, 14): return .valentine
        case (10, 31): return .halloween
        case (12, 24...26): return .christmas
        default: break
        }
        // Indian observance dates, not a lunar-calendar approximation. Sources in GUIDE.md.
        let dates: [Int: (holi: Int, diwali: Int)] = [
            2026: (304, 1108), 2027: (322, 1029), 2028: (311, 1017),
            2029: (301, 1105), 2030: (320, 1026),
        ]
        if let festivals = dates[year] {
            if month * 100 + day == festivals.holi { return .holi }
            if month * 100 + day == festivals.diwali { return .diwali }
        }
        return nil
    }
}

enum Landscape: String, CaseIterable {
    case spring = "Spring"
    case summer = "Summer"
    case autumn = "Autumn"
    case winter = "Winter"
    case newYear = "New Year"
    case valentine = "Valentine’s Day"
    case holi = "Holi"
    case diwali = "Diwali"
    case halloween = "Halloween"
    case christmas = "Christmas"
    case classic = "Classic"
}

struct Appearance: Equatable {
    var pinned: Landscape?
    var southern = false
    var holidays = true

    func scene(on day: LocalDay) -> Landscape {
        if let pinned { return pinned }
        if holidays, let holiday = day.holiday { return holiday }
        let seasons: [Landscape] = [.winter, .spring, .summer, .autumn]
        return seasons[(day.month % 12 / 3 + (southern ? 2 : 0)) % 4]
    }

    static func read(_ store: UserDefaults = .standard) -> Appearance {
        Appearance(
            pinned: store.string(forKey: "landscape").flatMap(Landscape.init(rawValue:)),
            southern: store.bool(forKey: "southernSeasons"),
            holidays: store.object(forKey: "holidayScenes") as? Bool ?? true)
    }

    func write(_ store: UserDefaults = .standard) {
        store.set(pinned?.rawValue, forKey: "landscape")
        store.set(southern, forKey: "southernSeasons")
        store.set(holidays, forKey: "holidayScenes")
    }
}

/// Shared by the command-line replay and the release checks. No devices, defaults or clock changes.
enum DayReplay {
    static func run() -> Bool {
        guard let instant = ISO8601DateFormatter().date(from: "2026-12-31T19:00:00Z"),
            let india = TimeZone(identifier: "Asia/Kolkata"),
            let london = TimeZone(identifier: "Europe/London")
        else { return false }
        let automatic = Appearance()
        let here = LocalDay(instant, zone: india)
        let there = LocalDay(instant, zone: london)
        let summer = Appearance(southern: true, holidays: false).scene(on: here)
        let valid =
            here.day == 1 && there.day == 31 && automatic.scene(on: here) == .newYear
            && automatic.scene(on: there) == .winter && summer == .summer
        print("One instant · 2026-12-31 19:00 UTC")
        print("Delhi · \(here.heading) · \(automatic.scene(on: here).rawValue)")
        print("London · \(there.heading) · \(automatic.scene(on: there).rawValue)")
        print("Southern seasons with holidays off · \(summer.rawValue)")
        print(valid ? "PASS" : "FAIL")
        return valid
    }
}
