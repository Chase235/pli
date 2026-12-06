import Foundation
import Testing

@Suite struct LicenseTests {
    /// scripts/build-app.sh copies Resources/licenses into pli.app, and MIT asks for fzy's notice in every copy.
    @Test func fzyNoticeShipsWithTheApp() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let notice = try String(contentsOf: root.appending(path: "Resources/licenses/fzy.txt"), encoding: .utf8)
        #expect(notice.hasPrefix("The MIT License (MIT)\n\nCopyright (c) 2014 John Hawthorn\n"))
        #expect(notice.contains("The above copyright notice and this permission notice shall be included in\nall copies or substantial portions of the Software."))
    }
}
