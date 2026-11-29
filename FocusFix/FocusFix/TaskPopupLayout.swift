import Foundation
import CoreGraphics

nonisolated enum TaskPopupLayout {
    // The original collector stays on the left when Groups or Analytics adds width.
    static func origin(parentContent: CGRect, popupSize: CGSize, collectorWidth: CGFloat = 490) -> CGPoint {
        CGPoint(x: parentContent.minX + min(collectorWidth, parentContent.width) / 2 - popupSize.width / 2,
                y: parentContent.midY - popupSize.height / 2)
    }
}

nonisolated enum TaskPopupDirection {
    case earlier, later, same
    static func between(current: Date?, next: Date?) -> Self {
        switch (current, next) {
        case let (a?, b?): return b == a ? .same : b > a ? .later : .earlier
        case (_?, nil): return .later
        case (nil, _?): return .earlier
        case (nil, nil): return .same
        }
    }
    // Future tasks enter from below as the current task leaves upward.
    func offset(incoming: Bool, progress: CGFloat, distance: CGFloat, reduceMotion: Bool) -> CGFloat {
        guard !reduceMotion else { return 0 }
        let sign: CGFloat = self == .later ? 1 : self == .earlier ? -1 : 0
        return sign * distance * (incoming ? 1 - progress : -progress)
    }
}
