import Foundation

enum APIError: LocalizedError, Equatable {
    case notLoggedIn
    case authExpired
    case http(Int)
    case rateLimited
    case biz(code: Int, message: String)
    case invalidResponse
    case blocked
    case emptyResponse
    case network(String)
    case timeout
    case decoding(String)

    var isAuthExpired: Bool {
        switch self {
        case .authExpired, .notLoggedIn: return true
        default: return false
        }
    }

    var errorDescription: String? {
        switch self {
        case .notLoggedIn:
            return "尚未登录，请先登录 DeepSeek 账号"
        case .authExpired:
            return "登录凭证无效或已过期，请重新登录"
        case .http(let status):
            return "DeepSeek 服务暂时不可用（HTTP \(status)）"
        case .rateLimited:
            return "请求过于频繁或当前网络被风控，请稍后重试"
        case .biz(let code, let message):
            return message.isEmpty ? "平台接口返回错误（\(code)）" : message
        case .invalidResponse:
            return "接口返回格式异常，可能平台已改版，请稍后重试"
        case .blocked:
            return "接口返回了网页而不是数据，可能被风控拦截或接口已改版"
        case .emptyResponse:
            return "服务器返回了空内容，请稍后重试"
        case .network(let message):
            return "网络错误：\(message)"
        case .timeout:
            return "连接 DeepSeek 超时，请检查网络后重试"
        case .decoding(let message):
            return "数据解析失败：\(message)"
        }
    }
}

protocol DeepSeekService: Sendable {
    func fetchProfile() async throws -> UserProfile
    func fetchSummary() async throws -> BalanceSummary
    func fetchUsage(start: Date, end: Date, timeZone: TimeZone) async throws -> UsageData
    func fetchHourlyUsage(day: Date, timeZone: TimeZone) async throws -> UsageData
    func fetchInvoices() async throws -> [BillingRecord]
}
