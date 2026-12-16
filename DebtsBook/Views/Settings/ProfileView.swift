import SwiftUI
import PhotosUI
import UIKit
import Auth
import SwiftData

/// Your photo, or initials from your name or username, on a brand-tint tile.
struct ProfileAvatar: View {
    let name: String?
    let username: String?
    let photo: Data?
    var size: CGFloat = 60

    private var initials: String {
        if let name, !name.isEmpty {
            let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
            return String(letters).uppercased()
        }
        if let first = username?.first {
            return String(first).uppercased()
        }
        return ""
    }

    var body: some View {
        Group {
            if let photo, let image = UIImage(data: photo) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if initials.isEmpty {
                Color.dbBrandTint
                    .overlay {
                        Image(systemName: "person.fill")
                            .font(.system(size: size * 0.42, weight: .semibold))
                            .foregroundStyle(.tint)
                    }
            } else {
                Color.dbBrandTint
                    .overlay {
                        Text(initials)
                            .font(.system(size: size * 0.36, weight: .heavy))
                            .foregroundStyle(.tint)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle.dbTile(size: size))
        .accessibilityHidden(true)
    }
}

/// Top of Settings: your profile when signed in, a sign-in invitation otherwise.
struct ProfileCard: View {
    var onSignIn: () -> Void
    @State private var authService = AuthService.shared
    private var profile = ProfileService.shared
    private var requests = FriendRequestService.shared

    init(onSignIn: @escaping () -> Void) {
        self.onSignIn = onSignIn
    }

    var body: some View {
        if authService.isSignedIn {
            HStack(spacing: 14) {
                ProfileAvatar(name: profile.displayName, username: requests.username, photo: profile.photo, size: 60)
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.displayName ?? "Add your name")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(profile.displayName == nil ? Color.dbMuted : Color.dbInk)
                    Text(requests.username.map { "@\($0)" } ?? "No username yet")
                        .font(.subheadline)
                        .foregroundStyle(Color.dbMuted)
                }
            }
            .padding(.vertical, 6)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens your profile")
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    ProfileAvatar(name: nil, username: nil, photo: nil, size: 60)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Only on this iPhone")
                            .font(.headline)
                        Text("Sign in to back up and share expenses with friends.")
                            .font(.subheadline)
                            .foregroundStyle(Color.dbMuted)
                    }
                }
                Button(action: onSignIn) {
                    Label("Sign In", systemImage: "person.crop.circle")
                        .labelStyle(.titleAndIcon)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .padding(.vertical, 6)
        }
    }
}

struct ProfileView: View {
    @State private var authService = AuthService.shared
    private var profile = ProfileService.shared
    private var requests = FriendRequestService.shared
    @State private var name = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var showingPhotoPicker = false
    @State private var isSavingPhoto = false
    @State private var showingUsername = false
    @State private var showingDeleteAccount = false
    @State private var isSigningOut = false
    @State private var showingUnsyncedWarning = false
    @Environment(\.modelContext) private var modelContext
    @FocusState private var nameFocused: Bool

    init() {}

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    ProfileAvatar(name: profile.displayName, username: requests.username, photo: profile.photo, size: 112)
                        .overlay {
                            if isSavingPhoto {
                                ProgressView()
                            }
                        }
                    Menu {
                        Button {
                            showingPhotoPicker = true
                        } label: {
                            Label("Choose from Library", systemImage: "photo")
                        }
                        if profile.photo != nil {
                            Button(role: .destructive) {
                                Task {
                                    isSavingPhoto = true
                                    _ = await profile.removePhoto()
                                    isSavingPhoto = false
                                }
                            } label: {
                                Label("Remove Photo", systemImage: "trash")
                            }
                        }
                    } label: {
                        Label(profile.photo == nil ? "Add Photo" : "Edit Photo", systemImage: profile.photo == nil ? "plus" : "pencil")
                    }
                    .dbSecondaryButton()
                    .disabled(isSavingPhoto)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }

            Section {
                LabeledContent("Name") {
                    TextField("Your name", text: $name)
                        .multilineTextAlignment(.trailing)
                        .textContentType(.name)
                        .submitLabel(.done)
                        .focused($nameFocused)
                        .onSubmit(saveName)
                }
                Button {
                    showingUsername = true
                } label: {
                    LabeledContent("Username") {
                        Text(requests.username.map { "@\($0)" } ?? "Set a username")
                            .foregroundStyle(requests.username == nil ? Color.dbAccent : Color.dbMuted)
                    }
                }
                .tint(.primary)
                if let email = authService.session?.user.email {
                    LabeledContent("Email") {
                        HStack(spacing: 6) {
                            Text(email)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Image(systemName: "lock.fill")
                                .font(.caption)
                                .accessibilityLabel("Private")
                        }
                        .foregroundStyle(Color.dbMuted)
                    }
                }
            } footer: {
                if let error = profile.lastError {
                    Text(error)
                        .foregroundStyle(Color.dbNegative)
                } else {
                    Text("Friends see your name, @username and photo. Your email stays private: only you see it, and nobody can find you by it.")
                }
            }
            .dbCardRow()

            Section {
                SyncStatusRow(isSignedIn: authService.isSignedIn)
                LabeledContent("Signed in with", value: authService.usesSignInWithApple ? "Apple" : "Email")
                Toggle("Let people find me by search", isOn: Binding(
                    get: { requests.discoverable },
                    set: { value in Task { await requests.setDiscoverable(value) } }
                ))
                Button(role: .destructive) {
                    Task { await beginSignOut() }
                } label: {
                    DestructiveLabel(isSigningOut ? "Backing Up…" : "Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                }
                .disabled(isSigningOut)
            } header: {
                SectionLabel("Account")
            }
            .dbCardRow()

            Section {
                Button(role: .destructive) {
                    showingDeleteAccount = true
                } label: {
                    DestructiveLabel("Delete Account", systemImage: "person.crop.circle.badge.xmark")
                }
            } footer: {
                Text("Removes your account and all its data from our servers.")
            }
            .dbCardRow()
        }
        .dbScreenBackground()
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .keyboardDoneButton()
        .onAppear { name = profile.displayName ?? "" }
        .onChange(of: profile.displayName) { _, saved in
            if !nameFocused { name = saved ?? "" }
        }
        .onChange(of: nameFocused) { _, focused in
            if !focused { saveName() }
        }
        .onDisappear(perform: saveName)
        .photosPicker(isPresented: $showingPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                isSavingPhoto = true
                if let data = try? await item.loadTransferable(type: Data.self) {
                    _ = await profile.setPhoto(data)
                }
                isSavingPhoto = false
                photoItem = nil
            }
        }
        .sheet(isPresented: $showingUsername) {
            UsernameSheet()
        }
        .sheet(isPresented: $showingDeleteAccount) {
            DeleteAccountView()
        }
        .alert("Some changes aren't backed up", isPresented: $showingUnsyncedWarning) {
            Button("Try Again") {
                Task { await beginSignOut() }
            }
            Button("Sign Out and Delete", role: .destructive) {
                Task { await finishSignOut() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Signing out removes friends and shared expenses from this iPhone. Changes that haven't synced yet will be lost.")
        }
    }

    /// Backs everything up first; asks before signing out if that didn't fully work.
    private func beginSignOut() async {
        isSigningOut = true
        await SyncCoordinator.syncAll(into: modelContext)
        let status = SyncStatus.shared
        if status.state == .failed || status.pendingChanges > 0 {
            isSigningOut = false
            showingUnsyncedWarning = true
            return
        }
        await finishSignOut()
    }

    private func finishSignOut() async {
        isSigningOut = true
        await authService.signOut()
        AccountOwnership.removeFriendData(in: modelContext)
        SharedBudgetService.shared.clear()
        isSigningOut = false
    }

    private func saveName() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != (profile.displayName ?? "") else { return }
        Task { _ = await profile.setDisplayName(trimmed) }
    }
}
