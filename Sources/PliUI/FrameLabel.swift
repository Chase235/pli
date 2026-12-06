import Foundation

/// What a frame's label strip and miniature say (SPEC 8.5 and 11.1). A frame that still has its worktree's own name reads
/// "repository / worktree", or the one name when both are the same. A frame the owner has named reads that name alone.
/// Which is which comes from comparing the record's name with what the worktree would be called, so no field marks it.
enum FrameLabel {
    static func text(repository: String, name: String, worktree: String, home: String) -> String {
        text(repository: repository, name: name, isGiven: name != LaunchPlan.name(worktree: worktree, home: home))
    }

    static func text(repository: String, name: String, isGiven: Bool) -> String {
        guard !isGiven, repository != name else { return name }
        return "\(repository) / \(name)"
    }
}
