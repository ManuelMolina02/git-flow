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
  <a href="https://manuelmolina02.github.io/git-flow/">
    <img src="https://img.shields.io/badge/Interactive_Docs-Live_TUI_Simulator_%26_Reference-10b981?style=for-the-badge&logo=githubpages&logoColor=white" alt="Interactive Documentation on GitHub Pages" />
  </a>
</p>

<p>
  <sub>Explore the <strong>4-step live TUI simulator</strong>, searchable keyboard shortcuts, semantic slicing guide, and configuration reference on <a href="https://manuelmolina02.github.io/git-flow/"><strong>GitHub Pages</strong></a> (or locally via <a href="./docs/index.html"><code>docs/index.html</code></a>).</sub>
</p>

<br />

<p>
  <a href="https://www.npmjs.com/package/@manuel.molinaa/git-flow-cli">
    <img src="https://img.shields.io/npm/v/@manuel.molinaa/git-flow-cli?style=flat-square&color=10b981&label=npm" alt="npm version" />
  </a>
  <img src="https://img.shields.io/badge/node-%3E%3D18.0.0-10b981?style=flat-square" alt="Node >= 18" />
  <img src="https://img.shields.io/badge/TUI-Pure%20Bash%20%2B%20ANSI-0f172a?style=flat-square" alt="Pure Bash TUI" />
  <img src="https://img.shields.io/badge/Engine-TypeScript%20AST-3178c6?style=flat-square" alt="TypeScript AST" />
  <a href="./LICENSE">
    <img src="https://img.shields.io/badge/license-MIT-64748b?style=flat-square" alt="MIT License" />
  </a>
</p>

</div>

---

## Installation &amp; Usage

```bash
# Install globally
npm install -g @manuel.molinaa/git-flow-cli

# Navigate to any Git repository and launch the interactive TUI
cd /path/to/my-project
gitflow

# Update to the latest version
npm update -g @manuel.molinaa/git-flow-cli

# Uninstall
npm uninstall -g @manuel.molinaa/git-flow-cli
```

> [!TIP]
> **Language Support:** The interactive Git workflow (`gitflow`) works in **any Git repository** regardless of language (Python, Java, Go, Rust, JS/TS, etc.). The AST Context &amp; Audit Engine (`init`, `context`, `audit`, `recover`) is specialized for **TypeScript / JavaScript** codebases (`tsconfig.json`).

---

## CLI Subcommands

| Command           | Purpose                                                                                  | Primary Outputs                                                            |
| :---------------- | :--------------------------------------------------------------------------------------- | :------------------------------------------------------------------------- |
| `gitflow init`    | Generates a clean `context.config.json` template in the project root                     | `context.config.json`                                                      |
| `gitflow context` | Runs the full context &amp; audit orchestrator                                           | `docs/mapping/`, `docs/architecture/`, `docs/reports/`                     |
| `gitflow audit`   | Runs TypeScript AST/TypeChecker broken-import diagnostics (and optional dead-code check) | `docs/reports/broken-imports.*`, `module-summary.json`, `recovery-plan.md` |
| `gitflow recover` | Searches Git history for missing exported symbols and extracts AST declarations          | `docs/reports/recovery/<Symbol>.ts`                                        |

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