import fs from "fs";
import { MODULE_SUMMARY_PATH } from "../lib/constants";
import { analyzeBrokenImports } from "../tools/00_analyze-broken-imports";
import { generateReports } from "../tools/01_ensure-reportsFolder";
import { recoverSymbols } from "../utils/recover-symbols";

// 1. Extração: analisa o projeto e identifica imports quebrados
const analysis = analyzeBrokenImports();

// 2. Relatórios: garante a pasta reports e grava todos os arquivos
generateReports(analysis);

// 3. Recuperação: tenta restaurar os símbolos listados no module-summary.json
if (!fs.existsSync(MODULE_SUMMARY_PATH)) {
  console.log("module-summary.json não encontrado. Recuperação ignorada.");
  process.exit(0);
}

const recovery = recoverSymbols(MODULE_SUMMARY_PATH);

console.log("");
console.log(`Símbolos recuperados : ${recovery.recovered.length}`);
console.log(`Não encontrados      : ${recovery.notFound.length}`);
