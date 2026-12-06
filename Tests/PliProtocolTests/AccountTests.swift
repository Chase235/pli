import Darwin
import Foundation
import PliProtocol
import Testing

@Suite struct AccountTests {
    @Test func theLoginShellIsTheOneTheUserDatabaseHoldsForThisUser() throws {
        let record = try #require(getpwnam(NSUserName()))
        #expect(Account.loginShell() == String(cString: record.pointee.pw_shell))
        #expect(Account.loginShell()?.hasPrefix("/") == true)
    }

    @Test func anotherAccountHasItsOwnShell() throws {
        let root = try #require(getpwuid(0))
        #expect(Account.loginShell(uid: 0) == String(cString: root.pointee.pw_shell))
    }

    @Test func anAccountThatDoesNotExistHasNoShell() {
        #expect(Account.loginShell(uid: 4_000_000_000) == nil)
    }
}
