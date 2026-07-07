import Foundation
import ReadCompatibility

public enum SourceGoldenOutputKind: String, Codable, Equatable, Sendable {
    case search
    case explore
    case detail
    case toc
    case content
}

public struct SourceGoldenOutputRunner: Sendable {
    private let searchNormalizer = SourceSearchNormalizer()
    private let exploreNormalizer = SourceExploreNormalizer()
    private let contentNormalizer = SourceContentNormalizer()

    public init() {}

    public func run(
        kind: SourceGoldenOutputKind,
        source: BookSourceEnvelope,
        fixture: [String: JSONValue],
        context: RuleContext = RuleContext()
    ) throws -> DiffReport {
        guard
            let input = fixture["input"]?.objectValue,
            let response = input["mockResponse"],
            let expected = fixture["androidExpected"]
        else {
            throw SourceRuleError.missingRule("golden fixture input/androidExpected")
        }

        let fixtureSource = input["source"]?.objectValue.map(BookSourceEnvelope.init(raw:)) ?? source
        let actual = try normalizedOutput(kind: kind, source: fixtureSource, response: response, context: context)
        return diff(expected: expected, actual: actual)
    }

    public func normalizedOutput(
        kind: SourceGoldenOutputKind,
        source: BookSourceEnvelope,
        response: JSONValue,
        context: RuleContext = RuleContext()
    ) throws -> JSONValue {
        switch kind {
        case .search:
            return .object([
                "results": .array(try searchNormalizer.results(
                    source: source,
                    response: response,
                    context: context
                ).map(searchResultValue(_:)))
            ])
        case .explore:
            return explorePageValue(try exploreNormalizer.page(
                source: source,
                response: response,
                context: context
            ))
        case .detail:
            return bookInfoValue(try contentNormalizer.bookInfo(
                source: source,
                response: response,
                context: context
            ))
        case .toc:
            return .object([
                "chapters": .array(try contentNormalizer.chapters(
                    source: source,
                    response: response,
                    context: context
                ).map(chapterValue(_:)))
            ])
        case .content:
            return contentValue(try contentNormalizer.content(
                source: source,
                response: response,
                context: context
            ))
        }
    }

    public func diff(expected: JSONValue, actual: JSONValue, path: String = "$") -> DiffReport {
        var report = DiffReport()
        appendDiffs(expected: expected, actual: actual, path: path, report: &report)
        return report
    }

    private func appendDiffs(
        expected: JSONValue,
        actual: JSONValue,
        path: String,
        report: inout DiffReport
    ) {
        switch (expected, actual) {
        case (.object(let expectedObject), .object(let actualObject)):
            let keys = Set(expectedObject.keys).union(actualObject.keys).sorted()
            for key in keys {
                appendDiffs(
                    expected: expectedObject[key] ?? .null,
                    actual: actualObject[key] ?? .null,
                    path: "\(path).\(key)",
                    report: &report
                )
            }
        case (.array(let expectedArray), .array(let actualArray)):
            if expectedArray.count != actualArray.count {
                report.append(
                    kind: .field,
                    path: "\(path).count",
                    expected: String(expectedArray.count),
                    actual: String(actualArray.count)
                )
            }
            for index in 0..<min(expectedArray.count, actualArray.count) {
                appendDiffs(
                    expected: expectedArray[index],
                    actual: actualArray[index],
                    path: "\(path)[\(index)]",
                    report: &report
                )
            }
        default:
            if expected != actual {
                report.append(
                    kind: .field,
                    path: path,
                    expected: encodedString(expected),
                    actual: encodedString(actual)
                )
            }
        }
    }

    private func searchResultValue(_ result: SourceSearchResult) -> JSONValue {
        var object: [String: JSONValue] = ["name": .string(result.name)]
        if let author = result.author {
            object["author"] = .string(author)
        }
        if let kind = result.kind {
            object["kind"] = .string(kind)
        }
        if let coverURL = result.coverURL {
            object["coverURL"] = .string(coverURL)
        }
        if let intro = result.intro {
            object["intro"] = .string(intro)
        }
        if let wordCount = result.wordCount {
            object["wordCount"] = .string(wordCount)
        }
        if let latestChapterTitle = result.latestChapterTitle {
            object["latestChapterTitle"] = .string(latestChapterTitle)
        }
        if let bookURL = result.bookURL {
            object["bookURL"] = .string(bookURL)
        }
        return .object(object)
    }

    private func bookInfoValue(_ info: SourceBookInfo) -> JSONValue {
        objectValue([
            "name": info.name,
            "author": info.author,
            "kind": info.kind,
            "coverURL": info.coverURL,
            "intro": info.intro,
            "wordCount": info.wordCount,
            "latestChapterTitle": info.latestChapterTitle,
            "updateTime": info.updateTime,
            "sourceName": info.sourceName
        ])
    }

    private func chapterValue(_ chapter: SourceChapter) -> JSONValue {
        var object: [String: JSONValue] = [
            "title": .string(chapter.title),
            "order": .number(Double(chapter.order))
        ]
        if let url = chapter.url {
            object["url"] = .string(url)
        }
        if chapter.isVolume {
            object["isVolume"] = .bool(true)
        }
        if chapter.isVIP {
            object["isVIP"] = .bool(true)
        }
        if chapter.isPay {
            object["isPay"] = .bool(true)
        }
        if let tag = chapter.tag {
            object["tag"] = .string(tag)
        }
        if let wordCount = chapter.wordCount {
            object["wordCount"] = .string(wordCount)
        }
        if let variable = chapter.variable {
            object["variable"] = variable
        }
        if let imageURL = chapter.imageURL {
            object["imgUrl"] = .string(imageURL)
        }
        return .object(object)
    }

    private func explorePageValue(_ page: SourceExplorePage) -> JSONValue {
        var object: [String: JSONValue] = [
            "items": .array(page.items.map(exploreItemValue(_:))),
            "tabs": .array(page.tabs.map(exploreTabValue(_:))),
            "categories": .array(page.categories.map(exploreCategoryValue(_:)))
        ]
        if let sectionTitle = page.sectionTitle {
            object["sectionTitle"] = .string(sectionTitle)
        }
        if let nextPageURL = page.nextPageURL {
            object["nextPageURL"] = .string(nextPageURL)
        }
        if let style = page.style {
            object["style"] = .string(style)
        }
        return .object(object)
    }

    private func exploreItemValue(_ item: SourceExploreItem) -> JSONValue {
        objectValue([
            "title": item.title,
            "url": item.url,
            "kind": item.kind,
            "coverURL": item.coverURL,
            "intro": item.intro,
            "sectionTitle": item.sectionTitle,
            "style": item.style
        ])
    }

    private func exploreTabValue(_ tab: SourceExploreTab) -> JSONValue {
        var object = objectDictionary([
            "title": tab.title,
            "url": tab.url,
            "style": tab.style
        ])
        object["categories"] = .array(tab.categories.map(exploreCategoryValue(_:)))
        return .object(object)
    }

    private func exploreCategoryValue(_ category: SourceExploreCategory) -> JSONValue {
        var object = objectDictionary([
            "title": category.title,
            "url": category.url,
            "style": category.style
        ])
        object["children"] = .array(category.children.map(exploreCategoryValue(_:)))
        return .object(object)
    }

    private func contentValue(_ content: SourceChapterContent) -> JSONValue {
        var object: [String: JSONValue] = [
            "text": .string(content.text),
            "imageURLs": .array(content.imageURLs.map { .string($0) })
        ]
        if let nextPageURL = content.nextPageURL {
            object["nextPageURL"] = .string(nextPageURL)
        }
        return .object(object)
    }

    private func objectValue(_ values: [String: String?]) -> JSONValue {
        .object(objectDictionary(values))
    }

    private func objectDictionary(_ values: [String: String?]) -> [String: JSONValue] {
        values.reduce(into: [String: JSONValue]()) { result, pair in
            if let value = pair.value {
                result[pair.key] = .string(value)
            }
        }
    }

    private func encodedString(_ value: JSONValue) -> String {
        let data = (try? RoundTrip.encodeValue(value)) ?? Data("null".utf8)
        return String(data: data, encoding: .utf8) ?? "null"
    }
}
