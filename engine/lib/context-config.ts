import fs from "fs";
import path from "path";
import { extractErrorMessage, getArg, resolveFromInvocation } from "./cli";
import {
  API_SOURCE_SNAPSHOT_REL_PATH,
  CONTEXT_CONFIG_FILE,
  DEPENDENCY_TREE_REL_PATH,
  ROOT,
} from "./constants";
import { toPosixPath } from "./fs-utils";
import type { ContextConfig, ContextConfigOverrides } from "./types";

/**
 * Valores padrão genéricos e agnósticos de projeto.
 * Podem ser sobrescritos por seção via context.config.json na raiz
 * do projeto analisado ou via `--config <arquivo>`.
 */
export const DEFAULT_CONTEXT_CONFIG: ContextConfig = {
  symbolIndex: {
    scanDirs: ["app", "src", "components", "hooks", "lib"],
  },
  importMap: {
    scanDirs: ["app", "src", "components", "hooks", "lib"],
  },
  dependencyTree: {
    pages: [],
    output: DEPENDENCY_TREE_REL_PATH,
    maxDepth: 14,
    includeExternalImports: false,
  },
  supabaseQueryMap: {
    flow: "default",
    sourceFiles: [],
    flowKeywords: [],
    tableKeywords: [],
  },
  sourceSnapshot: {
    sourceDir: "app/api",
    output: API_SOURCE_SNAPSHOT_REL_PATH,
    recursive: true,
    extensions: [".ts", ".tsx", ".js", ".jsx", ".mjs", ".cjs"],
  },
  deadCode: {
    ignorePatterns: [],
    safeList: [],
  },
};

export interface LoadedContextConfig {
  config: ContextConfig;
  /** Arquivo de configuração aplicado, ou null se só os padrões foram usados. */
  source: string | null;
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return Boolean(value) && typeof value === "object" && !Array.isArray(value);
}

/** Cria uma cópia isolada de `DEFAULT_CONTEXT_CONFIG` para evitar mutações acidentais. */
export function cloneDefaultContextConfig(): ContextConfig {
  return {
    symbolIndex: {
      scanDirs: [...DEFAULT_CONTEXT_CONFIG.symbolIndex.scanDirs],
    },
    importMap: {
      scanDirs: [...DEFAULT_CONTEXT_CONFIG.importMap.scanDirs],
    },
    dependencyTree: {
      ...DEFAULT_CONTEXT_CONFIG.dependencyTree,
      pages: [...DEFAULT_CONTEXT_CONFIG.dependencyTree.pages],
    },
    supabaseQueryMap: {
      ...DEFAULT_CONTEXT_CONFIG.supabaseQueryMap,
      sourceFiles: [...DEFAULT_CONTEXT_CONFIG.supabaseQueryMap.sourceFiles],
      flowKeywords: [...DEFAULT_CONTEXT_CONFIG.supabaseQueryMap.flowKeywords],
      tableKeywords: [...DEFAULT_CONTEXT_CONFIG.supabaseQueryMap.tableKeywords],
    },
    sourceSnapshot: {
      ...DEFAULT_CONTEXT_CONFIG.sourceSnapshot,
      extensions: [...DEFAULT_CONTEXT_CONFIG.sourceSnapshot.extensions],
    },
    deadCode: {
      ignorePatterns: [...DEFAULT_CONTEXT_CONFIG.deadCode.ignorePatterns],
      safeList: [...DEFAULT_CONTEXT_CONFIG.deadCode.safeList],
    },
  };
}

function applyFlowOverride(config: ContextConfig): ContextConfig {
  if (process.env.FLOW) {
    config.supabaseQueryMap.flow = process.env.FLOW;
  }
  return config;
}

export function loadContextConfig(root: string = ROOT): LoadedContextConfig {
  const explicit = getArg("config");

  const configPath = explicit
    ? resolveFromInvocation(explicit)
    : path.join(root, CONTEXT_CONFIG_FILE);

  const displayPath = toPosixPath(configPath);
  const exists = fs.existsSync(configPath);

  if (explicit && !exists) {
    console.warn(
      `[GitFlow Warning]: Arquivo de configuração não encontrado em '${displayPath}'. Usando configurações padrão.`,
    );
    return {
      config: applyFlowOverride(cloneDefaultContextConfig()),
      source: null,
    };
  }

  if (!exists) {
    return {
      config: applyFlowOverride(cloneDefaultContextConfig()),
      source: null,
    };
  }

  let overrides: ContextConfigOverrides;
  try {
    const rawContent = fs.readFileSync(configPath, "utf8");
    const parsed: unknown = JSON.parse(rawContent);

    if (!isPlainObject(parsed)) {
      throw new Error("O conteúdo do arquivo JSON deve ser um objeto.");
    }

    overrides = parsed as ContextConfigOverrides;
  } catch (err: unknown) {
    console.warn(
      `[GitFlow Warning]: Arquivo de configuração corrompido ou ilegível em '${displayPath}' (${extractErrorMessage(err)}). Usando configurações padrão.`,
    );
    return {
      config: applyFlowOverride(cloneDefaultContextConfig()),
      source: null,
    };
  }

  const defaults = cloneDefaultContextConfig();

  const config: ContextConfig = {
    symbolIndex: {
      ...defaults.symbolIndex,
      ...(isPlainObject(overrides.symbolIndex) ? overrides.symbolIndex : {}),
    },
    importMap: {
      ...defaults.importMap,
      ...(isPlainObject(overrides.importMap) ? overrides.importMap : {}),
    },
    dependencyTree: {
      ...defaults.dependencyTree,
      ...(isPlainObject(overrides.dependencyTree)
        ? overrides.dependencyTree
        : {}),
    },
    supabaseQueryMap: {
      ...defaults.supabaseQueryMap,
      ...(isPlainObject(overrides.supabaseQueryMap)
        ? overrides.supabaseQueryMap
        : {}),
    },
    sourceSnapshot: {
      ...defaults.sourceSnapshot,
      ...(isPlainObject(overrides.sourceSnapshot)
        ? overrides.sourceSnapshot
        : {}),
    },
    deadCode: {
      ...defaults.deadCode,
      ...(isPlainObject(overrides.deadCode) ? overrides.deadCode : {}),
    },
  };

  return {
    config: applyFlowOverride(config),
    source: configPath,
  };
}
