# Git Flow

Interactive Git workflow manager for the terminal.

Git Flow provides a guided interface for selecting changes, creating commits, managing branches, pushing updates and integrating work while preserving the underlying Git workflow.

The CLI is executed with:

```bash
flow
```

## Features

- Interactive file and directory selection
- Git status visualization with semantic colors
- Change distribution overview
- Selection by status
- Filtering by status
- Search by file name or path
- Diff preview before commit
- Interactive help
- Selective commits without including unselected staged files
- Branch creation and automatic upstream configuration
- Local and remote branch switching
- Safe synchronization with `git pull --ff-only`
- Branch integration and merge workflow
- Merge conflict detection without automatic resolution
- Optional cleanup of merged local and remote branches
- Session progress and final execution summary
- Protection against switching or merging with pending local changes

## Requirements

Git Flow currently requires:

- Git
- Bash
- Node.js 18 or newer for npm installation
- A terminal with ANSI escape sequence support

### Windows

On Windows, Git Bash is the recommended and currently supported environment.

## Installation

Install globally with npm:

```bash
npm install -g git-flow-cli
```

Then open any Git repository and run:

```bash
flow
```

Git Flow operates on the repository of the current working directory.

Example:

```bash
cd /path/to/my-project
flow
```

## Change selector

Git Flow recognizes the following change types:

- `A` — Added
- `M` — Modified
- `D` — Deleted
- `R` — Renamed
- `C` — Copied
- `?` — Untracked

### Main shortcuts

- `↑` / `↓` — Navigate
- `Space` — Select or deselect
- `Tab` — Expand or collapse directory
- `S` — Select by status
- `F` — Filter by status
- `/` — Search by file name or path
- `V` — Preview diff
- `?` — Open help
- `Ctrl+A` — Select all files in the current scope
- `Ctrl+D` — Clear selection
- `X` — Clear selection
- `Enter` — Confirm
- `Esc` — Cancel or return

## Workflow

A typical session can include:

1. Review the current change distribution
2. Stay on the current branch or create a new one
3. Select the files to include
4. Review and confirm the commit
5. Push the branch
6. Stay, return, switch branches or integrate the current branch
7. Optionally clean up merged branches
8. Review the final session summary

Git Flow does not automatically resolve merge conflicts and does not force-delete branches.

## Development

Validate Bash syntax:

```bash
npm run check
```

Run smoke tests:

```bash
npm test
```

Run integration tests:

```bash
npm run test:integration
```

Run the complete test suite:

```bash
npm run test:all
```

## Project structure

```text
git-flow/
├── bin/
│   └── git-up
├── config/
│   └── defaults.sh
├── src/
│   ├── branches.sh
│   ├── change-stats.sh
│   ├── git.sh
│   ├── main.sh
│   ├── selector.sh
│   ├── ui.sh
│   └── workflow.sh
├── tests/
├── package.json
├── README.md
├── CHANGELOG.md
├── LICENSE
├── .gitignore
└── .npmignore
```

## License

Released under the MIT License.
a
