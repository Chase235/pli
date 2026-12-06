public struct ParseError: Error, Hashable, Sendable, CustomStringConvertible {
    public enum Source: String, Hashable, Sendable {
        case status, worktreeList, branchList, revList, stashList, revParse, ignoredList, indexList
        case loginEnvironment, wtSwitch, wtRemove
    }

    public let source: Source
    /// Byte offset of the record that failed.
    public let offset: Int
    public let reason: String

    public init(_ source: Source, at offset: Int, _ reason: String) {
        self.source = source
        self.offset = offset
        self.reason = reason
    }

    public var description: String { "\(source.rawValue) output at byte \(offset): \(reason)" }
}
