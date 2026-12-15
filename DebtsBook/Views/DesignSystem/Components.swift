import SwiftUI

/// The brand card at the top of a screen: small label, huge number, optional chip and extra content (e.g. a chart).
struct SummaryCard<Accessory: View>: View {
    let label: String
    let amount: Decimal
    var chip: String?
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.subheadline)
                .opacity(0.8)
            Text(amount, format: .currency(code: AppCurrency.code))
                .font(.dbHeroNumber)
                .dbNumberStyle()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
            if let chip {
                Chip(text: chip)
            }
            accessory()
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DBMetrics.cardPadding)
        .background(Color.dbBrand, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
    }
}

extension SummaryCard where Accessory == EmptyView {
    init(label: String, amount: Decimal, chip: String? = nil) {
        self.init(label: label, amount: amount, chip: chip) { EmptyView() }
    }
}

/// The brand card's look for custom content (e.g. an empty-state invitation).
struct SummaryCardShell<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            content()
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DBMetrics.cardPadding)
        .background(Color.dbBrand, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
    }
}

/// Small filled capsule for status text on the summary card.
/// A balance with friends on a light card. The amount is signed and coloured like the rows below it:
/// green + when you're owed, red − when you owe, ink when all square. Blue cards are for spending.
struct BalanceCard<Accessory: View>: View {
    let label: String
    /// Positive: you're owed. Negative: you owe.
    let amount: Decimal
    var chip: String?
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.dbMuted)
            Text(amount, format: .currency(code: AppCurrency.code).sign(strategy: .always(showZero: false)))
                .font(.dbHeroNumber)
                .dbNumberStyle()
                .foregroundStyle(BalanceCard.color(for: amount))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
            if let chip {
                Text(chip)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.dbInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.dbBackground, in: Capsule())
            }
            accessory()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DBMetrics.cardPadding)
        .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    static func color(for amount: Decimal) -> Color {
        if amount > 0 {
            return .dbPositive
        }
        if amount < 0 {
            return .dbNegative
        }
        return .dbInk
    }
}

extension BalanceCard where Accessory == EmptyView {
    init(label: String, amount: Decimal, chip: String? = nil) {
        self.init(label: label, amount: amount, chip: chip) { EmptyView() }
    }
}

struct Chip: View {
    let text: String
    var background: Color = .dbBrandDeep

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(background, in: Capsule())
    }
}

/// Large symbol on a tinted rounded tile, for the top of sign-in, lock and invite screens.
/// Scales with Dynamic Type.
struct IconTile: View {
    let systemName: String
    var color: Color = .dbAccent
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 72

    var body: some View {
        Image(systemName: systemName)
            .font(.largeTitle.weight(.semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.15), in: RoundedRectangle.dbTile(size: size))
            .accessibilityHidden(true)
    }
}

/// Uppercase, tracked label above a card.
struct SectionLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text.uppercased())
            .font(.dbSectionLabel)
            .tracking(1.2)
            .foregroundStyle(Color.dbMuted)
    }
}

/// Money with the app's sign colors: green when you're owed, red when you owe, ink otherwise.
struct AmountText: View {
    enum Tone {
        case positive, negative, neutral
    }

    let amount: Decimal
    var tone: Tone = .neutral
    var showsSign = false

    var body: some View {
        Text(amount, format: format)
            .font(.dbAmount)
            .dbNumberStyle()
            .foregroundStyle(color)
    }

    private var format: Decimal.FormatStyle.Currency {
        if showsSign {
            return .currency(code: AppCurrency.code).sign(strategy: .always())
        }
        return .currency(code: AppCurrency.code)
    }

    private var color: Color {
        switch tone {
        case .positive: return .dbPositive
        case .negative: return .dbNegative
        case .neutral: return .dbInk
        }
    }
}

extension AmountText.Tone {
    /// Tone for a balance: positive means you're owed.
    init(balance: Decimal) {
        if balance > 0 {
            self = .positive
        } else if balance < 0 {
            self = .negative
        } else {
            self = .neutral
        }
    }
}

extension View {
    /// Styles a `List` section's rows as one gray Swiss Blue card.
    func dbCardRow() -> some View {
        listRowBackground(Color.dbSurface)
            .listRowSeparatorTint(.dbSeparator)
    }
}

#Preview {
    ScrollView {
        VStack(alignment: .leading, spacing: 12) {
            SummaryCard(label: "Overall", amount: 964, chip: "You're owed by 1 friend")
            SectionLabel("Friends")
            AmountText(amount: 994, tone: .positive, showsSign: true)
            AmountText(amount: -30, tone: .negative, showsSign: true)
        }
        .padding()
    }
    .background(Color.dbBackground)
}

/// A destructive action's label: icon and text both red, whatever the accent colour.
/// (In a List, a destructive button tints only its text; the icon follows the accent.)
struct DestructiveLabel: View {
    let title: String
    let systemImage: String

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(Color.dbNegative)
        }
        .foregroundStyle(Color.dbNegative)
    }
}
