import Foundation
import Observation
import LocalAuthentication
import WidgetKit

enum AppTab: Hashable, Sendable {
    case overview
    case usage
    case billing
    case settings
}

struct AppCache: Codable {
    var profile: UserProfile?
    var summary: BalanceSummary?
    var invoices: [BillingRecord]?
    var overview: UsageStats?
    var usage: [String: UsageStats]?
    var updatedAt: Date?
}

@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable {
        case loading
        case loggedOut
        case loggedIn
    }

    // MARK: Navigation & auth state

    var phase: Phase = .loading
    var selectedTab: AppTab = .overview
    var profile: UserProfile?
    var authNotice: String?
    var isDemo = false

    // MARK: Data state

    var summary: BalanceSummary?
    var invoices: [BillingRecord] = []
    var overviewStats: UsageStats?
    var usageStats: [String: UsageStats] = [:]
    var usageErrors: [String: String] = [:]
    var usageLoading: Set<String> = []
    var isLoadingOverview = false
    var errorMessage: String?
    var lastUpdated: Date?

    // Day drill-down (hourly buckets are only available for recent days)
    var dayDetailKey: String?
    var dayDetailBuckets: [UsageBucket] = []
    var dayDetailLoading = false
    var dayDetailError: String?
    var dayDetailUnavailable = false

    // MARK: Security state

    var faceIDEnabled: Bool
    var isLocked = false
    var lockError: String?

    // MARK: Internal

    @ObservationIgnored private var service: DeepSeekService?
    @ObservationIgnored private var token: String?
    @ObservationIgnored private var bootstrapped = false
    @ObservationIgnored private var usageFetched: Set<String> = []
    @ObservationIgnored private var isAuthenticating = false
    @ObservationIgnored private let cacheFileURL: URL
    @ObservationIgnored private let defaults = UserDefaults.standard

    init() {
        faceIDEnabled = UserDefaults.standard.bool(forKey: "faceIDEnabled")
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let directory = base.appendingPathComponent("DeepSeekUsage", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        cacheFileURL = directory.appendingPathComponent("cache.json")
    }

    // MARK: - Lifecycle

    func bootstrap() async {
        guard !bootstrapped else { return }
        bootstrapped = true

        #if DEBUG
        if defaults.bool(forKey: "demo") {
            isDemo = true
            service = MockDeepSeekAPI()
            profile = UserProfile(name: "DeepSeek 用户", account: "138****8888", isVerified: true)
            switch defaults.string(forKey: "tab") {
            case "usage": selectedTab = .usage
            case "billing": selectedTab = .billing
            case "settings": selectedTab = .settings
            default: selectedTab = .overview
            }
            phase = .loggedIn
            await refreshAll()
            return
        }
        #endif

        loadCache()
        guard let saved = KeychainStore.read() else {
            phase = .loggedOut
            return
        }
        token = saved
        service = DeepSeekAPI(token: saved)
        phase = .loggedIn
        await refreshAll()
    }

    // MARK: - Login / logout

    func completeLogin(token: String) async throws {
        let api = DeepSeekAPI(token: token)
        let fetchedProfile = try await api.fetchProfile()
        KeychainStore.save(token)
        self.token = token
        self.service = api
        self.profile = fetchedProfile
        self.authNotice = nil
        self.errorMessage = nil
        self.phase = .loggedIn
        self.selectedTab = .overview
        saveCache()
        await refreshAll()
    }

    func logout(message: String? = nil) {
        if !isDemo {
            KeychainStore.delete()
        }
        token = nil
        service = nil
        profile = nil
        summary = nil
        invoices = []
        overviewStats = nil
        usageStats = [:]
        usageErrors = [:]
        usageFetched = []
        dayDetailKey = nil
        dayDetailBuckets = []
        dayDetailLoading = false
        dayDetailError = nil
        dayDetailUnavailable = false
        lastUpdated = nil
        errorMessage = nil
        selectedTab = .overview
        isLocked = false
        lockError = nil
        try? FileManager.default.removeItem(at: cacheFileURL)
        SharedStore.clearWidgetSnapshot()
        WidgetCenter.shared.reloadAllTimelines()
        phase = .loggedOut
        authNotice = message
    }

    private func expireSession() {
        guard !isDemo else { return }
        logout(message: "登录已过期，请重新登录")
    }

    // MARK: - Refresh

    func refreshAll() async {
        guard let service else { return }
        isLoadingOverview = true
        errorMessage = nil
        defer { isLoadingOverview = false }

        let now = Date()
        let calendar = Calendar.current
        let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
        let weekStart = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -6, to: now) ?? now)
        let rangeStart = min(monthStart, weekStart)

        async let summaryResult: Result<BalanceSummary, Error> = capture { try await service.fetchSummary() }
        async let invoicesResult: Result<[BillingRecord], Error> = capture { try await service.fetchInvoices() }
        async let usageResult: Result<UsageData, Error> = capture {
            try await service.fetchUsage(start: rangeStart, end: now, timeZone: .current)
        }
        let (sRes, iRes, uRes) = await (summaryResult, invoicesResult, usageResult)

        var errors: [String] = []
        var authExpired = false

        switch sRes {
        case .success(let value):
            summary = value
        case .failure(let error):
            if isAuthExpired(error) { authExpired = true }
            else { errors.append("余额加载失败：\(message(for: error))") }
        }

        switch iRes {
        case .success(let value):
            invoices = value
        case .failure(let error):
            if isAuthExpired(error) { authExpired = true }
            else { errors.append("账单加载失败：\(message(for: error))") }
        }

        switch uRes {
        case .success(let data):
            overviewStats = UsageStats.aggregate(
                buckets: data.buckets,
                start: rangeStart,
                end: now,
                timeZone: .current
            )
            lastUpdated = now
        case .failure(let error):
            if isAuthExpired(error) { authExpired = true }
            else { errors.append("用量加载失败：\(message(for: error))") }
        }

        if authExpired {
            expireSession()
            return
        }

        errorMessage = errors.isEmpty ? nil : errors.joined(separator: "\n")
        saveCache()
        updateWidget()
    }

    private func capture<T>(_ operation: @escaping () async throws -> T) async -> Result<T, Error> {
        do {
            return .success(try await operation())
        } catch {
            return .failure(error)
        }
    }

    private func isAuthExpired(_ error: Error) -> Bool {
        (error as? APIError)?.isAuthExpired == true
    }

    func loadUsage(_ selection: UsageSelection, force: Bool = false) async {
        let key = selection.cacheKey
        guard let service else { return }
        if !force, usageFetched.contains(key) { return }
        if usageLoading.contains(key) { return }

        usageLoading.insert(key)
        usageErrors[key] = nil
        defer { usageLoading.remove(key) }

        let now = Date()
        let range = selection.range(now: now, calendar: .current)
        do {
            let data = try await service.fetchUsage(start: range.start, end: range.end, timeZone: .current)
            let stats = UsageStats.aggregate(
                buckets: data.buckets,
                start: range.start,
                end: range.end,
                timeZone: .current
            )
            usageStats[key] = stats
            usageFetched.insert(key)
            saveCache()
        } catch let apiError as APIError where apiError.isAuthExpired {
            expireSession()
        } catch {
            usageErrors[key] = message(for: error)
        }
    }

    /// Loads hourly buckets for a single day when the user opens the day
    /// drill-down. The platform only retains hourly (`bucket=3600`) data for
    /// the most recent two days; older days keep using the daily buckets that
    /// are already part of `UsageStats.buckets`.
    func loadHourlyDetail(for day: DailyUsage) async {
        let key = DateKeyGenerator.calendarKey(for: day.date, timeZone: .current).key
        if dayDetailKey == key {
            if dayDetailLoading || !dayDetailBuckets.isEmpty || dayDetailError != nil || dayDetailUnavailable {
                return
            }
        }
        dayDetailKey = key
        dayDetailBuckets = []
        dayDetailError = nil
        dayDetailUnavailable = false

        let calendar = Calendar.current
        let daysAgo = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: day.date),
            to: calendar.startOfDay(for: Date())
        ).day ?? 0

        guard daysAgo >= 0, daysAgo <= 1 else {
            dayDetailUnavailable = true
            return
        }
        guard let service else { return }

        dayDetailLoading = true
        defer {
            if dayDetailKey == key { dayDetailLoading = false }
        }
        do {
            let data = try await service.fetchHourlyUsage(day: day.date, timeZone: .current)
            guard dayDetailKey == key else { return }
            dayDetailBuckets = data.buckets
        } catch let apiError as APIError where apiError.isAuthExpired {
            expireSession()
        } catch {
            guard dayDetailKey == key else { return }
            dayDetailError = message(for: error)
        }
    }

    private func handle(_ error: Error) {
        if let apiError = error as? APIError, apiError.isAuthExpired {
            expireSession()
        } else {
            errorMessage = message(for: error)
        }
    }

    private func message(for error: Error) -> String {
        if let apiError = error as? APIError {
            return apiError.errorDescription ?? apiError.localizedDescription
        }
        return error.localizedDescription
    }

    // MARK: - Cache

    private func saveCache() {
        let cache = AppCache(
            profile: profile,
            summary: summary,
            invoices: invoices,
            overview: overviewStats,
            usage: usageStats,
            updatedAt: lastUpdated
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(cache) else { return }
        #if DEBUG
        if isDemo { return }
        #endif
        try? data.write(to: cacheFileURL, options: [.atomic])
    }

    private func loadCache() {
        guard let data = try? Data(contentsOf: cacheFileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let cache = try? decoder.decode(AppCache.self, from: data) else { return }
        if let cachedProfile = cache.profile { profile = cachedProfile }
        summary = cache.summary
        invoices = cache.invoices ?? []
        overviewStats = cache.overview
        usageStats = cache.usage ?? [:]
        lastUpdated = cache.updatedAt
    }

    var cacheSizeText: String {
        let attributes = try? FileManager.default.attributesOfItem(atPath: cacheFileURL.path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    func clearCache() async {
        guard !isLoadingOverview else { return }
        usageStats = [:]
        usageFetched = []
        usageErrors = [:]
        dayDetailKey = nil
        dayDetailBuckets = []
        dayDetailLoading = false
        dayDetailError = nil
        dayDetailUnavailable = false
        overviewStats = nil
        invoices = []
        summary = nil
        lastUpdated = nil
        try? FileManager.default.removeItem(at: cacheFileURL)
        SharedStore.clearWidgetSnapshot()
        WidgetCenter.shared.reloadAllTimelines()
        await refreshAll()
    }

    // MARK: - Derived overview data

    var todayUsage: DailyUsage? {
        guard let overviewStats else { return nil }
        return overviewStats.daily.first { Calendar.current.isDateInToday($0.date) }
    }

    var yesterdayUsage: DailyUsage? {
        guard let overviewStats else { return nil }
        guard let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date()) else { return nil }
        return overviewStats.daily.first { Calendar.current.isDate($0.date, inSameDayAs: yesterday) }
    }

    var lastSevenDays: [DailyUsage] {
        Array((overviewStats?.daily ?? []).suffix(7))
    }

    var lastFifteenDays: [DailyUsage] {
        Array((overviewStats?.daily ?? []).suffix(15))
    }

    var monthDays: [DailyUsage] {
        guard let overviewStats else { return [] }
        let calendar = Calendar.current
        let now = Date()
        let components = calendar.dateComponents([.year, .month], from: now)
        guard let start = calendar.date(from: components) else { return [] }
        return overviewStats.daily.filter { $0.date >= start && $0.date <= now }
    }

    var monthTokens: Int { monthDays.reduce(0) { $0 + $1.totalTokens } }
    var monthCost: Double { monthDays.reduce(0) { $0 + $1.cost } }

    var todayChangeText: String? {
        guard let today = todayUsage, let yesterday = yesterdayUsage, yesterday.cost > 0 else { return nil }
        let delta = (today.cost - yesterday.cost) / yesterday.cost * 100
        let arrow = delta >= 0 ? "+" : ""
        return "较昨日 \(arrow)\(String(format: "%.1f%%", delta))"
    }

    var monthRecharge: Double {
        let calendar = Calendar.current
        let now = Date()
        let comps = calendar.dateComponents([.year, .month], from: now)
        return invoices
            .filter { $0.kind == .recharge && calendar.dateComponents([.year, .month], from: $0.date) == comps }
            .reduce(0) { $0 + $1.amount }
    }

    // MARK: - Widget

    private func updateWidget() {
        guard let now = lastUpdated else { return }
        let summary = self.summary
        let today = todayUsage
        let bars = lastSevenDays.map { Double($0.totalTokens) }
        let snapshot = WidgetSnapshot(
            balance: summary?.total,
            toppedUp: summary?.toppedUp,
            granted: summary?.granted,
            todayCost: today?.cost,
            todayTokens: today?.totalTokens,
            monthTokens: monthTokens,
            monthCost: monthCost,
            bars: bars,
            updatedAt: now,
            account: profile?.account
        )
        SharedStore.saveWidgetSnapshot(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - Face ID lock

    func setFaceIDEnabled(_ enabled: Bool) {
        faceIDEnabled = enabled
        defaults.set(enabled, forKey: "faceIDEnabled")
        if !enabled {
            isLocked = false
            lockError = nil
        }
    }

    func lockIfNeeded() {
        guard phase == .loggedIn, faceIDEnabled, !isDemo else { return }
        isLocked = true
        lockError = nil
    }

    func unlock() async {
        guard isLocked, !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        lockError = nil

        let context = LAContext()
        var evaluationError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &evaluationError) else {
            // Device has no passcode / biometrics configured: never lock the user out.
            isLocked = false
            return
        }
        do {
            let success = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "解锁 DeepSeek 用量")
            if success {
                isLocked = false
            } else {
                lockError = "验证未通过，请重试"
            }
        } catch {
            lockError = "验证未通过，请重试"
        }
    }

    // MARK: - Deep link

    func handleOpenURL(_ url: URL) {
        guard url.scheme == "deepseekusage" else { return }
        switch url.host {
        case "overview": selectedTab = .overview
        case "usage": selectedTab = .usage
        case "billing": selectedTab = .billing
        case "settings": selectedTab = .settings
        default: break
        }
    }
}
