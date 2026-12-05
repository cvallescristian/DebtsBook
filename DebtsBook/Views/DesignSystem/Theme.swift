import SwiftUI
import UIKit

/// Swiss Blue design tokens. Colors live in the asset catalog (`DB*`, light and dark values, brand blues
/// sampled from the app icon); Xcode generates `Color.dbBackground` etc. from them. Brand colours follow the
/// picked accent (`Personalization.swift`).
enum DBMetrics {
    static let cardRadius: CGFloat = 22
    static let avatarRadius: CGFloat = 12
    static let fieldRadius: CGFloat = 12
    static let smallRadius: CGFloat = 6
    static let cardPadding: CGFloat = 16
    static let rowSpacing: CGFloat = 12
}

enum DBAppearance {
    /// UIKit-backed chrome SwiftUI can't style directly: heavy, tight large titles on every navigation bar.
    @MainActor
    static func apply() {
        let base = UIFont.systemFont(ofSize: 34, weight: .heavy)
        let largeTitle = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: base)
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: largeTitle, .kern: -1]

        // Segmented pickers: ink pill on the gray surface, like the Swiss Blue demo.
        let segmented = UISegmentedControl.appearance()
        segmented.selectedSegmentTintColor = UIColor(named: "DBInk")
        segmented.backgroundColor = UIColor(named: "DBSurface")
        segmented.setTitleTextAttributes([.foregroundColor: UIColor(named: "DBBackground") ?? .white], for: .selected)
        segmented.setTitleTextAttributes([.foregroundColor: UIColor(named: "DBMuted") ?? .gray], for: .normal)
    }
}

extension Font {
    /// Huge balance figures (summary cards).
    static let dbHeroNumber = Font.system(.largeTitle, weight: .black)
    /// Amounts in rows.
    static let dbAmount = Font.system(.body, weight: .bold)
    /// Uppercase section labels.
    static let dbSectionLabel = Font.system(.caption, weight: .semibold)
}

extension RoundedRectangle {
    /// Rounded square for an icon or avatar of `size`, scaled from the 36pt design size.
    static func dbTile(size: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: size * DBMetrics.avatarRadius / 36, style: .continuous)
    }
}

extension View {
    /// An amount input that reads as a field: bordered box, heavy tabular digits, right aligned.
    func dbAmountField() -> some View {
        let symbol = AppCurrency.symbol(for: AppCurrency.code)
        return keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .font(.title3.weight(.heavy))
            .monospacedDigit()
            .padding(.leading, 16 + 12 * CGFloat(symbol.count))
            .padding(.trailing, 12)
            .frame(minWidth: 120, minHeight: 44)
            .overlay(alignment: .leading) {
                Text(symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.dbMuted)
                    .padding(.leading, 12)
                    .accessibilityHidden(true)
            }
            .background(Color.dbBackground, in: RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous).strokeBorder(Color.dbSeparator))
    }

    /// Done above the keyboard to hide it. Every screen with text input needs one.
    func keyboardDoneButton() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
                .fontWeight(.semibold)
            }
        }
    }

    /// Secondary action: brand tint background with brand-colored text.
    func dbSecondaryButton() -> some View {
        buttonStyle(.bordered)
            .tint(Color.dbAccent)
            // Inside a List, bordered buttons drop a Label's icon unless asked to keep it.
            .labelStyle(.titleAndIcon)
    }

    /// Tight tracking and tabular digits for money, so columns of amounts line up.
    func dbNumberStyle() -> some View {
        monospacedDigit()
            .tracking(-0.5)
    }

    /// The app's background behind lists and scroll views.
    func dbScreenBackground() -> some View {
        scrollContentBackground(.hidden)
            .background(Color.dbBackground)
    }
}
