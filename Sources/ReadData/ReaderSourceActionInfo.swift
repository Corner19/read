import Foundation
import ReadCompatibility
import ReadSourceEngine

public struct ReaderSourceActionInfo: Codable, Equatable, Sendable {
    public var sourceID: String
    public var sourceName: String
    public var isSourceEnabled: Bool
    public var hasLoginURL: Bool
    public var currentChapterIsVIP: Bool
    public var currentChapterIsPay: Bool
    public var payActionScript: String?

    public init(
        sourceID: String,
        sourceName: String,
        isSourceEnabled: Bool = true,
        hasLoginURL: Bool = false,
        currentChapterIsVIP: Bool = false,
        currentChapterIsPay: Bool = false,
        payActionScript: String? = nil
    ) {
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.isSourceEnabled = isSourceEnabled
        self.hasLoginURL = hasLoginURL
        self.currentChapterIsVIP = currentChapterIsVIP
        self.currentChapterIsPay = currentChapterIsPay
        self.payActionScript = payActionScript
    }

    public init?(
        book: ShelfBook,
        sourceRecord: CompatibilityRepository.StoredBookSource?,
        currentChapter: SourceChapter?
    ) {
        guard !LocalTextBookResolver.isLocalTextBook(book),
              let sourceRecord else {
            return nil
        }
        let source = sourceRecord.source
        self.init(
            sourceID: source.sourceURL?.trimmedNilIfEmpty ?? sourceRecord.storageID,
            sourceName: source.name?.trimmedNilIfEmpty ?? source.sourceURL?.trimmedNilIfEmpty ?? sourceRecord.storageID,
            isSourceEnabled: source.isEnabled,
            hasLoginURL: source.loginURL?.trimmedNilIfEmpty != nil,
            currentChapterIsVIP: currentChapter?.isVIP == true,
            currentChapterIsPay: currentChapter?.isPay == true,
            payActionScript: Self.payActionScript(in: source)
        )
    }

    public var canLogin: Bool {
        hasLoginURL
    }

    public var shouldShowChapterPay: Bool {
        hasLoginURL && currentChapterIsVIP && !currentChapterIsPay
    }

    public var hasExecutablePayAction: Bool {
        payActionScript?.trimmedNilIfEmpty != nil
    }

    public var canEditSource: Bool {
        !sourceID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var canDisableSource: Bool {
        isSourceEnabled && canEditSource
    }

    public var statusText: String {
        isSourceEnabled ? "已启用" : "已禁用"
    }

    public static func payActionScript(in source: BookSourceEnvelope) -> String? {
        if let script = source.raw["ruleContent"]?.objectValue?["payAction"]?.stringValue?.trimmedNilIfEmpty {
            return script
        }
        if case .string(let rawRuleContent)? = source.raw["ruleContent"],
           let data = rawRuleContent.data(using: .utf8),
           let object = try? RoundTrip.decodeObject(data),
           let script = object["payAction"]?.stringValue?.trimmedNilIfEmpty {
            return script
        }
        return source.raw["payAction"]?.stringValue?.trimmedNilIfEmpty
    }
}

private extension Optional where Wrapped == String {
    var trimmedNilIfEmpty: String? {
        guard let value = self?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }
}

private extension String {
    var trimmedNilIfEmpty: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
