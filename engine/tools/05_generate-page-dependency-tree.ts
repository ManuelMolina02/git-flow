import fs from "fs";
import path from "path";
import ts from "typescript";
import {
  CODE_EXTENSIONS,
  DEPENDENCY_TREE_PATH,
  ROOT,
} from "../lib/constants";
import { normalizePath, writeTextFile, nowPtBr } from "../lib/fs-utils";
import { parseImports, formatImportNames } from "../lib/imports";
import type { ImportResolution, PageDependencyStats } from "../lib/types";

export interface GeneratePageDependencyTreeOptions {
  root?: string;
  pages?: string[];
  outputFile?: string;
  maxDepth?: number;
  includeExternalImports?: boolean;
}

function isInternalSource(source: string): boolean {
  return source.startsWith("@/") || source.startsWith(".");
}

function isCodeFile(filePath: string): boolean {
  return CODE_EXTENSIONS.includes(path.extname(filePath));
}

function resolveImport(
  source: string,
  fromFile: string,
  root: string,
): ImportResolution {
  if (!isInternalSource(source)) {
    return {
      type: "external",
      resolvedPath: null,
    };
  }

  let basePath: string;
  if (source.startsWith("@/")) {
    basePath = path.join(root, source.slice(2));
  } else {
    basePath = path.resolve(path.dirname(fromFile), source);
  }

  const directCandidate = path.extname(basePath) ? basePath : null;
  if (directCandidate && fs.existsSync(directCandidate)) {
    return {
      type: isCodeFile(directCandidate) ? "internal" : "asset",
      resolvedPath: directCandidate,
    };
  }

  for (const extension of CODE_EXTENSIONS) {
    const candidate = `${basePath}${extension}`;
    if (fs.existsSync(candidate)) {
      return {
        type: "internal",
        resolvedPath: candidate,
      };
    }
  }

  if (fs.existsSync(basePath) && fs.statSync(basePath).isDirectory()) {
    for (const extension of CODE_EXTENSIONS) {
      const candidate = path.join(basePath, `index${extension}`);
      if (fs.existsSync(candidate)) {
        return {
          type: "internal",
          resolvedPath: candidate,
        };
      }
    }
  }

  return {
    type: "unresolved",
    resolvedPath: null,
  };
}

function classifyFile(filePath: string, root: string): string {
  if (!filePath) return "unresolved";

  const normalized = normalizePath(filePath, root);

  if (normalized.startsWith("./app/") && normalized.endsWith("/page.tsx")) {
    return "page";
  }
  if (normalized.startsWith("./components/features/")) {
    return "feature component";
  }
  if (normalized.startsWith("./components/global/")) {
    return "global component";
  }
  if (normalized.startsWith("./components/ui/")) {
    return "ui component";
  }
  if (normalized.startsWith("./hooks/")) {
    return "hook";
  }
  if (normalized.startsWith("./lib/types/")) {
    return "types";
  }
  if (normalized.startsWith("./lib/utils/")) {
    return "utils";
  }
  if (normalized.startsWith("./lib/services/")) {
    return "service";
  }
  if (normalized.startsWith("./lib/")) {
    return "lib";
  }

  return "internal";
}

function collectFileImports(filePath: string) {
  if (!fs.existsSync(filePath)) return [];
  const content = fs.readFileSync(filePath, "utf8");
  const sourceFile = ts.createSourceFile(
    filePath,
    content,
    ts.ScriptTarget.Latest,
    true,
  );
  const parsed = parseImports(sourceFile);

  return parsed.map((imp) => ({
    kind: imp.kind,
    source: imp.source,
    names: formatImportNames(imp, { typePrefix: true }),
    line: imp.line,
  }));
}

function formatImportLabel(
  importItem: { kind: string; source: string; names: string[] },
  resolution: ImportResolution,
  root: string,
): string {
  const names = importItem.names.join(", ");
  const dynamicLabel = importItem.kind === "dynamic" ? " dynamic" : "";

  if (resolution.type === "external") {
    return `${importItem.source} -> [${names}] [external${dynamicLabel}]`;
  }

  if (resolution.type === "asset") {
    return `${importItem.source} -> ${normalizePath(resolution.resolvedPath, root)} -> [${names}] [asset${dynamicLabel}]`;
  }

  if (resolution.type === "unresolved") {
    return `${importItem.source} -> [${names}] [unresolved${dynamicLabel}]`;
  }

  if (resolution.type === "internal") {
    return `${importItem.source} -> ${normalizePath(resolution.resolvedPath, root)} -> [${names}] [${classifyFile(
      resolution.resolvedPath,
      root,
    )}${dynamicLabel}]`;
  }

  return `${importItem.source} -> [${names}] [${resolution.type}${dynamicLabel}]`;
}

function treePrefix(levels: boolean[], isLast: boolean): string {
  if (levels.length === 0) return "";
  const prefix = levels
    .slice(0, -1)
    .map((levelIsLast) => (levelIsLast ? "    " : "│   "))
    .join("");
  return `${prefix}${isLast ? "└── " : "├── "}`;
}

export function generatePageDependencyTree(
  options: GeneratePageDependencyTreeOptions = {},
): {
  pagesAnalyzed: number;
  outputPath: string | null;
} {
  const root = options.root ?? ROOT;
  const maxDepth = options.maxDepth ?? 14;
  const includeExternal = options.includeExternalImports ?? false;

  const pageFiles = (options.pages ?? [])
    .map((file) => path.join(root, file))
    .filter((file) => fs.existsSync(file));

  if (pageFiles.length === 0) {
    console.log(
      "Nenhuma página configurada/encontrada para dependency tree. Etapa ignorada.",
    );
    return {
      pagesAnalyzed: 0,
      outputPath: null,
    };
  }

  const outputFile = options.outputFile ?? DEPENDENCY_TREE_PATH;

  function buildTreeLines(
    filePath: string,
    buffer: string[],
    opts: {
      levels?: boolean[];
      expanded?: Set<string>;
      ancestors?: string[];
      importedBy?: string | null;
      line?: number | null;
    } = {},
  ) {
    const {
      levels = [],
      expanded = new Set<string>(),
      ancestors = [],
      importedBy = null,
      line = null,
    } = opts;

    const normalized = normalizePath(filePath, root);
    const kind = classifyFile(filePath, root);
    const currentPrefix = treePrefix(levels.slice(0, -1), levels.at(-1) ?? true);

    if (importedBy) {
      buffer.push(`${currentPrefix}${importedBy}${line ? ` [line ${line}]` : ""}`);
    } else {
      buffer.push(`${normalized} [${kind}]`);
    }

    if (ancestors.includes(filePath)) {
      const cyclePrefix = treePrefix(levels, true);
      buffer.push(`${cyclePrefix}${normalized} [cycle detected]`);
      return;
    }

    if (expanded.has(filePath)) {
      const repeatedPrefix = treePrefix(levels, true);
      buffer.push(`${repeatedPrefix}${normalized} [already mapped above]`);
      return;
    }

    if (levels.length > maxDepth) {
      const maxPrefix = treePrefix(levels, true);
      buffer.push(`${maxPrefix}${normalized} [max depth reached]`);
      return;
    }

    expanded.add(filePath);

    const imports = collectFileImports(filePath).filter((importItem) => {
      if (includeExternal) return true;
      return isInternalSource(importItem.source);
    });

    imports.forEach((importItem, index) => {
      const isLast = index === imports.length - 1;
      const resolution = resolveImport(importItem.source, filePath, root);
      const label = formatImportLabel(importItem, resolution, root);

      if (resolution.type !== "internal") {
        buffer.push(
          `${treePrefix([...levels, isLast], true)}${label} [line ${importItem.line}]`,
        );
        return;
      }

      buildTreeLines(resolution.resolvedPath, buffer, {
        levels: [...levels, isLast],
        expanded,
        ancestors: [...ancestors, filePath],
        importedBy: label,
        line: importItem.line,
      });
    });
  }

  function collectStatsForPage(pageFile: string): PageDependencyStats {
    const expanded = new Set<string>();
    const queue = [pageFile];
    const internalFiles = new Set<string>();
    const importsByCategory = new Map<string, number>();

    while (queue.length > 0) {
      const current = queue.shift();
      if (!current || expanded.has(current)) continue;

      expanded.add(current);
      internalFiles.add(current);

      for (const importItem of collectFileImports(current)) {
        const resolution = resolveImport(importItem.source, current, root);
        const category =
          resolution.type === "internal"
            ? classifyFile(resolution.resolvedPath, root)
            : resolution.type;

        importsByCategory.set(
          category,
          (importsByCategory.get(category) ?? 0) + 1,
        );

        if (
          resolution.type === "internal" &&
          !expanded.has(resolution.resolvedPath)
        ) {
          queue.push(resolution.resolvedPath);
        }
      }
    }

    return {
      internalFilesCount: internalFiles.size,
      importsByCategory: [...importsByCategory.entries()].sort((a, b) =>
        a[0].localeCompare(b[0]),
      ),
    };
  }

  const lines: string[] = [];
  lines.push("# Page Dependency Tree");
  lines.push("");
  lines.push(
    "Árvore recursiva de dependências internas iniciada a partir das páginas ativas do sistema.",
  );
  lines.push("");
  lines.push(`Gerado em: ${nowPtBr()}`);
  lines.push("");
  lines.push("## Páginas analisadas");
  lines.push("");

  for (const pageFile of pageFiles) {
    lines.push(`- ${normalizePath(pageFile, root)}`);
  }

  lines.push("");
  lines.push("## Observações");
  lines.push("");
  lines.push(
    "- A árvore parte exclusivamente dos arquivos `page.tsx` configurados no script.",
  );
  lines.push("- Imports externos ficam ocultos por padrão.");
  lines.push("- Imports dinâmicos são marcados como `dynamic`.");
  lines.push(
    "- Arquivos repetidos na mesma árvore são marcados como `already mapped above` para evitar expansão infinita.",
  );
  lines.push("- Ciclos de importação são marcados como `cycle detected`.");
  lines.push("");

  for (const pageFile of pageFiles) {
    const stats = collectStatsForPage(pageFile);

    lines.push("---");
    lines.push("");
    lines.push(`## ${normalizePath(pageFile, root)}`);
    lines.push("");
    lines.push("### Resumo");
    lines.push("");
    lines.push(`- Arquivos internos alcançados: ${stats.internalFilesCount}`);
    lines.push("- Imports por categoria:");

    for (const [category, count] of stats.importsByCategory) {
      lines.push(`  - ${category}: ${count}`);
    }

    lines.push("");
    lines.push("### Árvore");
    lines.push("");
    lines.push("```txt");

    const buffer: string[] = [];
    buildTreeLines(pageFile, buffer, {
      levels: [],
      expanded: new Set(),
      ancestors: [],
    });

    lines.push(...buffer);
    lines.push("```");
    lines.push("");
  }

  writeTextFile(outputFile, `${lines.join("\n")}\n`);

  console.log(`Page dependency tree gerado em: ${outputFile}`);
  console.log(`Páginas analisadas: ${pageFiles.length}`);

  return {
    pagesAnalyzed: pageFiles.length,
    outputPath: outputFile,
  };
}
