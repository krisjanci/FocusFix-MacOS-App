import SwiftUI

struct StreakExplanationView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("How streaks work").font(.headline)
                rule("Earn a day", symbol: "flame.fill", color: .orange,
                     text: "Work: 60 minutes of declared work. Healthy habits: a completed break of at least one minute. Each goal earns one day per date.")
                rule("Weekends are optional", symbol: "calendar", color: .secondary,
                     text: "Completed goals add days. Missed weekends keep your streak and use no freezes.")
                rule("Freezes protect your progress", symbol: "snowflake", color: .blue,
                     text: "Each streak gets three automatic freezes per month, without rollover. A freeze protects one missed weekday, adds no day, and cannot cover consecutive calendar dates.")
                HStack(spacing: 8) {
                    example("Mon", symbol: "flame.fill", color: .orange, count: "1")
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                    example("Tue", symbol: "snowflake", color: .blue, count: "1")
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                    example("Wed", symbol: "flame.fill", color: .orange, count: "2")
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Example: Monday earns day one. A Tuesday freeze preserves one. Wednesday earns day two.")
                Text("An unprotected missed weekday resets the streak. Today stays open until midnight. Late-synced progress can return a freeze.")
                    .foregroundStyle(.secondary)
                Text("Group streaks follow your synced account progress; guest history stays local.")
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
            .fixedSize(horizontal: false, vertical: true)
            .padding(20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 350, height: 420)
    }

    private func rule(_ title: String, symbol: String, color: Color, text: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(color)
            Text(text).foregroundStyle(.secondary)
        }
    }

    private func example(_ day: String, symbol: String, color: Color, count: String) -> some View {
        VStack(spacing: 6) {
            Text(day).foregroundStyle(.secondary)
            Label(count, systemImage: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(color)
        }
        .frame(maxWidth: .infinity).padding(10)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}
