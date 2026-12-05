import SwiftUI
import LocalAuthentication

struct LockScreenView: View {

    let onUnlock: () -> Void

    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            Color.dbBrand.ignoresSafeArea()
            VStack(spacing: 18) {
                Spacer()
                Image(systemName: "wallet.bifold.fill")
                    .font(.system(size: 50, weight: .semibold))
                    .foregroundStyle(Color.dbBrand)
                    .frame(width: 96, height: 96)
                    .background(.white, in: RoundedRectangle.dbTile(size: 96))
                    .accessibilityHidden(true)
                Text("DebtsBook is locked")
                    .font(.title.weight(.heavy))
                    .multilineTextAlignment(.center)
                Text(errorMessage ?? "Your balances stay hidden until you unlock.")
                    .font(.body)
                    .opacity(0.9)
                    .multilineTextAlignment(.center)
                Spacer()
                Button {
                    authenticate()
                } label: {
                    Label("Unlock with Face ID", systemImage: "faceid")
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(Color.dbBrand)
                }
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .controlSize(.large)
                Text("Face ID not working? Your iPhone passcode works too.")
                    .font(.footnote)
                    .opacity(0.85)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.white)
            .padding(28)
        }
        .task {
            authenticate()
        }
    }

    private func authenticate() {
        let context = LAContext()
        var evaluationError: NSError?

        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &evaluationError) else {
            errorMessage = evaluationError?.localizedDescription ?? "Authentication is not available on this device."
            return
        }

        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock DebtsBook") { success, error in
            DispatchQueue.main.async {
                if success {
                    onUnlock()
                } else {
                    errorMessage = error?.localizedDescription
                }
            }
        }
    }
}


#Preview {
    LockScreenView(onUnlock: {})
}
