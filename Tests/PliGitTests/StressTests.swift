import Foundation
import Testing
@testable import PliGit

private let stressEnabled = ProcessInfo.processInfo.environment["PLI_STRESS"] != nil

/// Run with `PLI_STRESS=1 swift test --filter StressTests`.
@Suite(.enabled(if: stressEnabled)) struct StressTests {
    @Test(.timeLimit(.minutes(2))) func thousandsOfShortRunsAllComplete() async throws {
        let runner = Runner()
        let total = 3000
        let width = 48
        var completed = 0
        try await withThrowingTaskGroup(of: Bool.self) { group in
            var started = 0
            func launch() {
                let index = started
                started += 1
                group.addTask {
                    let result = try await runner.run(Command("/bin/echo", ["\(index)"], timeout: .seconds(20)))
                    return result.output == Array("\(index)\n".utf8)
                }
            }
            for _ in 0..<width { launch() }
            for try await matched in group {
                #expect(matched)
                completed += 1
                if started < total { launch() }
            }
        }
        #expect(completed == total)
    }
}
