import ts from "typescript";
import fs from "fs";
import type {
  IndexedSymbol,
  IndexedSymbolKind,
  SymbolCategory,
} from "../lib/types";
import { normalizePath } from "../lib/fs-utils";
import { parseImports, formatImportNames } from "../lib/imports";

export class SymbolRegistry {
  private symbols = new Map<string, IndexedSymbol>();

  add(symbol: IndexedSymbol): void {
    this.symbols.set(symbol.id, symbol);
  }

  addAll(symbols: readonly IndexedSymbol[]): void {
    for (const symbol of symbols) {
      this.add(symbol);
    }
  }

  has(id: string): boolean {
    return this.symbols.has(id);
  }

  get(id: string): IndexedSymbol | undefined {
    return this.symbols.get(id);
  }

  values(): IndexedSymbol[] {
    return Array.from(this.symbols.values());
  }

  findByName(name: string): IndexedSymbol[] {
    return this.values().filter((s) => s.name === name);
  }

  findByCategory(category: SymbolCategory): IndexedSymbol[] {
    return this.values().filter((s) => s.category === category);
  }
}

function hasModifier(node: ts.Node, kind: ts.SyntaxKind): boolean {
  if (!ts.canHaveModifiers(node)) return false;
  const modifiers = ts.getModifiers(node);
  return Boolean(modifiers?.some((m) => m.kind === kind));
}

function detectCategory(kind: IndexedSymbolKind): SymbolCategory {
  switch (kind) {
    case "interface":
    case "type":
    case "enum":
      return "types";
    case "function":
      return "functions";
    case "class":
      return "classes";
    case "constant":
      return "constants";
    default:
      return "others";
  }
}

function createSymbolObj(
  name: string,
  kind: IndexedSymbolKind,
  baseInfo: {
    file: string;
    exported: boolean;
    defaultExport: boolean;
    async: boolean;
    line: number;
  },
): IndexedSymbol {
  const category = detectCategory(kind);
  return {
    id: `${baseInfo.file}::${name}`,
    name,
    kind,
    category,
    ...baseInfo,
    imports: [],
  };
}

function extractSymbols(
  node: ts.Node,
  sourceFile: ts.SourceFile,
  normalizedFile: string,
): IndexedSymbol[] {
  const isExported = hasModifier(node, ts.SyntaxKind.ExportKeyword);
  const isDefault = hasModifier(node, ts.SyntaxKind.DefaultKeyword);
  const isAsync = hasModifier(node, ts.SyntaxKind.AsyncKeyword);

  const baseInfo = {
    file: normalizedFile,
    exported: isExported,
    defaultExport: isDefault,
    async: isAsync,
    line:
      sourceFile.getLineAndCharacterOfPosition(node.getStart(sourceFile)).line +
      1,
  };

  const results: IndexedSymbol[] = [];

  if (ts.isFunctionDeclaration(node) && node.name) {
    results.push(createSymbolObj(node.name.text, "function", baseInfo));
  } else if (ts.isClassDeclaration(node) && node.name) {
    results.push(createSymbolObj(node.name.text, "class", baseInfo));
  } else if (ts.isInterfaceDeclaration(node) && node.name) {
    results.push(createSymbolObj(node.name.text, "interface", baseInfo));
  } else if (ts.isTypeAliasDeclaration(node) && node.name) {
    results.push(createSymbolObj(node.name.text, "type", baseInfo));
  } else if (ts.isEnumDeclaration(node) && node.name) {
    results.push(createSymbolObj(node.name.text, "enum", baseInfo));
  } else if (ts.isVariableStatement(node)) {
    for (const decl of node.declarationList.declarations) {
      if (ts.isIdentifier(decl.name)) {
        results.push(createSymbolObj(decl.name.text, "constant", baseInfo));
      }
    }
  }

  return results;
}

/**
 * Processa um único arquivo TS/TSX via AST e retorna seus símbolos extraídos.
 * Aceita `content` opcional para evitar releitura de disco quando o conteúdo
 * já foi lido (ex.: para cálculo do hash SHA-1).
 */
export function indexFile(
  filePath: string,
  rootDir: string = process.cwd(),
  content?: string | undefined,
): IndexedSymbol[] {
  const sourceContent = content ?? fs.readFileSync(filePath, "utf8");
  const sourceFile = ts.createSourceFile(
    filePath,
    sourceContent,
    ts.ScriptTarget.Latest,
    true,
  );

  const normalizedFile = normalizePath(filePath, rootDir);

  // Usa parseImports compartilhado para extrair identificadores de import
  const parsed = parseImports(sourceFile);
  const fileImports = parsed.flatMap((imp) => formatImportNames(imp));

  const fileRegistry = new SymbolRegistry();

  // Extrair símbolos do nível superior (top-level)
  ts.forEachChild(sourceFile, (node) => {
    const symbols = extractSymbols(node, sourceFile, normalizedFile);
    for (const sym of symbols) {
      sym.imports = fileImports;
      fileRegistry.add(sym);
    }
  });

  return fileRegistry.values();
}

export function indexFiles(
  filePaths: string[],
  rootDir: string = process.cwd(),
): SymbolRegistry {
  const registry = new SymbolRegistry();

  for (const filePath of filePaths) {
    const symbols = indexFile(filePath, rootDir);
    registry.addAll(symbols);
  }

  return registry;
}
