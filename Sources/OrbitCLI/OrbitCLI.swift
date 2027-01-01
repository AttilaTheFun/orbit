import Foundation
import OrbitLibrary

@main
struct OrbitCLI {
    @MainActor static func main() async {
        do {
            try await OrbitCommandLine.run(Array(CommandLine.arguments.dropFirst()))
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
            FileHandle.standardError.write(Data(("OrbitCLI  " + message + "\n").utf8))
            exit(1)
        }
    }
}
