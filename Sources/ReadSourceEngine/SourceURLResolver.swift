import Foundation

public enum SourceURLResolver {
    public static func resolve(_ value: String?, bases: [String?]) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return resolveString(value, bases: bases)
    }

    public static func resolveString(_ value: String, bases: [String?]) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return trimmed
        }

        if isJavaScriptURL(trimmed) {
            return ""
        }
        if isDataURL(trimmed) {
            return trimmed
        }

        let value = strippingAndroidURLOption(from: trimmed)
        if isHTTPURL(value) {
            return value
        }

        if value.hasPrefix("//") {
            let scheme = bases.compactMap(urlScheme).first ?? "https"
            return "\(scheme):\(value)"
        }

        for base in bases.compactMap(cleanBaseURL) {
            guard let url = URL(string: value, relativeTo: base)?.absoluteURL else {
                continue
            }
            return url.absoluteString
        }
        return value
    }

    private static func urlScheme(_ value: String?) -> String? {
        cleanBaseURL(value)?.scheme
    }

    private static func cleanBaseURL(_ value: String?) -> URL? {
        guard var value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        if let markerRange = value.range(of: "##") {
            value = String(value[..<markerRange.lowerBound])
        }
        value = strippingAndroidURLOption(from: value)
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !isJavaScriptURL(value), !isDataURL(value) else {
            return nil
        }
        if value.hasPrefix("//") {
            value = "https:\(value)"
        } else if isSchemeMissingHost(value) {
            value = "http://\(value)"
        }
        guard let url = URL(string: value), isHTTPURL(value) else {
            return nil
        }
        return url
    }

    private static func isHTTPURL(_ value: String) -> Bool {
        value.range(of: #"^https?://"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func isDataURL(_ value: String) -> Bool {
        value.range(of: #"^data:"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func isJavaScriptURL(_ value: String) -> Bool {
        value.range(of: #"^javascript"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func strippingAndroidURLOption(from value: String) -> String {
        var index = value.startIndex
        while index < value.endIndex {
            defer {
                index = value.index(after: index)
            }
            guard value[index] == "," else {
                continue
            }
            var next = value.index(after: index)
            while next < value.endIndex, value[next].isWhitespace {
                next = value.index(after: next)
            }
            if next < value.endIndex, value[next] == "{" {
                return String(value[..<index]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return value
    }

    private static func isSchemeMissingHost(_ value: String) -> Bool {
        guard !value.contains("://"),
              !value.hasPrefix("/"),
              !value.hasPrefix("."),
              !value.hasPrefix("#"),
              value.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
        else {
            return false
        }

        let hostPort = value
            .split(whereSeparator: { "/?#".contains($0) })
            .first
            .map(String.init) ?? ""
        let host = hostPort
            .split(separator: ":", maxSplits: 1)
            .first
            .map(String.init) ?? ""
        guard !host.isEmpty else {
            return false
        }

        if host.lowercased() == "localhost" || isIPv4Host(host) {
            return true
        }
        guard host.contains(".") else {
            return false
        }
        let fileLikeSuffixes: Set<String> = ["asp", "aspx", "htm", "html", "jsp", "json", "php", "txt", "xml"]
        let suffix = host.split(separator: ".").last.map { String($0).lowercased() } ?? ""
        return !fileLikeSuffixes.contains(suffix)
    }

    private static func isIPv4Host(_ value: String) -> Bool {
        let parts = value.split(separator: ".")
        guard parts.count == 4 else {
            return false
        }
        return parts.allSatisfy { part in
            guard let number = Int(part), number >= 0, number <= 255 else {
                return false
            }
            return String(part) == "\(number)"
        }
    }
}
