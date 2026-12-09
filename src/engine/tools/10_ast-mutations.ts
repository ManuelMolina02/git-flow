import fs from "fs";
import path from "path";
import ts from "typescript";
import { CODE_EXTENSIONS, REPORT_FOLDER, ROOT } from "../lib/constants";
import {
  normalizeRelativePosix,
  resolveWithinDir,
  walkFiles,
  writeTextFile,
} from "../lib/fs-utils";
import { loadCompilerOptions } from "../lib/program";
import type { SymbolUsagesMap } from "../lib/types";
import { VALID_SYMBOL_NAME_RE } from "../utils/saveFiles";

export interface PlannedMutation {
  targetAbsPath: string;
  targetRelPath: string;
  before: string;
  after: string;
  diff: string;
  changed: boolean;
  summary: string;
}

export interface PlannedDeadCodeMutation extends PlannedMutation {
  actionKind: "unexport" | "delete";
  relatedMutations: PlannedMutation[];
}

export interface PlannedBatchMutation extends PlannedMutation {
  relatedMutations: PlannedMutation[];
  totalTargets: number;
  changedFiles: number;
}

export interface BatchBrokenImportTarget {
  relFile: string;
  line: number;
  moduleSpecifier?: string | undefined;
  symbolName?: string | undefined;
}

function splitLinesPreserve(text: string): string[] {
  if (text === "") return [];
  const normalized = text.replace(/\r\n/g, "\n");
  const lines = normalized.split("\n");
  if (lines.length > 0 && lines[lines.length - 1] === "") {
    lines.pop();
  }
  return lines;
}

/** Gera um unified diff legível entre `before` e `after`. */
export function buildUnifiedDiff(
  relFile: string,
  before: string,
  after: string,
): string {
  const posixFile = relFile.replace(/\\/g, "/");
  if (before === after) {
    return `--- a/${posixFile}\n+++ b/${posixFile}\n(no changes)\n`;
  }

  const oldLines = splitLinesPreserve(before);
  const newLines = splitLinesPreserve(after);
  const oldHeader = before === "" ? "/dev/null" : `a/${posixFile}`;
  const newHeader = `b/${posixFile}`;

  if (oldLines.length === 0) {
    const body = newLines.map((l) => `+${l}`).join("\n");
    return `--- ${oldHeader}\n+++ ${newHeader}\n@@ -0,0 +1,${newLines.length} @@\n${body}\n`;
  }

  if (newLines.length === 0) {
    const body = oldLines.map((l) => `-${l}`).join("\n");
    return `--- ${oldHeader}\n+++ ${newHeader}\n@@ -1,${oldLines.length} +0,0 @@\n${body}\n`;
  }

  type DiffOp = { type: " " | "-" | "+"; line: string };
  const ops: DiffOp[] = [];

  if (oldLines.length * newLines.length <= 2_500_000) {
    const m = oldLines.length;
    const n = newLines.length;
    const dp = new Int32Array((m + 1) * (n + 1));
    const stride = n + 1;

    for (let i = m - 1; i >= 0; i--) {
      for (let j = n - 1; j >= 0; j--) {
        if (oldLines[i] === newLines[j]) {
          dp[i * stride + j] = (dp[(i + 1) * stride + (j + 1)] ?? 0) + 1;
        } else {
          const down = dp[(i + 1) * stride + j] ?? 0;
          const right = dp[i * stride + (j + 1)] ?? 0;
          dp[i * stride + j] = down >= right ? down : right;
        }
      }
    }

    let i = 0;
    let j = 0;
    while (i < m && j < n) {
      if (oldLines[i] === newLines[j]) {
        ops.push({ type: " ", line: oldLines[i]! });
        i++;
        j++;
      } else if ((dp[(i + 1) * stride + j] ?? 0) >= (dp[i * stride + (j + 1)] ?? 0)) {
        ops.push({ type: "-", line: oldLines[i]! });
        i++;
      } else {
        ops.push({ type: "+", line: newLines[j]! });
        j++;
      }
    }
    while (i < m) {
      ops.push({ type: "-", line: oldLines[i]! });
      i++;
    }
    while (j < n) {
      ops.push({ type: "+", line: newLines[j]! });
      j++;
    }
  } else {
    let prefix = 0;
    while (
      prefix < oldLines.length &&
      prefix < newLines.length &&
      oldLines[prefix] === newLines[prefix]
    ) {
      ops.push({ type: " ", line: oldLines[prefix]! });
      prefix++;
    }
    let suffix = 0;
    while (
      oldLines.length - 1 - suffix >= prefix &&
      newLines.length - 1 - suffix >= prefix &&
      oldLines[oldLines.length - 1 - suffix] ===
        newLines[newLines.length - 1 - suffix]
    ) {
      suffix++;
    }
    for (let i = prefix; i < oldLines.length - suffix; i++) {
      ops.push({ type: "-", line: oldLines[i]! });
    }
    for (let j = prefix; j < newLines.length - suffix; j++) {
      ops.push({ type: "+", line: newLines[j]! });
    }
    for (let k = oldLines.length - suffix; k < oldLines.length; k++) {
      ops.push({ type: " ", line: oldLines[k]! });
    }
  }

  const context = 3;
  const changedIndexes: number[] = [];
  for (let idx = 0; idx < ops.length; idx++) {
    if (ops[idx]!.type !== " ") {
      changedIndexes.push(idx);
    }
  }

  if (changedIndexes.length === 0) {
    return `--- a/${posixFile}\n+++ b/${posixFile}\n(no changes)\n`;
  }

  const hunks: Array<{ start: number; end: number }> = [];
  for (const idx of changedIndexes) {
    const start = Math.max(0, idx - context);
    const end = Math.min(ops.length - 1, idx + context);
    const prev = hunks[hunks.length - 1];
    if (prev && start <= prev.end + 1) {
      prev.end = end;
    } else {
      hunks.push({ start, end });
    }
  }

  const oldLineAt: number[] = [];
  const newLineAt: number[] = [];
  let oLine = 1;
  let nLine = 1;
  for (const op of ops) {
    oldLineAt.push(oLine);
    newLineAt.push(nLine);
    if (op.type !== "+") oLine++;
    if (op.type !== "-") nLine++;
  }

  const out: string[] = [`--- ${oldHeader}`, `+++ ${newHeader}`];
  for (const hunk of hunks) {
    let oCount = 0;
    let nCount = 0;
    const hunkLines: string[] = [];
    for (let idx = hunk.start; idx <= hunk.end; idx++) {
      const op = ops[idx]!;
      hunkLines.push(`${op.type}${op.line}`);
      if (op.type !== "+") oCount++;
      if (op.type !== "-") nCount++;
    }
    const oStart = oCount === 0 ? Math.max(0, (oldLineAt[hunk.start] ?? 1) - 1) : (oldLineAt[hunk.start] ?? 1);
    const nStart = nCount === 0 ? Math.max(0, (newLineAt[hunk.start] ?? 1) - 1) : (newLineAt[hunk.start] ?? 1);
    out.push(`@@ -${oStart},${oCount} +${nStart},${nCount} @@`);
    out.push(...hunkLines);
  }

  return `${out.join("\n")}\n`;
}

export interface LocalModuleResolution {
  exists: boolean;
  absPath: string;
  relPath: string;
}

function tryExistingTsModule(baseAbs: string, root: string): LocalModuleResolution | null {
  const stripped = baseAbs.replace(/\.(mjs|cjs|jsx|js)$/i, "");
  const candidates = [
    baseAbs,
    `${stripped}.ts`,
    `${stripped}.tsx`,
    path.join(stripped, "index.ts"),
    path.join(stripped, "index.tsx"),
  ];

  for (const candidate of candidates) {
    try {
      if (fs.existsSync(candidate) && fs.statSync(candidate).isFile()) {
        const rel = normalizeRelativePosix(candidate, root);
        if (!rel.startsWith("../") && rel !== "..") {
          return { exists: true, absPath: candidate, relPath: rel };
        }
      }
    } catch {
      // ignora candidato inacessível
    }
  }
  return null;
}

/**
 * Resolve um specifier local (`./`, `../`, `@/`) dentro de `root`.
 * Retorna `null` para pacotes externos ou caminhos fora de `root`.
 */
export function resolveLocalModuleTarget(
  root: string,
  importingRelFile: string,
  moduleSpecifier: string,
): LocalModuleResolution | null {
  if (
    !moduleSpecifier.startsWith("./") &&
    !moduleSpecifier.startsWith("../") &&
    !moduleSpecifier.startsWith("@/")
  ) {
    return null;
  }

  const candidateBases: string[] = [];

  if (moduleSpecifier.startsWith("@/")) {
    const rest = moduleSpecifier.slice(2);
    const compilerOptions = loadCompilerOptions(root);
    const aliasTargets = compilerOptions?.paths?.["@/*"];
    if (aliasTargets && aliasTargets.length > 0) {
      const baseDir = compilerOptions.baseUrl
        ? path.resolve(root, compilerOptions.baseUrl)
        : root;
      for (const pattern of aliasTargets) {
        const mapped = pattern.replace(/\*$/, rest);
        candidateBases.push(path.resolve(baseDir, mapped));
      }
    }
    candidateBases.push(path.join(root, "src", rest));
    candidateBases.push(path.join(root, rest));
  } else {
    const importingAbs = resolveWithinDir(root, importingRelFile);
    candidateBases.push(path.resolve(path.dirname(importingAbs), moduleSpecifier));
  }

  for (const baseAbs of candidateBases) {
    const existing = tryExistingTsModule(baseAbs, root);
    if (existing) return existing;
  }

  const defaultBase = candidateBases[0];
  if (!defaultBase) return null;

  const stripped = defaultBase.replace(/\.(mjs|cjs|jsx|js)$/i, "");
  const fallbackAbs = /\.(ts|tsx)$/i.test(stripped) ? stripped : `${stripped}.ts`;
  const rel = normalizeRelativePosix(fallbackAbs, root);
  if (rel.startsWith("../") || rel === "..") {
    return null;
  }
  const safeAbs = resolveWithinDir(root, rel);
  return {
    exists: fs.existsSync(safeAbs),
    absPath: safeAbs,
    relPath: normalizeRelativePosix(safeAbs, root),
  };
}

function ensureExportModifier(code: string): string {
  const trimmed = code.trimStart();
  if (/^export\s+/.test(trimmed)) {
    return `${code.trim()}\n`;
  }
  return `export ${code.trim()}\n`;
}

function findTopLevelDeclarationByName(
  sourceFile: ts.SourceFile,
  symbolName: string,
): { node: ts.Statement; exported: boolean } | null {
  for (const stmt of sourceFile.statements) {
    const modifiers = ts.canHaveModifiers(stmt) ? ts.getModifiers(stmt) : undefined;
    const isExported = Boolean(
      modifiers?.some((m) => m.kind === ts.SyntaxKind.ExportKeyword),
    );

    if (
      (ts.isFunctionDeclaration(stmt) ||
        ts.isClassDeclaration(stmt) ||
        ts.isInterfaceDeclaration(stmt) ||
        ts.isTypeAliasDeclaration(stmt) ||
        ts.isEnumDeclaration(stmt)) &&
      stmt.name?.text === symbolName
    ) {
      return { node: stmt, exported: isExported };
    }

    if (ts.isVariableStatement(stmt)) {
      for (const decl of stmt.declarationList.declarations) {
        if (ts.isIdentifier(decl.name) && decl.name.text === symbolName) {
          return { node: stmt, exported: isExported };
        }
      }
    }
  }
  return null;
}

export function planRestoreSymbol(params: {
  root?: string | undefined;
  importingFile: string;
  moduleSpecifier: string;
  symbolName: string;
  extractedCode: string;
  destination: "module" | "recovery";
}): PlannedMutation {
  const root = params.root ?? ROOT;
  const { importingFile, moduleSpecifier, symbolName, extractedCode, destination } =
    params;

  if (!VALID_SYMBOL_NAME_RE.test(symbolName)) {
    throw new Error(`Nome de símbolo inválido para restauração: '${symbolName}'.`);
  }

  const localTarget =
    destination === "module"
      ? resolveLocalModuleTarget(root, importingFile, moduleSpecifier)
      : null;

  const recoveryFolder = params.root
    ? path.join(root, "flow", "reports", "recovery")
    : path.join(REPORT_FOLDER, "recovery");

  const targetAbsPath = localTarget
    ? localTarget.absPath
    : resolveWithinDir(recoveryFolder, `${symbolName}.ts`);
  const targetRelPath = normalizeRelativePosix(targetAbsPath, root);

  const before = fs.existsSync(targetAbsPath)
    ? fs.readFileSync(targetAbsPath, "utf8")
    : "";

  const exportedCode = ensureExportModifier(extractedCode);
  let after = before;
  let summary = `Restored ${symbolName} into ${targetRelPath}`;

  if (!localTarget) {
    after = exportedCode;
    summary = `Saved recovered symbol ${symbolName} to ${targetRelPath}`;
  } else if (before === "") {
    after = exportedCode;
    summary = `Created ${targetRelPath} with ${symbolName}`;
  } else {
    const sf = ts.createSourceFile(
      targetAbsPath,
      before,
      ts.ScriptTarget.Latest,
      true,
    );
    const existing = findTopLevelDeclarationByName(sf, symbolName);
    if (existing) {
      if (!existing.exported) {
        const insertPos = existing.node.getStart(sf);
        after = `${before.slice(0, insertPos)}export ${before.slice(insertPos)}`;
        summary = `Added export modifier to ${symbolName} in ${targetRelPath}`;
      } else {
        after = before;
        summary = `${symbolName} is already exported in ${targetRelPath}`;
      }
    } else {
      const separator = before.endsWith("\n") ? "\n" : "\n\n";
      after = `${before}${separator}${exportedCode}`;
      summary = `Appended ${symbolName} to ${targetRelPath}`;
    }
  }

  return {
    targetAbsPath,
    targetRelPath,
    before,
    after,
    diff: buildUnifiedDiff(targetRelPath, before, after),
    changed: before !== after,
    summary,
  };
}

function removeSpanCleanly(text: string, start: number, end: number): string {
  let lineStart = start;
  while (lineStart > 0 && (text[lineStart - 1] === " " || text[lineStart - 1] === "\t")) {
    lineStart--;
  }
  const atLineStart = lineStart === 0 || text[lineStart - 1] === "\n";

  let cutEnd = end;
  if (atLineStart) {
    while (cutEnd < text.length && (text[cutEnd] === " " || text[cutEnd] === "\t")) {
      cutEnd++;
    }
    if (text[cutEnd] === "\r" && text[cutEnd + 1] === "\n") {
      cutEnd += 2;
    } else if (text[cutEnd] === "\n") {
      cutEnd += 1;
    }
    return `${text.slice(0, lineStart)}${text.slice(cutEnd)}`;
  }

  return `${text.slice(0, start)}${text.slice(end)}`;
}

function importClauseHasSymbol(
  clause: ts.ImportClause | undefined,
  sym: string,
): boolean {
  if (!clause) return false;
  if (clause.name?.text === sym) return true;
  const bindings = clause.namedBindings;
  if (!bindings) return false;
  if (ts.isNamespaceImport(bindings)) {
    return bindings.name.text === sym;
  }
  if (ts.isNamedImports(bindings)) {
    return bindings.elements.some((el) => {
      const importedName = el.propertyName?.text ?? el.name.text;
      return importedName === sym || el.name.text === sym;
    });
  }
  return false;
}

function applyRemoveBrokenImportOnText(params: {
  root: string;
  targetAbsPath: string;
  targetRelPath: string;
  sourceText: string;
  line: number;
  moduleSpecifier?: string | undefined;
  canonicalModuleKey?: string | undefined;
  symbolName?: string | undefined;
}): { after: string; changed: boolean; summary: string } {
  const { root, targetAbsPath, targetRelPath, sourceText } = params;
  const sf = ts.createSourceFile(
    targetAbsPath,
    sourceText,
    ts.ScriptTarget.Latest,
    true,
  );

  const nearbyImports: Array<{ node: ts.ImportDeclaration; dist: number }> = [];
  const visit = (node: ts.Node) => {
    if (
      ts.isImportDeclaration(node) &&
      ts.isStringLiteral(node.moduleSpecifier)
    ) {
      const declLine =
        sf.getLineAndCharacterOfPosition(node.getStart(sf)).line + 1;
      const dist = Math.abs(declLine - params.line);
      if (dist <= 3) {
        nearbyImports.push({ node, dist });
      }
    }
    ts.forEachChild(node, visit);
  };
  visit(sf);

  let matchedDecl: ts.ImportDeclaration | null = null;
  let bestDistance = Number.POSITIVE_INFINITY;

  if (params.moduleSpecifier) {
    for (const candidate of nearbyImports) {
      const specText = (candidate.node.moduleSpecifier as ts.StringLiteral).text;
      if (specText === params.moduleSpecifier && candidate.dist < bestDistance) {
        bestDistance = candidate.dist;
        matchedDecl = candidate.node;
      }
    }
  }

  if (!matchedDecl && params.canonicalModuleKey) {
    for (const candidate of nearbyImports) {
      const specText = (candidate.node.moduleSpecifier as ts.StringLiteral).text;
      const resolved = resolveLocalModuleTarget(root, targetRelPath, specText);
      if (
        resolved &&
        toCanonicalAbsKey(resolved.absPath) === params.canonicalModuleKey &&
        candidate.dist < bestDistance
      ) {
        bestDistance = candidate.dist;
        matchedDecl = candidate.node;
      }
    }
  }

  const sym = params.symbolName?.trim();
  if (!matchedDecl && !params.moduleSpecifier) {
    for (const candidate of nearbyImports) {
      if (candidate.dist === 0) {
        if (!sym || sym === "*" || importClauseHasSymbol(candidate.node.importClause, sym)) {
          matchedDecl = candidate.node;
          break;
        }
      }
    }
  }

  const labelModule =
    params.moduleSpecifier ??
    (matchedDecl && ts.isStringLiteral(matchedDecl.moduleSpecifier)
      ? matchedDecl.moduleSpecifier.text
      : "<unknown>");

  if (!matchedDecl) {
    return {
      after: sourceText,
      changed: false,
      summary: `Import '${labelModule}' not found in ${targetRelPath}`,
    };
  }

  const decl: ts.ImportDeclaration = matchedDecl;
  const clause = decl.importClause;
  let after = sourceText;
  let summary = `Removed broken import '${labelModule}' in ${targetRelPath}`;

  if (!clause || !sym || sym === "*") {
    after = removeSpanCleanly(sourceText, decl.getStart(sf), decl.getEnd());
  } else {
    const hasDefault = Boolean(clause.name);
    const defaultMatches = clause.name?.text === sym;
    const namedBindings = clause.namedBindings;

    if (namedBindings && ts.isNamespaceImport(namedBindings)) {
      if (namedBindings.name.text === sym && hasDefault && clause.name) {
        after = `${sourceText.slice(0, clause.name.getEnd())}${sourceText.slice(namedBindings.getEnd())}`;
        summary = `Removed broken namespace import '${sym}' in ${targetRelPath}`;
      } else if (defaultMatches) {
        after = `${sourceText.slice(0, clause.name!.getStart(sf))}${sourceText.slice(namedBindings.getStart(sf))}`;
        summary = `Removed broken default import '${sym}' in ${targetRelPath}`;
      } else {
        after = removeSpanCleanly(sourceText, decl.getStart(sf), decl.getEnd());
      }
    } else if (namedBindings && ts.isNamedImports(namedBindings)) {
      const kept = namedBindings.elements.filter((el) => {
        const importedName = el.propertyName?.text ?? el.name.text;
        return importedName !== sym && el.name.text !== sym;
      });

      if (defaultMatches) {
        after = `${sourceText.slice(0, clause.name!.getStart(sf))}${sourceText.slice(namedBindings.getStart(sf))}`;
        summary = `Removed broken default import '${sym}' in ${targetRelPath}`;
      } else if (kept.length === 0) {
        if (hasDefault && clause.name) {
          after = `${sourceText.slice(0, clause.name.getEnd())}${sourceText.slice(namedBindings.getEnd())}`;
          summary = `Removed broken named import '${sym}' in ${targetRelPath}`;
        } else {
          after = removeSpanCleanly(sourceText, decl.getStart(sf), decl.getEnd());
          summary = `Removed broken import '${labelModule}' in ${targetRelPath}`;
        }
      } else if (kept.length < namedBindings.elements.length) {
        const keptText = `{ ${kept.map((el) => el.getText(sf)).join(", ")} }`;
        after = `${sourceText.slice(0, namedBindings.getStart(sf))}${keptText}${sourceText.slice(namedBindings.getEnd())}`;
        summary = `Removed broken import specifier '${sym}' from '${labelModule}' in ${targetRelPath}`;
      } else {
        after = removeSpanCleanly(sourceText, decl.getStart(sf), decl.getEnd());
      }
    } else {
      after = removeSpanCleanly(sourceText, decl.getStart(sf), decl.getEnd());
    }
  }

  return {
    after,
    changed: sourceText !== after,
    summary,
  };
}

export function planRemoveBrokenImport(params: {
  root?: string | undefined;
  relFile: string;
  line: number;
  moduleSpecifier: string;
  symbolName?: string | undefined;
}): PlannedMutation {
  const root = params.root ?? ROOT;
  const targetAbsPath = resolveWithinDir(root, params.relFile);
  const targetRelPath = normalizeRelativePosix(targetAbsPath, root);
  const before = fs.readFileSync(targetAbsPath, "utf8");

  const result = applyRemoveBrokenImportOnText({
    root,
    targetAbsPath,
    targetRelPath,
    sourceText: before,
    line: params.line,
    moduleSpecifier: params.moduleSpecifier,
    symbolName: params.symbolName,
  });

  return {
    targetAbsPath,
    targetRelPath,
    before,
    after: result.after,
    diff: buildUnifiedDiff(targetRelPath, before, result.after),
    changed: result.changed,
    summary: result.summary,
  };
}

export function planBatchRemoveBrokenImports(params: {
  root?: string | undefined;
  targets: readonly BatchBrokenImportTarget[];
  defaultModuleSpecifier?: string | undefined;
  defaultSymbolName?: string | undefined;
}): PlannedBatchMutation {
  const root = params.root ?? ROOT;
  if (params.targets.length === 0) {
    throw new Error("Nenhum alvo informado para remoção em lote de imports.");
  }

  let defaultCanonicalModuleKey: string | undefined;
  if (params.defaultModuleSpecifier) {
    const firstTarget = params.targets[0]!;
    const resolved = resolveLocalModuleTarget(
      root,
      firstTarget.relFile,
      params.defaultModuleSpecifier,
    );
    if (resolved) {
      defaultCanonicalModuleKey = toCanonicalAbsKey(resolved.absPath);
    }
  }

  interface FileGroup {
    absPath: string;
    relPath: string;
    items: BatchBrokenImportTarget[];
  }

  const groupsByKey = new Map<string, FileGroup>();
  const orderedGroups: FileGroup[] = [];

  for (const target of params.targets) {
    const absPath = resolveWithinDir(root, target.relFile);
    const relPath = normalizeRelativePosix(absPath, root);
    const key = toCanonicalAbsKey(absPath);
    let group = groupsByKey.get(key);
    if (!group) {
      group = { absPath, relPath, items: [] };
      groupsByKey.set(key, group);
      orderedGroups.push(group);
    }
    group.items.push(target);
  }

  const fileMutations: PlannedMutation[] = [];

  for (const group of orderedGroups) {
    const initialBefore = fs.readFileSync(group.absPath, "utf8");
    const sortedItems = [...group.items].sort((a, b) => b.line - a.line);

    let currentText = initialBefore;
    let lastSummary = `No broken imports changed in ${group.relPath}`;

    for (const item of sortedItems) {
      const modSpec = item.moduleSpecifier ?? params.defaultModuleSpecifier;
      const symName = item.symbolName ?? params.defaultSymbolName;
      let canonicalKey = defaultCanonicalModuleKey;
      if (item.moduleSpecifier) {
        const resolved = resolveLocalModuleTarget(
          root,
          group.relPath,
          item.moduleSpecifier,
        );
        if (resolved && (resolved.exists || !defaultCanonicalModuleKey)) {
          canonicalKey = toCanonicalAbsKey(resolved.absPath);
        }
      }

      const step = applyRemoveBrokenImportOnText({
        root,
        targetAbsPath: group.absPath,
        targetRelPath: group.relPath,
        sourceText: currentText,
        line: item.line,
        moduleSpecifier: modSpec,
        canonicalModuleKey: canonicalKey,
        symbolName: symName,
      });
      if (step.changed) {
        currentText = step.after;
        lastSummary = step.summary;
      }
    }

    const changed = initialBefore !== currentText;
    fileMutations.push({
      targetAbsPath: group.absPath,
      targetRelPath: group.relPath,
      before: initialBefore,
      after: currentText,
      diff: buildUnifiedDiff(group.relPath, initialBefore, currentText),
      changed,
      summary: lastSummary,
    });
  }

  const changedMutations = fileMutations.filter((m) => m.changed);
  if (changedMutations.length === 0) {
    const first = fileMutations[0]!;
    const combinedDiff = fileMutations
      .map((m) => m.diff.trimEnd())
      .join("\n\n")
      .concat("\n");
    return {
      ...first,
      diff: combinedDiff,
      changed: false,
      relatedMutations: [],
      totalTargets: params.targets.length,
      changedFiles: 0,
    };
  }

  const primary = changedMutations[0]!;
  const relatedMutations = changedMutations.slice(1);
  const combinedDiff = changedMutations
    .map((m) => m.diff.trimEnd())
    .join("\n\n")
    .concat("\n");

  const symLabel =
    params.defaultSymbolName ??
    params.targets[0]?.symbolName ??
    params.defaultModuleSpecifier ??
    params.targets[0]?.moduleSpecifier ??
    "broken import";

  const summary =
    changedMutations.length === 1
      ? primary.summary
      : `Removed broken import '${symLabel}' across ${changedMutations.length} files (${changedMutations.map((m) => m.targetRelPath).join(", ")})`;

  return {
    ...primary,
    diff: combinedDiff,
    changed: true,
    summary,
    relatedMutations,
    totalTargets: params.targets.length,
    changedFiles: changedMutations.length,
  };
}

export function planSafeListEntry(params: {
  root?: string | undefined;
  symbolId: string;
}): PlannedMutation {
  const root = params.root ?? ROOT;
  const targetAbsPath = resolveWithinDir(root, "context.config.json");
  const targetRelPath = "context.config.json";
  const before = fs.existsSync(targetAbsPath)
    ? fs.readFileSync(targetAbsPath, "utf8")
    : "";

  let parsed: Record<string, unknown> = {};
  if (before.trim() !== "") {
    const raw: unknown = JSON.parse(before);
    if (raw && typeof raw === "object" && !Array.isArray(raw)) {
      parsed = raw as Record<string, unknown>;
    }
  }

  const deadCodeRaw = parsed.deadCode;
  const deadCodeObj: Record<string, unknown> =
    deadCodeRaw && typeof deadCodeRaw === "object" && !Array.isArray(deadCodeRaw)
      ? { ...(deadCodeRaw as Record<string, unknown>) }
      : { ignorePatterns: [], safeList: [] };

  const currentSafeList = Array.isArray(deadCodeObj.safeList)
    ? deadCodeObj.safeList.filter((v): v is string => typeof v === "string")
    : [];

  const alreadyPresent = currentSafeList.includes(params.symbolId);
  const nextSafeList = alreadyPresent
    ? currentSafeList
    : [...currentSafeList, params.symbolId];

  deadCodeObj.safeList = nextSafeList;
  if (!Array.isArray(deadCodeObj.ignorePatterns)) {
    deadCodeObj.ignorePatterns = [];
  }

  parsed.deadCode = deadCodeObj;
  const after = alreadyPresent && before !== ""
    ? before
    : `${JSON.stringify(parsed, null, 2)}\n`;

  return {
    targetAbsPath,
    targetRelPath,
    before,
    after,
    diff: buildUnifiedDiff(targetRelPath, before, after),
    changed: before !== after,
    summary: alreadyPresent
      ? `${params.symbolId} is already in context.config.json safeList`
      : `Added ${params.symbolId} to context.config.json safeList`,
  };
}

function isRightHandPropertyIdentifier(id: ts.Identifier): boolean {
  const parent = id.parent;
  if (ts.isPropertyAccessExpression(parent) && parent.name === id) return true;
  if (ts.isQualifiedName(parent) && parent.right === id) return true;
  if (ts.isPropertyAssignment(parent) && parent.name === id) return true;
  if (ts.isPropertySignature(parent) && parent.name === id) return true;
  if (ts.isMethodDeclaration(parent) && parent.name === id) return true;
  if (ts.isMethodSignature(parent) && parent.name === id) return true;
  if (
    ts.isBindingElement(parent) &&
    parent.propertyName === id &&
    parent.name !== id
  ) {
    return true;
  }
  return false;
}

function toCanonicalAbsKey(absPath: string): string {
  const normalized = path.resolve(absPath).replace(/\\/g, "/");
  return process.platform === "win32" ? normalized.toLowerCase() : normalized;
}

function countIdentifierUsagesOutsideImports(
  sf: ts.SourceFile,
  localName: string,
): number {
  let count = 0;
  const walk = (node: ts.Node) => {
    if (ts.isImportDeclaration(node)) return;
    if (ts.isIdentifier(node) && node.text === localName) {
      if (!isRightHandPropertyIdentifier(node)) {
        count++;
      }
    }
    ts.forEachChild(node, walk);
  };
  walk(sf);
  return count;
}

function formatKeptNamedImports(
  sf: ts.SourceFile,
  namedBindings: ts.NamedImports,
  kept: readonly ts.ImportSpecifier[],
): string {
  const raw = namedBindings.getText(sf);
  if (raw.includes("\n") && kept.length > 1) {
    const firstEl = kept[0]!;
    const lineStartPos = sf.text.lastIndexOf("\n", firstEl.getStart(sf)) + 1;
    const indentMatch = sf.text.slice(lineStartPos, firstEl.getStart(sf)).match(/^[ \t]*/);
    const indent = indentMatch ? indentMatch[0] : "  ";
    const hasTrailingComma = /,\s*\}$/.test(raw.trim());
    const closeLineStart = sf.text.lastIndexOf("\n", namedBindings.getEnd() - 1) + 1;
    const closeIndentMatch = sf.text
      .slice(closeLineStart, namedBindings.getEnd() - 1)
      .match(/^[ \t]*/);
    const closeIndent = closeIndentMatch ? closeIndentMatch[0] : "";
    const body = kept
      .map((el, idx) => {
        const comma = idx < kept.length - 1 || hasTrailingComma ? "," : "";
        return `${indent}${el.getText(sf)}${comma}`;
      })
      .join("\n");
    return `{\n${body}\n${closeIndent}}`;
  }
  return `{ ${kept.map((el) => el.getText(sf)).join(", ")} }`;
}

function planCleanStaleImportInFile(params: {
  root: string;
  importerAbsPath: string;
  targetAbsPath: string;
  symbolName: string;
  isDefaultExport: boolean;
}): PlannedMutation | null {
  const { root, importerAbsPath, targetAbsPath, symbolName, isDefaultExport } =
    params;
  if (!fs.existsSync(importerAbsPath)) return null;

  const targetKey = toCanonicalAbsKey(targetAbsPath);
  const importerKey = toCanonicalAbsKey(importerAbsPath);
  if (importerKey === targetKey) return null;

  const before = fs.readFileSync(importerAbsPath, "utf8");
  if (!before.includes(symbolName) && !isDefaultExport) return null;

  const importerRel = normalizeRelativePosix(importerAbsPath, root);
  const sf = ts.createSourceFile(
    importerAbsPath,
    before,
    ts.ScriptTarget.Latest,
    true,
  );

  type SpanEdit =
    | { kind: "replace"; start: number; end: number; text: string }
    | { kind: "remove-line"; start: number; end: number };

  const edits: SpanEdit[] = [];
  const removedNames: string[] = [];

  for (const stmt of sf.statements) {
    if (!ts.isImportDeclaration(stmt) || !ts.isStringLiteral(stmt.moduleSpecifier)) {
      continue;
    }
    const resolved = resolveLocalModuleTarget(
      root,
      importerRel,
      stmt.moduleSpecifier.text,
    );
    if (!resolved || !resolved.exists) continue;
    if (toCanonicalAbsKey(resolved.absPath) !== targetKey) continue;

    const clause = stmt.importClause;
    if (!clause) continue;

    const defaultLocal = clause.name?.text;
    const shouldRemoveDefault = Boolean(
      isDefaultExport &&
        defaultLocal &&
        countIdentifierUsagesOutsideImports(sf, defaultLocal) === 0,
    );

    const bindings = clause.namedBindings;
    if (bindings && ts.isNamedImports(bindings)) {
      const staleElements: ts.ImportSpecifier[] = [];
      const keptElements: ts.ImportSpecifier[] = [];

      for (const el of bindings.elements) {
        const importedName = el.propertyName?.text ?? el.name.text;
        const localName = el.name.text;
        const matchesSymbol =
          importedName === symbolName ||
          (isDefaultExport && importedName === "default");
        if (
          matchesSymbol &&
          countIdentifierUsagesOutsideImports(sf, localName) === 0
        ) {
          staleElements.push(el);
          removedNames.push(localName);
        } else {
          keptElements.push(el);
        }
      }

      if (staleElements.length === 0 && !shouldRemoveDefault) continue;

      const hasRemainingDefault = Boolean(clause.name && !shouldRemoveDefault);
      if (keptElements.length === 0) {
        if (hasRemainingDefault && clause.name) {
          edits.push({
            kind: "replace",
            start: clause.name.getEnd(),
            end: bindings.getEnd(),
            text: "",
          });
        } else {
          if (shouldRemoveDefault && defaultLocal) {
            removedNames.push(defaultLocal);
          }
          edits.push({
            kind: "remove-line",
            start: stmt.getStart(sf),
            end: stmt.getEnd(),
          });
        }
      } else {
        if (shouldRemoveDefault && clause.name) {
          removedNames.push(clause.name.text);
          edits.push({
            kind: "replace",
            start: clause.name.getStart(sf),
            end: bindings.getStart(sf),
            text: "",
          });
        }
        if (staleElements.length > 0) {
          edits.push({
            kind: "replace",
            start: bindings.getStart(sf),
            end: bindings.getEnd(),
            text: formatKeptNamedImports(sf, bindings, keptElements),
          });
        }
      }
    } else if (bindings && ts.isNamespaceImport(bindings)) {
      // Nunca remove `import * as NS` automaticamente; pode remover default se ocioso
      if (shouldRemoveDefault && clause.name) {
        removedNames.push(clause.name.text);
        edits.push({
          kind: "replace",
          start: clause.name.getStart(sf),
          end: bindings.getStart(sf),
          text: "",
        });
      }
    } else if (shouldRemoveDefault && clause.name) {
      removedNames.push(clause.name.text);
      edits.push({
        kind: "remove-line",
        start: stmt.getStart(sf),
        end: stmt.getEnd(),
      });
    }
  }

  if (edits.length === 0) return null;

  edits.sort((a, b) => b.start - a.start);
  let after = before;
  for (const edit of edits) {
    if (edit.kind === "remove-line") {
      after = removeSpanCleanly(after, edit.start, edit.end);
    } else {
      after = `${after.slice(0, edit.start)}${edit.text}${after.slice(edit.end)}`;
    }
  }

  if (after === before) return null;

  const uniqueRemoved = Array.from(new Set(removedNames));
  return {
    targetAbsPath: importerAbsPath,
    targetRelPath: importerRel,
    before,
    after,
    diff: buildUnifiedDiff(importerRel, before, after),
    changed: true,
    summary: `Cleaned stale import specifier(s) [${uniqueRemoved.join(", ")}] in ${importerRel}`,
  };
}

function collectCandidateImporterPaths(params: {
  root: string;
  targetRelPath: string;
  symbolName: string;
  usagesFile?: string | undefined;
}): string[] {
  const { root, targetRelPath, symbolName, usagesFile } = params;
  const candidateAbsPaths = new Set<string>();
  const targetDotRel = `./${targetRelPath.replace(/^\.\//, "")}`;

  let usedUsagesMap = false;
  if (usagesFile && fs.existsSync(usagesFile)) {
    try {
      const parsed = JSON.parse(
        fs.readFileSync(usagesFile, "utf8"),
      ) as Partial<SymbolUsagesMap>;
      if (Array.isArray(parsed.exports)) {
        const entry = parsed.exports.find(
          (e) =>
            e.name === symbolName &&
            (e.file === targetDotRel ||
              e.file.replace(/^\.\//, "") === targetRelPath),
        );
        if (entry) {
          usedUsagesMap = true;
          for (const imp of entry.importedBy) {
            if (imp.kind === "named" || imp.kind === "default") {
              try {
                candidateAbsPaths.add(
                  resolveWithinDir(root, imp.file.replace(/^\.\//, "")),
                );
              } catch {
                // ignora caminho inválido
              }
            }
          }
        }
      }
    } catch {
      // fallback para varredura AST
    }
  }

  if (!usedUsagesMap) {
    const allFiles = walkFiles(root, { extensions: CODE_EXTENSIONS });
    for (const fileAbs of allFiles) {
      candidateAbsPaths.add(fileAbs);
    }
  }

  return Array.from(candidateAbsPaths).sort((a, b) => a.localeCompare(b));
}

export function planRemoveUnusedExport(params: {
  root?: string | undefined;
  relFile: string;
  symbolName: string;
  line?: number | undefined;
  usagesFile?: string | undefined;
  cleanStaleImports?: boolean | undefined;
}): PlannedDeadCodeMutation {
  const root = params.root ?? ROOT;
  const targetAbsPath = resolveWithinDir(root, params.relFile);
  const targetRelPath = normalizeRelativePosix(targetAbsPath, root);
  const before = fs.readFileSync(targetAbsPath, "utf8");
  const sf = ts.createSourceFile(
    targetAbsPath,
    before,
    ts.ScriptTarget.Latest,
    true,
  );

  interface Candidate {
    stmt: ts.Statement;
    declNode: ts.Node;
    isMultiVar: boolean;
    keptDecls: ts.VariableDeclaration[];
    isDefaultExport: boolean;
    line: number;
  }

  const candidates: Candidate[] = [];
  let standaloneDefaultExport: ts.ExportAssignment | null = null;

  for (const stmt of sf.statements) {
    if (
      ts.isExportAssignment(stmt) &&
      !stmt.isExportEquals &&
      ts.isIdentifier(stmt.expression) &&
      stmt.expression.text === params.symbolName
    ) {
      standaloneDefaultExport = stmt;
      continue;
    }

    const modifiers = ts.canHaveModifiers(stmt) ? ts.getModifiers(stmt) : undefined;
    const isExported = Boolean(
      modifiers?.some((m) => m.kind === ts.SyntaxKind.ExportKeyword),
    );
    const isDefault = Boolean(
      modifiers?.some((m) => m.kind === ts.SyntaxKind.DefaultKeyword),
    );
    if (!isExported) continue;

    if (
      (ts.isFunctionDeclaration(stmt) ||
        ts.isClassDeclaration(stmt) ||
        ts.isInterfaceDeclaration(stmt) ||
        ts.isTypeAliasDeclaration(stmt) ||
        ts.isEnumDeclaration(stmt)) &&
      stmt.name?.text === params.symbolName
    ) {
      candidates.push({
        stmt,
        declNode: stmt,
        isMultiVar: false,
        keptDecls: [],
        isDefaultExport: isDefault,
        line: sf.getLineAndCharacterOfPosition(stmt.getStart(sf)).line + 1,
      });
    } else if (ts.isVariableStatement(stmt)) {
      const decls = Array.from(stmt.declarationList.declarations);
      const match = decls.find(
        (d) => ts.isIdentifier(d.name) && d.name.text === params.symbolName,
      );
      if (match) {
        candidates.push({
          stmt,
          declNode: decls.length === 1 ? stmt : match,
          isMultiVar: decls.length > 1,
          keptDecls: decls.filter((d) => d !== match),
          isDefaultExport: isDefault,
          line: sf.getLineAndCharacterOfPosition(stmt.getStart(sf)).line + 1,
        });
      }
    }
  }

  if (candidates.length === 0) {
    return {
      targetAbsPath,
      targetRelPath,
      actionKind: "unexport",
      before,
      after: before,
      diff: buildUnifiedDiff(targetRelPath, before, before),
      changed: false,
      summary: `Exported symbol '${params.symbolName}' not found in ${targetRelPath}`,
      relatedMutations: [],
    };
  }

  candidates.sort((a, b) => {
    if (params.line === undefined) return a.line - b.line;
    return Math.abs(a.line - params.line) - Math.abs(b.line - params.line);
  });
  const target = candidates[0]!;
  const isDefaultExport =
    target.isDefaultExport || standaloneDefaultExport !== null;

  const declStart = target.declNode.getStart(sf);
  const declEnd = target.declNode.getEnd();
  const exportDefaultStart = standaloneDefaultExport
    ? standaloneDefaultExport.getStart(sf)
    : -1;
  const exportDefaultEnd = standaloneDefaultExport
    ? standaloneDefaultExport.getEnd()
    : -1;

  let sameFileRefs = 0;
  const countRefs = (node: ts.Node) => {
    if (ts.isIdentifier(node) && node.text === params.symbolName) {
      const pos = node.getStart(sf);
      const insideTarget = pos >= declStart && pos <= declEnd;
      const insideDefaultExport =
        standaloneDefaultExport !== null &&
        pos >= exportDefaultStart &&
        pos <= exportDefaultEnd;
      if (
        !insideTarget &&
        !insideDefaultExport &&
        !isRightHandPropertyIdentifier(node)
      ) {
        sameFileRefs++;
      }
    }
    ts.forEachChild(node, countRefs);
  };
  countRefs(sf);

  let after = before;
  let actionKind: "unexport" | "delete" = "delete";
  let summary = "";

  if (sameFileRefs > 0) {
    actionKind = "unexport";
    const edits: Array<{ start: number; end: number; replacement: string }> = [];

    const mods = ts.canHaveModifiers(target.stmt)
      ? (ts.getModifiers(target.stmt) ?? [])
      : [];
    const exportMods = mods.filter(
      (m) =>
        m.kind === ts.SyntaxKind.ExportKeyword ||
        m.kind === ts.SyntaxKind.DefaultKeyword,
    );
    if (exportMods.length > 0) {
      const modStart = exportMods[0]!.getStart(sf);
      let modEnd = exportMods[exportMods.length - 1]!.getEnd();
      while (
        modEnd < before.length &&
        (before[modEnd] === " " || before[modEnd] === "\t")
      ) {
        modEnd++;
      }
      edits.push({ start: modStart, end: modEnd, replacement: "" });
    }

    if (standaloneDefaultExport) {
      edits.push({
        start: standaloneDefaultExport.getStart(sf),
        end: standaloneDefaultExport.getEnd(),
        replacement: "",
      });
    }

    edits.sort((a, b) => b.start - a.start);
    after = before;
    for (const edit of edits) {
      if (edit.start === standaloneDefaultExport?.getStart(sf)) {
        after = removeSpanCleanly(after, edit.start, edit.end);
      } else {
        after = `${after.slice(0, edit.start)}${edit.replacement}${after.slice(edit.end)}`;
      }
    }

    summary = `Removed export modifier from '${params.symbolName}' in ${targetRelPath} (kept internal declaration for ${sameFileRefs} local reference(s))`;
  } else {
    actionKind = "delete";
    if (target.isMultiVar && ts.isVariableStatement(target.stmt)) {
      const decls = target.stmt.declarationList.declarations;
      const firstDecl = decls[0]!;
      const lastDecl = decls[decls.length - 1]!;
      const replacement = target.keptDecls.map((d) => d.getText(sf)).join(", ");
      after = `${before.slice(0, firstDecl.getStart(sf))}${replacement}${before.slice(lastDecl.getEnd())}`;
      summary = `Removed unused declarator '${params.symbolName}' in ${targetRelPath}`;
    } else {
      after = before;
      if (
        standaloneDefaultExport &&
        standaloneDefaultExport.getStart(sf) > target.stmt.getStart(sf)
      ) {
        after = removeSpanCleanly(
          after,
          standaloneDefaultExport.getStart(sf),
          standaloneDefaultExport.getEnd(),
        );
      }
      after = removeSpanCleanly(after, target.stmt.getStart(sf), target.stmt.getEnd());
      if (
        standaloneDefaultExport &&
        standaloneDefaultExport.getStart(sf) < target.stmt.getStart(sf)
      ) {
        after = removeSpanCleanly(
          after,
          standaloneDefaultExport.getStart(sf),
          standaloneDefaultExport.getEnd(),
        );
      }
      summary = `Deleted unused export '${params.symbolName}' from ${targetRelPath}`;
    }
  }

  const primaryChanged = before !== after;
  const relatedMutations: PlannedMutation[] = [];

  if (primaryChanged && params.cleanStaleImports !== false) {
    const candidatesToClean = collectCandidateImporterPaths({
      root,
      targetRelPath,
      symbolName: params.symbolName,
      usagesFile: params.usagesFile,
    });
    for (const importerAbs of candidatesToClean) {
      const related = planCleanStaleImportInFile({
        root,
        importerAbsPath: importerAbs,
        targetAbsPath,
        symbolName: params.symbolName,
        isDefaultExport,
      });
      if (related && related.changed) {
        relatedMutations.push(related);
      }
    }
  }

  const primaryDiff = buildUnifiedDiff(targetRelPath, before, after);
  const combinedDiff =
    relatedMutations.length > 0
      ? [primaryDiff.trimEnd(), ...relatedMutations.map((m) => m.diff.trimEnd())]
          .join("\n\n")
          .concat("\n")
      : primaryDiff;

  if (relatedMutations.length > 0) {
    const relList = relatedMutations.map((m) => m.targetRelPath).join(", ");
    summary += ` (+ cleaned stale import in ${relatedMutations.length} file(s): ${relList})`;
  }

  return {
    targetAbsPath,
    targetRelPath,
    actionKind,
    before,
    after,
    diff: combinedDiff,
    changed: primaryChanged || relatedMutations.length > 0,
    summary,
    relatedMutations,
  };
}

export function applyPlannedMutation(
  mutation: PlannedMutation | PlannedDeadCodeMutation | PlannedBatchMutation,
): void {
  if (mutation.before !== mutation.after) {
    writeTextFile(mutation.targetAbsPath, mutation.after);
  }
  if ("relatedMutations" in mutation && Array.isArray(mutation.relatedMutations)) {
    for (const rel of mutation.relatedMutations) {
      if (rel.before !== rel.after) {
        writeTextFile(rel.targetAbsPath, rel.after);
      }
    }
  }
}
