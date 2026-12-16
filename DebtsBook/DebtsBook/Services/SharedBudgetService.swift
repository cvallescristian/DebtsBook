import Foundation
import Observation
import Supabase

private struct RemoteSharedBudget: Codable {
    let id: UUID
    let connection_id: UUID
    let name: String
    let limit_amount: Decimal?
    let period: String
    let icon_name: String?
    let color_name: String?
    let is_fixed: Bool?
    /// Migration 0026; nil from a project without the columns.
    let currency_code: String?
    let fee_percent: Decimal?
}

private struct SharedBudgetInsert: Encodable {
    let connection_id: UUID
    let name: String
    let limit_amount: Decimal?
    let period: String
    let icon_name: String?
    let color_name: String?
    let is_fixed: Bool
    let currency_code: String?
    let fee_percent: Decimal?
}

private struct SharedBudgetUpdate: Encodable {
    let name: String
    let limit_amount: Decimal?
    let period: String
    let icon_name: String?
    let color_name: String?
    let is_fixed: Bool
    let currency_code: String?
    let fee_percent: Decimal?

    private enum CodingKeys: String, CodingKey {
        case name, limit_amount, period, icon_name, color_name, is_fixed, currency_code, fee_percent
    }

    // Written out so removing the limit sends null (the synthesized version would leave it out
    // and the server would keep the old limit).
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(limit_amount, forKey: .limit_amount)
        try container.encode(period, forKey: .period)
        try container.encode(icon_name, forKey: .icon_name)
        try container.encode(color_name, forKey: .color_name)
        try container.encode(is_fixed, forKey: .is_fixed)
        try container.encode(currency_code, forKey: .currency_code)
        try container.encode(fee_percent, forKey: .fee_percent)
    }
}

/// Shared budgets with connected friends (migration 0023). Server-first: changes go straight to
/// `shared_budgets` (RLS lets only the two members of the connection in), and the last list is
/// cached on the device so it shows offline. The server logs each change in `activities`.
@MainActor
@Observable
final class SharedBudgetService {
    static let shared = SharedBudgetService()

    private let client = SupabaseManager.shared.client
    private(set) var budgets: [SharedBudget] = []
    var lastError: String?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        budgets = Self.loadCache(from: defaults, owner: AuthService.shared.syncUserID)
    }

    func budgets(for friend: Friend) -> [SharedBudget] {
        guard friend.linkedUserID != nil, let connectionID = friend.connectionID else { return [] }
        return budgets.filter { $0.connectionID == connectionID }
    }

    func budget(id: UUID?) -> SharedBudget? {
        guard let id else { return nil }
        return budgets.first { $0.id == id }
    }

    func refresh() async {
        guard let owner = AuthService.shared.syncUserID else {
            budgets = []
            return
        }
        restoreCacheIfEmpty(owner: owner)
        do {
            let rows: [RemoteSharedBudget] = try await client.from("shared_budgets")
                .select(Self.columns)
                .order("name")
                .execute()
                .value
            budgets = rows.map(Self.budget(from:))
            Self.saveCache(budgets, to: defaults, owner: owner)
            lastError = nil
        } catch {
            // Keep the cached list: offline, or a project without 0023 yet.
            lastError = Self.message(for: error)
        }
    }

    /// Creates a budget shared with `friend`. Returns nil with `lastError` set when it fails.
    func create(name: String, limit: Decimal?, period: BudgetPeriod, isFixed: Bool, iconName: String?, colorName: String?, currencyCode: String? = nil, feePercent: Decimal? = nil, with friend: Friend) async -> SharedBudget? {
        guard friend.linkedUserID != nil, let connectionID = friend.connectionID else {
            lastError = "Connect with \(friend.name) first"
            return nil
        }
        do {
            let row: RemoteSharedBudget = try await client.from("shared_budgets")
                .insert(SharedBudgetInsert(connection_id: connectionID, name: name.trimmingCharacters(in: .whitespaces), limit_amount: limit, period: SharedBudget.serverPeriod(period), icon_name: iconName, color_name: colorName, is_fixed: isFixed, currency_code: currencyCode, fee_percent: feePercent))
                .select(Self.columns)
                .single()
                .execute()
                .value
            let budget = Self.budget(from: row)
            budgets.append(budget)
            budgets.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            saveCache()
            lastError = nil
            return budget
        } catch {
            lastError = Self.message(for: error)
            return nil
        }
    }

    func update(_ budget: SharedBudget, name: String, limit: Decimal?, period: BudgetPeriod, isFixed: Bool, iconName: String?, colorName: String?, currencyCode: String? = nil, feePercent: Decimal? = nil) async -> Bool {
        do {
            try await client.from("shared_budgets")
                .update(SharedBudgetUpdate(name: name.trimmingCharacters(in: .whitespaces), limit_amount: limit, period: SharedBudget.serverPeriod(period), icon_name: iconName, color_name: colorName, is_fixed: isFixed, currency_code: currencyCode, fee_percent: feePercent))
                .eq("id", value: budget.id)
                .execute()
            if let index = budgets.firstIndex(where: { $0.id == budget.id }) {
                budgets[index].name = name.trimmingCharacters(in: .whitespaces)
                budgets[index].limit = limit
                budgets[index].period = period
                budgets[index].fixed = isFixed
                budgets[index].iconName = iconName
                budgets[index].colorName = colorName
                budgets[index].currencyCode = currencyCode
                budgets[index].feePercent = feePercent
            }
            saveCache()
            lastError = nil
            return true
        } catch {
            lastError = Self.message(for: error)
            return false
        }
    }

    /// Deletes the budget for both people. Its expenses stay; the server clears their tag.
    func delete(_ budget: SharedBudget) async -> Bool {
        do {
            try await client.from("shared_budgets").delete().eq("id", value: budget.id).execute()
            budgets.removeAll { $0.id == budget.id }
            saveCache()
            lastError = nil
            return true
        } catch {
            lastError = Self.message(for: error)
            return false
        }
    }

    /// Signing out: forget the list on this device.
    func clear() {
        budgets = []
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(Self.cachePrefix) {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: Cache

    /// The list is read at launch, before the sign-in is confirmed, so it starts empty. Shows the
    /// saved copy until the server answers, and keeps it if the server can't be reached.
    func restoreCacheIfEmpty(owner: UUID) {
        if budgets.isEmpty {
            budgets = Self.loadCache(from: defaults, owner: owner)
        }
    }

    private static let cachePrefix = "sharedBudgets."
    private static let columns = "id, connection_id, name, limit_amount, period, icon_name, color_name, is_fixed, currency_code, fee_percent"

    private func saveCache() {
        guard let owner = AuthService.shared.syncUserID else { return }
        Self.saveCache(budgets, to: defaults, owner: owner)
    }

    static func saveCache(_ budgets: [SharedBudget], to defaults: UserDefaults, owner: UUID) {
        defaults.set(try? JSONEncoder().encode(budgets), forKey: cachePrefix + owner.uuidString)
    }

    private static func loadCache(from defaults: UserDefaults, owner: UUID?) -> [SharedBudget] {
        guard let owner, let data = defaults.data(forKey: cachePrefix + owner.uuidString) else { return [] }
        return (try? JSONDecoder().decode([SharedBudget].self, from: data)) ?? []
    }

    private static func budget(from row: RemoteSharedBudget) -> SharedBudget {
        SharedBudget(id: row.id, connectionID: row.connection_id, name: row.name, limit: row.limit_amount, period: SharedBudget.period(fromServer: row.period), iconName: row.icon_name, colorName: row.color_name, fixed: row.is_fixed, currencyCode: row.currency_code, feePercent: row.fee_percent)
    }

    private static func message(for error: Error) -> String {
        if error is URLError {
            return "You're offline. Try again when you're connected."
        }
        return "Couldn't save the shared budget. \(error.localizedDescription)"
    }
}
