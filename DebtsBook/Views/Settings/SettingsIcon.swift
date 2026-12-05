import SwiftUI

/// A small coloured tile with a white symbol, for settings rows (like iOS Settings).
/// Colours come from the budget palette (`GroupStyle`), the one place named colours are allowed.
struct SettingsIcon: View {
    let systemName: String
    let colorName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(GroupStyle.color(named: colorName) ?? Color.dbAccent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A settings row label: coloured tile, title and an optional caption under it.
struct SettingsRowLabel: View {
    let title: String
    var caption: String?
    let systemImage: String
    let colorName: String

    var body: some View {
        HStack(spacing: DBMetrics.rowSpacing) {
            SettingsIcon(systemName: systemImage, colorName: colorName)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let caption {
                    Text(caption)
                        .font(.footnote)
                        .foregroundStyle(Color.dbMuted)
                }
            }
        }
    }
}
