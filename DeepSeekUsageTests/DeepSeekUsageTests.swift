import XCTest
@testable import DeepSeekUsage

final class ParserTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!

    func testProfileParsingMasksPhone() {
        let raw: [String: Any] = [
            "nickname": "小明",
            "mobile": "13812348888",
            "identity_verification_id": "verify-1",
            "id_profile": ["name": "小明"]
        ]
        let profile = DeepSeekParsing.profile(from: raw)
        XCTAssertEqual(profile?.name, "小明")
        XCTAssertEqual(profile?.account, "138****8888")
        XCTAssertEqual(profile?.isVerified, true)
    }

    func testProfileParsingFallbacksToEmail() {
        let raw: [String: Any] = ["email": "alice@example.com"]
        let profile = DeepSeekParsing.profile(from: raw)
        XCTAssertEqual(profile?.account, "ali***e@example.com")
        XCTAssertEqual(profile?.isVerified, false)
        XCTAssertEqual(profile?.name, "DeepSeek 用户")
    }

    func testMaskingAlreadyMaskedPhoneKeepsMask() {
        XCTAssertEqual(Masking.account(phone: "138****8888", email: nil), "138****8888")
    }

    func testSummaryParsingCurrentShape() {
        let raw: [String: Any] = [
            "normal_wallets": [["balance": "100.00", "currency": "CNY"]],
            "bonus_wallets": [["balance": "28.46", "currency": "CNY"]],
            "total_costs": [["amount": "12.5"], ["amount": "2.0"]]
        ]
        let summary = DeepSeekParsing.summary(from: raw)
        XCTAssertEqual(summary.toppedUp, 100.00, accuracy: 0.0001)
        XCTAssertEqual(summary.granted, 28.46, accuracy: 0.0001)
        XCTAssertEqual(summary.total, 128.46, accuracy: 0.0001)
        XCTAssertEqual(summary.totalConsumed ?? 0, 14.5, accuracy: 0.0001)
    }

    func testSummaryParsingBalanceInfosShape() {
        let raw: [String: Any] = [
            "balance_infos": [[
                "currency": "CNY",
                "total_balance": "50.00",
                "granted_balance": "10.00",
                "topped_up_balance": "40.00"
            ]]
        ]
        let summary = DeepSeekParsing.summary(from: raw)
        XCTAssertEqual(summary.toppedUp, 40.0, accuracy: 0.0001)
        XCTAssertEqual(summary.granted, 10.0, accuracy: 0.0001)
        XCTAssertEqual(summary.currency, "CNY")
    }

    func testAmountAndCostBucketsMergeIntoOneSlot() {
        let time = 1_700_000_000
        let amountRaw: [String: Any] = [
            "series": [[
                "api_key": ["tracking_id": "key-1", "name": "默认 Key"],
                "model": "DeepSeek-V3.2",
                "buckets": [[
                    "time": time,
                    "usage": [
                        "PROMPT_CACHE_HIT_TOKEN": "1000",
                        "PROMPT_CACHE_MISS_TOKEN": "500",
                        "RESPONSE_TOKEN": "300",
                        "REQUEST": "4"
                    ]
                ]]
            ]]
        ]
        let costRaw: [String: Any] = [
            "data": [[
                "series": [[
                    "api_key": ["tracking_id": "key-1", "name": "默认 Key"],
                    "model": ["name": "DeepSeek-V3.2"],
                    "buckets": [["time": time, "cost": "0.0123"]]
                ]]
            ]]
        ]

        let amount = DeepSeekParsing.amountBuckets(from: amountRaw, timeZone: utc)
        let cost = DeepSeekParsing.costBuckets(from: costRaw, timeZone: utc)
        XCTAssertEqual(amount.count, 1)
        XCTAssertEqual(cost.count, 1)

        let merged = DeepSeekParsing.merge(amount: amount, cost: cost)
        XCTAssertEqual(merged.count, 1)
        let bucket = merged[0]
        XCTAssertEqual(bucket.dateKey, "2023-11-14")
        XCTAssertEqual(bucket.hour, 22)
        XCTAssertEqual(bucket.model, "DeepSeek-V3.2")
        XCTAssertEqual(bucket.keyId, "key-1")
        XCTAssertEqual(bucket.keyName, "默认 Key")
        XCTAssertEqual(bucket.cacheHitTokens, 1000)
        XCTAssertEqual(bucket.cacheMissTokens, 500)
        XCTAssertEqual(bucket.outputTokens, 300)
        XCTAssertEqual(bucket.requests, 4)
        XCTAssertEqual(bucket.cost, 0.0123, accuracy: 0.000001)
        XCTAssertEqual(bucket.totalTokens, 1800)
    }

    func testAmountBucketWithNullTrackingIdIsTreatedAsDefault() {
        let raw: [String: Any] = [
            "series": [[
                "api_key": ["tracking_id": "null", "name": ""],
                "model": ["name": "DeepSeek-R1"],
                "buckets": [["time": 1_700_000_000, "usage": ["REQUEST": "1"]]]
            ]]
        ]
        let buckets = DeepSeekParsing.amountBuckets(from: raw, timeZone: utc)
        XCTAssertEqual(buckets.first?.keyId, "")
        XCTAssertEqual(buckets.first?.keyName, "")
        XCTAssertEqual(buckets.first?.model, "DeepSeek-R1")
    }

    func testTimezoneAffectsDateKeyAndHour() {
        let raw: [String: Any] = [
            "series": [[
                "model": "DeepSeek-V3.2",
                "buckets": [["time": 1_700_000_000, "usage": ["REQUEST": "1"]]]
            ]]
        ]
        let shanghai = TimeZone(identifier: "Asia/Shanghai")!
        let buckets = DeepSeekParsing.amountBuckets(from: raw, timeZone: shanghai)
        // 2023-11-14 22:13:20 UTC == 2023-11-15 06:13:20 +08:00
        XCTAssertEqual(buckets.first?.dateKey, "2023-11-15")
        XCTAssertEqual(buckets.first?.hour, 6)
    }

    func testInvoicesParsingGroupsAndSorts() {
        let raw: [String: Any] = [
            "invoices": [
                "payment_orders": [[
                    "payment_order_id": "p1",
                    "amount": "100",
                    "currency": "CNY",
                    "payment_channel": "wechat",
                    "payment_order_status": "SUCCESS",
                    "inserted_at": 1_700_000_000,
                    "paid_at": 1_700_000_100
                ]],
                "bonus_orders": [[
                    "id": "b1",
                    "amount": "10",
                    "bonus_order_status": "SUCCESS",
                    "inserted_at": 1_700_000_200,
                    "note": ["zh": "新用户赠送", "en": "New user gift"]
                ]]
            ]
        ]
        let records = DeepSeekParsing.invoices(from: raw)
        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(records[0].kind, .gift)
        XCTAssertEqual(records[0].title, "赠送")
        XCTAssertEqual(records[0].detail, "新用户赠送 · 已发放")
        XCTAssertEqual(records[0].amount, 10, accuracy: 0.0001)
        XCTAssertEqual(records[1].kind, .recharge)
        XCTAssertEqual(records[1].detail, "微信支付 · 已支付")
        XCTAssertEqual(records[1].amount, 100, accuracy: 0.0001)
    }

    func testStatusMapping() {
        XCTAssertEqual(DeepSeekParsing.paymentStatus("NOT_PAID"), "待支付")
        XCTAssertEqual(DeepSeekParsing.paymentStatus("CLOSED"), "已关闭")
        XCTAssertEqual(DeepSeekParsing.paymentStatus("FAILED"), "支付失败")
        XCTAssertEqual(DeepSeekParsing.paymentStatus("PAID"), "已支付")
        XCTAssertEqual(DeepSeekParsing.bonusStatus("EXPIRED"), "已过期")
        XCTAssertEqual(DeepSeekParsing.bonusStatus("SUCCESS"), "已发放")
        XCTAssertEqual(DeepSeekParsing.channelName("ALIPAY"), "支付宝")
        XCTAssertEqual(DeepSeekParsing.channelName("WECHAT_PAY"), "微信支付")
    }

    func testUnixDateHandlesMilliseconds() {
        let ms = JSON.unixDate(1_700_000_000_000)
        XCTAssertEqual(ms?.timeIntervalSince1970 ?? 0, 1_700_000_000, accuracy: 0.001)
        let seconds = JSON.unixDate("1700000000")
        XCTAssertEqual(seconds?.timeIntervalSince1970 ?? 0, 1_700_000_000, accuracy: 0.001)
        XCTAssertNil(JSON.unixDate("null"))
    }
}

final class AggregationTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!

    private func date(_ string: String) -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = utc
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: string)!
    }

    func testAggregateFillsEmptyDaysAndComputesGroups() {
        let day1 = date("2026-12-20 00:00:00")
        let day3 = date("2026-12-22 23:59:59")
        let buckets: [UsageBucket] = [
            UsageBucket(dateKey: "2026-12-20", hour: 10, model: "V3.2", keyId: "k1", keyName: "默认 Key",
                        cacheHitTokens: 600, cacheMissTokens: 300, outputTokens: 100, requests: 4, cost: 1.5),
            UsageBucket(dateKey: "2026-12-20", hour: 11, model: "R1", keyId: "k2", keyName: "dev-key",
                        cacheHitTokens: 0, cacheMissTokens: 200, outputTokens: 200, requests: 2, cost: 1.0),
            UsageBucket(dateKey: "2026-12-22", hour: 9, model: "V3.2", keyId: "k1", keyName: "默认 Key",
                        cacheHitTokens: 400, cacheMissTokens: 100, outputTokens: 100, requests: 1, cost: 0.5)
        ]

        let stats = UsageStats.aggregate(buckets: buckets, start: day1, end: day3, timeZone: utc)
        XCTAssertEqual(stats.daily.count, 3)
        XCTAssertEqual(stats.daily[0].totalTokens, 1400)
        XCTAssertEqual(stats.daily[0].cost, 2.5, accuracy: 0.0001)
        XCTAssertEqual(stats.daily[1].totalTokens, 0)
        XCTAssertEqual(stats.daily[1].cost, 0, accuracy: 0.0001)
        XCTAssertEqual(stats.daily[2].totalTokens, 600)

        XCTAssertEqual(stats.totals.tokens, 2000)
        XCTAssertEqual(stats.totals.cost, 3.0, accuracy: 0.0001)
        XCTAssertEqual(stats.totals.requests, 7)
        XCTAssertEqual(stats.totals.cacheHitTokens, 1000)
        XCTAssertEqual(stats.totals.cacheMissTokens, 600)
        XCTAssertEqual(stats.totals.outputTokens, 400)

        // Models sorted by cost descending.
        XCTAssertEqual(stats.models.map(\.name), ["V3.2", "R1"])
        XCTAssertEqual(stats.models[0].tokens, 1600)
        XCTAssertEqual(stats.models[0].share, 0.8, accuracy: 0.0001)
        XCTAssertEqual(stats.models[0].cost, 2.0, accuracy: 0.0001)
        XCTAssertEqual(stats.models[1].share, 0.2, accuracy: 0.0001)

        // Keys sorted by cost descending.
        XCTAssertEqual(stats.keys.map(\.name), ["默认 Key", "dev-key"])
        XCTAssertEqual(stats.keys[0].tokens, 1600)
        XCTAssertEqual(stats.keys[1].tokens, 400)
        XCTAssertEqual(stats.keys[1].cost, 1.0, accuracy: 0.0001)
    }

    func testAggregateHandlesEmptyNameDefaults() {
        let day = date("2026-12-22 00:00:00")
        let bucket = UsageBucket(dateKey: "2026-12-22", hour: 1, model: "", keyId: "", keyName: "",
                                 cacheHitTokens: 10, cacheMissTokens: 0, outputTokens: 0, requests: 1, cost: 0.1)
        let stats = UsageStats.aggregate(buckets: [bucket], start: day, end: day, timeZone: utc)
        XCTAssertEqual(stats.models.first?.name, "未知模型")
        XCTAssertEqual(stats.keys.first?.name, "默认 Key")
    }

    func testLastDaysRangeCoversTodayAndPreviousDays() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let now = date("2026-12-22 15:30:00")
        let range = UsageSelection.lastDays(7).range(now: now, calendar: calendar)
        XCTAssertEqual(range.start, date("2026-12-16 00:00:00"))
        XCTAssertEqual(range.end, now)
    }

    func testMonthRangePastMonthIsFullMonth() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let now = date("2026-12-22 15:30:00")
        let range = UsageSelection.month(year: 2026, month: 11).range(now: now, calendar: calendar)
        XCTAssertEqual(range.start, date("2026-11-01 00:00:00"))
        XCTAssertEqual(range.end, date("2026-11-30 23:59:59"))
    }

    func testMonthRangeCurrentMonthEndsNow() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let now = date("2026-12-22 15:30:00")
        let range = UsageSelection.month(year: 2026, month: 12).range(now: now, calendar: calendar)
        XCTAssertEqual(range.start, date("2026-12-01 00:00:00"))
        XCTAssertEqual(range.end, now)
    }

    func testAlignedDayRangeSnapsToLocalMidnightAndExclusiveEnd() {
        let start = date("2026-12-16 12:34:00")
        let end = date("2026-12-22 15:30:00")
        let range = DeepSeekAPI.alignedDayRange(start: start, end: end, timeZone: utc)
        XCTAssertEqual(range.start, date("2026-12-16 00:00:00"))
        XCTAssertEqual(range.endExclusive, date("2026-12-23 00:00:00"))
    }

    func testAlignedDayRangeUsesEastPositiveTimezoneOffset() {
        let shanghai = TimeZone(identifier: "Asia/Shanghai")!
        // 2026-12-22 11:00 +08:00 == 2026-12-22 03:00 UTC
        let start = date("2026-12-22 03:00:00")
        let end = date("2026-12-22 06:00:00")
        let range = DeepSeekAPI.alignedDayRange(start: start, end: end, timeZone: shanghai)
        // Local midnight is 2026-12-21 16:00 UTC; end is the next local midnight.
        XCTAssertEqual(range.start, date("2026-12-21 16:00:00"))
        XCTAssertEqual(range.endExclusive, date("2026-12-22 16:00:00"))
        XCTAssertEqual(shanghai.secondsFromGMT(for: range.start), 28800)
    }

    func testSegmentSplitSplits31DayMonthInto30Plus1() {
        let start = date("2026-12-01 00:00:00")
        let endExclusive = date("2027-01-01 00:00:00")
        let segments = DeepSeekAPI.splitDaySegments(startDay: start, endDayExclusive: endExclusive, timeZone: utc)
        XCTAssertEqual(segments.count, 2)
        XCTAssertEqual(segments[0].start, date("2026-12-01 00:00:00"))
        XCTAssertEqual(segments[0].end, date("2026-12-31 00:00:00"))
        XCTAssertEqual(segments[1].start, date("2026-12-31 00:00:00"))
        XCTAssertEqual(segments[1].end, date("2027-01-01 00:00:00"))
        for segment in segments {
            XCTAssertLessThanOrEqual(segment.end.timeIntervalSince(segment.start), 30 * 86_400)
        }
    }

    func testSegmentSplitShortRangeIsSingleSegment() {
        let start = date("2026-12-16 00:00:00")
        let endExclusive = date("2026-12-23 00:00:00")
        let segments = DeepSeekAPI.splitDaySegments(startDay: start, endDayExclusive: endExclusive, timeZone: utc)
        XCTAssertEqual(segments.count, 1)
        XCTAssertEqual(segments[0].start, start)
        XCTAssertEqual(segments[0].end, endExclusive)
    }

    func testThirtyDayRangeIsOneSegment() {
        let start = date("2026-12-01 00:00:00")
        let endExclusive = date("2026-12-31 00:00:00")
        let segments = DeepSeekAPI.splitDaySegments(startDay: start, endDayExclusive: endExclusive, timeZone: utc)
        XCTAssertEqual(segments.count, 1)
        XCTAssertEqual(segments[0].end, endExclusive)
    }

    func testFormatters() {
        XCTAssertEqual(Format.currency(128.46), "¥128.46")
        XCTAssertEqual(Format.compactTokens(1_240_000), "1.24M")
        XCTAssertEqual(Format.compactTokens(32_400_000), "32.4M")
        XCTAssertEqual(Format.compactTokens(128_600_000), "128.6M")
        XCTAssertEqual(Format.compactTokens(980), "980")
        XCTAssertEqual(Format.percent(0.82), "82%")
        XCTAssertEqual(Format.signedCurrency(100), "+¥100.00")
    }
}

final class MockURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    static let lock = NSLock()
    static var requestedPaths: [String] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = MockURLProtocol.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class APITests: XCTestCase {
    private let baseURL = URL(string: "https://platform.deepseek.com")!

    override func tearDown() {
        MockURLProtocol.handler = nil
        MockURLProtocol.requestedPaths = []
        super.tearDown()
    }

    private func makeAPI() -> DeepSeekAPI {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        return DeepSeekAPI(token: "test-token", baseURL: baseURL, session: session)
    }

    private func response(_ status: Int, url: URL) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
    }

    private func data(_ object: Any) -> Data {
        try! JSONSerialization.data(withJSONObject: object, options: [])
    }

    func testRequestHeadersAndSummaryUnwrap() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-app-version"), "20240425.0")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Origin"), "https://platform.deepseek.com")
            XCTAssertTrue(request.url?.path.hasSuffix("/api/v0/users/get_user_summary") ?? false)
            let body: [String: Any] = [
                "code": 0,
                "msg": "",
                "data": [
                    "biz_code": 0,
                    "biz_msg": "",
                    "biz_data": [
                        "normal_wallets": [["balance": "100.00"]],
                        "bonus_wallets": [["balance": "28.46"]],
                        "total_costs": [["amount": "0"]]
                    ]
                ]
            ]
            return (self.response(200, url: request.url!), self.data(body))
        }

        let summary = try await makeAPI().fetchSummary()
        XCTAssertEqual(summary.total, 128.46, accuracy: 0.0001)
    }

    func testHTTP401MapsToAuthExpired() async {
        MockURLProtocol.handler = { request in
            (self.response(401, url: request.url!), Data("{}".utf8))
        }
        do {
            _ = try await makeAPI().fetchSummary()
            XCTFail("Expected authExpired")
        } catch let error as APIError {
            XCTAssertEqual(error, .authExpired)
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }

    func testGatewayCode40002MapsToAuthExpired() async {
        MockURLProtocol.handler = { request in
            (self.response(200, url: request.url!), self.data(["code": 40002, "msg": "invalid token"]))
        }
        do {
            _ = try await makeAPI().fetchSummary()
            XCTFail("Expected authExpired")
        } catch let error as APIError {
            XCTAssertEqual(error, .authExpired)
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }

    func testBizCode40003MapsToAuthExpired() async {
        MockURLProtocol.handler = { request in
            let body: [String: Any] = [
                "code": 0,
                "data": ["biz_code": 40003, "biz_msg": "token expired"]
            ]
            return (self.response(200, url: request.url!), self.data(body))
        }
        do {
            _ = try await makeAPI().fetchSummary()
            XCTFail("Expected authExpired")
        } catch let error as APIError {
            XCTAssertEqual(error, .authExpired)
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }

    func testHTMLLooksLikeWAFBlock() async {
        MockURLProtocol.handler = { request in
            (self.response(200, url: request.url!), Data("<!doctype html><html></html>".utf8))
        }
        do {
            _ = try await makeAPI().fetchSummary()
            XCTFail("Expected blocked")
        } catch let error as APIError {
            XCTAssertEqual(error, .blocked)
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }

    func testRateLimited() async {
        MockURLProtocol.handler = { request in
            (self.response(429, url: request.url!), Data("{}".utf8))
        }
        do {
            _ = try await makeAPI().fetchSummary()
            XCTFail("Expected rateLimited")
        } catch let error as APIError {
            XCTAssertEqual(error, .rateLimited)
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }

    func testUsageFetchesAmountAndCostInParallelAndSendsRangeParams() async throws {
        let utc = TimeZone(identifier: "UTC")!
        let time = 1_700_000_000
        let lock = NSLock()
        MockURLProtocol.handler = { request in
            guard let url = request.url else { throw URLError(.badURL) }
            let path = url.path
            lock.lock()
            MockURLProtocol.requestedPaths.append(path)
            lock.unlock()

            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let items = Dictionary(uniqueKeysWithValues: (components?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
            XCTAssertEqual(items["start"], "1699920000")
            XCTAssertEqual(items["end"], "1700006400")
            XCTAssertEqual(items["tz"], "0")
            XCTAssertNil(items["bucket"])

            if path.hasSuffix("/api/v0/usage/by_api_key/amount") {
                let body: [String: Any] = [
                    "code": 0,
                    "data": ["biz_code": 0, "biz_data": [
                        "series": [[
                            "api_key": ["tracking_id": "k1", "name": "默认 Key"],
                            "model": "DeepSeek-V3.2",
                            "buckets": [[
                                "time": time,
                                "usage": [
                                    "PROMPT_CACHE_HIT_TOKEN": "1000",
                                    "PROMPT_CACHE_MISS_TOKEN": "500",
                                    "RESPONSE_TOKEN": "300",
                                    "REQUEST": "4"
                                ]
                            ]]
                        ]]
                    ]]
                ]
                return (self.response(200, url: url), self.data(body))
            } else {
                let body: [String: Any] = [
                    "code": 0,
                    "data": ["biz_code": 0, "biz_data": [
                        "data": [[
                            "series": [[
                                "api_key": ["tracking_id": "k1", "name": "默认 Key"],
                                "model": ["name": "DeepSeek-V3.2"],
                                "buckets": [["time": time, "cost": "0.0123"]]
                            ]]
                        ]]
                    ]]
                ]
                return (self.response(200, url: url), self.data(body))
            }
        }

        let start = Date(timeIntervalSince1970: TimeInterval(time - 3600))
        let end = Date(timeIntervalSince1970: TimeInterval(time + 3600))
        let usage = try await makeAPI().fetchUsage(start: start, end: end, timeZone: utc)
        XCTAssertEqual(usage.buckets.count, 1)
        XCTAssertEqual(usage.buckets[0].totalTokens, 1800)
        XCTAssertEqual(usage.buckets[0].cost, 0.0123, accuracy: 0.000001)
        XCTAssertEqual(Set(MockURLProtocol.requestedPaths), Set([
            "/api/v0/usage/by_api_key/amount",
            "/api/v0/usage/by_api_key/cost"
        ]))
    }

    func testUsageQueryUsesAlignedDayBoundariesAndShanghaiOffset() async throws {
        let shanghai = TimeZone(identifier: "Asia/Shanghai")!
        let utc = TimeZone(identifier: "UTC")!
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = utc
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        // 2026-12-22 11:00–14:00 GMT+8
        let start = formatter.date(from: "2026-12-22 03:00:00")!
        let end = formatter.date(from: "2026-12-22 06:00:00")!
        let expectedStart = String(Int(formatter.date(from: "2026-12-21 16:00:00")!.timeIntervalSince1970))
        let expectedEnd = String(Int(formatter.date(from: "2026-12-22 16:00:00")!.timeIntervalSince1970))

        MockURLProtocol.handler = { request in
            let url = request.url!
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let items = Dictionary(uniqueKeysWithValues: (components?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
            XCTAssertEqual(items["start"], expectedStart)
            XCTAssertEqual(items["end"], expectedEnd)
            XCTAssertEqual(items["tz"], "28800")
            let biz: [String: Any] = url.path.hasSuffix("/amount") ? ["series": []] : ["data": []]
            let body: [String: Any] = ["code": 0, "data": ["biz_code": 0, "biz_data": biz]]
            return (self.response(200, url: url), self.data(body))
        }

        let usage = try await makeAPI().fetchUsage(start: start, end: end, timeZone: shanghai)
        XCTAssertTrue(usage.buckets.isEmpty)
    }

    func testHourlyUsageUsesBucket3600ForSingleLocalDay() async throws {
        let shanghai = TimeZone(identifier: "Asia/Shanghai")!
        let utc = TimeZone(identifier: "UTC")!
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = utc
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let day = formatter.date(from: "2026-12-22 06:00:00")! // 14:00 GMT+8
        let expectedStart = String(Int(formatter.date(from: "2026-12-21 16:00:00")!.timeIntervalSince1970))
        let expectedEnd = String(Int(formatter.date(from: "2026-12-22 16:00:00")!.timeIntervalSince1970))

        MockURLProtocol.handler = { request in
            let url = request.url!
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let items = Dictionary(uniqueKeysWithValues: (components?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
            XCTAssertEqual(items["start"], expectedStart)
            XCTAssertEqual(items["end"], expectedEnd)
            XCTAssertEqual(items["tz"], "28800")
            XCTAssertEqual(items["bucket"], "3600")
            let biz: [String: Any] = url.path.hasSuffix("/amount") ? ["series": []] : ["data": []]
            let body: [String: Any] = ["code": 0, "data": ["biz_code": 0, "biz_data": biz]]
            return (self.response(200, url: url), self.data(body))
        }

        let usage = try await makeAPI().fetchHourlyUsage(day: day, timeZone: shanghai)
        XCTAssertTrue(usage.buckets.isEmpty)
    }

    func testProfileValidationEndpoint() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertTrue(request.url?.path.hasSuffix("/auth-api/v0/users/current") ?? false)
            let body: [String: Any] = [
                "code": 0,
                "data": [
                    "biz_code": 0,
                    "biz_data": [
                        "nickname": "tester",
                        "mobile": "13800001111",
                        "identity_verification_id": "v1"
                    ]
                ]
            ]
            return (self.response(200, url: request.url!), self.data(body))
        }
        let profile = try await makeAPI().fetchProfile()
        XCTAssertEqual(profile.account, "138****1111")
        XCTAssertEqual(profile.name, "tester")
        XCTAssertTrue(profile.isVerified)
    }
}
