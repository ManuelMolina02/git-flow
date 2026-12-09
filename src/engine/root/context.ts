import path from "path";
import fs from "fs";
import {
  assertSupportedNodeVersion,
  extractErrorMessage,
  getArg,
  hasFlag,
  reportGitFlowError,
  resolveCanonicalPath,
  resolveFromInvocation,
} from "../lib/cli";
import {
  BROKEN_IMPORTS_JSON_PATH,
  BROKEN_IMPORTS_MD_PATH,
  DEAD_CODE_REPORT_PATH,
  DOCS_FOLDER,
  getSupabaseQueryMapPath,
  IMPORT_MAP_PATH,
  MISSING_MODULES_CSV_PATH,
  MODULE_SUMMARY_PATH,
  RECOVERY_FOLDER,
  RECOVERY_PLAN_PATH,
  REFERENCE_GRAPH_PATH,
  REPORT_FOLDER,
  ROOT,
  SYMBOL_INDEX_PATH,
  SYMBOL_USAGES_JSON_PATH,
  SYMBOL_USAGES_MD_PATH,
} from "../lib/constants";
import {
  cloneDefaultContextConfig,
  DEFAULT_CONTEXT_CONFIG,
  loadContextConfig,
} from "../lib/context-config";
import {
  normalizeRelativePosix,
  resolveWithinDir,
  toPosixPath,
} from "../lib/fs-utils";
import { findProjectTsConfig, tryCreateProjectProgram } from "../lib/program";
import type {
  BatchSlicingResult,
  ContextConfig,
  SemanticSliceMap,
  SemanticSliceOptions,
  StepResult,
} from "../lib/types";

// Tools de mapeamento e arquitetura (flow/mapping e flow/architecture)
import { generateSymbolIndex } from "../tools/01_generate-symbol-index";
import { generateReferenceGraph } from "../tools/03_generate-reference-graph";
import { generateImportMap } from "../tools/04_generate-import-map";
import { generatePageDependencyTree } from "../tools/05_generate-page-dependency-tree";
import { generateSupabaseQueryMap } from "../tools/06_generate-supabase-query-map";
import { sliceSymbols } from "../tools/08_semantic-slicer";
import { generateSymbolUsages } from "../tools/11_generate-symbol-usages";

// Tools de auditoria, relatórios e snapshots (flow/reports)
import { analyzeBrokenImports } from "../tools/00_analyze-broken-imports";
import { generateReports } from "../tools/01_ensure-reportsFolder";
import { generateSourceSnapshot } from "../tools/07_generate-source-snapshot";
import { analyzeDeadCode } from "../tools/09_analyze-dead-code";
import { recoverSymbols } from "../utils/recover-symbols";

export interface RunOrchestratorOptions {
  root?: string | undefined;
  skipDocs?: boolean | undefined;
  skipAudit?: boolean | undefined;
  skipRecovery?: boolean | undefined;
  /** Quando verdadeiro, executa a análise de símbolos exportados órfãos (flow/reports/dead-code.md). */
  analyzeDeadCode?: boolean | undefined;
  /** Lista opcional de symbolIds (`path::name`) para extração via Semantic Slicing. */
  sliceSymbols?: string[] | undefined;
  /** Quando verdadeiro, aplica  fallback para a linha do índice se o nó não for encontrado na AST. */
  sliceFallbackToLine?: boolean | undefined;
}

function resolveTargetRoot(override?: string): string {
  return override
    ? resolveCanonicalPath(resolveFromInvocation(override))
    : ROOT;
}

function assertValidRootDirectory(root: string): void {
  const displayRoot = toPosixPath(root);
  let stat: fs.Stats;
  try {
    stat = fs.statSync(root);
  } catch (err: unknown) {
    const code =
      err && typeof err === "object" && "code" in err
        ? (err as NodeJS.ErrnoException).code
        : undefined;
    if (code === "ENOENT") {
      throw new Error(
        `Diretório raiz do projeto não encontrado: '${displayRoot}'.`,
      );
    }
    if (code === "EACCES" || code === "EPERM") {
      throw new Error(
        `Permissão negada (${code}) ao acessar o diretório raiz '${displayRoot}'.`,
      );
    }
    throw new Error(
      `Não foi possível acessar o diretório raiz '${displayRoot}': ${extractErrorMessage(err)}`,
    );
  }

  if (!stat.isDirectory()) {
    throw new Error(
      `O caminho raiz informado não é um diretório: '${displayRoot}'.`,
    );
  }
}

/** Dispara o Semantic Slicer em lote e retorna slices + metadados detalhados. */
export function sliceContextSymbols(
  symbolIds: readonly string[],
  options: SemanticSliceOptions = {},
): BatchSlicingResult {
  const root = resolveTargetRoot(options.root);
  return sliceSymbols(symbolIds, {
    ...options,
    root,
    indexFile:
      options.indexFile ??
      (options.root
        ? path.join(root, "flow", "mapping", "symbol-index.json")
        : SYMBOL_INDEX_PATH),
  });
}

function runOrchestrator(options: RunOrchestratorOptions = {}): {
  success: boolean;
  results: StepResult[];
  slices?: SemanticSliceMap | undefined;
} {
  const results: StepResult[] = [];
  let slices: SemanticSliceMap | undefined;

  try {
    assertSupportedNodeVersion();

    const root = resolveTargetRoot(options.root);
    assertValidRootDirectory(root);

    const hasCustomRoot = Boolean(options.root);
    const docsFolder = hasCustomRoot ? path.join(root, "flow") : DOCS_FOLDER;
    const mappingFolder = path.join(docsFolder, "mapping");
    const reportsFolder = hasCustomRoot
      ? path.join(docsFolder, "reports")
      : REPORT_FOLDER;
    const recoveryFolder = hasCustomRoot
      ? path.join(reportsFolder, "recovery")
      : RECOVERY_FOLDER;
    const symbolIndexPath = hasCustomRoot
      ? path.join(mappingFolder, "symbol-index.json")
      : SYMBOL_INDEX_PATH;
    const symbolUsagesJsonPath = hasCustomRoot
      ? path.join(mappingFolder, "symbol-usages.json")
      : SYMBOL_USAGES_JSON_PATH;
    const symbolUsagesMdPath = hasCustomRoot
      ? path.join(mappingFolder, "symbol-usages.md")
      : SYMBOL_USAGES_MD_PATH;
    const referenceGraphPath = hasCustomRoot
      ? path.join(docsFolder, "architecture", "reference-graph.json")
      : REFERENCE_GRAPH_PATH;
    const importMapPath = hasCustomRoot
      ? path.join(mappingFolder, "importMap.md")
      : IMPORT_MAP_PATH;
    const deadCodeReportPath = hasCustomRoot
      ? path.join(reportsFolder, "dead-code.md")
      : DEAD_CODE_REPORT_PATH;
    const brokenImportsJsonPath = hasCustomRoot
      ? path.join(reportsFolder, "broken-imports.json")
      : BROKEN_IMPORTS_JSON_PATH;
    const moduleSummaryPath = hasCustomRoot
      ? path.join(reportsFolder, "module-summary.json")
      : MODULE_SUMMARY_PATH;
    const missingModulesCsvPath = hasCustomRoot
      ? path.join(reportsFolder, "missing-modules.csv")
      : MISSING_MODULES_CSV_PATH;
    const brokenImportsMdPath = hasCustomRoot
      ? path.join(reportsFolder, "broken-imports.md")
      : BROKEN_IMPORTS_MD_PATH;
    const recoveryPlanPath = hasCustomRoot
      ? path.join(reportsFolder, "recovery-plan.md")
      : RECOVERY_PLAN_PATH;

    console.log("==========================================================");
    console.log(" GITFLOW CONTEXT & AUDIT ORCHESTRATOR");
    console.log("==========================================================");
    console.log(`Raiz do projeto alvo: ${toPosixPath(root)}`);

    let config: ContextConfig = DEFAULT_CONTEXT_CONFIG;
    let source: string | null = null;
    try {
      const loaded = loadContextConfig(root);
      config = loaded.config;
      source = loaded.source;
    } catch (err: unknown) {
      console.warn(
        `[GitFlow Warning]: Falha ao carregar context.config.json (${extractErrorMessage(err)}). Usando configurações padrão.`,
      );
      config = cloneDefaultContextConfig();
      source = null;
    }

    if (source) {
      console.log(`Configuração carregada de: ${toPosixPath(source)}`);
    } else {
      console.log(
        "Usando configurações padrão (context.config.json não detectado ou inválido).",
      );
      const discoveredTsConfig = findProjectTsConfig(root);
      if (discoveredTsConfig) {
        const tsDirRel = normalizeRelativePosix(
          path.dirname(discoveredTsConfig),
          root,
        );
        if (
          tsDirRel &&
          tsDirRel !== "." &&
          !config.symbolIndex.scanDirs.some(
            (d) => tsDirRel === d || tsDirRel.startsWith(`${d}/`),
          )
        ) {
          config.symbolIndex.scanDirs = [
            ...config.symbolIndex.scanDirs,
            tsDirRel,
          ];
          config.importMap.scanDirs = [...config.importMap.scanDirs, tsDirRel];
        }
      }
    }
    console.log("----------------------------------------------------------\n");

    const sharedProjectProgram = tryCreateProjectProgram(root);

    // ==========================================================
    // ETAPA 1: Mapeamento e Arquitetura (flow/mapping e flow/architecture)
    // ==========================================================
    if (!options.skipDocs) {
      console.log(
        ">> [ETAPA 1/2] Gerando Mapeamento e Documentação Arquitetural (flow/mapping e flow/architecture)...\n",
      );

      // 1.1 Symbol Index (flow/mapping/symbol-index.json)
      try {
        const res = generateSymbolIndex({
          root,
          scanDirs: config.symbolIndex.scanDirs,
          outputFile: symbolIndexPath,
        });
        results.push({
          step: "symbol-index",
          ok: true,
          outputs: [res.outputPath],
        });
      } catch (err: unknown) {
        const message = extractErrorMessage(err);
        console.error(`[GitFlow Error]: (symbol-index) ${message}`);
        results.push({
          step: "symbol-index",
          ok: false,
          outputs: [],
          error: message,
        });
      }

      // 1.2 Reference Graph (flow/architecture/reference-graph.json)
      try {
        const res = generateReferenceGraph({
          root,
          indexFile: symbolIndexPath,
          outputFile: referenceGraphPath,
          program: sharedProjectProgram?.program,
        });
        results.push({
          step: "reference-graph",
          ok: true,
          outputs: [res.outputPath],
        });
      } catch (err: unknown) {
        const message = extractErrorMessage(err);
        console.error(`[GitFlow Error]: (reference-graph) ${message}`);
        results.push({
          step: "reference-graph",
          ok: false,
          outputs: [],
          error: message,
        });
      }

      // 1.3 Symbol Usages Map (flow/mapping/symbol-usages.json & .md)
      try {
        const res = generateSymbolUsages({
          root,
          indexFile: symbolIndexPath,
          jsonOutputFile: symbolUsagesJsonPath,
          mdOutputFile: symbolUsagesMdPath,
          program: sharedProjectProgram?.program,
        });
        results.push({
          step: "symbol-usages",
          ok: true,
          outputs: res.mdOutputPath
            ? [res.jsonOutputPath, res.mdOutputPath]
            : [res.jsonOutputPath],
        });
      } catch (err: unknown) {
        const message = extractErrorMessage(err);
        console.error(`[GitFlow Error]: (symbol-usages) ${message}`);
        results.push({
          step: "symbol-usages",
          ok: false,
          outputs: [],
          error: message,
        });
      }

      // 1.4 Import Map (flow/mapping/importMap.md)
      try {
        const res = generateImportMap({
          root,
          scanDirs: config.importMap.scanDirs,
          outputFile: importMapPath,
        });
        results.push({
          step: "import-map",
          ok: true,
          outputs: [res.outputPath],
        });
      } catch (err: unknown) {
        const message = extractErrorMessage(err);
        console.error(`[GitFlow Error]: (import-map) ${message}`);
        results.push({
          step: "import-map",
          ok: false,
          outputs: [],
          error: message,
        });
      }

      // 1.4 Page Dependency Tree (flow/architecture/dependency-tree.md)
      try {
        const res = generatePageDependencyTree({
          root,
          pages: config.dependencyTree.pages,
          maxDepth: config.dependencyTree.maxDepth,
          includeExternalImports: config.dependencyTree.includeExternalImports,
          outputFile: resolveWithinDir(
            docsFolder,
            config.dependencyTree.output,
          ),
        });
        results.push({
          step: "dependency-tree",
          ok: true,
          outputs: res.outputPath ? [res.outputPath] : [],
        });
      } catch (err: unknown) {
        const message = extractErrorMessage(err);
        console.error(`[GitFlow Error]: (dependency-tree) ${message}`);
        results.push({
          step: "dependency-tree",
          ok: false,
          outputs: [],
          error: message,
        });
      }

      // 1.5 Supabase Query Map (flow/mapping/<flow>-supabase-query-map.md)
      try {
        const res = generateSupabaseQueryMap({
          root,
          flow: config.supabaseQueryMap.flow,
          sourceFiles: config.supabaseQueryMap.sourceFiles,
          flowKeywords: config.supabaseQueryMap.flowKeywords,
          tableKeywords: config.supabaseQueryMap.tableKeywords,
          outputFile: getSupabaseQueryMapPath(
            config.supabaseQueryMap.flow,
            mappingFolder,
          ),
        });
        results.push({
          step: "supabase-query-map",
          ok: true,
          outputs: res.outputPath ? [res.outputPath] : [],
        });
      } catch (err: unknown) {
        const message = extractErrorMessage(err);
        console.error(`[GitFlow Error]: (supabase-query-map) ${message}`);
        results.push({
          step: "supabase-query-map",
          ok: false,
          outputs: [],
          error: message,
        });
      }

      // 1.6 Source Snapshot (flow/reports/api-source-snapshot.md)
      try {
        const res = generateSourceSnapshot({
          root,
          sourceDir: config.sourceSnapshot.sourceDir,
          recursive: config.sourceSnapshot.recursive,
          extensions: config.sourceSnapshot.extensions,
          outputFile: resolveWithinDir(
            docsFolder,
            config.sourceSnapshot.output,
          ),
        });
        results.push({
          step: "source-snapshot",
          ok: true,
          outputs: res.outputPath ? [res.outputPath] : [],
        });
      } catch (err: unknown) {
        const message = extractErrorMessage(err);
        console.error(`[GitFlow Error]: (source-snapshot) ${message}`);
        results.push({
          step: "source-snapshot",
          ok: false,
          outputs: [],
          error: message,
        });
      }
    }

    // ==========================================================
    // ETAPA 2: Auditoria e Relatórios de Imports (flow/reports)
    // ==========================================================
    if (!options.skipAudit) {
      console.log(
        "\n>> [ETAPA 2/2] Executando Auditoria e Gerando Relatórios (flow/reports)...\n",
      );
      const projectProgram = sharedProjectProgram;

      if (!projectProgram) {
        console.log(
          "[Audit] Nenhum tsconfig.json encontrado no projeto. Auditoria de imports TypeScript ignorada (repositório não-TS).",
        );
        results.push({
          step: "broken-imports-audit",
          ok: true,
          outputs: [],
        });
      } else {
        try {
          const analysis = analyzeBrokenImports(root, projectProgram.program);
          generateReports(analysis, root);
          results.push({
            step: "broken-imports-audit",
            ok: true,
            outputs: [
              brokenImportsJsonPath,
              moduleSummaryPath,
              missingModulesCsvPath,
              brokenImportsMdPath,
              recoveryPlanPath,
            ],
          });
        } catch (err: unknown) {
          const message = extractErrorMessage(err);
          console.error(`[GitFlow Error]: (broken-imports-audit) ${message}`);
          results.push({
            step: "broken-imports-audit",
            ok: false,
            outputs: [],
            error: message,
          });
        }

        // Recuperação via git (se houver module-summary.json com pendências)
        if (!options.skipRecovery) {
          if (fs.existsSync(moduleSummaryPath)) {
            try {
              const rec = recoverSymbols(moduleSummaryPath, root);
              console.log(
                `\nSímbolos recuperados via Git: ${rec.recovered.length}`,
              );
              console.log(`Não encontrados: ${rec.notFound.length}`);
              results.push({
                step: "git-recovery",
                ok: true,
                outputs: rec.recovered.map((s) =>
                  path.join(recoveryFolder, `${s}.ts`),
                ),
              });
            } catch (err: unknown) {
              const message = extractErrorMessage(err);
              console.error(`[GitFlow Error]: (git-recovery) ${message}`);
              results.push({
                step: "git-recovery",
                ok: false,
                outputs: [],
                error: message,
              });
            }
          }
        }
      }
    }

    // ==========================================================
    // ETAPA OPCIONAL: Dead Code Analysis (símbolos órfãos)
    // ==========================================================
    if (options.analyzeDeadCode) {
      console.log(
        "\n>> [DEAD CODE ANALYSIS] Analisando símbolos exportados sem dependentes (flow/reports/dead-code.md)...\n",
      );
      try {
        const res = analyzeDeadCode({
          root,
          indexFile: symbolIndexPath,
          graphFile: referenceGraphPath,
          outputFile: deadCodeReportPath,
          ignorePatterns: config.deadCode.ignorePatterns,
          safeList: config.deadCode.safeList,
        });
        results.push({
          step: "dead-code-analysis",
          ok: true,
          outputs: [res.outputPath],
        });
      } catch (err: unknown) {
        const message = extractErrorMessage(err);
        console.error(`[GitFlow Error]: (dead-code-analysis) ${message}`);
        results.push({
          step: "dead-code-analysis",
          ok: false,
          outputs: [],
          error: message,
        });
      }
    }

    // ==========================================================
    // ETAPA OPCIONAL: Semantic Slicing (extração cirúrgica via AST)
    // ==========================================================
    if (options.sliceSymbols && options.sliceSymbols.length > 0) {
      console.log(
        `\n>> [SEMANTIC SLICING] Extraindo ${options.sliceSymbols.length} símbolo(s) via AST...\n`,
      );
      try {
        const batch = sliceContextSymbols(options.sliceSymbols, {
          root,
          indexFile: symbolIndexPath,
          fallbackToLine: options.sliceFallbackToLine,
        });
        slices = batch.slices;
        const ok = batch.errorCount === 0;
        const errors = Object.values(batch.details)
          .filter((d) => !d.ok && d.error)
          .map((d) => d.error)
          .join("; ");
        results.push({
          step: "semantic-slicing",
          ok,
          outputs: Object.keys(batch.slices),
          error: ok
            ? undefined
            : errors || `${batch.errorCount} símbolo(s) falharam.`,
        });
      } catch (err: unknown) {
        const message = extractErrorMessage(err);
        console.error(`[GitFlow Error]: (semantic-slicing) ${message}`);
        results.push({
          step: "semantic-slicing",
          ok: false,
          outputs: [],
          error: message,
        });
      }
    }

    console.log("\n==========================================================");
    console.log(" GITFLOW — RESUMO DA EXECUÇÃO");
    console.log("==========================================================");
    for (const r of results) {
      const status = r.ok ? "✓ OK" : "✗ ERRO";
      console.log(
        `${status.padEnd(8)} ${r.step} ${r.error ? `(${r.error})` : ""}`,
      );
    }
    console.log("==========================================================\n");

    const success = results.every((r) => r.ok);
    return { success, results, slices };
  } catch (err: unknown) {
    const message = extractErrorMessage(err);
    reportGitFlowError(err);
    results.push({
      step: "orchestrator",
      ok: false,
      outputs: [],
      error: message,
    });
    return { success: false, results, slices };
  }
}

// Execução direta via CLI se chamado como script principal
if (require.main === module) {
  try {
    assertSupportedNodeVersion();

    const sliceArg = getArg("slice");
    const requestedSymbols = sliceArg
      ? sliceArg
          .split(",")
          .map((s) => s.trim())
          .filter(Boolean)
      : undefined;

    const { success, slices } = runOrchestrator({
      skipDocs: hasFlag("skip-flow") || hasFlag("skip-docs"),
      skipAudit: hasFlag("skip-audit"),
      skipRecovery: hasFlag("skip-recovery"),
      analyzeDeadCode: hasFlag("analyze-dead-code"),
      sliceSymbols: requestedSymbols,
      sliceFallbackToLine: hasFlag("fallback"),
    });

    if (slices) {
      console.log(JSON.stringify(slices, null, 2));
    }

    process.exit(success ? 0 : 1);
  } catch (err: unknown) {
    reportGitFlowError(err);
    process.exit(1);
  }
}
