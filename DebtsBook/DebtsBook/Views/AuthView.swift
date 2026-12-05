import SwiftUI
import AuthenticationServices

struct AuthView: View {

    @State private var email: String = ""
    @State private var isSending = false
    @State private var linkSent = false
    @State private var errorMessage: String?
    @State private var code: String = ""
    @State private var isVerifyingCode = false
    @Environment(\.colorScheme) private var colorScheme
    private var authService = AuthService.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                IconTile(systemName: "icloud.fill")

                VStack(alignment: .leading, spacing: 8) {
                    Text("Back up and share")
                        .font(.largeTitle.weight(.heavy))
                    Text("Sign in to keep your data safe, use it on any iPhone and split expenses with friends.")
                        .foregroundStyle(Color.dbMuted)
                }

                VStack(alignment: .leading, spacing: 8) {
                    benefit("Automatic backup")
                    benefit("Friends, shared expenses and budgets")
                    benefit("Your email is never shown to anyone")
                }
                .padding(DBMetrics.cardPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))

                if linkSent {
                    codeEntry
                } else {
                    signInOptions
                }
            }
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneButton()
        .presentationBackground(Color.dbBackground)
    }

    private func benefit(_ text: String) -> some View {
        Label {
            Text(text)
                .font(.subheadline)
        } icon: {
            Image(systemName: "checkmark")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.dbPositive)
        }
    }

    private var signInOptions: some View {
        VStack(spacing: 12) {
            SignInWithAppleButton(.signIn) { request in
                authService.prepareAppleRequest(request)
            } onCompletion: { result in
                Task {
                    await authService.completeAppleSignIn(result)
                    errorMessage = authService.lastError
                }
            }
            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
            .frame(height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .id(colorScheme)

            HStack(spacing: 10) {
                Rectangle().fill(Color.dbSeparator).frame(height: 1)
                Text("or with email")
                    .font(.footnote)
                    .foregroundStyle(Color.dbMuted)
                    .fixedSize()
                Rectangle().fill(Color.dbSeparator).frame(height: 1)
            }
            .accessibilityElement(children: .combine)

            TextField("you@example.com", text: $email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .accessibilityLabel("Email")
                .authFieldStyle(inset: false)

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.dbNegative)
                    .multilineTextAlignment(.center)
            }

            Button {
                sendLink()
            } label: {
                Group {
                    if isSending {
                        ProgressView()
                    } else {
                        Label("Send Code", systemImage: "paperplane.fill")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(email.isEmpty || isSending)
        }
    }

    private var codeEntry: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("We sent an 8-digit code to \(email). Enter it here, or tap the link in the email.")
                .font(.subheadline)
                .foregroundStyle(Color.dbMuted)

            TextField("8-digit code", text: $code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .multilineTextAlignment(.center)
                .font(.title2.weight(.heavy).monospacedDigit())
                .authFieldStyle(inset: false)

            if let callbackError = authService.lastError {
                Text(callbackError)
                    .font(.footnote)
                    .foregroundStyle(.dbNegative)
            }

            Button {
                verifyCode()
            } label: {
                Group {
                    if isVerifyingCode {
                        ProgressView()
                    } else {
                        Label("Verify Code", systemImage: "checkmark.circle")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(code.isEmpty || isVerifyingCode)

            Button("Use a different email", systemImage: "arrow.uturn.backward") {
                linkSent = false
                code = ""
            }
            .dbSecondaryButton()
            .frame(maxWidth: .infinity)
        }
    }

    private func verifyCode() {
        isVerifyingCode = true
        Task {
            await authService.verifyOTP(email: email, code: code.trimmingCharacters(in: .whitespacesAndNewlines))
            isVerifyingCode = false
        }
    }

    private func sendLink() {
        errorMessage = nil
        isSending = true
        Task {
            await authService.signInWithMagicLink(email: email)
            isSending = false
            if let error = authService.lastError {
                errorMessage = error
            } else {
                linkSent = true
            }
        }
    }
}


#Preview {
    AuthView()
}
