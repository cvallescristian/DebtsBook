import Testing
import Foundation
import SwiftUI
@testable import DebtsBook

struct ApplePaySetupGuideTests {

    @Test func iOS27UsesTheDescribeBox() {
        #expect(ApplePaySetupGuide.usesDescribeBox(iOSMajor: 27))
        #expect(ApplePaySetupGuide.usesDescribeBox(iOSMajor: 28))
        #expect(!ApplePaySetupGuide.usesDescribeBox(iOSMajor: 26))
    }

    @Test func iOS27StepsStartWithCopying() {
        let steps = ApplePaySetupGuide.steps(iOSMajor: 27)
        #expect(steps.first == "Copy the sentence above.")
        #expect(steps.contains { $0.contains("Describe a shortcut") })
    }

    @Test func iOS26StepsUseTheTransactionTrigger() {
        let steps = ApplePaySetupGuide.steps(iOSMajor: 26)
        #expect(steps.first?.contains("Transaction") == true)
        #expect(!steps.contains { $0.contains("Describe a shortcut") })
    }

    @Test func fixStepsNameTheFieldToLink() {
        #expect(ApplePaySetupGuide.fixSteps(for: .merchantMissing, iOSMajor: 26).contains { $0.contains("Shortcut Input's Merchant") })
        #expect(ApplePaySetupGuide.fixSteps(for: .amountMissing, iOSMajor: 27).contains { $0.contains("Transaction's Amount") })
        #expect(ApplePaySetupGuide.fixSteps(for: .amountUnreadable, iOSMajor: 26).contains { $0.contains("Shortcut Input's Amount") })
    }

    @Test func sentenceMatchesTheWebGuide() throws {
        // The web guide shows the same sentence; keep them identical so copying works either way.
        #expect(ApplePaySetupGuide.describeSentence.contains("\"Log Apple Pay Payment\""))
        #expect(ApplePaySetupGuide.describeSentence.hasPrefix("When I pay with Apple Pay using any card"))
    }
}

@MainActor
struct ApplePaySetupDemoTests {

    @Test(arguments: [26, 27]) func hasOneScenePerStep(iOSMajor: Int) {
        #expect(ApplePaySetupDemo.scenes(iOSMajor: iOSMajor).count == ApplePaySetupGuide.steps(iOSMajor: iOSMajor).count)
    }

    @Test func playsEveryBeatThenLoops() {
        var demo = ApplePaySetupDemo(iOSMajor: 27)
        let start = demo
        let beats = demo.scenes.reduce(0) { $0 + $1.beatCount }
        for _ in 1..<beats {
            demo.advance()
            #expect(demo != start)
        }
        #expect(demo.index == demo.scenes.count - 1)
        #expect(demo.isAtResult)
        demo.advance()
        #expect(demo == start)
    }

    @Test func steppingByHandShowsTheResultAndWraps() {
        var demo = ApplePaySetupDemo(iOSMajor: 26)
        demo.step(by: -1)
        #expect(demo.scene == .done)
        #expect(demo.isAtResult)
        demo.step(by: 1)
        #expect(demo.index == 0)
        #expect(demo.isAtResult)
    }

    /// Draws every frame on one sheet and keeps it with the results, so the animation can be
    /// reviewed from CI without waiting for it to play.
    @Test(arguments: [(26, ColorScheme.light), (27, .light), (27, .dark)])
    func drawsEveryFrame(iOSMajor: Int, colorScheme: ColorScheme) throws {
        let scenes = ApplePaySetupDemo.scenes(iOSMajor: iOSMajor)
        let sheet = VStack(alignment: .leading, spacing: 10) {
            ForEach(scenes, id: \.self) { scene in
                HStack(spacing: 10) {
                    ForEach(0..<scene.beatCount, id: \.self) { beat in
                        ApplePaySetupDemoScreen(scene: scene, beat: beat, iOSMajor: iOSMajor)
                            .frame(width: 330)
                    }
                }
            }
        }
        .padding(10)
        .background(Color.dbSurface)
        .environment(\.colorScheme, colorScheme)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        let image = try #require(renderer.uiImage)
        #expect(image.size.height >= CGFloat(scenes.count) * ApplePaySetupDemoScreen.height)
        let png = try #require(image.pngData())
        Attachment.record(png, named: "Apple Pay setup animation iOS \(iOSMajor) \(colorScheme == .dark ? "dark" : "light").png")
    }
}
