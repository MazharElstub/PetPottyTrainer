import Foundation

public extension Calendar {
    static var pet: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }
}

public extension Date {
    func minutesSince(_ olderDate: Date) -> Int {
        max(0, Int(timeIntervalSince(olderDate) / 60))
    }

    func startOfDay(using calendar: Calendar = .pet) -> Date {
        calendar.startOfDay(for: self)
    }
}
