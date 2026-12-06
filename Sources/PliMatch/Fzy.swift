// A port of fzy's scorer by John Hawthorn, MIT license, at commit 34b8886. Its notice is Resources/licenses/fzy.txt,
// which scripts/build-app.sh copies into pli.app.

/// fzy's scoring constants, src/config.def.h:7-14 and src/match.h:14.
enum Fzy {
    static let gapLeading = -0.005
    static let gapTrailing = -0.005
    static let gapInner = -0.01
    static let consecutive = 1.0
    static let slash = 0.9
    static let word = 0.8
    static let capital = 0.7
    static let dot = 0.6

    /// Longer candidates still match, ranked below every scored one.
    static let maxLength = 1024

    @inline(__always) static func lower(_ c: UInt8) -> UInt8 {
        c &- 0x41 < 26 ? c | 0x20 : c
    }

    enum Kind {
        case none, alnum, upper
    }

    enum Before {
        case slash, word, dot, lower, other
    }

    enum Bonus: UInt8, Sendable {
        case none, slash, word, capital, dot

        @inline(__always) var value: Double {
            switch self {
            case .none: 0
            case .slash: Fzy.slash
            case .word: Fzy.word
            case .capital: Fzy.capital
            case .dot: Fzy.dot
            }
        }
    }

    /// fzy's COMPUTE_BONUS, src/bonus.h:78-110, from the class of a character and of the one before it.
    @inline(__always) static func bonus(_ before: Before, _ kind: Kind) -> Bonus {
        switch (kind, before) {
        case (.none, _): .none
        case (.upper, .lower): .capital
        case (_, .slash): .slash
        case (_, .word): .word
        case (_, .dot): .dot
        default: .none
        }
    }

    @inline(__always) static func kind(_ c: UInt8) -> Kind {
        switch c {
        case 0x41...0x5A: .upper
        case 0x61...0x7A, 0x30...0x39: .alnum
        default: .none
        }
    }

    @inline(__always) static func before(_ c: UInt8) -> Before {
        switch c {
        case 0x2F: .slash
        case 0x2D, 0x5F, 0x20: .word
        case 0x2E: .dot
        case 0x61...0x7A: .lower
        default: .other
        }
    }

    /// Beyond ASCII, letters and numbers take the word bonuses, and an uppercase letter after a lowercase one takes the capital bonus.
    static func kind(_ c: Character) -> Kind {
        if let b = c.plainASCII { return kind(b) }
        if c.isUppercase { return .upper }
        return c.isLetter || c.isNumber ? .alnum : .none
    }

    static func before(_ c: Character) -> Before {
        if let b = c.plainASCII { return before(b) }
        return c.isLowercase ? .lower : .other
    }
}

extension Character {
    /// The byte of a one-scalar ASCII character. `asciiValue` reads CR LF as LF, which would merge two characters into one.
    var plainASCII: UInt8? {
        let scalars = unicodeScalars
        guard let first = scalars.first, first.isASCII, scalars.index(after: scalars.startIndex) == scalars.endIndex else { return nil }
        return UInt8(truncatingIfNeeded: first.value)
    }
}
