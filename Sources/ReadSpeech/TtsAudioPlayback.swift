import Foundation

public enum TtsAudioPlaybackMode: String, Codable, Equatable, Sendable {
    case downloadCache
    case stream
}

public struct TtsAudioPlaybackItem: Codable, Equatable, Sendable {
    public var utteranceID: String
    public var title: String?
    public var text: String
    public var spokenText: String
    public var request: TtsRequest
    public var cacheKey: String
    public var cacheFileExtension: String?

    public var usesSilentAudio: Bool {
        spokenText.isEmpty
    }

    public init(
        utteranceID: String,
        title: String?,
        text: String,
        spokenText: String? = nil,
        request: TtsRequest,
        cacheKey: String,
        cacheFileExtension: String? = nil
    ) {
        self.utteranceID = utteranceID
        self.title = title
        self.text = text
        self.spokenText = spokenText ?? text
        self.request = request
        self.cacheKey = cacheKey
        self.cacheFileExtension = Self.normalizedFileExtension(cacheFileExtension)
    }

    private enum CodingKeys: String, CodingKey {
        case utteranceID
        case title
        case text
        case spokenText
        case request
        case cacheKey
        case cacheFileExtension
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let text = try container.decode(String.self, forKey: .text)
        self.init(
            utteranceID: try container.decode(String.self, forKey: .utteranceID),
            title: try container.decodeIfPresent(String.self, forKey: .title),
            text: text,
            spokenText: try container.decodeIfPresent(String.self, forKey: .spokenText) ?? text,
            request: try container.decode(TtsRequest.self, forKey: .request),
            cacheKey: try container.decode(String.self, forKey: .cacheKey),
            cacheFileExtension: try container.decodeIfPresent(String.self, forKey: .cacheFileExtension)
        )
    }

    private static func normalizedFileExtension(_ value: String?) -> String? {
        let normalized = value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            .lowercased() ?? ""
        return normalized.isEmpty ? nil : normalized
    }
}

public struct TtsAudioPlaybackPlan: Codable, Equatable, Sendable {
    public var mode: TtsAudioPlaybackMode
    public var items: [TtsAudioPlaybackItem]
    public var preloadOnlyItems: [TtsAudioPlaybackItem]
    public var usesStandaloneAudioFiles: Bool
    public var usesStreamingMediaSource: Bool
    public var preloadsNextChapterAudio: Bool
    public var deletesCurrentCacheFileOnPlaybackError: Bool

    public init(
        mode: TtsAudioPlaybackMode,
        items: [TtsAudioPlaybackItem],
        preloadOnlyItems: [TtsAudioPlaybackItem] = []
    ) {
        self.mode = mode
        self.items = items
        self.preloadOnlyItems = preloadOnlyItems
        switch mode {
        case .downloadCache:
            self.usesStandaloneAudioFiles = true
            self.usesStreamingMediaSource = false
            self.preloadsNextChapterAudio = true
            self.deletesCurrentCacheFileOnPlaybackError = true
        case .stream:
            self.usesStandaloneAudioFiles = false
            self.usesStreamingMediaSource = true
            self.preloadsNextChapterAudio = true
            self.deletesCurrentCacheFileOnPlaybackError = false
        }
    }

    private enum CodingKeys: String, CodingKey {
        case mode
        case items
        case preloadOnlyItems
        case usesStandaloneAudioFiles
        case usesStreamingMediaSource
        case preloadsNextChapterAudio
        case deletesCurrentCacheFileOnPlaybackError
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let mode = try container.decode(TtsAudioPlaybackMode.self, forKey: .mode)
        let items = try container.decode([TtsAudioPlaybackItem].self, forKey: .items)
        let preloadOnlyItems = try container.decodeIfPresent([TtsAudioPlaybackItem].self, forKey: .preloadOnlyItems) ?? []
        self.init(mode: mode, items: items, preloadOnlyItems: preloadOnlyItems)
    }
}

public enum TtsAudioPlaybackMediaSourceKind: String, Codable, Equatable, Sendable {
    case remoteStream
    case cachedFile
}

public struct TtsAudioPlaybackMediaSource: Codable, Equatable, Sendable {
    public var item: TtsAudioPlaybackItem
    public var url: URL
    public var kind: TtsAudioPlaybackMediaSourceKind

    public init(
        item: TtsAudioPlaybackItem,
        url: URL,
        kind: TtsAudioPlaybackMediaSourceKind
    ) {
        self.item = item
        self.url = url
        self.kind = kind
    }
}

public struct TtsAudioPlaybackPrefetchResult: Codable, Equatable, Sendable {
    public var requestedCount: Int
    public var storedCount: Int
    public var skippedCachedCount: Int
    public var failedCount: Int

    public init(
        requestedCount: Int = 0,
        storedCount: Int = 0,
        skippedCachedCount: Int = 0,
        failedCount: Int = 0
    ) {
        self.requestedCount = requestedCount
        self.storedCount = storedCount
        self.skippedCachedCount = skippedCachedCount
        self.failedCount = failedCount
    }
}

public struct TtsAudioPlaybackFetchResponse: Equatable, Sendable {
    public var data: Data
    public var statusCode: Int
    public var contentType: String?

    public init(data: Data, statusCode: Int, contentType: String? = nil) {
        self.data = data
        self.statusCode = statusCode
        self.contentType = contentType
    }
}

public protocol TtsAudioPlaybackFetching: Sendable {
    func fetch(_ request: TtsRequest) async throws -> TtsAudioPlaybackFetchResponse
}

public enum TtsAudioPlaybackFetchError: Error, Equatable, CustomStringConvertible, Sendable {
    case invalidURL(String)
    case unsupportedScheme(String)
    case nonHTTPResponse
    case httpStatus(Int)
    case emptyResponse
    case transport(String)

    public var description: String {
        switch self {
        case .invalidURL(let url):
            return "invalid URL: \(url)"
        case .unsupportedScheme(let scheme):
            return "unsupported URL scheme: \(scheme)"
        case .nonHTTPResponse:
            return "missing HTTP response"
        case .httpStatus(let statusCode):
            return "HTTP status \(statusCode)"
        case .emptyResponse:
            return "empty TTS audio response"
        case .transport(let message):
            return message
        }
    }
}

public struct TtsAudioPlaybackURLRequestBuilder: Sendable {
    public init() {}

    public func urlRequest(for request: TtsRequest) throws -> URLRequest {
        guard let url = URL(string: request.url) else {
            throw TtsAudioPlaybackFetchError.invalidURL(request.url)
        }
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw TtsAudioPlaybackFetchError.unsupportedScheme(url.scheme ?? "")
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = request.method.uppercased()
        for header in request.headers {
            urlRequest.setValue(header.value, forHTTPHeaderField: header.key)
        }
        if let body = request.body {
            urlRequest.httpBody = body.data(using: stringEncoding(for: request.charset))
        }
        return urlRequest
    }

    private func stringEncoding(for charset: String) -> String.Encoding {
        switch charset.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "iso-8859-1", "latin1", "latin-1":
            return .isoLatin1
        case "utf-16", "utf16":
            return .utf16
        case "utf-16le", "utf16le":
            return .utf16LittleEndian
        case "utf-16be", "utf16be":
            return .utf16BigEndian
        default:
            return .utf8
        }
    }
}

public final class TtsAudioPlaybackURLSessionFetcher: TtsAudioPlaybackFetching, @unchecked Sendable {
    private let session: URLSession
    private let builder: TtsAudioPlaybackURLRequestBuilder

    public init(
        session: URLSession = .shared,
        builder: TtsAudioPlaybackURLRequestBuilder = TtsAudioPlaybackURLRequestBuilder()
    ) {
        self.session = session
        self.builder = builder
    }

    public func fetch(_ request: TtsRequest) async throws -> TtsAudioPlaybackFetchResponse {
        do {
            let (data, response) = try await session.data(for: try builder.urlRequest(for: request))
            guard let httpResponse = response as? HTTPURLResponse else {
                throw TtsAudioPlaybackFetchError.nonHTTPResponse
            }
            guard (200...299).contains(httpResponse.statusCode) else {
                throw TtsAudioPlaybackFetchError.httpStatus(httpResponse.statusCode)
            }
            guard !data.isEmpty else {
                throw TtsAudioPlaybackFetchError.emptyResponse
            }
            return TtsAudioPlaybackFetchResponse(
                data: data,
                statusCode: httpResponse.statusCode,
                contentType: httpResponse.value(forHTTPHeaderField: "Content-Type")
            )
        } catch let error as TtsAudioPlaybackFetchError {
            throw error
        } catch {
            throw TtsAudioPlaybackFetchError.transport(error.localizedDescription)
        }
    }
}

public struct TtsAudioPlaybackMediaStore: Sendable {
    public var directoryURL: URL
    public var fileExtension: String

    public init(
        directoryURL: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReadHTTP TTS", isDirectory: true),
        fileExtension: String = "mp3"
    ) {
        self.directoryURL = directoryURL
        self.fileExtension = fileExtension
    }

    public func fileURL(for item: TtsAudioPlaybackItem) -> URL {
        directoryURL
            .appendingPathComponent(item.cacheKey)
            .appendingPathExtension(fileExtension(for: item))
    }

    public func cachedMediaSource(for item: TtsAudioPlaybackItem) -> TtsAudioPlaybackMediaSource? {
        let url = fileURL(for: item)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        return TtsAudioPlaybackMediaSource(item: item, url: url, kind: .cachedFile)
    }

    public func store(_ data: Data, for item: TtsAudioPlaybackItem) throws -> TtsAudioPlaybackMediaSource {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let url = fileURL(for: item)
        try data.write(to: url, options: .atomic)
        return TtsAudioPlaybackMediaSource(item: item, url: url, kind: .cachedFile)
    }

    public func removeCachedMedia(for item: TtsAudioPlaybackItem) {
        try? FileManager.default.removeItem(at: fileURL(for: item))
    }

    private func fileExtension(for item: TtsAudioPlaybackItem) -> String {
        item.cacheFileExtension ?? fileExtension
    }
}

public final class TtsAudioPlaybackMediaResolver: @unchecked Sendable {
    private let fetcher: any TtsAudioPlaybackFetching
    public let store: TtsAudioPlaybackMediaStore

    public init(
        fetcher: any TtsAudioPlaybackFetching = TtsAudioPlaybackURLSessionFetcher(),
        store: TtsAudioPlaybackMediaStore = TtsAudioPlaybackMediaStore()
    ) {
        self.fetcher = fetcher
        self.store = store
    }

    public func resolve(
        item: TtsAudioPlaybackItem,
        mode: TtsAudioPlaybackMode
    ) async throws -> TtsAudioPlaybackMediaSource {
        if let cached = store.cachedMediaSource(for: item) {
            return cached
        }
        if item.usesSilentAudio {
            return try store.store(TtsAudioPlaybackSilentAudio.wavData(), for: item)
        }
        if mode == .stream, let streamURL = streamableRemoteURL(for: item.request) {
            return TtsAudioPlaybackMediaSource(item: item, url: streamURL, kind: .remoteStream)
        }
        return try await fetchAndStore(item)
    }

    public func prefetch(
        items: [TtsAudioPlaybackItem],
        mode: TtsAudioPlaybackMode,
        limit: Int = 10
    ) async -> TtsAudioPlaybackPrefetchResult {
        let candidates = items
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .prefix(max(limit, 0))
        var result = TtsAudioPlaybackPrefetchResult()
        for item in candidates {
            result.requestedCount += 1
            if store.cachedMediaSource(for: item) != nil {
                result.skippedCachedCount += 1
                continue
            }
            do {
                if item.usesSilentAudio {
                    _ = try store.store(TtsAudioPlaybackSilentAudio.wavData(), for: item)
                } else {
                    _ = try await fetchAndStore(item)
                }
                result.storedCount += 1
            } catch {
                result.failedCount += 1
            }
        }
        return result
    }

    public func removeCachedMedia(for item: TtsAudioPlaybackItem) {
        store.removeCachedMedia(for: item)
    }

    private func fetchAndStore(_ item: TtsAudioPlaybackItem) async throws -> TtsAudioPlaybackMediaSource {
        let response = try await fetcher.fetch(item.request)
        return try store.store(response.data, for: item)
    }

    public func streamableRemoteURL(for request: TtsRequest) -> URL? {
        guard request.method.uppercased() == "GET",
              request.body == nil,
              request.headers.isEmpty,
              let url = URL(string: request.url),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }
}

public struct TtsAudioPlaybackPlanner: Sendable {
    private let textNormalizer = TtsAudioPlaybackTextNormalizer()

    public init() {}

    public func plan(
        config: TtsEngineConfig,
        utterances: [SpeechUtterance],
        streamReadAloudAudio: Bool,
        preloadOnlyUtterances: [SpeechUtterance] = [],
        extraVariables: [String: String] = [:]
    ) -> TtsAudioPlaybackPlan {
        let mode: TtsAudioPlaybackMode = streamReadAloudAudio ? .stream : .downloadCache
        let items = utterances.map { item(config: config, utterance: $0, extraVariables: extraVariables) }
        let preloadOnlyItems = preloadOnlyUtterances.map { item(config: config, utterance: $0, extraVariables: extraVariables) }
        return TtsAudioPlaybackPlan(mode: mode, items: items, preloadOnlyItems: preloadOnlyItems)
    }

    private func item(
        config: TtsEngineConfig,
        utterance: SpeechUtterance,
        extraVariables: [String: String]
    ) -> TtsAudioPlaybackItem {
        let spokenText = textNormalizer.speakText(utterance.text)
        let request = config.renderRequest(
            text: spokenText,
            voice: utterance.voice,
            speed: utterance.speed,
            pitch: utterance.pitch,
            volume: utterance.volume,
            extraVariables: extraVariables
        )
        return TtsAudioPlaybackItem(
            utteranceID: utterance.id,
            title: utterance.title,
            text: utterance.text,
            spokenText: spokenText,
            request: request,
            cacheKey: cacheKey(config: config, utterance: utterance),
            cacheFileExtension: spokenText.isEmpty ? TtsAudioPlaybackSilentAudio.fileExtension : nil
        )
    }

    private func cacheKey(config: TtsEngineConfig, utterance: SpeechUtterance) -> String {
        let seed = [
            config.urlTemplate,
            config.method,
            string(utterance.speed),
            string(utterance.pitch),
            string(utterance.volume),
            utterance.voice ?? "",
            utterance.title ?? "",
            utterance.text
        ].joined(separator: "-|-")
        return "tts-\(fnv1a64(seed))"
    }

    private func fnv1a64(_ value: String) -> String {
        var hash: UInt64 = 1469598103934665603
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(format: "%016llx", hash)
    }

    private func string(_ value: Double) -> String {
        String(format: "%.6g", value)
    }
}

public struct TtsAudioPlaybackTextNormalizer: Sendable {
    public init() {}

    public func speakText(_ text: String) -> String {
        guard !text.isEmpty else {
            return ""
        }
        return text.unicodeScalars.allSatisfy(Self.isNotReadAloudScalar) ? "" : text
    }

    private static func isNotReadAloudScalar(_ scalar: Unicode.Scalar) -> Bool {
        if CharacterSet.whitespacesAndNewlines.contains(scalar) {
            return true
        }
        switch scalar.properties.generalCategory {
        case .control, .format, .surrogate, .privateUse, .unassigned:
            return true
        case .spaceSeparator, .lineSeparator, .paragraphSeparator:
            return true
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
             .initialPunctuation, .finalPunctuation, .otherPunctuation:
            return true
        case .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol:
            return true
        default:
            return false
        }
    }
}

public enum TtsAudioPlaybackSilentAudio {
    public static let fileExtension = "wav"

    public static func wavData(duration: Double = 0.25, sampleRate: UInt32 = 8_000) -> Data {
        let channelCount: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let bytesPerSample = UInt32(bitsPerSample / 8)
        let sampleCount = UInt32(max(duration, 0.05) * Double(sampleRate))
        let dataByteCount = sampleCount * UInt32(channelCount) * bytesPerSample
        let byteRate = sampleRate * UInt32(channelCount) * bytesPerSample
        let blockAlign = channelCount * bitsPerSample / 8

        var data = Data()
        appendASCII("RIFF", to: &data)
        appendUInt32(36 + dataByteCount, to: &data)
        appendASCII("WAVE", to: &data)
        appendASCII("fmt ", to: &data)
        appendUInt32(16, to: &data)
        appendUInt16(1, to: &data)
        appendUInt16(channelCount, to: &data)
        appendUInt32(sampleRate, to: &data)
        appendUInt32(byteRate, to: &data)
        appendUInt16(blockAlign, to: &data)
        appendUInt16(bitsPerSample, to: &data)
        appendASCII("data", to: &data)
        appendUInt32(dataByteCount, to: &data)
        data.append(Data(repeating: 0, count: Int(dataByteCount)))
        return data
    }

    private static func appendASCII(_ value: String, to data: inout Data) {
        data.append(contentsOf: value.utf8)
    }

    private static func appendUInt16(_ value: UInt16, to data: inout Data) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
    }

    private static func appendUInt32(_ value: UInt32, to data: inout Data) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
    }
}
