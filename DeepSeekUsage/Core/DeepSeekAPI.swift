import Foundation

/// Direct client for the web console APIs behind platform.deepseek.com.
/// Read-only: it never creates, edits, deletes or pays for anything.
struct DeepSeekAPI: DeepSeekService {
    static let defaultBaseURL = URL(string: "https://platform.deepseek.com")!
    static let appVersion = "20240425.0"
    static let desktopUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    static let mobileUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    let token: String
    let baseURL: URL
    let session: URLSession

    init(token: String, baseURL: URL = DeepSeekAPI.defaultBaseURL, session: URLSession? = nil) {
        self.token = token
        self.baseURL = baseURL
        self.session = session ?? DeepSeekAPI.makeSession()
    }

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 45
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        configuration.httpAdditionalHeaders = [
            "Accept-Language": "zh-CN,zh;q=0.9"
        ]
        return URLSession(configuration: configuration)
    }

    // MARK: DeepSeekService

    func fetchProfile() async throws -> UserProfile {
        let raw = try await request(path: "/auth-api/v0/users/current")
        guard let profile = DeepSeekParsing.profile(from: raw) else {
            throw APIError.decoding("账号信息为空")
        }
        return profile
    }

    func fetchSummary() async throws -> BalanceSummary {
        let raw = try await request(path: "/api/v0/users/get_user_summary")
        return DeepSeekParsing.summary(from: raw)
    }

    func fetchInvoices() async throws -> [BillingRecord] {
        let raw = try await request(path: "/auth-api/v0/users/get_all_invoice")
        return DeepSeekParsing.invoices(from: raw)
    }

    /// Fetches daily usage for an inclusive [start, end] range.
    /// The platform requires day-aligned boundaries, an exclusive end, and at
    /// most 30 calendar days per request, so the range is aligned and split here.
    func fetchUsage(start: Date, end: Date, timeZone: TimeZone = .current) async throws -> UsageData {
        let range = DeepSeekAPI.alignedDayRange(start: start, end: end, timeZone: timeZone)
        let segments = DeepSeekAPI.splitDaySegments(
            startDay: range.start,
            endDayExclusive: range.endExclusive,
            timeZone: timeZone
        )
        var merged: [UsageBucket] = []
        for segment in segments {
            let data = try await fetchUsageSegment(
                startDay: segment.start,
                endDayExclusive: segment.end,
                timeZone: timeZone,
                extraQuery: []
            )
            merged.append(contentsOf: data.buckets)
        }
        return UsageData(buckets: UsageBucket.merge(merged))
    }

    /// Fetches hourly buckets for a single day. The platform only keeps hourly
    /// buckets for the most recent two days (`bucket=3600`); callers should
    /// fall back to daily buckets for older dates.
    func fetchHourlyUsage(day: Date, timeZone: TimeZone = .current) async throws -> UsageData {
        let calendar = DeepSeekAPI.makeCalendar(timeZone)
        let startDay = calendar.startOfDay(for: day)
        guard let endExclusive = calendar.date(byAdding: .day, value: 1, to: startDay) else {
            throw APIError.decoding("无效的日期")
        }
        return try await fetchUsageSegment(
            startDay: startDay,
            endDayExclusive: endExclusive,
            timeZone: timeZone,
            extraQuery: [("bucket", "3600")]
        )
    }

    // MARK: Usage segment

    private func fetchUsageSegment(startDay: Date,
                                   endDayExclusive: Date,
                                   timeZone: TimeZone,
                                   extraQuery: [(String, String)]) async throws -> UsageData {
        var query: [(String, String)] = [
            ("start", String(Int(startDay.timeIntervalSince1970))),
            ("end", String(Int(endDayExclusive.timeIntervalSince1970))),
            // East-positive offset in seconds (e.g. +28800 for GMT+8).
            ("tz", String(timeZone.secondsFromGMT(for: startDay)))
        ]
        query.append(contentsOf: extraQuery)
        let requestQuery = query

        async let amountTask = request(path: "/api/v0/usage/by_api_key/amount", query: requestQuery)
        async let costTask = request(path: "/api/v0/usage/by_api_key/cost", query: requestQuery)
        let (amountRaw, costRaw) = try await (amountTask, costTask)

        let amount = DeepSeekParsing.amountBuckets(from: amountRaw, timeZone: timeZone)
        let cost = DeepSeekParsing.costBuckets(from: costRaw, timeZone: timeZone)
        return UsageData(buckets: DeepSeekParsing.merge(amount: amount, cost: cost))
    }

    // MARK: Day alignment / splitting

    static func makeCalendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// Converts an inclusive [start, end] range into local-day boundaries:
    /// `start` = local 00:00 of the first day, `endExclusive` = local 00:00 of
    /// the day after the last day. The platform rejects unaligned timestamps
    /// with INVALID_PARAM.
    static func alignedDayRange(start: Date, end: Date, timeZone: TimeZone) -> (start: Date, endExclusive: Date) {
        let calendar = makeCalendar(timeZone)
        let startDay = calendar.startOfDay(for: start)
        let lastDay = calendar.startOfDay(for: max(start, end))
        let endExclusive = calendar.date(byAdding: .day, value: 1, to: lastDay)
            ?? lastDay.addingTimeInterval(86_400)
        return (startDay, endExclusive)
    }

    /// Splits an already day-aligned, half-open [startDay, endDayExclusive)
    /// range into windows of at most 30 calendar days. 31-day months therefore
    /// become two requests (30 + 1), which the platform accepts.
    static func splitDaySegments(startDay: Date,
                                 endDayExclusive: Date,
                                 timeZone: TimeZone) -> [(start: Date, end: Date)] {
        let calendar = makeCalendar(timeZone)
        guard endDayExclusive > startDay else { return [(startDay, endDayExclusive)] }
        var segments: [(start: Date, end: Date)] = []
        var cursor = startDay
        var guardCount = 0
        while cursor < endDayExclusive && guardCount < 24 {
            let candidate = calendar.date(byAdding: .day, value: 30, to: cursor) ?? endDayExclusive
            let next = min(endDayExclusive, candidate)
            segments.append((cursor, next))
            if next >= endDayExclusive { break }
            guard next > cursor else { break }
            cursor = next
            guardCount += 1
        }
        return segments.isEmpty ? [(startDay, endDayExclusive)] : segments
    }

    // MARK: Request

    func makeRequest(path: String,
                     query: [(String, String)] = [],
                     method: String = "GET") throws -> URLRequest {
        guard var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw APIError.network("无效的接口地址")
        }
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        }
        guard let url = components.url else { throw APIError.network("无效的接口地址") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        let refererPath = path.hasPrefix("/auth-api") ? "/" : "/usage"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(DeepSeekAPI.appVersion, forHTTPHeaderField: "x-app-version")
        request.setValue(DeepSeekAPI.mobileUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(baseURL.absoluteString, forHTTPHeaderField: "Origin")
        request.setValue(baseURL.absoluteString + refererPath, forHTTPHeaderField: "Referer")
        return request
    }

    /// Performs a request and returns the unwrapped `biz_data` payload.
    private func request(path: String, query: [(String, String)] = []) async throws -> Any {
        let request = try makeRequest(path: path, query: query)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            if error.code == .timedOut { throw APIError.timeout }
            if error.code == .notConnectedToInternet || error.code == .networkConnectionLost || error.code == .cannotConnectToHost || error.code == .dnsLookupFailed {
                throw APIError.network(error.localizedDescription)
            }
            throw APIError.network(error.localizedDescription)
        } catch {
            throw APIError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        let status = http.statusCode
        if status == 401 { throw APIError.authExpired }
        if status == 429 { throw APIError.rateLimited }
        if status >= 500 { throw APIError.http(status) }

        guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else {
            throw APIError.emptyResponse
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { throw APIError.emptyResponse }
        if trimmed.hasPrefix("<") { throw APIError.blocked }

        let json: Any
        do {
            json = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            if status >= 400 { throw APIError.http(status) }
            throw APIError.invalidResponse
        }

        guard let payload = json as? [String: Any] else {
            if status >= 400 { throw APIError.http(status) }
            throw APIError.invalidResponse
        }

        let gatewayCode = JSON.int(payload["code"]) ?? 0
        if gatewayCode != 0 {
            if gatewayCode == 40002 || gatewayCode == 40003 || gatewayCode == 401 {
                throw APIError.authExpired
            }
            throw APIError.biz(code: gatewayCode, message: JSON.string(payload["msg"]) ?? "")
        }

        if let dataObject = payload["data"] as? [String: Any] {
            let bizCode = JSON.int(dataObject["biz_code"]) ?? 0
            if bizCode != 0 {
                if bizCode == 40002 || bizCode == 40003 || bizCode == 401 {
                    throw APIError.authExpired
                }
                throw APIError.biz(code: bizCode, message: JSON.string(dataObject["biz_msg"]) ?? "")
            }
            if let bizData = dataObject["biz_data"], !(bizData is NSNull) {
                return bizData
            }
            return dataObject
        }

        // Some endpoints put business fields directly on `data` or at top level.
        return payload["data"] ?? payload
    }
}
