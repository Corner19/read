import Foundation

public enum SourceCharset: Sendable {
    public static func encoding(for charset: String) -> String.Encoding {
        let normalized = charset
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: "-")

        switch normalized {
        case "", "utf8", "utf-8":
            return .utf8
        case "ascii", "us-ascii":
            return .ascii
        case "latin1", "latin-1", "iso-8859-1", "iso-latin-1":
            return .isoLatin1
        case "utf16", "utf-16":
            return .utf16
        case "utf16le", "utf-16le":
            return .utf16LittleEndian
        case "utf16be", "utf-16be":
            return .utf16BigEndian
        case "windows-1252", "cp1252":
            return .windowsCP1252
        default:
            return cfEncoding(for: normalized) ?? .utf8
        }
    }

    public static func data(from string: String, charset: String) -> Data {
        string.data(using: encoding(for: charset), allowLossyConversion: false) ?? Data(string.utf8)
    }

    public static func string(from data: Data, charset: String) -> String? {
        String(data: data, encoding: encoding(for: charset))
    }

    public static func utf8Data(from data: Data, charset: String) -> Data {
        guard encoding(for: charset) != .utf8 else {
            return data
        }
        guard let string = string(from: data, charset: charset) else {
            return data
        }
        return Data(string.utf8)
    }

    public static func charset(fromContentType contentType: String?) -> String? {
        guard let contentType else {
            return nil
        }
        return contentType
            .split(separator: ";")
            .compactMap { part -> String? in
                let fields = part.split(separator: "=", maxSplits: 1).map(String.init)
                guard fields.count == 2, fields[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "charset" else {
                    return nil
                }
                return fields[1].trimmingCharacters(in: CharacterSet(charactersIn: " \t\n\r\"'"))
            }
            .first
    }

    private static func cfEncoding(for charset: String) -> String.Encoding? {
        let cfEncoding = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
        guard cfEncoding != kCFStringEncodingInvalidId else {
            return nil
        }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
    }
}

public struct URLSessionSourceTransportConfiguration: Equatable, Sendable {
    public var timeoutIntervalForRequest: TimeInterval
    public var timeoutIntervalForResource: TimeInterval

    public init(
        timeoutIntervalForRequest: TimeInterval = 20,
        timeoutIntervalForResource: TimeInterval = 60
    ) {
        self.timeoutIntervalForRequest = timeoutIntervalForRequest
        self.timeoutIntervalForResource = timeoutIntervalForResource
    }
}

public enum URLSessionSourceTransportError: Error, Equatable, Sendable {
    case invalidURL(String)
    case missingHTTPResponse
    case transport(String)
}

public struct URLSessionSourceTransport: SourceTransport {
    public var configuration: URLSessionSourceTransportConfiguration

    public init(configuration: URLSessionSourceTransportConfiguration = URLSessionSourceTransportConfiguration()) {
        self.configuration = configuration
    }

    public mutating func send(_ request: SourceRequest) throws -> SourceResponse {
        let urlRequest = try urlRequest(for: request)
        let session = URLSession(configuration: urlSessionConfiguration())
        defer { session.finishTasksAndInvalidate() }

        let box = URLSessionResultBox()
        let semaphore = DispatchSemaphore(value: 0)
        session.dataTask(with: urlRequest) { data, response, error in
            box.store(data: data, response: response, error: error)
            semaphore.signal()
        }.resume()
        semaphore.wait()

        let result = box.snapshot()
        if let error = result.error {
            throw URLSessionSourceTransportError.transport(transportErrorMessage(error, requestURL: request.url))
        }
        guard let httpResponse = result.response as? HTTPURLResponse else {
            throw URLSessionSourceTransportError.missingHTTPResponse
        }
        return sourceResponse(
            data: result.data ?? Data(),
            response: httpResponse,
            fallbackCharset: request.charset
        )
    }

    public func urlRequest(for request: SourceRequest) throws -> URLRequest {
        let trimmedURL = request.url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = httpURL(from: trimmedURL, charset: request.charset) else {
            throw URLSessionSourceTransportError.invalidURL(request.url)
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = request.method
        for (key, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: key)
        }
        if let formBody = androidFormBody(for: request) {
            urlRequest.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            urlRequest.httpBody = Data(formBody.utf8)
        } else if let jsonBody = androidJSONBody(for: request) {
            urlRequest.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            urlRequest.httpBody = Data(jsonBody.utf8)
        } else if let body = request.body {
            if let contentType = request.headers.firstHeaderValue(named: "Content-Type") {
                let normalizedContentType = contentTypeWithDefaultCharset(contentType)
                urlRequest.setValue(normalizedContentType, forHTTPHeaderField: "Content-Type")
                urlRequest.httpBody = SourceCharset.data(
                    from: body,
                    charset: SourceCharset.charset(fromContentType: normalizedContentType) ?? "utf-8"
                )
            } else {
                urlRequest.httpBody = SourceCharset.data(from: body, charset: request.charset)
            }
        }
        return urlRequest
    }

    private func androidFormBody(for request: SourceRequest) -> String? {
        guard request.method.caseInsensitiveCompare("POST") == .orderedSame else {
            return nil
        }
        guard let body = request.body else {
            return ""
        }
        let hasContentType = request.headers
            .firstHeaderValue(named: "Content-Type")?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty == false
        if !hasContentType, !isAndroidJSONBody(body), !isAndroidXMLBody(body) {
            return formURLEncodedBody(body, charset: request.charset)
        }
        if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return ""
        }
        return nil
    }

    private func androidJSONBody(for request: SourceRequest) -> String? {
        guard request.method.caseInsensitiveCompare("POST") == .orderedSame,
              request.headers.firstHeaderValue(named: "Content-Type")?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false,
              let body = request.body,
              !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              (isAndroidJSONBody(body) || isAndroidXMLBody(body))
        else {
            return nil
        }
        return body
    }

    private func contentTypeWithDefaultCharset(_ contentType: String) -> String {
        guard SourceCharset.charset(fromContentType: contentType) == nil else {
            return contentType
        }
        return "\(contentType); charset=utf-8"
    }

    private func isAndroidJSONBody(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed.hasPrefix("{") && trimmed.hasSuffix("}"))
            || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]"))
    }

    private func isAndroidXMLBody(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("<") && trimmed.hasSuffix(">")
    }

    private func formURLEncodedBody(_ value: String, charset: String) -> String {
        value
            .split(separator: "&", omittingEmptySubsequences: false)
            .map { field -> String in
                guard let equalsIndex = field.firstIndex(of: "=") else {
                    return formURLEncodedComponent(String(field), charset: charset)
                }
                let key = String(field[..<equalsIndex])
                let valueStart = field.index(after: equalsIndex)
                let fieldValue = String(field[valueStart...])
                return "\(formURLEncodedComponent(key, charset: charset))=\(formURLEncodedComponent(fieldValue, charset: charset))"
            }
            .joined(separator: "&")
    }

    private func formURLEncodedComponent(_ value: String, charset: String) -> String {
        var output = ""
        var index = value.startIndex
        while index < value.endIndex {
            let character = value[index]
            if character == "%",
               value.distance(from: index, to: value.endIndex) >= 3 {
                let firstHexIndex = value.index(after: index)
                let secondHexIndex = value.index(after: firstHexIndex)
                if isHexDigit(value[firstHexIndex]), isHexDigit(value[secondHexIndex]) {
                    output.append(character)
                    output.append(value[firstHexIndex])
                    output.append(value[secondHexIndex])
                    index = value.index(after: secondHexIndex)
                    continue
                }
            }
            if character == " " {
                output.append("+")
            } else if isAndroidFormAllowedASCII(character) {
                output.append(character)
            } else {
                output.append(percentEncodedBytes(for: String(character), charset: charset))
            }
            index = value.index(after: index)
        }
        return output
    }

    private func httpURL(from value: String, charset: String) -> URL? {
        let preparedValue = urlStringByEncodingQuery(value, charset: charset)
        if let url = URL(string: preparedValue), isHTTPURL(url) {
            return url
        }
        guard let encoded = percentEncodedURLString(preparedValue),
              let url = URL(string: encoded),
              isHTTPURL(url) else {
            return nil
        }
        return url
    }

    private func isHTTPURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host?.isEmpty == false else {
            return false
        }
        return true
    }

    private func percentEncodedURLString(_ value: String) -> String? {
        let allowedScalars = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~:/?#[]@!$&'()*+,;=%")
        return value.addingPercentEncoding(withAllowedCharacters: allowedScalars)
    }

    private func urlStringByEncodingQuery(_ value: String, charset: String) -> String {
        guard let queryStart = value.firstIndex(of: "?") else {
            return value
        }
        let queryBodyStart = value.index(after: queryStart)
        let fragmentStart = value[queryBodyStart...].firstIndex(of: "#") ?? value.endIndex
        let query = String(value[queryBodyStart..<fragmentStart])
        let encodedQuery = percentEncodedQuery(query, charset: charset)
        return String(value[..<queryBodyStart]) + encodedQuery + String(value[fragmentStart...])
    }

    private func percentEncodedQuery(_ query: String, charset: String) -> String {
        var output = ""
        var index = query.startIndex
        while index < query.endIndex {
            let scalar = query[index]
            if scalar == "%",
               query.distance(from: index, to: query.endIndex) >= 3 {
                let firstHexIndex = query.index(after: index)
                let secondHexIndex = query.index(after: firstHexIndex)
                if isHexDigit(query[firstHexIndex]), isHexDigit(query[secondHexIndex]) {
                    output.append(scalar)
                    output.append(query[firstHexIndex])
                    output.append(query[secondHexIndex])
                    index = query.index(after: secondHexIndex)
                    continue
                }
            }
            if isAndroidQueryAllowedASCII(scalar) {
                output.append(scalar)
            } else {
                output.append(percentEncodedBytes(for: String(scalar), charset: charset))
            }
            index = query.index(after: index)
        }
        return output
    }

    private func isAndroidQueryAllowedASCII(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first,
              character.unicodeScalars.count == 1,
              scalar.value < 128 else {
            return false
        }
        return CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789!$&()*+,-./:;=?@_~")
            .contains(scalar)
    }

    private func isAndroidFormAllowedASCII(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first,
              character.unicodeScalars.count == 1,
              scalar.value < 128 else {
            return false
        }
        return CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789*-._")
            .contains(scalar)
    }

    private func isHexDigit(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first,
              character.unicodeScalars.count == 1 else {
            return false
        }
        return CharacterSet(charactersIn: "0123456789ABCDEFabcdef").contains(scalar)
    }

    private func percentEncodedBytes(for value: String, charset: String) -> String {
        SourceCharset.data(from: value, charset: charset)
            .map { String(format: "%%%02X", $0) }
            .joined()
    }

    public func sourceResponse(
        data: Data,
        response: HTTPURLResponse,
        fallbackCharset: String = "utf-8"
    ) -> SourceResponse {
        let headers = response.allHeaderFields.reduce(into: [String: String]()) { result, item in
            result[String(describing: item.key)] = String(describing: item.value)
        }
        let charset = response.textEncodingName
            ?? SourceCharset.charset(fromContentType: headers.firstHeaderValue(named: "Content-Type"))
            ?? fallbackCharset

        return SourceResponse(
            statusCode: response.statusCode,
            headers: headers,
            body: data,
            charset: charset
        )
    }

    private func urlSessionConfiguration() -> URLSessionConfiguration {
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.timeoutIntervalForRequest = configuration.timeoutIntervalForRequest
        sessionConfiguration.timeoutIntervalForResource = configuration.timeoutIntervalForResource
        sessionConfiguration.httpCookieStorage = nil
        sessionConfiguration.httpShouldSetCookies = false
        return sessionConfiguration
    }

    private func transportErrorMessage(_ error: Error, requestURL: String) -> String {
        if let urlError = error as? URLError, urlError.code == .unsupportedURL {
            return "unsupportedURL:\(requestURL)"
        }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorUnsupportedURL {
            return "unsupportedURL:\(requestURL)"
        }
        return error.localizedDescription
    }
}

private final class URLSessionResultBox: @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?
    private var response: URLResponse?
    private var error: Error?

    func store(data: Data?, response: URLResponse?, error: Error?) {
        lock.lock()
        self.data = data
        self.response = response
        self.error = error
        lock.unlock()
    }

    func snapshot() -> (data: Data?, response: URLResponse?, error: Error?) {
        lock.lock()
        let value = (data, response, error)
        lock.unlock()
        return value
    }
}

private extension Dictionary where Key == String, Value == String {
    func firstHeaderValue(named name: String) -> String? {
        first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}
