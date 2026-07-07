import Foundation
import ReadSourceEngine

public enum TextTocRuleAttemptStatus: String, Codable, Equatable, Sendable {
    case skippedDisabled
    case skippedEmptyRule
    case invalidPattern
    case notMatched
    case matched
}

public struct TextTocRuleAttempt: Codable, Equatable, Sendable {
    public var ruleID: String
    public var ruleName: String?
    public var serialNumber: Int
    public var status: TextTocRuleAttemptStatus
    public var message: String?
    public var chapterCount: Int

    public init(
        ruleID: String,
        ruleName: String? = nil,
        serialNumber: Int,
        status: TextTocRuleAttemptStatus,
        message: String? = nil,
        chapterCount: Int = 0
    ) {
        self.ruleID = ruleID
        self.ruleName = ruleName
        self.serialNumber = serialNumber
        self.status = status
        self.message = message
        self.chapterCount = chapterCount
    }
}

public struct TextTocRuleImportResult: Equatable, Sendable {
    public var document: LocalBookDocument
    public var selectedRuleID: String?
    public var selectedRuleName: String?
    public var attemptedRuleIDs: [String]
    public var attempts: [TextTocRuleAttempt]

    public init(
        document: LocalBookDocument,
        selectedRuleID: String?,
        selectedRuleName: String?,
        attemptedRuleIDs: [String],
        attempts: [TextTocRuleAttempt] = []
    ) {
        self.document = document
        self.selectedRuleID = selectedRuleID
        self.selectedRuleName = selectedRuleName
        self.attemptedRuleIDs = attemptedRuleIDs
        self.attempts = attempts
    }
}

public struct TextTocRuleTXTImporter: Sendable {
    private let importer = TXTBookImporter()

    public init() {}

    public func importBook(
        text: String,
        title: String = "Local TXT Book",
        author: String? = nil,
        rules: [TextTocRuleEnvelope]
    ) throws -> TextTocRuleImportResult {
        let candidates = rules
            .sorted {
                if $0.serialNumber == $1.serialNumber {
                    return $0.id < $1.id
                }
                return $0.serialNumber < $1.serialNumber
            }

        var attemptedRuleIDs = [String]()
        var attempts = [TextTocRuleAttempt]()
        for rule in candidates {
            if !rule.isEnabled {
                attempts.append(attempt(rule, status: .skippedDisabled, message: "Rule is disabled."))
                continue
            }

            guard let pattern = rule.rule?.trimmingCharacters(in: .whitespacesAndNewlines), !pattern.isEmpty else {
                attempts.append(attempt(rule, status: .skippedEmptyRule, message: "Rule has no regex pattern."))
                continue
            }

            attemptedRuleIDs.append(rule.id)
            let document: LocalBookDocument
            do {
                document = try importer.importBook(
                    text: text,
                    options: TXTImportOptions(title: title, author: author, chapterPattern: pattern)
                )
            } catch LocalBookImportError.invalidChapterPattern {
                attempts.append(attempt(rule, status: .invalidPattern, message: "Rule regex pattern is invalid."))
                continue
            }

            guard document.hasDetectedChapters else {
                attempts.append(attempt(
                    rule,
                    status: .notMatched,
                    message: "Rule produced no detected chapters.",
                    chapterCount: document.chapters.count
                ))
                continue
            }

            attempts.append(attempt(
                rule,
                status: .matched,
                message: "Rule produced detected chapters.",
                chapterCount: document.chapters.count
            ))
            return TextTocRuleImportResult(
                document: document,
                selectedRuleID: rule.id,
                selectedRuleName: rule.name,
                attemptedRuleIDs: attemptedRuleIDs,
                attempts: attempts
            )
        }

        return TextTocRuleImportResult(
            document: try importer.importBook(
                text: text,
                options: TXTImportOptions(title: title, author: author)
            ),
            selectedRuleID: nil,
            selectedRuleName: nil,
            attemptedRuleIDs: attemptedRuleIDs,
            attempts: attempts
        )
    }

    private func attempt(
        _ rule: TextTocRuleEnvelope,
        status: TextTocRuleAttemptStatus,
        message: String?,
        chapterCount: Int = 0
    ) -> TextTocRuleAttempt {
        TextTocRuleAttempt(
            ruleID: rule.id,
            ruleName: rule.name,
            serialNumber: rule.serialNumber,
            status: status,
            message: message,
            chapterCount: chapterCount
        )
    }
}

private extension LocalBookDocument {
    var hasDetectedChapters: Bool {
        chapters.count > 1 || chapters.first?.title != "正文"
    }
}
