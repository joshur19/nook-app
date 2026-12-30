import SwiftUI

/// Month + day wheels with an optional third year wheel, for birthdays.
/// The year defaults to "—" (no year), so people who don't care about it
/// never take an extra step. Locale-aware month names; the day wheel offers
/// exactly the days the selected month can hold — Feb 29 only while no year
/// or a leap year is picked — and the selection is clamped when the month
/// or year shrinks it (Jan 31 → Feb becomes Feb 29; 2000 → 1999 makes it 28).
struct MonthDayPicker: View {
    @Binding var month: Int
    @Binding var day: Int
    @Binding var year: Int?

    private let monthNames = BirthdayDate.gregorian(like: .current).monthSymbols

    private var daysInMonth: Int {
        BirthdayDate.daysInMonth(month, year: year)
    }

    var body: some View {
        HStack(spacing: 0) {
            Picker("Month", selection: $month) {
                ForEach(1...12, id: \.self) { month in
                    Text(monthNames[month - 1]).tag(month)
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
            .frame(width: 64)
            .clipped()

            // Oldest first, "—" right after the current year: the wheel
            // rests on "no year", and the most recent years are nearest.
            Picker("Year", selection: $year) {
                ForEach(BirthdayDate.selectableYears(), id: \.self) { year in
                    // String(_:) — the number style would print "1,990".
                    Text(String(year)).tag(Int?.some(year))
                }
                Text("—").tag(Int?.none)
            }
            .pickerStyle(.wheel)
            .frame(width: 88)
            .clipped()
        }
        .onChange(of: month) {
            day = min(day, daysInMonth)
        }
        .onChange(of: year) {
            day = min(day, daysInMonth)
        }
    }
}

#Preview {
    MonthDayPicker(month: .constant(2), day: .constant(29), year: .constant(nil))
}
