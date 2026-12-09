import fs from "fs";
import {
  assertSupportedNodeVersion,
  getArg,
  hasFlag,
  reportGitFlowError,
  resolveFromInvocation,
} from "../lib/cli";
import { ROOT } from "../lib/constants";
import { recordMutationInJournal } from "../lib/revise-journal";
import {
  applyPlannedMutation,
  planBatchRemoveBrokenImports,
  planRemoveBrokenImport,
  planRemoveUnusedExport,
  planRestoreSymbol,
  planSafeListEntry,
  type BatchBrokenImportTarget,
  type PlannedBatchMutation,
  type PlannedDeadCodeMutation,
  type PlannedMutation,
} from "../tools/10_ast-mutations";

function parseFileLineSpec(raw: string): { relFile: string; line: number } {
  const trimmed = raw.trim();
  const lastColon = trimmed.lastIndexOf(":");
  if (lastColon <= 0 || lastColon === trimmed.length - 1) {
    throw new Error(
      `Especificação de alvo inválida (esperado 'arquivo:linha'): '${raw}'.`,
    );
  }
  const relFile = trimmed.slice(0, lastColon).trim();
  const lineRaw = trimmed.slice(lastColon + 1).trim();
  const line = Number.parseInt(lineRaw, 10);
  if (!relFile || Number.isNaN(line) || line < 1) {
    throw new Error(
      `Especificação de alvo inválida (esperado 'arquivo:linha'): '${raw}'.`,
    );
  }
  return { relFile, line };
}

function parseBatchTargets(params: {
  itemsArg?: string | undefined;
  targetsFileArg?: string | undefined;
}): BatchBrokenImportTarget[] {
  const targets: BatchBrokenImportTarget[] = [];

  if (params.targetsFileArg) {
    const fileAbs = resolveFromInvocation(params.targetsFileArg);
    if (!fs.existsSync(fileAbs)) {
      throw new Error(`Arquivo de alvos não encontrado: '${fileAbs}'.`);
    }
    const lines = fs
      .readFileSync(fileAbs, "utf8")
      .replace(/\r\n/g, "\n")
      .split("\n");
    for (const rawLine of lines) {
      const lineText = rawLine.trim();
      if (!lineText) continue;
      if (lineText.includes("\t")) {
        const parts = rawLine.replace(/\r$/, "").split("\t");
        const relFile = (parts[0] ?? "").trim();
        const lineNum = Number.parseInt((parts[1] ?? "").trim(), 10);
        if (!relFile || Number.isNaN(lineNum) || lineNum < 1) {
          throw new Error(`Linha inválida em '--targets-file': '${rawLine}'.`);
        }
        const modSpec = (parts[2] ?? "").trim() || undefined;
        const symName = (parts[3] ?? "").trim() || undefined;
        targets.push({
          relFile,
          line: lineNum,
          moduleSpecifier: modSpec,
          symbolName: symName,
        });
      } else {
        const parsed = parseFileLineSpec(lineText);
        targets.push({
          relFile: parsed.relFile,
          line: parsed.line,
        });
      }
    }
  }

  if (params.itemsArg) {
    for (const token of params.itemsArg.split(",")) {
      const trimmed = token.trim();
      if (!trimmed) continue;
      const parsed = parseFileLineSpec(trimmed);
      targets.push({
        relFile: parsed.relFile,
        line: parsed.line,
      });
    }
  }

  if (targets.length === 0) {
    throw new Error(
      "Nenhum alvo válido informado via '--items' ou '--targets-file'.",
    );
  }
  return targets;
}

function requireArg(name: string): string {
  const value = getArg(name);
  if (!value) {
    throw new Error(`Parâmetro obrigatório '--${name}' ausente.`);
  }
  return value;
}

function main(): void {
  assertSupportedNodeVersion();

  const mode = requireArg("mode");
  const dryRun = hasFlag("dry-run") || !hasFlag("apply");
  const journalArg = getArg("journal");
  const journalPath = journalArg ? resolveFromInvocation(journalArg) : undefined;

  let mutation: PlannedMutation | PlannedDeadCodeMutation | PlannedBatchMutation;
  let journalSymbol = "";
  let journalLine = 0;
  let journalKind = mode;
  let extractedCode: string | undefined;

  switch (mode) {
    case "restore": {
      const importingFile = requireArg("file");
      const moduleSpecifier = requireArg("module");
      const symbolName = requireArg("symbol");
      const codeFile = resolveFromInvocation(requireArg("code-file"));
      const destArg = getArg("dest") ?? "recovery";
      const destination = destArg === "module" ? "module" : "recovery";
      const code = fs.readFileSync(codeFile, "utf8");
      const lineRaw = getArg("line");
      const parsedLine = lineRaw ? Number.parseInt(lineRaw, 10) : 0;
      journalSymbol = symbolName;
      journalLine = !Number.isNaN(parsedLine) && parsedLine > 0 ? parsedLine : 1;
      journalKind = destination;
      extractedCode = code;
      mutation = planRestoreSymbol({
        root: ROOT,
        importingFile,
        moduleSpecifier,
        symbolName,
        extractedCode: code,
        destination,
      });
      break;
    }

    case "remove-import": {
      const itemsArg = getArg("items");
      const targetsFileArg = getArg("targets-file");
      const moduleSpecifierArg = getArg("module");
      const symbolName = getArg("symbol");

      if (itemsArg || targetsFileArg) {
        const batchTargets = parseBatchTargets({
          itemsArg,
          targetsFileArg,
        });
        const batchMutation = planBatchRemoveBrokenImports({
          root: ROOT,
          targets: batchTargets,
          defaultModuleSpecifier: moduleSpecifierArg,
          defaultSymbolName: symbolName,
        });
        journalSymbol =
          symbolName ??
          batchTargets[0]?.symbolName ??
          moduleSpecifierArg ??
          batchTargets[0]?.moduleSpecifier ??
          "batch-import";
        journalLine = batchTargets[0]?.line ?? 1;
        journalKind =
          batchMutation.changedFiles > 1 ? "import-batch" : "import";
        mutation = batchMutation;
      } else {
        const relFile = requireArg("file");
        const lineRaw = requireArg("line");
        const line = Number.parseInt(lineRaw, 10);
        if (Number.isNaN(line) || line < 1) {
          throw new Error(`Número de linha inválido: '${lineRaw}'.`);
        }
        const moduleSpecifier = requireArg("module");
        journalSymbol = symbolName ?? moduleSpecifier;
        journalLine = line;
        journalKind = "import";
        mutation = planRemoveBrokenImport({
          root: ROOT,
          relFile,
          line,
          moduleSpecifier,
          symbolName,
        });
      }
      break;
    }

    case "safelist": {
      const symbolId = requireArg("symbol-id");
      journalSymbol = symbolId;
      journalLine = 1;
      journalKind = "safelist";
      mutation = planSafeListEntry({
        root: ROOT,
        symbolId,
      });
      break;
    }

    case "remove-export": {
      const relFile = requireArg("file");
      const symbolName = requireArg("symbol");
      const lineRaw = getArg("line");
      const line = lineRaw ? Number.parseInt(lineRaw, 10) : undefined;
      const usagesArg = getArg("usages");
      const usagesFile = usagesArg ? resolveFromInvocation(usagesArg) : undefined;
      const deadCodeMutation = planRemoveUnusedExport({
        root: ROOT,
        relFile,
        symbolName,
        line: line && !Number.isNaN(line) ? line : undefined,
        usagesFile,
      });
      journalSymbol = symbolName;
      journalLine = line && !Number.isNaN(line) ? line : 1;
      journalKind = deadCodeMutation.actionKind;
      mutation = deadCodeMutation;
      break;
    }

    default:
      throw new Error(`Modo de mutação desconhecido: '${mode}'.`);
  }

  if (dryRun) {
    process.stdout.write(mutation.diff);
  } else {
    if (journalPath && mutation.changed) {
      const related =
        "relatedMutations" in mutation && Array.isArray(mutation.relatedMutations)
          ? mutation.relatedMutations
              .filter((m) => m.changed)
              .map((m) => ({
                file: m.targetRelPath,
                absPath: m.targetAbsPath,
                summary: m.summary,
              }))
          : [];

      recordMutationInJournal({
        root: ROOT,
        journalPath,
        action: mode,
        file: mutation.targetRelPath,
        line: journalLine,
        symbol: journalSymbol,
        kind: journalKind,
        summary: mutation.summary,
        extractedCode,
        relatedFiles: related,
      });
    }

    applyPlannedMutation(mutation);
    process.stdout.write(`${mutation.summary}\n`);
  }
}

try {
  main();
} catch (err: unknown) {
  reportGitFlowError(err);
  process.exit(1);
}
