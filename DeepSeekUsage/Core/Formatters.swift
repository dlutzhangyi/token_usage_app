import Foundation

enum Format {
    private static func decimalFormatter(fractionDigits: Int) -> NumberFormatter {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = fractionDigits
        formatter.maximumFractionDigits = fractionDigits
        return formatter
    }

    /// "¥128.46"
    static func currency(_ value: Double, digits: Int = 2) -> String {
        let number = decimalFormatter(fractionDigits: digits).string(from: NSNumber(value: value)) ?? String(format: "%.\(digits)f", value)
        return "¥\(number)"
    }

    /// "¥+100.00" style signed amount for billing rows.
    static func signedCurrency(_ value: Double, digits: Int = 2) -> String {
        let number = decimalFormatter(fractionDigits: digits).string(from: NSNumber(value: abs(value))) ?? String(format: "%.\(digits)f", abs(value))
        return "\(value < 0 ? "-" : "+")¥\(number)"
    }

    /// "128.46" without currency symbol.
    static func amount(_ value: Double, digits: Int = 2) -> String {
        decimalFormatter(fractionDigits: digits).string(from: NSNumber(value: value)) ?? String(format: "%.\(digits)f", value)
    }

    static func integer(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// 1_240_000 -> "1.24M", 128_600_000 -> "128.6M", 32_400_000 -> "32.4M", 980 -> "980"
    static func compactTokens(_ value: Int) -> String {
        let v = Double(value)
        func trim(_ number: Double, decimals: Int) -> String {
            var s = String(format: "%.\(decimals)f", number)
            if s.contains(".") {
                while s.hasSuffix("0") { s.removeLast() }
                if s.hasSuffix(".") { s.removeLast() }
            }
            return s
        }
        switch abs(v) {
        case 1_000_000_000...:
            let n = v / 1_000_000_000
            return trim(n, decimals: n < 10 ? 2 : 1) + "B"
        case 1_000_000...:
            let n = v / 1_000_000
            return trim(n, decimals: n < 10 ? 2 : 1) + "M"
        case 1_000...:
            let n = v / 1_000
            return trim(n, decimals: n < 10 ? 2 : 1) + "K"
        default:
            return "\(value)"
        }
    }

    static func percent(_ share: Double) -> String {
        let value = share * 100
        if value >= 99.95 { return "100%" }
        if value >= 10 { return String(format: "%.0f%%", value) }
        return String(format: "%.1f%%", value)
    }

    static func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        return formatter.string(from: date)
    }

    static func monthTitle(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月"
        return formatter.string(from: date)
    }

    static func monthDayTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }

    static func hourLabel(_ hour: Int) -> String {
        String(format: "%02d:00", hour)
    }

    static func updatedTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    static func rangeLabel(_ daily: [DailyUsage]) -> String {
        guard let first = daily.first, let last = daily.last else { return "" }
        return "\(shortDate(first.date)) – \(shortDate(last.date))"
    }
}
