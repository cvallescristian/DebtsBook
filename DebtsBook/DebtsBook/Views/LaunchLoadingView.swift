import SwiftUI

/// Shown while the session restores: the wallet from the app icon on the accent colour, its bars rising
/// one after another. RootView removes it with `.circleReveal`, opening straight into the app.
struct LaunchLoadingView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 22) {
            WalletMark(animated: !reduceMotion)
            Text("DebtsBook")
                .font(.title.weight(.black))
                .tracking(-0.8)
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.dbBrand)
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading DebtsBook")
    }
}

/// The app icon's wallet in the accent colour: deep band, bright body, four rising bars and a pale clasp.
private struct WalletMark: View {
    let animated: Bool
    @State private var rising = false

    private static let heights: [CGFloat] = [0.3, 0.5, 0.72, 1]

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(hex: Personalization.shared.accent.darkAccentHex))
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Color.dbBrandDeep)
                        .frame(height: 29)
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .frame(width: 132, height: 96)

            HStack(alignment: .bottom, spacing: 7) {
                ForEach(Self.heights.indices, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color(hex: Personalization.shared.accent.tintLightHex))
                        .frame(width: 13, height: 46 * barHeight(index))
                        .animation(
                            animated ? .easeInOut(duration: 0.7).repeatForever(autoreverses: true).delay(Double(index) * 0.12) : nil,
                            value: rising
                        )
                }
            }
            .frame(height: 46, alignment: .bottom)
            .offset(x: 14, y: 38)

            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(hex: Personalization.shared.accent.tintLightHex))
                .frame(width: 44, height: 30)
                .overlay(alignment: .leading) {
                    Circle()
                        .fill(Color.dbBrand)
                        .frame(width: 13, height: 13)
                        .padding(.leading, 9)
                }
                .offset(x: 102, y: 36)
        }
        .frame(width: 146, height: 96, alignment: .topLeading)
        .onAppear {
            rising = true
        }
    }

    private func barHeight(_ index: Int) -> CGFloat {
        if !animated || rising {
            return Self.heights[index]
        }
        return 0.12
    }
}

/// Removes a full-screen layer by shrinking it into a circle, revealing what's underneath.
private struct CircleRevealMask: ViewModifier {
    let scale: CGFloat

    func body(content: Content) -> some View {
        content.mask {
            GeometryReader { proxy in
                let diameter = hypot(proxy.size.width, proxy.size.height) * 1.1
                Circle()
                    .frame(width: diameter * scale, height: diameter * scale)
                    .position(x: proxy.size.width / 2, y: proxy.size.height * 0.45)
            }
            .ignoresSafeArea()
        }
    }
}

extension AnyTransition {
    static var circleReveal: AnyTransition {
        .asymmetric(insertion: .identity, removal: .modifier(active: CircleRevealMask(scale: 0.001), identity: CircleRevealMask(scale: 1)))
    }
}

#Preview {
    LaunchLoadingView()
}
