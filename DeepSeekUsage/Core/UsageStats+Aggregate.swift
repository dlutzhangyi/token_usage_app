import Foundation

extension UsageStats {
    /// Aggregate hourly buckets into daily totals and per-model / per-key rankings.
    /// Days without usage are filled with zero values so charts keep a continuous axis.
    static func aggregate(buckets: [UsageBucket],
                          start: Date,
                          end: Date,
                          timeZone: TimeZone = .current) -> UsageStats {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let startDay = calendar.startOfDay(for: start)
        let endDay = calendar.startOfDay(for: max(start, end))
        let dateKeys = DateKeyGenerator.calendarKeys(from: startDay, to: endDay, timeZone: timeZone)

        let keyIndex = Dictionary(uniqueKeysWithValues: dateKeys.enumerated().map { ($1, $0) })

        var daily = dateKeys.map { key -> DailyUsage in
            let components = key.split(separator: "-").compactMap { Int($0) }
            var date = startDay
            if components.count == 3,
               let parsed = calendar.date(from: DateComponents(year: components[0], month: components[1], day: components[2])) {
                date = parsed
            }
            return .zero(date: date)
        }

        struct Acc {
            var tokens = 0
            var cost = 0.0
            var requests = 0
        }
        var modelAcc: [String: Acc] = [:]
        var keyAcc: [String: Acc] = [:]
        var modelNames: [String: String] = [:]
        var keyNames: [String: String] = [:]

        var totals = UsageTotals.zero

        for bucket in buckets {
            let tokens = bucket.totalTokens
            totals.tokens += tokens
            totals.cacheHitTokens += bucket.cacheHitTokens
            totals.cacheMissTokens += bucket.cacheMissTokens
            totals.outputTokens += bucket.outputTokens
            totals.requests += bucket.requests
            totals.cost += bucket.cost

            if let index = keyIndex[bucket.dateKey] {
                daily[index].cacheHitTokens += bucket.cacheHitTokens
                daily[index].cacheMissTokens += bucket.cacheMissTokens
                daily[index].outputTokens += bucket.outputTokens
                daily[index].requests += bucket.requests
                daily[index].cost += bucket.cost
            }

            let modelName = bucket.model.isEmpty ? "未知模型" : bucket.model
            var m = modelAcc[modelName] ?? Acc()
            m.tokens += tokens; m.cost += bucket.cost; m.requests += bucket.requests
            modelAcc[modelName] = m
            modelNames[modelName] = modelName

            let keyId = bucket.keyId.isEmpty ? "default" : bucket.keyId
            let keyName = bucket.keyName.isEmpty ? "默认 Key" : bucket.keyName
            keyNames[keyId] = keyName
            var k = keyAcc[keyId] ?? Acc()
            k.tokens += tokens; k.cost += bucket.cost; k.requests += bucket.requests
            keyAcc[keyId] = k
        }

        let totalTokens = max(totals.tokens, 1)
        let models: [UsageGroup] = modelAcc.map { name, acc in
            UsageGroup(id: name,
                       name: modelNames[name] ?? name,
                       tokens: acc.tokens,
                       cost: acc.cost,
                       requests: acc.requests,
                       share: Double(acc.tokens) / Double(totalTokens))
        }.sorted { ($0.cost, $0.tokens) > ($1.cost, $1.tokens) }

        let keys: [UsageGroup] = keyAcc.map { id, acc in
            UsageGroup(id: id,
                       name: keyNames[id] ?? id,
                       tokens: acc.tokens,
                       cost: acc.cost,
                       requests: acc.requests,
                       share: Double(acc.tokens) / Double(totalTokens))
        }.sorted { ($0.cost, $0.tokens) > ($1.cost, $1.tokens) }

        return UsageStats(
            daily: daily,
            models: models,
            keys: keys,
            totals: totals,
            buckets: buckets,
            start: start,
            end: end
        )
    }
}

enum DateKeyGenerator {
    static func calendarKey(for date: Date, timeZone: TimeZone) -> (key: String, hour: Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day, .hour], from: date)
        let key = String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
        return (key, c.hour ?? 0)
    }

    static func keys(from startDay: Date, to endDay: Date, timeZone: TimeZone) -> [String] {
        calendarKeys(from: startDay, to: endDay, timeZone: timeZone)
    }

    static func calendarKeys(from startDay: Date, to endDay: Date, timeZone: TimeZone) -> [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var keys: [String] = []
        var cursor = calendar.startOfDay(for: startDay)
        let last = calendar.startOfDay(for: endDay)
        var guardCount = 0
        while cursor <= last && guardCount < 400 {
            keys.append(calendarKey(for: cursor, timeZone: timeZone).key)
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor), next > cursor else { break }
            cursor = next
            guardCount += 1
        }
        return keys
    }
}
