import CoreGraphics
import Foundation
import IOSurface
import Metal

/// An IOSurface the window server can show, the texture that draws into it, and the pass
/// that clears and stores it, made once so a frame allocates no descriptor.
struct Target {
    let surface: IOSurfaceRef
    let texture: any MTLTexture
    let pass: MTLRenderPassDescriptor

    static let maxSide = 16384

    init(device: any MTLDevice, width: Int, height: Int) throws(RenderError) {
        guard width > 0, height > 0, width <= Self.maxSide, height <= Self.maxSide else {
            throw .invalidSurfaceSize(width: width, height: height)
        }
        let properties: [CFString: Any] = [
            kIOSurfaceWidth: width,
            kIOSurfaceHeight: height,
            kIOSurfaceBytesPerElement: 4,
            kIOSurfacePixelFormat: 0x4247_5241,
            kIOSurfaceBytesPerRow: IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, width * 4),
        ]
        guard let surface = IOSurfaceCreate(properties as CFDictionary) else { throw .surfaceCreationFailed }
        // pli writes sRGB values and blends in gamma space, the way AppKit text blends.
        if let space = CGColorSpace(name: CGColorSpace.sRGB)?.copyPropertyList() {
            IOSurfaceSetValue(surface, kIOSurfaceColorSpace, space)
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor, iosurface: surface, plane: 0) else {
            throw .textureCreationFailed
        }
        self.surface = surface
        self.texture = texture
        pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
    }

    /// A copy of a surface's pixels, rows packed with no padding. It lives in a mapping of its own and not in the
    /// allocator's, because the allocator keeps a freed block this large resident: a capture of the window left 29 MB
    /// in the process, where the unmapped pages go back to the kernel as the copy goes.
    final class Copy {
        let base: UnsafeMutableRawPointer
        let size: Int

        init(size: Int) throws(RenderError) {
            var address: vm_address_t = 0
            guard vm_allocate(mach_task_self_, &address, vm_size_t(size), VM_FLAGS_ANYWHERE) == KERN_SUCCESS,
                  let base = UnsafeMutableRawPointer(bitPattern: address)
            else { throw .captureFailed }
            self.base = base
            self.size = size
        }

        deinit { vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: base)), vm_size_t(size)) }
    }

    static func copy(of surface: IOSurfaceRef) throws(RenderError) -> Copy {
        let width = IOSurfaceGetWidth(surface), height = IOSurfaceGetHeight(surface)
        let stride = IOSurfaceGetBytesPerRow(surface)
        guard width > 0, height > 0, IOSurfaceLock(surface, .readOnly, nil) == KERN_SUCCESS else {
            throw .captureFailed
        }
        defer { IOSurfaceUnlock(surface, .readOnly, nil) }
        let source = IOSurfaceGetBaseAddress(surface)
        let rowBytes = width * 4
        let copy = try Copy(size: rowBytes * height)
        for row in 0..<height {
            memcpy(copy.base + row * rowBytes, source + row * stride, rowBytes)
        }
        return copy
    }

    /// Copies the surface into an sRGB image that outlives the surface. The surface holds premultiplied
    /// alpha, clear where a theme leaves the ground clear.
    static func image(of surface: IOSurfaceRef) throws(RenderError) -> CGImage {
        let width = IOSurfaceGetWidth(surface), height = IOSurfaceGetHeight(surface)
        let copy = try copy(of: surface)
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let provider = CGDataProvider(
                dataInfo: Unmanaged.passRetained(copy).toOpaque(), data: copy.base, size: copy.size,
                releaseData: { info, _, _ in if let info { Unmanaged<Copy>.fromOpaque(info).release() } }),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider, decode: nil,
                shouldInterpolate: false, intent: .defaultIntent)
        else { throw .captureFailed }
        return image
    }
}
