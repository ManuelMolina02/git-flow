import fs from "fs";
import path from "path";
import { getArg } from "../lib/cli";
import {
  DEAD_CODE_REPORT_PATH,
  REFERENCE_GRAPH_PATH,
  ROOT,
  SYMBOL_INDEX_PATH,
} from "../lib/constants";
import { nowPtBr, writeTextFile } from "../lib/fs-utils";
import type {
  DeadCodeAnalysisOptions,
  DeadCodeAnalysisResult,
  DeadCodeSymbol,
  IndexedSymbol,
  IndexedSymbolKind,
  ReferenceGraph,
  ReferenceNode,
} from "../lib/types";

/**
 * Padrões glob padrão para evitar falsos positivos em entry points,
 * barrel files (index), definições de tipo, configurações e testes.
 */
export const DEFAULT_DEAD_CODE_IGNORE_PATTERNS: readonly string[] = [
  // Next.js App Router / Pages Router entry points
  "**/page.tsx",
  "**/page.ts",
  "**/layout.tsx",
  "**/layout.ts",
  "**/route.ts",
  "**/route.tsx",
  "**/loading.tsx",
  "**/error.tsx",
  "**/global-error.tsx",
  "**/not-found.tsx",
  "**/template.tsx",
  "**/default.tsx",
  "**/middleware.ts",
  // Module barrel / entry points
  "**/index.ts",
  "**/index.tsx",
  // Type definitions, configs and test suites
  "**/*.d.ts",
  "**/*.config.ts",
  "**/*.config.mjs",
  "**/*.test.ts",
  "**/*.test.tsx",
  "**/*.spec.ts",
  "**/*.spec.tsx",
];

/** Normaliza um caminho relativo para comparação (barras `/` e sem prefixo `./`). */
function normalizeRelativePath(filePath: string): string {
  return filePath.replace(/\\/g, "/").replace(/^\.\//, "");
}

/** Converte um padrão glob (`**`, `*`, `?`) em RegExp ancorada. */
function globToRegExp(pattern: string): RegExp {
  const normalized = normalizeRelativePath(pattern);
  let regexStr = "^";

  for (let i = 0; i < normalized.length; i++) {
    const char = normalized[i]!;
    const next = normalized[i + 1];
    const afterNext = normalized[i + 2];

    if (char === "*" && next === "*") {
      if (afterNext === "/") {
        // `**/` casa zero ou mais segmentos de diretório
        regexStr += "(?:.+/)?";
        i += 2;
      } else {
        regexStr += ".*";
        i += 1;
      }
    } else if (char === "*") {
      regexStr += "[^/]*";
    } else if (char === "?") {
      regexStr += "[^/]";
    } else if (/[.+^${}()|[\]\\]/.test(char)) {
      regexStr += `\\${char}`;
    } else {
      regexStr += char;
    }
  }

  regexStr += "$";
  return new RegExp(regexStr);
}

/** Verifica se `filePath` corresponde a um padrão glob. */
export function matchesGlobPattern(filePath: string, pattern: string): boolean {
  const normalizedPath = normalizeRelativePath(filePath);
  return globToRegExp(pattern).test(normalizedPath);
}

/** Extrai o diretório normalizado de um caminho de arquivo (ex: `./src/utils` ou `.`). */
function extractFolder(filePath: string): string {
  const normalized = normalizeRelativePath(filePath);
  const dir = path.posix.dirname(normalized);
  return dir === "." ? "." : `./${dir}`;
}

/**
 * Verifica se um símbolo deve ser ignorado pela análise de dead code
 * com base nos padrões glob de entry points ou na safe list explícita.
 */
export function shouldIgnoreSymbol(
  symbol: Pick<IndexedSymbol, "id" | "file">,
  ignorePatterns: readonly string[],
  safeList: readonly string[],
): boolean {
  const normalizedFile = normalizeRelativePath(symbol.file);
  const normalizedId = normalizeRelativePath(symbol.id);

  for (const safeEntry of safeList) {
    const normalizedSafe = normalizeRelativePath(safeEntry);
    if (normalizedFile === normalizedSafe || normalizedId === normalizedSafe) {
      return true;
    }
  }

  for (const pattern of ignorePatterns) {
    if (matchesGlobPattern(normalizedFile, pattern)) {
      return true;
    }
  }

  return false;
}

/** Gera o relatório Markdown legível de símbolos órfãos agrupados por pasta. */
export function formatDeadCodeReport(params: {
  totalExported: number;
  ignoredCount: number;
  analyzedCount: number;
  orphans: DeadCodeSymbol[];
  groupedByFolder: Record<string, DeadCodeSymbol[]>;
  generatedAt?: string | undefined;
}): string {
  const {
    totalExported,
    ignoredCount,
    analyzedCount,
    orphans,
    groupedByFolder,
    generatedAt = nowPtBr(),
  } = params;

  const folders = Object.keys(groupedByFolder).sort((a, b) =>
    a.localeCompare(b),
  );

  const countByKind = new Map<IndexedSymbolKind, number>();
  for (const orphan of orphans) {
    countByKind.set(orphan.kind, (countByKind.get(orphan.kind) ?? 0) + 1);
  }

  const lines: string[] = [];

  lines.push("# Dead Code Analysis (Símbolos Órfãos)");
  lines.push("");
  lines.push(`> Gerado em: ${generatedAt}`);
  lines.push("");
  lines.push("## Summary");
  lines.push("");
  lines.push(`- **Total Orphans Found:** ${orphans.length}`);
  lines.push(`- **Total Exported Symbols:** ${totalExported}`);
  lines.push(`- **Ignored (Entry Points / Safe List):** ${ignoredCount}`);
  lines.push(`- **Exported Symbols Analyzed:** ${analyzedCount}`);
  lines.push(`- **Folders Affected:** ${folders.length}`);
  lines.push("");

  if (countByKind.size > 0) {
    lines.push("### Breakdown by Symbol Kind");
    lines.push("");
    lines.push("| Symbol Kind | Orphans |");
    lines.push("| --- | ---: |");
    const sortedKinds = Array.from(countByKind.entries()).sort(
      (a, b) => b[1] - a[1] || a[0].localeCompare(b[0]),
    );
    for (const [kind, count] of sortedKinds) {
      lines.push(`| \`${kind}\` | ${count} |`);
    }
    lines.push("");
  }

  if (orphans.length === 0) {
    lines.push("---");
    lines.push("");
    lines.push(
      "Nenhum símbolo órfão encontrado. Todos os símbolos exportados analisados possuem dependentes no grafo de referências.",
    );
    lines.push("");
    return lines.join("\n");
  }

  lines.push("---");
  lines.push("");

  for (const folder of folders) {
    const items = groupedByFolder[folder] ?? [];
    lines.push(`## \`${folder}\` (${items.length})`);
    lines.push("");
    lines.push("| Symbol Name | Kind | File Path | Line |");
    lines.push("| --- | --- | --- | ---: |");

    for (const item of items) {
      const displayName = item.defaultExport
        ? `\`${item.name}\` *(default)*`
        : `\`${item.name}\``;
      lines.push(
        `| ${displayName} | \`${item.kind}\` | \`${item.file}\` | ${item.line} |`,
      );
    }

    lines.push("");
  }

  return lines.join("\n");
}

/**
 * Analisa `symbol-index.json` e `reference-graph.json` para identificar símbolos
 * exportados com zero dependentes (Dead Code / Símbolos Órfãos) e gera
 * o relatório Markdown em `flow/reports/dead-code.md`.
 */
export function analyzeDeadCode(
  options: DeadCodeAnalysisOptions = {},
): DeadCodeAnalysisResult {
  const root = options.root ?? ROOT;
  const indexFile =
    options.indexFile ??
    (options.root
      ? path.join(root, "flow", "mapping", "symbol-index.json")
      : SYMBOL_INDEX_PATH);
  const graphFile =
    options.graphFile ??
    (options.root
      ? path.join(root, "flow", "architecture", "reference-graph.json")
      : REFERENCE_GRAPH_PATH);
  const outputPath =
    options.outputFile ??
    (options.root
      ? path.join(root, "flow", "reports", "dead-code.md")
      : DEAD_CODE_REPORT_PATH);

  if (!fs.existsSync(indexFile)) {
    throw new Error(
      `symbol-index.json não encontrado em '${indexFile}'. Gere o índice de símbolos primeiro.`,
    );
  }

  if (!fs.existsSync(graphFile)) {
    throw new Error(
      `reference-graph.json não encontrado em '${graphFile}'. Gere o grafo de referências primeiro.`,
    );
  }

  console.log(
    "[DeadCode] Carregando symbol-index.json e reference-graph.json...",
  );
  const symbols: IndexedSymbol[] = JSON.parse(
    fs.readFileSync(indexFile, "utf8"),
  );
  const graph: ReferenceGraph = JSON.parse(fs.readFileSync(graphFile, "utf8"));

  const nodeMap = new Map<string, ReferenceNode>();
  for (const node of graph.nodes) {
    nodeMap.set(node.id, node);
  }

  const includeDefaultIgnores = options.includeDefaultIgnores ?? true;
  const activePatterns: string[] = [
    ...(includeDefaultIgnores ? DEFAULT_DEAD_CODE_IGNORE_PATTERNS : []),
    ...(options.ignorePatterns ?? []),
  ];
  const safeList = options.safeList ?? [];

  const exportedSymbols = symbols.filter((sym) => sym.exported === true);
  let ignoredCount = 0;
  const orphans: DeadCodeSymbol[] = [];

  for (const sym of exportedSymbols) {
    if (shouldIgnoreSymbol(sym, activePatterns, safeList)) {
      ignoredCount++;
      continue;
    }

    const refNode = nodeMap.get(sym.id);
    const dependentsCount = refNode ? refNode.dependents.length : 0;

    if (dependentsCount === 0) {
      orphans.push({
        id: sym.id,
        name: sym.name,
        kind: sym.kind,
        category: sym.category,
        file: sym.file,
        folder: extractFolder(sym.file),
        line: sym.line,
        defaultExport: sym.defaultExport,
      });
    }
  }

  orphans.sort(
    (a, b) =>
      a.folder.localeCompare(b.folder) ||
      a.file.localeCompare(b.file) ||
      a.line - b.line ||
      a.name.localeCompare(b.name),
  );

  const groupedByFolder: Record<string, DeadCodeSymbol[]> = {};
  for (const orphan of orphans) {
    if (!groupedByFolder[orphan.folder]) {
      groupedByFolder[orphan.folder] = [];
    }
    groupedByFolder[orphan.folder]!.push(orphan);
  }

  const analyzedCount = exportedSymbols.length - ignoredCount;

  const report = formatDeadCodeReport({
    totalExported: exportedSymbols.length,
    ignoredCount,
    analyzedCount,
    orphans,
    groupedByFolder,
  });

  writeTextFile(outputPath, report);

  console.log(
    `[DeadCode] Relatório gerado em '${outputPath}'! Órfãos encontrados: ${orphans.length} (Exportados: ${exportedSymbols.length}, Ignorados: ${ignoredCount}).`,
  );

  return {
    totalExported: exportedSymbols.length,
    ignoredCount,
    analyzedCount,
    orphans,
    groupedByFolder,
    outputPath,
  };
}

// Execução direta via CLI se chamado como script principal
if (require.main === module) {
  const safeArg = getArg("safe-list");
  const ignoreArg = getArg("ignore");

  const safeList = safeArg
    ? safeArg
        .split(",")
        .map((s) => s.trim())
        .filter(Boolean)
    : undefined;
  const ignorePatterns = ignoreArg
    ? ignoreArg
        .split(",")
        .map((s) => s.trim())
        .filter(Boolean)
    : undefined;

  analyzeDeadCode({
    root: ROOT,
    safeList,
    ignorePatterns,
  });
}
