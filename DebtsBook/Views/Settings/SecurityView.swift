import SwiftUI
import UIKit

/// Face ID lock settings (device-only).
enum AppLock {
    static let requireFaceIDKey = "requireFaceID"
    static let delayKey = "lockDelaySeconds"
    static let hideInSwitcherKey = "hideInAppSwitcher"

    /// Seconds in the background before Face ID is asked again.
    static let delayOptions: [(seconds: Int, label: String)] = [
        (0, "Immediately"),
        (60, "After 1 minute"),
        (300, "After 5 minutes"),
        (900, "After 15 minutes"),
    ]

    static func label(forDelay seconds: Int) -> String {
        delayOptions.first { $0.seconds == seconds }?.label ?? "Immediately"
    }

    /// Whether coming back to the app should ask for Face ID again.
    static func shouldLock(backgroundedAt: Date?, now: Date, delaySeconds: Int) -> Bool {
        guard let backgroundedAt else { return delaySeconds == 0 }
        return now.timeIntervalSince(backgroundedAt) >= TimeInterval(delaySeconds)
    }
}

struct SecurityView: View {
    @AppStorage(AppLock.requireFaceIDKey) private var requireFaceID = false
    @AppStorage(AppLock.delayKey) private var lockDelay = 0
    @AppStorage(AppLock.hideInSwitcherKey) private var hideInSwitcher = true

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $requireFaceID) {
                    SettingsRowLabel(title: "Require Face ID", systemImage: "faceid", colorName: "green")
                }
                .accessibilityIdentifier("requireFaceIDToggle")
            } header: {
                SectionLabel("App Lock")
            } footer: {
                Text("Your iPhone passcode works too if Face ID doesn't.")
            }
            .dbCardRow()

            if requireFaceID {
                Section {
                    Picker("Lock", selection: $lockDelay) {
                        ForEach(AppLock.delayOptions, id: \.seconds) { option in
                            Text(option.label).tag(option.seconds)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    SectionLabel("Lock")
                } footer: {
                    Text("How long DebtsBook can be in the background before it asks for Face ID again.")
                }
                .dbCardRow()
            }

            Section {
                Toggle(isOn: $hideInSwitcher) {
                    SettingsRowLabel(title: "Hide in app switcher", caption: "Covers your balances when you switch apps", systemImage: "eye.slash.fill", colorName: "indigo")
                }
            } header: {
                SectionLabel("Privacy")
            }
            .dbCardRow()
        }
        .dbScreenBackground()
        .navigationTitle("Security")
        .navigationBarTitleDisplayMode(.inline)
        .animation(.default, value: requireFaceID)
    }
}

/// What the app switcher shows instead of your balances: the brand screen with the app icon.
struct PrivacyCoverView: View {
    var body: some View {
        ZStack {
            Color.dbBrand.ignoresSafeArea()
            VStack(spacing: 12) {
                Image(systemName: "wallet.bifold.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(Color.dbBrand)
                    .frame(width: 88, height: 88)
                    .background(.white, in: RoundedRectangle.dbTile(size: 88))
                Text("DebtsBook")
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(.white)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Puts `PrivacyCoverView` in its own window above everything (sheets included) while the app
/// isn't active, so the app switcher snapshot never shows amounts.
@MainActor
final class PrivacyShield {
    static let shared = PrivacyShield()
    private var window: UIWindow?

    func show() {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let cover = UIWindow(windowScene: scene)
        cover.rootViewController = UIHostingController(rootView: PrivacyCoverView())
        cover.windowLevel = .alert + 1
        cover.isHidden = false
        window = cover
    }

    func hide() {
        window?.isHidden = true
        window = nil
    }
}
