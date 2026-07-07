import Foundation
import ReadCompatibility

public enum BookSourceCheckStatus: String, Codable, Equatable, Sendable {
    case success
    case failed
}

public struct BookSourceCheckOptions: Codable, Equatable, Sendable {
    public var keyword: String
    public var timeoutMilliseconds: Int
    public var checkDomain: Bool
    public var checkSearch: Bool
    public var checkDiscovery: Bool
    public var checkInfo: Bool
    public var checkToc: Bool
    public var checkContent: Bool
    public var writesSourceComment: Bool

    public init(
        keyword: String = "我的",
        timeoutMilliseconds: Int = 180_000,
        checkDomain: Bool = false,
        checkSearch: Bool = true,
        checkDiscovery: Bool = true,
        checkInfo: Bool = true,
        checkToc: Bool = true,
        checkContent: Bool = true,
        writesSourceComment: Bool = true
    ) {
        self.keyword = keyword
        self.timeoutMilliseconds = timeoutMilliseconds
        self.checkDomain = checkDomain
        self.checkSearch = checkSearch
        self.checkDiscovery = checkDiscovery
        self.checkInfo = checkInfo
        self.checkToc = checkToc
        self.checkContent = checkContent
        self.writesSourceComment = writesSourceComment
    }

    private enum CodingKeys: String, CodingKey {
        case keyword
        case timeoutMilliseconds
        case checkDomain
        case checkSearch
        case checkDiscovery
        case checkInfo
        case checkToc
        case checkContent
        case writesSourceComment
    }

    public init(from decoder: Decoder) throws {
        let defaults = BookSourceCheckOptions()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            keyword: try container.decodeIfPresent(String.self, forKey: .keyword) ?? defaults.keyword,
            timeoutMilliseconds: try container.decodeIfPresent(Int.self, forKey: .timeoutMilliseconds) ?? defaults.timeoutMilliseconds,
            checkDomain: try container.decodeIfPresent(Bool.self, forKey: .checkDomain) ?? defaults.checkDomain,
            checkSearch: try container.decodeIfPresent(Bool.self, forKey: .checkSearch) ?? defaults.checkSearch,
            checkDiscovery: try container.decodeIfPresent(Bool.self, forKey: .checkDiscovery) ?? defaults.checkDiscovery,
            checkInfo: try container.decodeIfPresent(Bool.self, forKey: .checkInfo) ?? defaults.checkInfo,
            checkToc: try container.decodeIfPresent(Bool.self, forKey: .checkToc) ?? defaults.checkToc,
            checkContent: try container.decodeIfPresent(Bool.self, forKey: .checkContent) ?? defaults.checkContent,
            writesSourceComment: try container.decodeIfPresent(Bool.self, forKey: .writesSourceComment) ?? defaults.writesSourceComment
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(keyword, forKey: .keyword)
        try container.encode(timeoutMilliseconds, forKey: .timeoutMilliseconds)
        try container.encode(checkDomain, forKey: .checkDomain)
        try container.encode(checkSearch, forKey: .checkSearch)
        try container.encode(checkDiscovery, forKey: .checkDiscovery)
        try container.encode(checkInfo, forKey: .checkInfo)
        try container.encode(checkToc, forKey: .checkToc)
        try container.encode(checkContent, forKey: .checkContent)
        try container.encode(writesSourceComment, forKey: .writesSourceComment)
    }
}

public struct BookSourceCheckIssue: Codable, Equatable, Sendable {
    public var group: String
    public var message: String
    public var isFailure: Bool

    public init(group: String, message: String? = nil, isFailure: Bool = true) {
        self.group = group
        self.message = message ?? group
        self.isFailure = isFailure
    }
}

public struct BookSourceCheckResult: Codable, Equatable, Sendable {
    public var sourceID: String
    public var status: BookSourceCheckStatus
    public var issues: [BookSourceCheckIssue]
    public var clearedGroups: [String]
    public var responseTimeMilliseconds: Int
    public var trace: SourceTrace
    public var statusSummary: SourceTraceStatusSummary?

    public init(
        sourceID: String,
        status: BookSourceCheckStatus,
        issues: [BookSourceCheckIssue] = [],
        clearedGroups: [String] = [],
        responseTimeMilliseconds: Int = 0,
        trace: SourceTrace = SourceTrace(),
        statusSummary: SourceTraceStatusSummary? = nil
    ) {
        self.sourceID = sourceID
        self.status = status
        self.issues = issues
        self.clearedGroups = clearedGroups
        self.responseTimeMilliseconds = responseTimeMilliseconds
        self.trace = trace
        self.statusSummary = statusSummary
    }

    private enum CodingKeys: String, CodingKey {
        case sourceID
        case status
        case issues
        case clearedGroups
        case responseTimeMilliseconds
        case trace
        case statusSummary
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            sourceID: try container.decode(String.self, forKey: .sourceID),
            status: try container.decode(BookSourceCheckStatus.self, forKey: .status),
            issues: try container.decodeIfPresent([BookSourceCheckIssue].self, forKey: .issues) ?? [],
            clearedGroups: try container.decodeIfPresent([String].self, forKey: .clearedGroups) ?? [],
            responseTimeMilliseconds: try container.decodeIfPresent(Int.self, forKey: .responseTimeMilliseconds) ?? 0,
            trace: try container.decodeIfPresent(SourceTrace.self, forKey: .trace) ?? SourceTrace(),
            statusSummary: try container.decodeIfPresent(SourceTraceStatusSummary.self, forKey: .statusSummary)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(sourceID, forKey: .sourceID)
        try container.encode(status, forKey: .status)
        try container.encode(issues, forKey: .issues)
        try container.encode(clearedGroups, forKey: .clearedGroups)
        try container.encode(responseTimeMilliseconds, forKey: .responseTimeMilliseconds)
        try container.encode(trace, forKey: .trace)
        try container.encodeIfPresent(statusSummary, forKey: .statusSummary)
    }

    public var failureMessage: String? {
        let failures = uniqueIssueMessages(issues.filter(\.isFailure))
        guard !failures.isEmpty else {
            return nil
        }
        return failures.joined(separator: ",")
    }

    private func uniqueIssueMessages(_ issues: [BookSourceCheckIssue]) -> [String] {
        var seen = Set<String>()
        var result = [String]()
        for issue in issues {
            let message = issue.message.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !message.isEmpty, !seen.contains(message) else {
                continue
            }
            seen.insert(message)
            result.append(message)
        }
        return result
    }
}

public struct BookSourceCheckRunner<Transport: SourceTransport>: Sendable {
    public var pipeline: SourcePipeline<Transport>
    public var options: BookSourceCheckOptions
    public var domainProbe: any BookSourceDomainProbing

    public init(
        pipeline: SourcePipeline<Transport>,
        options: BookSourceCheckOptions = BookSourceCheckOptions(),
        domainProbe: any BookSourceDomainProbing = SocketBookSourceDomainProbe()
    ) {
        self.pipeline = pipeline
        self.options = options
        self.domainProbe = domainProbe
    }

    public mutating func check(source: BookSourceEnvelope) -> BookSourceCheckResult {
        let sourceID = source.sourceURL ?? source.name ?? "default"
        let startedAt = Date()
        var clearedGroups = [String]()
        pipeline.trace.recordDebug(sourceID: sourceID, message: "开始校验", elapsedMilliseconds: 0)

        do {
            let issues = try runChecks(source: source, clearedGroups: &clearedGroups)
            return finish(
                sourceID: sourceID,
                startedAt: startedAt,
                issues: issues,
                clearedGroups: clearedGroups
            )
        } catch let error as BookSourceCheckFailure {
            return finish(
                sourceID: sourceID,
                startedAt: startedAt,
                issues: [error.issue],
                clearedGroups: clearedGroups
            )
        } catch {
            let failure = pipeline.classifyFailure(error, source: source)
            return finish(
                sourceID: sourceID,
                startedAt: startedAt,
                issues: [BookSourceCheckIssue(
                    group: checkFailureGroup(for: failure),
                    message: failure.message
                )],
                clearedGroups: clearedGroups
            )
        }
    }

    private func checkFailureGroup(for failure: SourceFailure) -> String {
        failure.kind == .unsupportedRuleSyntax ? "js失效" : "网站失效"
    }

    private mutating func runChecks(
        source: BookSourceEnvelope,
        clearedGroups: inout [String]
    ) throws -> [BookSourceCheckIssue] {
        var issues = [BookSourceCheckIssue]()

        if options.checkDomain {
            try checkDomain(source: source)
        }
        if options.checkSearch {
            issues.append(contentsOf: try checkSearch(source: source, clearedGroups: &clearedGroups))
        }
        if options.checkDiscovery {
            issues.append(contentsOf: try checkDiscovery(source: source, clearedGroups: &clearedGroups))
        }

        return issues
    }

    private mutating func checkDomain(source: BookSourceEnvelope) throws {
        let sourceID = source.sourceURL ?? source.name ?? "default"
        pipeline.trace.recordDebug(sourceID: sourceID, message: "检测域名")
        guard let sourceURL = source.sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              sourceURL.lowercased().hasPrefix("http")
        else {
            throw BookSourceCheckFailure(group: "域名失效", message: "源地址不是http链接")
        }
        guard domainProbe.isReachable(
            sourceURL: sourceURL,
            timeoutMilliseconds: min(options.timeoutMilliseconds, 2_000)
        ) else {
            throw BookSourceCheckFailure(group: "域名失效", message: "源地址不可访问")
        }
    }

    private mutating func checkSearch(
        source: BookSourceEnvelope,
        clearedGroups: inout [String]
    ) throws -> [BookSourceCheckIssue] {
        guard hasText(source.raw["searchUrl"]?.stringValue) else {
            return [BookSourceCheckIssue(group: "搜索链接规则为空", message: "搜索URL为空", isFailure: false)]
        }

        clearedGroups.append("搜索链接规则为空")
        let results = try pipeline.search(source: source, keyword: checkKeyword(for: source))
        guard let first = results.first else {
            return [BookSourceCheckIssue(group: "搜索失效")]
        }
        return try checkBook(
            source: source,
            bookURL: first.bookURL,
            groupPrefix: "搜索",
            clearedGroups: &clearedGroups
        )
    }

    private func checkKeyword(for source: BookSourceEnvelope) -> String {
        guard let rawKeyword = source.raw["ruleSearch"]?.objectValue?["checkKeyWord"]?.stringValue else {
            return options.keyword
        }
        let keyword = rawKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty,
              !keyword.contains("http"),
              !keyword.contains("::"),
              !keyword.contains("++"),
              !keyword.contains("--")
        else {
            return options.keyword
        }
        return keyword
    }

    private mutating func checkDiscovery(
        source: BookSourceEnvelope,
        clearedGroups: inout [String]
    ) throws -> [BookSourceCheckIssue] {
        guard hasText(source.raw["exploreUrl"]?.stringValue) else {
            return []
        }

        guard hasExploreRules(source) else {
            return [BookSourceCheckIssue(group: "发现规则为空", isFailure: false)]
        }

        clearedGroups.append("发现规则为空")
        let items = try pipeline.exploreItems(source: source)
        guard let first = items.first else {
            return [BookSourceCheckIssue(group: "发现失效")]
        }
        return try checkBook(
            source: source,
            bookURL: first.url,
            groupPrefix: "发现",
            clearedGroups: &clearedGroups
        )
    }

    private mutating func checkBook(
        source: BookSourceEnvelope,
        bookURL: String?,
        groupPrefix: String,
        clearedGroups: inout [String]
    ) throws -> [BookSourceCheckIssue] {
        guard options.checkInfo else {
            return []
        }
        guard let bookURL = bookURL?.trimmingCharacters(in: .whitespacesAndNewlines), !bookURL.isEmpty else {
            return [BookSourceCheckIssue(group: "\(groupPrefix)详情链接为空")]
        }

        clearedGroups.append("\(groupPrefix)详情链接为空")
        _ = try pipeline.bookInfo(source: source, bookURL: bookURL)

        guard options.checkToc else {
            return []
        }
        let chapters = try pipeline.chapters(source: source, bookURL: bookURL)
        guard let chapter = chapters.first(where: { $0.url != nil }),
              let chapterURL = chapter.url else {
            return [BookSourceCheckIssue(group: "\(groupPrefix)目录失效")]
        }

        if options.checkContent {
            do {
                _ = try pipeline.validatedContent(
                    source: source,
                    chapterURL: chapterURL,
                    chapterTitle: chapter.title
                )
            } catch SourcePipelineError.emptyContent {
                return [BookSourceCheckIssue(group: "\(groupPrefix)正文失效")]
            }
        }
        return []
    }

    private func hasExploreRules(_ source: BookSourceEnvelope) -> Bool {
        guard let rules = source.raw["ruleExplore"]?.objectValue
            ?? source.raw["ruleDiscover"]?.objectValue
            ?? source.raw["ruleExploreList"]?.objectValue
        else {
            return false
        }
        return hasText(firstString(fields: ["exploreList", "bookList", "list", "items"], in: rules))
            || hasText(firstString(fields: ["tabList", "tabs", "exploreTabs", "discoverTabs"], in: rules))
            || hasText(firstString(fields: ["categoryList", "categories", "classifyList", "groups"], in: rules))
    }

    private func firstString(fields: [String], in object: [String: JSONValue]) -> String? {
        for field in fields {
            if let value = object[field]?.stringValue {
                return value
            }
        }
        return nil
    }

    private func hasText(_ value: String?) -> Bool {
        value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    private mutating func finish(
        sourceID: String,
        startedAt: Date,
        issues: [BookSourceCheckIssue],
        clearedGroups: [String]
    ) -> BookSourceCheckResult {
        let elapsed = max(0, Int(Date().timeIntervalSince(startedAt) * 1000))
        let failureMessage = BookSourceCheckResult(
            sourceID: sourceID,
            status: .failed,
            issues: issues
        ).failureMessage
        let status: BookSourceCheckStatus = failureMessage == nil ? .success : .failed
        let message = failureMessage.map { "校验失败:\($0)" } ?? "校验成功"
        pipeline.trace.recordDebug(
            sourceID: sourceID,
            message: message,
            state: status == .success ? 1000 : -1,
            elapsedMilliseconds: elapsed
        )
        let responseTime = status == .success ? elapsed : options.timeoutMilliseconds + elapsed
        return BookSourceCheckResult(
            sourceID: sourceID,
            status: status,
            issues: issues,
            clearedGroups: uniqueGroups(clearedGroups),
            responseTimeMilliseconds: responseTime,
            trace: pipeline.trace,
            statusSummary: SourceTraceFormatter().statusSummary(from: pipeline.trace, sourceID: sourceID)
        )
    }

    private func uniqueGroups(_ groups: [String]) -> [String] {
        var seen = Set<String>()
        var result = [String]()
        for group in groups where !group.isEmpty && !seen.contains(group) {
            seen.insert(group)
            result.append(group)
        }
        return result
    }
}

private struct BookSourceCheckFailure: Error {
    var issue: BookSourceCheckIssue

    init(group: String, message: String? = nil) {
        self.issue = BookSourceCheckIssue(group: group, message: message)
    }
}

public struct BookSourceCheckApplicationPlan: Codable, Equatable, Sendable {
    public var sourceID: String
    public var originalGroups: [String]
    public var updatedGroups: [String]
    public var addedGroups: [String]
    public var removedGroups: [String]
    public var responseTimeMilliseconds: Int
    public var updatedSource: BookSourceEnvelope

    public init(
        sourceID: String,
        originalGroups: [String],
        updatedGroups: [String],
        addedGroups: [String],
        removedGroups: [String],
        responseTimeMilliseconds: Int,
        updatedSource: BookSourceEnvelope
    ) {
        self.sourceID = sourceID
        self.originalGroups = originalGroups
        self.updatedGroups = updatedGroups
        self.addedGroups = addedGroups
        self.removedGroups = removedGroups
        self.responseTimeMilliseconds = responseTimeMilliseconds
        self.updatedSource = updatedSource
    }
}

public struct BookSourceCheckResultApplier: Sendable {
    public init() {}

    public func applicationPlan(
        source: BookSourceEnvelope,
        result: BookSourceCheckResult,
        writesSourceComment: Bool = false
    ) -> BookSourceCheckApplicationPlan {
        let originalGroups = splitGroups(source.group)
        let explicitlyClearedGroups = Set(result.clearedGroups)
        let cleanedGroups = originalGroups.filter {
            !isInvalidCheckGroup($0) && !explicitlyClearedGroups.contains($0)
        }
        let resultGroups = uniqueGroups(result.issues.map(\.group))
        let updatedGroups = uniqueGroups(cleanedGroups + resultGroups)
        let removedGroups = originalGroups.filter { !updatedGroups.contains($0) }
        let addedGroups = updatedGroups.filter { !originalGroups.contains($0) }
        var updatedSource = source
        if updatedGroups.isEmpty {
            updatedSource.raw["bookSourceGroup"] = nil
        } else {
            updatedSource.raw["bookSourceGroup"] = .string(updatedGroups.joined(separator: ","))
        }
        updatedSource.raw["respondTime"] = .number(Double(result.responseTimeMilliseconds))
        if writesSourceComment {
            updatedSource.raw["bookSourceComment"] = updatedComment(
                source.raw["bookSourceComment"]?.stringValue,
                failureMessage: result.failureMessage
            )
        }

        return BookSourceCheckApplicationPlan(
            sourceID: result.sourceID,
            originalGroups: originalGroups,
            updatedGroups: updatedGroups,
            addedGroups: addedGroups,
            removedGroups: removedGroups,
            responseTimeMilliseconds: result.responseTimeMilliseconds,
            updatedSource: updatedSource
        )
    }

    private func splitGroups(_ value: String?) -> [String] {
        guard let value else {
            return []
        }
        return uniqueGroups(value
            .split { character in
                character == "," || character == "，"
            }
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
        )
    }

    private func uniqueGroups(_ groups: [String]) -> [String] {
        var seen = Set<String>()
        var result = [String]()
        for group in groups where !group.isEmpty && !seen.contains(group) {
            seen.insert(group)
            result.append(group)
        }
        return result
    }

    private func isInvalidCheckGroup(_ group: String) -> Bool {
        group.contains("失效")
            || group == "校验超时"
    }

    private func updatedComment(_ comment: String?, failureMessage: String?) -> JSONValue? {
        let cleanedComment = removeErrorComments(from: comment)
        guard let failureMessage else {
            return cleanedComment.map(JSONValue.string)
        }
        let error = "// Error: \(failureMessage)"
        guard let cleanedComment, !cleanedComment.isEmpty else {
            return .string(error)
        }
        return .string("\(error)\n\n\(cleanedComment)")
    }

    private func removeErrorComments(from comment: String?) -> String? {
        guard let comment else {
            return nil
        }
        let cleaned = comment
            .components(separatedBy: "\n\n")
            .filter { !$0.hasPrefix("// Error: ") }
            .joined(separator: "\n")
        return cleaned.isEmpty ? nil : cleaned
    }
}
