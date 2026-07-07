import Foundation
import ReadSourceEngine

public struct ReaderSearchRestoreCoordinator: Codable, Equatable, Sendable {
    public private(set) var snapshot: ReaderPositionSnapshot?

    public init(snapshot: ReaderPositionSnapshot? = nil) {
        self.snapshot = snapshot
    }

    public var canRestore: Bool {
        snapshot != nil
    }

    public mutating func saveStartPositionIfNeeded(_ newSnapshot: ReaderPositionSnapshot) {
        guard snapshot == nil else {
            return
        }
        snapshot = newSnapshot
    }

    public mutating func restore() -> ReaderPositionSnapshot? {
        let saved = snapshot
        snapshot = nil
        return saved
    }

    public mutating func discard() {
        snapshot = nil
    }
}
