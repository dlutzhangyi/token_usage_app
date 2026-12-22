#if DEBUG
import Foundation

/// Deterministic sample data used only for Simulator screenshots / UI checks
/// when the app is launched with the `-demo 1` argument in Debug builds.
struct MockDeepSeekAPI: DeepSeekService {
    let buckets: [UsageBucket]
    let referenceNow: Date

    init(now: Date = Date()) {
        self.referenceNow = now
        self.buckets = MockDeepSeekAPI.generateBuckets(now: now)
    }

    func fetchProfile() async throws -> UserProfile {
        UserProfile(name: "DeepSeek 用户", account: "138****8888", isVerified: true)
    }

    func fetchSummary() async throws -> BalanceSummary {
        BalanceSummary(toppedUp: 100.00, granted: 28.46, currency: "CNY", totalConsumed: 412.50)
    }

    func fetchUsage(start: Date, end: Date, timeZone: TimeZone) async throws -> UsageData {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let filtered = buckets.filter { bucket in
            let parts = bucket.dateKey.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3,
                  let day = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: bucket.hour)) else {
                return false
            }
            return day >= start && day <= end
        }
        return UsageData(buckets: UsageBucket.merge(filtered))
    }

    func fetchHourlyUsage(day: Date, timeZone: TimeZone) async throws -> UsageData {
        let key = DateKeyGenerator.calendarKey(for: day, timeZone: timeZone).key
        let filtered = buckets.filter { $0.dateKey == key }
        return UsageData(buckets: UsageBucket.merge(filtered))
    }

    func fetchInvoices() async throws -> [BillingRecord] {
        let calendar = Calendar.current
        func date(daysAgo: Int, hour: Int, minute: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: referenceNow) ?? referenceNow
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }
        return [
            BillingRecord(id: "pay-demo-1", kind: .recharge, amount: 100.00, currency: "CNY",
                          channel: "微信支付", status: "已支付", date: date(daysAgo: 4, hour: 14, minute: 26)),
            BillingRecord(id: "gift-demo-1", kind: .gift, amount: 10.00, currency: "CNY",
                          channel: "新用户赠送", status: "已发放", date: date(daysAgo: 21, hour: 10, minute: 0)),
            BillingRecord(id: "pay-demo-2", kind: .recharge, amount: 50.00, currency: "CNY",
                          channel: "支付宝", status: "已支付", date: date(daysAgo: 32, hour: 9, minute: 12)),
            BillingRecord(id: "gift-demo-2", kind: .gift, amount: 5.00, currency: "CNY",
                          channel: "活动赠送", status: "已发放", date: date(daysAgo: 49, hour: 18, minute: 40)),
            BillingRecord(id: "pay-demo-3", kind: .recharge, amount: 100.00, currency: "CNY",
                          channel: "微信支付", status: "已支付", date: date(daysAgo: 70, hour: 20, minute: 5))
        ]
    }

    // MARK: Sample generation

    private static let hourWeights: [(hour: Int, weight: Double)] = [
        (9, 0.05), (10, 0.11), (11, 0.12), (14, 0.10), (15, 0.14),
        (16, 0.16), (17, 0.13), (20, 0.11), (21, 0.08)
    ]

    static func generateBuckets(now: Date) -> [UsageBucket] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let currentHour = calendar.component(.hour, from: now)
        let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? today
        let dayOfMonth = calendar.component(.day, from: now)

        // Fixed daily target tokens (1.24M today, 128.6M this month, ¥3.21 / ¥87.32).
        let todayTokens = 1_240_000
        let todayCost = 3.21
        let monthTargetTokens = 128_600_000
        let monthTargetCost = 87.32

        let pattern: [Double] = [3.4, 4.8, 3.9, 5.6, 4.6, 6.4, 5.1]
        let previousMonthDays = max(dayOfMonth - 1, 0)

        var weightsByDayOffset: [Int: Double] = [:]
        for offset in 1...previousMonthDays {
            weightsByDayOffset[offset] = pattern[(offset - 1) % pattern.count]
        }
        let weightSum = weightsByDayOffset.values.reduce(0, +)
        let remainingTokens = Double(max(monthTargetTokens - todayTokens, 0))
        let remainingCost = max(monthTargetCost - todayCost, 0)
        let unitCost = monthTargetCost / Double(monthTargetTokens)

        let modelKeys: [(model: String, keyId: String, keyName: String, share: Double)] = [
            ("DeepSeek-V3.2", "key-demo-default", "默认 Key", 0.82 * 0.86),
            ("DeepSeek-V3.2", "key-demo-dev", "dev-key", 0.82 * 0.14),
            ("DeepSeek-R1", "key-demo-default", "默认 Key", 0.18 * 0.86),
            ("DeepSeek-R1", "key-demo-dev", "dev-key", 0.18 * 0.14)
        ]

        var result: [UsageBucket] = []

        // Days from 45 days ago through today.
        for daysAgo in stride(from: 45, through: 0, by: -1) {
            guard let day = calendar.date(byAdding: .day, value: -daysAgo, to: today) else { continue }
            let inCurrentMonth = day >= monthStart
            let dayTokens: Double
            let dayCost: Double
            if daysAgo == 0 {
                dayTokens = Double(todayTokens)
                dayCost = todayCost
            } else if inCurrentMonth, previousMonthDays > 0 {
                let weight = weightsByDayOffset[daysAgo] ?? 1
                dayTokens = weightSum > 0 ? remainingTokens * (weight / weightSum) : 0
                dayCost = weightSum > 0 ? remainingCost * (weight / weightSum) : 0
            } else {
                let base = pattern[(daysAgo + 3) % pattern.count] * 1_000_000
                dayTokens = base
                dayCost = base * unitCost
            }

            let key = DateKeyGenerator.calendarKey(for: day, timeZone: .current).key
            var weights = hourWeights
            if daysAgo == 0 {
                weights = hourWeights.filter { $0.hour <= currentHour }
                if weights.isEmpty { weights = [(currentHour, 1.0)] }
            }
            let totalWeight = weights.reduce(0.0) { $0 + $1.weight }

            for hourEntry in weights {
                let hourShare = hourEntry.weight / totalWeight
                let hourTokens = dayTokens * hourShare
                let hourCost = dayCost * hourShare
                let requests = Int((hourTokens / 965.0).rounded())

                for combo in modelKeys {
                    let tokens = Int((hourTokens * combo.share).rounded())
                    let cost = hourCost * combo.share
                    let req = Int((Double(requests) * combo.share).rounded())
                    let hit = Int(Double(tokens) * 0.55)
                    let miss = Int(Double(tokens) * 0.30)
                    let output = tokens - hit - miss
                    result.append(UsageBucket(
                        dateKey: key,
                        hour: hourEntry.hour,
                        model: combo.model,
                        keyId: combo.keyId,
                        keyName: combo.keyName,
                        cacheHitTokens: hit,
                        cacheMissTokens: miss,
                        outputTokens: output,
                        requests: req,
                        cost: cost
                    ))
                }
            }
        }

        return UsageBucket.merge(result)
    }
}
#endif
