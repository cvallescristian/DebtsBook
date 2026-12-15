import Foundation

/// Today's exchange rates from Frankfurter (free, no key, European Central Bank rates updated once a
/// working day). Only the two currency codes are sent. The last rate per pair is kept on the device,
/// so it still works offline.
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

    /// The last rate saved on this device, however old.
    func cachedQuote(from: String, to: String) -> Quote? {
        guard let data = defaults.data(forKey: Self.cachePrefix + from + to) else { return nil }
        return try? JSONDecoder().decode(Quote.self, from: data)
    }

    /// Today's rate, or the last saved one when offline. nil when there's no live rate for the pair
    /// and none was saved.
    func quote(from: String, to: String) async -> Quote? {
        let cached = cachedQuote(from: from, to: to)
        guard CurrencyConversion.hasLiveRate(from: from, to: to) else { return cached }
        if let cached, Date().timeIntervalSince(cached.fetchedAt) < Self.maxAge {
            return cached
        }
        var components = URLComponents(string: "https://api.frankfurter.dev/v1/latest")!
        components.queryItems = [URLQueryItem(name: "base", value: from), URLQueryItem(name: "symbols", value: to)]
        guard let url = components.url else { return cached }
        do {
            let (data, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let parsed = Self.parse(data, to: to) else { return cached }
            let quote = Quote(rate: parsed.rate, day: parsed.day, fetchedAt: Date())
            defaults.set(try? JSONEncoder().encode(quote), forKey: Self.cachePrefix + from + to)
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
