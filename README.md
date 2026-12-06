<a id="top"></a>

<div align="center">

<h1>◆ GITFLOW</h1>

<p>
  <strong>Interactive Git Workflow TUI &amp; TypeScript Architectural Context Engine</strong>
</p>

<p>
  A zero-flicker terminal workflow manager for selective commits, branch orchestration, and safe integrations — paired with a fast TypeScript AST engine for incremental symbol indexing, semantic slicing, dead code detection, and Git symbol recovery.
</p>

<p>
  <a href="https://www.npmjs.com/package/@manuel.molinaa/git-flow-cli">
    <img src="https://img.shields.io/npm/v/@manuel.molinaa/git-flow-cli?style=flat-square&color=10b981&label=npm" alt="npm version" />
  </a>
  <a href="https://www.npmjs.com/package/@manuel.molinaa/git-flow-cli">
    <img src="https://img.shields.io/npm/dm/@manuel.molinaa/git-flow-cli?style=flat-square&color=06b6d4" alt="npm downloads" />
  </a>
  <a href="https://manuelmolina02.github.io/git-flow/">
    <img src="https://img.shields.io/badge/docs-Interactive%20Site-10b981?style=flat-square" alt="Interactive Documentation" />
  </a>
  <img src="https://img.shields.io/badge/node-%3E%3D18.0.0-10b981?style=flat-square" alt="Node >= 18" />
  <img src="https://img.shields.io/badge/TUI-Pure%20Bash%20%2B%20ANSI-0f172a?style=flat-square" alt="Pure Bash TUI" />
  <img src="https://img.shields.io/badge/Engine-TypeScript%20AST-3178c6?style=flat-square" alt="TypeScript AST" />
  <a href="./LICENSE">
    <img src="https://img.shields.io/badge/license-MIT-64748b?style=flat-square" alt="MIT License" />
  </a>
</p>

<br />

<p>
  <a href="#-overview"><strong>Overview</strong></a>
  &nbsp;&nbsp;•&nbsp;&nbsp;
  <a href="#-quick-start"><strong>Quick Start</strong></a>
  &nbsp;&nbsp;•&nbsp;&nbsp;
  <a href="#-interactive-git-tui"><strong>Interactive TUI</strong></a>
  &nbsp;&nbsp;•&nbsp;&nbsp;
  <a href="#-ast-context--audit-engine"><strong>Context &amp; Audit Engine</strong></a>
  &nbsp;&nbsp;•&nbsp;&nbsp;
  <a href="#-development--architecture"><strong>Config &amp; Architecture</strong></a>
</p>

</div>

> [!NOTE]
> **🌐 Interactive Documentation:** Explore the full interactive docs — including a **4-step live TUI simulator**, searchable keyboard shortcuts, and annotated configuration — on **[GitHub Pages](https://manuelmolina02.github.io/git-flow/)** (or locally via [`docs/index.html`](./docs/index.html)).
> Deep links: [Overview](https://manuelmolina02.github.io/git-flow/#overview) · [Quick Start](https://manuelmolina02.github.io/git-flow/#quick-start) · [Interactive TUI](https://manuelmolina02.github.io/git-flow/#tui) · [Context &amp; Audit Engine](https://manuelmolina02.github.io/git-flow/#engine) · [Config &amp; Architecture](https://manuelmolina02.github.io/git-flow/#config)

---

```text
◆ GITFLOW  v2.4.0                       my-project / feature/auth-flow
✓ Branch ─── ● Select ─── ○ Commit ─── ○ Push
──────────────────────────────────────────────────────────────────────────
╭─ Change distribution ──────────────────────────────────────── 12 files ─╮
│ app         ██████████████████░░░░░░░░░░░░░░░░░░░░░░░░░░   42%   5 files│
│ components  ██████████████░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░   33%   4 files│
│ lib         ██████████░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░   25%   3 files│
╰─────────────────────────────────────────────────────────────────────────╯
Changes: A 2  M 8  D 1  R 0  C 0  ? 1
Selected: 4 / 12

  ◉ ▾ app/ (5)
❯   ├─ ◉ ▸ api/ (2)
    └─ ○ ▸ dashboard/ (3)
```

---

<a id="-quick-start"></a>

## ⚡ Quick Start

### Requirements

| Requirement  | Details                                                                                       |
| :----------- | :-------------------------------------------------------------------------------------------- |
| **Git**      | Standard Git CLI available in `PATH`                                                          |
| **Bash**     | Native on Linux/macOS; **Git Bash** recommended on Windows                                    |
| **Node.js**  | `>= 18.0.0` (required for `gitflow init`, `context`, `audit`, `recover`, and preflight guard) |
| **Terminal** | Any modern terminal with ANSI escape & UTF-8 support                                          |

### Installation & Usage

```bash
# Install globally
npm install -g @manuel.molinaa/git-flow-cli

# Navigate to any Git repository and launch the interactive TUI
cd /path/to/my-project
gitflow
```

> [!TIP]
> **Language Support:** The interactive Git workflow (`gitflow`) works in **any Git repository** regardless of language (Python, Java, Go, Rust, JS/TS, etc.). The AST Context & Audit Engine (`init`, `context`, `audit`, `recover`) is specialized for **TypeScript / JavaScript** codebases (`tsconfig.json`).

---

<a id="-overview"></a>

## ✨ Overview

<table>
  <thead>
    <tr>
      <th width="50%">🔀 Interactive Git Workflow (Universal)</th>
      <th width="50%">🧠 AST Context &amp; Audit Engine (TS / JS)</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td>
        <ul>
          <li><strong>Zero-Flicker TUI:</strong> Synchronized single-write rendering &amp; incremental cursor updates.</li>
          <li><strong>Clean Noise Suppression:</strong> Silences Git CRLF warnings &amp; push chatter on success (keeps errors visible).</li>
          <li><strong>Selective Staging:</strong> Commit only chosen files while preserving unrelated staged changes.</li>
          <li><strong>Change Distribution Card:</strong> Visual proportional breakdown by folder and status.</li>
          <li><strong>Branch Lifecycle:</strong> Create, switch, track remotes, sync with <code>pull --ff-only</code>, integrate &amp; safely clean up.</li>
          <li><strong>Safety Guards:</strong> Blocks risky switches/merges on dirty trees and never force-deletes or auto-resolves conflicts.</li>
        </ul>
      </td>
      <td>
        <ul>
          <li><strong>Automatic Preflight Guard:</strong> Silent in-memory broken-import check on startup for TS repos.</li>
          <li><strong>Incremental Indexing:</strong> SHA-1 file hashing (<code>.gitflow-cache.json</code>) skips unchanged files.</li>
          <li><strong>Reference Graph:</strong> AST + TypeChecker graph mapping <code>calls</code>, <code>uses</code>, <code>instantiates</code>, and JSX usage.</li>
          <li><strong>Semantic Slicing:</strong> Extract exact AST symbol blocks (<code>path::Symbol</code>) without file noise.</li>
          <li><strong>Dead Code Analysis:</strong> Detects unused exported symbols with entry-point &amp; safe-list filtering.</li>
          <li><strong>Git Symbol Recovery:</strong> Searches <code>git log -G</code> and extracts lost AST declarations.</li>
        </ul>
      </td>
    </tr>
  </tbody>
</table>

---

<a id="-interactive-git-tui"></a>

## 🎛 Interactive Git TUI

Running `gitflow` guides you through a clean 4-stage pipeline: **Branch → Select → Commit → Push** (plus optional **Integrate** and **Cleanup** steps).

<details open>
<summary><strong>⌨️ Keyboard Shortcuts (Change Selector)</strong></summary>

<br />

| Key                                          | Action                                 |
| :------------------------------------------- | :------------------------------------- |
| <kbd>↑</kbd> / <kbd>↓</kbd>                  | Navigate files and directories         |
| <kbd>Space</kbd>                             | Select or deselect file / directory    |
| <kbd>Tab</kbd>                               | Expand or collapse directory           |
| <kbd>S</kbd>                                 | Select all files matching a Git status |
| <kbd>F</kbd>                                 | Filter tree by Git status              |
| <kbd>/</kbd>                                 | Search by file name or path            |
| <kbd>V</kbd>                                 | Open colorized diff preview            |
| <kbd>H</kbd> / <kbd>?</kbd>                  | Toggle compact help panel              |
| <kbd>Ctrl</kbd>+<kbd>A</kbd>                 | Select all files in current scope      |
| <kbd>Ctrl</kbd>+<kbd>D</kbd> or <kbd>X</kbd> | Clear current selection                |
| <kbd>Enter</kbd>                             | Confirm selection and proceed          |
| <kbd>Esc</kbd>                               | Cancel or return                       |

</details>

<details>
<summary><strong>🏷 Recognized Git Status Indicators</strong></summary>

<br />

| Code | Meaning   |
| :--: | :-------- |
| `A`  | Added     |
| `M`  | Modified  |
| `D`  | Deleted   |
| `R`  | Renamed   |
| `C`  | Copied    |
| `?`  | Untracked |

</details>

<details>
<summary><strong>🔁 Typical Session Flow &amp; Verbose Mode</strong></summary>

<br />

1. **Preflight & Branch:** Review branch state (and any Preflight Guard warning), stay on current branch or create a new one.
2. **Select Changes:** Inspect change distribution, filter/search, preview diffs, and select files for the commit.
3. **Commit & Push:** Confirm compact file summary, write commit message, and push (setting upstream automatically for new branches).
4. **Post-Push Actions:** Stay on branch, return to origin branch, switch branches, integrate/merge into another branch, and optionally clean up merged branches.
5. **Summary Card:** Review the final framed execution summary.

> To inspect raw Git stdout/stderr during operations, run with:
>
> ```bash
> GITFLOW_VERBOSE=1 gitflow
> ```

</details>

---

<a id="-ast-context--audit-engine"></a>

## 🧠 AST Context &amp; Audit Engine

### CLI Subcommands

| Command           | Purpose                                                                                  | Primary Outputs                                                            |
| :---------------- | :--------------------------------------------------------------------------------------- | :------------------------------------------------------------------------- |
| `gitflow init`    | Generates a clean `context.config.json` template in the project root                     | `context.config.json`                                                      |
| `gitflow context` | Runs the full context &amp; audit orchestrator                                           | `docs/mapping/`, `docs/architecture/`, `docs/reports/`                     |
| `gitflow audit`   | Runs TypeScript AST/TypeChecker broken-import diagnostics (and optional dead-code check) | `docs/reports/broken-imports.*`, `module-summary.json`, `recovery-plan.md` |
| `gitflow recover` | Searches Git history for missing exported symbols and extracts AST declarations          | `docs/reports/recovery/<Symbol>.ts`                                        |

---

<details open>
<summary><strong>🛡 Automatic Preflight Guard</strong></summary>

<br />

Whenever you run `gitflow` inside a directory containing a `tsconfig.json`, GitFlow runs a fast in-memory check (`engine/dist/root/guard.js`) before opening the TUI:

- Writes **zero files** to disk during preflight.
- Displays a non-blocking banner if broken imports are found:

```text
⚠ 2 broken import(s) in 1 module(s) — run 'gitflow audit'
```

</details>

<details>
<summary><strong>⚡ Incremental Indexing, Reference Graph &amp; Mapping (<code>gitflow context</code>)</strong></summary>

<br />

- **Incremental Symbol Index (`docs/mapping/symbol-index.json`):** Computes SHA-1 hashes per file in `.gitflow-cache.json`. Unchanged files are loaded straight from cache; deleted files are pruned automatically.
- **Reference Graph (`docs/architecture/reference-graph.json`):** Uses `ts.Program` + TypeChecker to map symbol dependencies (`uses`, `calls`, `instantiates`, `instantiates_jsx`).
- **Import Map (`docs/mapping/importMap.md`):** Structured project-wide import catalog grouped by domain/folder.
- **Page Dependency Tree (`docs/architecture/dependency-tree.md`):** Recursive internal dependency tree from configured entry pages with cycle detection.
- **Supabase Query Map (`docs/mapping/<flow>-supabase-query-map.md`):** Maps `.from()`, `.select()`, filters, and mutations by domain/table.
- **API Source Snapshot (`docs/reports/api-source-snapshot.md`):** Consolidated snapshot of API route sources.

</details>

<details>
<summary><strong>🔬 Semantic Slicing (<code>--slice</code>)</strong></summary>

<br />

Extract exact AST symbol blocks (`node.getStart()` to `node.getEnd()`) instead of loading entire files into LLM prompts:

```bash
# Extract specific symbols as clean JSON slices
gitflow context --skip-docs --skip-audit \
  --slice "./src/auth/session.ts::handleLogout,./src/types/user.ts::UserProfile"

# Optional: fall back to indexed line if symbol moved/changed in AST
gitflow context --skip-docs --skip-audit \
  --slice "./src/auth/session.ts::handleLogout" --fallback
```

</details>

<details>
<summary><strong>🧹 Dead Code Analysis (<code>--analyze-dead-code</code>)</strong></summary>

<br />

Identifies exported symbols that have **zero dependents** in `reference-graph.json`, filtering out framework entry points (`**/page.tsx`, `**/route.ts`, `**/layout.tsx`, `**/index.ts`, `**/*.config.ts`, tests, `.d.ts`) and custom `safeList` entries:

```bash
# Run alongside full context generation
gitflow context --analyze-dead-code

# Or directly via audit
gitflow audit --analyze-dead-code
```

Generates `docs/reports/dead-code.md` grouped by folder with symbol kind, file path, and line number.

</details>

<details>
<summary><strong>⚙ Configuration (<code>context.config.json</code>)</strong></summary>

<br />

Run `gitflow init` to generate `context.config.json` and customize scan paths, dependency tree pages, dead-code exceptions, or query maps:

```json
{
  "symbolIndex": {
    "scanDirs": ["app", "src", "components", "hooks", "lib"]
  },
  "importMap": {
    "scanDirs": ["app", "src", "components", "hooks", "lib"]
  },
  "dependencyTree": {
    "pages": [],
    "output": "architecture/dependency-tree.md",
    "maxDepth": 14,
    "includeExternalImports": false
  },
  "deadCode": {
    "ignorePatterns": ["**/scripts/**"],
    "safeList": ["src/cli.ts", "./src/utils/public.ts::publicHelper"]
  }
}
```

</details>

---

<a id="-development--architecture"></a>

## 🛠 Development &amp; Architecture

<details>
<summary><strong>🧪 Scripts (Build, Lint, Tests &amp; Release)</strong></summary>

<br />

| Script            | Command                    | Description                                                                |
| :---------------- | :------------------------- | :------------------------------------------------------------------------- |
| Build Engine      | `npm run build`            | Cleans and compiles `engine/` to `engine/dist/`                            |
| Bash Check        | `npm run check`            | Validates syntax across `bin/git-up`, `config/defaults.sh`, and `src/*.sh` |
| Smoke Tests       | `npm test`                 | Runs automated ConPTY TUI &amp; Git workflow smoke suite                   |
| Integration Tests | `npm run test:integration` | Runs multi-branch, merge, push, and safety integration suite               |
| All Tests         | `npm run test:all`         | Runs smoke + integration suites                                            |
| Release           | `npm run release`          | Runs `check` + `test`, bumps patch version, and publishes to NPM           |

</details>

<details>
<summary><strong>📁 Project Structure</strong></summary>

<br />

```text
git-flow/
├── bin/
│   └── git-up                               # CLI entrypoint (TUI + Node subcommand router)
├── config/
│   └── defaults.sh                          # ANSI 256-color design tokens & screen escapes
├── src/                                     # Pure-Bash TUI & Git workflow modules
│   ├── branches.sh                          # Branch detection, switching, tracking & sync
│   ├── change-stats.sh                      # Precomputed change distribution bar widget
│   ├── git.sh                               # Git status, validation, staging & push helpers
│   ├── init.sh                              # Bootstrap, module loader & version resolution
│   ├── main.sh                              # Main session & preflight guard orchestrator
│   ├── selector.sh                          # Zero-flicker interactive file/tree selector
│   ├── ui.sh                                # Frame buffers, steppers, boxes & run_git_step
│   └── workflow.sh                          # Commit cycles, integration, cleanup & menus
├── engine/                                  # TypeScript AST Context & Audit Engine
│   ├── lib/                                 # CLI args, canonical paths, config, FS & AST utils
│   ├── root/                                # Subcommand entrypoints (context, audit, recover, init, guard)
│   ├── tools/                               # Indexer, graph, slicer, dead-code, query map, recovery
│   ├── utils/                               # Report writers & file persistence
│   ├── dist/                                # Compiled CommonJS output shipped to NPM
│   └── tsconfig.json
├── docs/                                    # Interactive HTML/CSS/JS documentation site (GitHub Pages)
│   ├── index.html                           # Zero-build documentation app with TUI simulator
│   └── assets/                              # Pure CSS3 theme & Vanilla JS interactions
├── tests/                                   # Smoke, integration, transaction & ConPTY suites
├── package.json
├── CHANGELOG.md
├── LICENSE
└── README.md
```

</details>

---

<div align="center">

Released under the <a href="./LICENSE"><strong>MIT License</strong></a>.

<p>
  <a href="https://manuelmolina02.github.io/git-flow/">Interactive Docs</a>
  &nbsp;&nbsp;•&nbsp;&nbsp;
  <a href="https://www.npmjs.com/package/@manuel.molinaa/git-flow-cli">NPM</a>
  &nbsp;&nbsp;•&nbsp;&nbsp;
  <a href="https://github.com/ManuelMolina02/git-flow">GitHub</a>
  &nbsp;&nbsp;•&nbsp;&nbsp;
  <a href="#top">↑ Back to top</a>
</p>

</div>
