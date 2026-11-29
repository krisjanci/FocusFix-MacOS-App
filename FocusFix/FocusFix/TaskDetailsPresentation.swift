import SwiftUI
import AppKit
import Combine

struct TaskDetailSelection: Identifiable, Equatable {
    let projectID: UUID
    let taskID: UUID
    var id: String { projectID.uuidString + taskID.uuidString }
}

@MainActor final class TaskDetailsPresentation: ObservableObject {
    @Published private(set) var selection: TaskDetailSelection?
    @Published private(set) var outgoing: TaskDetailSelection?
    @Published private(set) var direction = TaskPopupDirection.same
    @Published private(set) var progress: CGFloat = 1
    private var saveEditor: (() -> Bool)?
    private var editorID: String?
    private var animation: Task<Void, Never>?

    @discardableResult func show(projectID: UUID, taskID: UUID, store: ProjectStore) -> Bool {
        let next = TaskDetailSelection(projectID: projectID, taskID: taskID)
        guard next != selection else { return true }
        guard saveEditor?() ?? true else { return false }
        func deadline(_ item: TaskDetailSelection?) -> Date? {
            guard let item else { return nil }
            return store.projects.first { $0.id == item.projectID }?.tasks.first { $0.id == item.taskID }?.deadline?.date
        }
        guard store.projects.first(where: { $0.id == projectID })?.tasks.contains(where: { $0.id == taskID }) == true else { return false }
        animation?.cancel()
        direction = TaskPopupDirection.between(current: deadline(selection), next: deadline(next))
        outgoing = selection
        saveEditor = nil; editorID = nil
        selection = next
        progress = outgoing == nil ? 1 : 0
        guard outgoing != nil else { return true }
        animation = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            guard let self else { return }
            withAnimation(.easeInOut(duration: 0.28)) { self.progress = 1 }
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            self.outgoing = nil
        }
        return true
    }

    func register(_ item: TaskDetailSelection, save: @escaping () -> Bool) {
        guard selection == item else { return }
        editorID = item.id; saveEditor = save
    }
    func unregister(_ item: TaskDetailSelection) {
        guard editorID == item.id else { return }
        saveEditor = nil; editorID = nil
    }
    @discardableResult func close() -> Bool {
        guard saveEditor?() ?? true else { return false }
        animation?.cancel(); saveEditor = nil; editorID = nil
        selection = nil; outgoing = nil; progress = 1
        return true
    }
}

private struct TaskPopupCard: View {
    @ObservedObject var presentation: TaskDetailsPresentation
    @ObservedObject var store: ProjectStore
    @ObservedObject var tracker: ActivityTracker
    let size: CGSize
    let onStart: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ForEach([presentation.outgoing, presentation.selection].compactMap { $0 }) { item in
                if let task = store.projects.first(where: { $0.id == item.projectID })?.tasks.first(where: { $0.id == item.taskID }) {
                    let incoming = item == presentation.selection
                    ProjectTaskDetails(store: store, tracker: tracker, projectID: item.projectID, task: task,
                                       onStart: onStart, popupSize: size)
                        .environmentObject(presentation)
                        .offset(y: presentation.direction.offset(incoming: incoming, progress: presentation.progress,
                                                                distance: min(150, size.height / 3), reduceMotion: reduceMotion))
                        .opacity(Double(incoming ? presentation.progress : 1 - presentation.progress))
                        .allowsHitTesting(incoming).accessibilityHidden(!incoming)
                }
            }
        }.frame(width: size.width, height: size.height).clipped()
            .background(Color(nsColor: .windowBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

// A nonmodal child panel leaves the parent's extended pane fully interactive.
// It follows the original 490-point collector instead of centering on the whole window.
struct TaskPopupWindowHost: NSViewRepresentable {
    @ObservedObject var presentation: TaskDetailsPresentation
    let store: ProjectStore
    let tracker: ActivityTracker
    let onStart: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {
        let dark = colorScheme == .dark
        view.observe(presentation)
        view.update = { [weak view] in
            guard let view else { return }
            view.present(presentation: presentation, store: store, tracker: tracker,
                         dark: dark, onStart: onStart)
        }
        view.scheduleUpdate()
    }
    static func dismantleNSView(_ view: Probe, coordinator: ()) { view.stop() }

    final class Probe: NSView {
        var update: (() -> Void)?
        private var popup: PopupPanel?
        private var hosting: NSHostingView<TaskPopupCard>?
        private var observers: [NSObjectProtocol] = []
        private weak var observedPresentation: TaskDetailsPresentation?
        private var selectionObservation: AnyCancellable?
        func observe(_ presentation: TaskDetailsPresentation) {
            guard observedPresentation !== presentation else { return }
            observedPresentation = presentation
            selectionObservation = presentation.$selection.sink { [weak self] _ in self?.scheduleUpdate() }
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver); observers = []
            // SwiftUI can briefly detach a representable while retaining it.
            // Keep its configuration/subscription for the subsequent attachment.
            guard let window else { hide(); return }
            for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.willCloseNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] note in
                    MainActor.assumeIsolated {
                        if note.name == NSWindow.willCloseNotification { self?.stop() }
                        else { self?.scheduleUpdate() }
                    }
                })
            }
            scheduleUpdate()
        }
        func scheduleUpdate() { DispatchQueue.main.async { [weak self] in self?.update?() } }
        func present(presentation: TaskDetailsPresentation, store: ProjectStore, tracker: ActivityTracker,
                     dark: Bool, onStart: @escaping () -> Void) {
            guard let source = window else { return }
            let parent = source.attachedSheet ?? source
            guard let content = parent.contentView else { return }
            guard presentation.selection != nil else { hide(); return }
            let size = CGSize(width: min(420, content.bounds.width - 24), height: min(680, content.bounds.height - 24))
            let bounds = parent.convertToScreen(content.bounds)
            let frame = CGRect(origin: TaskPopupLayout.origin(parentContent: bounds, popupSize: size), size: size)
            let card = TaskPopupCard(presentation: presentation, store: store, tracker: tracker, size: size, onStart: onStart)
            if popup == nil {
                let panel = PopupPanel(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
                panel.isReleasedWhenClosed = false; panel.isOpaque = false; panel.backgroundColor = .clear
                panel.hasShadow = true; panel.hidesOnDeactivate = false; panel.worksWhenModal = true
                panel.setAccessibilityLabel("Task details")
                let host = NSHostingView(rootView: card)
                panel.contentView = host; hosting = host; popup = panel
                parent.addChildWindow(panel, ordered: .above)
                panel.makeKeyAndOrderFront(nil)
            } else if hosting?.rootView.size != size {
                // Keep the hosted tree alive during selection changes; replacing
                // its root outside the animation transaction can cancel the swipe.
                hosting?.rootView = card
            }
            if let popup, popup.parent !== parent {
                popup.parent?.removeChildWindow(popup)
                parent.addChildWindow(popup, ordered: .above)
            }
            let appearance: NSAppearance.Name = dark ? .darkAqua : .aqua
            if popup?.appearance?.name != appearance { popup?.appearance = NSAppearance(named: appearance) }
            if popup?.frame != frame { popup?.setFrame(frame, display: true) }
        }
        private func hide() {
            guard let popup else { return }
            popup.parent?.removeChildWindow(popup); popup.orderOut(nil)
            self.popup = nil; hosting = nil
        }
        func stop() {
            hide(); observers.forEach(NotificationCenter.default.removeObserver); observers = []
            selectionObservation = nil; observedPresentation = nil; update = nil
        }
    }
    private final class PopupPanel: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
    }
}
