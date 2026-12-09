import fs from "fs";
import path from "path";
import {
  assertSupportedNodeVersion,
  getArg,
  hasFlag,
  reportGitFlowError,
  resolveFromInvocation,
} from "../lib/cli";
import { ROOT } from "../lib/constants";
import { loadContextConfig } from "../lib/context-config";
import { normalizeRelativePosix, writeTextFile } from "../lib/fs-utils";
import { tryCreateProjectProgram } from "../lib/program";
import {
  collectPreEmitErrors,
  type BaselineDiagnosticsFile,
} from "../lib/revise-journal";
import type { ExtractedSymbol } from "../lib/types";
import { analyzeBrokenImports } from "../tools/00_analyze-broken-imports";
import {
  generateSymbolIndex,
  SYMBOL_CACHE_FILENAME,
} from "../tools/01_generate-symbol-index";
import { generateReferenceGraph } from "../tools/03_generate-reference-graph";
import { recoverFromGit } from "../tools/03_recover-from-git";
import { extractSymbol } from "../tools/04_extract-symbol";
import { analyzeDeadCode } from "../tools/09_analyze-dead-code";
import {
  planRemoveBrokenImport,
  planRemoveUnusedExport,
  planRestoreSymbol,
  resolveLocalModuleTarget,
} from "../tools/10_ast-mutations";
import { generateSymbolUsages } from "../tools/11_generate-symbol-usages";
import { VALID_SYMBOL_NAME_RE } from "../utils/saveFiles";

type ReviseKind = "RECOVERABLE" | "BROKEN" | "DEAD";
type ReviseBadge = "R" | "B" | "D";

interface GitCacheResult {
  commit: string;
  file: string;
  extracted: ExtractedSymbol;
}

function sanitizeTsvField(value: string): string {
  return value.replace(/[\t\r\n]+/g, " ").trim();
}

function stripLeadingDotSlash(value: string): string {
  return value.replace(/^\.\//, "");
}

function buildSourceSnippet(absFile: string, targetLine: number): string {
  if (!fs.existsSync(absFile)) return "(source file unavailable)\n";
  const lines = fs.readFileSync(absFile, "utf8").replace(/\r\n/g, "\n").split("\n");
  const start = Math.max(1, targetLine - 5);
  const end = Math.min(lines.length, targetLine + 5);
  const out: string[] = [];
  for (let ln = start; ln <= end; ln++) {
    const marker = ln === targetLine ? ">" : " ";
    const num = String(ln).padStart(4, " ");
    out.push(`${marker} ${num} | ${lines[ln - 1] ?? ""}`);
  }
  return `${out.join("\n")}\n`;
}

function runSilenced<T>(fn: () => T): T {
  const origLog = console.log;
  const origWarn = console.warn;
  console.log = () => {};
  console.warn = () => {};
  try {
    return fn();
  } finally {
    console.log = origLog;
    console.warn = origWarn;
  }
}

function discoverEffectiveScanDirs(
  root: string,
  configured: string[],
  tsconfigPath: string,
): string[] {
  const existing = configured.filter((dir) =>
    fs.existsSync(path.join(root, dir)),
  );
  const tsconfigDirRel = normalizeRelativePosix(path.dirname(tsconfigPath), root);
  if (
    tsconfigDirRel &&
    tsconfigDirRel !== "." &&
    !existing.includes(tsconfigDirRel) &&
    !existing.some((d) => tsconfigDirRel.startsWith(`${d}/`))
  ) {
    existing.push(tsconfigDirRel);
  }
  if (existing.length === 0) {
    existing.push(".");
  }
  return existing;
}

function main(): void {
  assertSupportedNodeVersion();

  const outDirArg = getArg("out-dir");
  if (!outDirArg) {
    throw new Error("Parâmetro obrigatório '--out-dir <dir>' ausente.");
  }
  const outDir = resolveFromInvocation(outDirArg);
  const previewsDir = path.join(outDir, "previews");
  const recoveredDir = path.join(outDir, "recovered");
  fs.mkdirSync(previewsDir, { recursive: true });
  fs.mkdirSync(recoveredDir, { recursive: true });

  const summaryPath = path.join(outDir, "summary.tsv");
  const itemsPath = path.join(outDir, "items.tsv");

  const projectProgram = tryCreateProjectProgram(ROOT);
  if (!projectProgram) {
    writeTextFile(summaryPath, "NO_TSCONFIG\t-\t0\t0\t0\t0\t0\n");
    writeTextFile(itemsPath, "");
    return;
  }

  const tsconfigRel = normalizeRelativePosix(projectProgram.tsconfigPath, ROOT);
  const { config } = runSilenced(() => loadContextConfig(ROOT));

  const symbolIndexPath = path.join(outDir, "symbol-index.json");
  const referenceGraphPath = path.join(outDir, "reference-graph.json");
  const symbolUsagesPath = path.join(outDir, "symbol-usages.json");
  const deadCodeReportPath = path.join(outDir, "dead-code.md");
  const baselinePath = path.join(outDir, "baseline-diagnostics.json");
  const cachePath = path.join(ROOT, SYMBOL_CACHE_FILENAME);
  const keepBaseline = hasFlag("keep-baseline");

  if (!keepBaseline || !fs.existsSync(baselinePath)) {
    const baselineDiagnostics = collectPreEmitErrors(projectProgram.program, ROOT);
    const baselinePayload: BaselineDiagnosticsFile = {
      capturedAt: new Date().toISOString(),
      root: ".",
      errorCount: baselineDiagnostics.length,
      diagnostics: baselineDiagnostics,
    };
    writeTextFile(baselinePath, `${JSON.stringify(baselinePayload, null, 2)}\n`);
  }

  const scanDirs = discoverEffectiveScanDirs(
    ROOT,
    config.symbolIndex.scanDirs,
    projectProgram.tsconfigPath,
  );

  runSilenced(() =>
    generateSymbolIndex({
      root: ROOT,
      scanDirs,
      cacheFile: cachePath,
      outputFile: symbolIndexPath,
    }),
  );

  runSilenced(() =>
    generateReferenceGraph({
      root: ROOT,
      indexFile: symbolIndexPath,
      outputFile: referenceGraphPath,
      program: projectProgram.program,
    }),
  );

  runSilenced(() =>
    generateSymbolUsages({
      root: ROOT,
      indexFile: symbolIndexPath,
      jsonOutputFile: symbolUsagesPath,
      writeMarkdown: false,
      program: projectProgram.program,
    }),
  );

  const deadCodeResult = runSilenced(() =>
    analyzeDeadCode({
      root: ROOT,
      indexFile: symbolIndexPath,
      graphFile: referenceGraphPath,
      outputFile: deadCodeReportPath,
      ignorePatterns: config.deadCode.ignorePatterns,
      safeList: config.deadCode.safeList,
    }),
  );

  const analysis = analyzeBrokenImports(ROOT, projectProgram.program);

  const recoveryCache = new Map<string, GitCacheResult | null>();
  const lookupGitSymbol = (symbolName: string): GitCacheResult | null => {
    if (!VALID_SYMBOL_NAME_RE.test(symbolName)) return null;
    if (recoveryCache.has(symbolName)) {
      return recoveryCache.get(symbolName) ?? null;
    }
    const gitRes = recoverFromGit(symbolName, ROOT);
    if (!gitRes) {
      recoveryCache.set(symbolName, null);
      return null;
    }
    const extracted = extractSymbol(gitRes.content, symbolName);
    if (!extracted) {
      recoveryCache.set(symbolName, null);
      return null;
    }
    const value: GitCacheResult = {
      commit: gitRes.commit,
      file: gitRes.file,
      extracted,
    };
    recoveryCache.set(symbolName, value);
    return value;
  };

  interface EmitRow {
    id: string;
    kind: ReviseKind;
    badge: ReviseBadge;
    file: string;
    line: number;
    symbol: string;
    meta: string;
    target: string;
    recoverable: "0" | "1";
    gitOrigin: string;
    previewFile: string;
    detail: string;
    rootKey: string;
  }

  const rows: EmitRow[] = [];
  let seq = 0;

  const nextId = (prefix: string): string => {
    seq += 1;
    return `${prefix}${String(seq).padStart(3, "0")}`;
  };

  for (const issue of analysis.brokenImports) {
    const fileRel = stripLeadingDotSlash(issue.file);
    const absSource = path.join(ROOT, fileRel);
    const localTarget = resolveLocalModuleTarget(ROOT, fileRel, issue.module);
    const targetHint = localTarget ? localTarget.relPath : "";
    const rootModuleKey = localTarget
      ? `./${stripLeadingDotSlash(localTarget.relPath)}`
      : issue.module;

    const candidateSymbols: string[] = issue.brokenSymbol
      ? [issue.brokenSymbol]
      : issue.named.length > 0
        ? issue.named
        : issue.defaultImport
          ? [issue.defaultImport]
          : [];

    const recoverableMatches: Array<{ sym: string; git: GitCacheResult }> = [];
    const unrecoverableSymbols: string[] = [];

    for (const sym of candidateSymbols) {
      const hit = lookupGitSymbol(sym);
      if (hit) {
        recoverableMatches.push({ sym, git: hit });
      } else {
        unrecoverableSymbols.push(sym);
      }
    }

    for (const match of recoverableMatches) {
      const id = nextId("R");
      const recoveredCodePath = path.join(recoveredDir, `${id}.ts`);
      writeTextFile(recoveredCodePath, `${match.git.extracted.code.trim()}\n`);

      const restorePreview = planRestoreSymbol({
        root: ROOT,
        importingFile: fileRel,
        moduleSpecifier: issue.module,
        symbolName: match.sym,
        extractedCode: match.git.extracted.code,
        destination: localTarget ? "module" : "recovery",
      });

      const removePreview = planRemoveBrokenImport({
        root: ROOT,
        relFile: fileRel,
        line: issue.line,
        moduleSpecifier: issue.module,
        symbolName: match.sym,
      });

      const previewPath = path.join(previewsDir, `${id}.txt`);
      const shortCommit = match.git.commit.slice(0, 7);
      const previewContent = [
        `SOURCE (${fileRel}:${issue.line})`,
        buildSourceSnippet(absSource, issue.line).trimEnd(),
        "",
        `RECOVERED FROM GIT (${shortCommit} · ${match.git.file})`,
        match.git.extracted.code.trimEnd(),
        "",
        `PREVIEW [R] RESTORE TO ${restorePreview.targetRelPath}`,
        restorePreview.diff.trimEnd(),
        "",
        `PREVIEW [D] REMOVE BROKEN IMPORT`,
        removePreview.diff.trimEnd(),
        "",
      ].join("\n");
      writeTextFile(previewPath, previewContent);

      rows.push({
        id,
        kind: "RECOVERABLE",
        badge: "R",
        file: fileRel,
        line: issue.line,
        symbol: match.sym,
        meta: issue.module,
        target: targetHint,
        recoverable: "1",
        gitOrigin: `${shortCommit}:${match.git.file}`,
        previewFile: previewPath,
        detail: `TS${issue.code} ${issue.module}`,
        rootKey: `${rootModuleKey}::${match.sym}`,
      });
    }

    if (
      unrecoverableSymbols.length > 0 ||
      recoverableMatches.length === 0
    ) {
      const id = nextId("B");
      const brokenSymLabel =
        unrecoverableSymbols.length === 1
          ? unrecoverableSymbols[0]!
          : unrecoverableSymbols.length > 1
            ? unrecoverableSymbols.join(", ")
            : issue.namespaceImport
              ? `* as ${issue.namespaceImport}`
              : issue.module;
      const symbolArgForRemoval =
        unrecoverableSymbols.length === 1 && recoverableMatches.length > 0
          ? unrecoverableSymbols[0]
          : issue.brokenSymbol;

      const removePreview = planRemoveBrokenImport({
        root: ROOT,
        relFile: fileRel,
        line: issue.line,
        moduleSpecifier: issue.module,
        symbolName: symbolArgForRemoval,
      });

      const previewPath = path.join(previewsDir, `${id}.txt`);
      const previewContent = [
        `SOURCE (${fileRel}:${issue.line})`,
        buildSourceSnippet(absSource, issue.line).trimEnd(),
        "",
        `DIAGNOSTIC (TS${issue.code})`,
        issue.message,
        "",
        `PREVIEW [D] REMOVE BROKEN IMPORT`,
        removePreview.diff.trimEnd(),
        "",
      ].join("\n");
      writeTextFile(previewPath, previewContent);

      const brokenRootSym =
        unrecoverableSymbols.length === 1
          ? unrecoverableSymbols[0]!
          : issue.brokenSymbol
            ? issue.brokenSymbol
            : unrecoverableSymbols.length > 1
              ? [...unrecoverableSymbols].sort().join(",")
              : "*";

      rows.push({
        id,
        kind: "BROKEN",
        badge: "B",
        file: fileRel,
        line: issue.line,
        symbol: brokenSymLabel,
        meta: issue.module,
        target: symbolArgForRemoval ?? "",
        recoverable: "0",
        gitOrigin: "-",
        previewFile: previewPath,
        detail: `TS${issue.code} ${issue.message}`,
        rootKey: `${rootModuleKey}::${brokenRootSym}`,
      });
    }
  }

  for (const orphan of deadCodeResult.orphans) {
    const id = nextId("D");
    const fileRel = stripLeadingDotSlash(orphan.file);
    const absSource = path.join(ROOT, fileRel);
    const mutationPreview = planRemoveUnusedExport({
      root: ROOT,
      relFile: fileRel,
      symbolName: orphan.name,
      line: orphan.line,
      usagesFile: symbolUsagesPath,
    });

    const previewPath = path.join(previewsDir, `${id}.txt`);
    const actionHint =
      mutationPreview.actionKind === "unexport"
        ? "UNEXPORT (referenced internally in same file)"
        : "DELETE DECLARATION (0 references in project)";
    const previewContent = [
      `SOURCE (${fileRel}:${orphan.line})`,
      buildSourceSnippet(absSource, orphan.line).trimEnd(),
      "",
      `DEAD CODE (${orphan.kind}${orphan.defaultExport ? ", default export" : ""})`,
      `Symbol ID: ${orphan.id}`,
      "",
      `PREVIEW [D] ${actionHint}`,
      mutationPreview.diff.trimEnd(),
      "",
    ].join("\n");
    writeTextFile(previewPath, previewContent);

    rows.push({
      id,
      kind: "DEAD",
      badge: "D",
      file: fileRel,
      line: orphan.line,
      symbol: orphan.name,
      meta: orphan.kind,
      target: orphan.id,
      recoverable: "0",
      gitOrigin: "-",
      previewFile: previewPath,
      detail: `unused ${orphan.kind}`,
      rootKey: "-",
    });
  }

  const countR = rows.filter((r) => r.badge === "R").length;
  const countB = rows.filter((r) => r.badge === "B").length;
  const countD = rows.filter((r) => r.badge === "D").length;

  const tsvLines = rows.map((r) =>
    [
      r.id,
      r.kind,
      r.badge,
      r.file,
      String(r.line),
      r.symbol,
      r.meta,
      r.target,
      r.recoverable,
      r.gitOrigin,
      r.previewFile,
      r.detail,
      r.rootKey,
    ]
      .map(sanitizeTsvField)
      .join("\t"),
  );

  writeTextFile(
    summaryPath,
    `OK\t${sanitizeTsvField(tsconfigRel)}\t${analysis.sourceFileCount}\t${deadCodeResult.totalExported}\t${countR}\t${countB}\t${countD}\n`,
  );
  writeTextFile(itemsPath, tsvLines.length > 0 ? `${tsvLines.join("\n")}\n` : "");
}

try {
  main();
} catch (err: unknown) {
  reportGitFlowError(err);
  process.exit(1);
}
