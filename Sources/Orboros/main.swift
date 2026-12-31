import Foundation

if let i = CommandLine.arguments.firstIndex(of: "--capture"), CommandLine.arguments.count > i + 3 {
    MainActor.assumeIsolated { Capture.lancer(Array(CommandLine.arguments[(i + 1)...])) }
} else {
    OrborosApp.main()
}
