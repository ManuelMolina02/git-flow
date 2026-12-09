import fs from "fs";
import path from "path";
import ts from "typescript";
import { REVISE_JOURNAL_REPORT_PATH, ROOT } from "./constants";
import {
  normalizeRelativePosix,
  resolveWithinDir,
  writeTextFile,
} from "./fs-utils";

export interface CompilerDiagnosticRecord {
  file: string;
  line: number;
  column: number;
  code: number;
  message: string;
  signature: string;
}

export interface BaselineDiagnosticsFile {
  capturedAt: string;
  root: string;
  errorCount: number;
  diagnostics: CompilerDiagnosticRecord[];
}

export interface JournalRelatedFile {
  file: string;
  backupPath: string;
  existedBefore: boolean;
  summary: string;
}

export interface ReviseJournalEntry {
  id: string;
  timestamp: string;
  action: string;
  file: string;
  line: number;
  symbol: string;
  kind: string;
  summary: string;
  extractedCode?: string | undefined;
  backupPath: string;
  existedBefore: boolean;
  relatedFiles: JournalRelatedFile[];
  reverted?: boolean | undefined;
}

export interface ReviseJournal {
  sessionStartedAt: string;
  root: string;
  entries: ReviseJournalEntry[];
}

export interface ReviseJournalReportSummary {
  generatedAt: string;
  sessionStartedAt: string;
  root: string;
  totalMutations: number;
  revertedMutations: number;
  verification?: {
    status: string;
    baselineErrors: number;
    afterErrors: number;
    newErrors: number;
  } | undefined;
  entries: Array<{
    id: string;
    timestamp: string;
    action: string;
    file: string;
    line: number;
    symbol: string;
    kind: string;
    summary: string;
    relatedFiles: string[];
    reverted: boolean;
  }>;
}

function normalizeDiagnosticMessage(message: string): string {
  return message.replace(/\r\n/g, "\n").replace(/\s+/g, " ").trim();
}

export function buildDiagnosticSignature(
  file: string,
  code: number,
  message: string,
): string {
  return `${file}|TS${code}|${normalizeDiagnosticMessage(message)}`;
}

/**
 * Coleta todos os erros de compilação (DiagnosticCategory.Error) de um `ts.Program`.
 */
export function collectPreEmitErrors(
  program: ts.Program,
  root: string = ROOT,
): CompilerDiagnosticRecord[] {
  const diagnostics = ts.getPreEmitDiagnostics(program);
  const records: CompilerDiagnosticRecord[] = [];

  for (const diag of diagnostics) {
    if (diag.category !== ts.DiagnosticCategory.Error) continue;

    const message = normalizeDiagnosticMessage(
      ts.flattenDiagnosticMessageText(diag.messageText, " "),
    );
    let file = "<global>";
    let line = 0;
    let column = 0;

    if (diag.file) {
      file = normalizeRelativePosix(diag.file.fileName, root);
      const pos = diag.file.getLineAndCharacterOfPosition(diag.start ?? 0);
      line = pos.line + 1;
      column = pos.character + 1;
    }

    records.push({
      file,
      line,
      column,
      code: diag.code,
      message,
      signature: buildDiagnosticSignature(file, diag.code, message),
    });
  }

  records.sort(
    (a, b) =>
      a.file.localeCompare(b.file) ||
      a.line - b.line ||
      a.column - b.column ||
      a.code - b.code ||
      a.message.localeCompare(b.message),
  );

  return records;
}

/**
 * Retorna apenas os diagnósticos recém-introduzidos (`after - baseline`) usando
 * contagem de multiconjunto por `(file, code, message)` para resistir a deslocamentos de linha.
 */
export function diffDiagnosticsAgainstBaseline(
  baseline: readonly CompilerDiagnosticRecord[],
  after: readonly CompilerDiagnosticRecord[],
): CompilerDiagnosticRecord[] {
  const baselineCounts = new Map<string, number>();
  for (const diag of baseline) {
    baselineCounts.set(
      diag.signature,
      (baselineCounts.get(diag.signature) ?? 0) + 1,
    );
  }

  const newlyIntroduced: CompilerDiagnosticRecord[] = [];
  for (const diag of after) {
    const remaining = baselineCounts.get(diag.signature) ?? 0;
    if (remaining > 0) {
      baselineCounts.set(diag.signature, remaining - 1);
    } else {
      newlyIntroduced.push(diag);
    }
  }

  return newlyIntroduced;
}

export function loadReviseJournal(
  journalPath: string,
  root: string = ROOT,
): ReviseJournal {
  if (!fs.existsSync(journalPath)) {
    return {
      sessionStartedAt: new Date().toISOString(),
      root: normalizeRelativePosix(root, root) || ".",
      entries: [],
    };
  }
  const raw = JSON.parse(fs.readFileSync(journalPath, "utf8")) as Partial<ReviseJournal>;
  return {
    sessionStartedAt:
      typeof raw.sessionStartedAt === "string"
        ? raw.sessionStartedAt
        : new Date().toISOString(),
    root: typeof raw.root === "string" ? raw.root : ".",
    entries: Array.isArray(raw.entries) ? raw.entries : [],
  };
}

export function saveReviseJournal(
  journalPath: string,
  journal: ReviseJournal,
): void {
  writeTextFile(journalPath, `${JSON.stringify(journal, null, 2)}\n`);
}

function writeBackupSnapshot(
  backupsDir: string,
  backupFileName: string,
  absFilePath: string,
): { backupPath: string; existedBefore: boolean } {
  const backupPath = path.join(backupsDir, backupFileName);
  const existedBefore = fs.existsSync(absFilePath);
  if (existedBefore) {
    const raw = fs.readFileSync(absFilePath, "utf8");
    writeTextFile(backupPath, raw);
  } else {
    writeTextFile(backupPath, "");
  }
  return { backupPath, existedBefore };
}

export interface RecordJournalParams {
  root?: string | undefined;
  journalPath: string;
  action: string;
  file: string;
  line: number;
  symbol: string;
  kind: string;
  summary: string;
  extractedCode?: string | undefined;
  relatedFiles?: Array<{
    file: string;
    absPath: string;
    summary: string;
  }> | undefined;
}

/**
 * Grava backups exatos dos arquivos ANTES de qualquer escrita em disco e
 * acrescenta uma entrada estruturada ao journal da sessão.
 */
export function recordMutationInJournal(
  params: RecordJournalParams,
): ReviseJournalEntry {
  const root = params.root ?? ROOT;
  const journal = loadReviseJournal(params.journalPath, root);
  const seq = journal.entries.length + 1;
  const id = `J${String(seq).padStart(3, "0")}`;
  const backupsDir = path.join(path.dirname(params.journalPath), "backups");
  fs.mkdirSync(backupsDir, { recursive: true });

  const primaryAbs = resolveWithinDir(root, params.file);
  const primaryRel = normalizeRelativePosix(primaryAbs, root);
  const primarySnap = writeBackupSnapshot(backupsDir, `${id}_0.bak`, primaryAbs);

  const seenFiles = new Set<string>([
    process.platform === "win32" ? primaryRel.toLowerCase() : primaryRel,
  ]);
  const relatedFiles: JournalRelatedFile[] = [];
  const relList = params.relatedFiles ?? [];
  for (let i = 0; i < relList.length; i++) {
    const item = relList[i]!;
    const relAbs = resolveWithinDir(root, item.file);
    const relNorm = normalizeRelativePosix(relAbs, root);
    const fileKey = process.platform === "win32" ? relNorm.toLowerCase() : relNorm;
    if (seenFiles.has(fileKey)) continue;
    seenFiles.add(fileKey);
    const snap = writeBackupSnapshot(
      backupsDir,
      `${id}_${relatedFiles.length + 1}.bak`,
      relAbs,
    );
    relatedFiles.push({
      file: relNorm,
      backupPath: snap.backupPath,
      existedBefore: snap.existedBefore,
      summary: item.summary,
    });
  }

  const entry: ReviseJournalEntry = {
    id,
    timestamp: new Date().toISOString(),
    action: params.action,
    file: primaryRel,
    line: params.line,
    symbol: params.symbol,
    kind: params.kind,
    summary: params.summary,
    extractedCode: params.extractedCode,
    backupPath: primarySnap.backupPath,
    existedBefore: primarySnap.existedBefore,
    relatedFiles,
    reverted: false,
  };

  journal.entries.push(entry);
  saveReviseJournal(params.journalPath, journal);
  return entry;
}

function restoreSingleSnapshot(
  root: string,
  relFile: string,
  backupPath: string,
  existedBefore: boolean,
): void {
  const targetAbs = resolveWithinDir(root, relFile);
  if (!existedBefore) {
    if (fs.existsSync(targetAbs)) {
      fs.unlinkSync(targetAbs);
    }
    return;
  }
  if (!fs.existsSync(backupPath)) {
    throw new Error(
      `Backup de rollback não encontrado para '${relFile}': '${backupPath}'.`,
    );
  }
  const originalContent = fs.readFileSync(backupPath, "utf8");
  writeTextFile(targetAbs, originalContent);
}

export interface RollbackResult {
  revertedEntryIds: string[];
  restoredFiles: string[];
}

/**
 * Restaura os snapshots originais registrados no journal (todos em ordem reversa,
 * ou uma entrada específica via `entryId`), sempre validando caminhos com `resolveWithinDir`.
 */
export function rollbackJournal(params: {
  root?: string | undefined;
  journalPath: string;
  entryId?: string | undefined;
}): RollbackResult {
  const root = params.root ?? ROOT;
  if (!fs.existsSync(params.journalPath)) {
    throw new Error(`Journal não encontrado em '${params.journalPath}'.`);
  }

  const journal = loadReviseJournal(params.journalPath, root);
  const revertedEntryIds: string[] = [];
  const restoredFilesSet = new Set<string>();

  const targets: ReviseJournalEntry[] = [];
  if (params.entryId) {
    const match = journal.entries.find((e) => e.id === params.entryId);
    if (!match) {
      throw new Error(
        `Entrada de journal '${params.entryId}' não encontrada em '${params.journalPath}'.`,
      );
    }
    if (!match.reverted) {
      targets.push(match);
    }
  } else {
    for (let i = journal.entries.length - 1; i >= 0; i--) {
      const entry = journal.entries[i]!;
      if (!entry.reverted) {
        targets.push(entry);
      }
    }
  }

  for (const entry of targets) {
    // Reverte arquivos relacionados primeiro, depois o arquivo principal
    for (let i = entry.relatedFiles.length - 1; i >= 0; i--) {
      const rel = entry.relatedFiles[i]!;
      restoreSingleSnapshot(root, rel.file, rel.backupPath, rel.existedBefore);
      restoredFilesSet.add(rel.file);
    }
    restoreSingleSnapshot(
      root,
      entry.file,
      entry.backupPath,
      entry.existedBefore,
    );
    restoredFilesSet.add(entry.file);
    entry.reverted = true;
    revertedEntryIds.push(entry.id);
  }

  saveReviseJournal(params.journalPath, journal);
  return {
    revertedEntryIds,
    restoredFiles: Array.from(restoredFilesSet),
  };
}

/**
 * Exporta um resumo limpo de auditoria da sessão para `flow/reports/revise-journal.json`
 * (sem duplicar arquivos brutos de backup em `flow/`).
 */
export function exportJournalSummaryReport(params: {
  root?: string | undefined;
  journalPath: string;
  outputPath?: string | undefined;
  verification?: {
    status: string;
    baselineErrors: number;
    afterErrors: number;
    newErrors: number;
  } | undefined;
}): { written: boolean; outputPath: string; totalMutations: number } {
  const root = params.root ?? ROOT;
  const outputPath =
    params.outputPath ??
    (params.root
      ? path.join(root, "flow", "reports", "revise-journal.json")
      : REVISE_JOURNAL_REPORT_PATH);

  if (!fs.existsSync(params.journalPath)) {
    return { written: false, outputPath, totalMutations: 0 };
  }

  const journal = loadReviseJournal(params.journalPath, root);
  if (journal.entries.length === 0) {
    return { written: false, outputPath, totalMutations: 0 };
  }

  const report: ReviseJournalReportSummary = {
    generatedAt: new Date().toISOString(),
    sessionStartedAt: journal.sessionStartedAt,
    root: journal.root,
    totalMutations: journal.entries.length,
    revertedMutations: journal.entries.filter((e) => Boolean(e.reverted)).length,
    verification: params.verification,
    entries: journal.entries.map((entry) => ({
      id: entry.id,
      timestamp: entry.timestamp,
      action: entry.action,
      file: entry.file,
      line: entry.line,
      symbol: entry.symbol,
      kind: entry.kind,
      summary: entry.summary,
      relatedFiles: entry.relatedFiles.map((r) => r.file),
      reverted: Boolean(entry.reverted),
    })),
  };

  writeTextFile(outputPath, `${JSON.stringify(report, null, 2)}\n`);
  return {
    written: true,
    outputPath,
    totalMutations: journal.entries.length,
  };
}
