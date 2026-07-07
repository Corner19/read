import Foundation
import CoreFoundation
import ZIPFoundation

public enum LocalBookFormat: String, Codable, Equatable, Sendable {
    case txt
    case epub
}

public struct LocalBookAnchor: Codable, Equatable, Sendable {
    public var identifier: String
    public var characterOffset: Int
    public var sourceAttribute: String
    public var order: Int

    public init(identifier: String, characterOffset: Int, sourceAttribute: String, order: Int) {
        self.identifier = identifier
        self.characterOffset = max(characterOffset, 0)
        self.sourceAttribute = sourceAttribute
        self.order = max(order, 0)
    }
}

public struct LocalBookChapter: Codable, Equatable, Sendable {
    public var title: String
    public var content: SourceChapterContent
    public var order: Int
    public var href: String?
    public var anchors: [LocalBookAnchor]?

    public init(
        title: String,
        content: SourceChapterContent,
        order: Int,
        href: String? = nil,
        anchors: [LocalBookAnchor]? = nil
    ) {
        self.title = title
        self.content = content
        self.order = order
        self.href = href
        self.anchors = anchors
    }
}

public enum LocalBookResourceRole: String, Codable, Equatable, Sendable {
    case cover
    case navigation
    case stylesheet
    case image
    case font
    case other
}

public struct LocalBookResource: Codable, Equatable, Sendable {
    public var path: String
    public var contentType: String?
    public var role: LocalBookResourceRole
    public var data: Data
    public var byteCount: Int

    public init(
        path: String,
        contentType: String? = nil,
        role: LocalBookResourceRole = .other,
        data: Data,
        byteCount: Int? = nil
    ) {
        self.path = path
        self.contentType = contentType
        self.role = role
        self.data = data
        self.byteCount = byteCount ?? data.count
    }
}

public struct LocalBookNavigationLink: Codable, Equatable, Sendable {
    public var navigationType: String
    public var title: String
    public var href: String
    public var order: Int
    public var level: Int?
    public var parentTitle: String?
    public var parentHref: String?

    public init(
        navigationType: String,
        title: String,
        href: String,
        order: Int,
        level: Int? = nil,
        parentTitle: String? = nil,
        parentHref: String? = nil
    ) {
        self.navigationType = navigationType
        self.title = title
        self.href = href
        self.order = order
        self.level = level
        self.parentTitle = parentTitle
        self.parentHref = parentHref
    }
}

public struct LocalBookRemoteResource: Codable, Equatable, Sendable {
    public var url: String
    public var contentType: String?
    public var role: LocalBookResourceRole
    public var referencedBy: String?
    public var order: Int

    public init(
        url: String,
        contentType: String? = nil,
        role: LocalBookResourceRole = .other,
        referencedBy: String? = nil,
        order: Int
    ) {
        self.url = url
        self.contentType = contentType
        self.role = role
        self.referencedBy = referencedBy
        self.order = order
    }
}

public enum LocalBookProtectionStatus: String, Codable, Equatable, Sendable {
    case detectedUnsupported
}

public struct LocalBookEncryptedResource: Codable, Equatable, Sendable {
    public var path: String
    public var algorithm: String?
    public var order: Int

    public init(path: String, algorithm: String? = nil, order: Int) {
        self.path = path
        self.algorithm = algorithm
        self.order = order
    }
}

public struct LocalBookProtectionInfo: Codable, Equatable, Sendable {
    public var hasEncryptionXML: Bool
    public var status: LocalBookProtectionStatus
    public var sourcePath: String
    public var encryptedResources: [LocalBookEncryptedResource]

    public init(
        hasEncryptionXML: Bool = true,
        status: LocalBookProtectionStatus = .detectedUnsupported,
        sourcePath: String = "META-INF/encryption.xml",
        encryptedResources: [LocalBookEncryptedResource] = []
    ) {
        self.hasEncryptionXML = hasEncryptionXML
        self.status = status
        self.sourcePath = sourcePath
        self.encryptedResources = encryptedResources
    }
}

public struct LocalBookDocument: Codable, Equatable, Sendable {
    public var title: String
    public var author: String?
    public var format: LocalBookFormat
    public var chapters: [LocalBookChapter]
    public var originalData: Data?
    public var charset: String?
    public var cover: LocalBookResource?
    public var resources: [LocalBookResource]?
    public var navigationLinks: [LocalBookNavigationLink]?
    public var remoteResources: [LocalBookRemoteResource]?
    public var protectionInfo: LocalBookProtectionInfo?

    public init(
        title: String,
        author: String? = nil,
        format: LocalBookFormat,
        chapters: [LocalBookChapter],
        originalData: Data? = nil,
        charset: String? = nil,
        cover: LocalBookResource? = nil,
        resources: [LocalBookResource]? = nil,
        navigationLinks: [LocalBookNavigationLink]? = nil,
        remoteResources: [LocalBookRemoteResource]? = nil,
        protectionInfo: LocalBookProtectionInfo? = nil
    ) {
        self.title = title
        self.author = author
        self.format = format
        self.chapters = chapters
        self.originalData = originalData
        self.charset = charset
        self.cover = cover
        self.resources = resources
        self.navigationLinks = navigationLinks
        self.remoteResources = remoteResources
        self.protectionInfo = protectionInfo
    }
}

public struct TXTImportOptions: Codable, Equatable, Sendable {
    public var title: String
    public var author: String?
    public var chapterPattern: String
    public var maxChapterCharacters: Int?
    public var charset: String?

    public init(
        title: String = "Local TXT Book",
        author: String? = nil,
        chapterPattern: String = #"(?m)^[ \t]*(第[0-9一二三四五六七八九十百千万零〇两]+[章节回卷部集](?:[ \t:：].*)?)$"#,
        maxChapterCharacters: Int? = nil,
        charset: String? = nil
    ) {
        self.title = title
        self.author = author
        self.chapterPattern = chapterPattern
        self.maxChapterCharacters = maxChapterCharacters
        self.charset = charset
    }
}

public enum LocalBookImportError: Error, Equatable, Sendable {
    case invalidTextEncoding
    case invalidChapterPattern
    case invalidEpubArchive
    case missingEpubContainer
    case missingEpubPackage
}

public struct LocalFolderFile: Codable, Equatable, Sendable {
    public var path: String
    public var data: Data

    public init(path: String, data: Data) {
        self.path = path
        self.data = data
    }
}

public struct LocalFolderResource: Codable, Equatable, Sendable {
    public var path: String
    public var contentType: String?
    public var byteCount: Int
    public var data: Data

    public init(path: String, contentType: String? = nil, byteCount: Int, data: Data) {
        self.path = path
        self.contentType = contentType
        self.byteCount = byteCount
        self.data = data
    }
}

public struct LocalFolderImportFailure: Codable, Equatable, Sendable {
    public var path: String
    public var reason: String

    public init(path: String, reason: String) {
        self.path = path
        self.reason = reason
    }
}

public struct LocalFolderImportOptions: Codable, Equatable, Sendable {
    public var author: String?
    public var txtChapterPattern: String

    public init(
        author: String? = nil,
        txtChapterPattern: String = TXTImportOptions().chapterPattern
    ) {
        self.author = author
        self.txtChapterPattern = txtChapterPattern
    }
}

public struct LocalFolderImportResult: Codable, Equatable, Sendable {
    public var books: [LocalBookDocument]
    public var resources: [LocalFolderResource]
    public var skippedPaths: [String]
    public var failures: [LocalFolderImportFailure]

    public init(
        books: [LocalBookDocument] = [],
        resources: [LocalFolderResource] = [],
        skippedPaths: [String] = [],
        failures: [LocalFolderImportFailure] = []
    ) {
        self.books = books
        self.resources = resources
        self.skippedPaths = skippedPaths
        self.failures = failures
    }
}

public struct TXTBookImporter: Sendable {
    public init() {}

    public func importBook(data: Data, options: TXTImportOptions = TXTImportOptions()) throws -> LocalBookDocument {
        guard let decoded = Self.decodeText(data, forcedCharset: options.charset) else {
            throw LocalBookImportError.invalidTextEncoding
        }
        var book = try importBook(text: decoded.text, options: options)
        book.originalData = data
        book.charset = decoded.charset
        return book
    }

    public func importBook(text: String, options: TXTImportOptions = TXTImportOptions()) throws -> LocalBookDocument {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let chapters = splitLongChapters(
            try splitChapters(text: normalized, pattern: options.chapterPattern),
            maxChapterCharacters: options.maxChapterCharacters
        )
        return LocalBookDocument(
            title: options.title,
            author: options.author,
            format: .txt,
            chapters: chapters
        )
    }

    private func splitChapters(text: String, pattern: String) throws -> [LocalBookChapter] {
        let regex: NSRegularExpression
        do {
            regex = try NSRegularExpression(pattern: pattern)
        } catch {
            throw LocalBookImportError.invalidChapterPattern
        }

        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = regex.matches(in: text, range: nsRange)
        guard !matches.isEmpty else {
            return [
                LocalBookChapter(
                    title: "正文",
                    content: SourceChapterContent(text: text.trimmingCharacters(in: .whitespacesAndNewlines)),
                    order: 0
                )
            ]
        }

        var chapters = [LocalBookChapter]()
        let prefaceStart = text.startIndex
        if let firstRange = Range(matches[0].range, in: text), prefaceStart < firstRange.lowerBound {
            let preface = String(text[prefaceStart..<firstRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !preface.isEmpty {
                chapters.append(LocalBookChapter(title: "序章", content: SourceChapterContent(text: preface), order: chapters.count))
            }
        }

        for (index, match) in matches.enumerated() {
            guard let titleRange = Range(match.range(at: 1), in: text) else {
                continue
            }
            let contentStart = Range(match.range, in: text)?.upperBound ?? titleRange.upperBound
            let nextStart = index + 1 < matches.count
                ? Range(matches[index + 1].range, in: text)?.lowerBound ?? text.endIndex
                : text.endIndex
            let title = String(text[titleRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            let body = String(text[contentStart..<nextStart]).trimmingCharacters(in: .whitespacesAndNewlines)
            chapters.append(LocalBookChapter(
                title: title.isEmpty ? "Chapter \(chapters.count + 1)" : title,
                content: SourceChapterContent(text: body),
                order: chapters.count
            ))
        }
        return chapters
    }

    private func splitLongChapters(
        _ chapters: [LocalBookChapter],
        maxChapterCharacters: Int?
    ) -> [LocalBookChapter] {
        guard let maxChapterCharacters, maxChapterCharacters > 0 else {
            return chapters
        }

        var result = [LocalBookChapter]()
        for chapter in chapters {
            let chunks = textChunks(chapter.content.text, maxCharacters: maxChapterCharacters)
            guard chunks.count > 1 else {
                result.append(LocalBookChapter(
                    title: chapter.title,
                    content: chapter.content,
                    order: result.count,
                    href: chapter.href
                ))
                continue
            }

            for (index, chunk) in chunks.enumerated() {
                result.append(LocalBookChapter(
                    title: "\(chapter.title) (\(index + 1)/\(chunks.count))",
                    content: SourceChapterContent(text: chunk),
                    order: result.count,
                    href: chapter.href
                ))
            }
        }
        return result
    }

    private func textChunks(_ text: String, maxCharacters: Int) -> [String] {
        guard text.count > maxCharacters else {
            return [text]
        }

        var chunks = [String]()
        var start = text.startIndex
        while start < text.endIndex {
            let end = text.index(start, offsetBy: maxCharacters, limitedBy: text.endIndex) ?? text.endIndex
            chunks.append(String(text[start..<end]))
            start = end
        }
        return chunks
    }

    private static func decodeText(_ data: Data, forcedCharset: String?) -> (text: String, charset: String)? {
        if let charset = forcedCharset?.trimmingCharacters(in: .whitespacesAndNewlines),
           !charset.isEmpty,
           let text = SourceCharset.string(from: data, charset: charset)?.strippingUnicodeBOM() {
            return (text, charset)
        }

        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            return String(data: data.dropFirst(3), encoding: .utf8)
                .map { ($0.strippingUnicodeBOM(), "utf-8") }
        }

        if let utf8 = String(data: data, encoding: .utf8) {
            return (utf8.strippingUnicodeBOM(), "utf-8")
        }

        var converted: NSString?
        var usedLossyConversion = ObjCBool(false)
        let detectedEncoding = NSString.stringEncoding(
            for: data,
            encodingOptions: [
                .suggestedEncodingsKey: supportedTextEncodings.map { NSNumber(value: $0.encoding.rawValue) },
                .useOnlySuggestedEncodingsKey: true,
                .allowLossyKey: false,
                .likelyLanguageKey: "zh"
            ],
            convertedString: &converted,
            usedLossyConversion: &usedLossyConversion
        )

        if detectedEncoding != 0,
           !usedLossyConversion.boolValue,
           let converted {
            return (
                (converted as String).strippingUnicodeBOM(),
                charsetLabel(for: String.Encoding(rawValue: detectedEncoding))
            )
        }

        return supportedTextEncodings
            .compactMap { supported -> (String, Int, String)? in
                guard let decoded = String(data: data, encoding: supported.encoding)?.strippingUnicodeBOM() else {
                    return nil
                }
                return (decoded, decoded.textDecodingScore, supported.label)
            }
            .max { lhs, rhs in lhs.1 < rhs.1 }
            .map { ($0.0, $0.2) }
    }

    private struct SupportedTextEncoding {
        var label: String
        var encoding: String.Encoding
    }

    private static var supportedTextEncodings: [SupportedTextEncoding] {
        [
            SupportedTextEncoding(label: "utf-8", encoding: .utf8),
            SupportedTextEncoding(label: "gb18030", encoding: cfEncoding(.GB_18030_2000)),
            SupportedTextEncoding(label: "big5", encoding: cfEncoding(.big5)),
            SupportedTextEncoding(label: "big5-hkscs", encoding: cfEncoding(.big5_HKSCS_1999)),
            SupportedTextEncoding(label: "gbk", encoding: cfEncoding(.dosChineseTrad))
        ]
    }

    private static func charsetLabel(for encoding: String.Encoding) -> String {
        supportedTextEncodings.first { $0.encoding == encoding }?.label ?? "utf-8"
    }

    private static func cfEncoding(_ encoding: CFStringEncodings) -> String.Encoding {
        String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(encoding.rawValue))
        )
    }
}

public struct LocalFolderBookImporter: Sendable {
    public init() {}

    public func importFolder(
        files: [LocalFolderFile],
        options: LocalFolderImportOptions = LocalFolderImportOptions()
    ) -> LocalFolderImportResult {
        let orderedFiles = files
            .map { file in
                LocalFolderFile(path: Self.normalizedPath(file.path), data: file.data)
            }
            .filter { !$0.path.isEmpty && !Self.hasHiddenComponent($0.path) }
            .sorted { lhs, rhs in lhs.path.localizedStandardCompare(rhs.path) == .orderedAscending }

        var books = [LocalBookDocument]()
        var resources = [LocalFolderResource]()
        var skippedPaths = [String]()
        var failures = [LocalFolderImportFailure]()

        for file in orderedFiles {
            switch Self.fileRole(for: file.path) {
            case .txt:
                do {
                    books.append(try TXTBookImporter().importBook(
                        data: file.data,
                        options: TXTImportOptions(
                            title: Self.title(from: file.path),
                            author: options.author,
                            chapterPattern: options.txtChapterPattern
                        )
                    ))
                } catch {
                    failures.append(LocalFolderImportFailure(path: file.path, reason: "\(error)"))
                }
            case .epub:
                do {
                    books.append(try EPUBBookImporter().importBook(data: file.data))
                } catch {
                    failures.append(LocalFolderImportFailure(path: file.path, reason: "\(error)"))
                }
            case .resource(let contentType):
                resources.append(LocalFolderResource(
                    path: file.path,
                    contentType: contentType,
                    byteCount: file.data.count,
                    data: file.data
                ))
            case .skip:
                skippedPaths.append(file.path)
            }
        }

        return LocalFolderImportResult(
            books: books,
            resources: resources,
            skippedPaths: skippedPaths,
            failures: failures
        )
    }

    private enum FileRole: Equatable {
        case txt
        case epub
        case resource(String?)
        case skip
    }

    private static func fileRole(for path: String) -> FileRole {
        switch (path as NSString).pathExtension.lowercased() {
        case "txt":
            return .txt
        case "epub":
            return .epub
        case "jpg", "jpeg":
            return .resource("image/jpeg")
        case "png":
            return .resource("image/png")
        case "gif":
            return .resource("image/gif")
        case "webp":
            return .resource("image/webp")
        case "svg":
            return .resource("image/svg+xml")
        case "css":
            return .resource("text/css")
        case "ttf":
            return .resource("font/ttf")
        case "otf":
            return .resource("font/otf")
        case "woff":
            return .resource("font/woff")
        case "woff2":
            return .resource("font/woff2")
        default:
            return .skip
        }
    }

    private static func title(from path: String) -> String {
        let name = (path as NSString).lastPathComponent
        let stem = (name as NSString).deletingPathExtension
        return stem.isEmpty ? "Local TXT Book" : stem
    }

    private static func normalizedPath(_ path: String) -> String {
        var components = path
            .replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)
        while components.first == "." {
            components.removeFirst()
        }
        return components.joined(separator: "/")
    }

    private static func hasHiddenComponent(_ path: String) -> Bool {
        path.split(separator: "/").contains { component in
            component.hasPrefix(".")
        }
    }
}

public struct EPUBBookImporter: Sendable {
    public init() {}

    public func importBook(data: Data) throws -> LocalBookDocument {
        let archive = try Archive(data: data, accessMode: .read)
        guard let containerXML = try string(path: "META-INF/container.xml", in: archive) else {
            throw LocalBookImportError.missingEpubContainer
        }
        guard let packagePath = firstCapture(#"full-path\s*=\s*"([^"]+)""#, in: containerXML),
              let packageXML = try string(path: packagePath, in: archive) else {
            throw LocalBookImportError.missingEpubPackage
        }

        let title = firstTag("dc:title", in: packageXML)
            ?? firstTag("title", in: packageXML)
            ?? "Local EPUB Book"
        let author = firstTag("dc:creator", in: packageXML) ?? firstTag("creator", in: packageXML)
        let manifest = manifestItems(in: packageXML)
        let spineIDs = spineItemrefs(in: packageXML)
        let basePath = (packagePath as NSString).deletingLastPathComponent
        let navigationLinks = navigationLinks(in: archive, manifest: manifest, basePath: basePath)
        let navigationTitles = navigationTitles(from: navigationLinks)
        let coverResource = coverResource(in: archive, packageXML: packageXML, manifest: manifest, basePath: basePath)
        let resources = localResources(in: archive, manifest: manifest, basePath: basePath, coverPath: coverResource?.path)
        let remoteResources = remoteResources(in: archive, manifest: manifest, spineIDs: spineIDs, basePath: basePath)
        let protectionInfo = protectionInfo(in: archive)

        let chapters = try spineIDs.enumerated().compactMap { index, idref -> LocalBookChapter? in
            guard let item = manifest[idref] else {
                return nil
            }
            let path = joinedPath(basePath: basePath, href: item.href)
            guard let html = try string(path: path, in: archive) else {
                return nil
            }
            let chapterTitle = navigationTitles[path]
                ?? firstTag("title", in: html)
                ?? item.title
                ?? "Chapter \(index + 1)"
            let extraction = htmlTextExtraction(html)
            return LocalBookChapter(
                title: chapterTitle,
                content: SourceChapterContent(text: extraction.text),
                order: index,
                href: path,
                anchors: extraction.anchors.isEmpty ? nil : extraction.anchors
            )
        }

        return LocalBookDocument(
            title: title,
            author: author,
            format: .epub,
            chapters: chapters,
            cover: coverResource,
            resources: resources.isEmpty ? nil : resources,
            navigationLinks: navigationLinks.isEmpty ? nil : navigationLinks,
            remoteResources: remoteResources.isEmpty ? nil : remoteResources,
            protectionInfo: protectionInfo
        )
    }

    private struct ManifestItem {
        var href: String
        var title: String?
        var mediaType: String?
        var properties: [String]
        var id: String
    }

    private struct HTMLTextExtraction {
        var text: String
        var anchors: [LocalBookAnchor]
    }

    private func string(path: String, in archive: Archive) throws -> String? {
        guard let data = try data(path: path, in: archive) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private func data(path: String, in archive: Archive) throws -> Data? {
        guard let entry = archive[path] else {
            return nil
        }
        var data = Data()
        _ = try archive.extract(entry, skipCRC32: true) { chunk in
            data.append(chunk)
        }
        return data
    }

    private func manifestItems(in packageXML: String) -> [String: ManifestItem] {
        let pattern = #"<item\b([^>]*)>"#
        let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        let matches = regex?.matches(in: packageXML, range: NSRange(packageXML.startIndex..<packageXML.endIndex, in: packageXML)) ?? []
        return matches.reduce(into: [String: ManifestItem]()) { result, match in
            guard
                let range = Range(match.range(at: 1), in: packageXML)
            else {
                return
            }
            let attributes = String(packageXML[range])
            guard
                let id = attribute("id", in: attributes),
                let href = attribute("href", in: attributes)
            else {
                return
            }
            result[id] = ManifestItem(
                href: href,
                title: attribute("title", in: attributes),
                mediaType: attribute("media-type", in: attributes),
                properties: attribute("properties", in: attributes)?
                    .split(separator: " ")
                    .map(String.init) ?? [],
                id: id
            )
        }
    }

    private func spineItemrefs(in packageXML: String) -> [String] {
        let pattern = #"<itemref\b([^>]*)>"#
        let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        let matches = regex?.matches(in: packageXML, range: NSRange(packageXML.startIndex..<packageXML.endIndex, in: packageXML)) ?? []
        return matches.compactMap { match in
            guard let range = Range(match.range(at: 1), in: packageXML) else {
                return nil
            }
            return attribute("idref", in: String(packageXML[range]))
        }
    }

    private func attribute(_ name: String, in attributes: String) -> String? {
        firstCapture(#"\b\#(name)\s*=\s*"([^"]+)""#, in: attributes)
            ?? firstCapture(#"\b\#(name)\s*=\s*'([^']+)'"#, in: attributes)
    }

    private func navigationLinks(in archive: Archive, manifest: [String: ManifestItem], basePath: String) -> [LocalBookNavigationLink] {
        guard let nav = manifest.values.first(where: { $0.properties.contains("nav") }) else {
            return []
        }
        let path = joinedPath(basePath: basePath, href: nav.href)
        guard let html = try? string(path: path, in: archive) else {
            return []
        }
        let navPattern = #"<nav\b([^>]*)>([\s\S]*?)</nav>"#
        guard let navRegex = try? NSRegularExpression(pattern: navPattern, options: [.caseInsensitive]) else {
            return []
        }
        let navMatches = navRegex.matches(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html))
        var links = [LocalBookNavigationLink]()
        for navMatch in navMatches {
            guard
                let attributesRange = Range(navMatch.range(at: 1), in: html),
                let bodyRange = Range(navMatch.range(at: 2), in: html)
            else {
                continue
            }
            let navigationType = normalizedNavigationType(in: String(html[attributesRange]))
            links.append(contentsOf: navigationLinks(
                in: String(html[bodyRange]),
                navigationType: navigationType,
                basePath: basePath,
                startOrder: links.count
            ))
        }
        return links
    }

    private func navigationLinks(
        in html: String,
        navigationType: String,
        basePath: String,
        startOrder: Int
    ) -> [LocalBookNavigationLink] {
        let pattern = #"<a\b([^>]*)>([\s\S]*?)</a>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        let matches = regex.matches(in: html, range: range)
        var lastLinkByLevel = [Int: LocalBookNavigationLink]()
        return matches.enumerated().compactMap { index, match in
            guard
                let attributesRange = Range(match.range(at: 1), in: html),
                let titleRange = Range(match.range(at: 2), in: html),
                let anchorRange = Range(match.range, in: html),
                let href = attribute("href", in: String(html[attributesRange]))
            else {
                return nil
            }
            let title = String(html[titleRange])
                .strippingHTML()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else {
                return nil
            }
            let level = listDepth(before: anchorRange.lowerBound, in: html)
            let parent = level > 0 ? lastLinkByLevel[level - 1] : nil
            lastLinkByLevel = lastLinkByLevel.filter { $0.key < level }
            let link = LocalBookNavigationLink(
                navigationType: navigationType,
                title: title,
                href: joinedPath(basePath: basePath, href: href),
                order: startOrder + index,
                level: level,
                parentTitle: parent?.title,
                parentHref: parent?.href
            )
            lastLinkByLevel[level] = link
            return link
        }
    }

    private func navigationTitles(from links: [LocalBookNavigationLink]) -> [String: String] {
        links.filter { $0.navigationType == "toc" }
            .reduce(into: [String: String]()) { result, link in
                let path = stripFragment(link.href)
                if link.href.contains("#") {
                    result[path] = result[path] ?? link.title
                } else {
                    result[path] = link.title
                }
            }
    }

    private func listDepth(before index: String.Index, in html: String) -> Int {
        guard index > html.startIndex else {
            return 0
        }
        let prefix = String(html[..<index])
        let pattern = #"</?(?:ol|ul)\b[^>]*>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return 0
        }
        let range = NSRange(prefix.startIndex..<prefix.endIndex, in: prefix)
        let depth = regex.matches(in: prefix, range: range).reduce(0) { currentDepth, match in
            guard let matchRange = Range(match.range, in: prefix) else {
                return currentDepth
            }
            return prefix[matchRange].hasPrefix("</") ? currentDepth - 1 : currentDepth + 1
        }
        return max(0, depth - 1)
    }

    private func normalizedNavigationType(in attributes: String) -> String {
        let raw = attribute("epub:type", in: attributes)
            ?? attribute("type", in: attributes)
            ?? attribute("role", in: attributes)
            ?? "toc"
        let values = raw
            .lowercased()
            .split { $0 == " " || $0 == "\t" || $0 == "\n" }
            .map(String.init)
        if values.contains("toc") {
            return "toc"
        }
        return values.first ?? "toc"
    }

    private func coverResource(
        in archive: Archive,
        packageXML: String,
        manifest: [String: ManifestItem],
        basePath: String
    ) -> LocalBookResource? {
        let coverID = coverItemID(in: packageXML, manifest: manifest)
        guard let item = coverID.flatMap({ manifest[$0] }) else {
            return nil
        }
        let path = joinedPath(basePath: basePath, href: item.href)
        guard let data = try? data(path: path, in: archive) else {
            return nil
        }
        return LocalBookResource(
            path: path,
            contentType: item.mediaType ?? contentType(for: path),
            role: .cover,
            data: data
        )
    }

    private func coverItemID(in packageXML: String, manifest: [String: ManifestItem]) -> String? {
        if let propertiesCover = manifest.first(where: { $0.value.properties.contains("cover-image") })?.key {
            return propertiesCover
        }
        let pattern = #"<meta\b([^>]*)>"#
        let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        let matches = regex?.matches(in: packageXML, range: NSRange(packageXML.startIndex..<packageXML.endIndex, in: packageXML)) ?? []
        for match in matches {
            guard let range = Range(match.range(at: 1), in: packageXML) else {
                continue
            }
            let attributes = String(packageXML[range])
            if attribute("name", in: attributes)?.lowercased() == "cover",
               let content = attribute("content", in: attributes) {
                return content
            }
        }
        return nil
    }

    private func localResources(
        in archive: Archive,
        manifest: [String: ManifestItem],
        basePath: String,
        coverPath: String?
    ) -> [LocalBookResource] {
        manifest.values.compactMap { item in
            let path = joinedPath(basePath: basePath, href: item.href)
            let role = resourceRole(for: item, path: path, coverPath: coverPath)
            guard role != nil, let data = try? data(path: path, in: archive) else {
                return nil
            }
            return LocalBookResource(
                path: path,
                contentType: item.mediaType ?? contentType(for: path),
                role: role ?? .other,
                data: data
            )
        }.sorted { lhs, rhs in
            lhs.path.localizedStandardCompare(rhs.path) == .orderedAscending
        }
    }

    private func remoteResources(
        in archive: Archive,
        manifest: [String: ManifestItem],
        spineIDs: [String],
        basePath: String
    ) -> [LocalBookRemoteResource] {
        var seen = Set<String>()
        var resources = [LocalBookRemoteResource]()

        func append(url: String, contentType: String?, role: LocalBookResourceRole, referencedBy: String?) {
            guard isRemoteURL(url), !seen.contains(url) else {
                return
            }
            seen.insert(url)
            resources.append(LocalBookRemoteResource(
                url: url,
                contentType: contentType,
                role: role,
                referencedBy: referencedBy,
                order: resources.count
            ))
        }

        for item in manifest.values.sorted(by: { $0.href.localizedStandardCompare($1.href) == .orderedAscending }) {
            guard isRemoteURL(item.href) else {
                continue
            }
            let contentType = item.mediaType ?? contentType(for: item.href)
            append(
                url: item.href,
                contentType: contentType,
                role: resourceRole(for: item, path: item.href, coverPath: nil) ?? remoteResourceRole(url: item.href, contentType: contentType),
                referencedBy: "manifest:\(item.id)"
            )
        }

        for idref in spineIDs {
            guard let item = manifest[idref], !isRemoteURL(item.href) else {
                continue
            }
            let path = joinedPath(basePath: basePath, href: item.href)
            guard let html = try? string(path: path, in: archive) else {
                continue
            }
            for url in remoteAttributeURLs(in: html) {
                let contentType = contentType(for: url)
                append(
                    url: url,
                    contentType: contentType,
                    role: remoteResourceRole(url: url, contentType: contentType),
                    referencedBy: path
                )
            }
        }

        return resources
    }

    private func protectionInfo(in archive: Archive) -> LocalBookProtectionInfo? {
        guard let xml = try? string(path: "META-INF/encryption.xml", in: archive) else {
            return nil
        }
        return LocalBookProtectionInfo(encryptedResources: encryptedResources(in: xml))
    }

    private func encryptedResources(in xml: String) -> [LocalBookEncryptedResource] {
        let blockPattern = #"<(?:[A-Za-z_][\w.-]*:)?EncryptedData\b[\s\S]*?</(?:[A-Za-z_][\w.-]*:)?EncryptedData>"#
        let blockRegex = try? NSRegularExpression(pattern: blockPattern, options: [.caseInsensitive])
        let range = NSRange(xml.startIndex..<xml.endIndex, in: xml)
        let blocks = blockRegex?.matches(in: xml, range: range).compactMap { match -> String? in
            Range(match.range, in: xml).map { String(xml[$0]) }
        } ?? []
        let searchBlocks = blocks.isEmpty ? [xml] : blocks
        var resources = [LocalBookEncryptedResource]()
        var seen = Set<String>()

        for block in searchBlocks {
            let algorithm = encryptionAlgorithm(in: block)
            for path in cipherReferencePaths(in: block) {
                guard !seen.contains(path) else {
                    continue
                }
                seen.insert(path)
                resources.append(LocalBookEncryptedResource(
                    path: path,
                    algorithm: algorithm,
                    order: resources.count
                ))
            }
        }

        return resources
    }

    private func encryptionAlgorithm(in xml: String) -> String? {
        let pattern = #"<(?:[A-Za-z_][\w.-]*:)?EncryptionMethod\b([^>]*)>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(xml.startIndex..<xml.endIndex, in: xml)
        guard
            let match = regex.firstMatch(in: xml, range: range),
            let attributesRange = Range(match.range(at: 1), in: xml)
        else {
            return nil
        }
        return attribute("Algorithm", in: String(xml[attributesRange]))
    }

    private func cipherReferencePaths(in xml: String) -> [String] {
        let pattern = #"<(?:[A-Za-z_][\w.-]*:)?CipherReference\b([^>]*)>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        let range = NSRange(xml.startIndex..<xml.endIndex, in: xml)
        let matches = regex.matches(in: xml, range: range)
        return matches.compactMap { match in
            guard let attributesRange = Range(match.range(at: 1), in: xml) else {
                return nil
            }
            return attribute("URI", in: String(xml[attributesRange]))
        }
    }

    private func remoteAttributeURLs(in html: String) -> [String] {
        let pattern = #"\b(?:src|href)\s*=\s*["']([^"']+)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        let matches = regex.matches(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html))
        return matches.compactMap { match in
            guard let range = Range(match.range(at: 1), in: html) else {
                return nil
            }
            let url = String(html[range])
            return isRemoteURL(url) ? url : nil
        }
    }

    private func resourceRole(for item: ManifestItem, path: String, coverPath: String?) -> LocalBookResourceRole? {
        if path == coverPath {
            return .cover
        }
        if item.properties.contains("nav") || item.mediaType == "application/x-dtbncx+xml" {
            return .navigation
        }
        let mediaType = item.mediaType?.lowercased() ?? ""
        if mediaType.contains("css") {
            return .stylesheet
        }
        if mediaType.hasPrefix("image/") {
            return .image
        }
        if mediaType.hasPrefix("font/") || ["ttf", "otf", "woff", "woff2"].contains((path as NSString).pathExtension.lowercased()) {
            return .font
        }
        return nil
    }

    private func remoteResourceRole(url: String, contentType: String?) -> LocalBookResourceRole {
        let type = contentType?.lowercased() ?? ""
        if type.contains("css") || url.lowercased().hasSuffix(".css") {
            return .stylesheet
        }
        if type.hasPrefix("image/") {
            return .image
        }
        if type.hasPrefix("font/") || ["ttf", "otf", "woff", "woff2"].contains((url as NSString).pathExtension.lowercased()) {
            return .font
        }
        return .other
    }

    private func isRemoteURL(_ value: String) -> Bool {
        let lowercased = value.lowercased()
        return lowercased.hasPrefix("https://") || lowercased.hasPrefix("http://")
    }

    private func contentType(for path: String) -> String? {
        switch (path as NSString).pathExtension.lowercased() {
        case "jpg", "jpeg":
            return "image/jpeg"
        case "png":
            return "image/png"
        case "gif":
            return "image/gif"
        case "svg":
            return "image/svg+xml"
        case "css":
            return "text/css"
        case "ttf":
            return "font/ttf"
        case "otf":
            return "font/otf"
        case "woff":
            return "font/woff"
        case "woff2":
            return "font/woff2"
        default:
            return nil
        }
    }

    private func firstTag(_ tag: String, in xml: String) -> String? {
        firstCapture(#"<\#(tag)\b[^>]*>([\s\S]*?)</\#(tag)>"#, in: xml)?
            .strippingHTML()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func firstCapture(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard
            let match = regex.firstMatch(in: text, range: range),
            match.numberOfRanges > 1,
            let captureRange = Range(match.range(at: match.numberOfRanges - 1), in: text)
        else {
            return nil
        }
        return String(text[captureRange])
    }

    private func joinedPath(basePath: String, href: String) -> String {
        let normalizedBase = basePath == "/" || basePath == "." ? "" : basePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return normalizedBase.isEmpty ? href : "\(normalizedBase)/\(href)"
    }

    private func stripFragment(_ path: String) -> String {
        path.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? path
    }

    private func htmlTextExtraction(_ html: String) -> HTMLTextExtraction {
        let body = htmlBody(html)
        let text = normalizedHTMLText(body)
        return HTMLTextExtraction(
            text: text,
            anchors: anchors(in: body, normalizedText: text)
        )
    }

    private func htmlToText(_ html: String) -> String {
        normalizedHTMLText(htmlBody(html))
    }

    private func htmlBody(_ html: String) -> String {
        firstCapture(#"<body\b[^>]*>([\s\S]*?)</body>"#, in: html) ?? html
    }

    private func normalizedHTMLText(_ html: String) -> String {
        html.strippingHTML()
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    private func anchors(in html: String, normalizedText: String) -> [LocalBookAnchor] {
        let pattern = #"<[A-Za-z][^>]*\b(?:id|name)\s*=\s*["'][^"']+["'][^>]*>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        var anchors = [LocalBookAnchor]()
        var seen = Set<String>()
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        for match in regex.matches(in: html, range: range) {
            guard
                let tagRange = Range(match.range, in: html)
            else {
                continue
            }
            let tag = String(html[tagRange])
            let prefix = String(html[..<tagRange.lowerBound])
            let offset = anchorOffset(prefixHTML: prefix, normalizedText: normalizedText)
            for (attributeName, identifier) in anchorIdentifiers(in: tag) where !seen.contains(identifier) {
                seen.insert(identifier)
                anchors.append(LocalBookAnchor(
                    identifier: identifier,
                    characterOffset: offset,
                    sourceAttribute: attributeName,
                    order: anchors.count
                ))
            }
        }
        return anchors
    }

    private func anchorIdentifiers(in tag: String) -> [(String, String)] {
        [("id", attribute("id", in: tag)), ("name", attribute("name", in: tag))]
            .compactMap { name, value in
                guard let value, !value.isEmpty else {
                    return nil
                }
                return (name, value)
            }
    }

    private func anchorOffset(prefixHTML: String, normalizedText: String) -> Int {
        let prefixText = normalizedHTMLText(prefixHTML)
        guard !prefixText.isEmpty else {
            return 0
        }
        if normalizedText.hasPrefix("\(prefixText)\n") {
            return prefixText.count + 1
        }
        return min(prefixText.count, normalizedText.count)
    }
}

private extension String {
    func strippingUnicodeBOM() -> String {
        first == "\u{feff}" ? String(dropFirst()) : self
    }

    var textDecodingScore: Int {
        unicodeScalars.reduce(0) { score, scalar in
            switch scalar.value {
            case 0x09, 0x0A, 0x0D:
                return score + 1
            case 0x20...0x7E:
                return score + 1
            case 0x3000...0x303F, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF:
                return score + 3
            case 0xFF01...0xFF60:
                return score + 1
            case 0x00...0x1F, 0x7F...0x9F, 0xE000...0xF8FF:
                return score - 20
            default:
                return score - 1
            }
        }
    }

    func strippingHTML() -> String {
        replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)</p\s*>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}
