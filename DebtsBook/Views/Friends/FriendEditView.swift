import SwiftUI
import SwiftData

struct FriendEditView: View {
    
    let friend: Friend
    private let friendName: String
    var onDelete: () -> Void = {}

    @State private var name: String
    @State private var photoData: Data?
    @State private var iconName: String?
    @State private var showingDeleteConfirmation: Bool = false
    @State private var showingDeleteError: Bool = false
    @State private var deleteAttempted: Bool = false
    @State private var deleteSucceeded: Bool = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @FocusState private var isInputFocused: Bool

    init(friend: Friend, onDelete: @escaping () -> Void = {}) {
        self.friend = friend
        self.onDelete = onDelete
        self.friendName = friend.name
        _name = State(initialValue: friend.name)
        _photoData = State(initialValue: friend.photoData)
        _iconName = State(initialValue: friend.iconName)
    }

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

                Section {
                    Button(role: .destructive) {
                        deleteAttempted = false
                        deleteSucceeded = false
                        showingDeleteConfirmation = true
                    } label: {
                        DestructiveLabel("Delete Friend", systemImage: "trash")
                    }
                }
                .dbCardRow()
            }
            .scrollDismissesKeyboard(.interactively)
            .confirmationModal(
                isPresented: $showingDeleteConfirmation,
                title: "Delete \(friendName)?",
                message: "This action cannot be undone.",
                confirmLabel: "Delete",
                successMessage: "\(friendName) deleted",
                onConfirm: {
                    await delete()
                },
                onDismiss: {
                    guard deleteAttempted else { return }
                    if deleteSucceeded {
                        dismiss()
                        onDelete()
                        // Removed locally only once the pop-up and both screens are closing, so nothing reads the deleted friend.
                        DataStore.delete(friend, from: modelContext)
                    } else {
                        showingDeleteError = true
                    }
                }
            )
            .alert("Couldn't Delete Friend", isPresented: $showingDeleteError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(ConnectService.shared.lastError ?? FriendSyncService.shared.lastError ?? "Please check your connection and try again.")
            }
            .dbScreenBackground()
            .navigationTitle(Text("Edit Friend"))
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
                    .tint(Color.dbAccent)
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
        friend.name = name
        friend.photoData = photoData
        friend.iconName = iconName
        DataStore.commit(modelContext)
        dismiss()
    }

    private func delete() async -> Bool {
        deleteAttempted = true
        if friend.connectionID != nil {
            guard await ConnectService.shared.disconnect(friend: friend, context: modelContext) else {
                return false
            }
        }
        guard await FriendSyncService.shared.delete(friend: friend) else {
            return false
        }
        deleteSucceeded = true
        return true
    }
}


#Preview {
    FriendEditView(friend: Friend(name: "Test Name"))
}
