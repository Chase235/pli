import Metal
@testable import PliRender
import Testing

@Suite struct StorageModeTests {
    @Test func everyTextureUsesSharedStorage() throws {
        let renderer = try Renderer()
        #expect(renderer.atlas.grayscaleTexture.storageMode == .shared)
        #expect(renderer.atlas.colorTexture.storageMode == .shared)
        let target = try Target(device: renderer.device, width: 32, height: 16)
        #expect(target.texture.storageMode == .shared)
    }
}
