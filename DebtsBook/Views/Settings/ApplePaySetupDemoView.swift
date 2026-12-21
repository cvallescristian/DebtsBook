import SwiftUI

/// A short looping animation of the Shortcuts setup, with pause and step buttons.
/// Drawn in SwiftUI rather than a GIF, so it stays sharp and follows dark mode, the accent and the
/// steps for this iOS version. It doesn't play by itself with Reduce Motion or in UI tests.
struct ApplePaySetupDemoView: View {

    @State private var demo: ApplePaySetupDemo
    /// nil until someone taps play, pause or a step button.
    @State private var playChoice: Bool?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let iOSMajor: Int

    init(iOSMajor: Int) {
        self.iOSMajor = iOSMajor
        _demo = State(initialValue: ApplePaySetupDemo(iOSMajor: iOSMajor))
    }

    private var isPlaying: Bool {
        playChoice ?? (!reduceMotion && !TestModelContainer.isUITesting)
    }

    var body: some View {
        VStack(spacing: DBMetrics.rowSpacing) {
            ApplePaySetupDemoScreen(scene: demo.scene, beat: demo.beat, iOSMajor: iOSMajor)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Animation of the setup in Shortcuts")
                .accessibilityAddTraits(.isImage)
            HStack {
                stepButton("Previous step", systemImage: "chevron.left", offset: -1)
                    .accessibilityIdentifier("applePayDemoPrevious")
                Spacer(minLength: 8)
                caption
                Spacer(minLength: 8)
                Button(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill") {
                    playChoice = !isPlaying
                }
                .accessibilityIdentifier("applePayDemoPlay")
                stepButton("Next step", systemImage: "chevron.right", offset: 1)
                    .accessibilityIdentifier("applePayDemoNext")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .imageScale(.large)
        }
        .padding(.vertical, 4)
        .onAppear {
            if !isPlaying && playChoice == nil {
                demo.showResult()
            }
        }
        .task(id: isPlaying) {
            guard isPlaying else { return }
            while true {
                do {
                    try await Task.sleep(for: demo.isAtResult ? .seconds(1.8) : .seconds(0.8))
                } catch {
                    return
                }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                    demo.advance()
                }
            }
        }
    }

    /// Every caption takes part in the layout, so the row keeps its height as they change.
    private var caption: some View {
        ZStack {
            ForEach(demo.scenes, id: \.self) { scene in
                Text(scene.caption).hidden()
            }
            Text(demo.scene.caption)
                .contentTransition(.opacity)
                .accessibilityLabel("Step \(demo.index + 1) of \(demo.scenes.count): \(demo.scene.caption)")
                .accessibilityIdentifier("applePayDemoCaption")
        }
        .font(.subheadline.weight(.semibold))
        .multilineTextAlignment(.center)
        .overlay(alignment: .top) {
            Text("Step \(demo.index + 1) of \(demo.scenes.count)")
                .font(.caption)
                .foregroundStyle(Color.dbMuted)
                .fixedSize()
                .alignmentGuide(.top) { $0[.bottom] + 2 }
                .accessibilityHidden(true)
        }
        .padding(.top, 18)
    }

    private func stepButton(_ title: String, systemImage: String, offset: Int) -> some View {
        Button(title, systemImage: systemImage) {
            playChoice = false
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                demo.step(by: offset)
            }
        }
    }
}

/// One frame of the animation: a simplified Shortcuts screen. Text has a fixed size because this is
/// a picture; the steps under it carry the same words and follow Dynamic Type.
struct ApplePaySetupDemoScreen: View {

    let scene: ApplePaySetupDemo.Scene
    let beat: Int
    let iOSMajor: Int

    static let height: CGFloat = 196

    private var usesDescribeBox: Bool { ApplePaySetupGuide.usesDescribeBox(iOSMajor: iOSMajor) }

    var body: some View {
        VStack(spacing: 8) {
            header
            content
                .id(scene)
                .transition(.opacity)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .font(.footnote)
        .foregroundStyle(Color.dbInk)
        .background(Color.dbBackground, in: RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous))
        .dynamicTypeSize(.large)
    }

    // MARK: Header

    private var header: some View {
        Text(title)
            .fontWeight(.semibold)
            .frame(maxWidth: .infinity)
            .frame(height: 28)
            .overlay(alignment: .trailing) { headerButton }
    }

    private var title: String {
        switch scene {
        case .copySentence: "DebtsBook"
        case .describe: beat < 2 ? "Automation" : "New Automation"
        case .chooseTransaction: beat < 2 ? "Automation" : "New Automation"
        case .selectCards: "Transaction"
        case .pickShortcut: "Choose a shortcut"
        case .addAction, .linkFields: "Log Apple Pay Payment"
        case .turnOn: "When Any Card is tapped"
        case .done: beat < 2 ? "Log Apple Pay Payment" : "Automation"
        }
    }

    @ViewBuilder
    private var headerButton: some View {
        switch scene {
        case .describe where beat < 2, .chooseTransaction where beat < 2:
            Image(systemName: "plus")
                .fontWeight(.semibold)
                .foregroundStyle(Color.dbAccent)
                .frame(width: 28, height: 28)
                .background(Color.dbSurface, in: Circle())
                .demoTap(beat == 1)
        case .selectCards:
            headerText("Next").demoTap(beat == 5)
        case .done where beat < 2:
            headerText("Done").demoTap(beat == 1)
        default:
            EmptyView()
        }
    }

    private func headerText(_ text: String) -> some View {
        Text(text)
            .fontWeight(.semibold)
            .foregroundStyle(Color.dbAccent)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Color.dbSurface, in: Capsule())
    }

    // MARK: Scenes

    @ViewBuilder
    private var content: some View {
        switch scene {
        case .copySentence: copySentence
        case .describe: describe
        case .pickShortcut: pickShortcut
        case .chooseTransaction: chooseTransaction
        case .selectCards: selectCards
        case .addAction: addAction
        case .linkFields: linkFields
        case .turnOn: turnOn
        case .done: done
        }
    }

    private var copySentence: some View {
        VStack(alignment: .leading, spacing: 10) {
            block { Text(ApplePaySetupGuide.describeSentence) }
            Label(beat < 2 ? "Copy Sentence" : "Copied", systemImage: beat < 2 ? "doc.on.doc" : "checkmark")
                .fontWeight(.semibold)
                .foregroundStyle(Color.dbAccent)
                .padding(.horizontal, 12)
                .demoTap(beat == 1)
        }
    }

    @ViewBuilder
    private var describe: some View {
        if beat < 2 {
            emptyAutomations
        } else {
            block {
                ZStack(alignment: .topLeading) {
                    Text(ApplePaySetupGuide.describeSentence).opacity(beat == 4 ? 1 : 0)
                    Text("Describe a shortcut")
                        .foregroundStyle(Color.dbMuted)
                        .opacity(beat == 4 ? 0 : 1)
                }
            }
            .demoTap(beat == 3, label: "Paste")
        }
    }

    private var pickShortcut: some View {
        VStack(spacing: 6) {
            row("Ask Each Time", systemImage: "questionmark.circle")
            row("Log Apple Pay Payment", systemImage: "creditcard.fill", isTicked: beat == 2)
                .demoTap(beat == 1)
        }
    }

    @ViewBuilder
    private var chooseTransaction: some View {
        if beat < 2 {
            emptyAutomations
        } else {
            VStack(spacing: 6) {
                row("Time of Day", systemImage: "clock")
                row("Alarm", systemImage: "alarm")
                row("Transaction", systemImage: "creditcard.fill")
                    .demoTap(beat == 3)
            }
        }
    }

    private var selectCards: some View {
        VStack(spacing: 6) {
            row("All your cards", systemImage: "creditcard.fill", isTicked: beat >= 2)
                .demoTap(beat == 1)
            row("Any Category", systemImage: "tag", isTicked: true)
            row("Run Immediately", systemImage: "bolt.fill", isTicked: beat >= 4)
                .demoTap(beat == 3)
        }
    }

    @ViewBuilder
    private var addAction: some View {
        if beat < 2 {
            row("New Blank Automation", systemImage: "plus.square")
                .demoTap(beat == 1)
        } else if beat < 4 {
            VStack(spacing: 6) {
                row("DebtsBook", systemImage: "magnifyingglass")
                row("Log Apple Pay Payment", systemImage: "creditcard.fill")
                    .demoTap(beat == 3)
            }
        } else {
            actionBlock(amount: nil, merchant: nil, card: nil)
        }
    }

    /// The step people miss: picking the payment isn't enough, its bubble needs a second tap.
    private var linkFields: some View {
        let source = usesDescribeBox ? "Transaction" : "Shortcut Input"
        return VStack(alignment: .leading, spacing: 10) {
            actionBlock(
                amount: beat < 2 ? nil : (beat < 5 ? source : "Amount"),
                merchant: beat == 6 ? "Merchant" : nil,
                card: beat == 6 ? "Card or Pass" : nil,
                tapsAmount: beat == 1 || beat == 3
            )
            if beat == 4 {
                HStack(spacing: 6) {
                    ForEach(["Amount", "Merchant", "Card or Pass"], id: \.self) { name in
                        Text(name)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.dbSurface, in: Capsule())
                            .demoTap(name == "Amount")
                    }
                }
                .transition(.opacity)
            }
        }
    }

    private var turnOn: some View {
        VStack(spacing: 6) {
            switchRow("Automation", isOn: beat >= 2)
                .demoTap(beat == 1, alignment: .trailing)
            switchRow("Notify", isOn: beat < 4)
                .demoTap(beat == 3, alignment: .trailing)
        }
    }

    @ViewBuilder
    private var done: some View {
        if beat < 2 {
            actionBlock(amount: "Amount", merchant: "Merchant", card: "Card or Pass")
        } else {
            row("When I tap a Wallet pass or payment card", systemImage: "creditcard.fill", isTicked: true)
        }
    }

    // MARK: Pieces

    private var emptyAutomations: some View {
        VStack(spacing: 6) {
            Image(systemName: "clock.arrow.2.circlepath")
                .font(.title2)
            Text("No automations yet")
        }
        .foregroundStyle(Color.dbMuted)
        .frame(maxWidth: .infinity)
        .padding(.top, 28)
    }

    private func block(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous))
    }

    private func row(_ title: String, systemImage: String, isTicked: Bool = false) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .foregroundStyle(Color.dbAccent)
                .frame(width: 20)
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Image(systemName: "checkmark")
                .fontWeight(.bold)
                .foregroundStyle(Color.dbAccent)
                .opacity(isTicked ? 1 : 0)
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous))
    }

    private func switchRow(_ title: String, isOn: Bool) -> some View {
        HStack {
            Text(title)
            Spacer()
            Capsule()
                .fill(isOn ? Color.dbAccent : Color.dbSeparator)
                .frame(width: 42, height: 24)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle().fill(.white).padding(2)
                }
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous))
    }

    /// DebtsBook's action as Shortcuts shows it: "Log Amount at Merchant", then Card.
    private func actionBlock(amount: String?, merchant: String?, card: String?, tapsAmount: Bool = false) -> some View {
        block {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("Log")
                    field(amount, placeholder: "Amount").demoTap(tapsAmount)
                    Text("at")
                    field(merchant, placeholder: "Merchant")
                }
                HStack(spacing: 6) {
                    Text("Card")
                    field(card, placeholder: "Card")
                }
            }
            .lineLimit(1)
        }
    }

    /// Grey while empty; a filled bubble once linked.
    private func field(_ value: String?, placeholder: String) -> some View {
        HStack(spacing: 4) {
            if value != nil {
                Image(systemName: "creditcard")
                    .imageScale(.small)
            }
            Text(value ?? placeholder)
        }
        .foregroundStyle(value == nil ? Color.dbMuted : Color.dbAccent)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(value == nil ? Color.dbBackground : Color.dbAccent.opacity(0.15), in: Capsule())
    }
}

private extension View {
    /// The "finger": a ring over the thing being tapped.
    func demoTap(_ isTapped: Bool, label: String? = nil, alignment: Alignment = .center) -> some View {
        overlay(alignment: alignment) {
            if isTapped {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.dbInk.opacity(0.25))
                        .overlay(Circle().strokeBorder(Color.dbInk.opacity(0.55), lineWidth: 2))
                        .frame(width: 34, height: 34)
                    if let label {
                        Text(label)
                            .fontWeight(.semibold)
                            .foregroundStyle(Color.dbBackground)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.dbInk, in: Capsule())
                    }
                }
                .fixedSize()
                .padding(.trailing, alignment == .trailing ? 16 : 0)
                .transition(.scale(scale: 1.6).combined(with: .opacity))
            }
        }
    }
}

#Preview {
    Form {
        ApplePaySetupDemoView(iOSMajor: 27).dbCardRow()
        ApplePaySetupDemoView(iOSMajor: 26).dbCardRow()
    }
    .dbScreenBackground()
}
