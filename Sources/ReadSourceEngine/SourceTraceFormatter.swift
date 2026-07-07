import Foundation

public struct SourceTraceRow: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var phase: SourceTracePhase
    public var sourceID: String
    public var title: String
    public var detail: String
    public var headers: [String: String]
    public var bodyByteCount: Int?
    public var bodyPreview: String?
    public var state: Int?
    public var elapsedText: String?
    public var isError: Bool

    public init(
        id: String,
        phase: SourceTracePhase,
        sourceID: String,
        title: String,
        detail: String,
        headers: [String: String] = [:],
        bodyByteCount: Int? = nil,
        bodyPreview: String? = nil,
        state: Int? = nil,
        elapsedText: String? = nil,
        isError: Bool = false
    ) {
        self.id = id
        self.phase = phase
        self.sourceID = sourceID
        self.title = title
        self.detail = detail
        self.headers = headers
        self.bodyByteCount = bodyByteCount
        self.bodyPreview = bodyPreview
        self.state = state
        self.elapsedText = elapsedText
        self.isError = isError
    }
}

public struct SourceTraceStatusSummary: Codable, Equatable, Sendable {
    public var sourceID: String
    public var message: String
    public var elapsedText: String
    public var state: Int?
    public var isError: Bool

    public var displayText: String {
        "\(elapsedText) \(message)"
    }

    public init(
        sourceID: String,
        message: String,
        elapsedText: String,
        state: Int? = nil,
        isError: Bool = false
    ) {
        self.sourceID = sourceID
        self.message = message
        self.elapsedText = elapsedText
        self.state = state
        self.isError = isError
    }
}

public struct SourceTracePageSnapshot: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var sourceID: String
    public var state: Int
    public var statusCode: Int?
    public var bodyByteCount: Int?
    public var bodyPreview: String?
    public var elapsedText: String?
    public var isTruncated: Bool

    public init(
        id: String,
        title: String,
        sourceID: String,
        state: Int,
        statusCode: Int? = nil,
        bodyByteCount: Int? = nil,
        bodyPreview: String? = nil,
        elapsedText: String? = nil,
        isTruncated: Bool = false
    ) {
        self.id = id
        self.title = title
        self.sourceID = sourceID
        self.state = state
        self.statusCode = statusCode
        self.bodyByteCount = bodyByteCount
        self.bodyPreview = bodyPreview
        self.elapsedText = elapsedText
        self.isTruncated = isTruncated
    }
}

public struct SourceTraceFormatter: Sendable {
    public init() {}

    public func rows(from trace: SourceTrace) -> [SourceTraceRow] {
        trace.events.enumerated().map { index, event in
            SourceTraceRow(
                id: "\(index)-\(event.phase.rawValue)",
                phase: event.phase,
                sourceID: event.sourceID,
                title: title(for: event),
                detail: detail(for: event),
                headers: event.headers,
                bodyByteCount: event.bodyByteCount,
                bodyPreview: event.bodyPreview,
                state: event.state,
                elapsedText: event.elapsedMilliseconds.map(elapsedText),
                isError: event.phase == .error || event.state == -1
            )
        }
    }

    public func printableRows(from trace: SourceTrace) -> [SourceTraceRow] {
        rows(from: trace).filter { row in
            guard let state = row.state else {
                return true
            }
            return !Self.androidHiddenPrintStates.contains(state)
        }
    }

    public func pageSnapshots(from trace: SourceTrace) -> [SourceTracePageSnapshot] {
        trace.events.enumerated().compactMap { index, event in
            guard event.phase == .response,
                  let state = event.state,
                  let title = Self.androidPageSnapshotTitles[state]
            else {
                return nil
            }
            let bodyPreview = event.bodyPreview
            return SourceTracePageSnapshot(
                id: "\(index)-snapshot-\(state)",
                title: title,
                sourceID: event.sourceID,
                state: state,
                statusCode: event.statusCode,
                bodyByteCount: event.bodyByteCount,
                bodyPreview: bodyPreview,
                elapsedText: event.elapsedMilliseconds.map(elapsedText),
                isTruncated: bodyPreview?.hasSuffix("\n...<truncated>") == true
            )
        }
    }

    public func statusSummary(from trace: SourceTrace, sourceID: String? = nil) -> SourceTraceStatusSummary? {
        let event = trace.events.last { event in
            guard event.phase == .debug || event.phase == .error else {
                return false
            }
            if let sourceID, event.sourceID != sourceID {
                return false
            }
            return event.phase == .error || event.message.count < 30
        }
        guard let event else {
            return nil
        }
        let state = event.state ?? (event.phase == .error ? -1 : nil)
        return SourceTraceStatusSummary(
            sourceID: event.sourceID,
            message: strippedDebugSymbols(from: event.message),
            elapsedText: elapsedText(milliseconds: event.elapsedMilliseconds ?? 0),
            state: state,
            isError: event.phase == .error || state == -1
        )
    }

    public func exportText(from trace: SourceTrace, includesSnapshots: Bool = true) -> String {
        exportText(
            rows: printableRows(from: trace),
            snapshots: pageSnapshots(from: trace),
            includesSnapshots: includesSnapshots
        )
    }

    public func exportText(
        rows: [SourceTraceRow],
        snapshots: [SourceTracePageSnapshot] = [],
        includesSnapshots: Bool = true
    ) -> String {
        var lines = ["运行轨迹"]

        if !rows.isEmpty {
            lines.append("")
            lines.append("事件")
            for row in rows {
                lines.append(exportHeader(for: row))
                lines.append("source: \(row.sourceID)")
                if !row.detail.isEmpty {
                    lines.append("detail: \(row.detail)")
                }
                appendHeaders(row.headers, to: &lines)
                if let bodyPreview = row.bodyPreview, !bodyPreview.isEmpty {
                    lines.append("body:")
                    lines.append(bodyPreview)
                }
            }
        }

        if includesSnapshots, !snapshots.isEmpty {
            lines.append("")
            lines.append("页面快照")
            for snapshot in snapshots {
                lines.append(exportHeader(for: snapshot))
                lines.append("source: \(snapshot.sourceID)")
                var meta = [String]()
                if let bodyByteCount = snapshot.bodyByteCount {
                    meta.append("\(bodyByteCount) bytes")
                }
                if snapshot.isTruncated {
                    meta.append("已截断")
                }
                if !meta.isEmpty {
                    lines.append("meta: \(meta.joined(separator: " · "))")
                }
                if let bodyPreview = snapshot.bodyPreview, !bodyPreview.isEmpty {
                    lines.append("body:")
                    lines.append(bodyPreview)
                }
            }
        }

        return lines.joined(separator: "\n")
    }

    private func title(for event: SourceTraceEvent) -> String {
        switch event.phase {
        case .debug:
            return event.message
        case .request:
            return [event.method, event.url].compactMap { $0 }.joined(separator: " ")
        case .response:
            return event.statusCode.map { "HTTP \($0)" } ?? "Response"
        case .parse:
            return "Parse"
        case .error:
            return "Error"
        }
    }

    private func detail(for event: SourceTraceEvent) -> String {
        if event.phase == .debug {
            return event.state.map { "state=\($0)" } ?? ""
        }
        var parts = [event.message]
        if event.phase == .error,
           let url = event.url,
           !url.isEmpty {
            parts.append([event.method, url].compactMap { $0 }.joined(separator: " "))
        }
        if let bodyByteCount = event.bodyByteCount {
            parts.append("\(bodyByteCount) bytes")
        }
        return parts.joined(separator: " · ")
    }

    private func exportHeader(for row: SourceTraceRow) -> String {
        var parts = ["[\(phaseTitle(row.phase))]"]
        if let elapsedText = row.elapsedText {
            parts.append(elapsedText)
        }
        if let state = row.state {
            parts.append("state=\(state)")
        }
        if row.isError {
            parts.append("ERROR")
        }
        parts.append(row.title)
        return parts.joined(separator: " ")
    }

    private func exportHeader(for snapshot: SourceTracePageSnapshot) -> String {
        var parts = ["[SNAPSHOT]", snapshot.title, "state=\(snapshot.state)"]
        if let statusCode = snapshot.statusCode {
            parts.append("HTTP \(statusCode)")
        }
        if let elapsedText = snapshot.elapsedText {
            parts.append(elapsedText)
        }
        return parts.joined(separator: " ")
    }

    private func appendHeaders(_ headers: [String: String], to lines: inout [String]) {
        guard !headers.isEmpty else {
            return
        }
        lines.append("headers:")
        for key in headers.keys.sorted() {
            lines.append("\(key): \(headers[key] ?? "")")
        }
    }

    private func phaseTitle(_ phase: SourceTracePhase) -> String {
        switch phase {
        case .debug:
            return "DEBUG"
        default:
            return phase.rawValue.uppercased()
        }
    }

    private func strippedDebugSymbols(from message: String) -> String {
        let symbols: Set<Character> = ["⇒", "◇", "┌", "└", "≡"]
        return String(message.filter { !symbols.contains($0) })
    }

    private func elapsedText(milliseconds: Int) -> String {
        let clamped = max(0, milliseconds)
        let minutes = (clamped / 60_000) % 60
        let seconds = (clamped / 1_000) % 60
        let millis = clamped % 1_000
        return String(format: "[%02d:%02d.%03d]", minutes, seconds, millis)
    }

    private static let androidHiddenPrintStates: Set<Int> = [10, 20, 30, 40]
    private static let androidPageSnapshotTitles: [Int: String] = [
        10: "搜索页原文",
        20: "详情页原文",
        30: "目录页原文",
        40: "正文页原文"
    ]
}
