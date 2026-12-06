import Foundation
@testable import PliTerminal

func bytes(_ text: String) -> [UInt8] { Array(text.utf8) }

func base64(_ text: String) -> String { Data(text.utf8).base64EncodedString() }

func makeTerminal(columns: Int = 20, rows: Int = 4, scrollback: Int = 1 << 20) throws -> Terminal {
    try Terminal(columns: columns, rows: rows, scrollbackLimitBytes: scrollback)
}
