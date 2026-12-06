# Handoff: repositories

pli learns its repositories from the Mac, with no network and no account: the owner adds one by hand or points pli at a folder to search. SPEC 10.4, 11.5, 11.9, 14 and 17 are the contract, and the brief is `repositories-brief-2026-11-22.md` in the effort folder.

## The parts

`RepositorySearch` in `PliGit` walks a folder two levels deep and finds repositories. A folder that holds a `.git` folder is a repository and is not searched further. A folder that holds a `.git` file is a linked worktree, and `GitClient.mainWorktree(ofLinkedAt:)` (the first entry of `git worktree list`) names its repository, so pli never parses a `.git` file. The skip rules are hidden folders, `node_modules`, `.build`, links, and folders git ignores. Ignore rules are asked through `git check-ignore` only for a folder that sits in a repository, so a search folder outside every repository runs no git in the walk. A repository outside the search folder is never listed, even when a linked worktree inside the folder belongs to it, which also keeps a bare repository elsewhere off the list. A repository found is listed whether or not an enclosing repository ignores it, since the owner's builds folder sits under a repository that ignores each build. Paths are real paths, so the temporary folder's `/var` and git's `/private/var` never list a repository twice. The walk and git come apart through `RepositoryLookup`, which a test replaces.

`RepositoryBook` in `PliUI` holds the added list, the search folder, what the last search found and whether a search runs. The session manager owns one and saves the first two in `state.json` as `repositories` and `searchFolder`. `add(folder:)` asks git for the repository that holds a folder and stores its main worktree. The folder picker is the `FolderPicking` protocol: `OpenPanelPicker` in the app, `FakePicker` in tests.

`WorktreesModel` takes the three sources together: the frames' places, the book's added list and the book's found list. Two roots that name one repository list once. A repository lists only after its first read has finished, and the model says it is reading until then, so the sidebar holds the empty state for that interval and a folder in no repository never shows a header. It starts the search when the view opens (the first `start` after a `stop`) and when the folder differs from the one last searched, in a task that `stop` cancels, and the walk and its git questions stop at the next step. The sidebar controller watches the book and reloads, so a change to the list or the folder reaches the model through `start`. An added repository whose folder is gone is marked missing and is never read.

`SidebarController` shows the empty state as rows: a title, a note and the two actions, which are the only ones that take focus. A repository's context menu offers Remove from pli for an added one, and `Delete` on it does the same. `AppController.addRepository()` runs Cmd-O: it picks, adds, says one line in a sheet when the folder is in no repository, and shows the Worktrees view. Settings gained the Repositories section, with Choose and Clear.

## Two judgments to look at

A frame whose folder is in no repository now lists nothing in the Worktrees view. Before, git's "not a git repository" answer made the folder stand alone as a repository of one worktree, which is what the owner's home folder would have shown. Git missing or unreadable still stands alone. This is what lets the empty state show for him. The test that held the old behavior now uses a git that cannot be run, and a new one holds the new.

The settings card grew by 84 pt, so the window's minimum content size is now 528 by 698 pt, up from 614. It follows the card's geometry, and SPEC 11.5 says so.

## Left

- A missing repository shows "missing" and offers Remove only from its context menu and `Delete`. There is no button on the row.
- The search does not watch the folder. A repository made there shows when the Worktrees view next opens, or when the folder is chosen again.
- The notice for a folder in no repository is a system alert sheet. A line inside the sidebar would be quieter, and is the owner's call.
- A search that finds many repositories makes the Worktrees model read and watch each of them, as it does for any repository, so choosing a very large folder costs that. The search itself is measured in SPEC 16.3. The cost of watching 20 repositories was not measured.
- The picker was not driven in a running app. The captures and tests use a fake.

## Captures

`swift run pli-capture <absolute folder> repositories` writes, in both palettes, the sidebar and the 14-inch window with the Worktrees view empty (`worktrees-empty-*`) and with repositories from all three sources and one missing (`worktrees-three-sources-*`), and settings with a search folder and without (`settings-search-folder-*`, `settings-no-folder-*`). They went to `captures/out/ui-captures/repositories/`, which is git-ignored. Every name is synthetic.
