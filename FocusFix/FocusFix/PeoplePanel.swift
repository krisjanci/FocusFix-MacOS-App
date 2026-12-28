import SwiftUI

struct GroupAccessCard: View {
    let state: GroupAccessState
    let notice: String?
    let signIn: () -> Void
    let enable: () -> Void
    let retry: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch state {
            case .signedOut:
                Label("Sign in to join groups", systemImage: "person.crop.circle").font(.headline)
                Text("Your account connects you to private groups. Recording and personal progress still work as a guest.")
                Button("Sign in from Profile", action: signIn).buttonPressFeedback().buttonStyle(.borderedProminent)
            case .disabled:
                Label("Enable group progress", systemImage: "person.2").font(.headline)
                Text("Sync work and qualifying-break summaries, scores and streak freezes with your account. Guest history stays on this Mac.")
                Text("Members see your display name, standard avatar and scores. You can choose to share a profile photo. Your email and recordings stay private.")
                Button("Enable group progress", action: enable).buttonPressFeedback().buttonStyle(.borderedProminent)
                Text("This is an in-app choice. There is no macOS permission prompt.").font(.caption)
            case .loading:
                HStack { ProgressView().controlSize(.small); Text("Loading your groups…") }
                Text("Progress sync enabled").font(.caption)
            case .enabled:
                Label("Progress sync enabled", systemImage: "checkmark.circle.fill").font(.caption.weight(.medium))
            case .offline:
                Label("Progress sync enabled · Retry needed", systemImage: "arrow.triangle.2.circlepath").font(.callout.weight(.medium))
                Text("Your pending progress is kept on this Mac. Showing your most recently saved groups.")
                Button("Retry sync", action: retry).buttonPressFeedback()
            case .unavailable:
                Label("Group progress unavailable", systemImage: "exclamationmark.circle").font(.headline)
                Text("The saved progress could not be opened. Its existing file has been kept.")
                Button("Retry", action: retry).buttonPressFeedback()
            }
            if let notice { Text(notice).font(.caption).textSelection(.enabled) }
        }
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        .tint(.teal)
    }
}

struct GroupSelectionControls: View {
    @ObservedObject var social: SocialController
    @Binding var showingChat: Bool
    var body: some View {
        VStack(spacing: 12) {
            Picker("Group section", selection: Binding(get: { showingChat ? "chat" : social.selection.metric.rawValue }, set: { section in
                let userID = social.userID
                Task { @MainActor in
                    guard social.userID == userID else { return }
                    showingChat = section == "chat"
                    if let metric = LeaderboardMetric(rawValue: section) { social.selectMetric(metric) }
                }
            })) {
                ForEach(LeaderboardMetric.allCases) { Text($0.title).tag($0.rawValue) }
                Text("Chat").tag("chat")
            }.pickerStyle(.segmented).labelsHidden()
        }
    }
}

struct GroupChatComingSoon: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "bubble.left.and.bubble.right").font(.system(size: 28)).foregroundStyle(.teal)
            Text("Group chat").font(.headline)
            Text("Coming soon").font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 180)
        .background(Color.teal.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

struct PeoplePanel: View {
    @ObservedObject var social: SocialController
    let close: (() -> Void)?
    @EnvironmentObject private var profileNavigation: ProfileNavigation
    @Environment(\.openWindow) private var openWindow
    @State private var showingChat = false
    @State private var selectorExpanded = false
    @State private var route: Route = .overview

    private enum Route: Hashable {
        case overview, add, manage(UUID)
    }

    private struct ScrollLocation: Hashable {
        let route: Route
        let groupID: UUID?
        let section: String
        let selectorExpanded: Bool
    }

    private var canUseGroups: Bool {
        ![.signedOut, .disabled, .unavailable].contains(social.accessState)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if route == .overview, canUseGroups, social.selectedGroup != nil {
                GroupSelectionControls(social: social, showingChat: $showingChat)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch route {
                    case .overview:
                        overview
                    case .add:
                        GroupCreationContent(social: social, done: returnToOverview)
                    case .manage(let id):
                        GroupManagementContent(social: social, groupID: id, done: returnToOverview)
                            .id(id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 20)
            }
            .id(ScrollLocation(route: route, groupID: social.selectedGroup?.id,
                               section: showingChat ? "chat" : social.selection.metric.rawValue,
                               selectorExpanded: selectorExpanded))
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [Color(nsColor: .controlBackgroundColor).opacity(0), Color(nsColor: .controlBackgroundColor)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 24).allowsHitTesting(false).accessibilityHidden(true)
            }
            if canUseGroups {
                footer
            }
        }
        .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor)).tint(.teal)
        .onChange(of: social.userID) { _, _ in
            showingChat = false
            returnToOverview()
        }
        .onChange(of: social.selectedGroup?.id) { _, _ in selectorExpanded = false }
        .background(GroupSyncVisibility().frame(width: 0, height: 0))
        .task { social.start() }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            if route != .overview {
                Button(action: returnToOverview) { Image(systemName: "chevron.left") }
                    .buttonStyle(.plain).help("Back to group").accessibilityLabel("Back to group")
                    .padding(.top, 5)
                Text(route == .add ? "Create or join" : "Manage group").font(.headline)
            } else if let group = social.selectedGroup, canUseGroups {
                VStack(alignment: .leading, spacing: 6) {
                    Button { selectorExpanded.toggle() } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(group.name).font(.system(size: 21, weight: .semibold, design: .rounded)).lineLimit(2)
                            Image(systemName: selectorExpanded ? "chevron.up" : "chevron.down")
                                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("Switch or manage groups")
                    .accessibilityLabel("\(group.name), switch or manage groups")
                    .accessibilityValue(selectorExpanded ? "Expanded" : "Collapsed")
                    Label("\(group.members.count) / \(SocialGroup.capacity) people", systemImage: "person.2")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("Groups").font(.headline)
            }
            Spacer(minLength: 0)
            if let close {
                Button(action: close) { Image(systemName: "sidebar.right") }.buttonPressFeedback()
                    .buttonStyle(.plain).help("Collapse groups").accessibilityLabel("Collapse groups")
                    .padding(.top, 5)
            }
        }
    }

    @ViewBuilder private var overview: some View {
        if selectorExpanded { groupSelector }
        if let notice = social.invitationNotice {
            Text(notice).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        if !social.invitations.isEmpty { InvitationInbox(social: social) }
        if !canUseGroups {
            accessCard
        } else if let group = social.selectedGroup {
            if showingChat {
                GroupChatComingSoon()
            } else {
                GroupLeaderboard(group: group, metric: social.selection.metric, currentUser: social.userID, scrolls: false)
            }
        } else if social.accessState == .loading {
            ProgressView("Loading your groups…").controlSize(.small)
        } else {
            Text(social.syncFailed ? "Connect to load your groups" : "Your first group").font(.headline)
            Button("Create or join a group") { route = .add }.buttonPressFeedback()
                .disabled(social.busy)
        }
    }

    private var groupSelector: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(social.groups) { group in
                Button {
                    social.selectGroup(group.id)
                    selectorExpanded = false
                } label: {
                    HStack {
                        Text(group.name).lineLimit(2)
                        Spacer()
                        if group.id == social.selectedGroup?.id {
                            Image(systemName: "checkmark").foregroundStyle(.teal)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Divider()
            Button("Create or join") { selectorExpanded = false; route = .add }.buttonPressFeedback()
                .padding(8)
            if let group = social.selectedGroup {
                Button("Manage group") { selectorExpanded = false; route = .manage(group.id) }.buttonPressFeedback()
                    .padding(8)
            }
        }
        .padding(6).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
        .disabled(social.busy)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let notice = social.notice {
                Text(notice).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Label(social.syncFailed ? "Sync needs attention" : "Progress sync enabled",
                      systemImage: social.syncFailed ? "exclamationmark.circle" : "checkmark.circle.fill")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if social.busy { ProgressView().controlSize(.small).accessibilityLabel("Syncing groups") }
                Button { Task { await social.retry() } } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }.buttonPressFeedback().help("Refresh groups")
                    .disabled(social.busy || social.userID == nil)
            }
        }
    }

    private func returnToOverview() {
        route = .overview
        selectorExpanded = false
    }

    private var accessCard: some View {
        GroupAccessCard(state: social.accessState, notice: social.notice,
            signIn: {
                profileNavigation.open()
                openWindow(id: "collector")
                NSApp.activate()
            }, enable: { Task { await social.enable() } }, retry: { Task { await social.retry() } })
    }
}
