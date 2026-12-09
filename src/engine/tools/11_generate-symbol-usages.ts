import fs from "fs";
import path from "path";
import ts from "typescript";
import {
  ROOT,
  SYMBOL_INDEX_PATH,
  SYMBOL_USAGES_JSON_PATH,
  SYMBOL_USAGES_MD_PATH,
} from "../lib/constants";
import {
  normalizePath,
  normalizeRelativePosix,
  nowPtBr,
  writeTextFile,
} from "../lib/fs-utils";
import { loadCompilerOptions, tryCreateProjectProgram } from "../lib/program";
import type {
  ExportUsageEntry,
  IndexedSymbol,
  ReferenceEdgeType,
  SymbolImportReference,
  SymbolUsageContainerKind,
  SymbolUsageReference,
  SymbolUsagesMap,
} from "../lib/types";
import { resolveLocalModuleTarget } from "./10_ast-mutations";

export interface GenerateSymbolUsagesOptions {
  root?: string | undefined;
  indexFile?: string | undefined;
  jsonOutputFile?: string | undefined;
  mdOutputFile?: string | undefined;
  writeMarkdown?: boolean | undefined;
  program?: ts.Program | undefined;
}

export interface GenerateSymbolUsagesResult {
  totalExports: number;
  withImports: number;
  withUsages: number;
  unusedExports: number;
  staleImportOnly: number;
  jsonOutputPath: string;
  mdOutputPath?: string | undefined;
  usagesMap: SymbolUsagesMap;
}

function toCanonicalPathKey(filePath: string): string {
  const normalized = path.resolve(filePath).replace(/\\/g, "/");
  return process.platform === "win32" ? normalized.toLowerCase() : normalized;
}

function resolveAliasedSymbolSafe(
  checker: ts.TypeChecker,
  symbol: ts.Symbol,
): ts.Symbol {
  let current = symbol;
  const visited = new Set<ts.Symbol>();
  while (current.flags & ts.SymbolFlags.Alias) {
    if (visited.has(current)) break;
    visited.add(current);
    try {
      const next = checker.getAliasedSymbol(current);
      if (!next || next === current) break;
      current = next;
    } catch {
      break;
    }
  }
  return current;
}

function detectEdgeType(node: ts.Identifier): ReferenceEdgeType {
  const parent = node.parent;
  if (ts.isCallExpression(parent) && parent.expression === node) {
    return "calls";
  }
  if (
    ts.isPropertyAccessExpression(parent) &&
    parent.name === node &&
    ts.isCallExpression(parent.parent) &&
    parent.parent.expression === parent
  ) {
    return "calls";
  }
  if (
    (ts.isJsxOpeningElement(parent) && parent.tagName === node) ||
    (ts.isJsxSelfClosingElement(parent) && parent.tagName === node)
  ) {
    return "instantiates_jsx";
  }
  if (ts.isNewExpression(parent) && parent.expression === node) {
    return "instantiates";
  }
  if (
    ts.isPropertyAccessExpression(parent) &&
    parent.name === node &&
    ts.isNewExpression(parent.parent) &&
    parent.parent.expression === parent
  ) {
    return "instantiates";
  }
  return "uses";
}

function detectEnclosingContainer(
  node: ts.Node,
): { name: string; kind: SymbolUsageContainerKind } {
  let current: ts.Node | undefined = node.parent;
  while (current) {
    if (ts.isFunctionDeclaration(current) && current.name) {
      return { name: current.name.text, kind: "function" };
    }
    if (ts.isClassDeclaration(current) && current.name) {
      return { name: current.name.text, kind: "class" };
    }
    if (ts.isInterfaceDeclaration(current) && current.name) {
      return { name: current.name.text, kind: "interface" };
    }
    if (ts.isTypeAliasDeclaration(current) && current.name) {
      return { name: current.name.text, kind: "type" };
    }
    if (ts.isEnumDeclaration(current) && current.name) {
      return { name: current.name.text, kind: "enum" };
    }
    if (
      ts.isVariableDeclaration(current) &&
      ts.isIdentifier(current.name)
    ) {
      return { name: current.name.text, kind: "constant" };
    }
    current = current.parent;
  }
  return { name: "<top-level>", kind: "top-level" };
}

function isDeclarationNameNode(node: ts.Identifier): boolean {
  const parent = node.parent;
  if (!parent) return false;
  return (
    (ts.isVariableDeclaration(parent) && parent.name === node) ||
    (ts.isFunctionDeclaration(parent) && parent.name === node) ||
    (ts.isClassDeclaration(parent) && parent.name === node) ||
    (ts.isInterfaceDeclaration(parent) && parent.name === node) ||
    (ts.isTypeAliasDeclaration(parent) && parent.name === node) ||
    (ts.isEnumDeclaration(parent) && parent.name === node) ||
    (ts.isParameter(parent) && parent.name === node)
  );
}

function isImportOrExportSyntaxIdentifier(node: ts.Identifier): boolean {
  const parent = node.parent;
  if (!parent) return false;
  return (
    ts.isImportSpecifier(parent) ||
    ts.isImportClause(parent) ||
    ts.isNamespaceImport(parent) ||
    ts.isImportEqualsDeclaration(parent) ||
    ts.isNamedImports(parent) ||
    ts.isExportSpecifier(parent) ||
    ts.isNamespaceExport(parent)
  );
}

function isNonNamespacePropertyIdentifier(node: ts.Identifier): boolean {
  const parent = node.parent;
  if (!parent) return false;
  if (ts.isPropertyAssignment(parent) && parent.name === node) return true;
  if (ts.isPropertySignature(parent) && parent.name === node) return true;
  if (ts.isMethodDeclaration(parent) && parent.name === node) return true;
  if (ts.isMethodSignature(parent) && parent.name === node) return true;
  if (
    ts.isBindingElement(parent) &&
    parent.propertyName === node &&
    parent.name !== node
  ) {
    return true;
  }
  return false;
}

function extractDynamicImportDestructuredNames(
  callExpr: ts.CallExpression,
): Array<{ exported: string; local: string }> {
  let parent: ts.Node | undefined = callExpr.parent;
  if (parent && ts.isAwaitExpression(parent)) {
    parent = parent.parent;
  }
  if (
    parent &&
    ts.isVariableDeclaration(parent) &&
    ts.isObjectBindingPattern(parent.name)
  ) {
    const out: Array<{ exported: string; local: string }> = [];
    for (const el of parent.name.elements) {
      if (ts.isIdentifier(el.name)) {
        const exported =
          el.propertyName && ts.isIdentifier(el.propertyName)
            ? el.propertyName.text
            : el.name.text;
        out.push({ exported, local: el.name.text });
      }
    }
    return out;
  }
  return [];
}

function formatCompactList(items: string[], maxShown: number = 5): string {
  if (items.length === 0) return "*(none)*";
  if (items.length <= maxShown) return items.join("<br>");
  const head = items.slice(0, maxShown).join("<br>");
  return `${head}<br>*(+${items.length - maxShown} more)*`;
}

export function formatSymbolUsagesMarkdown(
  usagesMap: SymbolUsagesMap,
  generatedAt: string = nowPtBr(),
): string {
  const lines: string[] = [];
  lines.push("# Symbol Usages Map (Exported Symbols)");
  lines.push("");
  lines.push(`> Gerado em: ${generatedAt}`);
  lines.push("");
  lines.push("## Summary");
  lines.push("");
  lines.push(`- **Total Exported Symbols:** ${usagesMap.stats.totalExports}`);
  lines.push(`- **Imported By >= 1 File:** ${usagesMap.stats.withImports}`);
  lines.push(`- **Actively Used By >= 1 Container:** ${usagesMap.stats.withUsages}`);
  lines.push(
    `- **Stale Import-Only (Imported but 0 Usages):** ${usagesMap.stats.staleImportOnly}`,
  );
  lines.push(`- **Unused Exports (0 Active Usages):** ${usagesMap.stats.unusedExports}`);
  lines.push("");

  const staleEntries = usagesMap.exports.filter(
    (e) => e.importedBy.length > 0 && e.usedBy.length === 0,
  );
  if (staleEntries.length > 0) {
    lines.push("## Stale Imports (Imported but Unused)");
    lines.push("");
    lines.push("| Symbol | Defining File | Stale Importers |");
    lines.push("| --- | --- | --- |");
    for (const entry of staleEntries) {
      const importers = entry.importedBy.map(
        (imp) => `\`${imp.file}:${imp.line}\` (${imp.kind}: \`${imp.importedAs}\`)`,
      );
      lines.push(
        `| \`${entry.name}\` | \`${entry.file}:${entry.line}\` | ${formatCompactList(importers)} |`,
      );
    }
    lines.push("");
  }

  lines.push("---");
  lines.push("");

  const byFile = new Map<string, ExportUsageEntry[]>();
  for (const entry of usagesMap.exports) {
    const bucket = byFile.get(entry.file) ?? [];
    bucket.push(entry);
    byFile.set(entry.file, bucket);
  }

  const sortedFiles = Array.from(byFile.keys()).sort((a, b) => a.localeCompare(b));
  for (const file of sortedFiles) {
    const entries = byFile.get(file) ?? [];
    lines.push(`## \`${file}\` (${entries.length})`);
    lines.push("");
    lines.push("| Symbol | Kind | Line | Imported By | Used By |");
    lines.push("| --- | --- | ---: | --- | --- |");

    for (const entry of entries) {
      const importedList = entry.importedBy.map(
        (imp) => `\`${imp.file}:${imp.line}\` (${imp.kind})`,
      );
      const usedList = entry.usedBy.map(
        (use) => `\`${use.file}:${use.line}\` \`${use.containerName}\` (${use.edgeType})`,
      );
      lines.push(
        `| \`${entry.name}\` | \`${entry.kind}\` | ${entry.line} | ${formatCompactList(importedList)} | ${formatCompactList(usedList)} |`,
      );
    }
    lines.push("");
  }

  return `${lines.join("\n")}\n`;
}

export function generateSymbolUsages(
  options: GenerateSymbolUsagesOptions = {},
): GenerateSymbolUsagesResult {
  const root = options.root ?? ROOT;
  const indexFile =
    options.indexFile ??
    (options.root
      ? path.join(root, "flow", "mapping", "symbol-index.json")
      : SYMBOL_INDEX_PATH);
  const jsonOutputPath =
    options.jsonOutputFile ??
    (options.root
      ? path.join(root, "flow", "mapping", "symbol-usages.json")
      : SYMBOL_USAGES_JSON_PATH);
  const writeMarkdown = options.writeMarkdown ?? true;
  const mdOutputPath =
    options.mdOutputFile ??
    (options.root
      ? path.join(root, "flow", "mapping", "symbol-usages.md")
      : SYMBOL_USAGES_MD_PATH);

  if (!fs.existsSync(indexFile)) {
    throw new Error(
      `symbol-index.json não encontrado em '${indexFile}'. Gere o índice primeiro.`,
    );
  }

  console.log("[SymbolUsages] Carregando símbolos exportados...");
  const allSymbols: IndexedSymbol[] = JSON.parse(
    fs.readFileSync(indexFile, "utf8"),
  );

  const entriesById = new Map<string, ExportUsageEntry>();
  const exportedByFileKey = new Map<string, IndexedSymbol[]>();
  const allIndexedFileKeys = new Set<string>();
  const allIndexedAbsPaths = new Set<string>();

  for (const sym of allSymbols) {
    const absPath = path.resolve(root, sym.file.replace(/^\.\//, ""));
    const fileKey = toCanonicalPathKey(absPath);
    allIndexedFileKeys.add(fileKey);
    allIndexedAbsPaths.add(absPath.replace(/\\/g, "/"));

    if (!sym.exported) continue;

    entriesById.set(sym.id, {
      id: sym.id,
      name: sym.name,
      kind: sym.kind,
      file: sym.file,
      line: sym.line,
      importedBy: [],
      usedBy: [],
    });

    const list = exportedByFileKey.get(fileKey) ?? [];
    list.push(sym);
    exportedByFileKey.set(fileKey, list);
  }

  const importSeen = new Map<string, Set<string>>();
  const usageSeen = new Map<string, Set<string>>();

  const addImportRef = (targetId: string, ref: SymbolImportReference): void => {
    const entry = entriesById.get(targetId);
    if (!entry) return;
    let seen = importSeen.get(targetId);
    if (!seen) {
      seen = new Set<string>();
      importSeen.set(targetId, seen);
    }
    const key = `${ref.file}:${ref.line}:${ref.kind}:${ref.importedAs}`;
    if (seen.has(key)) return;
    seen.add(key);
    entry.importedBy.push(ref);
  };

  const addUsageRef = (targetId: string, ref: SymbolUsageReference): void => {
    const entry = entriesById.get(targetId);
    if (!entry) return;
    let seen = usageSeen.get(targetId);
    if (!seen) {
      seen = new Set<string>();
      usageSeen.set(targetId, seen);
    }
    const key = `${ref.file}:${ref.line}:${ref.containerName}:${ref.containerKind}:${ref.edgeType}`;
    if (seen.has(key)) return;
    seen.add(key);
    entry.usedBy.push(ref);
  };

  // Obtain or build a ts.Program covering all indexed files
  let program: ts.Program | null = null;
  const candidateProgram =
    options.program ?? tryCreateProjectProgram(root)?.program ?? null;

  if (candidateProgram) {
    const progKeys = new Set(
      candidateProgram
        .getSourceFiles()
        .filter((sf) => !sf.isDeclarationFile)
        .map((sf) => toCanonicalPathKey(sf.fileName)),
    );
    let allCovered = true;
    for (const key of allIndexedFileKeys) {
      if (!progKeys.has(key)) {
        allCovered = false;
        break;
      }
    }
    if (allCovered) {
      program = candidateProgram;
    }
  }

  if (!program) {
    const projectOptions = loadCompilerOptions(root);
    const compilerOptions: ts.CompilerOptions = projectOptions
      ? {
          ...projectOptions,
          allowJs: projectOptions.allowJs ?? true,
          noEmit: true,
        }
      : {
          target: ts.ScriptTarget.Latest,
          module: ts.ModuleKind.ESNext,
          moduleResolution: ts.ModuleResolutionKind.NodeJs,
          jsx: ts.JsxEmit.Preserve,
          allowJs: true,
        };
    program = ts.createProgram(Array.from(allIndexedAbsPaths), compilerOptions);
  }

  const checker = program.getTypeChecker();

  function resolveTsSymbolToExportId(
    tsSymbol: ts.Symbol,
    fallbackName?: string,
  ): string | null {
    const resolved = resolveAliasedSymbolSafe(checker, tsSymbol);
    if (!resolved.declarations || resolved.declarations.length === 0) {
      return null;
    }
    const targetDecl = resolved.declarations[0];
    const targetFile = targetDecl?.getSourceFile();
    if (!targetFile || targetFile.isDeclarationFile) return null;

    const targetFileKey = toCanonicalPathKey(targetFile.fileName);
    const fileExports = exportedByFileKey.get(targetFileKey);
    if (!fileExports || fileExports.length === 0) return null;

    let targetName = resolved.name;
    if (targetName === "default" || targetName === "export=") {
      if (
        targetDecl &&
        "name" in targetDecl &&
        targetDecl.name &&
        ts.isIdentifier(targetDecl.name as ts.Node)
      ) {
        targetName = (targetDecl.name as ts.Identifier).text;
      } else {
        const defaultSym = fileExports.find((s) => s.defaultExport);
        targetName = defaultSym ? defaultSym.name : (fallbackName ?? "");
      }
    }

    const targetRelPath = normalizePath(targetFile.fileName, root);
    const candidateId = `${targetRelPath}::${targetName}`;
    return entriesById.has(candidateId) ? candidateId : null;
  }

  function resolveSpecifierTargetKey(
    sourceFile: ts.SourceFile,
    specifierNode: ts.Expression,
  ): string | null {
    if (!ts.isStringLiteralLike(specifierNode)) return null;

    const modSym = checker.getSymbolAtLocation(specifierNode);
    const declFile =
      modSym?.valueDeclaration?.getSourceFile() ??
      modSym?.declarations?.[0]?.getSourceFile();
    if (declFile && !declFile.isDeclarationFile) {
      const key = toCanonicalPathKey(declFile.fileName);
      if (exportedByFileKey.has(key)) return key;
    }

    const importerRel = normalizeRelativePosix(sourceFile.fileName, root);
    const local = resolveLocalModuleTarget(root, importerRel, specifierNode.text);
    if (local && local.exists) {
      const key = toCanonicalPathKey(local.absPath);
      if (exportedByFileKey.has(key)) return key;
    }

    return null;
  }

  function findExportInFileKey(
    fileKey: string,
    exportedName: string,
  ): IndexedSymbol | undefined {
    const list = exportedByFileKey.get(fileKey);
    if (!list) return undefined;
    if (exportedName === "default") {
      return list.find((s) => s.defaultExport);
    }
    return list.find((s) => s.name === exportedName);
  }

  // Analyze all non-declaration source files belonging to the project
  for (const sourceFile of program.getSourceFiles()) {
    if (sourceFile.isDeclarationFile) continue;
    const currentFileKey = toCanonicalPathKey(sourceFile.fileName);
    if (
      !allIndexedFileKeys.has(currentFileKey) &&
      sourceFile.fileName.includes("node_modules")
    ) {
      continue;
    }

    const relFileWithDot = normalizePath(sourceFile.fileName, root);
    if (relFileWithDot.startsWith("../") || relFileWithDot === "..") {
      continue;
    }

    // Per-file fallback maps for local bindings (when tsconfig is absent or unresolved)
    const localBindingToExportId = new Map<string, string>();
    const localNamespaceToFileKey = new Map<string, string>();

    // Pass 1: Collect imports, re-exports, and dynamic imports
    const visitImports = (node: ts.Node) => {
      // Static ImportDeclaration
      if (
        ts.isImportDeclaration(node) &&
        ts.isStringLiteral(node.moduleSpecifier)
      ) {
        const line =
          sourceFile.getLineAndCharacterOfPosition(node.getStart(sourceFile))
            .line + 1;
        const targetFileKey = resolveSpecifierTargetKey(
          sourceFile,
          node.moduleSpecifier,
        );
        const clause = node.importClause;
        if (clause) {
          // Default import
          if (clause.name) {
            const localName = clause.name.text;
            const tsSym = checker.getSymbolAtLocation(clause.name);
            let targetId = tsSym
              ? resolveTsSymbolToExportId(tsSym, localName)
              : null;
            if (!targetId && targetFileKey) {
              targetId = findExportInFileKey(targetFileKey, "default")?.id ?? null;
            }
            if (targetId) {
              addImportRef(targetId, {
                file: relFileWithDot,
                line,
                importedAs: localName,
                kind: "default",
              });
              localBindingToExportId.set(localName, targetId);
            }
          }

          const bindings = clause.namedBindings;
          // Namespace import (`import * as NS from ...`)
          if (bindings && ts.isNamespaceImport(bindings)) {
            const nsName = bindings.name.text;
            if (targetFileKey) {
              localNamespaceToFileKey.set(nsName, targetFileKey);
              for (const exp of exportedByFileKey.get(targetFileKey) ?? []) {
                addImportRef(exp.id, {
                  file: relFileWithDot,
                  line,
                  importedAs: `* as ${nsName}`,
                  kind: "namespace",
                });
              }
            }
          }

          // Named imports (`import { a, b as c } from ...`)
          if (bindings && ts.isNamedImports(bindings)) {
            for (const el of bindings.elements) {
              const exportedName = el.propertyName?.text ?? el.name.text;
              const localName = el.name.text;
              const elLine =
                sourceFile.getLineAndCharacterOfPosition(el.getStart(sourceFile))
                  .line + 1;

              const tsSym = checker.getSymbolAtLocation(el.name);
              let targetId = tsSym
                ? resolveTsSymbolToExportId(tsSym, exportedName)
                : null;
              if (!targetId && targetFileKey) {
                targetId =
                  findExportInFileKey(targetFileKey, exportedName)?.id ?? null;
              }
              if (targetId) {
                addImportRef(targetId, {
                  file: relFileWithDot,
                  line: elLine,
                  importedAs: localName,
                  kind: "named",
                });
                localBindingToExportId.set(localName, targetId);
              }
            }
          }
        }
      }

      // Re-exports: `export { a, b as c } from ...`, `export * from ...`, `export * as NS from ...`
      if (
        ts.isExportDeclaration(node) &&
        node.moduleSpecifier &&
        ts.isStringLiteral(node.moduleSpecifier)
      ) {
        const line =
          sourceFile.getLineAndCharacterOfPosition(node.getStart(sourceFile))
            .line + 1;
        const targetFileKey = resolveSpecifierTargetKey(
          sourceFile,
          node.moduleSpecifier,
        );

        if (node.exportClause && ts.isNamedExports(node.exportClause)) {
          for (const el of node.exportClause.elements) {
            const exportedName = el.propertyName?.text ?? el.name.text;
            const exportedAs = el.name.text;
            const elLine =
              sourceFile.getLineAndCharacterOfPosition(el.getStart(sourceFile))
                .line + 1;

            const tsSym = checker.getSymbolAtLocation(el.propertyName ?? el.name);
            let targetId = tsSym
              ? resolveTsSymbolToExportId(tsSym, exportedName)
              : null;
            if (!targetId && targetFileKey) {
              targetId =
                findExportInFileKey(targetFileKey, exportedName)?.id ?? null;
            }
            if (targetId) {
              addImportRef(targetId, {
                file: relFileWithDot,
                line: elLine,
                importedAs: exportedAs,
                kind: "reexport",
              });
              addUsageRef(targetId, {
                file: relFileWithDot,
                line: elLine,
                containerName: "<re-export>",
                containerKind: "reexport",
                edgeType: "reexports",
              });
            }
          }
        } else {
          const isNamespaceReexport = Boolean(
            node.exportClause && ts.isNamespaceExport(node.exportClause),
          );
          const importedAs =
            node.exportClause && ts.isNamespaceExport(node.exportClause)
              ? `* as ${node.exportClause.name.text}`
              : "*";
          const matchedIds = new Set<string>();
          const modSym = checker.getSymbolAtLocation(node.moduleSpecifier);
          if (modSym) {
            try {
              for (const expSym of checker.getExportsOfModule(modSym)) {
                if (!isNamespaceReexport && expSym.name === "default") continue;
                const tid = resolveTsSymbolToExportId(expSym, expSym.name);
                if (tid) matchedIds.add(tid);
              }
            } catch {
              // fallback abaixo
            }
          }
          if (matchedIds.size === 0 && targetFileKey) {
            for (const exp of exportedByFileKey.get(targetFileKey) ?? []) {
              if (!isNamespaceReexport && exp.defaultExport) continue;
              matchedIds.add(exp.id);
            }
          }
          for (const tid of matchedIds) {
            addImportRef(tid, {
              file: relFileWithDot,
              line,
              importedAs,
              kind: "reexport",
            });
            addUsageRef(tid, {
              file: relFileWithDot,
              line,
              containerName: "<re-export>",
              containerKind: "reexport",
              edgeType: "reexports",
            });
          }
        }
      }

      // Dynamic `import("./mod")`
      if (
        ts.isCallExpression(node) &&
        node.expression.kind === ts.SyntaxKind.ImportKeyword
      ) {
        const [arg] = node.arguments;
        if (arg && ts.isStringLiteralLike(arg)) {
          const targetFileKey = resolveSpecifierTargetKey(sourceFile, arg);
          if (targetFileKey) {
            const line =
              sourceFile.getLineAndCharacterOfPosition(node.getStart(sourceFile))
                .line + 1;
            const destructured = extractDynamicImportDestructuredNames(node);
            if (destructured.length > 0) {
              for (const item of destructured) {
                const exp = findExportInFileKey(targetFileKey, item.exported);
                if (exp) {
                  addImportRef(exp.id, {
                    file: relFileWithDot,
                    line,
                    importedAs: item.local,
                    kind: "dynamic",
                  });
                  localBindingToExportId.set(item.local, exp.id);
                }
              }
            } else {
              for (const exp of exportedByFileKey.get(targetFileKey) ?? []) {
                addImportRef(exp.id, {
                  file: relFileWithDot,
                  line,
                  importedAs: "import()",
                  kind: "dynamic",
                });
              }
            }
          }
        }
      }

      ts.forEachChild(node, visitImports);
    };
    visitImports(sourceFile);

    // Pass 2: Collect usages across functions, variables, classes, JSX, types, and top-level statements
    const visitUsages = (node: ts.Node) => {
      if (ts.isIdentifier(node)) {
        if (
          !isDeclarationNameNode(node) &&
          !isImportOrExportSyntaxIdentifier(node) &&
          !isNonNamespacePropertyIdentifier(node)
        ) {
          let targetId: string | null = null;

          // Primary: TypeChecker symbol resolution
          const tsSym = checker.getSymbolAtLocation(node);
          if (tsSym) {
            targetId = resolveTsSymbolToExportId(tsSym, node.text);
          }

          // Fallback: AST namespace property access (`NS.foo`)
          if (
            !targetId &&
            node.parent &&
            ts.isPropertyAccessExpression(node.parent) &&
            node.parent.name === node &&
            ts.isIdentifier(node.parent.expression)
          ) {
            const nsFileKey = localNamespaceToFileKey.get(
              node.parent.expression.text,
            );
            if (nsFileKey) {
              targetId = findExportInFileKey(nsFileKey, node.text)?.id ?? null;
            }
          }

          // Fallback: AST local import binding (`foo`)
          if (
            !targetId &&
            !(
              node.parent &&
              ts.isPropertyAccessExpression(node.parent) &&
              node.parent.name === node
            ) &&
            !(
              node.parent &&
              ts.isQualifiedName(node.parent) &&
              node.parent.right === node
            )
          ) {
            targetId = localBindingToExportId.get(node.text) ?? null;
          }

          if (targetId) {
            const entry = entriesById.get(targetId);
            if (entry) {
              const container = detectEnclosingContainer(node);
              // Ignore recursive self-references inside the symbol's own declaration
              const isSelfContainer =
                entry.file === relFileWithDot &&
                container.name === entry.name &&
                container.kind !== "top-level";
              // Ignore standalone `export default Foo;` in defining file
              const isDefiningExportAssignment =
                entry.file === relFileWithDot &&
                ts.isExportAssignment(node.parent);

              if (!isSelfContainer && !isDefiningExportAssignment) {
                const line =
                  sourceFile.getLineAndCharacterOfPosition(
                    node.getStart(sourceFile),
                  ).line + 1;
                addUsageRef(targetId, {
                  file: relFileWithDot,
                  line,
                  containerName: container.name,
                  containerKind: container.kind,
                  edgeType: detectEdgeType(node),
                });
              }
            }
          }
        }
      }

      ts.forEachChild(node, visitUsages);
    };
    visitUsages(sourceFile);
  }

  // Sort entries and inner arrays deterministically
  const exportsList = Array.from(entriesById.values()).sort(
    (a, b) =>
      a.file.localeCompare(b.file) ||
      a.line - b.line ||
      a.name.localeCompare(b.name),
  );

  let withImports = 0;
  let withUsages = 0;
  let unusedExports = 0;
  let staleImportOnly = 0;

  for (const entry of exportsList) {
    entry.importedBy.sort(
      (a, b) =>
        a.file.localeCompare(b.file) ||
        a.line - b.line ||
        a.importedAs.localeCompare(b.importedAs) ||
        a.kind.localeCompare(b.kind),
    );
    entry.usedBy.sort(
      (a, b) =>
        a.file.localeCompare(b.file) ||
        a.line - b.line ||
        a.containerName.localeCompare(b.containerName),
    );

    if (entry.importedBy.length > 0) withImports++;
    if (entry.usedBy.length > 0) {
      withUsages++;
    } else {
      unusedExports++;
      if (entry.importedBy.length > 0) {
        staleImportOnly++;
      }
    }
  }

  const usagesMap: SymbolUsagesMap = {
    metadata: {
      generatedAt: new Date().toISOString(),
      description:
        "Mapa completo de imports e usos de cada símbolo exportado (extensão de symbol-index.json).",
    },
    stats: {
      totalExports: exportsList.length,
      withImports,
      withUsages,
      unusedExports,
      staleImportOnly,
    },
    exports: exportsList,
  };

  writeTextFile(jsonOutputPath, `${JSON.stringify(usagesMap, null, 2)}\n`);

  let writtenMdPath: string | undefined;
  if (writeMarkdown) {
    writeTextFile(mdOutputPath, formatSymbolUsagesMarkdown(usagesMap));
    writtenMdPath = mdOutputPath;
  }

  console.log(
    `[SymbolUsages] Gerado em '${jsonOutputPath}'${writtenMdPath ? ` e '${writtenMdPath}'` : ""}! Exports: ${exportsList.length}, Com imports: ${withImports}, Em uso: ${withUsages}, Stale import-only: ${staleImportOnly}.`,
  );

  return {
    totalExports: exportsList.length,
    withImports,
    withUsages,
    unusedExports,
    staleImportOnly,
    jsonOutputPath,
    mdOutputPath: writtenMdPath,
    usagesMap,
  };
}
