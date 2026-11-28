import SwiftUI

struct TaskCalendarView: View {
    @ObservedObject var store: ProjectStore
    @Binding var selectedDay: Date?
    let close: () -> Void
    let showTasks: () -> Void
    @State private var month = Date()
    private var calendar: Calendar { TaskDeadline.calendar }
    private var days: [Date?] { TaskSchedule.monthDays(containing: month) }
    private var entries: [ScheduledProjectTask] { TaskSchedule.entries(in: store.projects) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button(action: close) { Image(systemName: "arrow.left").frame(width: 28, height: 22) }
                    .buttonPressFeedback().accessibilityLabel("Back to timer")
                Text("Calendar").font(.system(size: 23, weight: .semibold, design: .rounded))
                Spacer()
                Button("Today") {
                    month = Date(); selectedDay = calendar.startOfDay(for: Date()); showTasks()
                }.buttonPressFeedback()
            }
            HStack {
                Button { moveMonth(-1) } label: { Image(systemName: "chevron.left") }
                    .buttonPressFeedback().accessibilityLabel("Previous month")
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year())).font(.headline)
                Spacer()
                Button { moveMonth(1) } label: { Image(systemName: "chevron.right") }
                    .buttonPressFeedback().accessibilityLabel("Next month")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                ForEach(0..<7, id: \.self) { offset in
                    let index = (calendar.firstWeekday - 1 + offset) % 7
                    Text(calendar.veryShortStandaloneWeekdaySymbols[index])
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(calendar.standaloneWeekdaySymbols[index])
                }
                ForEach(days.indices, id: \.self) { index in
                    if let day = days[index] { dayCell(day) }
                    else { Color.clear.frame(height: 43).accessibilityHidden(true) }
                }
            }
            Text("Select a day to see its tasks.").font(.caption).foregroundStyle(.secondary)
            if let notice = store.notice {
                Text(notice).font(.caption).foregroundStyle(.red)
                Button("Reload projects") { store.reload() }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func dayCell(_ day: Date) -> some View {
        let due = entries.filter { $0.task.deadline.map { calendar.isDate($0.dayDate, inSameDayAs: day) } == true }
        let selected = selectedDay.map { calendar.isDate($0, inSameDayAs: day) } ?? false
        let today = calendar.isDateInToday(day)
        return Button {
            selectedDay = day; showTasks()
        } label: {
            VStack(spacing: 2) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.system(size: 14, weight: due.isEmpty ? .regular : .bold))
                if !due.isEmpty {
                    Text("\(due.count)").font(.system(size: 9)).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity).frame(height: 43)
            .background {
                if !due.isEmpty { TagTintBackground(colors: due.map { $0.project.color }, opacity: 0.26) }
                else { Color.primary.opacity(0.035) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .stroke(selected ? Color.accentColor : today ? Color.primary.opacity(0.5) : .clear,
                            lineWidth: selected ? 2 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).buttonPressFeedback()
        .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
        .accessibilityValue("\(due.count) incomplete tasks" + (today ? ", today" : "") + (selected ? ", selected" : ""))
        .help(due.isEmpty ? "No tasks due" : due.map { $0.task.title + " · " + $0.project.name }.joined(separator: "\n"))
    }

    private func moveMonth(_ offset: Int) {
        let start = calendar.date(from: calendar.dateComponents([.year, .month], from: month))!
        if let next = calendar.date(byAdding: .month, value: offset, to: start) { month = next }
    }
}

struct TaskToDoPanel: View {
    @ObservedObject var store: ProjectStore
    @ObservedObject var tracker: ActivityTracker
    @Binding var selectedDay: Date?
    let close: () -> Void
    let onStart: () -> Void
    @State private var detail: ScheduledProjectTask?
    @State private var error: String?
    private var entries: [ScheduledProjectTask] { TaskSchedule.entries(in: store.projects, on: selectedDay) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("To-Do List").font(.title3.weight(.semibold))
                Spacer()
                Button(action: close) { Image(systemName: "xmark") }.buttonStyle(.plain)
                    .accessibilityLabel("Close To-Do List")
            }
            if let selectedDay {
                HStack {
                    Text(selectedDay.formatted(date: .abbreviated, time: .omitted)).font(.caption)
                    Spacer()
                    Button("All tasks") { self.selectedDay = nil }.font(.caption)
                }
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            if tracker.needsPermission {
                Button("Enable Input Monitoring") { tracker.requestPermission() }
            }
            if let notice = store.notice {
                Text(notice).font(.caption).foregroundStyle(.red)
                Button("Reload projects") { store.reload() }
            }
            let values = entries
            if values.isEmpty {
                Text(selectedDay == nil ? "No tasks to complete." : "No tasks due on this day.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(values.indices, id: \.self) { index in
                            let entry = values[index]
                            let day = entry.task.deadline?.dayDate
                            if index == 0 || values[index - 1].task.deadline?.dayDate != day {
                                Text(day.map { $0.formatted(date: .complete, time: .omitted) } ?? "No due date")
                                    .font(.callout.bold()).padding(.top, index == 0 ? 0 : 10)
                            }
                            taskRow(entry)
                            Divider()
                        }
                    }.padding(.trailing, 4)
                }
            }
        }
        .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sheet(item: $detail) { entry in
            ProjectTaskDetails(store: store, tracker: tracker, projectID: entry.project.id,
                               task: entry.task, onStart: onStart)
        }
    }

    private func taskRow(_ entry: ScheduledProjectTask) -> some View {
        let active = tracker.isWorking && tracker.workAssignment.projectID == entry.project.id && tracker.workAssignment.taskID == entry.task.id
        return HStack(spacing: 8) {
            Button {
                do { try store.completeTask(entry.task.id, project: entry.project.id) }
                catch { self.error = error.localizedDescription }
            } label: { Image(systemName: "circle").font(.system(size: 18)).foregroundStyle(.secondary) }
                .buttonStyle(.plain).accessibilityLabel("Complete \(entry.task.title)")
            Button { detail = entry } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(entry.task.title).font(.callout).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(entry.task.deadline?.label ?? "No due date")
                            .font(.caption2).foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                            .frame(width: 100, alignment: .trailing)
                    }
                    HStack(spacing: 4) {
                        Circle().fill(Color(tagHex: entry.project.color)).frame(width: 6, height: 6)
                        Text(entry.project.name).lineLimit(1)
                    }.font(.caption2).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Details for \(entry.task.title)")
            Button { start(entry) } label: {
                Image(systemName: active ? "waveform" : "play.fill")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 30, height: 26)
                    .background(Color(tagHex: entry.project.color), in: RoundedRectangle(cornerRadius: 7))
            }.buttonStyle(.plain).disabled(active)
                .accessibilityLabel(active ? "Currently working on \(entry.task.title)" : "Work on \(entry.task.title)")
        }
    }

    private func start(_ entry: ScheduledProjectTask) {
        do {
            try tracker.workOn(project: entry.project, task: entry.task)
            if tracker.isWorking, tracker.workAssignment.projectID == entry.project.id,
               tracker.workAssignment.taskID == entry.task.id { onStart() }
            else { error = tracker.message.isEmpty ? "Work could not start. Check recording permissions and try again." : tracker.message }
        } catch { self.error = error.localizedDescription }
    }
}
