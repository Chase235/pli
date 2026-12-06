import Foundation
import Testing
import PliMatch

let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
let day: TimeInterval = 86_400

@Suite struct RecencyTests {
    @Test func unusedWeighsNothing() {
        let recency = Recency()
        #expect(recency.weight(at: start) == 0)
        #expect(recency.weight == 0)
        #expect(recency.lastUse == nil)
    }

    @Test func oneUseHalvesEveryTenDays() {
        var recency = Recency()
        recency.recordUse(at: start)
        #expect(Recency.halfLife == 10 * day)
        #expect(recency.weight(at: start) == 1)
        #expect(recency.weight(at: start + 10 * day) == 0.5)
        #expect(recency.weight(at: start + 20 * day) == 0.25)
        #expect(abs(recency.weight(at: start + 5 * day) - 0.5.squareRoot()) < 1e-12)
    }

    @Test func usesAddUp() {
        var recency = Recency()
        recency.recordUse(at: start)
        recency.recordUse(at: start)
        #expect(recency.weight(at: start) == 2)
        recency.recordUse(at: start + 10 * day)
        #expect(recency.weight(at: start + 10 * day) == 2)
        #expect(recency.lastUse == start + 10 * day)
    }

    @Test func aClockThatRunsBackwardAddsNoWeight() {
        var recency = Recency()
        recency.recordUse(at: start)
        #expect(recency.weight(at: start - day) == 1)
        recency.recordUse(at: start - day)
        #expect(recency.weight(at: start) == 2)
        #expect(recency.lastUse == start)
    }

    @Test func timesThatAreNotFiniteAreIgnored() {
        let notANumber = Date(timeIntervalSinceReferenceDate: .nan)
        let forever = Date(timeIntervalSinceReferenceDate: .infinity)
        var recency = Recency()
        recency.recordUse(at: notANumber)
        #expect(recency == Recency())
        recency.recordUse(at: start)
        recency.recordUse(at: forever)
        #expect(recency.weight(at: start) == 1)
        #expect(recency.weight(at: notANumber) == 1)
        #expect(recency.weight(at: forever) == 1)
        #expect(recency.lastUse == start)
    }

    @Test func farFutureDecaysToZero() {
        var recency = Recency()
        recency.recordUse(at: start)
        #expect(recency.weight(at: start + 1e12) == 0)
        #expect(recency.weight(at: .distantFuture) == 0)
    }

    @Test func restoresOnlyValidValues() throws {
        let restored = try Recency(weight: 3, lastUse: start)
        #expect(restored.weight(at: start + 10 * day) == 1.5)
        #expect(try Recency(weight: 0, lastUse: start).weight(at: start) == 0)
        #expect(throws: RecencyError.invalidWeight) { try Recency(weight: .nan, lastUse: start) }
        #expect(throws: RecencyError.invalidWeight) { try Recency(weight: -1, lastUse: start) }
        #expect(throws: RecencyError.invalidWeight) { try Recency(weight: .infinity, lastUse: start) }
        #expect(throws: RecencyError.invalidDate) { try Recency(weight: 1, lastUse: Date(timeIntervalSinceReferenceDate: .nan)) }
        #expect(throws: RecencyError.invalidDate) { try Recency(weight: 1, lastUse: Date(timeIntervalSinceReferenceDate: -.infinity)) }
    }

    @Test func roundTripsThroughItsStoredValues() throws {
        var recency = Recency()
        recency.recordUse(at: start)
        recency.recordUse(at: start + 3 * day)
        let lastUse = try #require(recency.lastUse)
        #expect(try Recency(weight: recency.weight, lastUse: lastUse) == recency)
    }
}
