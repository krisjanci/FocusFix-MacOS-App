import Foundation
import CoreGraphics

@main struct TaskPopupLayoutTests {
    static func main() {
        let compact = CGRect(x: 120, y: 80, width: 490, height: 620)
        let expanded = CGRect(x: 120, y: 80, width: 850, height: 620)
        let popup = CGSize(width: 420, height: 410)
        let original = TaskPopupLayout.origin(parentContent: compact, popupSize: popup)
        precondition(original == TaskPopupLayout.origin(parentContent: expanded, popupSize: popup),
                     "Opening a side panel must not move a task popup")
        precondition(original.x + popup.width / 2 == compact.midX)
        precondition(original.y + popup.height / 2 == compact.midY)
        let taller = CGSize(width: 420, height: 450)
        let resized = TaskPopupLayout.origin(parentContent: expanded, popupSize: taller)
        precondition(resized.x == original.x && resized.y + taller.height / 2 == compact.midY)
        let moved = TaskPopupLayout.origin(parentContent: compact.offsetBy(dx: -60, dy: 30), popupSize: popup)
        precondition(moved.x == original.x - 60 && moved.y == original.y + 30)
        let narrow = CGRect(x: 0, y: 0, width: 450, height: 620)
        precondition(TaskPopupLayout.origin(parentContent: narrow, popupSize: popup).x == 15)
        let early = Date(timeIntervalSince1970: 100)
        let late = Date(timeIntervalSince1970: 200)
        precondition(TaskPopupDirection.between(current: early, next: late) == .later)
        precondition(TaskPopupDirection.between(current: late, next: early) == .earlier)
        precondition(TaskPopupDirection.between(current: early, next: early) == .same)
        precondition(TaskPopupDirection.between(current: early, next: nil) == .later)
        precondition(TaskPopupDirection.between(current: nil, next: early) == .earlier)
        precondition(TaskPopupDirection.between(current: nil, next: nil) == .same)
        for direction in [TaskPopupDirection.later, .earlier] {
            let sign: CGFloat = direction == .later ? 1 : -1
            precondition(direction.offset(incoming: true, progress: 0, distance: 150, reduceMotion: false) == sign * 150)
            precondition(direction.offset(incoming: false, progress: 0, distance: 150, reduceMotion: false) == 0)
            precondition(direction.offset(incoming: true, progress: 1, distance: 150, reduceMotion: false) == 0)
            precondition(direction.offset(incoming: false, progress: 1, distance: 150, reduceMotion: false) == -sign * 150)
            precondition(direction.offset(incoming: true, progress: 0.5, distance: 150, reduceMotion: true) == 0)
        }
        print("TaskPopupLayoutTests passed: compact/expanded stability, centering, content resize and parent movement")
    }
}
