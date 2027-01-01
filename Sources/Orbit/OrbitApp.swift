#if canImport(SwiftUI)
import OrbitLibrary
import SwiftUI

@main
struct OrbitApp: App {
    #if os(macOS)
    init() {
        if CommandLine.arguments.contains("--benchmark") { OrbitScreen.startBenchmark() }
    }
    #endif

    var body: some Scene {
        WindowGroup("Orbit") { OrbitScreen() }
        #if os(macOS)
        .defaultSize(width: 1152, height: 648)
        #endif
    }
}
#else
// SwiftPM also builds the GUI executable during headless test runs.
@main
struct OrbitApp {
    static func main() {
        print("Orbit needs SwiftUI. For a headless flight, run swift run OrbitCLI --verify.")
    }
}
#endif
