import SwiftUI
import UIKit

/// Swiss Blue design tokens. Colors live in the asset catalog (`DB*`, light and dark values, brand blues
/// sampled from the app icon); Xcode generates `Color.dbBackground`, `Color.dbBrand`, etc. from them.
enum DBMetrics {
    static let cardRadius: CGFloat = 22
    static let avatarRadius: CGFloat = 12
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

extension View {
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
