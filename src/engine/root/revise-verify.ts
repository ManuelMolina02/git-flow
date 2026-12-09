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
import { writeTextFile } from "../lib/fs-utils";
import { tryCreateProjectProgram } from "../lib/program";
import {
  collectPreEmitErrors,
  diffDiagnosticsAgainstBaseline,
  exportJournalSummaryReport,
  loadReviseJournal,
  rollbackJournal,
  type BaselineDiagnosticsFile,
} from "../lib/revise-journal";

function sanitizeTsv(value: string): string {
  return value.replace(/[\t\r\n]+/g, " ").trim();
}

function requireArg(name: string): string {
  const value = getArg(name);
  if (!value) {
    throw new Error(`Parâmetro obrigatório '--${name}' ausente.`);
  }
  return value;
}

function runVerify(): void {
  const baselinePath = resolveFromInvocation(requireArg("baseline"));
  const outDir = resolveFromInvocation(requireArg("out-dir"));
  const journalArg = getArg("journal");
  const journalPath = journalArg ? resolveFromInvocation(journalArg) : undefined;

  fs.mkdirSync(outDir, { recursive: true });
  const statusPath = path.join(outDir, "verify-status.tsv");
  const errorsPath = path.join(outDir, "verify-errors.tsv");

  let journalEntryCount = 0;
  if (journalPath && fs.existsSync(journalPath)) {
    const journal = loadReviseJournal(journalPath, ROOT);
    journalEntryCount = journal.entries.filter((e) => !e.reverted).length;
  }

  const projectProgram = tryCreateProjectProgram(ROOT);
  if (!projectProgram) {
    writeTextFile(statusPath, `NO_TSCONFIG\t0\t0\t0\t${journalEntryCount}\n`);
    writeTextFile(errorsPath, "");
    return;
  }

  let baselineRecords: BaselineDiagnosticsFile["diagnostics"] = [];
  if (fs.existsSync(baselinePath)) {
    const parsed = JSON.parse(
      fs.readFileSync(baselinePath, "utf8"),
    ) as Partial<BaselineDiagnosticsFile>;
    if (Array.isArray(parsed.diagnostics)) {
      baselineRecords = parsed.diagnostics;
    }
  }

  const afterRecords = collectPreEmitErrors(projectProgram.program, ROOT);
  const newErrors = diffDiagnosticsAgainstBaseline(baselineRecords, afterRecords);

  const status = newErrors.length === 0 ? "OK" : "ERRORS";
  writeTextFile(
    statusPath,
    `${status}\t${baselineRecords.length}\t${afterRecords.length}\t${newErrors.length}\t${journalEntryCount}\n`,
  );

  const errorLines = newErrors.map((err) =>
    [
      sanitizeTsv(err.file),
      String(err.line),
      `TS${err.code}`,
      sanitizeTsv(err.message),
    ].join("\t"),
  );
  writeTextFile(
    errorsPath,
    errorLines.length > 0 ? `${errorLines.join("\n")}\n` : "",
  );
}

function runRollback(): void {
  const journalPath = resolveFromInvocation(requireArg("journal"));
  const entryId = getArg("entry-id");
  const result = rollbackJournal({
    root: ROOT,
    journalPath,
    entryId: entryId || undefined,
  });

  if (result.revertedEntryIds.length === 0) {
    process.stdout.write("No active mutations to roll back.\n");
    return;
  }

  process.stdout.write(
    `Rolled back ${result.revertedEntryIds.length} edit(s) [${result.revertedEntryIds.join(", ")}] across ${result.restoredFiles.length} file(s).\n`,
  );
}

function runListJournal(): void {
  const journalPath = resolveFromInvocation(requireArg("journal"));
  if (!fs.existsSync(journalPath)) return;

  const journal = loadReviseJournal(journalPath, ROOT);
  const lines: string[] = [];
  for (const entry of journal.entries) {
    if (entry.reverted) continue;
    lines.push(
      [
        sanitizeTsv(entry.id),
        sanitizeTsv(entry.action),
        sanitizeTsv(entry.file),
        String(entry.line),
        sanitizeTsv(entry.symbol),
        String(entry.relatedFiles.length),
        sanitizeTsv(entry.summary),
      ].join("\t"),
    );
  }
  if (lines.length > 0) {
    process.stdout.write(`${lines.join("\n")}\n`);
  }
}

function runExportSummary(): void {
  const journalPath = resolveFromInvocation(requireArg("journal"));
  const outputArg = getArg("output");
  const outputPath = outputArg ? resolveFromInvocation(outputArg) : undefined;
  const verifyStatusArg = getArg("verify-status");

  let verification:
    | {
        status: string;
        baselineErrors: number;
        afterErrors: number;
        newErrors: number;
      }
    | undefined;

  if (verifyStatusArg) {
    const statusAbs = resolveFromInvocation(verifyStatusArg);
    if (fs.existsSync(statusAbs)) {
      const rawLine = fs.readFileSync(statusAbs, "utf8").trim().split(/\r?\n/)[0] ?? "";
      const parts = rawLine.split("\t");
      if (parts.length >= 4) {
        verification = {
          status: parts[0] ?? "UNKNOWN",
          baselineErrors: Number.parseInt(parts[1] ?? "0", 10) || 0,
          afterErrors: Number.parseInt(parts[2] ?? "0", 10) || 0,
          newErrors: Number.parseInt(parts[3] ?? "0", 10) || 0,
        };
      }
    }
  }

  const res = exportJournalSummaryReport({
    root: ROOT,
    journalPath,
    outputPath,
    verification,
  });

  if (res.written) {
    process.stdout.write(`${res.outputPath}\n`);
  }
}

function main(): void {
  assertSupportedNodeVersion();

  if (hasFlag("verify")) {
    runVerify();
    return;
  }
  if (hasFlag("rollback")) {
    runRollback();
    return;
  }
  if (hasFlag("list-journal")) {
    runListJournal();
    return;
  }
  if (hasFlag("export-summary")) {
    runExportSummary();
    return;
  }

  throw new Error(
    "Informe uma operação: '--verify', '--rollback', '--list-journal' ou '--export-summary'.",
  );
}

try {
  main();
} catch (err: unknown) {
  reportGitFlowError(err);
  process.exit(1);
}
