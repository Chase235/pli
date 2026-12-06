import Darwin
import IOSurface
@testable import PliRender
import Testing

/// SPEC 16.3: a capture must not leave memory resident once its image is gone. A large block from the allocator stays
/// in the process after it is freed (vmmap lists it as Malloc Large (empty), 29 MB for a capture of a full window), so
/// the copy of a surface's pixels lives in a mapping of its own, which goes back to the kernel when its image is released.
@Suite struct CaptureCopyTests {
    @Test func theCopyOfASurfacesPixelsIsOutsideTheAllocator() throws {
        let f = try Fixture(columns: 20, rows: 6)
        try f.draw("\u{1b}[?25l\u{1b}[48;2;255;0;0mAAAA")
        let surface = try #require(f.leaf.presentedSurface)
        let copy = try Target.copy(of: surface)
        #expect(malloc_size(copy.base) == 0)
        #expect(copy.size == IOSurfaceGetWidth(surface) * IOSurfaceGetHeight(surface) * 4)
    }

    @Test func theCopyHoldsTheSurfacesPixelsRowForRow() throws {
        let f = try Fixture(columns: 20, rows: 6)
        try f.draw("\u{1b}[?25l\u{1b}[48;2;255;0;0mAAAA")
        let surface = try #require(f.leaf.presentedSurface)
        let copy = try Target.copy(of: surface)
        let width = IOSurfaceGetWidth(surface), height = IOSurfaceGetHeight(surface)
        #expect(IOSurfaceLock(surface, .readOnly, nil) == KERN_SUCCESS)
        defer { IOSurfaceUnlock(surface, .readOnly, nil) }
        let stride = IOSurfaceGetBytesPerRow(surface)
        let source = IOSurfaceGetBaseAddress(surface)
        for row in [0, height / 2, height - 1] {
            #expect(memcmp(copy.base + row * width * 4, source + row * stride, width * 4) == 0)
        }
    }
}
