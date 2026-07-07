import Foundation

public enum ShareImportConfiguration {
    public static let appGroupIdentifier = "group.com.huan.read"
    public static let urlScheme = "read"
    public static let urlHost = "import"
}

public enum ShareImportSuggestedKind: String, Codable, Equatable, Sendable {
    case bookSource
    case tts
    case replace
    case backup
    case unknown
}

public struct ShareImportPayloadMetadata: Codable, Equatable, Sendable {
    public var id: String
    public var fileName: String?
    public var byteCount: Int
    public var createdAt: String
    public var suggestedKind: ShareImportSuggestedKind

    public init(
        id: String,
        fileName: String?,
        byteCount: Int,
        createdAt: String,
        suggestedKind: ShareImportSuggestedKind
    ) {
        self.id = id
        self.fileName = fileName
        self.byteCount = byteCount
        self.createdAt = createdAt
        self.suggestedKind = suggestedKind
    }
}

public struct ShareImportPayload: Equatable, Sendable {
    public var metadata: ShareImportPayloadMetadata
    public var data: Data

    public init(metadata: ShareImportPayloadMetadata, data: Data) {
        self.metadata = metadata
        self.data = data
    }
}

public enum ShareImportPayloadStoreError: LocalizedError, Equatable, Sendable {
    case appGroupUnavailable(String)
    case missingPayload(String)
    case invalidPayloadID(String)

    public var errorDescription: String? {
        switch self {
        case .appGroupUnavailable(let identifier):
            return "Shared import app group is unavailable: \(identifier)"
        case .missingPayload(let id):
            return "Shared import payload is missing: \(id)"
        case .invalidPayloadID(let id):
            return "Shared import payload id is invalid: \(id)"
        }
    }
}

public struct ShareImportPayloadStore: @unchecked Sendable {
    public var directory: URL
    private let fileManager: FileManager

    public init(directory: URL, fileManager: FileManager = .default) {
        self.directory = directory
        self.fileManager = fileManager
    }

    public static func appGroup(
        identifier: String = ShareImportConfiguration.appGroupIdentifier,
        fileManager: FileManager = .default
    ) throws -> ShareImportPayloadStore {
        guard let container = fileManager.containerURL(forSecurityApplicationGroupIdentifier: identifier) else {
            throw ShareImportPayloadStoreError.appGroupUnavailable(identifier)
        }
        return ShareImportPayloadStore(
            directory: container.appendingPathComponent("SharedImports", isDirectory: true),
            fileManager: fileManager
        )
    }

    @discardableResult
    public func save(
        data: Data,
        fileName: String?,
        suggestedKind: ShareImportSuggestedKind = .unknown,
        now: Date = Date()
    ) throws -> ShareImportPayloadMetadata {
        let id = UUID().uuidString
        let metadata = ShareImportPayloadMetadata(
            id: id,
            fileName: sanitizedFileName(fileName),
            byteCount: data.count,
            createdAt: Self.string(from: now),
            suggestedKind: suggestedKind
        )
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: dataURL(id: id), options: [.atomic])
        let metadataData = try JSONEncoder().encode(metadata)
        try metadataData.write(to: metadataURL(id: id), options: [.atomic])
        return metadata
    }

    public func load(id: String) throws -> ShareImportPayload {
        try validate(id: id)
        let metadataURL = metadataURL(id: id)
        let dataURL = dataURL(id: id)
        guard fileManager.fileExists(atPath: metadataURL.path),
              fileManager.fileExists(atPath: dataURL.path) else {
            throw ShareImportPayloadStoreError.missingPayload(id)
        }
        let metadata = try JSONDecoder().decode(
            ShareImportPayloadMetadata.self,
            from: Data(contentsOf: metadataURL)
        )
        return ShareImportPayload(metadata: metadata, data: try Data(contentsOf: dataURL))
    }

    public func remove(id: String) throws {
        try validate(id: id)
        try? fileManager.removeItem(at: metadataURL(id: id))
        try? fileManager.removeItem(at: dataURL(id: id))
    }

    public func removeExpired(now: Date = Date(), olderThan interval: TimeInterval) throws {
        guard let files = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return
        }
        for metadataURL in files where metadataURL.pathExtension == "json" {
            let data = try Data(contentsOf: metadataURL)
            let metadata = try JSONDecoder().decode(ShareImportPayloadMetadata.self, from: data)
            guard let created = Self.date(from: metadata.createdAt),
                  now.timeIntervalSince(created) > interval else {
                continue
            }
            try remove(id: metadata.id)
        }
    }

    private func metadataURL(id: String) -> URL {
        directory.appendingPathComponent("\(id).json")
    }

    private func dataURL(id: String) -> URL {
        directory.appendingPathComponent("\(id).payload")
    }

    private func validate(id: String) throws {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-")
        guard !id.isEmpty, id.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw ShareImportPayloadStoreError.invalidPayloadID(id)
        }
    }

    private func sanitizedFileName(_ value: String?) -> String? {
        guard let value else {
            return nil
        }
        let lastComponent = URL(fileURLWithPath: value).lastPathComponent
        return lastComponent.isEmpty ? nil : lastComponent
    }

    private static func string(from date: Date) -> String {
        formatter().string(from: date)
    }

    private static func date(from string: String) -> Date? {
        formatter().date(from: string)
    }

    private static func formatter() -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }
}

public struct ShareImportURLBuilder: Sendable {
    public init() {}

    public func url(for metadata: ShareImportPayloadMetadata) throws -> URL {
        var components = URLComponents()
        components.scheme = ShareImportConfiguration.urlScheme
        components.host = ShareImportConfiguration.urlHost
        components.queryItems = [
            URLQueryItem(name: "sharedImportID", value: metadata.id),
            URLQueryItem(name: "kind", value: metadata.suggestedKind.rawValue)
        ]
        if let fileName = metadata.fileName {
            components.queryItems?.append(URLQueryItem(name: "filename", value: fileName))
        }
        guard let url = components.url else {
            throw ShareImportPayloadStoreError.invalidPayloadID(metadata.id)
        }
        return url
    }

    public func addBookURL(for sharedURL: URL, title: String? = nil) throws -> URL {
        var components = URLComponents()
        components.scheme = ShareImportConfiguration.urlScheme
        components.host = "addBook"
        components.queryItems = [
            URLQueryItem(name: "url", value: sharedURL.absoluteString)
        ]
        if let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            components.queryItems?.append(URLQueryItem(name: "title", value: title))
        }
        guard let url = components.url else {
            throw ShareImportPayloadStoreError.invalidPayloadID(sharedURL.absoluteString)
        }
        return url
    }
}
