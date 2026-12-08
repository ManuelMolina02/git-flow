# Changelog

All notable changes to GitFlow will be documented in this file.

## 1.0.0

### Added

- Official launch of the unscoped `gitflow-engine` NPM package (`gitflow` command, entrypoint `bin/git-flow`).
- Zero-flicker interactive Bash + ANSI TUI with full-screen diff preview, search, status filters, and progressive session summaries.
- TypeScript AST Context & Audit Engine (`gitflow init`, `gitflow context`, `gitflow audit`, `gitflow recover`) with incremental SHA-1 symbol indexing, semantic slicing, reference graphs, and dead-code analysis.

### Improved

- Git noise suppression across interactive branch, commit, push, and integration workflows.
- Reference graph generation reuses project `tsconfig.json` compiler options (`paths`, `baseUrl`, `moduleResolution`, `jsx`) when available.
- Custom `--root` propagation across report generation, symbol recovery, and root guard execution.
- Strict TypeScript compiler checks (`noUnusedLocals`, `noUnusedParameters`, `noImplicitReturns`, `noFallthroughCasesInSwitch`) enabled for the engine.

### Security & Reliability

- Hardened Git history symbol recovery using `execFileSync("git", [...])`, regex metacharacter escaping, and NUL-delimited (`-z`) tree listings for safe handling of filenames with spaces or special characters.
- Added strict identifier validation for recovered symbols and path-traversal guards (`resolveWithinDir`) for engine file operations.
- Handled unborn `HEAD` (repositories with 0 commits) gracefully during branch state validation.
- Ensured temporary UI step files and `WINCH` traps are always cleaned up on exit or cancellation.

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
