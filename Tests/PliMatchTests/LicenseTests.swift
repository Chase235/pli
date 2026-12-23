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

    /// Apache License 2.0 asks for its text with every copy of the Explore icon, the Grok room's explore mark.
    @Test func carbonNoticeShipsWithTheApp() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let notice = try String(contentsOf: root.appending(path: "Resources/licenses/carbon-icons.txt"), encoding: .utf8)
        #expect(notice.hasPrefix("Explore, an icon from IBM's Carbon Design System, @carbon/icons 11.94.0"))
        #expect(notice.contains("Copyright 2015 IBM Corp.") && notice.contains("Apache License\n                           Version 2.0, January 2004"))
        #expect(notice.contains("(a) You must give any other recipients of the Work or\n          Derivative Works a copy of this License; and"))
        let marks = try String(contentsOf: root.appending(path: "Sources/PliDesign/GrokMarks.swift"), encoding: .utf8)
        #expect(marks.contains("Carbon's Explore icon, @carbon/icons 11.94.0, Apache License 2.0, IBM."))
    }
}
