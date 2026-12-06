import CoreGraphics

public enum SVGPathError: Error, Equatable, Sendable {
    /// A command this reader does not draw, such as an arc or a quadratic.
    case unsupportedCommand(Character)
    /// A command whose numbers run out before its last point.
    case missingNumbers(Character)
    /// Path data that does not start with a move.
    case noStart
    case notANumber(String)
}

/// The path data of an SVG `d` attribute, as far as pli's own drawings use it: move, line, horizontal, vertical,
/// cubic and close, each absolute or relative, with the repeats and run-together numbers SVG allows.
enum SVGPathData {
    enum Element: Equatable, Sendable {
        case move(CGPoint)
        case line(CGPoint)
        case curve(CGPoint, CGPoint, CGPoint)
        case close
    }

    private enum Token: Equatable {
        case command(Character)
        case number(CGFloat)
    }

    static func parse(_ data: String) throws(SVGPathError) -> [Element] {
        let tokens = try tokenize(data)
        var elements: [Element] = []
        var index = 0
        var current = CGPoint.zero, start = CGPoint.zero
        var command: Character?
        func number() throws(SVGPathError) -> CGFloat {
            guard index < tokens.count, case .number(let value) = tokens[index] else {
                throw .missingNumbers(command ?? " ")
            }
            index += 1
            return value
        }
        func point(_ relative: Bool) throws(SVGPathError) -> CGPoint {
            let x = try number(), y = try number()
            return relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
        }
        while index < tokens.count {
            if case .command(let letter) = tokens[index] {
                command = letter
                index += 1
            }
            guard let letter = command else { throw .noStart }
            if elements.isEmpty, letter != "M", letter != "m" { throw .noStart }
            let relative = letter.isLowercase
            switch Character(letter.uppercased()) {
            case "M":
                current = try point(relative)
                start = current
                elements.append(.move(current))
                // Further pairs after a move are lines.
                command = relative ? "l" : "L"
            case "L":
                current = try point(relative)
                elements.append(.line(current))
            case "H":
                let x = try number()
                current.x = relative ? current.x + x : x
                elements.append(.line(current))
            case "V":
                let y = try number()
                current.y = relative ? current.y + y : y
                elements.append(.line(current))
            case "C":
                let first = try point(relative), second = try point(relative), end = try point(relative)
                current = end
                elements.append(.curve(first, second, end))
            case "Z":
                elements.append(.close)
                current = start
                // A close takes no numbers, so the next token must name a command.
                if index < tokens.count, case .number = tokens[index] { throw .missingNumbers(letter) }
            default:
                throw .unsupportedCommand(letter)
            }
        }
        return elements
    }

    static func path(_ elements: [Element]) -> CGMutablePath {
        let path = CGMutablePath()
        for element in elements {
            switch element {
            case .move(let point): path.move(to: point)
            case .line(let point): path.addLine(to: point)
            case .curve(let first, let second, let end): path.addCurve(to: end, control1: first, control2: second)
            case .close: path.closeSubpath()
            }
        }
        return path
    }

    private static func tokenize(_ data: String) throws(SVGPathError) -> [Token] {
        var tokens: [Token] = []
        let scalars = Array(data.unicodeScalars)
        var i = 0
        while i < scalars.count {
            let c = scalars[i]
            if c == " " || c == "," || c == "\n" || c == "\t" || c == "\r" {
                i += 1
            } else if ("a"..."z").contains(c) || ("A"..."Z").contains(c), c != "e", c != "E" {
                tokens.append(.command(Character(c)))
                i += 1
            } else {
                // SVG lets numbers run together, so a second point or a sign starts the next one.
                var text = String.UnicodeScalarView()
                if c == "-" || c == "+" {
                    text.append(c)
                    i += 1
                }
                var seenPoint = false
                while i < scalars.count {
                    let d = scalars[i]
                    if ("0"..."9").contains(d) {
                        text.append(d)
                    } else if d == ".", !seenPoint {
                        seenPoint = true
                        text.append(d)
                    } else if d == "e" || d == "E" {
                        text.append(d)
                        if i + 1 < scalars.count, scalars[i + 1] == "-" || scalars[i + 1] == "+" {
                            i += 1
                            text.append(scalars[i])
                        }
                    } else {
                        break
                    }
                    i += 1
                }
                let word = String(text)
                guard let value = Double(word) else { throw .notANumber(word) }
                tokens.append(.number(CGFloat(value)))
            }
        }
        return tokens
    }
}
