import Foundation

if let i = CommandLine.arguments.firstIndex(of: "--capture"), CommandLine.arguments.count > i + 3 {
    MainActor.assumeIsolated { Capture.lancer(Array(CommandLine.arguments[(i + 1)...])) }
} else if let i = CommandLine.arguments.firstIndex(of: "--clics"), CommandLine.arguments.count > i + 1 {
    MainActor.assumeIsolated { Clics.lancer([CommandLine.arguments[i + 1]]) }
} else {
    OrborosApp.main()
}
