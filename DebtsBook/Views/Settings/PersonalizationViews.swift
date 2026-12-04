import SwiftUI
import UIKit

/// Switches the home screen icon. iOS shows its own "icon changed" alert each time.
enum AppIconChanger {
    static var current: AccentTheme {
        AccentTheme(iconName: UIApplication.shared.alternateIconName)
    }

    static func set(_ theme: AccentTheme) {
        // UI tests can't dismiss the system alert, and the simulator under test doesn't need a new icon.
        guard !TestModelContainer.isUITesting, UIApplication.shared.supportsAlternateIcons else { return }
        guard UIApplication.shared.alternateIconName != theme.iconName else { return }
        UIApplication.shared.setAlternateIconName(theme.iconName) { _ in }
    }
}

/// The row of accent swatches in Settings.
struct AccentPickerRow: View {
    @Bindable private var personalization = Personalization.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledContent("Accent colour") {
                Text(personalization.accent.name)
            }
            HStack {
                ForEach(AccentTheme.allCases) { theme in
                    swatch(theme)
                    if theme != AccentTheme.allCases.last {
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func swatch(_ theme: AccentTheme) -> some View {
        let isOn = personalization.accent == theme
        return Button {
            withAnimation(.snappy) {
                personalization.accent = theme
            }
            if personalization.iconMatchesAccent {
                AppIconChanger.set(theme)
            }
        } label: {
            RoundedRectangle.dbTile(size: 40)
                .fill(theme.accent)
                .frame(width: 40, height: 40)
                .overlay {
                    if isOn {
                        Image(systemName: "checkmark")
                            .font(.system(size: 16, weight: .heavy))
                            .foregroundStyle(.white)
                    }
                }
                .padding(3)
                .overlay {
                    if isOn {
                        RoundedRectangle.dbTile(size: 46)
                            .strokeBorder(theme.accent, lineWidth: 2)
                    }
                }
                .frame(width: 46, height: 46)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(theme.name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The app icon in a colour, drawn to match the generated `AppIcon-*` assets.
struct AppIconPreview: View {
    let theme: AccentTheme
    var size: CGFloat = 60

    var body: some View {
        Canvas { context, canvasSize in
            let s = canvasSize.width / 100
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
                Path(roundedRect: CGRect(x: x * s, y: y * s, width: w * s, height: h * s), cornerRadius: r * s)
            }
            let fg = Color(hex: theme.tintLightHex)
            context.fill(rect(0, 0, 100, 100, 0), with: .color(theme.brand))
            context.fill(rect(21.5, 32, 61, 24, 6), with: .color(theme.brandDeep))
            context.fill(rect(21.5, 46, 61, 29, 6), with: .color(Color(hex: theme.darkAccentHex)))
            context.fill(rect(21.5, 46, 61, 6, 0), with: .color(Color(hex: theme.darkAccentHex)))
            for (i, height) in [9.0, 13, 18, 23].enumerated() {
                context.fill(rect(28.5 + CGFloat(i) * 8.8, 69 - height, 6, height, 1), with: .color(fg))
            }
            context.fill(rect(68.5, 46, 17.5, 14.5, 3), with: .color(fg))
            context.fill(Path(ellipseIn: CGRect(x: 71 * s, y: 50.5 * s, width: 6 * s, height: 6 * s)), with: .color(theme.brand))
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
        .accessibilityHidden(true)
    }
}

struct AppIconView: View {
    @Bindable private var personalization = Personalization.shared
    @State private var current = AppIconChanger.current

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)

    var body: some View {
        Form {
            Section {
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(AccentTheme.allCases) { theme in
                        let isOn = current == theme
                        Button {
                            current = theme
                            personalization.iconMatchesAccent = theme == personalization.accent
                            AppIconChanger.set(theme)
                        } label: {
                            VStack(spacing: 8) {
                                AppIconPreview(theme: theme, size: 68)
                                    .padding(4)
                                    .overlay {
                                        if isOn {
                                            RoundedRectangle(cornerRadius: 76 * 0.24, style: .continuous)
                                                .strokeBorder(Color.dbAccent, lineWidth: 3)
                                        }
                                    }
                                Text(theme.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(isOn ? Color.dbAccent : Color.dbMuted)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(theme.name) icon")
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                .padding(.vertical, 8)
            }
            .dbCardRow()
            Section {
                Toggle("Match accent colour", isOn: $personalization.iconMatchesAccent)
            } footer: {
                Text("On: the icon follows your accent colour. iOS confirms every icon change with a short alert.")
            }
            .dbCardRow()
        }
        .dbScreenBackground()
        .navigationTitle("App icon")
        .onChange(of: personalization.iconMatchesAccent) { _, matches in
            if matches {
                current = personalization.accent
                AppIconChanger.set(personalization.accent)
            }
        }
    }
}

struct CurrencyView: View {
    @Bindable private var personalization = Personalization.shared

    var body: some View {
        Form {
            Section {
                ForEach(AppCurrency.codes, id: \.self) { code in
                    Button {
                        personalization.currencyCode = code
                    } label: {
                        HStack(spacing: 12) {
                            Text(AppCurrency.symbol(for: code))
                                .font(.callout.weight(.bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .foregroundStyle(.tint)
                                .frame(width: 40, height: 40)
                                .background(Color.dbBrandTint, in: RoundedRectangle.dbTile(size: 40))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(AppCurrency.name(for: code))
                                    .foregroundStyle(Color.dbInk)
                                Text("\(code) · \(Decimal(1234.5).formatted(.currency(code: code)))")
                                    .font(.footnote)
                                    .foregroundStyle(Color.dbMuted)
                            }
                            Spacer()
                            if personalization.currencyCode == code {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.bold))
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                    .accessibilityAddTraits(personalization.currencyCode == code ? .isSelected : [])
                }
            } header: {
                Text("Changes how amounts are shown on this iPhone. Amounts are not converted.")
                    .font(.subheadline)
                    .foregroundStyle(Color.dbMuted)
                    .textCase(nil)
                    .padding(.bottom, 4)
            }
            .dbCardRow()
        }
        .dbScreenBackground()
        .navigationTitle("Currency")
    }
}
