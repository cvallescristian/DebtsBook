import SwiftUI

extension EnvironmentValues {
    /// Increases each time the tab containing this view is tapped while already selected.
    @Entry var tabReselectCount = 0
}

private struct PopsToRootOnTabReselect: ViewModifier {
    @Environment(\.tabReselectCount) private var reselectCount
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .onChange(of: reselectCount) {
                dismiss()
            }
    }
}

extension View {
    /// For a page pushed from a tab's first screen: tapping that tab again pops back with the system animation,
    /// taking any deeper pages with it.
    func popsToRootOnTabReselect() -> some View {
        modifier(PopsToRootOnTabReselect())
    }
}

/// Custom glass tab bar with Add Expense as a separate circle beside it.
struct MainTabBar: View {
    @Binding var selection: MainTab
    let expensesBadge: Int
    let onReselect: (MainTab) -> Void
    let onAddExpense: () -> Void

    private static let height: CGFloat = 62
    private static let bottomPadding: CGFloat = 4
    /// Space each screen leaves under its content so the last row scrolls clear of the bar.
    static let reservedHeight: CGFloat = height + bottomPadding + 8

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                HStack(spacing: 0) {
                    item(.friends, title: "Friends", systemImage: "person.2.fill", id: "tab.friends")
                    item(.expenses, title: "Expenses", systemImage: "dollarsign.circle.fill", id: "tab.expenses", badge: expensesBadge)
                    item(.settings, title: "Settings", systemImage: "gearshape.fill", id: "tab.settings")
                }
                .padding(4)
                .frame(height: Self.height)
                .glassEffect(.regular.interactive(), in: .capsule)

                Button(action: onAddExpense) {
                    Image(systemName: "plus")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.tint)
                        .frame(width: Self.height, height: Self.height)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(.accentColor.opacity(0.2)).interactive(), in: .circle)
                .accessibilityLabel("Add Expense")
                .accessibilityIdentifier("tab.addExpense")
                .accessibilityShowsLargeContentViewer {
                    Label("Add Expense", systemImage: "plus")
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, Self.bottomPadding)
        // Fixed-height bar: cap text like the system bar, and offer the large content viewer instead.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func item(_ tab: MainTab, title: String, systemImage: String, id: String, badge: Int = 0) -> some View {
        let isSelected = selection == tab
        return Button {
            if isSelected {
                onReselect(tab)
            } else {
                selection = tab
            }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: systemImage)
                    .font(.title3)
                    .overlay(alignment: .topTrailing) {
                        if badge > 0 {
                            Text("\(badge)")
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .frame(minWidth: 17, minHeight: 17)
                                .background(.red, in: Capsule())
                                .offset(x: 10, y: -6)
                        }
                    }
                Text(title)
                    .font(.caption2.weight(.medium))
            }
            .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if isSelected {
                    Capsule().fill(.primary.opacity(0.08))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(badge > 0 ? "\(badge) to review" : "")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier(id)
        .accessibilityShowsLargeContentViewer {
            Label(title, systemImage: systemImage)
        }
    }
}
