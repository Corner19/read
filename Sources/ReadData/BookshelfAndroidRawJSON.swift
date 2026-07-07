import Foundation
import ReadCompatibility
import ReadSourceEngine

enum BookshelfAndroidRawJSON {
    static let androidUpdateErrorTypeMask = 16

    static func tocURL(from rawAndroidJSON: JSONValue?) -> String? {
        guard let object = rawAndroidJSON?.objectValue else {
            return nil
        }
        for key in ["tocUrl", "tocURL", "tocurl"] {
            if let value = object[key]?.textValue?.trimmingCharacters(in: .whitespacesAndNewlines),
               !value.isEmpty {
                return value
            }
        }
        return nil
    }

    static func applyingIdentity(
        to rawAndroidJSON: JSONValue?,
        title: String,
        bookURL: String?,
        sourceID: String?,
        sourceName: String?,
        tocURL: String?,
        clearingUpdateError: Bool = false
    ) -> JSONValue? {
        guard rawAndroidJSON?.objectValue != nil || trimmed(tocURL) != nil else {
            return rawAndroidJSON
        }
        var object = rawAndroidJSON?.objectValue ?? [:]
        object["name"] = .string(title)
        setOptionalString(&object, key: "bookUrl", value: bookURL)
        setOptionalString(&object, key: "origin", value: sourceID)
        setOptionalString(&object, key: "originName", value: sourceName)

        for key in ["tocUrl", "tocURL", "tocurl"] {
            object.removeValue(forKey: key)
        }
        if let tocURL = trimmed(tocURL) {
            object["tocUrl"] = .string(tocURL)
        }
        if clearingUpdateError {
            clearAndroidUpdateError(in: &object)
        }
        return object.isEmpty ? nil : .object(object)
    }

    static func applyingIdentity(
        to rawAndroidJSON: JSONValue?,
        pointer: SourceSwitchPointer,
        fallbackTitle: String,
        clearingUpdateError: Bool = false
    ) -> JSONValue? {
        applyingIdentity(
            to: rawAndroidJSON,
            title: trimmed(pointer.bookTitle) ?? fallbackTitle,
            bookURL: pointer.bookURL,
            sourceID: pointer.sourceID,
            sourceName: pointer.sourceName,
            tocURL: pointer.tocURL,
            clearingUpdateError: clearingUpdateError
        )
    }

    private static func setOptionalString(
        _ object: inout [String: JSONValue],
        key: String,
        value: String?
    ) {
        guard let value = trimmed(value) else {
            object.removeValue(forKey: key)
            return
        }
        object[key] = .string(value)
    }

    private static func trimmed(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }

    private static func clearAndroidUpdateError(in object: inout [String: JSONValue]) {
        guard let type = androidTypeValue(object["type"]),
              type & androidUpdateErrorTypeMask != 0 else {
            return
        }
        object["type"] = .number(Double(type & ~androidUpdateErrorTypeMask))
    }

    private static func androidTypeValue(_ value: JSONValue?) -> Int? {
        if let number = value?.numberValue {
            return Int(number)
        }
        guard let text = value?.textValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty,
              let number = Int(text) else {
            return nil
        }
        return number
    }
}
