import Foundation
import ShakerWorkspace
import Testing
@testable import OrbitLibrary

private let site = URL(fileURLWithPath: "web/site", isDirectory: true)

@Test func homeLinksToTheGameAndCreditsWithoutLoadingThePlayer() throws {
    let home = try String(contentsOf: site.appendingPathComponent("index.html"), encoding: .utf8)
    #expect(home.contains("Play Orbit"))
    #expect(home.contains(#"href="./app/""#))
    #expect(home.contains(#"href="./app/OrbitCredits.txt""#))
    #expect(home.contains(#"href="./app/LICENSE""#))
    #expect(home.contains(#"href="https://github.com/AttilaTheFun/orbit""#))
    #expect(home.contains(#"src="./assets/orbit.webp""#))
    #expect(!home.contains("app/app.wasm"))
    #expect(!home.contains("ftls.wasm"))
    let game = try String(contentsOf: site.appendingPathComponent("app/index.html"), encoding: .utf8)
    #expect(game.contains("Orbit · The Lost Chord"))
    #expect(home.contains(#"bundleIdentifier:"com.LoganShire.Orbit.Home""#))
    #expect(game.contains(#"bundleIdentifier:"com.LoganShire.Orbit""#))
    #expect(game.contains("navigator.gpu"))
    for path in ["app.wasm", "ftls.wasm", "LICENSE", "OrbitCredits.txt",
                 "FTLS-LICENSE.txt", "Swift-LICENSE.txt", "WASI-LICENSES.txt", "IsomerThirdPartyNotices.txt"] {
        let file = site.appendingPathComponent("app/" + path)
        #expect(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 > 0)
    }
}

@Test func downloadedRemixIsTheCompleteStandaloneGame() throws {
    let data = try Data(contentsOf: site.appendingPathComponent("app/assets/OrbitSource.json"))
    let files = try JSONDecoder().decode([String: String].self, from: data)
    let manifest = try #require(files["Package.swift"])
    #expect(manifest.contains("https://github.com/AttilaTheFun/shaker.git"))
    #expect(!manifest.contains("#if"))
    #expect(files["Editor.swift"]?.contains("EditorConfiguration(") == true)
    #expect(files["Sources/Orbit/OrbitApp.swift"] != nil)
    #expect(files["Sources/OrbitCLI/OrbitCLI.swift"] != nil)
    #expect(files["Sources/OrbitLibrary/SolarSystem.swift"] != nil)
    #expect(files["Tests/OrbitLibraryTests/OrbitFlightTests/CampaignTests.swift"] != nil)
    #expect(!files.keys.contains(where: { $0.hasPrefix("Sources/Shaker") }))
    let jump = try #require(files[FlightRemix.path])
    let remix = FlightRemix(source: jump + "\n// Test remix\n", state: Flight())
    let zip = try #require(SourcePackage.archive(files, remix: remix))
    var expected = files
    expected[FlightRemix.path] = remix.source
    let standard = try ProjectExport.zip(expected.mapValues { Data($0.utf8) })
    #expect(zip == standard)
    let actual = try OrbitSourceArchive.read(zip)
    #expect(actual == expected)
}
