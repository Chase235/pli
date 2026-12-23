import Foundation
import PliDesign
@testable import PliUI

/// Four bots for the Grok tests: Fern and Kestrel share the mast mark, and four marks go unused.
enum GrokTestBots {
    static let bots = [
        GrokBot(name: "Fern", role: "Plants", mark: .mast),
        GrokBot(name: "Dory", role: "Recipes", mark: .tab),
        GrokBot(name: "Kestrel", role: "Travel", mark: .mast),
        GrokBot(name: "Ludo", role: "Games", mark: .orbit),
    ]

    /// A fresh folder for a feed's saved list or a bots file.
    nonisolated static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "grok-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
