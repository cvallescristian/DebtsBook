import SwiftUI
import SwiftData

/// A @username field that suggests matching usernames as you type (from 3 characters, at most 5).
struct UsernameField: View {
    @Binding var text: String
    var placeholder = "username"

    @State private var suggestions: [UsernameMatch] = []
    @State private var searched = false
    @State private var searchError: String?
    /// The username just tapped, so its row doesn't reappear under the field.
    @State private var picked: String?
    @State private var service = FriendRequestService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                Text("@")
                    .foregroundStyle(Color.dbMuted)
                TextField(placeholder, text: $text)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .textContentType(.username)
                    .accessibilityLabel("Username")
                if picked != nil && picked == FriendRequestService.normalizedUsername(text) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.dbPositive)
                        .accessibilityLabel("Found")
                }
            }
            if let searchError {
                Text(searchError)
                    .font(.footnote)
                    .foregroundStyle(Color.dbMuted)
                    .padding(.top, 6)
            } else if searched && suggestions.isEmpty && picked != FriendRequestService.normalizedUsername(text) {
                Text("No one found")
                    .font(.footnote)
                    .foregroundStyle(Color.dbMuted)
                    .padding(.top, 6)
            }
            ForEach(suggestions, id: \.self) { match in
                Divider()
                    .padding(.vertical, 6)
                Button {
                    text = match.username
                    picked = match.username
                    suggestions = []
                    searched = false
                } label: {
                    HStack(spacing: 10) {
                        FriendAvatar(name: match.username, size: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("@\(match.username)")
                                .foregroundStyle(Color.dbInk)
                            if match.isConnected {
                                Text("Already connected")
                                    .font(.caption)
                                    .foregroundStyle(Color.dbMuted)
                            }
                        }
                        Spacer()
                        if !match.isConnected && match.username == FriendRequestService.normalizedUsername(text) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Color.dbPositive)
                        }
                    }
                    .opacity(match.isConnected ? 0.5 : 1)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(match.isConnected)
                .accessibilityLabel(match.isConnected ? "@\(match.username), already connected" : "Use @\(match.username)")
            }
        }
        // Waits for a short pause in typing before asking the server; a new keystroke cancels it.
        .task(id: text) {
            let query = FriendRequestService.normalizedUsername(text)
            guard query.count >= 3, query != picked else {
                suggestions = []
                searched = false
                searchError = nil
                return
            }
            picked = nil
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            do {
                let found = try await service.search(query)
                guard !Task.isCancelled else { return }
                suggestions = found
                searchError = nil
            } catch {
                guard !Task.isCancelled else { return }
                suggestions = []
                let text = String(describing: error)
                searchError = text.contains("Too many searches")
                    ? "Too many searches. Try again in a while."
                    : "Search isn't available right now"
            }
            searched = true
        }
    }
}

/// Connect an existing friend: send a request to their @username, or share an invite link instead.
struct ConnectFriendSheet: View {
    let friend: Friend

    @Environment(\.dismiss) private var dismiss
    @State private var username = ""
    @State private var isSending = false
    @State private var showingInviteLink = false
    @State private var showingUsername = false
    @State private var service = FriendRequestService.shared

    var body: some View {
        NavigationStack {
            Form {
                if service.username == nil {
                    Section {
                        Button {
                            showingUsername = true
                        } label: {
                            Label("Set your username first", systemImage: "at")
                        }
                    } footer: {
                        Text("\(friend.name) will see who's asking by your username. Your email is never shared.")
                    }
                    .dbCardRow()
                }

                Section {
                    UsernameField(text: $username, placeholder: "their username")
                } header: {
                    SectionLabel("Send a friend request")
                } footer: {
                    Text("Once \(friend.name) accepts, you both see the same expenses, live.")
                }
                .dbCardRow()

                if let error = service.lastError {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    .dbCardRow()
                }

                Section {
                    Button {
                        showingInviteLink = true
                    } label: {
                        Label("Share an invite link instead", systemImage: "link")
                    }
                } footer: {
                    Text("For friends who don't have the app or a username yet.")
                }
                .dbCardRow()
            }
            .dbScreenBackground()
            .keyboardDoneButton()
            .navigationTitle("Connect \(friend.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
                        send()
                    }
                    .fontWeight(.semibold)
                    .disabled(FriendRequestService.normalizedUsername(username).count < 3 || isSending || service.username == nil)
                }
            }
            .sheet(isPresented: $showingInviteLink) {
                InviteFriendView(friend: friend)
            }
            .sheet(isPresented: $showingUsername) {
                UsernameSheet()
            }
            .onAppear {
                service.lastError = nil
            }
        }
    }

    private func send() {
        isSending = true
        Task {
            let sent = await service.send(to: username, for: friend)
            isSending = false
            if sent {
                dismiss()
            }
        }
    }
}

/// Incoming friend requests: accept as an existing friend (keeps history) or a new one, or decline.
struct FriendRequestsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Friend.name) private var friends: [Friend]
    @Query private var expenses: [Expense]
    @State private var service = FriendRequestService.shared
    @State private var linkTo: [UUID: PersistentIdentifier] = [:]
    @State private var working: UUID?
    @State private var confirming: IncomingFriendRequest?
    @State private var isLoading = true
    @State private var loadFailed = false

    /// Friends you could link a request to: not connected to anyone yet.
    private var unconnected: [Friend] {
        friends.filter { $0.connectionID == nil }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(service.incoming) { request in
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: DBMetrics.rowSpacing) {
                                FriendAvatar(name: request.senderLabel, size: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(request.senderLabel)
                                        .font(.body.weight(.semibold))
                                        .lineLimit(1)
                                    Text("Wants to connect · \(request.created_at.formatted(.relative(presentation: .named)))")
                                        .font(.caption)
                                        .foregroundStyle(Color.dbMuted)
                                }
                            }
                            if !unconnected.isEmpty {
                                Picker("Who is this in your list?", selection: binding(for: request)) {
                                    Text("A new friend").tag(nil as PersistentIdentifier?)
                                    ForEach(unconnected) { friend in
                                        Text(friend.name).tag(friend.persistentModelID as PersistentIdentifier?)
                                    }
                                }
                                .font(.subheadline)
                            }
                            HStack(spacing: 8) {
                                Button {
                                    if historyCount(for: request) > 0 {
                                        confirming = request
                                    } else {
                                        accept(request)
                                    }
                                } label: {
                                    Label("Accept", systemImage: "checkmark")
                                        .labelStyle(.titleAndIcon)
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                                Button {
                                    Task { await service.decline(request) }
                                } label: {
                                    Label("Decline", systemImage: "xmark")
                                        .frame(maxWidth: .infinity)
                                }
                                .dbSecondaryButton()
                            }
                            .controlSize(.large)
                            .disabled(working != nil)
                        }
                        .padding(.vertical, 6)
                    }
                    .dbCardRow()
                }
                if let error = service.lastError {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    .dbCardRow()
                }
                Section {
                    Text("Accepting shares the expenses between you two only. Nothing else in your account is visible to them.")
                        .font(.footnote)
                        .foregroundStyle(Color.dbMuted)
                }
                .listRowBackground(Color.clear)
            }
            .dbScreenBackground()
            .overlay {
                if service.incoming.isEmpty {
                    if isLoading {
                        ProgressView("Loading requests…")
                    } else if loadFailed {
                        ContentUnavailableView {
                            Label("Couldn't load requests", systemImage: "wifi.exclamationmark")
                        } description: {
                            Text("Check your connection and try again.")
                        } actions: {
                            Button("Try Again", systemImage: "arrow.clockwise") {
                                Task { await load() }
                            }
                            .dbSecondaryButton()
                        }
                    } else {
                        ContentUnavailableView("No requests", systemImage: "person.2", description: Text("Friend requests you receive show up here."))
                    }
                }
            }
            .refreshable {
                await load()
            }
            // Always fetch on open: a tapped notification can arrive before the app has loaded it.
            .task(id: AuthService.shared.syncUserID) {
                await load()
            }
            .confirmationDialog(
                "Share your history?",
                isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                titleVisibility: .visible,
                presenting: confirming
            ) { request in
                Button("Share and connect") {
                    accept(request)
                }
                Button("Cancel", role: .cancel) {}
            } message: { request in
                Text(historyMessage(for: request))
            }
            .navigationTitle("Friend requests")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }

    private func load() async {
        let loaded = await service.refresh()
        if AuthService.shared.syncUserID != nil {
            loadFailed = !loaded
            isLoading = false
        }
    }

    private func binding(for request: IncomingFriendRequest) -> Binding<PersistentIdentifier?> {
        Binding {
            linkTo[request.id]
        } set: { value in
            linkTo[request.id] = value
        }
    }

    private func linkedFriend(for request: IncomingFriendRequest) -> Friend? {
        linkTo[request.id].flatMap { id in unconnected.first { $0.persistentModelID == id } }
    }

    /// Expenses that become visible to the sender when linking to an existing friend.
    private func historyCount(for request: IncomingFriendRequest) -> Int {
        guard let friend = linkedFriend(for: request) else { return 0 }
        return expenses.filter { $0.friend?.persistentModelID == friend.persistentModelID }.count
    }

    private func historyMessage(for request: IncomingFriendRequest) -> String {
        let name = linkedFriend(for: request)?.name ?? "this friend"
        let count = historyCount(for: request)
        let expensesText = count == 1 ? "1 expense" : "\(count) expenses"
        return "Your \(expensesText) with \(name) will be shared with \(request.senderLabel). Only do this if they're the same person."
    }

    private func accept(_ request: IncomingFriendRequest) {
        working = request.id
        let existing = linkedFriend(for: request)
        Task {
            _ = await service.accept(request, as: existing, context: modelContext)
            working = nil
            if service.incoming.isEmpty {
                dismiss()
            }
        }
    }
}

/// Choose the @username friends can find you by (exact match only, never listed).
struct UsernameSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var service = FriendRequestService.shared
    @State private var name = ""
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 2) {
                        Text("@")
                            .foregroundStyle(Color.dbMuted)
                        TextField("username", text: $name)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(.username)
                    }
                } header: {
                    SectionLabel("Your username")
                } footer: {
                    Text("3 to 20 letters, numbers or underscores. Friends find you by it to send a request. Your email is never shown.")
                }
                .dbCardRow()

                if let error = service.lastError {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    .dbCardRow()
                }

                if service.username != nil {
                    Section {
                        Toggle("Let people find me by search", isOn: Binding(
                            get: { service.discoverable },
                            set: { value in Task { await service.setDiscoverable(value) } }
                        ))
                    } footer: {
                        Text("When off, people can still add you by typing your full username.")
                    }
                    .dbCardRow()

                    Section {
                        Button(role: .destructive) {
                            save(nil)
                        } label: {
                            DestructiveLabel("Remove username", systemImage: "trash")
                        }
                    }
                    .dbCardRow()
                }
            }
            .dbScreenBackground()
            .keyboardDoneButton()
            .navigationTitle("Username")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save(name)
                    }
                    .fontWeight(.semibold)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || isSaving)
                }
            }
            .onAppear {
                service.lastError = nil
                name = service.username ?? ""
            }
        }
    }

    private func save(_ value: String?) {
        isSaving = true
        Task {
            let saved = await service.setUsername(value)
            isSaving = false
            if saved {
                dismiss()
            }
        }
    }
}
