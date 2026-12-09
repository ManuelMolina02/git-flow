import fs from "fs";
import { assertSupportedNodeVersion, reportGitFlowError } from "../lib/cli";
import { MODULE_SUMMARY_PATH, ROOT } from "../lib/constants";
import { tryCreateProjectProgram } from "../lib/program";
import { analyzeBrokenImports } from "../tools/00_analyze-broken-imports";
import { generateReports } from "../tools/01_ensure-reportsFolder";
import { recoverSymbols } from "../utils/recover-symbols";

try {
  assertSupportedNodeVersion();

  if (!fs.existsSync(MODULE_SUMMARY_PATH)) {
    const projectProgram = tryCreateProjectProgram(ROOT);
    if (!projectProgram) {
      console.log("Nenhum tsconfig.json encontrado. Recuperação ignorada.");
      process.exit(0);
    }

    const analysis = analyzeBrokenImports(ROOT, projectProgram.program);
    generateReports(analysis);
  }

  if (!fs.existsSync(MODULE_SUMMARY_PATH)) {
    console.log("module-summary.json não encontrado. Recuperação ignorada.");
    process.exit(0);
  }

  const recovery = recoverSymbols(MODULE_SUMMARY_PATH);

  console.log("");
  console.log(`Símbolos recuperados : ${recovery.recovered.length}`);
  console.log(`Não encontrados      : ${recovery.notFound.length}`);
} catch (err: unknown) {
  reportGitFlowError(err);
  process.exit(1);
}
