import AdMoai
import Foundation
import Testing
#if canImport(SwiftUI) && canImport(UIKit)
    import SwiftUI
    import UIKit
#endif

// Feature: The example of the README's "Save to Wallet" section compiles
//   As a publisher's developer copying it from the README
//   I want it to compile against the shipped SDK
//   So that a README edit that nobody compiled never reaches me
//
// Scenario: The Swift listing of README "## Save to Wallet" is the code between the markers below,
//   minus the `#if` / `#endif` lines that keep it to the platforms with UIKit (it compiles in the iOS
//   simulator job).

// WALLET-README-BEGIN
// swiftformat:disable all
#if canImport(SwiftUI) && canImport(UIKit)

/// Once, after you create your `AdMoai`.
func declareSaveToWallet(_ sdk: AdMoai) {
    sdk.enableSaveToWallet()
}

@available(iOS 15.0, *)
struct SaveToWalletView: View {
    let creative: Creative
    let sdk: AdMoai
    @State private var impressionSentFor: String?

    private func value(_ key: String) -> String? {
        creative.contents.getContent(key: key)?.value.description
    }

    var body: some View {
        if let image = value("image"), let link = value("destination_url"), let url = URL(string: link) {
            Button { open(url) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    AsyncImage(url: URL(string: image)) { $0.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.2) }
                        .frame(height: 220)
                        .clipped()
                    if let logo = value("logo") {                                    // hide when nil
                        AsyncImage(url: URL(string: logo)) { $0.resizable().scaledToFit() } placeholder: { Color.clear }
                            .frame(height: 24)
                    }
                    if let headline = value("headline") { Text(headline).font(.headline) }
                    if let body = value("supporting_text") { Text(body).font(.subheadline) }
                    if let cta = value("cta_text") { Text(cta).font(.callout).bold() }
                }
            }
            .buttonStyle(.plain)
            .onAppear(perform: reportImpression)                                     // your visibility callback
            .onChange(of: creative.tracking.impressions?.first?.url) { _ in reportImpression() }   // a new ad in the same view
        }
    }

    private func open(_ url: URL) {
        UIApplication.shared.open(url) { opened in                                   // the system browser
            if opened { sdk.fireClick(tracking: creative.tracking) }                 // only when it opened
        }
    }

    private func reportImpression() {
        let served = creative.tracking.impressions?.first?.url ?? ""                 // new with every response
        guard impressionSentFor != served else { return }
        impressionSentFor = served
        sdk.fireImpression(tracking: creative.tracking)
    }
}

#endif
// swiftformat:enable all
// WALLET-README-END

struct SaveToWalletReadmeTests {
    @Test func theCompiledCopyEqualsTheReadmeSection() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let readme = try String(contentsOf: root.appendingPathComponent("README.md"), encoding: .utf8)
        let source = try String(contentsOfFile: #filePath, encoding: .utf8)
        let blocks = try #require(ReadmeListingTests.sectionBlocks(readme, heading: "## save to wallet"))
        let copy = try #require(ReadmeListingTests.markedPairLines(source, marker: "WALLET-README"))
        let difference = ReadmeListingTests.firstDifference(readme: blocks, copy: copy)
        #expect(!blocks.isEmpty)
        #expect(difference == nil, "save to wallet: \(difference ?? "")")
    }
}
