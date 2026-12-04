import SwiftUI
import SwiftData

struct FriendNewView: View {
    
    @State private var name: String = ""
    @State private var photoData: Data?
    @State private var iconName: String?
    @State private var email = ""
    private var authService = AuthService.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @FocusState private var isInputFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        AvatarPhotoPicker(name: name, photoData: $photoData, iconName: $iconName)
                        Spacer()
                    }
                }
                .dbCardRow()
                .listRowBackground(Color.clear)

                TextField("Name", text: $name)
                    .focused($isInputFocused)
                    .dbCardRow()

                if authService.isSignedIn {
                    Section {
                        UsernameField(text: $email, placeholder: "their username (optional)")
                            .focused($isInputFocused)
                    } footer: {
                        Text(FriendRequestService.shared.username == nil
                             ? "Set your own username in Settings to send friend requests."
                             : "If they use DebtsBook, we'll send a friend request so you share the same expenses.")
                    }
                    .dbCardRow()
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .dbScreenBackground()
            .navigationTitle(Text("New Friend"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .disabled(name.isEmpty)
                    .tint(Color.accentColor)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        isInputFocused = false
                    }
                }
            }
        }
    }
    
    private func save() {
        let friend = Friend(name: name)
        friend.photoData = photoData
        friend.iconName = iconName
        DataStore.insert(friend, into: modelContext)
        let username = FriendRequestService.normalizedUsername(email)
        if username.count >= 3 && FriendRequestService.shared.username != nil {
            Task { _ = await FriendRequestService.shared.send(to: username, for: friend) }
        }
        dismiss()
    }
}


#Preview {
    FriendNewView()
}
