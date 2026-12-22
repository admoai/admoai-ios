import Foundation

// MARK: - Type

/// The kind of form a creative opens, and the experience types an app declares it can show.
///
/// An open type, not an enum: a type added later is a new constant, never a new case, so a
/// `switch` over it in app code keeps compiling. Compare with the constants; any other value is a
/// type this SDK version does not know.
public struct FormExperienceType: RawRepresentable, Hashable, Sendable, Codable, CustomStringConvertible {
    /// The type's name on the wire (`lead_generation`, `preference_collector`).
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// A Lead Generation form.
    public static let leadGeneration = FormExperienceType(rawValue: "lead_generation")
    /// A survey (Preference Collector).
    public static let preferenceCollector = FormExperienceType(rawValue: "preference_collector")

    /// A Save to Wallet ad. Declared by the app like the types above, but never a form: the ad is an
    /// ordinary creative, and the app opens its `destination_url` in the system browser.
    public static let saveToWallet = FormExperienceType(rawValue: "save_to_wallet")

    /// The types of form this SDK version can open.
    static let known: Set<FormExperienceType> = [.leadGeneration, .preferenceCollector]

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public var description: String {
        rawValue
    }
}

// MARK: - Descriptor

/// A prepared form instance a creative opens when tapped: a Lead Generation form or a survey.
///
/// The general descriptor of any form this SDK can open. It is present on every creative that
/// carries a usable descriptor of a type this SDK knows, whether or not the app declared that type;
/// ``Creative/formExperience`` is `nil` when the creative carries none, or one
/// that is malformed or of an unknown type.
///
/// ``InteractiveExperience`` is unchanged by it: through that enum a survey still reads as
/// ``InteractiveExperience/unsupported(type:)``.
public struct FormExperience: Equatable {
    public let type: FormExperienceType
    public let formId: String
    public let preparedVersionId: String
    public let formInstanceId: String
    public let expiresAt: Date
    /// Never public: the form is opened by the SDK, not by the app. Not a secret, so it is printed.
    let launchUrl: URL
    /// Lead Generation only; always empty for a survey, which asks the app for no values.
    let prefillAttributeKeys: [StandardAttributeKey]
    /// Never public and never printed: it authorises opening this form instance.
    let preparationToken: String
    /// See ``LeadGenerationExperience``: the deadline on the device's monotonic clock. Not part of
    /// the descriptor's identity.
    var deadlineMonotonicNs: UInt64?
    /// The pair of the ad answer that carried this form. Not part of the descriptor's identity.
    var timingTag = DecisionTimingTag(nil)

    public static func == (lhs: FormExperience, rhs: FormExperience) -> Bool {
        lhs.type == rhs.type
            && lhs.formId == rhs.formId
            && lhs.preparedVersionId == rhs.preparedVersionId
            && lhs.formInstanceId == rhs.formInstanceId
            && lhs.launchUrl == rhs.launchUrl
            && lhs.expiresAt == rhs.expiresAt
            && lhs.prefillAttributeKeys == rhs.prefillAttributeKeys
            && lhs.preparationToken == rhs.preparationToken
    }

    /// The URL the SDK opens the form at, for scenario runners that assert it is well formed.
    /// Never call it in an app: the form is opened by the SDK, not by the app.
    @_spi(Testing)
    public var launchUrlForTesting: URL {
        launchUrl
    }
}

// MARK: - From the Lead Generation descriptor

extension FormExperience {
    /// The general descriptor of a Lead Generation form, so one controller drives every type.
    init(lead: LeadGenerationExperience) {
        self.init(
            type: .leadGeneration,
            formId: lead.formId,
            preparedVersionId: lead.preparedVersionId,
            formInstanceId: lead.formInstanceId,
            expiresAt: lead.expiresAt,
            launchUrl: lead.launchUrl,
            prefillAttributeKeys: lead.prefillAttributeKeys,
            preparationToken: lead.preparationToken,
            deadlineMonotonicNs: lead.deadlineMonotonicNs,
            timingTag: lead.timingTag
        )
    }
}

// MARK: - Tolerant decoding

extension FormExperience {
    /// Total reader of a creative's `interactiveExperience` key: never throws. `nil` when the key
    /// is absent or null, when the descriptor is malformed, or when its type is unknown.
    static func read<K: CodingKey>(
        from container: KeyedDecodingContainer<K>,
        forKey key: K,
        anchor: ServerTimeAnchor? = nil,
        timing: DecisionTiming? = nil
    ) -> FormExperience? {
        guard container.contains(key), (try? container.decodeNil(forKey: key)) != true,
              let wire = try? container.decode(InteractiveExperience.Wire.self, forKey: key),
              let rawType = wire.type
        else { return nil }
        let type = FormExperienceType(rawValue: rawType)
        guard FormExperienceType.known.contains(type),
              let fields = wire.leadGeneration(anchor: anchor, timing: timing)
        else { return nil }
        return FormExperience(
            type: type,
            formId: fields.formId,
            preparedVersionId: fields.preparedVersionId,
            formInstanceId: fields.formInstanceId,
            expiresAt: fields.expiresAt,
            launchUrl: fields.launchUrl,
            prefillAttributeKeys: type == .leadGeneration ? fields.prefillAttributeKeys : [],
            preparationToken: fields.preparationToken,
            deadlineMonotonicNs: fields.deadlineMonotonicNs,
            timingTag: fields.timingTag
        )
    }
}

// MARK: - Redaction

extension FormExperience: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "FormExperience(type: \(type), formId: \(formId), preparedVersionId: \(preparedVersionId), "
            + "formInstanceId: \(formInstanceId), launchUrl: \(launchUrl), expiresAt: \(expiresAt), "
            + "preparationToken: <redacted>)"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: [
            "type": type,
            "formId": formId,
            "preparedVersionId": preparedVersionId,
            "formInstanceId": formInstanceId,
            "launchUrl": launchUrl,
            "expiresAt": expiresAt,
            "preparationToken": "<redacted>",
        ], displayStyle: .struct)
    }
}
