import Foundation
import Testing

// Feature: The README's compiled listing cannot drift
//   As a publisher copying the README's Quick start into my app
//   I want the listing to be the one that compiles against the shipped SDK
//   So that a README edit that nobody compiled never reaches me
//
// Scenario: The listing in README "### Quick start" (the main block and the SwiftUI block) equals,
//   after dropping imports and comments and collapsing whitespace, the copy `DocumentedAPITests`
//   compiles between its `README-BEGIN` / `README-END` markers. A README without that section has
//   no listing to keep in step, so the test has nothing to compare.
struct ReadmeListingTests {
    private static let packageRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static func read(_ relative: String) throws -> String {
        try String(contentsOf: packageRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    /// The fenced Swift blocks of the `### Quick start` section, in order: the main listing, then the
    /// SwiftUI one. Nil when the README has no such section.
    static func readmeBlocks(_ readme: String) -> [[String]]? {
        let lines = readme.components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: {
            $0.trimmingCharacters(in: .whitespaces).lowercased() == "### quick start"
        }) else { return nil }
        var blocks: [[String]] = []
        var current: [String]?
        for line in lines[(start + 1)...] {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if current == nil, trimmed.hasPrefix("## ") || trimmed.hasPrefix("### ") {
                break
            }
            if trimmed.hasPrefix("```") {
                if let open = current {
                    blocks.append(open)
                    current = nil
                } else if trimmed == "```swift" {
                    current = []
                }
            } else if current != nil {
                current?.append(line)
            }
        }
        return blocks
    }

    /// The lines between `// README-BEGIN: name` and `// README-END: name`. Nil when a marker is missing.
    static func markedLines(_ source: String, name: String) -> [String]? {
        let lines = source.components(separatedBy: "\n")
        guard let begin = lines.firstIndex(where: { $0.contains("// README-BEGIN: \(name)") }),
              let end = lines.firstIndex(where: { $0.contains("// README-END: \(name)") }),
              begin < end else { return nil }
        return Array(lines[(begin + 1) ..< end])
    }

    /// Drops imports and comments; each remaining line keeps its original text for the report.
    static func significant(_ lines: [String]) -> [(text: String, original: String)] {
        lines.compactMap { original in
            var line = original
            if let range = line.range(of: #"(^|\s)//.*$"#, options: .regularExpression) {
                line.removeSubrange(range)
            }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("import ") {
                return nil
            }
            return (String(trimmed.filter { !$0.isWhitespace }), original)
        }
    }

    /// Nil when equal; otherwise the first README line where the two diverge, and what the copy has there.
    static func firstDifference(readme: [String], copy: [String]) -> String? {
        let a = significant(readme), b = significant(copy)
        let joinedA = a.map(\.text).joined(), joinedB = b.map(\.text).joined()
        guard joinedA != joinedB else { return nil }
        let offset = zip(joinedA, joinedB).prefix { $0 == $1 }.count
        func line(in lines: [(text: String, original: String)], at offset: Int) -> String {
            var seen = 0
            for entry in lines {
                seen += entry.text.count
                if offset < seen {
                    return entry.original.trimmingCharacters(in: .whitespaces)
                }
            }
            return "(end of listing)"
        }
        return "README has `\(line(in: a, at: offset))` where the compiled copy has `\(line(in: b, at: offset))`"
    }

    @Test func theNormalisationIgnoresImportsCommentsAndWhitespaceOnly() {
        let a = ["import UIKit", "// note", "let x = foo(a,", "    b) // trailing", "let url = \"https://x.y\""]
        let b = ["let x = foo(a, b)", "let   url = \"https://x.y\"", "/// doc"]
        #expect(Self.firstDifference(readme: a, copy: b) == nil)
        let c = ["let x = foo(a, c)", "let url = \"https://x.y\""]
        #expect(Self.firstDifference(readme: a, copy: c) != nil)
    }

    @Test func theCompiledCopyEqualsTheReadmeListing() throws {
        let readme = try Self.read("README.md")
        guard let blocks = Self.readmeBlocks(readme) else {
            return // no "### Quick start" listing in this README: nothing to keep in step
        }
        let source = try Self.read("Tests/AdMoaiTests/DocumentedAPITests.swift")
        try #require(blocks.count >= 2, "README Quick start must hold the main listing and the SwiftUI block")
        for (index, name) in ["quick-start", "swiftui"].enumerated() {
            let copy = try #require(
                Self.markedLines(source, name: name),
                "DocumentedAPITests.swift lacks its `// README-BEGIN: \(name)` / `// README-END: \(name)` markers"
            )
            let difference = Self.firstDifference(readme: blocks[index], copy: copy)
            #expect(difference == nil, "\(name): \(difference ?? "")")
        }
    }
}
