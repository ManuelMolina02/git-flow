import fs from "fs";
import path from "path";

export const MIN_NODE_MAJOR = 18;

const VALUE_FLAGS = new Set([
  "root",
  "config",
  "slice",
  "symbols",
  "index",
  "safe-list",
  "ignore",
  "out-dir",
  "mode",
  "file",
  "line",
  "module",
  "symbol",
  "symbol-id",
  "code-file",
  "dest",
]);

/**
 * Converte caminhos estilo MSYS/Git Bash (`/c/Users/...`) em caminhos nativos
 * do Windows (`C:/Users/...`) quando executando em `win32`.
 */
function normalizeMsysPath(target: string): string {
  if (process.platform === "win32" && /^\/[a-zA-Z](\/|$)/.test(target)) {
    return `${target[1]!.toUpperCase()}:${target.slice(2) || "/"}`;
  }
  return target;
}

/**
 * Resolve `target` para um caminho absoluto canônico, resolvendo symlinks
 * (ex.: instalação global via NPM ou diretórios simbólicos) quando o alvo existir.
 * Caso o caminho ainda não exista ou não seja acessível, retorna `path.resolve`.
 */
export function resolveCanonicalPath(target: string): string {
  const normalized = normalizeMsysPath(target);
  const absolute = path.resolve(normalized);

  try {
    return typeof fs.realpathSync.native === "function"
      ? fs.realpathSync.native(absolute)
      : fs.realpathSync(absolute);
  } catch {
    return absolute;
  }
}

function resolveInvocationDir(): string {
  const rawInitCwd = process.env.INIT_CWD?.trim();
  if (rawInitCwd) {
    return resolveCanonicalPath(rawInitCwd);
  }

  try {
    return resolveCanonicalPath(process.cwd());
  } catch (err) {
    throw new Error(
      `Não foi possível determinar o diretório de execução atual: ${extractErrorMessage(err)}`,
    );
  }
}

/**
 * Diretório absoluto e canônico de onde o comando foi disparado.
 * Quando executado via `pnpm --dir` ou NPM global, preserva `INIT_CWD` se disponível
 * e resolve symlinks para garantir um caminho absoluto consistente.
 */
export const INVOCATION_DIR = resolveInvocationDir();

const args = process.argv.slice(2);

/** Lê `--name valor` ou `--name=valor` dos argumentos da linha de comando. */
export function getArg(name: string): string | undefined {
  const flag = `--${name}`;

  for (let index = 0; index < args.length; index++) {
    const current = args[index]!;

    if (current === flag) {
      const next = args[index + 1];
      return next && !next.startsWith("--") ? next : undefined;
    }

    if (current.startsWith(`${flag}=`)) {
      const value = current.slice(flag.length + 1);
      return value.length > 0 ? value : undefined;
    }
  }

  return undefined;
}

export function hasFlag(name: string): boolean {
  return args.includes(`--${name}`);
}

/**
 * Retorna o primeiro argumento posicional da CLI, ignorando flags e valores
 * pertencentes a flags conhecidas (como `--config <arquivo>` ou `--slice <ids>`).
 */
export function getPositionalArg(): string | undefined {
  for (let index = 0; index < args.length; index++) {
    const current = args[index]!;

    if (current.startsWith("--")) {
      const eqIndex = current.indexOf("=");
      if (eqIndex === -1) {
        const flagName = current.slice(2);
        if (VALUE_FLAGS.has(flagName)) {
          index++;
        }
      }
      continue;
    }

    if (current.startsWith("-")) {
      continue;
    }

    return current;
  }

  return undefined;
}

/** Resolve um caminho relativo ao diretório de invocação como caminho absoluto canônico. */
export function resolveFromInvocation(target: string): string {
  const normalized = normalizeMsysPath(target);
  const resolved = path.resolve(INVOCATION_DIR, normalized);
  return resolveCanonicalPath(resolved);
}

/** Valida em tempo de execução se a versão do Node.js atende ao requisito mínimo. */
export function assertSupportedNodeVersion(
  minMajor: number = MIN_NODE_MAJOR,
): void {
  const rawVersion = process.versions.node ?? "0.0.0";
  const major = Number.parseInt(rawVersion.split(".")[0] ?? "0", 10);

  if (Number.isNaN(major) || major < minMajor) {
    throw new Error(
      `Node.js v${rawVersion} não é suportado. GitFlow requer Node.js >= ${minMajor}.0.0.`,
    );
  }
}

/** Extrai uma mensagem limpa e legível de qualquer valor lançado em exceções. */
export function extractErrorMessage(err: unknown): string {
  if (err instanceof Error) {
    return err.message || "Erro inesperado durante a execução.";
  }
  if (typeof err === "string" && err.trim().length > 0) {
    return err.trim();
  }
  return "Erro inesperado durante a execução.";
}

export function reportGitFlowError(err: unknown): void {
  console.error(`[GitFlow Error]: ${extractErrorMessage(err)}`);
}
