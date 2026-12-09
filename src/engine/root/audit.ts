import fs from "fs";
import {
  assertSupportedNodeVersion,
  hasFlag,
  reportGitFlowError,
} from "../lib/cli";
import {
  DEAD_CODE_REPORT_PATH,
  REFERENCE_GRAPH_PATH,
  ROOT,
  SYMBOL_INDEX_PATH,
} from "../lib/constants";
import { loadContextConfig } from "../lib/context-config";
import { tryCreateProjectProgram } from "../lib/program";
import { analyzeBrokenImports } from "../tools/00_analyze-broken-imports";
import { generateReports } from "../tools/01_ensure-reportsFolder";
import { generateSymbolIndex } from "../tools/01_generate-symbol-index";
import { generateReferenceGraph } from "../tools/03_generate-reference-graph";
import { analyzeDeadCode } from "../tools/09_analyze-dead-code";

try {
  assertSupportedNodeVersion();

  const projectProgram = tryCreateProjectProgram(ROOT);
  if (!projectProgram) {
    console.log(
      "[GitFlow]: Nenhum tsconfig.json encontrado no projeto. Auditoria TypeScript ignorada.",
    );
  } else {
    const analysis = analyzeBrokenImports(ROOT, projectProgram.program);
    generateReports(analysis);
  }

  if (hasFlag("analyze-dead-code")) {
    const { config } = loadContextConfig(ROOT);

    if (!fs.existsSync(SYMBOL_INDEX_PATH)) {
      generateSymbolIndex({
        root: ROOT,
        scanDirs: config.symbolIndex.scanDirs,
        outputFile: SYMBOL_INDEX_PATH,
      });
    }

    if (!fs.existsSync(REFERENCE_GRAPH_PATH)) {
      generateReferenceGraph({
        root: ROOT,
        indexFile: SYMBOL_INDEX_PATH,
        outputFile: REFERENCE_GRAPH_PATH,
      });
    }

    analyzeDeadCode({
      root: ROOT,
      indexFile: SYMBOL_INDEX_PATH,
      graphFile: REFERENCE_GRAPH_PATH,
      outputFile: DEAD_CODE_REPORT_PATH,
      ignorePatterns: config.deadCode.ignorePatterns,
      safeList: config.deadCode.safeList,
    });
  }
} catch (err: unknown) {
  reportGitFlowError(err);
  process.exit(1);
}
