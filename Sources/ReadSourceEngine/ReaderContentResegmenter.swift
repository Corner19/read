import Foundation

public struct ReaderContentResegmentationResult: Codable, Equatable, Sendable {
    public var text: String
    public var changed: Bool

    public init(text: String, changed: Bool) {
        self.text = text
        self.changed = changed
    }
}

public struct ReaderContentResegmenter: Sendable {
    public init() {}

    public func reSegment(_ text: String, chapterTitle: String?) -> ReaderContentResegmentationResult {
        let unified = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "&quot;", with: "“")
            .replacingOccurrences(
                of: #"[:：]['"‘”“]+"#,
                with: "：“",
                options: .regularExpression
            )
            .replacingOccurrences(
                of: #"["”“]+\s*["”“][\s"”“]*"#,
                with: "”\n“",
                options: .regularExpression
            )
        let joined = joinedBrokenParagraphs(unified, chapterTitle: chapterTitle)
        let segmented = deterministicSentenceBreaks(joined)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        return ReaderContentResegmentationResult(text: segmented, changed: segmented != text)
    }

    private func joinedBrokenParagraphs(_ text: String, chapterTitle: String?) -> String {
        let title = chapterTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let parts = text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { stripInnerWhitespace(String($0)) }

        var output = ""
        for (index, part) in parts.enumerated() {
            guard !part.isEmpty else {
                continue
            }
            if index == 0, !title.isEmpty, part == stripInnerWhitespace(title) {
                continue
            }
            if shouldStartNewParagraph(after: output), !output.hasSuffix("\n") {
                output.append("\n")
            }
            output.append(part)
        }
        return output
    }

    private func deterministicSentenceBreaks(_ text: String) -> String {
        text
            .replacingOccurrences(
                of: #"["”“]+(？。！?!~)["”“]+"#,
                with: "”$1\n“",
                options: .regularExpression
            )
            .replacingOccurrences(
                of: #"["”“]+(？。！?!~)([^"”“])"#,
                with: "”$1\n$2",
                options: .regularExpression
            )
            .replacingOccurrences(
                of: #"([问说喊唱叫骂道着答])[\.。]"#,
                with: "$1。\n",
                options: .regularExpression
            )
            .replacingOccurrences(
                of: #"([。！？!?~]+[”"']?)(?=[“"'])"#,
                with: "$1\n",
                options: .regularExpression
            )
            .replacingOccurrences(
                of: #"([。！？!?~]+[”"'])(?=[^\n\s”"'])"#,
                with: "$1\n",
                options: .regularExpression
            )
            .replacingOccurrences(
                of: #"\n(\s*)"#,
                with: "\n",
                options: .regularExpression
            )
    }

    private func shouldStartNewParagraph(after text: String) -> Bool {
        let chars = Array(text)
        guard let last = chars.last else {
            return false
        }
        if isSentenceEnd(last) {
            return true
        }
        if isRightQuote(last), chars.count >= 2 {
            return isSentenceEnd(chars[chars.count - 2])
        }
        return false
    }

    private func stripInnerWhitespace(_ text: String) -> String {
        text.replacingOccurrences(
            of: #"[　\s]+"#,
            with: "",
            options: .regularExpression
        )
    }

    private func isSentenceEnd(_ character: Character) -> Bool {
        "。！？!?~".contains(character)
    }

    private func isRightQuote(_ character: Character) -> Bool {
        "\"'”’".contains(character)
    }
}
