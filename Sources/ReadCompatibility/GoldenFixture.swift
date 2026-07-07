import Foundation

public enum GoldenFixtureKind: String, Codable, Equatable, Sendable {
    case source
    case web
    case settings
    case tts
    case replace
    case backup
}

public struct GoldenFixture: Codable, Equatable, Sendable {
    public var kind: GoldenFixtureKind
    public var input: JSONValue
    public var androidExpected: JSONValue

    public init(kind: GoldenFixtureKind, input: JSONValue, androidExpected: JSONValue) {
        self.kind = kind
        self.input = input
        self.androidExpected = androidExpected
    }
}

public typealias GoldenCaseRunner = @Sendable (GoldenFixture) throws -> DiffReport

public struct CompatibilityGoldenCase: Sendable {
    public var id: String
    public var fixture: GoldenFixture
    public var runner: GoldenCaseRunner

    public init(id: String, fixture: GoldenFixture, runner: @escaping GoldenCaseRunner) {
        self.id = id
        self.fixture = fixture
        self.runner = runner
    }
}

public struct CompatibilityGoldenResult: Codable, Equatable, Sendable {
    public var id: String
    public var kind: GoldenFixtureKind
    public var report: DiffReport

    public init(id: String, kind: GoldenFixtureKind, report: DiffReport) {
        self.id = id
        self.kind = kind
        self.report = report
    }

    public var passed: Bool {
        report.isEmpty
    }
}

public struct CompatibilityGoldenSummary: Codable, Equatable, Sendable {
    public var results: [CompatibilityGoldenResult]

    public init(results: [CompatibilityGoldenResult]) {
        self.results = results
    }

    public var passed: Bool {
        results.allSatisfy(\.passed)
    }

    public var report: DiffReport {
        DiffReport(entries: results.flatMap(\.report.entries))
    }
}

public struct CompatibilityGoldenSuite: Sendable {
    public init() {}

    public func run(_ cases: [CompatibilityGoldenCase]) -> CompatibilityGoldenSummary {
        let results = cases.map { testCase in
            let report: DiffReport
            do {
                report = try testCase.runner(testCase.fixture)
            } catch {
                report = DiffReport(entries: [
                    DiffEntry(
                        kind: diffKind(for: testCase.fixture.kind),
                        path: "\(testCase.id).error",
                        expected: "no error",
                        actual: String(describing: error)
                    )
                ])
            }

            return CompatibilityGoldenResult(
                id: testCase.id,
                kind: testCase.fixture.kind,
                report: report
            )
        }

        return CompatibilityGoldenSummary(results: results)
    }

    public func diff(expected: String, actual: String, kind: DiffKind, path: String = "$") -> DiffReport {
        guard expected != actual else {
            return DiffReport()
        }
        return DiffReport(entries: [
            DiffEntry(kind: kind, path: path, expected: expected, actual: actual)
        ])
    }

    public func diff(expected: JSONValue, actual: JSONValue, kind: DiffKind, path: String = "$") -> DiffReport {
        var report = DiffReport()
        diff(expected: expected, actual: actual, kind: kind, path: path, report: &report)
        return report
    }

    public func diffKind(for fixtureKind: GoldenFixtureKind) -> DiffKind {
        switch fixtureKind {
        case .source:
            return .field
        case .web:
            return .field
        case .settings:
            return .field
        case .tts:
            return .request
        case .replace:
            return .body
        case .backup:
            return .migration
        }
    }

    private func diff(
        expected: JSONValue,
        actual: JSONValue,
        kind: DiffKind,
        path: String,
        report: inout DiffReport
    ) {
        switch (expected, actual) {
        case (.object(let expectedObject), .object(let actualObject)):
            let keys = Set(expectedObject.keys).union(actualObject.keys).sorted()
            for key in keys {
                guard let expectedValue = expectedObject[key] else {
                    report.append(kind: kind, path: "\(path).\(key)", expected: "<missing>", actual: render(actualObject[key]))
                    continue
                }
                guard let actualValue = actualObject[key] else {
                    report.append(kind: kind, path: "\(path).\(key)", expected: render(expectedValue), actual: "<missing>")
                    continue
                }
                diff(expected: expectedValue, actual: actualValue, kind: kind, path: "\(path).\(key)", report: &report)
            }
        case (.array(let expectedArray), .array(let actualArray)):
            let count = max(expectedArray.count, actualArray.count)
            for index in 0..<count {
                guard index < expectedArray.count else {
                    report.append(kind: kind, path: "\(path)[\(index)]", expected: "<missing>", actual: render(actualArray[index]))
                    continue
                }
                guard index < actualArray.count else {
                    report.append(kind: kind, path: "\(path)[\(index)]", expected: render(expectedArray[index]), actual: "<missing>")
                    continue
                }
                diff(
                    expected: expectedArray[index],
                    actual: actualArray[index],
                    kind: kind,
                    path: "\(path)[\(index)]",
                    report: &report
                )
            }
        default:
            if expected != actual {
                report.append(kind: kind, path: path, expected: render(expected), actual: render(actual))
            }
        }
    }

    private func render(_ value: JSONValue?) -> String {
        guard let value else {
            return "<missing>"
        }

        if let data = try? RoundTrip.encodeValue(value),
           let text = String(data: data, encoding: .utf8) {
            return text
        }

        return String(describing: value)
    }
}
