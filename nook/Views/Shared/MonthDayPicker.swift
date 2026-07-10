import SwiftUI

/// Side-by-side month + day wheels for dates whose year is meaningless
/// (birthdays). Locale-aware month names; the day wheel offers exactly the
/// days the selected month can hold, and the selection is clamped when the
/// month shrinks (Jan 31 → Feb becomes Feb 29).
struct MonthDayPicker: View {
    @Binding var month: Int
    @Binding var day: Int

    /// Storage year for month/day-only dates. A leap year, so February 29
    /// is representable; consumers (the rhythm engine, display formatting)
    /// only ever read the month and day back out.
    static let referenceYear = 2000

    static func date(month: Int, day: Int, calendar: Calendar = .current) -> Date? {
        calendar.date(from: DateComponents(year: referenceYear, month: month, day: day))
    }

    private var daysInMonth: Int {
        let calendar = Calendar.current
        guard
            let monthStart = Self.date(month: month, day: 1, calendar: calendar),
            let range = calendar.range(of: .day, in: .month, for: monthStart)
        else { return 31 }
        return range.count
    }

    var body: some View {
        HStack(spacing: 0) {
            Picker("Month", selection: $month) {
                ForEach(1...12, id: \.self) { month in
                    Text(Calendar.current.monthSymbols[month - 1]).tag(month)
                }
            }
            .pickerStyle(.wheel)
            .frame(maxWidth: .infinity)
            .clipped()

            Picker("Day", selection: $day) {
                ForEach(1...daysInMonth, id: \.self) { day in
                    Text("\(day)").tag(day)
                }
            }
            .pickerStyle(.wheel)
            .frame(maxWidth: .infinity)
            .clipped()
        }
        .onChange(of: month) {
            day = min(day, daysInMonth)
        }
    }
}

#Preview {
    MonthDayPicker(month: .constant(2), day: .constant(29))
}
