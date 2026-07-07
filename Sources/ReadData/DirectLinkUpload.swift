import Foundation
import ReadCompatibility
import ReadSourceEngine

public enum DirectLinkUploadError: Error, Equatable, Sendable {
    case missingUploadURL
}

public struct DirectLinkUploadMultipartPart: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Equatable, Sendable {
        case text
        case file
    }

    public var name: String
    public var kind: Kind
    public var value: String?
    public var fileName: String?
    public var contentType: String?
    public var payloadByteCount: Int?

    public init(
        name: String,
        kind: Kind,
        value: String? = nil,
        fileName: String? = nil,
        contentType: String? = nil,
        payloadByteCount: Int? = nil
    ) {
        self.name = name
        self.kind = kind
        self.value = value
        self.fileName = fileName
        self.contentType = contentType
        self.payloadByteCount = payloadByteCount
    }

    public static func text(name: String, value: String) -> DirectLinkUploadMultipartPart {
        DirectLinkUploadMultipartPart(name: name, kind: .text, value: value)
    }

    public static func file(
        name: String,
        fileName: String,
        contentType: String,
        payloadByteCount: Int
    ) -> DirectLinkUploadMultipartPart {
        DirectLinkUploadMultipartPart(
            name: name,
            kind: .file,
            fileName: fileName,
            contentType: contentType,
            payloadByteCount: payloadByteCount
        )
    }
}

public struct DirectLinkUploadPlan: Codable, Equatable, Sendable {
    public var request: SourceRequest
    public var originalFileName: String
    public var originalContentType: String
    public var effectiveFileName: String
    public var effectiveContentType: String
    public var originalPayloadByteCount: Int
    public var isCompressed: Bool
    public var multipartContentType: String?
    public var multipartParts: [DirectLinkUploadMultipartPart]

    public init(
        request: SourceRequest,
        originalFileName: String,
        originalContentType: String,
        effectiveFileName: String,
        effectiveContentType: String,
        originalPayloadByteCount: Int,
        isCompressed: Bool,
        multipartContentType: String?,
        multipartParts: [DirectLinkUploadMultipartPart]
    ) {
        self.request = request
        self.originalFileName = originalFileName
        self.originalContentType = originalContentType
        self.effectiveFileName = effectiveFileName
        self.effectiveContentType = effectiveContentType
        self.originalPayloadByteCount = originalPayloadByteCount
        self.isCompressed = isCompressed
        self.multipartContentType = multipartContentType
        self.multipartParts = multipartParts
    }

    public var fileParts: [DirectLinkUploadMultipartPart] {
        multipartParts.filter { $0.kind == .file }
    }

    public var textParts: [DirectLinkUploadMultipartPart] {
        multipartParts.filter { $0.kind == .text }
    }
}

public struct DirectLinkUploadResult: Codable, Equatable, Sendable {
    public var ruleID: String
    public var summary: String?
    public var fileName: String
    public var compress: Bool
    public var downloadURLs: [String]

    public init(
        ruleID: String,
        summary: String?,
        fileName: String,
        compress: Bool,
        downloadURLs: [String]
    ) {
        self.ruleID = ruleID
        self.summary = summary
        self.fileName = fileName
        self.compress = compress
        self.downloadURLs = downloadURLs
    }

    public var firstDownloadURL: String? {
        downloadURLs.first
    }
}

public struct DirectLinkUploadRequestBuilder: Sendable {
    private let sourceRequestBuilder = SourceRequestBuilder()

    public init() {}

    public func request(
        rule: DirectLinkUploadRuleEnvelope,
        fileName: String,
        mimeType: String = "application/octet-stream",
        payloadByteCount: Int,
        fileContent: String = "",
        page: Int = 1
    ) throws -> SourceRequest {
        guard let uploadURL = rule.uploadURL else {
            throw DirectLinkUploadError.missingUploadURL
        }
        return sourceRequestBuilder.templateRequest(
            rawURLTemplate: uploadURL,
            method: rule.requestMethod,
            body: rule.requestBody,
            header: rule.headerValue,
            charset: rule.charset,
            variables: variables(
                rule: rule,
                fileName: fileName,
                mimeType: mimeType,
                payloadByteCount: payloadByteCount,
                fileContent: fileContent
            ),
            page: page
        )
    }

    public func uploadPlan(
        rule: DirectLinkUploadRuleEnvelope,
        fileName: String,
        mimeType: String = "application/octet-stream",
        payloadByteCount: Int,
        fileContent: String = "",
        page: Int = 1
    ) throws -> DirectLinkUploadPlan {
        guard let uploadURL = rule.uploadURL else {
            throw DirectLinkUploadError.missingUploadURL
        }

        let request = try request(
            rule: rule,
            fileName: fileName,
            mimeType: mimeType,
            payloadByteCount: payloadByteCount,
            fileContent: fileContent,
            page: page
        )
        let metadata = effectiveFileMetadata(
            rule: rule,
            fileName: fileName,
            mimeType: mimeType,
            payloadByteCount: payloadByteCount
        )
        let context = RuleContext(
            variables: variables(
                rule: rule,
                fileName: fileName,
                mimeType: mimeType,
                payloadByteCount: payloadByteCount,
                fileContent: fileContent
            ),
            page: page
        )
        let inline = DirectLinkUploadInlineOptions(rawValue: uploadURL)
        let bodyValue = inline.bodyValue ?? firstBodyValue(rule.raw)

        return DirectLinkUploadPlan(
            request: request,
            originalFileName: fileName,
            originalContentType: mimeType,
            effectiveFileName: metadata.fileName,
            effectiveContentType: metadata.contentType,
            originalPayloadByteCount: payloadByteCount,
            isCompressed: metadata.isCompressed,
            multipartContentType: inline.multipartType,
            multipartParts: multipartParts(from: bodyValue, context: context, metadata: metadata)
        )
    }

    private func variables(
        rule: DirectLinkUploadRuleEnvelope,
        fileName: String,
        mimeType: String,
        payloadByteCount: Int,
        fileContent: String
    ) -> [String: String] {
        let size = String(payloadByteCount)
        return [
            "byteCount": size,
            "compress": String(rule.compress),
            "content": fileContent,
            "contentType": mimeType,
            "file": fileName,
            "fileContent": fileContent,
            "fileName": fileName,
            "filename": fileName,
            "fileSize": size,
            "length": size,
            "mime": mimeType,
            "mimeType": mimeType,
            "name": fileName,
            "size": size,
            "summary": rule.summary ?? "",
            "text": fileContent,
            "type": mimeType
        ]
    }

    private func effectiveFileMetadata(
        rule: DirectLinkUploadRuleEnvelope,
        fileName: String,
        mimeType: String,
        payloadByteCount: Int
    ) -> DirectLinkUploadFileMetadata {
        let shouldCompress = rule.compress && mimeType != "application/zip"
        return DirectLinkUploadFileMetadata(
            fileName: shouldCompress ? "\(fileName).zip" : fileName,
            contentType: shouldCompress ? "application/zip" : mimeType,
            payloadByteCount: payloadByteCount,
            isCompressed: shouldCompress
        )
    }

    private func firstBodyValue(_ raw: [String: JSONValue]) -> JSONValue? {
        for key in ["body", "requestBody", "bodyTemplate", "uploadBody"] {
            if let value = raw[key] {
                return value
            }
        }
        return nil
    }

    private func multipartParts(
        from bodyValue: JSONValue?,
        context: RuleContext,
        metadata: DirectLinkUploadFileMetadata
    ) -> [DirectLinkUploadMultipartPart] {
        guard let bodyObject = multipartBodyObject(from: bodyValue, context: context) else {
            return []
        }

        return bodyObject.keys.sorted().compactMap { key in
            guard let value = bodyObject[key] else {
                return nil
            }
            if value.textValue == "fileRequest" {
                return .file(
                    name: key,
                    fileName: metadata.fileName,
                    contentType: metadata.contentType,
                    payloadByteCount: metadata.payloadByteCount
                )
            }
            return .text(name: key, value: multipartTextValue(value, context: context))
        }
    }

    private func multipartBodyObject(
        from bodyValue: JSONValue?,
        context: RuleContext
    ) -> [String: JSONValue]? {
        guard let bodyValue else {
            return nil
        }
        if let object = bodyValue.objectValue {
            return object
        }
        guard let string = bodyValue.stringValue else {
            return nil
        }
        let rendered = RuleTemplate.render(string, context: context)
        return try? RoundTrip.decodeObject(Data(rendered.utf8))
    }

    private func multipartTextValue(_ value: JSONValue, context: RuleContext) -> String {
        if let text = value.textValue {
            return RuleTemplate.render(text, context: context)
        }
        guard let data = try? RoundTrip.encodeValue(value),
              let encoded = String(data: data, encoding: .utf8)
        else {
            return ""
        }
        return RuleTemplate.render(encoded, context: context)
    }
}

private struct DirectLinkUploadFileMetadata: Equatable, Sendable {
    var fileName: String
    var contentType: String
    var payloadByteCount: Int
    var isCompressed: Bool
}

private struct DirectLinkUploadInlineOptions: Sendable {
    var urlTemplate: String
    var options: [String: JSONValue]

    init(rawValue: String) {
        guard let parsed = Self.parse(rawValue) else {
            self.urlTemplate = rawValue
            self.options = [:]
            return
        }
        self.urlTemplate = parsed.urlTemplate
        self.options = parsed.options
    }

    var bodyValue: JSONValue? {
        options["body"]
    }

    var multipartType: String? {
        options["type"]?.stringValue
    }

    private static func parse(_ rawValue: String) -> (urlTemplate: String, options: [String: JSONValue])? {
        for commaIndex in rawValue.indices.reversed() where rawValue[commaIndex] == "," {
            let suffixStart = rawValue.index(after: commaIndex)
            let suffix = rawValue[suffixStart...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard suffix.first == "{" else {
                continue
            }
            guard let options = decodeOptions(String(suffix)) else {
                continue
            }
            let urlTemplate = rawValue[..<commaIndex].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !urlTemplate.isEmpty else {
                continue
            }
            return (urlTemplate, options)
        }
        return nil
    }

    private static func decodeOptions(_ value: String) -> [String: JSONValue]? {
        if let object = try? RoundTrip.decodeObject(Data(value.utf8)) {
            return object
        }
        let normalized = normalizeSingleQuotedObject(value)
        guard normalized != value else {
            return nil
        }
        return try? RoundTrip.decodeObject(Data(normalized.utf8))
    }

    private static func normalizeSingleQuotedObject(_ value: String) -> String {
        var output = ""
        var inSingleQuotedString = false
        var inDoubleQuotedString = false
        var isEscaping = false

        for character in value {
            if isEscaping {
                output.append(character)
                isEscaping = false
                continue
            }

            if character == "\\" {
                output.append(character)
                isEscaping = true
                continue
            }

            if character == "\"" && !inSingleQuotedString {
                inDoubleQuotedString.toggle()
                output.append(character)
                continue
            }

            if character == "'" && !inDoubleQuotedString {
                inSingleQuotedString.toggle()
                output.append("\"")
                continue
            }

            if character == "\"" && inSingleQuotedString {
                output.append("\\\"")
                continue
            }

            output.append(character)
        }

        return output
    }
}

public struct DirectLinkUploadResultRenderer: Sendable {
    private let evaluator = RuleEvaluator()

    public init() {}

    public func result(
        rule: DirectLinkUploadRuleEnvelope,
        fileName: String,
        response: JSONValue
    ) throws -> DirectLinkUploadResult {
        let values: [String]
        if let downloadURLRule = rule.downloadURLRule,
           !downloadURLRule.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            values = try evaluator.strings(
                in: response,
                rule: downloadURLRule,
                context: RuleContext(variables: [
                    "compress": String(rule.compress),
                    "file": fileName,
                    "fileName": fileName,
                    "filename": fileName,
                    "name": fileName,
                    "summary": rule.summary ?? ""
                ])
            )
        } else if let text = response.textValue, !text.isEmpty {
            values = [text]
        } else {
            values = []
        }

        return DirectLinkUploadResult(
            ruleID: rule.id,
            summary: rule.summary,
            fileName: fileName,
            compress: rule.compress,
            downloadURLs: values
        )
    }

    public func result(
        rule: DirectLinkUploadRuleEnvelope,
        fileName: String,
        responseData: Data
    ) throws -> DirectLinkUploadResult {
        let response = (try? RoundTrip.decodeValue(responseData))
            ?? .string(String(data: responseData, encoding: .utf8) ?? "")
        return try result(rule: rule, fileName: fileName, response: response)
    }
}
