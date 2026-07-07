import Foundation
import ReadCompatibility
import ReadSourceEngine

public enum ReaderBookPageAnimation: Int, CaseIterable, Codable, Equatable, Identifiable, Sendable {
    case followDefault = -1
    case cover = 0
    case slide = 1
    case simulation = 2
    case scroll = 3
    case none = 4

    public var id: Int { rawValue }

    public init(readConfig: JSONValue?) {
        self = Self.value(from: readConfig) ?? .followDefault
    }

    public init(book: ShelfBook) {
        if let value = Self.value(from: book.readConfig) {
            self = value
            return
        }
        self = Self.value(from: book.rawAndroidJSON?.objectValue?["readConfig"]) ?? .followDefault
    }

    public init(interactionSettings: ReaderInteractionSettings) {
        if interactionSettings.mode == .verticalScroll {
            self = .scroll
            return
        }
        switch interactionSettings.turnStyle {
        case .cover:
            self = .cover
        case .slide:
            self = .slide
        case .simulation:
            self = .simulation
        case .none:
            self = .none
        }
    }

    public var isBookOverride: Bool {
        self != .followDefault
    }

    public var resolvedDefault: ReaderBookPageAnimation {
        self == .followDefault ? .simulation : self
    }

    public func effectiveAnimation(default defaultAnimation: ReaderBookPageAnimation) -> ReaderBookPageAnimation {
        self == .followDefault ? defaultAnimation.resolvedDefault : self
    }

    public func effectiveSettings(default settings: ReaderInteractionSettings) -> ReaderInteractionSettings {
        self == .followDefault ? settings : effectiveResolvedSettings(default: settings)
    }

    public func applying(to readConfig: JSONValue?) -> JSONValue {
        var object = readConfig?.objectValue ?? [:]
        object["pageAnim"] = .number(Double(rawValue))
        return .object(object)
    }

    public func applying(toRawAndroidJSON rawAndroidJSON: JSONValue?) -> JSONValue? {
        guard var raw = rawAndroidJSON?.objectValue else {
            return rawAndroidJSON
        }
        var readConfig = raw["readConfig"]?.objectValue ?? [:]
        readConfig["pageAnim"] = .number(Double(rawValue))
        raw["readConfig"] = .object(readConfig)
        return .object(raw)
    }

    private func effectiveResolvedSettings(default settings: ReaderInteractionSettings) -> ReaderInteractionSettings {
        var next = settings
        switch self {
        case .followDefault:
            return settings
        case .cover:
            next.mode = .paged
            next.turnStyle = .cover
        case .slide:
            next.mode = .paged
            next.turnStyle = .slide
        case .simulation:
            next.mode = .paged
            next.turnStyle = .simulation
        case .scroll:
            next.mode = .verticalScroll
            next.turnStyle = .simulation
        case .none:
            next.mode = .paged
            next.turnStyle = .none
        }
        return next
    }

    private static func value(from readConfig: JSONValue?) -> ReaderBookPageAnimation? {
        guard let rawValue = intValue(readConfig?.objectValue?["pageAnim"]) else {
            return nil
        }
        return ReaderBookPageAnimation(rawValue: rawValue) ?? .followDefault
    }

    private static func intValue(_ value: JSONValue?) -> Int? {
        if let number = value?.numberValue {
            return Int(number)
        }
        if let text = value?.textValue?.trimmingCharacters(in: .whitespacesAndNewlines) {
            return Int(text)
        }
        return nil
    }
}
