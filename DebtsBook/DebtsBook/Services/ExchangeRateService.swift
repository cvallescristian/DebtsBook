import Foundation

/// Exchange rates from Frankfurter (free, no key, European Central Bank rates updated once a working
/// day): today's, or a past day's for a backdated expense. Only the two currency codes (and the day)
/// are sent. Rates are kept on the device, so they still work offline.
@MainActor
final class ExchangeRateService {
    static let shared = ExchangeRateService()

    struct Quote: Codable, Equatable {
        /// 1 unit of the paid currency in the home currency.
        let rate: Decimal
        /// The day the rate is from, e.g. "2026-12-14".
        let day: String
        let fetchedAt: Date
    }

    private static let cachePrefix = "exchangeRate."
    /// Rates change once a day, so a fresher fetch wouldn't give anything new.
    private static let maxAge: TimeInterval = 6 * 60 * 60

    private let defaults: UserDefaults
    private let session: URLSession

    init(defaults: UserDefaults = .standard, session: URLSession = .shared) {
        self.defaults = defaults
        self.session = session
    }

    /// "2026-12-14" in the device's calendar.
    nonisolated static func dayString(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// A past day's rate never changes, so it's kept under its own key. Today and later use the
    /// latest rate.
    private func cacheKey(from: String, to: String, on date: Date) -> String {
        let key = Self.cachePrefix + from + to
        return isPast(date) ? key + "." + Self.dayString(date) : key
    }

    private func isPast(_ date: Date) -> Bool {
        date < Calendar.current.startOfDay(for: Date())
    }

    /// The rate saved on this device for that day (the latest one for today), however old.
    func cachedQuote(from: String, to: String, on date: Date = Date()) -> Quote? {
        guard let data = defaults.data(forKey: cacheKey(from: from, to: to, on: date)) else { return nil }
        return try? JSONDecoder().decode(Quote.self, from: data)
    }

    /// The rate for the expense's day, or the saved one when offline. nil when there's no live rate
    /// for the pair and none was saved.
    func quote(from: String, to: String, on date: Date = Date()) async -> Quote? {
        let cached = cachedQuote(from: from, to: to, on: date)
        guard CurrencyConversion.hasLiveRate(from: from, to: to) else { return cached }
        let past = isPast(date)
        if let cached, past || Date().timeIntervalSince(cached.fetchedAt) < Self.maxAge {
            return cached
        }
        let path = past ? Self.dayString(date) : "latest"
        var components = URLComponents(string: "https://api.frankfurter.dev/v1/\(path)")!
        components.queryItems = [URLQueryItem(name: "base", value: from), URLQueryItem(name: "symbols", value: to)]
        guard let url = components.url else { return cached }
        var request = URLRequest(url: url)
        // Fail fast offline instead of the default minute-long wait.
        request.timeoutInterval = 10
        do {
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let parsed = Self.parse(data, to: to) else { return cached }
            let quote = Quote(rate: parsed.rate, day: parsed.day, fetchedAt: Date())
            defaults.set(try? JSONEncoder().encode(quote), forKey: cacheKey(from: from, to: to, on: date))
            return quote
        } catch {
            return cached
        }
    }

    /// Reads `{"base":"AUD","date":"2026-12-14","rates":{"NZD":1.2086}}`.
    nonisolated static func parse(_ data: Data, to: String) -> (rate: Decimal, day: String)? {
        struct Response: Decodable {
            let date: String
            let rates: [String: Decimal]
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data),
              let rate = response.rates[to], rate > 0 else { return nil }
        return (CurrencyConversion.roundedRate(rate), response.date)
    }
}
