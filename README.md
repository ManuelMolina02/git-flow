<a id="top"></a>

<div align="center">

<p>
  <a href="https://manuelmolina02.github.io/git-flow/#overview" target="_blank" rel="noopener noreferrer">
    <img src="https://raw.githubusercontent.com/ManuelMolina02/git-flow/master/docs/assets/readme-hero.svg" width="100%" alt="GitFlow — Interactive Git TUI &amp; AST Context Engine" />
  </a>
</p>

<p>
  <a href="https://manuelmolina02.github.io/git-flow/#overview" target="_blank" rel="noopener noreferrer">
    <img src="https://img.shields.io/badge/Interactive_Docs-Live_TUI_Simulator_%26_Reference-10b981?style=for-the-badge&logo=githubpages&logoColor=white" alt="Interactive Documentation on GitHub Pages" />
  </a>
</p>

<p>
  <sub>Explore the <strong>4-step live TUI simulator</strong>, visual workflow tree, semantic slicing guide, and configuration reference on <a href="https://manuelmolina02.github.io/git-flow/#overview" target="_blank" rel="noopener noreferrer"><strong>GitHub Pages</strong></a>.</sub>
</p>

<br />

<p>
  <a href="https://www.npmjs.com/package/gitflow-engine" target="_blank" rel="noopener noreferrer">
    <img src="https://img.shields.io/npm/v/gitflow-engine?style=flat-square&color=10b981&label=npm" alt="npm version" />
  </a>
  <img src="https://img.shields.io/badge/node-%3E%3D18.0.0-10b981?style=flat-square" alt="Node >= 18" />
  <img src="https://img.shields.io/badge/TUI-Pure%20Bash%20%2B%20ANSI-0f172a?style=flat-square" alt="Pure Bash TUI" />
  <img src="https://img.shields.io/badge/Engine-TypeScript%20AST-3178c6?style=flat-square" alt="TypeScript AST" />
  <a href="https://github.com/ManuelMolina02/git-flow/blob/master/LICENSE" target="_blank" rel="noopener noreferrer">
    <img src="https://img.shields.io/badge/license-MIT-64748b?style=flat-square" alt="MIT License" />
  </a>
</p>

</div>

---

## Installation &amp; Usage

```bash
# Install globally
npm install -g gitflow-engine

# Navigate to any Git repository and launch the interactive TUI
cd /path/to/my-project
gitflow

# Update to the latest version
npm update -g gitflow-engine

# Uninstall
npm uninstall -g gitflow-engine
```

> [!TIP]
> **Language Support:** The interactive Git workflow (`gitflow`) works in **any Git repository** regardless of language (Python, Java, Go, Rust, JS/TS, etc.). The AST Context &amp; Audit Engine (`init`, `context`, `audit`, `recover`) is specialized for **TypeScript / JavaScript** codebases (`tsconfig.json`).

---

## CLI Subcommands

| Command           | Purpose                                                                                  | Primary Outputs                                                            |
| :---------------- | :--------------------------------------------------------------------------------------- | :------------------------------------------------------------------------- |
| `gitflow` / `save`| Launches the interactive Git commit, branch, push, and integration TUI                   | Staged commits, branch sync/merge                                          |
| `gitflow revise`  | Interactive AST broken-import, dead-code &amp; recovery TUI with transactional `tsc` Verify &amp; Rollback | In-place AST fixes, `context.config.json`, `flow/reports/revise-journal.json` |
| `gitflow init`    | Generates a clean `context.config.json` template in the project root                     | `context.config.json`                                                      |
| `gitflow context` | Runs the full context &amp; audit orchestrator (including `symbol-usages.*`)              | `flow/mapping/symbol-{index,usages}.*`, `flow/architecture/`, `flow/reports/` |
| `gitflow audit`   | Runs TypeScript AST/TypeChecker broken-import diagnostics (and optional dead-code check) | `flow/reports/broken-imports.*`, `module-summary.json`, `recovery-plan.md` |
| `gitflow recover` | Interactive recovery TUI in TTY (`--headless` / `--no-tui` for batch Git AST recovery)   | `flow/reports/recovery/<Symbol>.ts` or restored module exports             |

---

<div align="center">

Released under the <a href="https://github.com/ManuelMolina02/git-flow/blob/master/LICENSE" target="_blank" rel="noopener noreferrer"><strong>MIT License</strong></a>.

<p>
  <a href="https://manuelmolina02.github.io/git-flow/#overview" target="_blank" rel="noopener noreferrer">Interactive Docs</a>
  &nbsp;&nbsp;•&nbsp;&nbsp;
  <a href="https://www.npmjs.com/package/gitflow-engine" target="_blank" rel="noopener noreferrer">NPM</a>
  &nbsp;&nbsp;•&nbsp;&nbsp;
  <a href="https://github.com/ManuelMolina02/git-flow" target="_blank" rel="noopener noreferrer">GitHub</a>
  &nbsp;&nbsp;•&nbsp;&nbsp;
  <a href="#top">↑ Back to top</a>
</p>

</div>
