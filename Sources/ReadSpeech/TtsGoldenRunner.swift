import Foundation
import ReadCompatibility

public struct TtsGoldenRunner: Sendable {
    public init() {}

    public func run(config: TtsEngineConfig, fixture: GoldenFixture) -> DiffReport {
        guard
            fixture.kind == .tts,
            let input = fixture.input.objectValue,
            let expected = fixture.androidExpected.objectValue
        else {
            return DiffReport(entries: [
                DiffEntry(kind: .request, path: "$", expected: "tts fixture", actual: "invalid fixture")
            ])
        }

        let embeddedConfig = input["config"]?.objectValue.map(TtsEngineConfig.init(raw:))
        let requestInput = input["request"]?.objectValue ?? input
        let request = (embeddedConfig ?? config).renderRequest(
            text: requestInput["text"]?.textValue ?? "",
            voice: requestInput["voice"]?.textValue,
            speed: requestInput["speed"]?.numberValue,
            pitch: requestInput["pitch"]?.numberValue,
            volume: requestInput["volume"]?.numberValue
        )
        return diff(expected: expected, actual: request)
    }

    public func normalizedRequest(config: TtsEngineConfig, text: String, voice: String? = nil) -> TtsRequest {
        config.renderRequest(text: text, voice: voice)
    }

    public func diff(expected: [String: JSONValue], actual: TtsRequest) -> DiffReport {
        var report = DiffReport()
        compare(expected["method"]?.textValue, actual.method, path: "$.method", report: &report)
        compare(expected["url"]?.textValue, actual.url, path: "$.url", report: &report)
        compare(expected["body"]?.textValue, actual.body ?? "", path: "$.body", report: &report)
        if expected["charset"] != nil {
            compare(expected["charset"]?.textValue, actual.charset, path: "$.charset", report: &report)
        }

        let expectedHeaders = expected["headers"]?.objectValue ?? [:]
        for key in expectedHeaders.keys.sorted() {
            compare(expectedHeaders[key]?.textValue, actual.headers[key] ?? "", path: "$.headers.\(key)", report: &report)
        }
        for key in actual.headers.keys.sorted() where expectedHeaders[key] == nil {
            report.append(kind: .request, path: "$.headers.\(key)", expected: "", actual: actual.headers[key] ?? "")
        }
        return report
    }

    private func compare(_ expected: String?, _ actual: String, path: String, report: inout DiffReport) {
        guard let expected, expected != actual else {
            return
        }
        report.append(kind: .request, path: path, expected: expected, actual: actual)
    }
}

public struct TtsMockServer: Sendable {
    public private(set) var capturedRequests: [TtsRequest]
    public var responseBody: Data

    public init(responseBody: Data = Data()) {
        self.capturedRequests = []
        self.responseBody = responseBody
    }

    public mutating func send(_ request: TtsRequest) -> Data {
        capturedRequests.append(request)
        return responseBody
    }
}
