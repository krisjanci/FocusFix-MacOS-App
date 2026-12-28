import Foundation

@main @MainActor struct ProjectsTests {
    static func fails(_ action: () throws -> Void) {
        do { try action(); preconditionFailure("Expected failure") } catch { }
    }
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("projects-tests-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("projects.json")
        try deadlineTests(root: root)
        let store = ProjectStore(file: file)
        precondition(store.projects.count == 1)
        let random = store.projects[0]
        precondition(random.name == "Random Tasks" && random.isRandomTasks)
        fails { try store.deleteProject(random.id) }
        fails { try store.editProject(random.id, name: "Renamed", color: "#168B80") }
        try store.editProject(random.id, name: "Random Tasks", color: "#7963CF")
        precondition(ProjectStore(file: file).projects == store.projects)

        let id = try store.addProject("  FocusFix  ", color: "#168b80")
        func project() -> WorkProject { store.projects.first { $0.id == id }! }
        let creationStart = Date()
        try store.addTask("First", project: id)
        let createdAt = project().tasks[0].createdAt!
        precondition(createdAt >= creationStart && createdAt <= Date())
        precondition(ProjectStore(file: file).projects.first { $0.id == id }!.tasks[0].createdAt == createdAt)
        let legacyTask = try JSONDecoder().decode(ProjectTask.self, from: Data("{\"id\":\"\(UUID())\",\"title\":\"Legacy task\"}".utf8))
        precondition(legacyTask.createdAt == nil, "Older tasks must not receive an invented creation date")
        try store.addTask("Second", project: id)
        try store.addTask("Third", project: id)
        let finishedAt = Date(timeIntervalSince1970: 123456)
        let pending = CompletedTaskWork(projectID: id, projectName: "Frozen project", taskTitle: "Frozen task", finishedAt: finishedAt)
        let timedTask = store.projects.first { $0.id == id }!.tasks[0].id
        try store.completeTask(timedTask, project: id, at: finishedAt, work: pending)
        let pendingReload = ProjectStore(file: file)
        precondition(pendingReload.projects.first { $0.id == id }!.tasks[0].completedWork == pending)
        var complete = pending; complete.seconds = 127.5
        try store.saveCompletedWork(complete, task: timedTask)
        let savedTime = ProjectStore(file: file).projects.first { $0.id == id }!.tasks[0].completedWork
        precondition(savedTime == complete && savedTime?.projectName == "Frozen project" && savedTime?.taskTitle == "Frozen task")
        try store.completeTask(timedTask, project: id, at: nil)
        try store.saveCompletedWork(complete, task: timedTask)
        precondition(store.projects.first { $0.id == id }!.tasks[0].completedWork == nil, "A stale total must not complete a reopened task")
        precondition(project().tasks[0].createdAt == createdAt && project().tasks[0].completedAt == nil)
        // Details survive relaunch and are independent of title/completion state.
        precondition(project().tasks[0].estimate == 1 && project().tasks[0].description == nil)
        try store.updateTaskDetails(timedTask, project: id, description: "First line\nSecond line", estimate: 2.5)
        let detailed = ProjectStore(file: file).projects.first { $0.id == id }!.tasks[0]
        precondition(detailed.description == "First line\nSecond line" && detailed.estimate == 2.5)
        let detailsBefore = store.projects
        for invalid in [0, 0.4, 1.2, 3.5, Double.nan, Double.infinity] {
            fails { try store.updateTaskDetails(timedTask, project: id, description: "Invalid", estimate: invalid) }
            precondition(store.projects == detailsBefore)
        }
        for estimate in stride(from: 0.5, through: 3.0, by: 0.5) {
            try store.updateTaskDetails(timedTask, project: id, description: "", estimate: estimate)
            precondition(project().tasks[0].estimate == estimate && project().tasks[0].description == nil)
        }
        fails { try store.updateTaskDetails(UUID(), project: id, description: "Missing", estimate: 1) }
        let original = project().tasks.map(\.id)
        try store.completeTask(original[1], project: id, at: Date(timeIntervalSince1970: 20))
        precondition(project().tasks.map(\.id) == original)
        precondition(project().tasks[1].completedAt != nil)
        try store.completeTask(original[1], project: id, at: nil)
        try store.completeTask(original[1], project: id)
        try store.completeTask(original[1], project: id, at: nil)
        precondition(project().tasks.map(\.id) == original)
        try store.moveTask(original[2], before: original[0], project: id)
        precondition(project().tasks.map(\.id) == [original[2], original[0], original[1]])
        try store.moveTask(original[2], after: original[1], project: id)
        precondition(project().tasks.map(\.id) == original)
        try store.renameTask(original[0], project: id, title: "Updated")
        try store.editProject(id, name: "Project", color: "#7963CF")
        precondition(ProjectStore(file: file).projects == store.projects)
        for invalid in ["", "  ", "a\nb", String(repeating: "x", count: 201)] {
            fails { try store.addTask(invalid, project: id) }
        }
        fails { _ = try store.addProject(String(repeating: "x", count: 41), color: "#168B80") }
        fails { try store.editProject(id, name: "Valid", color: "broken") }
        let before = store.projects
        fails { try store.renameTask(UUID(), project: id, title: "Missing") }
        precondition(before == store.projects)

        let second = try store.addProject("Second project", color: "#168B80")
        try store.recordWork(on: id, at: Date(timeIntervalSince1970: 10))
        precondition(store.projects.map(\.id) == [random.id, id, second])
        try store.recordWork(on: second, at: Date(timeIntervalSince1970: 20))
        precondition(store.projects.map(\.id) == [random.id, second, id])
        // Reads, task edits, project edits, and completion do not promote a project.
        _ = project()
        try store.renameTask(original[0], project: id, title: "Still second")
        try store.editProject(id, name: "Still second", color: "#168B80")
        try store.completeTask(original[0], project: id)
        precondition(store.projects.map(\.id) == [random.id, second, id])
        precondition(project().lastWorkedAt == Date(timeIntervalSince1970: 10))
        try store.moveProject(random.id, relativeTo: second)
        precondition(store.projects.map(\.id) == [random.id, second, id])
        try store.moveProject(random.id, relativeTo: id, after: true)
        precondition(store.projects.map(\.id) == [random.id, second, id])
        precondition(ProjectStore(file: file).projects == store.projects)
        // Manual ordering persists on reload; the next work action promotes its project again.
        try store.moveProject(id, relativeTo: random.id, after: true)
        precondition(ProjectStore(file: file).projects.map(\.id) == [random.id, id, second])
        try store.recordWork(on: second, at: Date(timeIntervalSince1970: 30))
        precondition(store.projects.map(\.id) == [random.id, second, id])
        try store.moveProject(id, relativeTo: random.id)
        precondition(store.projects.map(\.id) == [random.id, second, id])

        fails { try store.setProjectArchived(random.id, archived: true) }
        let archivedTask = try store.addTask("Keep this task", project: second)
        try store.setProjectArchived(second, archived: true)
        precondition(store.activeProjects.map(\.id) == [random.id, id])
        precondition(store.archivedProjects.map(\.id) == [second])
        precondition(!TaskSchedule.entries(in: store.projects).contains { $0.task.id == archivedTask })
        fails { try store.recordWork(on: second) }
        let reopened = ProjectStore(file: file)
        precondition(reopened.archivedProjects == store.archivedProjects)
        precondition(reopened.archivedProjects.first?.tasks.first?.id == archivedTask)
        try store.setProjectArchived(second, archived: false)
        precondition(store.archivedProjects.isEmpty)
        precondition(store.activeProjects.map(\.id) == [random.id, second, id])
        precondition(TaskSchedule.entries(in: store.projects).contains { $0.task.id == archivedTask })
        let completedProject = try store.addProject("Completed order", color: "#168B80")
        for title in ["A", "B", "C"] { try store.addTask(title, project: completedProject) }
        let completedIDs = store.projects.first { $0.id == completedProject }!.tasks.map(\.id)
        try store.completeTask(completedIDs[0], project: completedProject, at: Date(timeIntervalSince1970: 1))
        try store.completeTask(completedIDs[1], project: completedProject, at: Date(timeIntervalSince1970: 2))
        try store.moveTask(completedIDs[1], before: completedIDs[0], project: completedProject)
        precondition(store.projects.first { $0.id == completedProject }!.completedTasks.map(\.id) == [completedIDs[1], completedIDs[0]])
        try store.completeTask(completedIDs[2], project: completedProject, at: Date(timeIntervalSince1970: 3))
        precondition(ProjectStore(file: file).projects.first { $0.id == completedProject }!.completedTasks.map(\.id) == [completedIDs[1], completedIDs[0], completedIDs[2]])
        try store.moveTask(completedIDs[1], after: completedIDs[2], project: completedProject)
        precondition(store.projects.first { $0.id == completedProject }!.completedTasks.map(\.id) == [completedIDs[0], completedIDs[2], completedIDs[1]])
        try store.completeTask(completedIDs[1], project: completedProject, at: nil)
        precondition(store.projects.first { $0.id == completedProject }!.tasks.last!.id == completedIDs[1])
        precondition(store.projects.first { $0.id == completedProject }!.completedTasks.map(\.id) == [completedIDs[0], completedIDs[2]])
        try store.deleteProject(completedProject)
        try store.deleteTask(original[1], project: id)
        precondition(project().tasks.count == 2)
        try store.deleteProject(id)
        try store.deleteProject(second)
        precondition(ProjectStore(file: file).projects.map(\.id) == [random.id])

        // Old array-format catalogs acquire one default without losing task IDs/order.
        let legacyFile = root.appendingPathComponent("legacy.json")
        let legacy = WorkProject(name: "Legacy", color: "#168B80", tasks: [ProjectTask(title: "Keep me")])
        try JSONEncoder().encode([legacy]).write(to: legacyFile)
        let migrated = ProjectStore(file: legacyFile)
        precondition(migrated.projects.count == 2 && migrated.projects.filter(\.isRandomTasks).count == 1)
        precondition(migrated.projects.last == legacy)
        precondition(ProjectStore(file: legacyFile).projects == migrated.projects)
        // An existing Random Tasks folder is adopted without changing historical references.
        var existing = legacy; existing.name = "Random Tasks"
        try JSONEncoder().encode([WorkProject(name: "Other", color: "#168B80"), existing]).write(to: legacyFile)
        let adopted = ProjectStore(file: legacyFile)
        precondition(adopted.projects.count == 2 && adopted.projects[0].isRandomTasks)
        precondition(adopted.projects[0].id == existing.id && adopted.projects[0].tasks == existing.tasks)
        fails { try adopted.deleteProject(existing.id) }

        try Data("broken".utf8).write(to: file)
        let broken = ProjectStore(file: file)
        precondition(broken.notice != nil)
        fails { _ = try broken.addProject("Must not overwrite", color: "#168B80") }
        let kept = try String(contentsOf: file, encoding: .utf8)
        precondition(kept == "broken")
        let blocked = root.appendingPathComponent("blocked")
        let writer = ProjectStore(file: blocked.appendingPathComponent("projects.json"))
        let blockedTask = try writer.addTask("Keep details", project: WorkProject.randomTasksID)
        let preserved = writer.projects
        try FileManager.default.removeItem(at: blocked)
        try Data().write(to: blocked)
        fails { _ = try writer.addProject("Failure", color: "#168B80") }
        fails { try writer.recordWork(on: WorkProject.randomTasksID) }
        fails { try writer.updateTaskDetails(blockedTask, project: WorkProject.randomTasksID, description: "Failure", estimate: 2.5) }
        precondition(writer.projects == preserved)
        print("ProjectsTests passed: protected default, migration, tasks, work recency, manual order, persistence and write failures")
    }
    static func deadlineTests(root: URL) throws {
        let store = ProjectStore(file: root.appendingPathComponent("deadlines.json"))
        let project = WorkProject.randomTasksID
        let first = try store.addTask("Date only", project: project)
        let second = try store.addTask("Later time", project: project)
        let third = try store.addTask("Earlier time", project: project)
        let undated = try store.addTask("Undated", project: project)
        let tie = try store.addTask("Same time", project: project)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
        }
        let base = TaskDeadline(date: date(2028, 2, 29, 12))
        var early = base; early.hour = 9; early.minute = 30
        var late = early; late.hour = 16
        try store.setTaskDeadline(first, project: project, deadline: base)
        try store.setTaskDeadline(second, project: project, deadline: late)
        try store.setTaskDeadline(third, project: project, deadline: early)
        try store.setTaskDeadline(tie, project: project, deadline: early)
        let loaded = ProjectStore(file: root.appendingPathComponent("deadlines.json"))
        precondition(loaded.projects == store.projects)
        precondition(TaskSchedule.entries(in: loaded.projects).map { $0.task.id } == [first, third, tie, second, undated])
        precondition(TaskSchedule.entries(in: loaded.projects, on: base.dayDate).count == 4)
        precondition(TaskSchedule.entries(in: loaded.projects, on: date(2028, 3, 2)).isEmpty)
        try store.completeTask(third, project: project)
        precondition(TaskSchedule.entries(in: store.projects).map { $0.task.id } == [first, tie, second, undated])
        try store.completeTask(third, project: project, at: nil)
        precondition(store.projects[0].tasks.first { $0.id == third }?.deadline == early)
        try store.updateTaskDetails(third, project: project, description: "Keep deadline", estimate: 2)
        precondition(store.projects[0].tasks.first { $0.id == third }?.deadline == early)
        try store.setTaskDeadline(third, project: project, deadline: base)
        precondition(store.projects[0].tasks.first { $0.id == third }?.deadline?.includesTime == false)
        try store.setTaskDeadline(third, project: project, deadline: nil)
        precondition(store.projects[0].tasks.first { $0.id == third }?.deadline == nil)
        let preserved = store.projects
        var invalid = base; invalid.month = 2; invalid.day = 30
        fails { try store.setTaskDeadline(first, project: project, deadline: invalid) }
        invalid = base; invalid.hour = 12
        fails { try store.setTaskDeadline(first, project: project, deadline: invalid) }
        invalid.minute = 60
        fails { try store.setTaskDeadline(first, project: project, deadline: invalid) }
        precondition(store.projects == preserved)

        // Older JSON does not require the new optional key.
        let legacyJSON = "{\"id\":\"\(UUID())\",\"title\":\"Legacy\"}"
        let legacy = try JSONDecoder().decode(ProjectTask.self, from: Data(legacyJSON.utf8))
        precondition(legacy.deadline == nil)
        var wheelDate = early
        wheelDate.setCalendarDate(year: 2028, month: 1, day: 31)
        wheelDate.setCalendarDate(month: 2)
        precondition(wheelDate.day == 29 && wheelDate.hour == 9 && wheelDate.minute == 30)
        wheelDate.setCalendarDate(year: 2029)
        precondition(wheelDate.day == 28)
        try wheelDate.validate()
        let encoded = try JSONEncoder().encode(early)
        let previous = NSTimeZone.default
        defer { NSTimeZone.default = previous }
        for zone in ["America/New_York", "Asia/Tokyo", "Pacific/Honolulu"] {
            NSTimeZone.default = TimeZone(identifier: zone)!
            let decoded = try JSONDecoder().decode(TaskDeadline.self, from: encoded)
            precondition(decoded == early && decoded.year == 2028 && decoded.month == 2 && decoded.day == 29)
            precondition(decoded.hour == 9 && decoded.minute == 30)
        }
        NSTimeZone.default = previous
        calendar.firstWeekday = 1
        let leap = TaskSchedule.monthDays(containing: date(2028, 2, 15), calendar: calendar)
        precondition(leap.compactMap { $0 }.count == 29 && leap.count % 7 == 0)
        let sixWeeks = TaskSchedule.monthDays(containing: date(2026, 8, 15), calendar: calendar)
        precondition(sixWeeks.count == 42 && sixWeeks.prefix(6).allSatisfy { $0 == nil })
        calendar.firstWeekday = 2
        let mondayFirst = TaskSchedule.monthDays(containing: date(2026, 11, 15), calendar: calendar)
        precondition(mondayFirst.prefix(6).allSatisfy { $0 == nil })
        let december = TaskSchedule.monthDays(containing: date(2026, 12, 15), calendar: calendar).compactMap { $0 }
        precondition(december.count == 31 && calendar.component(.month, from: december.last!) == 12)
        try store.deleteTask(first, project: project)
        precondition(!TaskSchedule.entries(in: store.projects).contains { $0.task.id == first })
        print("Task deadline persistence, optional times, stable sorting, filtering, timezone and month-grid tests passed")
    }

}
