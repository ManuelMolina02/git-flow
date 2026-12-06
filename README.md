# GitFlow

Interactive Git workflow manager and architectural context/audit toolkit for the terminal.

GitFlow provides a guided interface for selecting changes, creating commits, managing branches, pushing updates and integrating work while preserving the underlying Git workflow, alongside built-in TypeScript AST analysis for broken imports, architectural mapping, and symbol recovery from Git history.

The interactive CLI is executed with:

```bash
gitflow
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
- **Automatic Preflight Guard** for TypeScript projects (`tsconfig.json`)
- **Architectural Context, Audit & Git Recovery Subcommands** (`gitflow init`, `gitflow context`, `gitflow audit`, `gitflow recover`)

## Requirements

GitFlow currently requires:

- Git
- Bash
- Node.js 18 or newer
- A terminal with ANSI escape sequence support

### Windows

On Windows, Git Bash is the recommended and currently supported environment.

## Installation

Install globally with npm:

```bash
npm install -g @manuel.molinaa/git-flow-cli
```

Then open any Git repository and run:

```bash
gitflow
```

GitFlow operates on the repository of the current working directory.

Example:

```bash
cd /path/to/my-project
gitflow
```

## Preflight Guard & Subcommands

### Automatic Preflight Guard

Whenever you run `gitflow` inside a repository that contains a `tsconfig.json`, GitFlow automatically runs a silent preflight analysis in memory (`engine/dist/root/guard.js`) before opening the interactive selector.

- No files are written to disk during preflight.
- If broken imports are detected (`broken > 0`), a discrete warning banner is displayed at the top of the TUI:
  ```text
  ⚠ 2 broken import(s) in 1 module(s) — run 'gitflow audit'
  ```

### CLI Subcommands

Before starting the interactive TUI, `gitflow` supports the following subcommands operating on the current working directory:

| Command | Description |
| :--- | :--- |
| `gitflow init` | Creates a clean `context.config.json` template in the current project root if one does not already exist. |
| `gitflow context` | Runs the complete orchestrator: generates symbol index (`docs/mapping/`), reference graph and optional dependency tree (`docs/architecture/`), broken imports audit (`docs/reports/`), and symbol recovery from Git history. |
| `gitflow audit` | Analyzes the TypeScript AST/TypeChecker for broken imports and generates detailed reports (`broken-imports.json`, `broken-imports.md`, `module-summary.json`, `missing-modules.csv`, `recovery-plan.md`) in `docs/reports/`. |
| `gitflow recover` | Uses `docs/reports/module-summary.json` (generating it first if needed) to search Git history (`git log -G`) for missing exported symbols and extracts their AST declarations into `docs/reports/recovery/`. |

## Change selector

GitFlow recognizes the following change types:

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
- `H` / `?` — Open help
- `Ctrl+A` — Select all files in the current scope
- `Ctrl+D` — Clear selection
- `X` — Clear selection
- `Enter` — Confirm
- `Esc` — Cancel or return

## Workflow

A typical session can include:

1. Review the current change distribution (and any Preflight Guard warning)
2. Stay on the current branch or create a new one
3. Select the files to include
4. Review and confirm the commit
5. Push the branch
6. Stay, return, switch branches or integrate the current branch
7. Optionally clean up merged branches
8. Review the final session summary

GitFlow does not automatically resolve merge conflicts and does not force-delete branches.

## Development

Compile the TypeScript engine:

```bash
npm run build
```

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
├── engine/
│   ├── lib/
│   ├── root/
│   ├── tools/
│   ├── utils/
│   ├── dist/
│   └── tsconfig.json
├── src/
│   ├── branches.sh
│   ├── change-stats.sh
│   ├── git.sh
│   ├── init.sh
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
