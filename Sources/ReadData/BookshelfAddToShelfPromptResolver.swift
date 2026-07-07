import Foundation
import ReadCompatibility

public enum BookshelfAddToShelfExitSurface: String, Codable, Equatable, Sendable {
    case textReader
    case audioReader
    case mangaReader
}

public struct BookshelfAddToShelfPromptPlan: Equatable, Sendable {
    public var shouldPrompt: Bool
    public var shouldRemoveTemporaryBookOnDecline: Bool
    public var shouldCallEndReadCallbackOnClose: Bool
    public var shouldCallAddBookShelfCallbackOnConfirm: Bool
    public var title: String?
    public var message: String?

    public init(
        shouldPrompt: Bool,
        shouldRemoveTemporaryBookOnDecline: Bool,
        shouldCallEndReadCallbackOnClose: Bool,
        shouldCallAddBookShelfCallbackOnConfirm: Bool,
        title: String? = nil,
        message: String? = nil
    ) {
        self.shouldPrompt = shouldPrompt
        self.shouldRemoveTemporaryBookOnDecline = shouldRemoveTemporaryBookOnDecline
        self.shouldCallEndReadCallbackOnClose = shouldCallEndReadCallbackOnClose
        self.shouldCallAddBookShelfCallbackOnConfirm = shouldCallAddBookShelfCallbackOnConfirm
        self.title = title
        self.message = message
    }
}

public struct BookshelfAddToShelfPromptResolver: Sendable {
    public static let androidNotShelfTypeMask = 1024

    public init() {}

    public func exitPlan(
        book: ShelfBook,
        showAddToShelfAlert: Bool,
        surface: BookshelfAddToShelfExitSurface = .textReader
    ) -> BookshelfAddToShelfPromptPlan {
        exitPlan(
            bookTitle: book.title,
            isInBookshelf: isInBookshelf(book),
            showAddToShelfAlert: showAddToShelfAlert,
            surface: surface
        )
    }

    public func exitPlan(
        bookTitle: String,
        isInBookshelf: Bool,
        showAddToShelfAlert: Bool,
        surface: BookshelfAddToShelfExitSurface = .textReader
    ) -> BookshelfAddToShelfPromptPlan {
        let callsEndRead = surface != .mangaReader
        guard !isInBookshelf else {
            return BookshelfAddToShelfPromptPlan(
                shouldPrompt: false,
                shouldRemoveTemporaryBookOnDecline: false,
                shouldCallEndReadCallbackOnClose: callsEndRead,
                shouldCallAddBookShelfCallbackOnConfirm: false
            )
        }
        guard showAddToShelfAlert else {
            return BookshelfAddToShelfPromptPlan(
                shouldPrompt: false,
                shouldRemoveTemporaryBookOnDecline: true,
                shouldCallEndReadCallbackOnClose: callsEndRead,
                shouldCallAddBookShelfCallbackOnConfirm: false
            )
        }
        return BookshelfAddToShelfPromptPlan(
            shouldPrompt: true,
            shouldRemoveTemporaryBookOnDecline: true,
            shouldCallEndReadCallbackOnClose: callsEndRead,
            shouldCallAddBookShelfCallbackOnConfirm: true,
            title: "放入书架",
            message: "是否将《\(bookTitle)》放入书架？"
        )
    }

    public func isInBookshelf(_ book: ShelfBook) -> Bool {
        !hasNotShelfFlag(book)
    }

    public func hasNotShelfFlag(_ book: ShelfBook) -> Bool {
        guard let type = androidTypeValue(in: book.rawAndroidJSON) else {
            return false
        }
        return type & Self.androidNotShelfTypeMask != 0
    }

    public func bookByConfirmingAddToShelf(_ book: ShelfBook) -> ShelfBook {
        var updated = book
        guard var raw = updated.rawAndroidJSON?.objectValue,
              let type = androidTypeValue(in: updated.rawAndroidJSON),
              type & Self.androidNotShelfTypeMask != 0 else {
            return updated
        }
        raw["type"] = .number(Double(type & ~Self.androidNotShelfTypeMask))
        updated.rawAndroidJSON = .object(raw)
        return updated
    }

    private func androidTypeValue(in rawAndroidJSON: JSONValue?) -> Int? {
        guard let value = rawAndroidJSON?.objectValue?["type"] else {
            return nil
        }
        if let number = value.numberValue {
            return Int(number)
        }
        guard let text = value.textValue?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return nil
        }
        return Int(text)
    }
}
