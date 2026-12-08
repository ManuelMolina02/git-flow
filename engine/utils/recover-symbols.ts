import fs from "fs";
import { MODULE_SUMMARY_PATH, ROOT } from "../lib/constants";
import type { ModuleSummaryJson } from "../lib/types";
import { recoverFromGit } from "../tools/03_recover-from-git";
import { extractSymbol } from "../tools/04_extract-symbol";
import { saveFiles, VALID_SYMBOL_NAME_RE } from "./saveFiles";

export interface RecoveryStats {
  recovered: string[];
  notFound: string[];
}

/**
 * Lê o module-summary.json e tenta recuperar do histórico do git
 * cada export nomeado ausente, gravando-o em docs/reports/recovery.
 */
export function recoverSymbols(
  summaryPath: string = MODULE_SUMMARY_PATH,
  root: string = ROOT,
): RecoveryStats {
  const summary: ModuleSummaryJson[] = JSON.parse(
    fs.readFileSync(summaryPath, "utf-8"),
  );

  const stats: RecoveryStats = { recovered: [], notFound: [] };

  for (const entry of summary) {
    for (const symbolName of entry.namedExports) {
      if (!VALID_SYMBOL_NAME_RE.test(symbolName)) {
        console.warn(
          `[GitFlow Warning]: Símbolo ignorado por nome inválido: '${symbolName}'.`,
        );
        stats.notFound.push(symbolName);
        continue;
      }

      console.log("recuperando:", symbolName);

      const gitResult = recoverFromGit(symbolName, root);

      if (!gitResult) {
        console.log("não encontrado no git:", symbolName);

        stats.notFound.push(symbolName);

        continue;
      }

      const extracted = extractSymbol(gitResult.content, symbolName);

      if (!extracted) {
        console.log("não encontrado na AST:", symbolName);

        stats.notFound.push(symbolName);

        continue;
      }

      const target = saveFiles(extracted, root);

      console.log("recuperado:", extracted.name, "→", target);

      stats.recovered.push(extracted.name);
    }
  }

  return stats;
}
