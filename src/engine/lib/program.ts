import fs from "fs";
import path from "path";
import ts from "typescript";
import { EXCLUDED_DIRS } from "./constants";
import { safeReadDir } from "./fs-utils";

export interface ProjectProgramResult {
  program: ts.Program;
  tsconfigPath: string;
}

function isRegularFile(filePath: string): boolean {
  try {
    return fs.existsSync(filePath) && fs.statSync(filePath).isFile();
  } catch {
    return false;
  }
}

function listValidSubdirectories(dir: string): string[] {
  const dirResult = safeReadDir(dir);
  if (!dirResult.ok) return [];

  const subdirs: string[] = [];
  for (const entry of dirResult.entries) {
    if (entry.name.startsWith(".") || EXCLUDED_DIRS.has(entry.name)) {
      continue;
    }

    const fullPath = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      subdirs.push(fullPath);
      continue;
    }

    if (entry.isSymbolicLink()) {
      try {
        if (fs.statSync(fullPath).isDirectory()) {
          subdirs.push(fullPath);
        }
      } catch {
        // Ignora symlinks quebrados ou inacessíveis
      }
    }
  }

  return subdirs.sort((a, b) => {
    const baseA = path.basename(a);
    const baseB = path.basename(b);
    if (baseA === "src" && baseB !== "src") return -1;
    if (baseB === "src" && baseA !== "src") return 1;
    return baseA.localeCompare(baseB);
  });
}

/**
 * Localiza um `tsconfig.json` dentro de `root` sem escapar para diretórios pais.
 * Busca na raiz (profundidade 0), em subpastas diretas (profundidade 1)
 * e em até dois níveis (profundidade 2, ex.: `src/engine/tsconfig.json`).
 */
export function findProjectTsConfig(root: string): string | null {
  const resolvedRoot = path.resolve(root);
  const rootConfig = path.join(resolvedRoot, "tsconfig.json");
  if (isRegularFile(rootConfig)) {
    return rootConfig;
  }

  const level1Dirs = listValidSubdirectories(resolvedRoot);
  for (const dir1 of level1Dirs) {
    const candidate = path.join(dir1, "tsconfig.json");
    if (isRegularFile(candidate)) {
      return candidate;
    }
  }

  for (const dir1 of level1Dirs) {
    const level2Dirs = listValidSubdirectories(dir1);
    for (const dir2 of level2Dirs) {
      const candidate = path.join(dir2, "tsconfig.json");
      if (isRegularFile(candidate)) {
        return candidate;
      }
    }
  }

  return null;
}

/**
 * Carrega as compilerOptions do tsconfig.json dentro de `root`, se existir e for válido.
 * Retorna `null` quando não há tsconfig.json acessível.
 */
export function loadCompilerOptions(root: string): ts.CompilerOptions | null {
  const tsconfig = findProjectTsConfig(root);
  if (!tsconfig) return null;

  const config = ts.readConfigFile(tsconfig, ts.sys.readFile);
  if (config.error) return null;

  const parsedConfig = ts.parseJsonConfigFileContent(
    config.config,
    ts.sys,
    path.dirname(tsconfig),
  );

  return parsedConfig.options;
}

/**
 * Localiza o tsconfig.json dentro de `root` e cria o ts.Program do projeto.
 * Retorna `null` quando o repositório não possui `tsconfig.json` (projetos não-TS).
 */
export function tryCreateProjectProgram(
  root: string,
): ProjectProgramResult | null {
  const tsconfig = findProjectTsConfig(root);
  if (!tsconfig) return null;

  const config = ts.readConfigFile(tsconfig, ts.sys.readFile);

  if (config.error) {
    throw new Error(
      ts.flattenDiagnosticMessageText(config.error.messageText, "\n"),
    );
  }

  const parsedConfig = ts.parseJsonConfigFileContent(
    config.config,
    ts.sys,
    path.dirname(tsconfig),
  );

  const program = ts.createProgram({
    rootNames: parsedConfig.fileNames,
    options: parsedConfig.options,
  });

  return { program, tsconfigPath: tsconfig };
}

/**
 * Localiza o tsconfig.json dentro de `root` e cria o ts.Program do projeto.
 * Lança erro caso não exista `tsconfig.json`.
 */
export function createProjectProgram(root: string): ts.Program {
  const result = tryCreateProjectProgram(root);
  if (!result) {
    throw new Error("tsconfig.json não encontrado.");
  }
  return result.program;
}
