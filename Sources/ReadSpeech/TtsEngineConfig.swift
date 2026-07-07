import Foundation
import ReadCompatibility

public struct TtsRequest: Codable, Equatable, Sendable {
    public var method: String
    public var url: String
    public var headers: [String: String]
    public var body: String?
    public var charset: String

    public init(
        method: String,
        url: String,
        headers: [String: String],
        body: String?,
        charset: String = "utf-8"
    ) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
        self.charset = charset
    }
}

public struct TtsVoiceParameters: Codable, Equatable, Sendable {
    public var voice: String?
    public var speed: Double?
    public var pitch: Double?
    public var volume: Double?

    public init(
        voice: String? = nil,
        speed: Double? = nil,
        pitch: Double? = nil,
        volume: Double? = nil
    ) {
        self.voice = voice
        self.speed = speed
        self.pitch = pitch
        self.volume = volume
    }
}

public struct TtsEngineConfig: Codable, Equatable, RawJSONRoundTrippable, Sendable {
    public var raw: [String: JSONValue]

    public init(raw: [String: JSONValue]) {
        self.raw = raw
    }

    public init(data: Data) throws {
        self.raw = try RoundTrip.decodeObject(data)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.raw = try container.decode([String: JSONValue].self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }

    public var name: String? {
        raw["name"]?.stringValue
    }

    public var id: String {
        name ?? urlTemplate
    }

    public var method: String {
        firstString(["method", "requestMethod", "httpMethod"])?.uppercased() ?? "GET"
    }

    public var urlTemplate: String {
        firstString(["url", "ttsUrl", "requestUrl"]) ?? ""
    }

    public var charset: String {
        firstString(["charset", "encoding"]) ?? "utf-8"
    }

    public var contentType: String? {
        firstString(["contentType", "content-type", "content_type"])
    }

    public var isEnabled: Bool {
        firstBool(["enabled", "isEnabled", "enable"]) ?? true
    }

    public var voiceParameters: TtsVoiceParameters {
        TtsVoiceParameters(
            voice: firstText(["voice", "speaker", "voiceName", "voiceId", "speakerName"]),
            speed: firstNumber(["speed", "rate", "speechRate", "ttsSpeechRate"]),
            pitch: firstNumber(["pitch", "speechPitch", "ttsPitch"]),
            volume: firstNumber(["volume", "speechVolume", "ttsVolume"])
        )
    }

    public var variables: [String: String] {
        guard let object = raw["variables"]?.objectValue ?? raw["vars"]?.objectValue else {
            return [:]
        }
        return object.compactMapValues(\.textValue)
    }

    public func exportedData() throws -> Data {
        try RoundTrip.encodeObject(raw)
    }

    public func renderRequest(
        text: String,
        voice: String? = nil,
        speed: Double? = nil,
        pitch: Double? = nil,
        volume: Double? = nil,
        extraVariables: [String: String] = [:]
    ) -> TtsRequest {
        let parameters = voiceParameters
        var variables = self.variables
        variables.merge(extraVariables) { _, override in override }
        variables["text"] = text
        variables["speakText"] = text
        variables["content"] = text
        let encodedText = percentEncoded(text)
        variables["encodedText"] = encodedText
        variables["encodedSpeakText"] = encodedText
        variables["speakTextEncoded"] = encodedText
        variables["encodedContent"] = encodedText
        variables["contentEncoded"] = encodedText
        variables["urlEncodedText"] = encodedText
        variables["urlEncodedSpeakText"] = encodedText
        variables["urlEncodedContent"] = encodedText
        variables["voice"] = voice ?? parameters.voice ?? ""
        variables["speaker"] = variables["voice"]
        variables["voiceName"] = variables["voice"]
        variables["voiceId"] = variables["voice"]
        variables["speakerName"] = variables["voice"]
        variables["speed"] = string(speed ?? parameters.speed ?? 1)
        variables["rate"] = variables["speed"]
        variables["speechRate"] = variables["speed"]
        variables["ttsSpeechRate"] = variables["speed"]
        variables["pitch"] = string(pitch ?? parameters.pitch ?? 1)
        variables["speechPitch"] = variables["pitch"]
        variables["ttsPitch"] = variables["pitch"]
        variables["volume"] = string(volume ?? parameters.volume ?? 1)
        variables["speechVolume"] = variables["volume"]
        variables["ttsVolume"] = variables["volume"]

        let replacements = templateReplacements(for: variables)
        let url = apply(replacements, to: urlTemplate)
        let body = bodyTemplate().map { apply(replacements, to: $0) }
        var headers = headerDictionary(raw["headers"], replacements: replacements)
        headers.merge(headerDictionary(raw["header"], replacements: replacements)) { _, headerValue in
            headerValue
        }
        if let contentType {
            headers["Content-Type"] = contentTypeHeader(contentType, charset: charset)
        }
        return TtsRequest(method: method, url: url, headers: headers, body: body, charset: charset)
    }

    private func apply(_ replacements: [String: String], to template: String) -> String {
        replacements.sorted { $0.key.count > $1.key.count }.reduce(template) { result, pair in
            result.replacingOccurrences(of: pair.key, with: pair.value)
        }
    }

    private func headerDictionary(_ value: JSONValue?, replacements: [String: String]) -> [String: String] {
        guard let value else {
            return [:]
        }
        if let object = value.objectValue {
            return object.reduce(into: [String: String]()) { result, item in
                if let value = item.value.textValue {
                    result[item.key] = apply(replacements, to: value)
                }
            }
        }
        if let string = value.stringValue {
            return parseHeaderString(apply(replacements, to: string))
        }
        if let array = value.arrayValue {
            return parseHeaderArray(array, replacements: replacements)
        }
        return [:]
    }

    private func parseHeaderString(_ value: String) -> [String: String] {
        value
            .split(whereSeparator: \.isNewline)
            .reduce(into: [String: String]()) { result, line in
                let parts = line.split(separator: ":", maxSplits: 1)
                guard parts.count == 2 else {
                    return
                }
                let key = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                let value = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                if !key.isEmpty {
                    result[key] = value
                }
            }
    }

    private func parseHeaderArray(_ value: [JSONValue], replacements: [String: String]) -> [String: String] {
        value.reduce(into: [String: String]()) { result, item in
            if let string = item.stringValue {
                result.merge(parseHeaderString(apply(replacements, to: string))) { _, override in
                    override
                }
                return
            }
            guard let object = item.objectValue else {
                return
            }
            let key = ["name", "key", "header", "field"]
                .lazy
                .compactMap { object[$0]?.textValue }
                .first?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let value = ["value", "val"]
                .lazy
                .compactMap { object[$0]?.textValue }
                .first
            guard let key, !key.isEmpty, let value else {
                return
            }
            result[key] = apply(replacements, to: value)
        }
    }

    private func bodyTemplate() -> String? {
        guard let value = firstValue(["body", "requestBody", "bodyTemplate"]) else {
            return nil
        }
        if let string = value.stringValue {
            return string
        }
        guard let data = try? RoundTrip.encodeValue(value) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private func templateReplacements(for variables: [String: String]) -> [String: String] {
        variables.reduce(into: [String: String]()) { result, item in
            result["{{\(item.key)}}"] = item.value
            result["{\(item.key)}"] = item.value
        }
    }

    private func contentTypeHeader(_ contentType: String, charset: String) -> String {
        if contentType.lowercased().contains("charset=") {
            return contentType
        }
        return "\(contentType); charset=\(charset)"
    }

    private func string(_ value: Double) -> String {
        guard value.isFinite else {
            return String(value)
        }
        if value == 0 {
            return "0"
        }
        if value.rounded(.towardZero) == value {
            return String(format: "%.0f", value)
        }
        return String(value)
    }

    private func percentEncoded(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: ":#[]@!$&'()*+,;=/% ?")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private func firstValue(_ keys: [String]) -> JSONValue? {
        keys.lazy.compactMap { raw[$0] }.first
    }

    private func firstString(_ keys: [String]) -> String? {
        keys.lazy.compactMap { raw[$0]?.stringValue }.first
    }

    private func firstText(_ keys: [String]) -> String? {
        keys.lazy.compactMap { raw[$0]?.textValue }.first
    }

    private func firstNumber(_ keys: [String]) -> Double? {
        keys.lazy.compactMap { raw[$0]?.numberValue }.first
    }

    private func firstBool(_ keys: [String]) -> Bool? {
        keys.lazy.compactMap { raw[$0]?.boolValue }.first
    }
}
