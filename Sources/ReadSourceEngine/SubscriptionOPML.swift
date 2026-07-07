import Foundation
import ReadCompatibility

public struct SubscriptionOPMLCodec: Sendable {
    public init() {}

    public func importSources(data: Data) throws -> [SubscriptionSourceEnvelope] {
        guard let text = String(data: data, encoding: .utf8) else {
            return []
        }
        return importSources(text: text)
    }

    public func importSources(text: String) -> [SubscriptionSourceEnvelope] {
        var currentGroup: String?
        return outlineAttributes(in: text).compactMap { attributes in
            let url = firstAttribute(["xmlUrl", "xmlurl", "url", "feedUrl", "feedurl"], in: attributes)
            let title = firstAttribute(["text", "title", "name"], in: attributes)
            guard let url, !url.isEmpty else {
                if let title, !title.isEmpty {
                    currentGroup = title
                }
                return nil
            }

            let group = firstAttribute(["category", "group", "sourceGroup"], in: attributes) ?? currentGroup
            let kind = kindValue(from: firstAttribute(["type", "kind", "version"], in: attributes), url: url)
            var raw: [String: JSONValue] = [
                "id": .string(url),
                "name": .string(title ?? url),
                "url": .string(url),
                "kind": .string(kind.rawValue),
                "enabled": .bool(true),
                "opmlAttributes": .object(attributes.mapValues(JSONValue.string))
            ]
            if let group, !group.isEmpty {
                raw["sourceGroup"] = .string(group)
            }
            return SubscriptionSourceEnvelope(raw: raw)
        }
    }

    public func exportSources(
        _ sources: [SubscriptionSourceEnvelope],
        title: String = "阅读 iOS 订阅"
    ) throws -> Data {
        var lines = [
            #"<?xml version="1.0" encoding="UTF-8"?>"#,
            #"<opml version="2.0">"#,
            "  <head>",
            "    <title>\(escape(title))</title>",
            "  </head>",
            "  <body>"
        ]

        for source in sources {
            let title = escape(source.name ?? source.url ?? "Subscription")
            let url = escape(source.url ?? "")
            let group = source.group.map(escape)
            let category = group.map { #" category="\#($0)""# } ?? ""
            lines.append(
                #"    <outline text="\#(title)" title="\#(title)" type="\#(source.kind.rawValue)" xmlUrl="\#(url)"\#(category) />"#
            )
        }

        lines.append(contentsOf: [
            "  </body>",
            "</opml>"
        ])
        return Data(lines.joined(separator: "\n").utf8)
    }

    private func outlineAttributes(in text: String) -> [[String: String]] {
        let pattern = #"<outline\b([^>]*)>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        return regex.matches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)).map { match in
            guard let range = Range(match.range(at: 1), in: text) else {
                return [:]
            }
            return attributes(in: String(text[range]))
        }
    }

    private func attributes(in text: String) -> [String: String] {
        let pattern = #"([A-Za-z_:][-A-Za-z0-9_:.]*)\s*=\s*("([^"]*)"|'([^']*)')"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return [:]
        }
        var attributes = [String: String]()
        for match in regex.matches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)) {
            guard
                let keyRange = Range(match.range(at: 1), in: text),
                let valueRange = Range(match.range(at: match.range(at: 3).location != NSNotFound ? 3 : 4), in: text)
            else {
                continue
            }
            attributes[String(text[keyRange])] = unescape(String(text[valueRange]))
        }
        return attributes
    }

    private func firstAttribute(_ keys: [String], in attributes: [String: String]) -> String? {
        for key in keys {
            if let value = attributes[key] {
                return value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let match = attributes.first(where: { $0.key.caseInsensitiveCompare(key) == .orderedSame }) {
                return match.value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    private func kindValue(from rawKind: String?, url: String) -> SubscriptionSourceKind {
        if let rawKind, let kind = SubscriptionSourceKind(rawValue: rawKind.lowercased()) {
            return kind
        }
        if url.localizedCaseInsensitiveContains("atom") {
            return .atom
        }
        if url.localizedCaseInsensitiveContains("json") {
            return .json
        }
        return .rss
    }

    private func escape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private func unescape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
