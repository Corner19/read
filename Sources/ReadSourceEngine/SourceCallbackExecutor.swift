import Foundation
import ReadCompatibility

public struct SourceCallbackExecutionResult: Codable, Equatable, Sendable {
    public var plan: SourceCallbackPlan
    public var value: JSONValue?
    public var errorMessage: String?

    public init(
        plan: SourceCallbackPlan,
        value: JSONValue? = nil,
        errorMessage: String? = nil
    ) {
        self.plan = plan
        self.value = value
        self.errorMessage = errorMessage
    }

    public var succeeded: Bool {
        errorMessage == nil
    }

    public var androidResultIsTrue: Bool {
        Self.androidIsTrue(value)
    }

    public static func androidIsTrue(_ value: JSONValue?, nullIsTrue: Bool = false) -> Bool {
        guard let value else {
            return nullIsTrue
        }

        switch value {
        case .object, .array:
            return true
        case .null:
            return nullIsTrue
        case .string, .number, .bool:
            guard let text = value.textValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty,
                  text != "null" else {
                return nullIsTrue
            }
            return text.range(
                of: #"^(?:false|no|not|0|0\.0)$"#,
                options: [.regularExpression, .caseInsensitive]
            ) == nil
        }
    }
}

public struct SourceCallbackExecutor: Sendable {
    public var sandbox: JavaScriptRuleSandbox

    public init(sandbox: JavaScriptRuleSandbox = JavaScriptRuleSandbox()) {
        self.sandbox = sandbox
    }

    @discardableResult
    public func execute(
        _ plan: SourceCallbackPlan,
        trace: inout SourceTrace
    ) -> SourceCallbackExecutionResult {
        let sourceID = traceSourceID(for: plan)
        do {
            let result = try sandbox.evaluateCallbackResult(
                script: plan.script,
                event: plan.event.rawValue,
                book: plan.book,
                chapter: plan.chapter,
                result: plan.result.map(JSONValue.string)
            )
            for log in result.logs {
                trace.recordDebug(sourceID: sourceID, message: log)
            }
            trace.recordDebug(
                sourceID: sourceID,
                message: "书源回调执行完成:\(plan.event.rawValue)",
                state: 1000
            )
            return SourceCallbackExecutionResult(plan: plan, value: result.value)
        } catch {
            let message = error.localizedDescription
            trace.recordDebug(
                sourceID: sourceID,
                message: "书源回调执行失败:\(plan.event.rawValue) \(message)",
                state: -1
            )
            return SourceCallbackExecutionResult(plan: plan, errorMessage: message)
        }
    }

    @discardableResult
    public func execute(
        _ plans: [SourceCallbackPlan],
        trace: inout SourceTrace
    ) -> [SourceCallbackExecutionResult] {
        plans.map { execute($0, trace: &trace) }
    }

    private func traceSourceID(for plan: SourceCallbackPlan) -> String {
        plan.sourceID.trimmedNilIfEmpty
            ?? plan.sourceName.trimmedNilIfEmpty
            ?? plan.event.rawValue
    }
}

private extension Optional where Wrapped == String {
    var trimmedNilIfEmpty: String? {
        guard let value = self?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }
}
