import SwiftUI
import AppKit

// The standalone window and collector expansion use the same navigation and forms.
struct GroupsView: View {
    var body: some View {
        PeoplePanel(social: SocialController.shared, close: nil)
            .frame(minWidth: 359, minHeight: 400)
    }
}

struct GroupCreationContent: View {
    @ObservedObject var social: SocialController
    let done: () -> Void
    @State private var name = ""
    @State private var code = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Members see your name, avatar and streaks. Recordings stay private.")
                .font(.callout).foregroundStyle(.secondary)
            TextField("Group name", text: $name).textFieldStyle(.roundedBorder)
            Button("Create group") {
                submit("create", fields: ["name": name])
            }.buttonPressFeedback().disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.count > 60 || social.busy)
            Divider()
            TextField("Invite code", text: $code).textFieldStyle(.roundedBorder)
            Button("Join group") {
                submit("join", fields: ["code": code])
            }.buttonPressFeedback().disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || social.busy)
        }.frame(maxWidth: .infinity, alignment: .leading).tint(.teal)
    }

    private func submit(_ action: String, fields: [String: String]) {
        let existing = Set(social.groups.map(\.id))
        Task {
            guard await social.refresh(action: action, fields: fields) else { return }
            if let added = social.groups.first(where: { !existing.contains($0.id) }) {
                social.selectGroup(added.id)
            }
            done()
        }
    }
}

struct GroupManagementContent: View {
    @ObservedObject var social: SocialController
    let groupID: UUID
    let done: () -> Void
    @State private var confirmation: GroupConfirmation?
    @State private var name = ""
    @State private var details = ""
    @State private var email = ""
    @State private var inviteSent = false
    private var group: SocialGroup? { social.groups.first { $0.id == groupID } }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let group {
                if let description = group.description, !description.isEmpty {
                    Text(description).font(.callout).foregroundStyle(.secondary)
                }
                Label(group.owner == social.userID ? "You are the admin" : "Admin: \(group.members.first { $0.id == group.owner }?.name ?? "Group admin")", systemImage: "person.badge.key")
                    .font(.caption).foregroundStyle(.secondary)
                if group.owner == social.userID {
                    Text("Group details").font(.headline)
                    TextField("Group name", text: $name).textFieldStyle(.roundedBorder)
                    TextField("Description (optional)", text: $details, axis: .vertical).lineLimit(2...4).textFieldStyle(.roundedBorder)
                    Button("Save details") {
                        Task { await social.refresh(action: "edit", fields: ["group": groupID.uuidString, "name": name, "description": details]) }
                    }.buttonPressFeedback().disabled(social.busy || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.count > 60 || details.count > 300)
                }
                Divider()
                Text("Invite someone").font(.headline)
                Text("Use their FocusFix account email.").font(.caption).foregroundStyle(.secondary)
                TextField("Account email", text: $email).textFieldStyle(.roundedBorder)
                    .onChange(of: email) { _, _ in inviteSent = false }
                Button("Send invitation") {
                    Task {
                        if await social.refresh(action: "invite", fields: ["group": groupID.uuidString, "email": email]) { inviteSent = true }
                    }
                }.buttonPressFeedback().buttonStyle(.borderedProminent).disabled(social.busy || !email.contains("@") || email.count > 254 || group.members.count >= SocialGroup.capacity)
                if inviteSent { Text("Invitation requested.").font(.caption).foregroundStyle(.secondary) }
                if group.owner == social.userID {
                    Text("Or share an invite code").font(.caption.weight(.medium))
                    if let code = group.code {
                        Text(code).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        Button("Copy invite code") {
                            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(code, forType: .string)
                        }.buttonPressFeedback()
                    }
                    if group.members.count >= SocialGroup.capacity { Text("This group is full. Remove a member before someone else can join.").font(.caption).foregroundStyle(.secondary) }
                    Button("Reset invite code") { confirm("Reset invite code?", "Previously shared codes will stop working.", action: "reset", group: group) }.buttonPressFeedback().disabled(social.busy)
                    Divider()
                    ForEach(group.members.filter { $0.id != social.userID }) { member in
                        HStack {
                            Text(member.name).lineLimit(2); Spacer()
                            Menu {
                                Button("Make admin…") {
                                    confirmation = GroupConfirmation(title: "Make \(member.name) the admin?", message: "They will manage the group and you will become a regular member.", action: "transfer", fields: ["group": group.id.uuidString, "member": member.id.uuidString])
                                }
                                Button("Remove member…", role: .destructive) {
                                    confirmation = GroupConfirmation(title: "Remove \(member.name)?", message: "They will lose access to this group. Their personal streaks are kept.", action: "remove", fields: ["group": group.id.uuidString, "member": member.id.uuidString])
                                }
                            } label: { Image(systemName: "ellipsis") }.buttonPressFeedback()
                            .accessibilityLabel("Manage \(member.name)").disabled(social.busy)
                        }
                    }
                    Divider()
                    Button("Delete group", role: .destructive) { confirm("Delete this group?", "This removes the group for everyone. Personal streaks are kept.", action: "delete", group: group) }.buttonPressFeedback().disabled(social.busy)
                } else {
                    Button("Leave group", role: .destructive) { confirm("Leave this group?", "You will lose access to this group. Your personal streaks are kept.", action: "leave", group: group) }.buttonPressFeedback().disabled(social.busy)
                }
            } else { Text("You are no longer a member of this group.").foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading).tint(.teal)
        .onAppear { name = group?.name ?? ""; details = group?.description ?? "" }
        .alert(item: $confirmation) { item in
            Alert(title: Text(item.title), message: Text(item.message), primaryButton: .destructive(Text("Confirm")) {
                Task {
                    if await social.refresh(action: item.action, fields: item.fields), item.action == "delete" || item.action == "leave" { done() }
                }
            }, secondaryButton: .cancel())
        }
    }
    private func confirm(_ title: String, _ message: String, action: String, group: SocialGroup) {
        confirmation = GroupConfirmation(title: title, message: message, action: action, fields: ["group": group.id.uuidString])
    }
}

private struct GroupConfirmation: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let action: String
    let fields: [String: String]
}

struct InvitationInbox: View {
    @ObservedObject var social: SocialController
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Invitations", systemImage: "envelope.badge").font(.headline)
            ForEach(social.invitations) { invitation in
                VStack(alignment: .leading, spacing: 10) {
                    Text(invitation.groupName).font(.headline)
                    Text("\(invitation.inviterName) invited you to join.").font(.callout).foregroundStyle(.secondary)
                    if !social.enabled {
                        Text("Accepting enables group progress sync. Members see your name, avatar and streaks; recordings stay private.").font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("Accept") { Task { await social.respond(to: invitation, accept: true) } }.buttonPressFeedback().buttonStyle(.borderedProminent)
                        Button("Decline") { Task { await social.respond(to: invitation, accept: false) } }.buttonPressFeedback().buttonStyle(.bordered)
                    }.disabled(social.busy)
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.teal.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
