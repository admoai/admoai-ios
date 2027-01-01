import AdMoai
import Foundation

// The `request` keys of the shared scenario manifest (@admoai/sdk-scenarios) this runner
// executes, as pure functions shared by the live runner (`journey-e2e`) and `swift test`.
//
// A key the runner does not execute must fail its scenario, never be dropped: the Decodable
// request model ignores keys it has no field for, and a scenario whose request was silently
// trimmed would report green for a request it never sent.

public enum ManifestSchemaVersions {
    /// The manifest `schemaVersion`s this runner executes. 11 only lets `interactiveExperience` omit
    /// `prefillAttributeKeys`; 12 adds the `slideChange` step of `slideTracking`; 13 adds
    /// the declared type `save_to_wallet`; 14 adds `request.acceptLanguage` and
    /// `expect.creative.metadata.language`.
    public static let supported: Set<Int> = [10, 11, 12, 13, 14]
}

public enum ManifestRequestKeys {
    /// Every top-level key of `request` this runner executes.
    public static let request: Set<String> = [
        "placements", "custom", "session", "journeyOpt", "apiVersion", "distance", "device",
        "interactiveExperience", "acceptLanguage",
    ]

    /// Every key of `request.device`: the app's manual device configuration.
    public static let device: Set<String> = ["carrier", "category"]

    /// Every key of `request.interactiveExperience`: the app's Lead Generation opt-in and, from
    /// schemaVersion 10, `supportedTypes`, the experience types the app declared.
    public static let interactiveExperience: Set<String> = ["supported", "availableAttributeKeys", "supportedTypes"]

    /// The `supportedTypes` values this runner declares through the SDK's per-type API.
    public static let experienceTypes: Set<String> = ["lead_generation", "preference_collector", "save_to_wallet"]

    /// Every value `request.device.category` may take (`DeviceCategory`'s raw values).
    public static let deviceCategories: Set<String> = ["phone", "tablet", "other"]

    /// Why this runner cannot send `request.acceptLanguage`, or nil when it can. The value is a
    /// language code ("fr", "pt-BR"), set as the SDK's own `defaultLanguage` for the request so it
    /// goes out as `Accept-Language` through the SDK. There is no "send none" value: an iOS app that
    /// sets no language sends the system's languages, not none, so that case has no single outcome
    /// across the SDKs and lives in the hand-written suites (adhub#10042).
    public static func acceptLanguageRefusal(in request: [String: Any]) -> String? {
        guard let value = request["acceptLanguage"] else { return nil }
        guard let code = value as? String,
              code.range(of: "^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*$", options: .regularExpression) != nil
        else {
            return "acceptLanguage must be a language code such as \"fr\" or \"pt-BR\" (got \(value)); "
                + "this runner cannot send a request with no language (adhub#10042)"
        }
        return nil
    }

    /// Keys of `request` this runner does not execute. Non-empty means the scenario is refused.
    public static func unknownRequestKeys(in request: [String: Any]) -> [String] {
        request.keys.filter { !Self.request.contains($0) }.sorted()
    }

    /// Keys of `request.device` this runner does not execute.
    public static func unknownDeviceKeys(in device: [String: Any]) -> [String] {
        device.keys.filter { !Self.device.contains($0) }.sorted()
    }

    /// Keys of `request.interactiveExperience` this runner does not execute.
    public static func unknownInteractiveExperienceKeys(in block: [String: Any]) -> [String] {
        block.keys.filter { !interactiveExperience.contains($0) }.sorted()
    }

    /// Why this runner cannot execute `request.interactiveExperience`, or nil when it can.
    /// `supported: true` goes through the SDK's opt-in API; `supported: false` is an app that never
    /// opted in, so the runner does not call it and the built request carries nothing. Only
    /// `StandardAttributeKey` names exist. Refused, never trimmed.
    public static func interactiveExperienceRefusal(in block: [String: Any]) -> String? {
        guard block["supported"] is Bool else {
            return "interactiveExperience.supported must be true or false"
        }
        let keys = block["availableAttributeKeys"] as? [Any] ?? []
        let unknown = keys.filter { ($0 as? String).flatMap(StandardAttributeKey.init(rawValue:)) == nil }
        guard unknown.isEmpty else {
            return "interactiveExperience.availableAttributeKeys has keys that are not a StandardAttributeKey: \(unknown)"
        }
        // `supportedTypes` is declared through the SDK's per-type API, which can only declare a
        // non-empty set of distinct known types.
        if block.keys.contains("supportedTypes") {
            guard let types = block["supportedTypes"] as? [String], !types.isEmpty,
                  Set(types).count == types.count, Set(types).isSubset(of: experienceTypes)
            else {
                return "interactiveExperience.supportedTypes must be a non-empty list of distinct known types \(experienceTypes.sorted())"
            }
        }
        return nil
    }
}

/// `request.custom[].value`: a string, or a list of strings (`publisher_segments`).
public enum ManifestCustomValue: Decodable, Equatable {
    case string(String)
    case strings([String])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let values = try? container.decode([String].self) {
            self = .strings(values)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "request.custom[].value must be a string or a list of strings"
            )
        }
    }
}

/// `request.acceptLanguage` as the typed manifest model reads it: the string, or nil for any other
/// JSON value. A value of the wrong type (`["fr"]`, `3`) must not fail the decoding of the whole
/// manifest, which would report one MANIFEST failure and run no scenario at all: the raw check,
/// `ManifestRequestKeys.acceptLanguageRefusal`, refuses it inside the scenario that names it.
public struct ManifestLanguage: Decodable, Equatable {
    public let code: String?

    public init(from decoder: Decoder) throws {
        code = try? decoder.singleValueContainer().decode(String.self)
    }
}
