import SwiftUI

private struct SplitOption: Identifiable {
    let paidByMe: Bool
    let splitType: SplitType
    var id: String { "\(paidByMe)-\(splitType.rawValue)" }
}

/// The ways to split a shared expense, each showing who ends up owing what, plus a custom amount.
struct SplitOptionsPicker: View {

    let amount: Decimal
    let friendName: String
    @Binding var paidByMe: Bool
    @Binding var splitType: SplitType
    @Binding var customOwedText: String
    var customFocus: FocusState<ExpenseForm.Field?>.Binding
    /// The expense was typed in another currency: say the custom amount is in the home one.
    var namesHomeCurrency = false

    private let options: [SplitOption] = [
        SplitOption(paidByMe: true, splitType: .equally),
        SplitOption(paidByMe: true, splitType: .fullAmount),
        SplitOption(paidByMe: false, splitType: .equally),
        SplitOption(paidByMe: false, splitType: .fullAmount),
    ]

    private func title(for option: SplitOption) -> String {
        switch (option.paidByMe, option.splitType) {
        case (true, .equally): return "You paid, split equally."
        case (true, _): return "You are owed the full amount."
        case (false, .equally): return "\(friendName) paid, split equally."
        case (false, _): return "\(friendName) is owed the full amount."
        }
    }

    private func resultText(owed: Decimal, paidByMe: Bool) -> String {
        let formatted = owed.formatted(.currency(code: AppCurrency.code))
        return paidByMe ? "\(friendName) owes you \(formatted)." : "You owe \(friendName) \(formatted)."
    }

    private var customOwed: Decimal? {
        ExpenseDraft.parse(customOwedText)
    }

    var body: some View {
        ForEach(options) { option in
            Button {
                paidByMe = option.paidByMe
                splitType = option.splitType
            } label: {
                optionRow(
                    title: title(for: option),
                    result: resultText(owed: Expense.owedAmount(of: amount, splitType: option.splitType), paidByMe: option.paidByMe),
                    resultColor: option.paidByMe ? .dbPositive : .dbNegative,
                    isOn: paidByMe == option.paidByMe && splitType == option.splitType
                )
            }
            .buttonStyle(.plain)
        }

        Button {
            splitType = .custom
            customFocus.wrappedValue = .customOwed
        } label: {
            optionRow(title: "Custom amount", result: customResult, resultColor: customResultColor, isOn: splitType == .custom)
        }
        .buttonStyle(.plain)

        if splitType == .custom {
            customEditor
                .padding(.bottom, 8)
        }
    }

    private var customResult: String {
        guard splitType == .custom, let owed = customOwed else {
            return "Type exactly who owes what."
        }
        if owed > amount {
            return "Can't be more than \(amount.formatted(.currency(code: AppCurrency.code)))."
        }
        return resultText(owed: owed, paidByMe: paidByMe)
    }

    private var customResultColor: Color {
        guard splitType == .custom, let owed = customOwed else { return .dbMuted }
        if owed > amount {
            return .dbNegative
        }
        return paidByMe ? .dbPositive : .dbNegative
    }

    private var customEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                payerButton("You paid", isOn: paidByMe) { paidByMe = true }
                payerButton("\(friendName) paid", isOn: !paidByMe) { paidByMe = false }
            }
            .padding(3)
            .background(Color.dbBackground, in: Capsule())

            HStack {
                Text(customLabel)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                TextField("0.00", text: $customOwedText)
                    .dbAmountField()
                    .frame(maxWidth: 150)
                    .focused(customFocus, equals: .customOwed)
                    .accessibilityLabel(customLabel)
            }
        }
    }

    private var customLabel: String {
        let label = paidByMe ? "\(friendName) owes you" : "You owe \(friendName)"
        return namesHomeCurrency ? "\(label), in \(AppCurrency.code)" : label
    }

    private func payerButton(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 36)
                .foregroundStyle(isOn ? Color.dbBackground : Color.dbMuted)
                .background(isOn ? Color.dbInk : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }

    private func optionRow(title: String, result: String, resultColor: Color, isOn: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(Color.dbInk)
                Text(result)
                    .foregroundStyle(resultColor)
            }
            Spacer()
            if isOn {
                Image(systemName: "checkmark")
                    .foregroundStyle(.tint)
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}
