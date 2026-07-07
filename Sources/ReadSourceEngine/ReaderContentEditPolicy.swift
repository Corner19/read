import Foundation

public struct ReaderContentEditClosePlan: Equatable, Sendable {
    public var savesTitle: Bool
    public var savesContent: Bool

    public init(savesTitle: Bool, savesContent: Bool) {
        self.savesTitle = savesTitle
        self.savesContent = savesContent
    }

    public var savesAnything: Bool {
        savesTitle || savesContent
    }
}

public struct ReaderContentEditClosePolicy: Sendable {
    public init() {}

    public func plan(
        draftTitle: String,
        currentTitle: String,
        draftContent: String,
        currentContent: String,
        canSaveTitle: Bool,
        canSaveContent: Bool,
        isResetting: Bool = false
    ) -> ReaderContentEditClosePlan {
        guard !isResetting else {
            return ReaderContentEditClosePlan(savesTitle: false, savesContent: false)
        }
        let normalizedDraftTitle = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedCurrentTitle = currentTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return ReaderContentEditClosePlan(
            savesTitle: canSaveTitle
                && !normalizedDraftTitle.isEmpty
                && normalizedDraftTitle != normalizedCurrentTitle,
            savesContent: canSaveContent && draftContent != currentContent
        )
    }
}
