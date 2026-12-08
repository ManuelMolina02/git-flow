import crypto from "crypto";
import fs from "fs";
import path from "path";
import { ROOT, SYMBOL_INDEX_PATH, TS_EXTENSIONS } from "../lib/constants";
import { normalizePath, walkFiles, writeTextFile } from "../lib/fs-utils";
import type { SymbolCacheEntry, SymbolIndexCache } from "../lib/types";
import { indexFile, SymbolRegistry } from "./02_symbol-indexer";

export const SYMBOL_CACHE_FILENAME = ".gitflow-cache.json";

export interface GenerateSymbolIndexOptions {
  root?: string | undefined;
  scanDirs?: string[] | undefined;
  outputFile?: string | undefined;
  cacheFile?: string | undefined;
}

export interface GenerateSymbolIndexResult {
  count: number;
  outputPath: string;
  cachePath: string;
  cacheHits: number;
  cacheMisses: number;
  removedFromCache: number;
}

/** Calcula o hash SHA-1 em hexadecimal do conteúdo de um arquivo. */
export function computeFileHash(content: string): string {
  return crypto.createHash("sha1").update(content, "utf8").digest("hex");
}

function isValidCacheEntry(value: unknown): value is SymbolCacheEntry {
  if (!value || typeof value !== "object") return false;
  const candidate = value as Record<string, unknown>;
  return (
    typeof candidate.hash === "string" && Array.isArray(candidate.symbols)
  );
}

function loadSymbolCache(cachePath: string): SymbolIndexCache {
  if (!fs.existsSync(cachePath)) return {};

  try {
    const raw: unknown = JSON.parse(fs.readFileSync(cachePath, "utf8"));
    if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
      return {};
    }

    const cache: SymbolIndexCache = {};
    for (const [key, entry] of Object.entries(raw)) {
      if (isValidCacheEntry(entry)) {
        cache[key] = entry;
      }
    }
    return cache;
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    console.warn(
      `[SymbolIndex] Cache inválido em '${cachePath}' (${message}); reconstruindo do zero.`,
    );
    return {};
  }
}

function saveSymbolCache(cachePath: string, cache: SymbolIndexCache): void {
  writeTextFile(cachePath, JSON.stringify(cache, null, 2));
}

export function generateSymbolIndex(
  options: GenerateSymbolIndexOptions = {},
): GenerateSymbolIndexResult {
  const root = options.root ?? ROOT;
  const scanDirs = options.scanDirs ?? [
    "app",
    "src",
    "components",
    "hooks",
    "lib",
  ];
  const cachePath =
    options.cacheFile ?? path.join(root, SYMBOL_CACHE_FILENAME);

  console.log("Iniciando busca de arquivos para symbol index...");
  const discoveredPaths = scanDirs.flatMap((dir) =>
    walkFiles(path.join(root, dir), {
      extensions: TS_EXTENSIONS,
    }),
  );
  const filePaths = Array.from(new Set(discoveredPaths));

  console.log(`Analisando ${filePaths.length} arquivos...`);

  const previousCache = loadSymbolCache(cachePath);
  const nextCache: SymbolIndexCache = {};
  const registry = new SymbolRegistry();

  let cacheHits = 0;
  let cacheMisses = 0;

  for (const filePath of filePaths) {
    const normalizedFile = normalizePath(filePath, root);
    const content = fs.readFileSync(filePath, "utf8");
    const currentHash = computeFileHash(content);
    const cachedEntry = previousCache[normalizedFile];

    if (cachedEntry && cachedEntry.hash === currentHash) {
      registry.addAll(cachedEntry.symbols);
      nextCache[normalizedFile] = cachedEntry;
      cacheHits++;
    } else {
      const fileSymbols = indexFile(filePath, root, content);
      registry.addAll(fileSymbols);
      nextCache[normalizedFile] = {
        hash: currentHash,
        symbols: fileSymbols,
      };
      cacheMisses++;
    }
  }

  let removedFromCache = 0;
  for (const cachedKey of Object.keys(previousCache)) {
    if (!(cachedKey in nextCache)) {
      removedFromCache++;
    }
  }

  saveSymbolCache(cachePath, nextCache);

  const symbols = registry.values();
  const outputPath =
    options.outputFile ??
    (options.root
      ? path.join(root, "docs", "mapping", "symbol-index.json")
      : SYMBOL_INDEX_PATH);
  writeTextFile(outputPath, JSON.stringify(symbols, null, 2));

  console.log(
    `[SymbolIndex] Cache: ${cacheHits} hits, ${cacheMisses} misses, ${removedFromCache} removido(s) ('${cachePath}').`,
  );
  console.log(
    `Índice gerado com sucesso em '${outputPath}'! Símbolos encontrados: ${symbols.length}`,
  );

  return {
    count: symbols.length,
    outputPath,
    cachePath,
    cacheHits,
    cacheMisses,
    removedFromCache,
  };
}
