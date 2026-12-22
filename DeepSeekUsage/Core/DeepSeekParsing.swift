import Foundation

/// Parsers for the payloads returned by platform.deepseek.com's web console APIs.
/// Kept separate from networking so field changes can be fixed in one place and
/// covered by fixture-based unit tests.
enum DeepSeekParsing {

    // MARK: Profile

    static func profile(from raw: Any?) -> UserProfile? {
        guard let map = JSON.dictionary(raw) else { return nil }
        let profile = JSON.firstDictionary(map, ["id_profile"]) ?? [:]
        let name = JSON.firstString(map, ["nickname", "name"])
            ?? JSON.firstString(profile, ["name", "nickname"])
            ?? "DeepSeek 用户"
        let phone = JSON.firstString(map, ["mobile", "mobile_number", "phone"])
        let email = JSON.firstString(map, ["email"])
        let account = Masking.account(phone: phone, email: email)
        var verified = false
        if let id = JSON.firstString(map, ["identity_verification_id"]) {
            verified = !id.isEmpty
        } else if let flag = JSON.bool(map["verified"]) {
            verified = flag
        }
        return UserProfile(name: name, account: account, isVerified: verified)
    }

    // MARK: Balance

    static func summary(from raw: Any?) -> BalanceSummary {
        guard let map = JSON.dictionary(raw) else { return .zero }

        // Current shape: normal_wallets / bonus_wallets / total_costs
        let normal = JSON.firstArray(map, ["normal_wallets"]) ?? []
        let bonus = JSON.firstArray(map, ["bonus_wallets"]) ?? []
        let costs = JSON.firstArray(map, ["total_costs"]) ?? []

        func sumWallets(_ wallets: [Any]) -> Double {
            wallets.reduce(0) { partial, item in
                guard let wallet = JSON.dictionary(item) else { return partial }
                return partial + (JSON.double(wallet["balance"]) ?? 0)
            }
        }

        let toppedUp = sumWallets(normal)
        let granted = sumWallets(bonus)
        let consumed = costs.reduce(0.0) { partial, item in
            guard let cost = JSON.dictionary(item) else { return partial }
            return partial + (JSON.double(cost["amount"]) ?? 0)
        }

        if !normal.isEmpty || !bonus.isEmpty {
            return BalanceSummary(toppedUp: toppedUp, granted: granted, currency: "CNY", totalConsumed: consumed)
        }

        // Older shape: balance_infos array
        if let infos = JSON.firstArray(map, ["balance_infos"]) {
            var totalToppedUp = 0.0
            var totalGranted = 0.0
            var currency = "CNY"
            for item in infos {
                guard let info = JSON.dictionary(item) else { continue }
                totalToppedUp += JSON.double(info["topped_up_balance"]) ?? 0
                totalGranted += JSON.double(info["granted_balance"]) ?? 0
                if let c = JSON.firstString(info, ["currency"]) { currency = c }
            }
            return BalanceSummary(toppedUp: totalToppedUp, granted: totalGranted, currency: currency,
                                  totalConsumed: consumed > 0 ? consumed : nil)
        }

        // Flat fallback
        let flatToppedUp = JSON.double(map["topped_up_balance"])
        let flatGranted = JSON.double(map["granted_balance"])
        if flatToppedUp != nil || flatGranted != nil {
            return BalanceSummary(toppedUp: flatToppedUp ?? 0, granted: flatGranted ?? 0,
                                  currency: JSON.firstString(map, ["currency"]) ?? "CNY",
                                  totalConsumed: consumed > 0 ? consumed : nil)
        }

        return BalanceSummary(toppedUp: toppedUp, granted: granted, currency: "CNY",
                              totalConsumed: consumed > 0 ? consumed : nil)
    }

    // MARK: Usage amount

    static func amountBuckets(from raw: Any?, timeZone: TimeZone) -> [UsageBucket] {
        guard let map = JSON.dictionary(raw),
              let series = JSON.firstArray(map, ["series"]) else { return [] }
        var result: [UsageBucket] = []
        for seriesItem in series {
            guard let s = JSON.dictionary(seriesItem) else { continue }
            let (keyId, keyName) = keyInfo(from: s)
            let model = modelName(from: s["model"])
            guard let buckets = JSON.firstArray(s, ["buckets"]) else { continue }
            for item in buckets {
                guard let bucket = JSON.dictionary(item),
                      let time = JSON.unixDate(bucket["time"]) else { continue }
                let (dateKey, hour) = DateKeyGenerator.calendarKey(for: time, timeZone: timeZone)
                let usage = JSON.dictionary(bucket["usage"]) ?? [:]
                let hit = JSON.int(usage["PROMPT_CACHE_HIT_TOKEN"]) ?? 0
                let miss = JSON.int(usage["PROMPT_CACHE_MISS_TOKEN"]) ?? 0
                let output = JSON.int(usage["RESPONSE_TOKEN"]) ?? 0
                let requests = JSON.int(usage["REQUEST"]) ?? 0
                if hit == 0 && miss == 0 && output == 0 && requests == 0 { continue }
                result.append(UsageBucket(
                    dateKey: dateKey, hour: hour, model: model, keyId: keyId, keyName: keyName,
                    cacheHitTokens: hit, cacheMissTokens: miss, outputTokens: output,
                    requests: requests, cost: 0
                ))
            }
        }
        return result
    }

    // MARK: Usage cost

    static func costBuckets(from raw: Any?, timeZone: TimeZone) -> [UsageBucket] {
        guard let raw else { return [] }
        var seriesList: [Any] = []

        if let array = raw as? [Any] {
            for entry in array {
                guard let dict = JSON.dictionary(entry) else { continue }
                if let s = JSON.firstArray(dict, ["series"]) {
                    seriesList.append(contentsOf: s)
                } else if let total = JSON.firstArray(dict, ["total"]) {
                    seriesList.append(contentsOf: total)
                }
            }
        } else if let map = JSON.dictionary(raw) {
            if let s = JSON.firstArray(map, ["series"]) {
                seriesList.append(contentsOf: s)
            }
            if let blocks = JSON.firstArray(map, ["data"]) {
                for block in blocks {
                    guard let dict = JSON.dictionary(block) else { continue }
                    if let s = JSON.firstArray(dict, ["series"]) {
                        seriesList.append(contentsOf: s)
                    }
                }
            }
        }

        var result: [UsageBucket] = []
        for seriesItem in seriesList {
            guard let s = JSON.dictionary(seriesItem) else { continue }
            let (keyId, keyName) = keyInfo(from: s)
            let model = modelName(from: s["model"])
            guard let buckets = JSON.firstArray(s, ["buckets"]) else { continue }
            for item in buckets {
                guard let bucket = JSON.dictionary(item),
                      let time = JSON.unixDate(bucket["time"]) else { continue }
                let cost = JSON.double(bucket["cost"]) ?? 0
                if cost == 0 { continue }
                let (dateKey, hour) = DateKeyGenerator.calendarKey(for: time, timeZone: timeZone)
                result.append(UsageBucket(
                    dateKey: dateKey, hour: hour, model: model, keyId: keyId, keyName: keyName,
                    cacheHitTokens: 0, cacheMissTokens: 0, outputTokens: 0,
                    requests: 0, cost: cost
                ))
            }
        }
        return result
    }

    static func merge(amount: [UsageBucket], cost: [UsageBucket]) -> [UsageBucket] {
        UsageBucket.merge(amount + cost)
    }

    private static func keyInfo(from series: [String: Any]) -> (id: String, name: String) {
        guard let apiKey = JSON.dictionary(series["api_key"]) else { return ("", "") }
        var id = JSON.firstString(apiKey, ["tracking_id", "id"]) ?? ""
        if id.lowercased() == "null" { id = "" }
        let name = JSON.firstString(apiKey, ["name"]) ?? ""
        return (id, name)
    }

    static func modelName(from raw: Any?) -> String {
        if let string = JSON.string(raw), !string.isEmpty { return string }
        if let dict = JSON.dictionary(raw) {
            for key in ["name", "label", "model", "model_name", "id"] {
                if let value = JSON.string(dict[key]), !value.isEmpty { return value }
            }
        }
        return "未知模型"
    }

    // MARK: Invoices / billing

    static func invoices(from raw: Any?) -> [BillingRecord] {
        guard let root = JSON.dictionary(raw) else { return [] }
        let invoices = JSON.firstDictionary(root, ["invoices"]) ?? root
        let payments = JSON.firstArray(invoices, ["payment_orders", "paymentOrders"]) ?? []
        let bonuses = JSON.firstArray(invoices, ["bonus_orders", "bonusOrders"]) ?? []

        var result: [BillingRecord] = []

        for (index, item) in payments.enumerated() {
            guard let order = JSON.dictionary(item) else { continue }
            let amount = JSON.double(order["amount"]) ?? 0
            let rawStatus = JSON.firstString(order, ["payment_order_status", "status", "state"]) ?? ""
            let rawChannel = JSON.firstString(order, ["payment_channel", "channel", "pay_method", "payment_method_type"]) ?? ""
            let date = JSON.unixDate(order["paid_at"]) ?? JSON.unixDate(order["inserted_at"]) ?? JSON.unixDate(order["created_at"]) ?? Date()
            let id = JSON.firstString(order, ["payment_order_id", "id", "order_id"]) ?? "pay-\(index)-\(Int(date.timeIntervalSince1970))"
            result.append(BillingRecord(
                id: "pay-\(id)",
                kind: .recharge,
                amount: amount,
                currency: JSON.firstString(order, ["currency"]) ?? "CNY",
                channel: channelName(rawChannel),
                status: paymentStatus(rawStatus),
                date: date
            ))
        }

        for (index, item) in bonuses.enumerated() {
            guard let order = JSON.dictionary(item) else { continue }
            let amount = JSON.double(order["amount"]) ?? 0
            let rawStatus = JSON.firstString(order, ["bonus_order_status", "status", "state"]) ?? ""
            let date = JSON.unixDate(order["inserted_at"]) ?? JSON.unixDate(order["created_at"]) ?? JSON.unixDate(order["paid_at"]) ?? Date()
            let id = JSON.firstString(order, ["id", "bonus_order_id"]) ?? "gift-\(index)-\(Int(date.timeIntervalSince1970))"
            let channel = noteText(order["note"]) ?? "赠送"
            result.append(BillingRecord(
                id: "gift-\(id)",
                kind: .gift,
                amount: amount,
                currency: JSON.firstString(order, ["currency"]) ?? "CNY",
                channel: channel,
                status: bonusStatus(rawStatus),
                date: date
            ))
        }

        return result.sorted {
            if $0.date != $1.date { return $0.date > $1.date }
            return $0.id < $1.id
        }
    }

    private static func noteText(_ raw: Any?) -> String? {
        if let s = JSON.string(raw), !s.isEmpty, s.lowercased() != "null" { return s }
        if let dict = JSON.dictionary(raw) {
            let zh = JSON.firstString(dict, ["zh", "zh_cn", "zh-CN"])
            let en = JSON.firstString(dict, ["en"])
            return zh ?? en
        }
        return nil
    }

    static func channelName(_ raw: String) -> String {
        let upper = raw.uppercased()
        if upper.contains("WECHAT") || upper.contains("WX") { return "微信支付" }
        if upper.contains("ALIPAY") { return "支付宝" }
        if upper.contains("BANK") || upper.contains("STRIPE") || upper.contains("CARD") { return "银行卡" }
        return raw.isEmpty ? "在线支付" : raw
    }

    static func paymentStatus(_ raw: String) -> String {
        let upper = raw.uppercased().replacingOccurrences(of: " ", with: "")
        if upper.isEmpty { return "已支付" }
        if upper.contains("UNPAID") || upper.contains("NOT_PAID") || upper.contains("NOTPAID") || upper.contains("PENDING") || upper.contains("WAIT") {
            return "待支付"
        }
        if upper.contains("REFUND") { return "已退款" }
        if upper.contains("CLOSE") { return "已关闭" }
        if upper.contains("CANCEL") { return "已取消" }
        if upper.contains("FAIL") { return "支付失败" }
        if upper.contains("SUCCESS") || upper.contains("PAID") || upper.contains("COMPLETED") { return "已支付" }
        return raw
    }

    static func bonusStatus(_ raw: String) -> String {
        let upper = raw.uppercased().replacingOccurrences(of: " ", with: "")
        if upper.isEmpty { return "已发放" }
        if upper.contains("EXPIRE") { return "已过期" }
        if upper.contains("USED") { return "已用完" }
        if upper.contains("SUCCESS") || upper.contains("GRANTED") || upper.contains("VALID") || upper.contains("ACTIVE") { return "已发放" }
        return raw
    }
}
