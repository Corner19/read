import Foundation
import ReadSourceEngine

public struct KeyboardAssistResolution: Codable, Equatable, Sendable {
    public var assistID: String
    public var type: Int
    public var key: String
    public var value: String?
    public var serialNumber: Int
    public var action: ReaderNavigationAction

    public init(
        assistID: String,
        type: Int,
        key: String,
        value: String?,
        serialNumber: Int,
        action: ReaderNavigationAction
    ) {
        self.assistID = assistID
        self.type = type
        self.key = key
        self.value = value
        self.serialNumber = serialNumber
        self.action = action
    }
}

public struct KeyboardAssistResolver: Sendable {
    public init() {}

    public func resolution(
        forKey key: String,
        type: Int? = nil,
        assists: [KeyboardAssistEnvelope]
    ) -> KeyboardAssistResolution? {
        let inputKey = normalizedKey(key)
        for assist in orderedAssists(assists) {
            guard assist.isEnabled else {
                continue
            }
            guard type.map({ $0 == assist.type }) ?? true else {
                continue
            }
            guard normalizedKey(assist.key ?? "") == inputKey else {
                continue
            }

            let action = action(for: assist, fallbackKey: key)
            guard action != .none else {
                continue
            }

            return KeyboardAssistResolution(
                assistID: assist.id,
                type: assist.type,
                key: assist.key ?? key,
                value: assist.value,
                serialNumber: assist.serialNumber,
                action: action
            )
        }
        return nil
    }

    public func action(
        forKey key: String,
        type: Int? = nil,
        assists: [KeyboardAssistEnvelope]
    ) -> ReaderNavigationAction {
        resolution(forKey: key, type: type, assists: assists)?.action ?? .none
    }

    public func orderedAssists(_ assists: [KeyboardAssistEnvelope]) -> [KeyboardAssistEnvelope] {
        assists.sorted { lhs, rhs in
            if lhs.type != rhs.type {
                return lhs.type < rhs.type
            }
            if lhs.serialNumber != rhs.serialNumber {
                return lhs.serialNumber < rhs.serialNumber
            }
            return lhs.id < rhs.id
        }
    }

    private func action(
        for assist: KeyboardAssistEnvelope,
        fallbackKey: String
    ) -> ReaderNavigationAction {
        if let action = action(forValue: assist.value) {
            return action
        }
        if assist.value == nil {
            return action(forKeyFallback: fallbackKey)
        }
        return .none
    }

    private func action(forValue value: String?) -> ReaderNavigationAction? {
        guard let value else {
            return nil
        }
        switch normalizedActionToken(value) {
        case "previouspage", "previous", "prev", "back", "left", "arrowleft", "pageup",
             "lastpage", "prepage", "上一页", "上页", "前一页":
            return .previousPage
        case "nextpage", "next", "forward", "right", "arrowright", "pagedown",
             "下一页", "下页", "后一页":
            return .nextPage
        case "togglecontrols", "toggle", "controls", "menu", "center", "enter", "ok",
             "菜单", "控制", "显示菜单":
            return .toggleControls
        case "none", "noop", "disabled", "无":
            return ReaderNavigationAction.none
        default:
            return nil
        }
    }

    private func action(forKeyFallback key: String) -> ReaderNavigationAction {
        switch normalizedKey(key) {
        case "arrowleft", "left", "pageup":
            return .previousPage
        case "arrowright", "right", "pagedown", "space":
            return .nextPage
        case "enter", "return", "escape", "esc":
            return .toggleControls
        default:
            return .none
        }
    }

    private func normalizedKey(_ key: String) -> String {
        key
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "")
    }

    private func normalizedActionToken(_ value: String) -> String {
        normalizedKey(value)
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: "reader", with: "")
            .replacingOccurrences(of: "action", with: "")
    }
}
