import SwiftUI

/// Setup steps for the Shortcuts automation that feeds LogApplePayPaymentIntent.
/// Apps can't create personal automations themselves, so the user does this once.
/// Shortcuts' UI changes between iOS versions, so the full per-version guide lives on the
/// web (docs/apple-pay) where it can be fixed without an app release.
struct ApplePayImportView: View {

    static let guideURL = URL(string: "https://cvallescristian.github.io/DebtsBook/apple-pay/")!

    private let iOSMajor = ApplePaySetupGuide.currentIOSMajor()
    private var steps: [String] { ApplePaySetupGuide.steps(iOSMajor: iOSMajor) }
    @State private var copied = false

    /// Read when the screen opens and when coming back from Shortcuts or a payment.
    @State private var status = ApplePayCaptureStatus.load()
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsSteps = false
    @State private var autoLogged = AutoLogRules.trusted()

    var body: some View {
        Form {
            statusSection
            if !autoLogged.isEmpty {
                autoLogSection
            }
            if let problem = status.problem {
                fixSection(problem)
            } else if status.state() == .quiet {
                troubleshootingSection
            }
            if status.state() == .notSetUp {
                Section {
                    Text("Each Apple Pay payment you make is added to Expenses › Pending, ready to log or dismiss.")
                }
                .dbCardRow()
                stepsSection
            } else {
                Section {
                    DisclosureGroup("Setup steps", isExpanded: $showsSteps) {
                        stepRows
                    }
                    .accessibilityIdentifier("applePaySetupSteps")
                }
                .dbCardRow()
            }
            Section {
                Text("Test with a real Apple Pay payment: the ▶︎ button in Shortcuts runs without one, so nothing is saved. Only Apple Pay payments are captured, not physical cards or bank transfers. Payments stay on this device and are never uploaded.")
                    .font(.footnote)
                    .foregroundStyle(Color.dbMuted)
            }
            .dbCardRow()
        }
        .dbScreenBackground()
        .navigationTitle("Apple Pay Import")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                status = ApplePayCaptureStatus.load()
            }
        }
    }

    private func fixSection(_ problem: ApplePayCaptureStatus.Problem) -> some View {
        Section {
            numberedRows(ApplePaySetupGuide.fixSteps(for: problem, iOSMajor: iOSMajor))
            Button("Open Shortcuts", systemImage: "arrow.up.forward.app") {
                openShortcuts()
            }
        } header: {
            SectionLabel("How to fix it")
        } footer: {
            if problem == .amountMissing {
                Text("Tapped ▶︎ in Shortcuts to test? That runs without a payment, so you can ignore this.")
            }
        }
        .dbCardRow()
    }

    /// Shops logged without review; offered in To review once a shop is always logged the same way.
    private var autoLogSection: some View {
        Section {
            ForEach(autoLogged.sorted { $0.value.localizedCaseInsensitiveCompare($1.value) == .orderedAscending }, id: \.key) { entry in
                let merchant = entry.value
                HStack {
                    Label(merchant, systemImage: "bolt.fill")
                    Spacer()
                    Button(role: .destructive) {
                        AutoLogRules.stopTrusting(merchant)
                        autoLogged = AutoLogRules.trusted()
                    } label: {
                        DestructiveLabel("Stop", systemImage: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("stopAutoLog")
                }
            }
        } header: {
            SectionLabel("Logged automatically")
        } footer: {
            Text("Payments from these shops are logged the way you usually log them, and show in To review for a few days with Undo.")
        }
        .dbCardRow()
    }

    private var statusSection: some View {
        Section {
            HStack(spacing: DBMetrics.rowSpacing) {
                Image(systemName: statusIcon)
                    .font(.title2)
                    .foregroundStyle(statusColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusTitle)
                        .font(.headline)
                        .accessibilityIdentifier("applePayStatusTitle")
                    Text(statusDetail)
                        .font(.footnote)
                        .foregroundStyle(Color.dbMuted)
                }
            }
        } header: {
            SectionLabel("Status")
        }
        .dbCardRow()
    }

    private var statusIcon: String {
        if status.problem != nil { return "exclamationmark.triangle.fill" }
        return switch status.state() {
        case .notSetUp: "circle.dashed"
        case .working: "checkmark.circle.fill"
        case .quiet: "exclamationmark.circle.fill"
        }
    }

    private var statusColor: Color {
        if status.problem != nil { return .orange }
        return switch status.state() {
        case .notSetUp: .dbMuted
        case .working: .dbPositive
        case .quiet: .orange
        }
    }

    private var statusTitle: String {
        if status.problem != nil { return "Needs a quick fix" }
        return switch status.state() {
        case .notSetUp: "Not set up yet"
        case .working: "Working"
        case .quiet: "No payments lately"
        }
    }

    private var statusDetail: String {
        if let problem = status.problem {
            return ApplePaySetupGuide.explanation(for: problem)
        }
        guard let date = status.lastDate else {
            return "Follow the steps below, then pay with Apple Pay. Your first payment shows up here."
        }
        let when = date.formatted(.relative(presentation: .named))
        let merchant = status.lastMerchant ?? "Apple Pay"
        return "Last payment captured: \(merchant), \(when)."
    }

    private var troubleshootingSection: some View {
        Section {
            ForEach(Self.troubleshooting, id: \.self) { tip in
                Label(tip, systemImage: "checkmark.circle")
            }
            Button("Open Shortcuts", systemImage: "arrow.up.forward.app") {
                openShortcuts()
            }
        } header: {
            SectionLabel("Paid with Apple Pay but don't see it?")
        }
        .dbCardRow()
    }

    static let troubleshooting = [
        "In Shortcuts › Automation, check the automation is still there and turned on.",
        "It should run immediately, with Notify off. iOS updates can change this.",
        "Low Power Mode and low battery can delay or skip automations.",
        "Open the automation's history to see if it ran or showed an error.",
    ]

    private var stepsSection: some View {
        Section {
            stepRows
        } header: {
            SectionLabel("Set Up Once")
        } footer: {
            Text("The full guide has step-by-step instructions for your iOS version.")
        }
        .dbCardRow()
    }

    @ViewBuilder
    private var stepRows: some View {
        ApplePaySetupDemoView(iOSMajor: iOSMajor)
        if ApplePaySetupGuide.usesDescribeBox(iOSMajor: iOSMajor) {
            VStack(alignment: .leading, spacing: 10) {
                Text(ApplePaySetupGuide.describeSentence)
                    .font(.callout)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color.dbBackground, in: RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous))
                    .accessibilityIdentifier("applePayDescribeSentence")
                Button(copied ? "Copied" : "Copy Sentence", systemImage: copied ? "checkmark" : "doc.on.doc") {
                    UIPasteboard.general.string = ApplePaySetupGuide.describeSentence
                    copied = true
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("applePayCopySentence")
            }
            .padding(.vertical, 4)
        }
        numberedRows(steps)
        Link(destination: Self.guideURL) {
            Label("Open Full Guide", systemImage: "safari")
        }
        Button("Open Shortcuts", systemImage: "arrow.up.forward.app") {
            openShortcuts()
        }
    }

    private func numberedRows(_ steps: [String]) -> some View {
        ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
            Label {
                Text(step)
            } icon: {
                Text("\(index + 1)")
                    .font(.headline)
                    .foregroundStyle(.tint)
            }
        }
    }

    private func openShortcuts() {
        if let url = URL(string: "shortcuts://") {
            UIApplication.shared.open(url)
        }
    }
}

#Preview {
    NavigationStack {
        ApplePayImportView()
    }
}
