import Foundation
import ReadCompatibility

public struct ComplianceNotice: Codable, Equatable, Sendable {
    public static let currentVersion = "2026-07-04"

    public var version: String
    public var acceptedAt: String
    public var acceptedLocale: String

    public init(
        version: String = ComplianceNotice.currentVersion,
        acceptedAt: String = ISO8601DateFormatter().string(from: Date()),
        acceptedLocale: String = Locale.current.identifier
    ) {
        self.version = version
        self.acceptedAt = acceptedAt
        self.acceptedLocale = acceptedLocale
    }
}

public extension CompatibilityRepository {
    func complianceNotice(settingsID: String = "default") throws -> ComplianceNotice? {
        guard let raw = try appSettings(id: settingsID)?.raw[Self.complianceNoticeKey],
              let data = try? RoundTrip.encodeValue(raw)
        else {
            return nil
        }
        return try? JSONDecoder().decode(ComplianceNotice.self, from: data)
    }

    func hasAcceptedComplianceNotice(
        version: String = ComplianceNotice.currentVersion,
        settingsID: String = "default"
    ) throws -> Bool {
        try complianceNotice(settingsID: settingsID)?.version == version
    }

    @discardableResult
    func acceptComplianceNotice(
        _ notice: ComplianceNotice = ComplianceNotice(),
        settingsID: String = "default"
    ) throws -> ComplianceNotice {
        var settings = try appSettings(id: settingsID) ?? AppSettingsEnvelope.defaultEnvelope(id: settingsID)
        settings.raw[Self.complianceNoticeKey] = try RoundTrip.decodeValue(Self.encode(notice))
        settings.raw["privacy.disclaimerAccepted"] = .bool(true)
        settings.raw["privacy.disclaimerAcceptedAt"] = .string(notice.acceptedAt)
        _ = try saveAppSettings(settings)
        return notice
    }

    private static var complianceNoticeKey: String {
        "complianceNotice"
    }

    private static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }
}
