import SwiftUI
import SwiftData
import AuthenticationServices

/// In-app account deletion (App Store guideline 5.1.1(v)). Accounts using Sign in with Apple
/// confirm with Apple once more, which provides the code needed to revoke their Apple login.
struct DeleteAccountView: View {

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var isDeleting = false
    @State private var errorMessage: String?
    @State private var confirmText = ""
    @State private var exportURL: URL?
    @State private var showingExport = false
    private var authService = AuthService.shared

    /// Typing DELETE is the confirmation: deleting can't be undone.
    private var isConfirmed: Bool {
        confirmText.trimmingCharacters(in: .whitespaces).uppercased() == "DELETE"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    IconTile(systemName: "person.crop.circle.badge.xmark", color: .dbNegative)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Delete your account?")
                            .font(.title.weight(.heavy))
                        Text("This can't be undone. Export your data first if you want a copy.")
                            .foregroundStyle(Color.dbMuted)
                    }

                    VStack(spacing: 0) {
                        consequence("Your backup on our servers: friends, expenses, budgets and activity", isKept: false)
                        Divider()
                        consequence("Your connections, shared budgets, photo and username", isKept: false)
                        Divider()
                        consequence("Everything on this iPhone", isKept: false)
                        Divider()
                        consequence("Your friends keep their own copy of what you shared", isKept: true)
                    }
                    .padding(.horizontal, DBMetrics.cardPadding)
                    .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))

                    Button {
                        exportURL = try? BackupService.exportData(context: modelContext)
                        showingExport = exportURL != nil
                    } label: {
                        Label("Export My Data First", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .dbSecondaryButton()
                    .controlSize(.large)
                    .disabled(isDeleting)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Type **DELETE** to confirm")
                            .font(.subheadline)
                            .foregroundStyle(Color.dbMuted)
                        TextField("DELETE", text: $confirmText)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.body.weight(.bold))
                            .accessibilityLabel("Type DELETE to confirm")
                            .accessibilityIdentifier("deleteConfirmField")
                            .authFieldStyle(inset: false)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.dbNegative)
                    }

                    deleteAction
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.dbBackground)
            .keyboardDoneButton()
            .navigationTitle("Delete Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") {
                        dismiss()
                    }
                    .labelStyle(.titleAndIcon)
                    .disabled(isDeleting)
                }
            }
            .sheet(isPresented: $showingExport, onDismiss: cleanupExport) {
                if let exportURL {
                    ShareSheet(activityItems: [exportURL])
                }
            }
            .interactiveDismissDisabled(isDeleting)
        }
        .presentationBackground(Color.dbBackground)
    }

    private func consequence(_ text: String, isKept: Bool) -> some View {
        HStack(alignment: .top, spacing: DBMetrics.rowSpacing) {
            Image(systemName: isKept ? "checkmark" : "xmark")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(isKept ? Color.dbPositive : Color.dbNegative)
                .frame(width: 20)
                .accessibilityLabel(isKept ? "Kept" : "Deleted")
            Text(text)
                .font(.subheadline)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var deleteAction: some View {
        if isDeleting {
            HStack(spacing: 10) {
                ProgressView()
                Text("Deleting your account…")
            }
            .frame(maxWidth: .infinity)
        } else if authService.usesSignInWithApple {
            VStack(spacing: 6) {
                SignInWithAppleButton(.continue) { request in
                    request.requestedScopes = []
                } onCompletion: { result in
                    handleApple(result)
                }
                .frame(height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .disabled(!isConfirmed)
                .opacity(isConfirmed ? 1 : 0.4)
                Text("Confirm with Apple to delete your account.")
                    .font(.footnote)
                    .foregroundStyle(Color.dbMuted)
            }
        } else {
            Button(role: .destructive) {
                isDeleting = true
                Task {
                    if await deleteAccount(appleAuthorizationCode: nil) {
                        dismiss()
                    }
                    isDeleting = false
                }
            } label: {
                Label("Delete Account", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.dbDestructive)
            .controlSize(.large)
            .disabled(!isConfirmed)
            .accessibilityIdentifier("deleteAccountButton")
        }
    }

    private func cleanupExport() {
        if let exportURL {
            try? FileManager.default.removeItem(at: exportURL)
        }
        exportURL = nil
    }

    private func handleApple(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let codeData = credential.authorizationCode,
                  let code = String(data: codeData, encoding: .utf8) else {
                errorMessage = "Couldn't confirm with Apple. Please try again."
                return
            }
            isDeleting = true
            Task {
                if await deleteAccount(appleAuthorizationCode: code) {
                    dismiss()
                }
                isDeleting = false
            }
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Returns whether the account was deleted; on failure the error shows on this screen.
    private func deleteAccount(appleAuthorizationCode: String?) async -> Bool {
        errorMessage = nil
        do {
            try await authService.deleteAccount(appleAuthorizationCode: appleAuthorizationCode)
            AccountOwnership.eraseLocalData(in: modelContext)
            AccountOwnership.owner = nil
            return true
        } catch {
            errorMessage = "Couldn't delete your account. Check your connection and try again."
            return false
        }
    }
}

#Preview {
    DeleteAccountView()
        .modelContainer(PreviewSampleData.container)
}
