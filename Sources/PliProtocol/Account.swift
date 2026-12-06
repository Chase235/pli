import Darwin

/// What the user database records for an account.
public enum Account {
    /// The login shell the account is set up with, which `chsh` changes. Nil when the account has none.
    public static func loginShell(uid: uid_t = getuid()) -> String? {
        var record = passwd()
        var found: UnsafeMutablePointer<passwd>?
        var buffer = [CChar](repeating: 0, count: 4096)
        return buffer.withUnsafeMutableBufferPointer { storage -> String? in
            guard let base = storage.baseAddress,
                  getpwuid_r(uid, &record, base, storage.count, &found) == 0, found != nil,
                  let shell = record.pw_shell
            else { return nil }
            let path = String(cString: shell)
            return path.isEmpty ? nil : path
        }
    }
}
