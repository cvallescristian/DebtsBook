import SwiftUI
import SwiftData

extension BudgetLabel {
    var color: Color {
        GroupStyle.color(named: colorName) ?? .gray
    }
}

enum BudgetLabelPalette {
    /// The colours offered for a label, in picker order.
    static let colorNames = ["pink", "orange", "yellow", "green", "teal", "blue", "purple", "brown"]

    static let suggestions = ["Clothes", "Fun", "Skin care", "Gifts", "Hobbies", "Books", "Coffee", "Games", "Snacks", "Beauty"]

    /// The first colour this budget's labels don't use yet.
    static func nextColorName(in group: ExpenseGroup) -> String {
        let used = Set(group.sortedLabels.compactMap(\.colorName))
        return colorNames.first { !used.contains($0) } ?? colorNames[group.sortedLabels.count % colorNames.count]
    }
}

/// A small outlined chip with a coloured dot: lighter than a budget chip, so a label reads as
/// part of the budget above it.
struct LabelChip: View {
    let title: String
    var color: Color?
    var isOn = false
    var isAdd = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isAdd {
                    Image(systemName: "plus")
                } else if let color {
                    Circle()
                        .fill(isOn ? Color.dbBackground : color)
                        .frame(width: 9, height: 9)
                }
                Text(title)
            }
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .foregroundStyle(isAdd ? Color.dbAccent : (isOn ? Color.dbBackground : Color.dbInk))
            .background(isOn ? Color.dbInk : Color.clear, in: Capsule())
            .overlay {
                Capsule()
                    .strokeBorder(isAdd ? Color.dbAccent.opacity(0.5) : Color.dbSeparator, style: StrokeStyle(lineWidth: 1.5, dash: isAdd ? [4, 3] : []))
                    .opacity(isOn ? 0 : 1)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }
}

/// A row of chips that scrolls sideways and keeps the selected one in view, also when it
/// changes from outside (a filter picked elsewhere, a suggestion).
struct SelectedChipScroller<Content: View>: View {
    let selectedID: AnyHashable?
    @ViewBuilder let content: Content

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    content
                }
                .padding(.vertical, 2)
            }
            .onAppear {
                scroll(proxy, animated: false)
            }
            .onChange(of: selectedID) {
                scroll(proxy, animated: true)
            }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let selectedID else { return }
        // After layout, so the chip exists when scrolled to.
        DispatchQueue.main.async {
            if animated {
                withAnimation {
                    proxy.scrollTo(selectedID, anchor: .center)
                }
            } else {
                proxy.scrollTo(selectedID, anchor: .center)
            }
        }
    }
}

/// Creates a label in a budget, or edits (renames, recolours, deletes) one.
struct LabelEditorSheet: View {
    let group: ExpenseGroup
    var label: BudgetLabel?
    var onSaved: (BudgetLabel) -> Void = { _ in }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var colorName = ""
    @State private var confirmingDelete = false

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespaces)
    }

    private var nameTaken: Bool {
        group.sortedLabels.contains {
            $0.persistentModelID != label?.persistentModelID
                && $0.name.localizedCaseInsensitiveCompare(trimmedName) == .orderedSame
        }
    }

    private var unusedSuggestions: [String] {
        let used = Set(group.sortedLabels.map { $0.name.lowercased() })
        return BudgetLabelPalette.suggestions.filter { !used.contains($0.lowercased()) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, e.g. Clothes", text: $name)
                        .accessibilityIdentifier("labelName")
                    if nameTaken {
                        Text("\(group.name) already has a label called \(trimmedName).")
                            .font(.footnote)
                            .foregroundStyle(Color.dbNegative)
                    }
                } header: {
                    SectionLabel("Name")
                }
                .dbCardRow()

                Section {
                    HStack(spacing: 10) {
                        ForEach(BudgetLabelPalette.colorNames, id: \.self) { option in
                            let isOn = option == colorName
                            Button {
                                colorName = option
                            } label: {
                                Circle()
                                    .fill(GroupStyle.color(named: option) ?? .gray)
                                    .frame(width: 30, height: 30)
                                    .overlay {
                                        if isOn {
                                            Image(systemName: "checkmark")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                                    .frame(minWidth: 36, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(option.capitalized)
                            .accessibilityAddTraits(isOn ? [.isSelected] : [])
                        }
                    }
                } header: {
                    SectionLabel("Colour")
                }
                .dbCardRow()

                if label == nil, !unusedSuggestions.isEmpty {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(unusedSuggestions, id: \.self) { suggestion in
                                    LabelChip(title: suggestion, isOn: suggestion == trimmedName) {
                                        name = suggestion
                                    }
                                }
                            }
                        }
                    } header: {
                        SectionLabel("Suggestions")
                    } footer: {
                        Text("Labels split \(group.name). They don't change its limit.")
                    }
                    .dbCardRow()
                }

                if label != nil {
                    Section {
                        Button(role: .destructive) {
                            confirmingDelete = true
                        } label: {
                            DestructiveLabel("Delete Label", systemImage: "trash")
                        }
                    } footer: {
                        Text("Its expenses stay in \(group.name), without a label.")
                    }
                    .dbCardRow()
                }
            }
            .dbScreenBackground()
            .navigationTitle(label == nil ? "New label" : "Edit label")
            .navigationBarTitleDisplayMode(.inline)
            .keyboardDoneButton()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(label == nil ? "Add" : "Save", systemImage: "checkmark") { save() }
                        .disabled(trimmedName.isEmpty || nameTaken)
                        .accessibilityIdentifier("saveLabel")
                }
            }
            .confirmationDialog("Delete \(label?.name ?? "label")?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete Label", role: .destructive) { delete() }
            } message: {
                Text("Its expenses stay in \(group.name), without a label.")
            }
            .onAppear {
                name = label?.name ?? ""
                colorName = label?.colorName ?? BudgetLabelPalette.nextColorName(in: group)
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let cleanName = String(trimmedName.prefix(40))
        if let label {
            label.name = cleanName
            label.colorName = colorName
            DataStore.commit(modelContext)
            onSaved(label)
        } else {
            let order = (group.sortedLabels.map(\.sortOrder).max() ?? -1) + 1
            let new = BudgetLabel(name: cleanName, colorName: colorName, group: group, sortOrder: order)
            DataStore.insert(new, into: modelContext)
            onSaved(new)
        }
        dismiss()
    }

    private func delete() {
        guard let label else { return }
        // Shared expenses carry your label in shared_expense_groups: resend those without it.
        for expense in label.expenses ?? [] where expense.friend?.linkedUserID != nil {
            expense.groupNeedsSync = true
        }
        DataStore.delete(label, from: modelContext)
        dismiss()
    }
}

/// Labels a budget's unlabelled expenses one at a time: tap a label and the next one comes up.
struct LabelCatchUpView: View {
    let group: ExpenseGroup
    let expenses: [Expense]

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var addingLabel = false

    private var current: Expense? {
        expenses.indices.contains(index) ? expenses[index] : nil
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                if let expense = current {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(expense.title)
                                .font(.title3.weight(.bold))
                            Text("\(expense.date.formatted(.dateTime.day().month(.abbreviated))) · \(expense.myShare.formatted(.currency(code: AppCurrency.code))) · \(group.name)")
                                .font(.subheadline)
                                .foregroundStyle(Color.dbMuted)
                        }
                        FlowChips {
                            ForEach(group.sortedLabels) { label in
                                LabelChip(title: label.name, color: label.color, isOn: expense.label?.persistentModelID == label.persistentModelID) {
                                    assign(label, to: expense)
                                }
                            }
                            LabelChip(title: "New", isAdd: true) { addingLabel = true }
                        }
                    }
                    .padding(DBMetrics.cardPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))

                    Button("Skip", systemImage: "forward") { index += 1 }
                        .dbSecondaryButton()
                        .accessibilityIdentifier("skipLabel")
                } else {
                    ContentUnavailableView("All done", systemImage: "checkmark.circle", description: Text("Every expense you went through has a label or was skipped."))
                }
                Spacer()
            }
            .padding()
            .dbScreenBackground()
            .navigationTitle(current == nil ? "Label expenses" : "Label · \(index + 1) of \(expenses.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
            .sheet(isPresented: $addingLabel) {
                LabelEditorSheet(group: group) { label in
                    if let expense = current {
                        assign(label, to: expense)
                    }
                }
            }
        }
    }

    private func assign(_ label: BudgetLabel, to expense: Expense) {
        expense.label = label
        if expense.friend?.linkedUserID != nil {
            expense.groupNeedsSync = true
        }
        DataStore.commit(modelContext)
        withAnimation {
            index += 1
        }
    }
}

/// Chips that wrap onto more lines instead of scrolling.
struct FlowChips<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        FlowLayout(spacing: 8) {
            content
        }
    }
}

