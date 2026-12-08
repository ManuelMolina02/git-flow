import path from "path";
import { REPORT_FOLDER } from "../lib/constants";
import type { AnalysisResult, BrokenImport } from "../lib/types";
import {
  ensureReportsFolder,
  writeCsv,
  writeJson,
  writeMarkdown,
  writeRecoveryPlan,
} from "../utils/generateFiles";

function printBrokenImportsByFolder(brokenImports: BrokenImport[]) {
  const grouped = new Map<string, BrokenImport[]>();

  for (const issue of brokenImports) {
    if (!grouped.has(issue.folder)) grouped.set(issue.folder, []);

    grouped.get(issue.folder)!.push(issue);
  }

  console.log("");
  console.log("============================================");
  console.log("IMPORTAÇÕES QUEBRADAS");
  console.log("============================================");
  console.log("");

  for (const [folder, list] of grouped) {
    console.log(`📁 ${folder}`);
    console.log("");

    for (const issue of list) {
      console.log(`  Arquivo : ${issue.file}`);
      console.log(`  Linha   : ${issue.line}:${issue.column}`);
      console.log(`  Import  : ${issue.module}`);
      console.log(`  Erro    : TS${issue.code}`);
      console.log(`  Mensagem: ${issue.message}`);
      console.log("");
    }
  }
}

function printStatistics(analysis: AnalysisResult) {
  const { brokenImports, folderSummary, ranking } = analysis;

  console.log("");

  console.log("---------------------------------------");

  console.log("Arquivos analisados:");

  console.log(analysis.sourceFileCount);

  console.log("");

  console.log("Imports encontrados:");

  console.log(analysis.importCount);

  console.log("---------------------------------------");

  console.log("");

  console.log("=======================================");

  console.log("Recovery Statistics");

  console.log("=======================================");

  console.log("");

  console.log(`Imports quebrados : ${brokenImports.length}`);

  console.log(`Pastas afetadas   : ${folderSummary.size}`);

  console.log(`Módulos ausentes  : ${ranking.length}`);

  console.log("");

  console.log("TOP 15 módulos mais utilizados");

  console.log("");

  ranking.slice(0, 15).forEach((item, index) => {
    console.log(
      `${String(index + 1).padStart(2, "0")}  ${String(item.occurrences).padStart(4, " ")}x   ${item.module}`,
    );
  });

  console.log("");

  console.log("=======================================");
}

/**
 * Garante a pasta reports e grava todos os relatórios
 * a partir do resultado da análise.
 */
export function generateReports(analysis: AnalysisResult, root?: string) {
  const reportFolder = root
    ? path.join(root, "docs", "reports")
    : REPORT_FOLDER;

  printBrokenImportsByFolder(analysis.brokenImports);

  printStatistics(analysis);

  ensureReportsFolder(reportFolder);

  writeJson(analysis.brokenImports, analysis.ranking, reportFolder);

  writeCsv(analysis.ranking, reportFolder);

  writeMarkdown(analysis.brokenImports, reportFolder);

  writeRecoveryPlan(analysis.ranking, reportFolder);

  console.log("");

  console.log("==========================================");

  console.log("Relatórios gerados");

  console.log("");

  console.log("✓ broken-imports.json");

  console.log("✓ module-summary.json");

  console.log("✓ missing-modules.csv");

  console.log("✓ broken-imports.md");

  console.log("✓ recovery-plan.md");

  console.log("");

  console.log("Pasta:");

  console.log(reportFolder);

  console.log("");

  console.log("==========================================");
}
