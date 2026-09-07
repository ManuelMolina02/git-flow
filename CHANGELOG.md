# Changelog

All notable changes to Git Flow will be documented in this file.

## 2.3.0

### Added

- Interactive Git change selector.
- Change distribution overview before branch selection.
- Semantic colors for Added, Modified, Deleted, Renamed, Copied and Untracked files.
- Change counters by status.
- Directory change counters.
- Selection by Git status.
- Status filters.
- Search by file name and path.
- Combined filter and search views.
- Diff preview for staged, unstaged, untracked, deleted and renamed files.
- Interactive help screen.
- Branch creation workflow.
- Local and remote branch selector.
- Remote-only branch tracking.
- Branch integration workflow.
- Optional local and remote branch cleanup.
- Progressive session summary.
- Final execution report.

### Improved

- Selective commits preserve files that were staged but not selected.
- Rename and delete operations are handled correctly in selective commits.
- Directory selection in filtered views affects only visible files.
- Selection is preserved while changing filters and searches.
- New branches automatically configure their remote upstream.
- Branch synchronization uses `git pull --ff-only`.
- Successful Git operations produce less terminal noise.
- Session decisions and completed actions are presented more clearly.
- `Ctrl+D` selection clearing now handles terminal EOF behavior.
- `X` is available as an explicit fallback for clearing selections.
- Git operation preflight checks run before detached HEAD validation.

### Safety

- Switching and branch integration are blocked while local changes remain.
- Merge conflicts stop automation without automatic resolution.
- Failed pushes preserve local commits and merges.
- Branch cleanup uses safe deletion with `git branch -d`.
- Cleanup is not executed after a rejected integration push.
- The branch where the session started receives additional cleanup protection.
- Unselected files are not included in selective commits.
