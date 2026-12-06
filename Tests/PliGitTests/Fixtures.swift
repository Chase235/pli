/// Joins records the way `-z` output does: every record ends in NUL.
func nulTerminated(_ records: [String]) -> [UInt8] {
    var bytes: [UInt8] = []
    for record in records {
        bytes.append(contentsOf: record.utf8)
        bytes.append(0)
    }
    return bytes
}

let oidA = String(repeating: "a", count: 40)
let oidB = String(repeating: "b", count: 40)
let oidC = String(repeating: "c", count: 40)
let oidZero = String(repeating: "0", count: 40)
let modes = "100644 100644 100644"
let hashes = "\(oidA) \(oidB)"
