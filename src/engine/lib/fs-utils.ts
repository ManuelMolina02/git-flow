import fs from "fs";
import path from "path";
import { EXCLUDED_DIRS, ROOT } from "./constants";

export interface WalkOptions {
  extensions: readonly string[];
  recursive?: boolean;
  excluded?: ReadonlySet<string>;
}

export type FsReadDirResult =
  | { ok: true; entries: fs.Dirent[] }
  | {
      ok: false;
      entries: fs.Dirent[];
      error: string;
      code?: string | undefined;
    };

export type FsWriteResult =
  | { ok: true; path: string }
  | {
      ok: false;
      path: string;
      error: string;
      code?: string | undefined;
    };

function getErrorCode(err: unknown): string | undefined {
  if (err && typeof err === "object" && "code" in err) {
    const code = (err as NodeJS.ErrnoException).code;
    return typeof code === "string" ? code : undefined;
  }
  return undefined;
}

/** Converte separadores de caminho do SO para POSIX (`/`). */
export function toPosixPath(filePath: string): string {
  return filePath.replace(/\\/g, "/");
}

/** Formata erros de sistema de arquivos (`EACCES`, `ENOENT`, etc.) em mensagens amigáveis. */
export function formatFsError(
  operation: "read" | "write",
  targetPath: string,
  err: unknown,
): string {
  const code = getErrorCode(err);
  const displayPath = toPosixPath(targetPath);

  if (code === "EACCES" || code === "EPERM") {
    return operation === "read"
      ? `Permissão negada (${code}) ao ler o diretório '${displayPath}'. Verifique as permissões de acesso.`
      : `Permissão negada (${code}) ao gravar o arquivo '${displayPath}'. Verifique as permissões de escrita.`;
  }

  if (code === "ENOENT") {
    return operation === "read"
      ? `Diretório não encontrado (${code}): '${displayPath}'.`
      : `Caminho ou diretório pai não encontrado (${code}) ao gravar '${displayPath}'.`;
  }

  if (code === "EROFS") {
    return `Sistema de arquivos somente leitura (${code}) ao gravar '${displayPath}'.`;
  }

  if (code === "EISDIR") {
    return `Não foi possível gravar em '${displayPath}' porque o destino é um diretório (${code}).`;
  }

  if (code === "ENOTDIR") {
    return `Caminho inválido (${code}): '${displayPath}' não é um diretório.`;
  }

  const detail = err instanceof Error ? err.message : String(err);
  return operation === "read"
    ? `Falha ao ler diretório '${displayPath}': ${detail}`
    : `Falha ao gravar arquivo '${displayPath}': ${detail}`;
}

/**
 * Wrapper seguro em torno de `fs.readdirSync` que trata `EACCES`, `ENOENT` e
 * outros erros de I/O sem derrubar o processo.
 */
export function safeReadDir(dir: string): FsReadDirResult {
  try {
    const entries = fs.readdirSync(dir, { withFileTypes: true });
    return { ok: true, entries };
  } catch (err: unknown) {
    return {
      ok: false,
      entries: [],
      error: formatFsError("read", dir, err),
      code: getErrorCode(err),
    };
  }
}

/**
 * Wrapper seguro em torno de `fs.mkdirSync` + `fs.writeFileSync` que trata
 * `EACCES`, `ENOENT` e demais erros de I/O retornando mensagem descritiva.
 */
export function safeWriteFile(target: string, content: string): FsWriteResult {
  const resolvedTarget = path.resolve(target);

  try {
    fs.mkdirSync(path.dirname(resolvedTarget), { recursive: true });
    fs.writeFileSync(resolvedTarget, content, "utf8");
    return { ok: true, path: resolvedTarget };
  } catch (err: unknown) {
    return {
      ok: false,
      path: resolvedTarget,
      error: formatFsError("write", resolvedTarget, err),
      code: getErrorCode(err),
    };
  }
}

function walkFilesInternal(
  dir: string,
  options: WalkOptions,
  visitedDirs: Set<string>,
): string[] {
  const { extensions, recursive = true, excluded = EXCLUDED_DIRS } = options;

  let canonicalDir: string;
  try {
    canonicalDir = fs.realpathSync(dir);
  } catch (err: unknown) {
    const code = getErrorCode(err);
    if (code === "ENOENT") return [];
    if (code === "EACCES" || code === "EPERM") {
      console.warn(`[GitFlow Warning]: ${formatFsError("read", dir, err)}`);
      return [];
    }
    canonicalDir = path.resolve(dir);
  }

  if (visitedDirs.has(canonicalDir)) return [];
  visitedDirs.add(canonicalDir);

  const dirResult = safeReadDir(dir);
  if (!dirResult.ok) {
    if (dirResult.code !== "ENOENT") {
      console.warn(`[GitFlow Warning]: ${dirResult.error}`);
    }
    return [];
  }

  const files: string[] = [];

  for (const entry of dirResult.entries) {
    if (excluded.has(entry.name)) continue;

    const fullPath = path.join(dir, entry.name);

    if (entry.isDirectory()) {
      if (recursive) {
        files.push(...walkFilesInternal(fullPath, options, visitedDirs));
      }
      continue;
    }

    if (entry.isSymbolicLink()) {
      try {
        const stat = fs.statSync(fullPath);
        if (stat.isDirectory()) {
          if (recursive) {
            files.push(...walkFilesInternal(fullPath, options, visitedDirs));
          }
          continue;
        }
        if (stat.isFile() && extensions.includes(path.extname(entry.name))) {
          files.push(fullPath);
        }
      } catch (err: unknown) {
        const code = getErrorCode(err);
        if (code === "EACCES" || code === "EPERM") {
          console.warn(
            `[GitFlow Warning]: ${formatFsError("read", fullPath, err)}`,
          );
        }
      }
      continue;
    }

    if (extensions.includes(path.extname(entry.name))) {
      files.push(fullPath);
    }
  }

  return files;
}

/** Lista arquivos de `dir` com as extensões informadas. Retorna [] se `dir` não existir ou estiver inacessível. */
export function walkFiles(dir: string, options: WalkOptions): string[] {
  return walkFilesInternal(dir, options, new Set<string>());
}

/** Caminho relativo à raiz em formato POSIX (`./pasta/arquivo.ts`), portável entre Windows e Unix. */
export function normalizePath(filePath: string, root: string = ROOT): string {
  const rel = toPosixPath(
    path.relative(path.resolve(root), path.resolve(filePath)),
  );
  if (!rel || rel === ".") return ".";
  if (rel.startsWith("../") || rel === "..") return rel;
  return `./${rel.replace(/^\.\//, "")}`;
}

/** Caminho relativo à raiz em formato POSIX sem prefixo `./` (ex.: `src/index.ts`). */
export function normalizeRelativePosix(
  filePath: string,
  root: string = ROOT,
): string {
  return toPosixPath(
    path.relative(path.resolve(root), path.resolve(filePath)),
  );
}

/**
 * Resolve `relPath` dentro de `baseDir`, impedindo path traversal para fora da pasta base.
 */
export function resolveWithinDir(baseDir: string, relPath: string): string {
  const resolvedBase = path.resolve(baseDir);
  const resolvedTarget = path.resolve(resolvedBase, relPath);
  const relative = path.relative(resolvedBase, resolvedTarget);
  if (
    relative === ".." ||
    relative.startsWith(`..${path.sep}`) ||
    path.isAbsolute(relative)
  ) {
    throw new Error(
      `Caminho fora do diretório permitido ('${toPosixPath(resolvedBase)}'): '${relPath}'.`,
    );
  }
  return resolvedTarget;
}

/** Resolve caminhos relativos à raiz e mantém apenas os que existem. */
export function existingFiles(relativePaths: string[], root: string = ROOT) {
  return relativePaths
    .map((file) => path.join(root, file))
    .filter((file) => fs.existsSync(file));
}

/** Grava um arquivo de texto criando as pastas necessárias e lançando erro amigável em falhas de I/O. */
export function writeTextFile(target: string, content: string): void {
  const result = safeWriteFile(target, content);
  if (!result.ok) {
    throw new Error(result.error);
  }
}

/** Data/hora atual no formato usado nos cabeçalhos "Gerado em:". */
export function nowPtBr(): string {
  return new Date().toLocaleString("pt-BR");
}
