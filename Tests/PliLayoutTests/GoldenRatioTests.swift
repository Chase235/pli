import Testing
import PliLayout

@Suite struct GoldenRatioTests {
    @Test func phiSquaredIsPhiPlusOne() {
        let phi = GoldenRatio.phi
        #expect(abs(phi * phi - (phi + 1)) < 1e-15)
        #expect(phi > 1.6180339887498 && phi < 1.6180339887499)
    }

    @Test func majorIsTheInverseOfPhi() {
        #expect(GoldenRatio.major == GoldenRatio.phi - 1)
        #expect(abs(GoldenRatio.phi * GoldenRatio.major - 1) < 1e-15)
    }

    @Test func minorIsWhatTheMajorShareLeaves() {
        #expect(GoldenRatio.minor == 1 - GoldenRatio.major)
        #expect(abs(GoldenRatio.major * GoldenRatio.major - GoldenRatio.minor) < 1e-15)
    }

    @Test func theSharesMatchTheSpecToSixPlaces() {
        #expect((GoldenRatio.major * 1e6).rounded() == 618_034)
        #expect((GoldenRatio.minor * 1e6).rounded() == 381_966)
    }
}
