// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "AdMoai",
    platforms: [
        .iOS(.v14),
        .macOS(.v11),
    ],
    products: [
        .library(
            name: "AdMoai",
            targets: ["AdMoai"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-docc-plugin", from: "1.0.0"),
    ],
    targets: [
        .target(
            name: "AdMoai",
            // Gherkin specifications live beside the code they specify; the tests that execute
            // them are in AdMoaiTests. Not resources — nothing ships them.
            exclude: [
                "ViewBeaconLedger.feature",
                "DecisionTiming.feature",
                "AudienceSignals.feature",
                "InteractiveExperience.feature",
                "FormExperience.feature",
                "FormController.feature",
                "FormLifecycle.feature",
                "LeadFormBridge.feature",
                "LeadFormController.feature",
                "LeadFormPrefill.feature",
                "LeadFormTracking.feature",
                "SecureFormWebView.feature",
                "LeadFormView.feature",
                "Utils/DeviceCategoryClassifier.feature",
            ]
        ),
        // The live scenario manifest's `expect.creative` interpreter: a library so the runner
        // below and `swift test` run the same code (unit tests cover its pass and fail paths).
        .target(
            name: "ManifestExpectations",
            dependencies: ["AdMoai"],
            path: "Tools/ManifestExpectations"
        ),
        .testTarget(
            name: "AdMoaiTests",
            dependencies: ["AdMoai", "ManifestExpectations"],
            // Documentation, the committed E2E report, and a read-only DB snapshot — not test
            // resources. The E2E runner lives in its own executable target and asserts against a
            // live engine; it never reads these. Excluded so SwiftPM does not treat them as
            // unhandled files.
            // `Fixtures/` holds vendored contract data read through #filePath (the audience
            // signals catalog generated in adhub), not bundle resources.
            exclude: ["E2E", "Fixtures"]
        ),
        // Journey Ads live E2E runner. Deliberately an executable target and deliberately NOT
        // exposed as a package product: `swift test` therefore stays hermetic and offline by
        // construction (it cannot pick this up), while consumers depending on the AdMoai
        // library never build it. `swift build` does compile it, so the runner cannot rot
        // silently against SDK changes. See Tools/JourneyE2E/README.md.
        .executableTarget(
            name: "journey-e2e",
            dependencies: ["AdMoai", "ManifestExpectations"],
            path: "Tools/JourneyE2E",
            exclude: ["README.md", "fixtures", "scenarios.json", "MANIFEST_VERSION"]
        ),
    ]
)
