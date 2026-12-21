import Foundation
import SwiftData

private struct BackupFriend: Codable {
    let id: UUID
    let name: String
    let createdAt: Date
    let photoData: Data?
    let iconName: String?
}

private struct BackupGroup: Codable {
    let id: UUID
    let name: String
    let createdAt: Date
    var iconName: String?
    var colorName: String?
    var fixedLimit: Decimal?
    var fixedStart: Date?
    var currencyCode: String?
    var feePercent: Decimal?
}

private struct BackupLabel: Codable {
    let id: UUID
    let groupID: UUID
    let name: String
    let colorName: String?
    let sortOrder: Int
}

private struct BackupBudget: Codable {
    let amount: Decimal
    let period: String
    let groupID: UUID?
}

private struct BackupExpense: Codable {
    let id: UUID
    let title: String
    let amount: Decimal
    let isSettled: Bool
    let createdAt: Date
    let date: Date
    let friendID: UUID?
    let groupID: UUID?
    /// Absent in backups made before labels existed.
    var labelID: UUID?
    let paidByMe: Bool
    let splitType: String
    /// Custom splits only; absent in backups made before custom splits existed.
    var customOwedAmount: Decimal?
    let comment: String?
    /// Paid in another currency; absent in older backups.
    var foreignAmount: Decimal?
    var foreignCurrency: String?
    var exchangeRate: Decimal?
    var feePercent: Decimal?
    /// The Wallet merchant it was logged from; absent in older backups.
    var sourceMerchant: String?
}

private struct BackupActivity: Codable {
    let type: String
    let expenseTitle: String
    let friendName: String?
    let amount: Decimal
    let paidByMe: Bool
    let performedByMe: Bool?
    let date: Date
    let expenseID: UUID?
    let friendID: UUID?
}

private struct BackupBundle: Codable {
    let version: Int
    let exportedAt: Date
    let friends: [BackupFriend]
    let groups: [BackupGroup]
    /// Absent in backups made before labels existed.
    var labels: [BackupLabel]?
    let budgets: [BackupBudget]
    let expenses: [BackupExpense]
    let activities: [BackupActivity]
}

enum BackupService {

    /// Exports every local record (friends, groups, labels, budgets, expenses, activity) to a JSON
    /// file. Sync-specific fields (remoteID, linkedUserID, connectionID) are intentionally
    /// left out — an import starts those records as local-only until re-synced.
    static func exportData(context: ModelContext) throws -> URL {
        let friends = try context.fetch(FetchDescriptor<Friend>())
        let groups = try context.fetch(FetchDescriptor<ExpenseGroup>())
        let labels = try context.fetch(FetchDescriptor<BudgetLabel>())
        let budgets = try context.fetch(FetchDescriptor<Budget>())
        let expenses = try context.fetch(FetchDescriptor<Expense>())
        let activities = try context.fetch(FetchDescriptor<Activity>())

        let friendIDs = Dictionary(uniqueKeysWithValues: friends.map { (ObjectIdentifier($0), UUID()) })
        let groupIDs = Dictionary(uniqueKeysWithValues: groups.map { (ObjectIdentifier($0), UUID()) })
        let expenseIDs = Dictionary(uniqueKeysWithValues: expenses.map { (ObjectIdentifier($0), UUID()) })
        let labelIDs = Dictionary(uniqueKeysWithValues: labels.map { (ObjectIdentifier($0), UUID()) })

        let backupFriends = friends.map { friend in
            BackupFriend(id: friendIDs[ObjectIdentifier(friend)]!, name: friend.name, createdAt: friend.createdAt, photoData: friend.photoData, iconName: friend.iconName)
        }
        let backupGroups = groups.map { group in
            BackupGroup(id: groupIDs[ObjectIdentifier(group)]!, name: group.name, createdAt: group.createdAt, iconName: group.iconName, colorName: group.colorName, fixedLimit: group.fixedLimit, fixedStart: group.fixedStart, currencyCode: group.currencyCode, feePercent: group.feePercent)
        }
        let backupLabels = labels.compactMap { label -> BackupLabel? in
            guard let groupID = label.group.flatMap({ groupIDs[ObjectIdentifier($0)] }) else { return nil }
            return BackupLabel(id: labelIDs[ObjectIdentifier(label)]!, groupID: groupID, name: label.name, colorName: label.colorName, sortOrder: label.sortOrder)
        }
        let backupBudgets = budgets.map { budget in
            BackupBudget(
                amount: budget.amount,
                period: budget.period.rawValue,
                groupID: budget.group.flatMap { groupIDs[ObjectIdentifier($0)] }
            )
        }
        let backupExpenses = expenses.map { expense in
            BackupExpense(
                id: expenseIDs[ObjectIdentifier(expense)]!,
                title: expense.title,
                amount: expense.amount,
                isSettled: expense.isSettled,
                createdAt: expense.createdAt,
                date: expense.date,
                friendID: expense.friend.flatMap { friendIDs[ObjectIdentifier($0)] },
                groupID: expense.group.flatMap { groupIDs[ObjectIdentifier($0)] },
                labelID: expense.label.flatMap { labelIDs[ObjectIdentifier($0)] },
                paidByMe: expense.paidByMe,
                splitType: expense.splitType.rawValue,
                customOwedAmount: expense.customOwedAmount,
                comment: expense.comment,
                foreignAmount: expense.foreignAmount,
                foreignCurrency: expense.foreignCurrency,
                exchangeRate: expense.exchangeRate,
                feePercent: expense.feePercent,
                sourceMerchant: expense.sourceMerchant
            )
        }
        let backupActivities = activities.map { activity in
            BackupActivity(
                type: activity.type.rawValue,
                expenseTitle: activity.expenseTitle,
                friendName: activity.friendName,
                amount: activity.amount,
                paidByMe: activity.paidByMe,
                performedByMe: activity.performedByMe,
                date: activity.date,
                expenseID: activity.expense.flatMap { expenseIDs[ObjectIdentifier($0)] },
                friendID: activity.friend.flatMap { friendIDs[ObjectIdentifier($0)] }
            )
        }

        let bundle = BackupBundle(
            version: 1,
            exportedAt: Date(),
            friends: backupFriends,
            groups: backupGroups,
            labels: backupLabels,
            budgets: backupBudgets,
            expenses: backupExpenses,
            activities: backupActivities
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(bundle)

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let fileName = "DebtsBook-Backup-\(formatter.string(from: Date())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try data.write(to: url, options: .atomic)
        return url
    }

    /// Imports records from a previously exported JSON file, adding them as new local
    /// records alongside whatever's already in the store.
    static func importData(from url: URL, into context: ModelContext) throws {
        let didStartAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let bundle = try decoder.decode(BackupBundle.self, from: data)

        var friendsByID: [UUID: Friend] = [:]
        var groupsByID: [UUID: ExpenseGroup] = [:]
        var expensesByID: [UUID: Expense] = [:]

        for backupFriend in bundle.friends {
            let friend = Friend(name: backupFriend.name)
            friend.createdAt = backupFriend.createdAt
            friend.photoData = backupFriend.photoData
            friend.iconName = backupFriend.iconName
            context.insert(friend)
            friendsByID[backupFriend.id] = friend
        }

        for backupGroup in bundle.groups {
            let group = ExpenseGroup(name: backupGroup.name)
            group.createdAt = backupGroup.createdAt
            group.iconName = backupGroup.iconName
            group.colorName = backupGroup.colorName
            group.fixedLimit = backupGroup.fixedLimit
            group.fixedStart = backupGroup.fixedStart
            group.currencyCode = backupGroup.currencyCode
            group.feePercent = backupGroup.feePercent
            context.insert(group)
            groupsByID[backupGroup.id] = group
        }

        var labelsByID: [UUID: BudgetLabel] = [:]
        for backupLabel in bundle.labels ?? [] {
            guard let group = groupsByID[backupLabel.groupID] else { continue }
            let label = BudgetLabel(name: backupLabel.name, colorName: backupLabel.colorName, group: group, sortOrder: backupLabel.sortOrder)
            context.insert(label)
            labelsByID[backupLabel.id] = label
        }

        for backupBudget in bundle.budgets {
            let period = BudgetPeriod(rawValue: backupBudget.period) ?? .week
            let group = backupBudget.groupID.flatMap { groupsByID[$0] }
            context.insert(Budget(amount: backupBudget.amount, period: period, group: group))
        }

        for backupExpense in bundle.expenses {
            let friend = backupExpense.friendID.flatMap { friendsByID[$0] }
            let group = backupExpense.groupID.flatMap { groupsByID[$0] }
            let splitType = SplitType(rawValue: backupExpense.splitType) ?? .equally
            let expense = Expense(
                title: backupExpense.title,
                amount: backupExpense.amount,
                friend: friend,
                group: group,
                paidByMe: backupExpense.paidByMe,
                splitType: splitType,
                date: backupExpense.date,
                comment: backupExpense.comment
            )
            expense.isSettled = backupExpense.isSettled
            expense.customOwedAmount = splitType == .custom ? backupExpense.customOwedAmount : nil
            expense.createdAt = backupExpense.createdAt
            expense.foreignAmount = backupExpense.foreignAmount
            expense.foreignCurrency = backupExpense.foreignCurrency
            expense.exchangeRate = backupExpense.exchangeRate
            expense.feePercent = backupExpense.feePercent
            expense.sourceMerchant = backupExpense.sourceMerchant
            expense.label = backupExpense.labelID.flatMap { labelsByID[$0] }
            context.insert(expense)
            expensesByID[backupExpense.id] = expense
        }

        for backupActivity in bundle.activities {
            let type = ActivityType(rawValue: backupActivity.type) ?? .created
            let expense = backupActivity.expenseID.flatMap { expensesByID[$0] }
            let friend = backupActivity.friendID.flatMap { friendsByID[$0] }
            context.insert(Activity(
                type: type,
                expenseTitle: backupActivity.expenseTitle,
                friendName: backupActivity.friendName,
                amount: backupActivity.amount,
                paidByMe: backupActivity.paidByMe,
                performedByMe: backupActivity.performedByMe ?? true,
                expense: expense,
                friend: friend,
                date: backupActivity.date
            ))
        }
    }
}
