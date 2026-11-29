import SwiftUI

// Reuse the native, snapping wheels from the sleep picker for civil task deadlines.
struct TaskDeadlinePicker: View {
    @Binding var deadline: TaskDeadline
    private var calendar: Calendar { TaskDeadline.calendar }
    private var years: [Int] { Array(min(1900, deadline.year)...max(2200, deadline.year)) }
    private var dayCount: Int {
        calendar.range(of: .day, in: .month,
                       for: calendar.date(from: DateComponents(year: deadline.year, month: deadline.month, day: 1))!)!.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Date").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 4) {
                TimeWheel(label: "Due month", values: calendar.shortMonthSymbols, selection: Binding(
                    get: { deadline.month - 1 }, set: { setDate(month: $0 + 1) }))
                TimeWheel(label: "Due day", values: (1...dayCount).map(String.init), selection: Binding(
                    get: { deadline.day - 1 }, set: { setDate(day: $0 + 1) }))
                TimeWheel(label: "Due year", values: years.map(String.init), selection: Binding(
                    get: { deadline.year - years[0] }, set: { setDate(year: years[$0]) }))
            }.background(selectionBand)
            if let hour = deadline.hour {
                Text("Time").font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 4) {
                    TimeWheel(label: "Due hour", values: (1...12).map(String.init), selection: Binding(
                        get: { ((deadline.hour ?? 0) + 11) % 12 },
                        set: { setTime(hour: ($0 + 1) % 12 + ((deadline.hour ?? 0) >= 12 ? 12 : 0)) }))
                    Text(":").font(.title2).accessibilityHidden(true)
                    TimeWheel(label: "Due minute", values: (0..<60).map { String(format: "%02d", $0) }, selection: Binding(
                        get: { deadline.minute ?? 0 }, set: { setTime(minute: $0) }))
                    TimeWheel(label: "Due AM or PM", values: [calendar.amSymbol, calendar.pmSymbol], selection: Binding(
                        get: { (deadline.hour ?? hour) >= 12 ? 1 : 0 },
                        set: { setTime(hour: (deadline.hour ?? hour) % 12 + $0 * 12) }))
                }.background(selectionBand)
            }
        }
    }

    private var selectionBand: some View {
        RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.10)).frame(height: 32)
    }

    private func setDate(year: Int? = nil, month: Int? = nil, day: Int? = nil) {
        var value = deadline
        value.setCalendarDate(year: year, month: month, day: day)
        deadline = value
    }
    private func setTime(hour: Int? = nil, minute: Int? = nil) {
        var value = deadline
        value.hour = hour ?? value.hour; value.minute = minute ?? value.minute
        deadline = value
    }
}
