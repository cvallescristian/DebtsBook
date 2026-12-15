import SwiftUI
import UIKit

/// The user's accent colour. Blue is the original Swiss Blue sampled from the app icon.
enum AccentTheme: String, CaseIterable, Identifiable {
    case blue, teal, purple, orange, pink, graphite

    var id: String { rawValue }

    var name: String { rawValue.capitalized }

    /// Brand card fill (same in light and dark) and the light-mode accent.
    var brandHex: UInt32 {
        switch self {
        case .blue: return 0x2460B7
        case .teal: return 0x0F766E
        case .purple: return 0x6D3FC8
        case .orange: return 0xC2410C
        case .pink: return 0xBE185D
        case .graphite: return 0x3F3F46
        }
    }

    /// Lighter accent for text and controls in dark mode.
    var darkAccentHex: UInt32 {
        switch self {
        case .blue: return 0x4885DF
        case .teal: return 0x2DB5A8
        case .purple: return 0x9B7BEA
        case .orange: return 0xF28A4B
        case .pink: return 0xEC6FA5
        case .graphite: return 0xA1A1AA
        }
    }

    var deepHex: UInt32 {
        switch self {
        case .blue: return 0x03397F
        case .teal: return 0x0B4F4A
        case .purple: return 0x44228A
        case .orange: return 0x7C2D12
        case .pink: return 0x831843
        case .graphite: return 0x18181B
        }
    }

    var tintLightHex: UInt32 {
        switch self {
        case .blue: return 0xD2DFF2
        case .teal: return 0xCCEBE7
        case .purple: return 0xE3DAF7
        case .orange: return 0xF9DCCB
        case .pink: return 0xF7D3E2
        case .graphite: return 0xE4E4E7
        }
    }

    var tintDarkHex: UInt32 {
        switch self {
        case .blue: return 0x1D3358
        case .teal: return 0x123B38
        case .purple: return 0x2E2350
        case .orange: return 0x47261A
        case .pink: return 0x4A1B30
        case .graphite: return 0x2A2A2E
        }
    }

    var brand: Color { Color(hex: brandHex) }
    var brandDeep: Color { Color(hex: deepHex) }
    var accent: Color { Color(light: brandHex, dark: darkAccentHex) }
    var brandTint: Color { Color(light: tintLightHex, dark: tintDarkHex) }

    /// Alternate app icon asset for this colour; nil is the primary (blue) icon.
    var iconName: String? {
        if self == .blue { return nil }
        return "AppIcon-\(name)"
    }

    init(iconName: String?) {
        self = AccentTheme.allCases.first { $0.iconName == iconName } ?? .blue
    }
}

/// The home currency amounts are saved and shown in. Changing it doesn't convert anything.
enum AppCurrency {
    static let codes = ["NZD", "AUD", "USD", "EUR", "GBP", "CAD", "JPY", "MXN", "CLP", "THB"]
    static let defaultCode = "NZD"

    static var code: String { Personalization.shared.currencyCode }

    /// The symbol before amounts in this locale, e.g. "$" or "€".
    static func symbol(for code: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = code
        return formatter.currencySymbol
    }

    static func name(for code: String) -> String {
        Locale.current.localizedString(forCurrencyCode: code) ?? code
    }
}

/// Device-only look and money settings. Observable, so any view that reads a colour or the currency
/// redraws when it changes.
@Observable
final class Personalization {
    static let shared = Personalization()

    static let accentKey = "accentTheme"
    static let currencyKey = "currencyCode"
    static let iconMatchesAccentKey = "iconMatchesAccent"

    var accent: AccentTheme {
        didSet { defaults.set(accent.rawValue, forKey: Self.accentKey) }
    }

    var currencyCode: String {
        didSet { defaults.set(currencyCode, forKey: Self.currencyKey) }
    }

    var iconMatchesAccent: Bool {
        didSet { defaults.set(iconMatchesAccent, forKey: Self.iconMatchesAccentKey) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        accent = AccentTheme(rawValue: defaults.string(forKey: Self.accentKey) ?? "") ?? .blue
        let code = defaults.string(forKey: Self.currencyKey) ?? ""
        currencyCode = AppCurrency.codes.contains(code) ? code : AppCurrency.defaultCode
        iconMatchesAccent = defaults.object(forKey: Self.iconMatchesAccentKey) as? Bool ?? true
    }
}

extension Color {
    /// Brand accent for text, icons and controls. Use instead of `Color.accentColor`, which ignores the picked colour.
    static var dbAccent: Color { Personalization.shared.accent.accent }
    /// Brand card fill.
    static var dbBrand: Color { Personalization.shared.accent.brand }
    static var dbBrandDeep: Color { Personalization.shared.accent.brandDeep }
    static var dbBrandTint: Color { Personalization.shared.accent.brandTint }

    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// A colour with separate light and dark values.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
        })
    }
}
