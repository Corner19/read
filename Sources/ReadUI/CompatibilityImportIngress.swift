import Foundation
import ReadData
import ReadShareImport

public enum CompatibilityImportIngressOrigin: String, Codable, Equatable, Sendable {
    case file
    case shareExtension
    case urlScheme
    case clipboard
    case remoteURL
    case qrCode
}

public struct CompatibilityImportIngressPayload: Equatable, Sendable {
    public var origin: CompatibilityImportIngressOrigin
    public var data: Data?
    public var text: String?
    public var remoteURL: URL?
    public var sharedImportID: String?
    public var fileName: String?

    public init(
        origin: CompatibilityImportIngressOrigin,
        data: Data? = nil,
        text: String? = nil,
        remoteURL: URL? = nil,
        sharedImportID: String? = nil,
        fileName: String? = nil
    ) {
        self.origin = origin
        self.data = data
        self.text = text
        self.remoteURL = remoteURL
        self.sharedImportID = sharedImportID
        self.fileName = fileName
    }

    public static func shared(data: Data, fileName: String? = nil) -> Self {
        CompatibilityImportIngressPayload(origin: .shareExtension, data: data, fileName: fileName)
    }

    public static func clipboard(_ text: String, fileName: String? = nil) -> Self {
        CompatibilityImportIngressPayload(origin: .clipboard, text: text, fileName: fileName)
    }

    public static func remote(_ url: URL, fileName: String? = nil) -> Self {
        CompatibilityImportIngressPayload(origin: .remoteURL, remoteURL: url, fileName: fileName)
    }

    public static func qrCode(_ text: String, fileName: String? = nil) throws -> Self {
        try CompatibilityImportQRCodeParser().parse(text, fileName: fileName)
    }
}

public struct CompatibilityImportIngressRecord: Equatable, Sendable {
    public var origin: CompatibilityImportIngressOrigin
    public var fileName: String?
    public var byteCount: Int
    public var remoteURL: URL?
    public var sharedImportID: String?

    public init(
        origin: CompatibilityImportIngressOrigin,
        fileName: String?,
        byteCount: Int,
        remoteURL: URL? = nil,
        sharedImportID: String? = nil
    ) {
        self.origin = origin
        self.fileName = fileName
        self.byteCount = byteCount
        self.remoteURL = remoteURL
        self.sharedImportID = sharedImportID
    }
}

public enum CompatibilityImportIngressError: LocalizedError, Equatable, Sendable {
    case unsupportedURLScheme(String?)
    case missingPayload
    case invalidBase64Payload
    case invalidRemoteURL(String)
    case remoteFetcherRequired
    case sharedPayloadLoaderRequired(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedURLScheme(let scheme):
            return "不支持的导入链接类型：\(scheme ?? "无")"
        case .missingPayload:
            return "缺少导入内容。"
        case .invalidBase64Payload:
            return "导入内容不是有效的 Base64 数据。"
        case .invalidRemoteURL(let value):
            return "远程导入 URL 无效：\(value)"
        case .remoteFetcherRequired:
            return "远程导入需要显式提供下载处理器。"
        case .sharedPayloadLoaderRequired(let id):
            return "共享导入需要显式提供载荷加载器：\(id)"
        }
    }
}

public typealias CompatibilityImportRemoteFetcher = @Sendable (URL) throws -> Data
public typealias CompatibilityImportSharedPayloadLoader = @Sendable (String) throws -> ShareImportPayload

public struct CompatibilityImportURLSchemeParser: Sendable {
    public init() {}

    public func parse(_ url: URL) throws -> CompatibilityImportIngressPayload {
        let scheme = (url.scheme ?? "").lowercased()
        if scheme == "legado" {
            return try parseLegadoImportURL(url, origin: .urlScheme)
        }

        guard ["read", "readios", "legado-ios"].contains(scheme) else {
            throw CompatibilityImportIngressError.unsupportedURLScheme(url.scheme)
        }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = queryItems(from: components)
        let fileName = items["filename"] ?? items["name"] ?? fileName(forKind: items["kind"])

        if let sharedImportID = items["sharedimportid"] ?? items["sharedid"] {
            return CompatibilityImportIngressPayload(
                origin: .shareExtension,
                sharedImportID: sharedImportID,
                fileName: fileName
            )
        }

        if let base64 = items["payload"] ?? items["data"] {
            guard let data = Data(base64Encoded: base64) else {
                throw CompatibilityImportIngressError.invalidBase64Payload
            }
            return CompatibilityImportIngressPayload(
                origin: .urlScheme,
                data: data,
                fileName: fileName
            )
        }

        if let text = items["text"] ?? items["json"] {
            return CompatibilityImportIngressPayload(
                origin: .urlScheme,
                text: text,
                fileName: fileName
            )
        }

        if let remoteValue = items["url"] ?? items["remoteurl"] {
            guard let remoteURL = URL(string: remoteValue), remoteURL.isHTTPURL else {
                throw CompatibilityImportIngressError.invalidRemoteURL(remoteValue)
            }
            return CompatibilityImportIngressPayload(
                origin: .urlScheme,
                remoteURL: remoteURL,
                fileName: fileName ?? remoteURL.lastPathComponent.nilIfEmpty
            )
        }

        throw CompatibilityImportIngressError.missingPayload
    }

    fileprivate func parseLegadoImportURL(
        _ url: URL,
        origin: CompatibilityImportIngressOrigin
    ) throws -> CompatibilityImportIngressPayload {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        guard components?.host?.lowercased() == "import" else {
            throw CompatibilityImportIngressError.unsupportedURLScheme(url.scheme)
        }
        let items = queryItems(from: components)
        let kind = components?.path
            .split(separator: "/")
            .last
            .map(String.init)
        let fileName = items["filename"] ?? items["name"] ?? fileName(forKind: kind)

        if let src = items["src"] ?? items["url"] ?? items["remoteurl"] {
            let trimmed = src.trimmingCharacters(in: .whitespacesAndNewlines)
            if looksLikeJSON(trimmed) {
                return CompatibilityImportIngressPayload(
                    origin: origin,
                    text: trimmed,
                    fileName: fileName
                )
            }
            guard let remoteURL = URL(string: trimmed), remoteURL.isHTTPURL else {
                throw CompatibilityImportIngressError.invalidRemoteURL(trimmed)
            }
            return CompatibilityImportIngressPayload(
                origin: origin,
                remoteURL: remoteURL,
                fileName: fileName ?? remoteURL.lastPathComponent.nilIfEmpty
            )
        }

        throw CompatibilityImportIngressError.missingPayload
    }

    fileprivate func fileName(forKind kind: String?) -> String? {
        switch kind?.lowercased() {
        case "booksource", "booksources", "source", "sources":
            return AndroidBackupFileName.bookSource
        case "tts", "httptts", "http_tts":
            return AndroidBackupFileName.httpTTS
        case "replace", "replacerule", "replacerules", "purify":
            return AndroidBackupFileName.replaceRule
        default:
            return nil
        }
    }

    private func queryItems(from components: URLComponents?) -> [String: String] {
        Dictionary(
            uniqueKeysWithValues: (components?.queryItems ?? []).compactMap { item in
                item.value.map { (item.name.lowercased(), $0) }
            }
        )
    }

    private func looksLikeJSON(_ text: String) -> Bool {
        text.hasPrefix("{") || text.hasPrefix("[")
    }
}

public struct CompatibilityImportQRCodeParser: Sendable {
    public init() {}

    public func parse(_ text: String, fileName suggestedFileName: String? = nil) throws -> CompatibilityImportIngressPayload {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw CompatibilityImportIngressError.missingPayload
        }

        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() {
            if ["read", "readios", "legado-ios", "legado"].contains(scheme) {
                var payload = try CompatibilityImportURLSchemeParser().parse(url)
                payload.origin = .qrCode
                return payload
            }
            if url.isHTTPURL {
                return CompatibilityImportIngressPayload(
                    origin: .qrCode,
                    remoteURL: url,
                    fileName: suggestedFileName ?? fileName(from: url)
                )
            }
        }

        return CompatibilityImportIngressPayload(
            origin: .qrCode,
            text: trimmed,
            fileName: suggestedFileName
        )
    }

    private func fileName(from url: URL) -> String? {
        let lastPathComponent = url.lastPathComponent.nilIfEmpty
        switch lastPathComponent?.lowercased() {
        case AndroidBackupFileName.bookSource.lowercased(),
             AndroidBackupFileName.httpTTS.lowercased(),
             AndroidBackupFileName.replaceRule.lowercased():
            return lastPathComponent
        default:
            return lastPathComponent
        }
    }
}

private extension URL {
    var isHTTPURL: Bool {
        ["http", "https"].contains((scheme ?? "").lowercased())
    }
}

func resolvedQRCodeImportPayload(_ text: String) async throws -> CompatibilityImportIngressPayload {
    var payload = try CompatibilityImportQRCodeParser().parse(text)
    if payload.data == nil, payload.text == nil, let remoteURL = payload.remoteURL {
        let (data, _) = try await URLSession.shared.data(from: remoteURL)
        payload.data = data
    }
    return payload
}

public extension CompatibilityImportCenterViewModel {
    @discardableResult
    func prepareIngressImport(
        _ payload: CompatibilityImportIngressPayload,
        remoteFetcher: CompatibilityImportRemoteFetcher? = nil,
        sharedPayloadLoader: CompatibilityImportSharedPayloadLoader? = nil
    ) throws -> CompatibilityImportPreview {
        let resolved = try resolve(
            payload,
            remoteFetcher: remoteFetcher,
            sharedPayloadLoader: sharedPayloadLoader
        )
        lastIngress = resolved.record
        return try prepareImportData(resolved.data, fileName: resolved.record.fileName)
    }

    @discardableResult
    func importIngress(
        _ payload: CompatibilityImportIngressPayload,
        strategy: CompatibilityImportStrategy = .overwrite,
        remoteFetcher: CompatibilityImportRemoteFetcher? = nil,
        sharedPayloadLoader: CompatibilityImportSharedPayloadLoader? = nil
    ) throws -> CompatibilityImportCenterResult {
        let resolved = try resolve(
            payload,
            remoteFetcher: remoteFetcher,
            sharedPayloadLoader: sharedPayloadLoader
        )
        lastIngress = resolved.record
        return try importData(resolved.data, fileName: resolved.record.fileName, strategy: strategy)
    }

    @discardableResult
    func prepareURLSchemeImport(
        _ url: URL,
        remoteFetcher: CompatibilityImportRemoteFetcher? = nil,
        sharedPayloadLoader: CompatibilityImportSharedPayloadLoader? = nil
    ) throws -> CompatibilityImportPreview {
        try prepareIngressImport(
            CompatibilityImportURLSchemeParser().parse(url),
            remoteFetcher: remoteFetcher,
            sharedPayloadLoader: sharedPayloadLoader
        )
    }

    private func resolve(
        _ payload: CompatibilityImportIngressPayload,
        remoteFetcher: CompatibilityImportRemoteFetcher?,
        sharedPayloadLoader: CompatibilityImportSharedPayloadLoader?
    ) throws -> (data: Data, record: CompatibilityImportIngressRecord) {
        if let data = payload.data {
            return (
                data,
                CompatibilityImportIngressRecord(
                    origin: payload.origin,
                    fileName: payload.fileName,
                    byteCount: data.count,
                    remoteURL: payload.remoteURL,
                    sharedImportID: payload.sharedImportID
                )
            )
        }

        if let text = payload.text {
            let data = Data(text.utf8)
            return (
                data,
                CompatibilityImportIngressRecord(
                    origin: payload.origin,
                    fileName: payload.fileName,
                    byteCount: data.count,
                    remoteURL: payload.remoteURL,
                    sharedImportID: payload.sharedImportID
                )
            )
        }

        if let sharedImportID = payload.sharedImportID {
            guard let sharedPayloadLoader else {
                throw CompatibilityImportIngressError.sharedPayloadLoaderRequired(sharedImportID)
            }
            let sharedPayload = try sharedPayloadLoader(sharedImportID)
            return (
                sharedPayload.data,
                CompatibilityImportIngressRecord(
                    origin: .shareExtension,
                    fileName: payload.fileName ?? sharedPayload.metadata.fileName,
                    byteCount: sharedPayload.data.count,
                    sharedImportID: sharedImportID
                )
            )
        }

        if let remoteURL = payload.remoteURL {
            guard let remoteFetcher else {
                throw CompatibilityImportIngressError.remoteFetcherRequired
            }
            let data = try remoteFetcher(remoteURL)
            return (
                data,
                CompatibilityImportIngressRecord(
                    origin: payload.origin,
                    fileName: payload.fileName ?? remoteURL.lastPathComponent.nilIfEmpty,
                    byteCount: data.count,
                    remoteURL: remoteURL,
                    sharedImportID: payload.sharedImportID
                )
            )
        }

        throw CompatibilityImportIngressError.missingPayload
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
