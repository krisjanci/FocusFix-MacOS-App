// Native integration checks use temporary synthetic projects and a stub tracker only.
import SwiftUI
import AppKit

private struct DetailsFixture: View {
    @ObservedObject var presentation: TaskDetailsPresentation
    @ObservedObject var store: ProjectStore
    @ObservedObject var tracker: ActivityTracker
    var showLeading = false
    let sessionsOpened: () -> Void
    var body: some View {
        HStack(spacing: 0) {
            VStack {
                ProjectsView(store: store, tracker: tracker, close: {})
                CollectorFooter(openSessions: sessionsOpened) {
                    if showLeading { Text("Groups with people") }
                } trailing: {
                    Label("To-Do List", systemImage: "checklist")
                }
            }.padding(30).frame(width: 490)
            Divider()
            TaskToDoPanel(store: store, tracker: tracker, selectedDay: .constant(nil), close: {}, onStart: {})
                .frame(width: 359)
        }.frame(width: 850, height: 720).background(Color(nsColor: .windowBackgroundColor))
            .environmentObject(presentation)
            .background(TaskPopupWindowHost(presentation: presentation, store: store, tracker: tracker, onStart: {}))
    }
}

@main @MainActor struct TaskDetailsVerification {
    static func pump(_ seconds: Double = 0.12) async { try? await Task.sleep(for: .seconds(seconds)) }
    static func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
    static func click(_ point: NSPoint, in window: NSWindow) async {
        let down = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [],
                                      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                      context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        let up = NSEvent.mouseEvent(with: .leftMouseUp, location: point, modifierFlags: [],
                                    timestamp: ProcessInfo.processInfo.systemUptime + 0.01, windowNumber: window.windowNumber,
                                    context: nil, eventNumber: 2, clickCount: 1, pressure: 0)!
        NSApp.postEvent(down, atStart: false)
        NSApp.postEvent(up, atStart: false)
        let until = Date().addingTimeInterval(0.05)
        while let event = NSApp.nextEvent(matching: [.leftMouseDown, .leftMouseUp], until: until, inMode: .default, dequeue: true) {
            NSApp.sendEvent(event)
        }
        await pump(0.02)
    }
    static func press(_ label: String, in view: NSView) async -> Bool {
        guard let window = view.window else { return false }
        // Coordinates belong to this fixed-size native fixture, in window points.
        // Events go through AppKit hit testing to the real SwiftUI task buttons.
        switch label {
        case "Details for Earlier task": await click(NSPoint(x: 580, y: 635), in: window)
        case "Details for Later task": await click(NSPoint(x: 580, y: 535), in: window)
        case "Open project Deadline verification": await click(NSPoint(x: 180, y: 550), in: window)
        default: return false
        }
        return true
    }
    static func requirePress(_ label: String, in view: NSView) async {
        let pressed = await press(label, in: view)
        precondition(pressed, "Expected native task button: \(label)")
    }
    static func capture(_ view: NSView, name: String) throws {
        view.layoutSubtreeIfNeeded()
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name + ".png"))
    }
    static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do { try await runChecks(); exit(EXIT_SUCCESS) }
            catch { print("Native task verification failed: \(error)"); exit(EXIT_FAILURE) }
        }
        NSApp.run()
    }
    static func runChecks() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("task-details-check-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: PreviewProjects.root) }
        let store = ProjectStore(file: root.appendingPathComponent("projects.json"))
        let project = try store.addProject("Deadline verification", color: "#168B80")
        let first = try store.addTask("Earlier task", project: project)
        let second = try store.addTask("Later task", project: project)
        var deadline = TaskDeadline(date: Date(), includesTime: true)
        deadline.setCalendarDate(year: 2028, month: 1, day: 31)
        try store.setTaskDeadline(first, project: project, deadline: deadline)
        deadline.setCalendarDate(month: 2)
        try store.setTaskDeadline(second, project: project, deadline: deadline)
        let tracker = ActivityTracker()
        let presentation = TaskDetailsPresentation()
        var folderClicks = 0
        let folderAction = { folderClicks += 1 }
        let host = NSHostingView(rootView: DetailsFixture(presentation: presentation, store: store, tracker: tracker, sessionsOpened: folderAction))
        let parent = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 850, height: 720),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        parent.contentView = host
        parent.appearance = NSAppearance(named: .aqua)
        parent.setFrameOrigin(NSPoint(x: 100, y: 100))
        parent.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        await pump(0.5)
        host.layoutSubtreeIfNeeded()
        await click(NSPoint(x: 245, y: 48), in: parent)
        precondition(folderClicks == 1, "Folder must be clickable at the collector's bottom midpoint with no leading label")
        host.rootView = DetailsFixture(presentation: presentation, store: store, tracker: tracker, showLeading: true, sessionsOpened: folderAction)
        await pump()
        await click(NSPoint(x: 245, y: 48), in: parent)
        precondition(folderClicks == 2, "Leading label width must not move the folder button")
        try capture(host, name: "expanded-window")
        // Click the actual To-Do button, not a replacement callback.
        await requirePress("Details for Earlier task", in: host)
        await pump()
        guard let popup = parent.childWindows?.first else {
            print("Selection after task click: \(String(describing: presentation.selection))")
            for view in descendants(host) where String(describing: type(of: view)).contains("Probe") {
                print("Bridge \(type(of: view)), window \(String(describing: view.window)), frame \(view.frame)")
            }
            fflush(stdout)
            fatalError("Expected a nonmodal task panel")
        }
        precondition(parent.attachedSheet == nil && NSApp.modalWindow == nil)
        let contentBounds = parent.convertToScreen(host.bounds)
        precondition(abs(popup.frame.midX - (contentBounds.minX + 245)) < 1)
        precondition(popup.frame.maxX <= contentBounds.minX + 490)
        try capture(popup.contentView!, name: "deadline-wheels-light")
        // Type a draft and select another task before the description debounce expires.
        let editor = descendants(popup.contentView!).compactMap { $0 as? NSTextView }.first!
        editor.string = "Draft saved before switching tasks"
        editor.didChangeText()
        await pump(0.02)
        await requirePress("Details for Later task", in: host)
        precondition(presentation.selection?.taskID == second && presentation.direction == .later)
        precondition(presentation.outgoing?.taskID == first)
        precondition(store.projects.first { $0.id == project }!.tasks.first { $0.id == first }!.description == "Draft saved before switching tasks")
        await pump(0.12)
        try capture(popup.contentView!, name: "later-task-transition")
        await pump(0.35)
        precondition(presentation.outgoing == nil && presentation.progress == 1)
        await requirePress("Details for Earlier task", in: host)
        precondition(presentation.selection?.taskID == first && presentation.direction == .earlier)
        await pump(0.12)
        try capture(popup.contentView!, name: "earlier-task-transition")
        await pump(0.35)
        // Native wheels accept scrolling without scrolling the parent task description.
        let wheels = descendants(popup.contentView!).compactMap { $0 as? NSScrollView }
            .filter { !($0.documentView is NSTextView) && $0.documentView?.subviews.contains(where: { $0 is NSTextField }) == true }
        precondition(wheels.count == 6, "Expected month/day/year and hour/minute/period wheels")
        let monthWheel = wheels[0]
        let doc = monthWheel.documentView!
        let wheelClick = NSEvent.mouseEvent(with: .leftMouseDown, location: doc.convert(NSPoint(x: doc.bounds.midX, y: 80), to: nil),
                                       modifierFlags: [], timestamp: 0, windowNumber: popup.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        // A neighboring row is tapped through the same native wheel document handler.
        doc.mouseDown(with: wheelClick)
        await pump()
        let changed = store.projects.first { $0.id == project }!.tasks.first { $0.id == first }!.deadline!
        precondition(changed.month == 2 && changed.day == 29, "Month changes must clamp Jan 31 to leap-day February")
        let minuteBefore = changed.minute!
        let scroll = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                             wheel1: minuteBefore < 30 ? -32 : 32, wheel2: 0, wheel3: 0)!
        scroll.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        wheels[4].scrollWheel(with: NSEvent(cgEvent: scroll)!)
        await pump(0.25)
        let scrolled = store.projects.first { $0.id == project }!.tasks.first { $0.id == first }!.deadline!
        precondition(scrolled.minute != minuteBefore, "Native time wheel must respond to scroll events")
        try scrolled.validate()
        precondition(presentation.close())
        await pump()
        precondition(parent.childWindows?.isEmpty ?? true)
        // Reopen from the actual Projects list, with the side pane still expanded.
        await requirePress("Open project Deadline verification", in: host)
        await pump()
        try capture(host, name: "project-tasks")
        await click(NSPoint(x: 220, y: 560), in: parent)
        await pump()
        precondition(presentation.selection?.taskID == first, "Project task row must open its details")
        precondition(parent.attachedSheet == nil && parent.childWindows?.count == 1)
        parent.appearance = NSAppearance(named: .darkAqua)
        await pump()
        try capture(parent.childWindows!.first!.contentView!, name: "deadline-wheels-dark")
        // A rejected save keeps the current task visible and blocks a destructive switch.
        let selected = presentation.selection!
        presentation.register(selected) { false }
        precondition(!presentation.show(projectID: project, taskID: second, store: store))
        precondition(presentation.selection == selected && !presentation.close())
        presentation.register(selected) { true }
        precondition(presentation.close())
        await pump()
        // The existing compact-screen To-Do sheet can host the same editable panel.
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 580),
                             styleMask: [.titled], backing: .buffered, defer: false)
        sheet.contentView = NSHostingView(rootView: TaskToDoPanel(store: store, tracker: tracker,
            selectedDay: .constant(nil), close: {}, onStart: {}).environmentObject(presentation))
        parent.beginSheet(sheet, completionHandler: { _ in })
        await pump()
        precondition(presentation.show(projectID: project, taskID: first, store: store))
        await pump()
        guard let compactPopup = sheet.childWindows?.first as? NSPanel else { fatalError("Expected popup above the compact To-Do sheet") }
        precondition(compactPopup.worksWhenModal && compactPopup.frame.width < sheet.frame.width)
        try capture(compactPopup.contentView!, name: "compact-task-popup")
        precondition(presentation.close())
        await pump()
        parent.endSheet(sheet)
        sheet.orderOut(nil)
        parent.orderOut(nil)
        print("Native task details passed: To-Do and Projects selection, nonmodal left alignment, interactive side pane, both transition directions, draft flush, six wheels, native scrolling, leap-day clamping, centered footer, compact-sheet fallback, rejected-save protection and dismissal")
    }
}
