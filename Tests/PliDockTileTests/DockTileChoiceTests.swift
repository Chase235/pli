import Foundation
import Testing
@testable import PliDockTile

@Suite struct DockTileChoiceTests {
    private func bundle(images: [String]) throws -> URL {
        let app = FileManager.default.temporaryDirectory.appending(path: "pli-dock-\(UUID().uuidString).app")
        let folder = app.appending(path: "Contents/Resources/AppIcons")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in images { try Data([0]).write(to: folder.appending(path: "\(name).png")) }
        return app
    }

    @Test func fieldLeavesTheBundlesOwnIconShowing() throws {
        let app = try bundle(images: ["field", "petals", "moon"])
        defer { try? FileManager.default.removeItem(at: app) }
        #expect(DockTileChoice.imageURL(stored: "field", bundle: app) == nil)
        #expect(DockTileChoice.imageURL(stored: nil, bundle: app) == nil)
    }

    @Test(arguments: ["petals", "moon"])
    func theOtherTwoDrawTheirImage(_ name: String) throws {
        let app = try bundle(images: ["field", "petals", "moon"])
        defer { try? FileManager.default.removeItem(at: app) }
        #expect(DockTileChoice.imageURL(stored: name, bundle: app)?.lastPathComponent == "\(name).png")
    }

    @Test func aValuePliNeverWritesOrAMissingImageDrawsNothing() throws {
        let app = try bundle(images: ["field"])
        defer { try? FileManager.default.removeItem(at: app) }
        #expect(DockTileChoice.imageURL(stored: "../../etc/passwd", bundle: app) == nil)
        #expect(DockTileChoice.imageURL(stored: "sunset", bundle: app) == nil)
        #expect(DockTileChoice.imageURL(stored: "moon", bundle: app) == nil)
    }

    @Test func theHostIsTheBundleThatHoldsThePlugIn() {
        let plugIn = URL(filePath: "/Applications/pli.app/Contents/PlugIns/PliDockTile.docktileplugin")
        #expect(DockTileChoice.hostApp(ofPlugIn: plugIn).path == "/Applications/pli.app")
    }

    @Test func theChoiceIsReadFromTheHostsOwnPreferences() {
        let host = "com.chasegobble.pli.tests." + UUID().uuidString
        CFPreferencesSetAppValue(DockTileChoice.defaultsKey as CFString, "moon" as CFString, host as CFString)
        defer { CFPreferencesSetAppValue(DockTileChoice.defaultsKey as CFString, nil, host as CFString) }
        #expect(DockTileChoice.stored(hostIdentifier: host) == "moon")
        #expect(DockTileChoice.stored(hostIdentifier: "com.chasegobble.pli.tests.none") == nil)
    }
}
