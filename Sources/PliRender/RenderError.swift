import PliTerminal

/// Every failure PliRender reports. Point sizes run 4 to 200 within 512 pixels, and scales
/// run 0.5 to 8.
public enum RenderError: Error, Sendable, Equatable {
    case invalidFontSize(Double)
    case invalidScale(Double)
    case fontUnavailable
    case noMetalDevice
    case commandQueueUnavailable
    case shaderCompilation(String)
    case pipelineCreation(String)
    case invalidSurfaceSize(width: Int, height: Int)
    case invalidPointSize(width: Double, height: Double, scale: Double)
    case invalidPadding(Int)
    case surfaceCreationFailed
    case textureCreationFailed
    case bufferCreationFailed
    case invalidAtlasSize(Int)
    case atlasFull
    case glyphTooLarge(width: Int, height: Int)
    case invalidGlyphBitmap
    /// PliTerminal refused to read or configure the attached terminal.
    case terminal(TerminalError)
    case commandBufferFailed(String)
    case captureFailed
    case surfaceLockFailed
}
