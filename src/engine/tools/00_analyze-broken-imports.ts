import path from "path";
import ts from "typescript";
import { IMPORT_ERROR_CODES, ROOT } from "../lib/constants";
import { normalizeRelativePosix } from "../lib/fs-utils";
import { parseImports } from "../lib/imports";
import { createProjectProgram } from "../lib/program";
import type {
  AnalysisResult,
  BrokenImport,
  ImportInfo,
  ModuleSummary,
} from "../lib/types";

// ==========================================================
// PARTE 1/2
// Coleta de imports via AST
// ==========================================================

function collectImports(
  sourceFiles: readonly ts.SourceFile[],
  root: string,
): Map<string, ImportInfo[]> {
  const importMap = new Map<string, ImportInfo[]>();

  for (const source of sourceFiles) {
    const imports = parseImports(source)
      .filter((imp) => imp.kind === "static")
      .map(
        (imp): ImportInfo => ({
          module: imp.source,
          // nome exportado pelo módulo (antes do `as`), que é o que precisa ser recuperado
          named: imp.named.map((binding) => binding.imported),
          defaultImport: imp.defaultImport,
          namespaceImport: imp.namespaceImport,
          file: normalizeRelativePosix(source.fileName, root),
          folder: normalizeRelativePosix(path.dirname(source.fileName), root),
          line: imp.line,
          column: imp.column,
        }),
      );

    if (imports.length) importMap.set(source.fileName, imports);
  }

  return importMap;
}

// ==========================================================
// PARTE 2/2
// Diagnósticos + Recovery Index
// ==========================================================

function addModuleSummary(
  moduleSummary: Map<string, ModuleSummary>,
  issue: BrokenImport,
) {
  let summary = moduleSummary.get(issue.module);

  if (!summary) {
    summary = {
      module: issue.module,
      occurrences: 0,
      files: new Set(),
      folders: new Set(),
      namedExports: new Set(),
      defaultExports: new Set(),
      namespaceImports: new Set(),
    };

    moduleSummary.set(issue.module, summary);
  }

  summary.occurrences++;

  summary.files.add(issue.file);

  summary.folders.add(issue.folder);

  if (issue.brokenSymbol) {
    if (issue.defaultImport === issue.brokenSymbol) {
      summary.defaultExports.add(issue.brokenSymbol);
    } else {
      summary.namedExports.add(issue.brokenSymbol);
    }
    return;
  }

  issue.named.forEach((v) => summary.namedExports.add(v));

  if (issue.defaultImport) {
    summary.defaultExports.add(issue.defaultImport);
  }

  if (issue.namespaceImport) {
    summary.namespaceImports.add(issue.namespaceImport);
  }
}

/**
 * Analisa o projeto em `root` e retorna os imports quebrados,
 * agregados por módulo e por pasta. Não grava nenhum arquivo.
 * Aceita um ts.Program já criado para evitar recompilar o projeto.
 */
export function analyzeBrokenImports(
  root: string = ROOT,
  program: ts.Program = createProjectProgram(root),
): AnalysisResult {

  const sourceFiles = program
    .getSourceFiles()
    .filter(
      (sf) => !sf.isDeclarationFile && !sf.fileName.includes("node_modules"),
    );

  const importMap = collectImports(sourceFiles, root);

  let importCount = 0;

  for (const list of importMap.values()) {
    importCount += list.length;
  }

  const diagnostics = ts.getPreEmitDiagnostics(program);

  const brokenImports: BrokenImport[] = [];

  const moduleSummary = new Map<string, ModuleSummary>();

  const folderSummary = new Map<string, number>();

  for (const diagnostic of diagnostics) {
    if (!IMPORT_ERROR_CODES.has(diagnostic.code)) continue;

    if (!diagnostic.file) continue;

    const imports = importMap.get(diagnostic.file.fileName);

    if (!imports) continue;

    const position = diagnostic.file.getLineAndCharacterOfPosition(
      diagnostic.start ?? 0,
    );

    const diagnosticLine = position.line + 1;

    const matchedImport =
      imports.find((i) => i.line === diagnosticLine) ??
      imports.find((i) => Math.abs(i.line - diagnosticLine) <= 2);

    if (!matchedImport) continue;

    const message = ts.flattenDiagnosticMessageText(diagnostic.messageText, "\n");
    let brokenSymbol: string | undefined;
    if (diagnostic.code !== 2307) {
      const spanText =
        diagnostic.start !== undefined && diagnostic.length !== undefined
          ? diagnostic.file.text
              .slice(diagnostic.start, diagnostic.start + diagnostic.length)
              .trim()
          : "";
      const candidate =
        /^[A-Za-z_$][\w$]*$/.test(spanText)
          ? spanText
          : message.match(/'([A-Za-z_$][\w$]*)'/)?.[1];
      if (
        candidate &&
        (matchedImport.named.includes(candidate) ||
          matchedImport.defaultImport === candidate)
      ) {
        brokenSymbol = candidate;
      }
    }

    const issue: BrokenImport = {
      module: matchedImport.module,
      file: matchedImport.file,
      folder: matchedImport.folder,
      line: matchedImport.line,
      column: matchedImport.column,
      message,
      code: diagnostic.code,
      named: matchedImport.named,
      defaultImport: matchedImport.defaultImport,
      namespaceImport: matchedImport.namespaceImport,
      brokenSymbol,
    };

    brokenImports.push(issue);

    addModuleSummary(moduleSummary, issue);

    folderSummary.set(issue.folder, (folderSummary.get(issue.folder) ?? 0) + 1);
  }

  brokenImports.sort((a, b) => {
    if (a.folder !== b.folder) {
      return a.folder.localeCompare(b.folder);
    }

    if (a.file !== b.file) {
      return a.file.localeCompare(b.file);
    }

    return a.line - b.line;
  });

  const ranking = Array.from(moduleSummary.values()).sort(
    (a, b) => b.occurrences - a.occurrences,
  );

  return {
    sourceFileCount: sourceFiles.length,
    importCount,
    brokenImports,
    ranking,
    folderSummary,
  };
}

export default analyzeBrokenImports;
