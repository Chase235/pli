import AppKit
import PliDesign

/// SPEC 15.2's faces at PliDesign's sizes, made once. The grid's face comes from the renderer, at the live size.
@MainActor
public enum Fonts {
    /// SF Mono for data: the label strip, frame numbers, a row's second line, counts.
    public static let data = NSFont.monospacedSystemFont(ofSize: Typography.data, weight: .regular)
    /// SF Mono for the usage gauges' readings (SPEC 11.12).
    public static let gaugeNumeral = NSFont.monospacedSystemFont(ofSize: Metrics.Gauge.numeral, weight: .medium)
    /// SF Pro for a gauge's label, set in capitals with ``gaugeLabelKern``.
    public static let gaugeLabel = NSFont.systemFont(ofSize: Metrics.Gauge.label, weight: .medium)
    public static let gaugeLabelKern = Metrics.Gauge.label * Metrics.Gauge.labelTracking
    /// SF Pro for names.
    public static let name = NSFont.systemFont(ofSize: Typography.name)
    /// SF Pro for small labels. Set its tracking with ``labelKern``.
    public static let label = NSFont.systemFont(ofSize: Typography.label)
    public static let labelKern = Typography.label * Typography.labelTracking
    /// New York, the system's serif.
    public static let display: NSFont = {
        let base = NSFont.systemFont(ofSize: Typography.display)
        let serif = base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor
        return NSFont(descriptor: serif, size: Typography.display) ?? base
    }()
}
