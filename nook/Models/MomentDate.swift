import Foundation

/// A moment's day, spelled out: "Sunday, August 9th 2026".
nonisolated enum MomentDate {

    /// Ordinals are an English habit, so English gets them, in the region's
    /// order ("Sunday, 9th August 2026" in the UK). Every other language, and
    /// any calendar but the Gregorian, uses the system's full date.
    static func full(_ date: Date, locale: Locale = .current, calendar: Calendar = .current) -> String {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        guard locale.language.languageCode == .english,
              calendar.identifier == .gregorian,
              let day = ordinal(calendar.component(.day, from: date), locale: locale)
        else {
            return date.formatted(style.weekday(.wide).day().month(.wide).year())
        }

        let weekday = date.formatted(style.weekday(.wide))
        let month = date.formatted(style.month(.wide))
        let year = date.formatted(style.year())
        let dayAndMonth = putsMonthFirst(locale) ? "\(month) \(day)" : "\(day) \(month)"
        return "\(weekday), \(dayAndMonth) \(year)"
    }

    private static func ordinal(_ day: Int, locale: Locale) -> String? {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .ordinal
        return formatter.string(from: day as NSNumber)
    }

    private static func putsMonthFirst(_ locale: Locale) -> Bool {
        guard let pattern = DateFormatter.dateFormat(fromTemplate: "MMMMd", options: 0, locale: locale),
              let month = pattern.firstIndex(of: "M"),
              let day = pattern.firstIndex(of: "d")
        else { return true }
        return month < day
    }
}
