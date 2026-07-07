import Foundation

public enum ParityStatus: String, Codable, Equatable, Sendable {
    case notStarted = "Not Started"
    case implemented = "Implemented"
    case equivalent = "Equivalent"
    case blocked = "Blocked"
    case needsReview = "Needs Review"
}

public struct CompatibilityState: Codable, Equatable, Sendable {
    public var formatCompatible: Bool
    public var behaviorCompatible: Bool
    public var roundTripCompatible: Bool

    public init(
        formatCompatible: Bool = false,
        behaviorCompatible: Bool = false,
        roundTripCompatible: Bool = false
    ) {
        self.formatCompatible = formatCompatible
        self.behaviorCompatible = behaviorCompatible
        self.roundTripCompatible = roundTripCompatible
    }
}

public struct ParityItem: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var androidFeature: String
    public var iosRequirement: String
    public var status: ParityStatus
    public var compatibility: CompatibilityState
    public var validation: String
    public var blockedReason: String?

    public init(
        id: String,
        androidFeature: String,
        iosRequirement: String,
        status: ParityStatus = .notStarted,
        compatibility: CompatibilityState = CompatibilityState(),
        validation: String,
        blockedReason: String? = nil
    ) {
        self.id = id
        self.androidFeature = androidFeature
        self.iosRequirement = iosRequirement
        self.status = status
        self.compatibility = compatibility
        self.validation = validation
        self.blockedReason = blockedReason
    }
}

