/// Ctrl-\ ends `pli attach`. A terminal sends it as 0x1C until a program in the session turns on the kitty keyboard
/// protocol or xterm's modifyOtherKeys, which reach the local terminal with the rest of the output. It then sends
/// CSI 92 ; 5 u or CSI 27 ; 5 ; 92 ~ instead.
enum DetachKey {
    static func firstIndex(in bytes: UnsafeRawBufferPointer) -> Int? {
        var index = 0
        while index < bytes.count {
            switch bytes[index] {
            case 0x1C:
                return index
            case 0x1B where index + 1 < bytes.count && bytes[index + 1] == UInt8(ascii: "["):
                guard let final = finalIndex(in: bytes, from: index + 2) else {
                    index += 1
                    continue
                }
                if isDetach(bytes, parameters: index + 2 ..< final, final: bytes[final]) { return index }
                index = final + 1
            default:
                index += 1
            }
        }
        return nil
    }

    /// Nil when the bytes from `start` are not the rest of one whole CSI sequence.
    private static func finalIndex(in bytes: UnsafeRawBufferPointer, from start: Int) -> Int? {
        var index = start
        while index < bytes.count, (0x30 ... 0x3F).contains(bytes[index]) { index += 1 }
        while index < bytes.count, (0x20 ... 0x2F).contains(bytes[index]) { index += 1 }
        guard index < bytes.count, (0x40 ... 0x7E).contains(bytes[index]) else { return nil }
        return index
    }

    /// Kitty's form is key[:alternates];modifiers[:event][;text]u. Its modifiers are one more than a bit set in
    /// which Caps Lock (64) and Num Lock (128) may also be on, and a press is event 1 or no event.
    private static func isDetach(_ bytes: UnsafeRawBufferPointer, parameters: Range<Int>, final: UInt8) -> Bool {
        var field = 0
        var part = 0
        var value: Int?
        var key: Int?
        var modifiers = 1
        var event = 1
        var code: Int?
        func store() {
            switch (field, part) {
            case (0, 0): key = value
            case (1, 0): modifiers = value ?? 1
            case (1, 1): event = value ?? 1
            case (2, 0): code = value
            default: break
            }
        }
        for index in parameters {
            let byte = bytes[index]
            switch byte {
            case UInt8(ascii: "0") ... UInt8(ascii: "9"):
                value = min((value ?? 0) * 10 + Int(byte - UInt8(ascii: "0")), 1 << 20)
            case UInt8(ascii: ":"):
                store()
                part += 1
                value = nil
            case UInt8(ascii: ";"):
                store()
                field += 1
                part = 0
                value = nil
            default:
                return false
            }
        }
        store()
        switch final {
        case UInt8(ascii: "u"):
            return key == 92 && field <= 2 && (modifiers - 1) & ~(64 | 128) == 4 && event == 1
        case UInt8(ascii: "~"):
            return key == 27 && field == 2 && modifiers == 5 && code == 92
        default:
            return false
        }
    }
}
