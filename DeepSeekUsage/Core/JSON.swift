import Foundation

/// Lenient helpers for the platform's occasionally inconsistent JSON shapes
/// (numbers are frequently encoded as strings, and empty values as "null").
enum JSON {
    static func dictionary(_ value: Any?) -> [String: Any]? {
        value as? [String: Any]
    }

    static func array(_ value: Any?) -> [Any]? {
        value as? [Any]
    }

    static func string(_ value: Any?) -> String? {
        switch value {
        case let s as String:
            return s
        case let n as NSNumber:
            return n.stringValue
        case is NSNull:
            return nil
        default:
            return nil
        }
    }

    static func double(_ value: Any?) -> Double? {
        switch value {
        case let n as NSNumber:
            return n.doubleValue
        case let s as String:
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.lowercased() == "null" { return nil }
            return Double(trimmed)
        default:
            return nil
        }
    }

    static func int(_ value: Any?) -> Int? {
        guard let d = double(value) else { return nil }
        return Int(d.rounded())
    }

    static func bool(_ value: Any?) -> Bool? {
        switch value {
        case let b as Bool: return b
        case let n as NSNumber: return n.boolValue
        case let s as String: return ["true", "1", "yes"].contains(s.lowercased())
        default: return nil
        }
    }

    /// Seconds or milliseconds since 1970, tolerant of string-encoded numbers.
    static func unixDate(_ value: Any?) -> Date? {
        guard let raw = double(value), raw > 0 else { return nil }
        let seconds = raw > 100_000_000_000 ? raw / 1000.0 : raw
        return Date(timeIntervalSince1970: seconds)
    }

    static func firstString(_ dict: [String: Any], _ keys: [String]) -> String? {
        for key in keys {
            if let value = string(dict[key]), !value.isEmpty, value.lowercased() != "null" {
                return value
            }
        }
        return nil
    }

    static func firstDictionary(_ dict: [String: Any], _ keys: [String]) -> [String: Any]? {
        for key in keys {
            if let value = dictionary(dict[key]) { return value }
        }
        return nil
    }

    static func firstArray(_ dict: [String: Any], _ keys: [String]) -> [Any]? {
        for key in keys {
            if let value = array(dict[key]) { return value }
        }
        return nil
    }
}

enum Masking {
    static func account(phone: String?, email: String?) -> String {
        if let phone, !phone.isEmpty {
            let digits = phone.filter { $0.isNumber }
            if digits.count >= 7 {
                let prefix = digits.prefix(3)
                let suffix = digits.suffix(4)
                return "\(prefix)****\(suffix)"
            }
            return phone
        }
        if let email, !email.isEmpty, let at = email.firstIndex(of: "@") {
            let name = String(email[..<at])
            let domain = String(email[at...])
            if name.count > 3 {
                let head = name.prefix(3)
                let tail = name.suffix(1)
                return "\(head)***\(tail)\(domain)"
            }
            return "\(name.prefix(1))***\(domain)"
        }
        return "DeepSeek 用户"
    }
}
