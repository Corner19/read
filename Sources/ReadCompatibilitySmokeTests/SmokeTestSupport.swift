import Foundation
import CoreFoundation
import ReadCompatibility
import ReadSourceEngine
import ReadSpeech
import ReadPurify
import ReadData
import ReadShareImport
import ReadUI
import ReadAppShell
import ZIPFoundation

enum SmokeTestError: Error, CustomStringConvertible {
    case failed(String)

    var description: String {
        switch self {
        case .failed(let message):
            return message
        }
    }
}

enum SmokeSourceTransportError: Error, Equatable, Sendable {
    case network
}

enum SmokeSourceTransportStep: Sendable {
    case response(SourceResponse)
    case error(SmokeSourceTransportError)
}

struct SequencedSourceTransport: SourceTransport {
    var steps: [SmokeSourceTransportStep]
    private(set) var capturedRequests: [SourceRequest]

    init(steps: [SmokeSourceTransportStep], capturedRequests: [SourceRequest] = []) {
        self.steps = steps
        self.capturedRequests = capturedRequests
    }

    mutating func send(_ request: SourceRequest) throws -> SourceResponse {
        capturedRequests.append(request)
        guard !steps.isEmpty else {
            return SourceResponse(statusCode: 404, bodyString: "{}")
        }

        switch steps.removeFirst() {
        case .response(let response):
            return response
        case .error(let error):
            throw error
        }
    }
}

struct SmokeBookSourceDomainProbe: BookSourceDomainProbing {
    var reachableURLs: Set<String>

    init(reachableURLs: Set<String>) {
        self.reachableURLs = reachableURLs
    }

    func isReachable(sourceURL: String, timeoutMilliseconds: Int) -> Bool {
        reachableURLs.contains(sourceURL)
    }
}

func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() {
        throw SmokeTestError.failed(message)
    }
}

func expectValue<T>(_ value: T?, _ message: String) throws -> T {
    guard let value else {
        throw SmokeTestError.failed(message)
    }
    return value
}

func fixtureData(_ name: String, subdirectory: String = "Fixtures") throws -> Data {
    guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: subdirectory) else {
        throw SmokeTestError.failed("Missing fixture: \(name).json")
    }
    return try Data(contentsOf: url)
}

func temporaryDatabasePath() -> String {
    FileManager.default
        .temporaryDirectory
        .appendingPathComponent("read-compatibility-\(UUID().uuidString).sqlite")
        .path
}

func removeTemporaryDatabase(path: String) {
    let fileManager = FileManager.default
    try? fileManager.removeItem(atPath: path)
    try? fileManager.removeItem(atPath: "\(path)-wal")
    try? fileManager.removeItem(atPath: "\(path)-shm")
}

func waitForSmokeAsync<T>(
    _ operation: @escaping @Sendable () async throws -> T
) throws -> T {
    let semaphore = DispatchSemaphore(value: 0)
    let box = SmokeAsyncResultBox<T>()
    Task {
        do {
            box.set(.success(try await operation()))
        } catch {
            box.set(.failure(error))
        }
        semaphore.signal()
    }
    semaphore.wait()
    guard let result = box.value else {
        throw SmokeTestError.failed("Missing async smoke result")
    }
    return try result.get()
}

final class SmokeAsyncResultBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Result<T, Error>?

    var value: Result<T, Error>? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func set(_ result: Result<T, Error>) {
        lock.lock()
        stored = result
        lock.unlock()
    }
}

final class SmokeURLProtocolState: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    func withHandler<T>(
        _ handler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data),
        run: () throws -> T
    ) rethrows -> T {
        lock.lock()
        self.handler = handler
        lock.unlock()
        defer {
            lock.lock()
            self.handler = nil
            lock.unlock()
        }
        return try run()
    }

    func handle(_ request: URLRequest) throws -> (HTTPURLResponse, Data) {
        lock.lock()
        let currentHandler = handler
        lock.unlock()

        guard let currentHandler else {
            throw SmokeTestError.failed("Missing SmokeURLProtocol handler")
        }
        return try currentHandler(request)
    }
}

final class SmokeURLProtocol: URLProtocol {
    private static let state = SmokeURLProtocolState()

    static func withHandler<T>(
        _ handler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data),
        run: () throws -> T
    ) rethrows -> T {
        try state.withHandler(handler, run: run)
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        do {
            let (response, data) = try Self.state.handle(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class SmokeCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    @discardableResult
    func increment() -> Int {
        lock.lock()
        count += 1
        let value = count
        lock.unlock()
        return value
    }
}

struct SmokeRemoteResourceFetcher: LocalBookRemoteResourceFetching {
    var responses: [String: LocalBookRemoteResourceFetchResult]

    func fetch(_ resource: LocalBookRemoteResource) throws -> LocalBookRemoteResourceFetchResult {
        guard let response = responses[resource.url] else {
            throw SmokeTestError.failed("Missing remote resource fixture")
        }
        return response
    }
}
