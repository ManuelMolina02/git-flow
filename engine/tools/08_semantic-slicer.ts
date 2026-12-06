import fs from "fs";
import path from "path";
import ts from "typescript";
import { getArg, hasFlag } from "../lib/cli";
import { ROOT, SYMBOL_INDEX_PATH } from "../lib/constants";
import { normalizePath } from "../lib/fs-utils";
import type {
  BatchSlicingResult,
  IndexedSymbol,
  IndexedSymbolKind,
  SemanticSliceMap,
  SemanticSliceOptions,
  SlicingResult,
} from "../lib/types";

interface ParsedSymbolId {
  normalizedId: string;
  normalizedFile: string;
  name: string;
}

interface CachedSourceFile {
  content: string;
  sourceFile: ts.SourceFile;
}

interface AstCandidate {
  node: ts.Node;
  line: number;
  exactKind: boolean;
}

function resolveIndexPath(
  root: string,
  options: SemanticSliceOptions,
): string {
  if (options.indexFile) return options.indexFile;
  if (options.root) {
    return path.join(root, "docs", "mapping", "symbol-index.json");
  }
  return SYMBOL_INDEX_PATH;
}

function detectScriptKind(filePath: string): ts.ScriptKind {
  const ext = path.extname(filePath).toLowerCase();
  switch (ext) {
    case ".tsx":
      return ts.ScriptKind.TSX;
    case ".jsx":
      return ts.ScriptKind.JSX;
    case ".js":
    case ".mjs":
    case ".cjs":
      return ts.ScriptKind.JS;
    default:
      return ts.ScriptKind.TS;
  }
}

function parseSymbolId(symbolId: string, root: string): ParsedSymbolId | null {
  const sepIndex = symbolId.lastIndexOf("::");
  if (sepIndex <= 0 || sepIndex >= symbolId.length - 2) {
    return null;
  }

  const rawFile = symbolId.slice(0, sepIndex).trim();
  const name = symbolId.slice(sepIndex + 2).trim();
  if (!rawFile || !name) {
    return null;
  }

  const absolutePath = path.resolve(root, rawFile);
  const normalizedFile = normalizePath(absolutePath, root);

  return {
    normalizedId: `${normalizedFile}::${name}`,
    normalizedFile,
    name,
  };
}

function loadSymbolIndexMap(
  indexFile: string,
  root: string,
): Map<string, IndexedSymbol> {
  if (!fs.existsSync(indexFile)) {
    throw new Error(
      `symbol-index.json não encontrado em '${indexFile}'. Gere o índice antes de executar o semantic slicing.`,
    );
  }

  const rawContent = fs.readFileSync(indexFile, "utf8");
  const parsed: unknown = JSON.parse(rawContent);

  if (!Array.isArray(parsed)) {
    throw new Error(
      `Formato inválido em '${indexFile}': esperado um array de símbolos.`,
    );
  }

  const map = new Map<string, IndexedSymbol>();

  for (const item of parsed) {
    if (!item || typeof item !== "object") continue;
    const sym = item as IndexedSymbol;
    if (typeof sym.id !== "string" || typeof sym.file !== "string") continue;

    // Indexa tanto pelo ID bruto quanto pelo ID normalizado via normalizePath
    map.set(sym.id, sym);
    const normalizedFile = normalizePath(path.resolve(root, sym.file), root);
    const normalizedId = `${normalizedFile}::${sym.name}`;
    map.set(normalizedId, sym);
  }

  return map;
}

function getOrParseSourceFile(
  absoluteFilePath: string,
  cache: Map<string, CachedSourceFile>,
): CachedSourceFile {
  const existing = cache.get(absoluteFilePath);
  if (existing) return existing;

  const content = fs.readFileSync(absoluteFilePath, "utf8");
  const sourceFile = ts.createSourceFile(
    absoluteFilePath,
    content,
    ts.ScriptTarget.Latest,
    true,
    detectScriptKind(absoluteFilePath),
  );

  const entry: CachedSourceFile = { content, sourceFile };
  cache.set(absoluteFilePath, entry);
  return entry;
}

function matchesSymbolKind(
  node: ts.Node,
  expectedKind?: IndexedSymbolKind,
): boolean {
  if (!expectedKind) return true;
  switch (expectedKind) {
    case "function":
      return ts.isFunctionDeclaration(node) || ts.isMethodDeclaration(node);
    case "class":
      return ts.isClassDeclaration(node);
    case "interface":
      return ts.isInterfaceDeclaration(node);
    case "type":
      return ts.isTypeAliasDeclaration(node);
    case "enum":
      return ts.isEnumDeclaration(node);
    case "constant":
      return ts.isVariableStatement(node) || ts.isVariableDeclaration(node);
    default:
      return false;
  }
}

/**
 * Percorre a AST do arquivo-fonte para localizar o ts.Node exato do símbolo.
 * Trata nós null/undefined com segurança e usa `expectedLine` / `expectedKind`
 * para desambiguar declarações homônimas.
 */
function findSymbolNode(
  sourceFile: ts.SourceFile,
  symbolName: string,
  expectedLine?: number,
  expectedKind?: IndexedSymbolKind,
): ts.Node | null {
  const candidates: AstCandidate[] = [];

  function pushCandidate(node: ts.Node | null | undefined): void {
    if (!node) return;
    const start = node.getStart(sourceFile);
    const line = sourceFile.getLineAndCharacterOfPosition(start).line + 1;
    candidates.push({
      node,
      line,
      exactKind: matchesSymbolKind(node, expectedKind),
    });
  }

  function visit(node: ts.Node | null | undefined): void {
    if (!node) return;

    if (
      (ts.isFunctionDeclaration(node) ||
        ts.isClassDeclaration(node) ||
        ts.isInterfaceDeclaration(node) ||
        ts.isTypeAliasDeclaration(node) ||
        ts.isEnumDeclaration(node)) &&
      node.name &&
      node.name.text === symbolName
    ) {
      pushCandidate(node);
    } else if (
      ts.isMethodDeclaration(node) &&
      node.name &&
      ts.isIdentifier(node.name) &&
      node.name.text === symbolName
    ) {
      pushCandidate(node);
    } else if (ts.isVariableStatement(node)) {
      const declarations = node.declarationList?.declarations ?? [];
      for (const decl of declarations) {
        if (!decl || !decl.name) continue;
        if (ts.isIdentifier(decl.name) && decl.name.text === symbolName) {
          // Quando há apenas uma declaração (ex.: `export const foo = ...;`),
          // retornamos o VariableStatement inteiro para preservar modificadores e tipo.
          const targetNode: ts.Node =
            declarations.length === 1 ? node : decl;
          pushCandidate(targetNode);
        }
      }
    }

    ts.forEachChild(node, (child) => {
      if (child) {
        visit(child);
      }
    });
  }

  visit(sourceFile);

  if (candidates.length === 0) return null;
  if (candidates.length === 1) return candidates[0]!.node;

  // Desambiguação determinística priorizando linha exata + tipo exato
  candidates.sort((a, b) => {
    const aExactLine = expectedLine !== undefined && a.line === expectedLine;
    const bExactLine = expectedLine !== undefined && b.line === expectedLine;
    if (aExactLine !== bExactLine) return aExactLine ? -1 : 1;

    if (a.exactKind !== b.exactKind) return a.exactKind ? -1 : 1;

    if (expectedLine !== undefined) {
      const aDist = Math.abs(a.line - expectedLine);
      const bDist = Math.abs(b.line - expectedLine);
      if (aDist !== bDist) return aDist - bDist;
    }

    return a.line - b.line;
  });

  return candidates[0]!.node;
}

function sliceSymbolInternal(
  symbolId: string,
  symbolMap: Map<string, IndexedSymbol>,
  sourceCache: Map<string, CachedSourceFile>,
  root: string,
  options: SemanticSliceOptions,
): SlicingResult {
  const parsed = parseSymbolId(symbolId, root);
  if (!parsed) {
    return {
      symbolId,
      ok: false,
      error: `Formato inválido de symbolId: '${symbolId}'. Esperado 'path::name'.`,
    };
  }

  const symbol = symbolMap.get(parsed.normalizedId) ?? symbolMap.get(symbolId);
  if (!symbol) {
    return {
      symbolId,
      ok: false,
      file: parsed.normalizedFile,
      name: parsed.name,
      error: `Símbolo '${parsed.normalizedId}' não encontrado em symbol-index.json.`,
    };
  }

  const absoluteFilePath = path.resolve(root, symbol.file);
  const normalizedFile = normalizePath(absoluteFilePath, root);

  if (!fs.existsSync(absoluteFilePath)) {
    return {
      symbolId,
      ok: false,
      file: normalizedFile,
      name: symbol.name,
      kind: symbol.kind,
      startLine: symbol.line,
      error: `Arquivo-fonte '${normalizedFile}' não encontrado em '${absoluteFilePath}'.`,
    };
  }

  const { content, sourceFile } = getOrParseSourceFile(
    absoluteFilePath,
    sourceCache,
  );

  const node = findSymbolNode(
    sourceFile,
    symbol.name,
    symbol.line,
    symbol.kind,
  );

  if (!node) {
    if (options.fallbackToLine) {
      const lines = content.split(/\r?\n/);
      const lineIndex = symbol.line - 1;
      if (lineIndex >= 0 && lineIndex < lines.length) {
        return {
          symbolId,
          ok: true,
          file: normalizedFile,
          name: symbol.name,
          kind: symbol.kind,
          startLine: symbol.line,
          endLine: symbol.line,
          code: lines[lineIndex]!,
          usedFallback: true,
          error: `Símbolo '${symbol.name}' não encontrado na AST de '${normalizedFile}'; fallback aplicado para a linha ${symbol.line}.`,
        };
      }
    }

    return {
      symbolId,
      ok: false,
      file: normalizedFile,
      name: symbol.name,
      kind: symbol.kind,
      startLine: symbol.line,
      usedFallback: false,
      error: `Símbolo '${symbol.name}' (linha ${symbol.line}) não encontrado na AST de '${normalizedFile}'.`,
    };
  }

  const startPos = options.includeLeadingComments
    ? node.getFullStart()
    : node.getStart(sourceFile);
  const endPos = node.getEnd();

  const code = content.slice(startPos, endPos);
  const startLine =
    sourceFile.getLineAndCharacterOfPosition(startPos).line + 1;
  const endLine = sourceFile.getLineAndCharacterOfPosition(endPos).line + 1;

  return {
    symbolId,
    ok: true,
    file: normalizedFile,
    name: symbol.name,
    kind: symbol.kind,
    startLine,
    endLine,
    startPos,
    endPos,
    code,
    usedFallback: false,
  };
}

/**
 * Extrai o bloco exato de código (slice semântico) de um único símbolo
 * a partir de seu `symbolId` no formato `path::name`.
 */
export function sliceSymbol(
  symbolId: string,
  options: SemanticSliceOptions = {},
): SlicingResult {
  const root = options.root ?? ROOT;
  const indexFile = resolveIndexPath(root, options);

  try {
    const symbolMap = loadSymbolIndexMap(indexFile, root);
    const sourceCache = new Map<string, CachedSourceFile>();
    return sliceSymbolInternal(symbolId, symbolMap, sourceCache, root, options);
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    return {
      symbolId,
      ok: false,
      error: message,
    };
  }
}

/**
 * Extrai slices semânticos de múltiplos símbolos em lote, reutilizando o índice
 * carregado e o cache de AST por arquivo.
 * Retorna o mapa `{ [symbolId]: codeBlock }` junto dos detalhes por símbolo.
 */
export function sliceSymbols(
  symbolIds: readonly string[],
  options: SemanticSliceOptions = {},
): BatchSlicingResult {
  const root = options.root ?? ROOT;
  const indexFile = resolveIndexPath(root, options);

  const slices: SemanticSliceMap = {};
  const details: Record<string, SlicingResult> = {};
  let foundCount = 0;
  let errorCount = 0;

  let symbolMap: Map<string, IndexedSymbol>;
  try {
    symbolMap = loadSymbolIndexMap(indexFile, root);
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    for (const symbolId of symbolIds) {
      details[symbolId] = { symbolId, ok: false, error: message };
      errorCount++;
    }
    return { slices, details, foundCount, errorCount };
  }

  const sourceCache = new Map<string, CachedSourceFile>();

  for (const symbolId of symbolIds) {
    const result = sliceSymbolInternal(
      symbolId,
      symbolMap,
      sourceCache,
      root,
      options,
    );
    details[symbolId] = result;

    if (result.ok && result.code !== undefined) {
      slices[symbolId] = result.code;
      foundCount++;
    } else {
      errorCount++;
    }
  }

  return { slices, details, foundCount, errorCount };
}

/**
 * Interface simplificada que recebe múltiplos `symbolId`s e retorna diretamente
 * o objeto mapeado `{ [symbolId]: codeBlock }`.
 */
export function sliceSymbolsMap(
  symbolIds: readonly string[],
  options: SemanticSliceOptions = {},
): SemanticSliceMap {
  return sliceSymbols(symbolIds, options).slices;
}

// Execução direta via CLI:
// node engine/dist/tools/08_semantic-slicer.js --symbols "./path/file.ts::MyFunc,./path/file.ts::MyType" [--root <dir>] [--fallback]
if (require.main === module) {
  const symbolsArg = getArg("symbols");
  if (!symbolsArg) {
    console.error(
      "Uso: node 08_semantic-slicer.js --symbols \"<path::name>,<path::name>\" [--root <dir>] [--index <path>] [--fallback] [--comments]",
    );
    process.exit(1);
  }

  const symbolIds = symbolsArg
    .split(",")
    .map((s) => s.trim())
    .filter(Boolean);

  const result = sliceSymbols(symbolIds, {
    root: ROOT,
    indexFile: getArg("index"),
    fallbackToLine: hasFlag("fallback"),
    includeLeadingComments: hasFlag("comments"),
  });

  console.log(JSON.stringify(result, null, 2));
  process.exit(result.errorCount > 0 ? 1 : 0);
}
