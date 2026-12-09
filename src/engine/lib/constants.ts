import path from "path";
import {
  getArg,
  getPositionalArg,
  INVOCATION_DIR,
  resolveCanonicalPath,
  resolveFromInvocation,
} from "./cli";
import { resolveWithinDir } from "./fs-utils";

const rawRoot =
  getArg("root") ??
  getPositionalArg() ??
  (process.env.PIPELINE_ROOT?.trim() || undefined) ??
  INVOCATION_DIR;

/**
 * Raiz absoluta e canônica do projeto analisado (com symlinks resolvidos).
 * Ordem de precedência:
 * `--root <dir>` → argumento posicional → env PIPELINE_ROOT → diretório de invocação (INIT_CWD/cwd).
 */
export const ROOT = resolveCanonicalPath(resolveFromInvocation(rawRoot));

// ==========================================================
// Diretórios centralizados de saída (flow/)
// ==========================================================

export const DOCS_FOLDER = path.join(ROOT, "flow");

/** Índices de símbolos, importMap e query maps do Supabase. */
export const MAPPING_FOLDER = path.join(DOCS_FOLDER, "mapping");

/** Grafo de referências e árvores de dependência de páginas. */
export const ARCHITECTURE_FOLDER = path.join(DOCS_FOLDER, "architecture");

/** Relatórios de imports quebrados, recovery-plan, snapshots de API e recovery/. */
export const REPORT_FOLDER = path.join(DOCS_FOLDER, "reports");

/** Símbolos extraídos e recuperados do histórico do Git. */
export const RECOVERY_FOLDER = path.join(REPORT_FOLDER, "recovery");

// ==========================================================
// Caminhos de artefatos em flow/mapping
// ==========================================================

export const SYMBOL_INDEX_PATH = path.join(MAPPING_FOLDER, "symbol-index.json");

export const SYMBOL_USAGES_JSON_PATH = path.join(
  MAPPING_FOLDER,
  "symbol-usages.json",
);

export const SYMBOL_USAGES_MD_PATH = path.join(
  MAPPING_FOLDER,
  "symbol-usages.md",
);

export const IMPORT_MAP_PATH = path.join(MAPPING_FOLDER, "importMap.md");

export function getSupabaseQueryMapPath(
  flow: string = "default",
  mappingFolder: string = MAPPING_FOLDER,
): string {
  return resolveWithinDir(mappingFolder, `${flow}-supabase-query-map.md`);
}

// ==========================================================
// Caminhos de artefatos em flow/architecture
// ==========================================================

export const REFERENCE_GRAPH_PATH = path.join(
  ARCHITECTURE_FOLDER,
  "reference-graph.json",
);

export const DEPENDENCY_TREE_REL_PATH = "architecture/dependency-tree.md";

export const DEPENDENCY_TREE_PATH = path.join(
  DOCS_FOLDER,
  DEPENDENCY_TREE_REL_PATH,
);

// ==========================================================
// Caminhos de artefatos em flow/reports
// ==========================================================

export const BROKEN_IMPORTS_JSON_PATH = path.join(
  REPORT_FOLDER,
  "broken-imports.json",
);

export const MODULE_SUMMARY_PATH = path.join(
  REPORT_FOLDER,
  "module-summary.json",
);

export const MISSING_MODULES_CSV_PATH = path.join(
  REPORT_FOLDER,
  "missing-modules.csv",
);

export const BROKEN_IMPORTS_MD_PATH = path.join(
  REPORT_FOLDER,
  "broken-imports.md",
);

export const RECOVERY_PLAN_PATH = path.join(REPORT_FOLDER, "recovery-plan.md");

export const DEAD_CODE_REPORT_PATH = path.join(REPORT_FOLDER, "dead-code.md");

export const REVISE_JOURNAL_REPORT_PATH = path.join(
  REPORT_FOLDER,
  "revise-journal.json",
);

export const API_SOURCE_SNAPSHOT_REL_PATH = "reports/api-source-snapshot.md";

export const API_SOURCE_SNAPSHOT_PATH = path.join(
  DOCS_FOLDER,
  API_SOURCE_SNAPSHOT_REL_PATH,
);

// ==========================================================
// Configurações de varredura e diagnóstico
// ==========================================================

export const CONTEXT_CONFIG_FILE = "context.config.json";

/** Códigos de diagnóstico do TypeScript relacionados a imports quebrados. */
export const IMPORT_ERROR_CODES: ReadonlySet<number> = new Set([
  2307, // Cannot find module
  2305, // Module has no exported member
  2459, // Module declares locally but is not exported
  2614, // No exported member (default/named)
  2724, // No exported member - suggestion
]);

/** Pastas ignoradas em toda varredura de arquivos. */
export const EXCLUDED_DIRS: ReadonlySet<string> = new Set([
  "node_modules",
  ".next",
  ".git",
  "dist",
  "build",
  "coverage",
  "flow",
  "docs",
  "reports",
]);

export const TS_EXTENSIONS: readonly string[] = [".ts", ".tsx"];

export const CODE_EXTENSIONS: readonly string[] = [
  ".ts",
  ".tsx",
  ".js",
  ".jsx",
  ".mjs",
  ".cjs",
];
