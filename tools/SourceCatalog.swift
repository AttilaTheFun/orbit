import Foundation

/// Publish the same SwiftPM package that built the app, including its tests.
@main
struct SourceCatalog {
    enum Failure: Error { case missingOutput, invalidPath(String), tooLarge }

    static func main() throws {
        guard let output = CommandLine.arguments.dropFirst().first else { throw Failure.missingOutput }
        var sources = [String: String]()
        for path in CommandLine.arguments.dropFirst(2) {
            guard ["Package.swift", "Editor.swift", "LICENSE", "OrbitCredits.txt"].contains(path)
                || ((path.hasPrefix("Sources/") || path.hasPrefix("Tests/")) && path.hasSuffix(".swift")),
                !path.contains(".."), sources[path] == nil else { throw Failure.invalidPath(path) }
            sources[path] = try String(contentsOfFile: path, encoding: .utf8)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(sources)
        guard data.count < 2_000_000 else { throw Failure.tooLarge }
        try data.write(to: URL(fileURLWithPath: output))
    }
}
