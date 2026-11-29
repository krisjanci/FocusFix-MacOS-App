import SwiftUI

// Center independently of the labels on either side, including an empty leading side.
struct CollectorFooter<Leading: View, Trailing: View>: View {
    let openSessions: () -> Void
    let leading: Leading
    let trailing: Trailing

    init(openSessions: @escaping () -> Void, @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.openSessions = openSessions; self.leading = leading(); self.trailing = trailing()
    }
    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                leading.frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: 44, height: 1).accessibilityHidden(true)
                trailing.frame(maxWidth: .infinity, alignment: .trailing)
            }
            Button(action: openSessions) {
                Image(systemName: "folder").frame(width: 28, height: 24)
            }.buttonPressFeedback().controlSize(.large)
                .accessibilityLabel("Sessions").accessibilityIdentifier("collector-sessions-button")
        }
    }
}
