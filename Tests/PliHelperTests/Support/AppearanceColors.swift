import Darwin
import Foundation
import PliClient
import PliDesign
import PliProtocol

/// The colors a client sends for an appearance, written out from the tokens one value at a time.
func terminalColors(_ appearance: Appearance) -> TerminalColors {
    func color(_ value: SRGB) -> TerminalColors.Color {
        TerminalColors.Color(red: value.red, green: value.green, blue: value.blue)
    }
    let terminal = appearance.terminal
    return TerminalColors(
        scheme: appearance.isDark ? .dark : .light, foreground: color(appearance.colors.text),
        background: color(appearance.colors.surface), cursor: color(terminal.cursor), selection: color(terminal.selection),
        palette: terminal.ansi.map(color))!
}

/// The OSC reply a terminal gives for a color, as the bytes it writes: `OSC 11 ; rgb:rrrr/gggg/bbbb BEL`.
func colorReply(_ code: String, _ value: SRGB) -> String {
    func channel(_ byte: UInt8) -> String {
        let digits = String(byte, radix: 16)
        let pair = digits.count == 1 ? "0" + digits : digits
        return pair + pair
    }
    return "\u{1b}]\(code);rgb:\(channel(value.red))/\(channel(value.green))/\(channel(value.blue))\u{07}"
}

extension TestClient {
    /// Sends the Appearance message, which `Message` leaves out, in a frame of its own.
    func send(colors: TerminalColors, writesPreface: Bool = false) throws {
        var encoder = FrameEncoder(writesPreface: writesPreface)
        try encoder.encode(colors)
        try write(Array(encoder.pending))
    }

    /// Sends an Appearance frame with `payload` as its body.
    func sendAppearance(payload: [UInt8]) throws {
        var frame: [UInt8] = []
        FrameHeader(length: UInt32(payload.count), type: .appearance, channel: 0, sequence: 0).append(to: &frame)
        try write(frame + payload)
    }

    private func write(_ frame: [UInt8]) throws {
        var sent = 0
        while sent < frame.count {
            let count = frame[sent...].withUnsafeBytes { Darwin.write(connection.fd, $0.baseAddress, $0.count) }
            if count > 0 {
                sent += count
            } else if count < 0, errno == EINTR || errno == EAGAIN {
                usleep(1_000)
            } else {
                throw POSIXError(.EPIPE)
            }
        }
    }
}
