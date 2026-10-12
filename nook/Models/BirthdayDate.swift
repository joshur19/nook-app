import Foundation

/// Date math for birthdays: month and day are stored year-less (against
/// `referenceYear`), and the optional birth year is a plain Gregorian number
/// kept beside them (`Connection.birthYear`). Nonisolated: the model calls it.
nonisolated enum BirthdayDate {
    /// Storage year for month/day-only dates. A leap year, so February 29
    /// is representable; consumers (the rhythm engine, display formatting)
    /// only ever read the month and day back out.
    static let referenceYear = 2000

    /// The earliest birth year the pickers offer and imports accept.
    static let earliestYear = 1900

    /// The year-less storage date for `month`/`day`.
    static func storageDate(month: Int, day: Int, calendar: Calendar = .current) -> Date? {
        calendar.date(from: DateComponents(year: referenceYear, month: month, day: day))
    }

    /// The full birth date, or `nil` when that day doesn't exist in `year`
    /// (Feb 29 in a common year) — never silently rolled to another day.
    static func fullDate(month: Int, day: Int, year: Int, calendar: Calendar = .current) -> Date? {
        let gregorian = gregorian(like: calendar)
        let components = DateComponents(year: year, month: month, day: day)
        guard components.isValidDate(in: gregorian) else { return nil }
        return gregorian.date(from: components)
    }

    /// The full birth date for a stored birthday plus its year. Month and
    /// day are read with `calendar`, like everywhere else birthdays are read.
    static func fullDate(birthday: Date, year: Int, calendar: Calendar = .current) -> Date? {
        let monthDay = calendar.dateComponents([.month, .day], from: birthday)
        guard let month = monthDay.month, let day = monthDay.day else { return nil }
        return fullDate(month: month, day: day, year: year, calendar: calendar)
    }

    /// Completed years at `date`; `nil` before the person was born. A Feb 29
    /// birthday counts from Mar 1 in common years.
    static func age(birthday: Date, year: Int, at date: Date, calendar: Calendar = .current) -> Int? {
        guard let birthDate = fullDate(birthday: birthday, year: year, calendar: calendar),
              let years = gregorian(like: calendar).dateComponents([.year], from: birthDate, to: date).year,
              years >= 0
        else { return nil }
        return years
    }

    /// How many days `month` has: in `year` when known, else in the leap
    /// reference year (so Feb 29 stays pickable until a common year is chosen).
    static func daysInMonth(_ month: Int, year: Int?, calendar: Calendar = .current) -> Int {
        let resolved = year.map { (gregorian(like: calendar), $0) } ?? (calendar, referenceYear)
        guard
            let monthStart = resolved.0.date(from: DateComponents(year: resolved.1, month: month, day: 1)),
            let range = resolved.0.range(of: .day, in: .month, for: monthStart)
        else { return 31 }
        return range.count
    }

    /// Birth years on offer, oldest first, ending with the current year.
    static func selectableYears(now: Date = .now, calendar: Calendar = .current) -> ClosedRange<Int> {
        earliestYear...gregorian(like: calendar).component(.year, from: now)
    }

    /// Birth years are Gregorian whatever the device calendar, so a stored
    /// number always means the same year (a Japanese-calendar device would
    /// otherwise read 1990 as an era year).
    static func gregorian(like calendar: Calendar) -> Calendar {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        gregorian.locale = calendar.locale
        return gregorian
    }
}
