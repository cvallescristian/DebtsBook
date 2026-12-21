import Foundation

/// The looping animation on the Apple Pay Import screen: one scene per setup step, each played in
/// a few beats (a finger tap, then what it changes). `ApplePaySetupDemoView` draws it.
struct ApplePaySetupDemo: Equatable {

    enum Scene: CaseIterable {
        // iOS 27 and later
        case copySentence, describe, pickShortcut
        // iOS 26
        case chooseTransaction, selectCards, addAction
        // Both, with small differences
        case linkFields
        case turnOn
        case done

        /// How many still frames the scene has; beat 0 is the starting point, the last one the result.
        var beatCount: Int {
            switch self {
            case .copySentence, .pickShortcut, .done: 3
            case .describe, .addAction, .turnOn: 5
            case .chooseTransaction: 4
            case .selectCards: 6
            case .linkFields: 7
            }
        }

        var caption: String {
            switch self {
            case .copySentence: "Copy the sentence"
            case .describe: "Tap + and paste it"
            case .pickShortcut: "Pick Log Apple Pay Payment"
            case .chooseTransaction: "Tap + and choose Transaction"
            case .selectCards: "Pick your cards and Run Immediately"
            case .addAction: "Add Log Apple Pay Payment"
            case .linkFields: "Link Amount, Merchant and Card"
            case .turnOn: "Automation on, Notify off"
            case .done: "Tap Done"
            }
        }
    }

    /// In the order of `ApplePaySetupGuide.steps`, so scene 2 shows step 2.
    static func scenes(iOSMajor: Int) -> [Scene] {
        ApplePaySetupGuide.usesDescribeBox(iOSMajor: iOSMajor)
            ? [.copySentence, .describe, .pickShortcut, .linkFields, .turnOn]
            : [.chooseTransaction, .selectCards, .addAction, .linkFields, .done]
    }

    let scenes: [Scene]
    private(set) var index = 0
    private(set) var beat = 0

    init(iOSMajor: Int) {
        scenes = Self.scenes(iOSMajor: iOSMajor)
    }

    var scene: Scene { scenes[index] }
    var isAtResult: Bool { beat == scene.beatCount - 1 }

    /// The next frame, looping back to the first scene after the last.
    mutating func advance() {
        if isAtResult {
            index = (index + 1) % scenes.count
            beat = 0
        } else {
            beat += 1
        }
    }

    /// Moves by whole steps and lands on the finished frame, for people paging through by hand.
    mutating func step(by offset: Int) {
        index = (index + offset + scenes.count) % scenes.count
        showResult()
    }

    mutating func showResult() {
        beat = scene.beatCount - 1
    }
}
