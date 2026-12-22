import Foundation

// MARK: - Account

struct UserProfile: Codable, Equatable, Sendable {
    var name: String
    var account: String
    var isVerified: Bool
}

// MARK: - Balance

struct BalanceSummary: Codable, Equatable, Sendable {
    var toppedUp: Double
    var granted: Double
    var currency: String
    var totalConsumed: Double?

    static let zero = BalanceSummary(toppedUp: 0, granted: 0, currency: "CNY", totalConsumed: nil)

    var total: Double { toppedUp + granted }
}

// MARK: - Usage

struct UsageBucket: Codable, Equatable, Sendable, Identifiable {
    var dateKey: String       // "yyyy-MM-dd" in the queried time zone
    var hour: Int             // 0...23 in the queried time zone
    var model: String
    var keyId: String
    var keyName: String
    var cacheHitTokens: Int
    var cacheMissTokens: Int
    var outputTokens: Int
    var requests: Int
    var cost: Double

    var id: String { "\(dateKey)|\(hour)|\(keyId)|\(model)" }

    var totalTokens: Int { cacheHitTokens + cacheMissTokens + outputTokens }

    func merging(_ other: UsageBucket) -> UsageBucket {
        UsageBucket(
            dateKey: dateKey,
            hour: hour,
            model: model.isEmpty ? other.model : model,
            keyId: keyId,
            keyName: keyName.isEmpty ? other.keyName : keyName,
            cacheHitTokens: cacheHitTokens + other.cacheHitTokens,
            cacheMissTokens: cacheMissTokens + other.cacheMissTokens,
            outputTokens: outputTokens + other.outputTokens,
            requests: requests + other.requests,
            cost: cost + other.cost
        )
    }

    /// Merge buckets that belong to the same (day, hour, key, model) slot.
    static func merge(_ buckets: [UsageBucket]) -> [UsageBucket] {
        var map: [String: UsageBucket] = [:]
        for bucket in buckets {
            if let existing = map[bucket.id] {
                map[bucket.id] = existing.merging(bucket)
            } else {
                map[bucket.id] = bucket
            }
        }
        return map.values.sorted {
            if $0.dateKey != $1.dateKey { return $0.dateKey < $1.dateKey }
            if $0.hour != $1.hour { return $0.hour < $1.hour }
            if $0.model != $1.model { return $0.model < $1.model }
            return $0.keyId < $1.keyId
        }
    }
}

struct UsageData: Codable, Equatable, Sendable {
    var buckets: [UsageBucket]

    static let empty = UsageData(buckets: [])
}

struct DailyUsage: Codable, Equatable, Identifiable, Sendable {
    var date: Date
    var cacheHitTokens: Int
    var cacheMissTokens: Int
    var outputTokens: Int
    var requests: Int
    var cost: Double

    var id: Date { date }
    var totalTokens: Int { cacheHitTokens + cacheMissTokens + outputTokens }

    static func zero(date: Date) -> DailyUsage {
        DailyUsage(date: date, cacheHitTokens: 0, cacheMissTokens: 0, outputTokens: 0, requests: 0, cost: 0)
    }
}

struct UsageGroup: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var tokens: Int
    var cost: Double
    var requests: Int
    var share: Double
}

struct UsageTotals: Codable, Equatable, Sendable {
    var tokens: Int
    var cacheHitTokens: Int
    var cacheMissTokens: Int
    var outputTokens: Int
    var requests: Int
    var cost: Double

    static let zero = UsageTotals(tokens: 0, cacheHitTokens: 0, cacheMissTokens: 0, outputTokens: 0, requests: 0, cost: 0)
}

struct UsageStats: Codable, Equatable, Sendable {
    var daily: [DailyUsage]
    var models: [UsageGroup]
    var keys: [UsageGroup]
    var totals: UsageTotals
    var buckets: [UsageBucket]
    var start: Date
    var end: Date

    static let empty = UsageStats(
        daily: [],
        models: [],
        keys: [],
        totals: .zero,
        buckets: [],
        start: Date(timeIntervalSince1970: 0),
        end: Date(timeIntervalSince1970: 0)
    )
}

// MARK: - Billing

struct BillingRecord: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable {
        case recharge
        case gift
    }

    var id: String
    var kind: Kind
    var amount: Double
    var currency: String
    var channel: String
    var status: String
    var date: Date

    var title: String { kind == .recharge ? "充值" : "赠送" }
    var detail: String { channel.isEmpty ? status : "\(channel) · \(status)" }
}

// MARK: - Usage selection

enum UsageSelection: Hashable, Sendable {
    case lastDays(Int)
    case month(year: Int, month: Int)

    var cacheKey: String {
        switch self {
        case .lastDays(let days): return "days-\(days)"
        case .month(let year, let month): return String(format: "month-%04d-%02d", year, month)
        }
    }

    var title: String {
        switch self {
        case .lastDays(let days): return "\(days)天"
        case .month: return "按月"
        }
    }

    /// The queried range, in local time. `end` is inclusive.
    func range(now: Date = Date(), calendar: Calendar = .current) -> (start: Date, end: Date) {
        switch self {
        case .lastDays(let days):
            let count = max(1, days)
            let today = calendar.startOfDay(for: now)
            let start = calendar.date(byAdding: .day, value: -(count - 1), to: today) ?? today
            return (start, now)
        case .month(let year, let month):
            let components = DateComponents(year: year, month: month, day: 1)
            let start = calendar.date(from: components) ?? calendar.startOfDay(for: now)
            let nextMonth = calendar.date(byAdding: .month, value: 1, to: start) ?? start
            let endOfMonth = nextMonth.addingTimeInterval(-1)
            return (start, min(now, endOfMonth))
        }
    }
}

// MARK: - Widget snapshot (shared with widget extension)

struct WidgetSnapshot: Codable, Equatable, Sendable {
    var balance: Double?
    var toppedUp: Double?
    var granted: Double?
    var todayCost: Double?
    var todayTokens: Int?
    var monthTokens: Int?
    var monthCost: Double?
    var bars: [Double]
    var updatedAt: Date?
    var account: String?

    static let placeholder = WidgetSnapshot(
        balance: nil,
        toppedUp: nil,
        granted: nil,
        todayCost: nil,
        todayTokens: nil,
        monthTokens: nil,
        monthCost: nil,
        bars: [],
        updatedAt: nil,
        account: nil
    )

    static let sample = WidgetSnapshot(
        balance: 128.46,
        toppedUp: 100.00,
        granted: 28.46,
        todayCost: 3.21,
        todayTokens: 1_240_000,
        monthTokens: 128_600_000,
        monthCost: 87.32,
        bars: [0.38, 0.56, 0.45, 0.74, 0.60, 0.92, 0.68],
        updatedAt: Date(),
        account: "138****8888"
    )
}
