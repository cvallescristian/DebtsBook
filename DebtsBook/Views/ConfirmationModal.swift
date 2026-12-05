import SwiftUI

private struct ConfirmationModal: View {

    let title: String
    let message: String
    let confirmLabel: String
    let confirmIcon: String
    let successMessage: String
    let isDestructive: Bool
    let onConfirm: (() -> Void)?
    let onConfirmAsync: (() async -> Bool)?

    @State private var showingSuccess = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var successIconSize: CGFloat = 44
    @Environment(\.dismiss) private var dismiss
    /// The sheet fits its content, so large text sizes grow it instead of cutting it off.
    @State private var contentHeight: CGFloat = 230

    var body: some View {
        ScrollView {
            content
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    contentHeight = height
                }
        }
        // Scrolls only when the content is taller than the screen allows.
        .scrollBounceBehavior(.basedOnSize)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.35, dampingFraction: 0.8), value: showingSuccess)
        .presentationDetents([.height(contentHeight)])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(showingSuccess)
    }

    @ViewBuilder
    private var content: some View {
        Group {
            if showingSuccess {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: successIconSize))
                        .foregroundColor(.dbPositive)
                    Text(successMessage)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 60)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
            } else {
                VStack(spacing: 24) {
                    VStack(spacing: 8) {
                        Text(title)
                            .font(.headline)
                            .multilineTextAlignment(.center)
                        Text(message)
                            .font(.subheadline)
                            .foregroundStyle(Color.dbMuted)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 24)
                    .padding(.horizontal)

                    VStack(spacing: 8) {
                        Button(role: isDestructive ? .destructive : nil) {
                            confirmTapped()
                        } label: {
                            Label(confirmLabel, systemImage: confirmIcon)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(isDestructive ? .dbDestructive : .dbAccent)
                        .controlSize(.large)
                        .frame(maxWidth: .infinity)

                        Button("Cancel", systemImage: "xmark") {
                            dismiss()
                        }
                        .dbSecondaryButton()
                        .controlSize(.large)
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal)
                    .padding(.bottom)
                }
            }
        }
    }

    private func confirmTapped() {
        if let onConfirmAsync {
            Task {
                let succeeded = await onConfirmAsync()
                if succeeded {
                    showSuccessThenDismiss()
                } else {
                    dismiss()
                }
            }
        } else {
            onConfirm?()
            showSuccessThenDismiss()
        }
    }

    private func showSuccessThenDismiss() {
        showingSuccess = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
            dismiss()
        }
    }
}

extension View {
    func confirmationModal(
        isPresented: Binding<Bool>,
        title: String,
        message: String,
        confirmLabel: String = "Confirm",
        confirmIcon: String? = nil,
        successMessage: String,
        isDestructive: Bool = true,
        onConfirm: @escaping () -> Void,
        onDismiss: (() -> Void)? = nil
    ) -> some View {
        sheet(isPresented: isPresented, onDismiss: onDismiss) {
            ConfirmationModal(title: title, message: message, confirmLabel: confirmLabel, confirmIcon: confirmIcon ?? (isDestructive ? "trash" : "checkmark"), successMessage: successMessage, isDestructive: isDestructive, onConfirm: onConfirm, onConfirmAsync: nil)
        }
    }

    /// Variant for confirmations whose action can fail (e.g. a network call). Success is only
    /// shown when the closure returns `true`; on `false` the sheet dismisses silently so the
    /// caller can surface the failure itself instead of falsely reporting success.
    func confirmationModal(
        isPresented: Binding<Bool>,
        title: String,
        message: String,
        confirmLabel: String = "Confirm",
        confirmIcon: String? = nil,
        successMessage: String,
        isDestructive: Bool = true,
        onConfirm: @escaping () async -> Bool,
        onDismiss: (() -> Void)? = nil
    ) -> some View {
        sheet(isPresented: isPresented, onDismiss: onDismiss) {
            ConfirmationModal(title: title, message: message, confirmLabel: confirmLabel, confirmIcon: confirmIcon ?? (isDestructive ? "trash" : "checkmark"), successMessage: successMessage, isDestructive: isDestructive, onConfirm: nil, onConfirmAsync: onConfirm)
        }
    }
}


#Preview {
    Color.clear
        .confirmationModal(isPresented: .constant(true), title: "Delete all expenses?", message: "This action cannot be undone.", confirmLabel: "Delete All Expenses", successMessage: "All expenses deleted") {}
}
