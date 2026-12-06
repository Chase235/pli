import Testing

/// Types a command that turns on `modes`, says it is ready, then reads `count` bytes from the PTY and prints them in
/// hex. The markers are computed by the shell, so the echoed command line never matches them, and each `round` in
/// one session has its own.
func readBack(_ client: TestClient, modes: String = "", count: Int, round: Int = 1) throws {
    try client.type(
        "stty raw -echo; printf '\(modes)'; echo r-$((\(round)*1000+42)); r=$(dd bs=1 count=\(count) 2>/dev/null | od -An -tx1); "
            + "stty sane; printf 'got%s:%s:end%s\\n' \(round) \"$r\" \(round)\n")
    try #require(try client.pump(untilText: "r-\(round * 1000 + 42)"))
}

func readBytes(_ client: TestClient, round: Int = 1) throws -> String? {
    guard try client.pump(untilText: ":end\(round)") else { return nil }
    let text = client.text
    guard let end = text.range(of: ":end\(round)", options: .backwards),
          let start = text.range(of: "got\(round):", options: .backwards, range: text.startIndex ..< end.lowerBound)
    else { return nil }
    return text[start.upperBound ..< end.lowerBound].filter { !$0.isWhitespace }
}

func hex(_ text: String) -> String {
    text.utf8.map { byte in
        let digits = String(byte, radix: 16)
        return digits.count == 1 ? "0" + digits : digits
    }.joined()
}
