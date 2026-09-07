### `CHANGELOG.md`

```md
# Changelog

All notable changes to this project will be documented in this file.

## 2.3.0

### Added

- Semantic colors for Git change statuses.
- Change counters by status.
- Directory change counters.
- Selection by Git status.
- Status filters.
- Search by file name and path.
- Combined filter and search views.
- Diff preview.
- Interactive help screen.
- Local and remote branch selection.
- Branch integration workflow.
- Optional cleanup of merged branches.

### Changed

- Selective commit behavior prevents unselected staged files from entering a commit.
- Filtered directory selection affects only visible files.
- Branch switching and integration are blocked when local changes remain.
- Push automatically configures upstream for new branches.

### Safety

- Merge conflicts stop the automated workflow without automatic resolution.
- Failed remote pushes preserve local commits and merges.
- Branch deletion uses safe Git deletion instead of forced deletion.
- Session-origin branch receives additional cleanup protection.
```
