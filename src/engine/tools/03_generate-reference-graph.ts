import fs from "fs";
import path from "path";
import ts from "typescript";
import {
  REFERENCE_GRAPH_PATH,
  ROOT,
  SYMBOL_INDEX_PATH,
} from "../lib/constants";
import {
  normalizePath,
  normalizeRelativePosix,
  writeTextFile,
} from "../lib/fs-utils";
import { loadCompilerOptions, tryCreateProjectProgram } from "../lib/program";
import type {
  IndexedSymbol,
  ReferenceGraph,
  ReferenceNode,
  ReferenceEdge,
  ReferenceEdgeType,
} from "../lib/types";
import { resolveLocalModuleTarget } from "./10_ast-mutations";

export interface GenerateReferenceGraphOptions {
  root?: string | undefined;
  indexFile?: string | undefined;
  outputFile?: string | undefined;
  program?: ts.Program | undefined;
}

function toCanonicalPathKey(filePath: string): string {
  const normalized = path.resolve(filePath).replace(/\\/g, "/");
  return process.platform === "win32" ? normalized.toLowerCase() : normalized;
}

function resolveAliasedSymbolSafe(
  checker: ts.TypeChecker,
  symbol: ts.Symbol,
): ts.Symbol {
  let current = symbol;
  const visited = new Set<ts.Symbol>();
  while (current.flags & ts.SymbolFlags.Alias) {
    if (visited.has(current)) break;
    visited.add(current);
    try {
      const next = checker.getAliasedSymbol(current);
      if (!next || next === current) break;
      current = next;
    } catch {
      break;
    }
  }
  return current;
}

function detectEdgeType(node: ts.Identifier): ReferenceEdgeType {
  const parent = node.parent;
  if (ts.isCallExpression(parent) && parent.expression === node) {
    return "calls";
  }
  if (
    ts.isPropertyAccessExpression(parent) &&
    parent.name === node &&
    ts.isCallExpression(parent.parent) &&
    parent.parent.expression === parent
  ) {
    return "calls";
  }
  if (
    (ts.isJsxOpeningElement(parent) && parent.tagName === node) ||
    (ts.isJsxSelfClosingElement(parent) && parent.tagName === node)
  ) {
    return "instantiates_jsx";
  }
  if (ts.isNewExpression(parent) && parent.expression === node) {
    return "instantiates";
  }
  if (
    ts.isPropertyAccessExpression(parent) &&
    parent.name === node &&
    ts.isNewExpression(parent.parent) &&
    parent.parent.expression === parent
  ) {
    return "instantiates";
  }
  return "uses";
}

export function generateReferenceGraph(
  options: GenerateReferenceGraphOptions = {},
): {
  totalNodes: number;
  totalEdges: number;
  outputPath: string;
} {
  const root = options.root ?? ROOT;
  const indexFile = options.indexFile ?? SYMBOL_INDEX_PATH;
  const outputFile = options.outputFile ?? REFERENCE_GRAPH_PATH;

  if (!fs.existsSync(indexFile)) {
    throw new Error(
      `symbol-index.json não encontrado em '${indexFile}'. Gere o índice primeiro.`,
    );
  }

  console.log("[ReferenceGraph] Carregando índices e criando Nodes...");
  const symbols: IndexedSymbol[] = JSON.parse(
    fs.readFileSync(indexFile, "utf8"),
  );

  const nodes = new Map<string, ReferenceNode>();
  const fileMap = new Map<string, IndexedSymbol[]>();
  const filePaths = new Set<string>();

  for (const sym of symbols) {
    const absolutePath = path.resolve(root, sym.file.replace(/^\.\//, ""));
    const canonicalKey = toCanonicalPathKey(absolutePath);

    filePaths.add(absolutePath.replace(/\\/g, "/"));

    nodes.set(sym.id, {
      id: sym.id,
      name: sym.name,
      kind: sym.kind,
      category: sym.category,
      file: sym.file,
      dependencies: [],
      dependents: [],
    });

    if (!fileMap.has(canonicalKey)) {
      fileMap.set(canonicalKey, []);
    }
    fileMap.get(canonicalKey)!.push(sym);
  }

  let program: ts.Program | null = null;
  const candidateProgram =
    options.program ?? tryCreateProjectProgram(root)?.program ?? null;
  if (candidateProgram) {
    const progKeys = new Set(
      candidateProgram
        .getSourceFiles()
        .filter((sf) => !sf.isDeclarationFile)
        .map((sf) => toCanonicalPathKey(sf.fileName)),
    );
    let allCovered = true;
    for (const key of fileMap.keys()) {
      if (!progKeys.has(key)) {
        allCovered = false;
        break;
      }
    }
    if (allCovered) {
      program = candidateProgram;
    }
  }

  if (!program) {
    console.log(
      `[ReferenceGraph] Iniciando TS Program para análise profunda de AST de ${filePaths.size} arquivos...`,
    );
    const projectOptions = loadCompilerOptions(root);
    const compilerOptions: ts.CompilerOptions = projectOptions
      ? {
          ...projectOptions,
          allowJs: projectOptions.allowJs ?? true,
          noEmit: true,
        }
      : {
          target: ts.ScriptTarget.Latest,
          module: ts.ModuleKind.ESNext,
          moduleResolution: ts.ModuleResolutionKind.NodeJs,
          jsx: ts.JsxEmit.Preserve,
          allowJs: true,
        };
    program = ts.createProgram(Array.from(filePaths), compilerOptions);
  }

  const checker = program.getTypeChecker();

  function getEnclosingSymbolId(
    node: ts.Node,
    sourceFilePath: string,
  ): string | null {
    let current: ts.Node | undefined = node;
    while (current) {
      if (
        ts.isFunctionDeclaration(current) ||
        ts.isClassDeclaration(current) ||
        ts.isInterfaceDeclaration(current) ||
        ts.isTypeAliasDeclaration(current) ||
        ts.isEnumDeclaration(current)
      ) {
        if (current.name) {
          const name = current.name.text;
          const relPath = normalizePath(sourceFilePath, root);
          const id = `${relPath}::${name}`;
          if (nodes.has(id)) return id;
        }
      } else if (
        ts.isVariableDeclaration(current) &&
        current.name &&
        ts.isIdentifier(current.name)
      ) {
        const name = current.name.text;
        const relPath = normalizePath(sourceFilePath, root);
        const id = `${relPath}::${name}`;
        if (nodes.has(id)) return id;
      }
      current = current.parent;
    }
    return null;
  }

  function resolveSymbolToNodeId(
    tsSymbol: ts.Symbol,
    fallbackName: string,
  ): { targetId: string; targetFileKey: string } | null {
    const resolvedSymbol = resolveAliasedSymbolSafe(checker, tsSymbol);
    if (!resolvedSymbol.declarations || resolvedSymbol.declarations.length === 0) {
      return null;
    }
    const targetDecl = resolvedSymbol.declarations[0];
    const targetFile = targetDecl?.getSourceFile();
    if (!targetFile || targetFile.isDeclarationFile) return null;

    const targetFileKey = toCanonicalPathKey(targetFile.fileName);
    if (!fileMap.has(targetFileKey)) return null;

    let targetName = resolvedSymbol.name;
    if (targetName === "default" || targetName === "export=") {
      if (
        targetDecl &&
        "name" in targetDecl &&
        targetDecl.name &&
        ts.isIdentifier(targetDecl.name as ts.Node)
      ) {
        targetName = (targetDecl.name as ts.Identifier).text;
      } else {
        const defaultSym = fileMap
          .get(targetFileKey)
          ?.find((s) => s.defaultExport);
        targetName = defaultSym ? defaultSym.name : fallbackName;
      }
    }

    const targetRelPath = normalizePath(targetFile.fileName, root);
    const targetId = `${targetRelPath}::${targetName}`;
    if (!nodes.has(targetId)) return null;
    return { targetId, targetFileKey };
  }

  function resolveModuleSpecifierFileKey(
    sourceFile: ts.SourceFile,
    specifierNode: ts.Expression,
  ): string | null {
    if (!ts.isStringLiteral(specifierNode)) return null;

    const modSym = checker.getSymbolAtLocation(specifierNode);
    const declFile = modSym?.valueDeclaration?.getSourceFile() ??
      modSym?.declarations?.[0]?.getSourceFile();
    if (declFile && !declFile.isDeclarationFile) {
      const key = toCanonicalPathKey(declFile.fileName);
      if (fileMap.has(key)) return key;
    }

    const importerRel = normalizeRelativePosix(sourceFile.fileName, root);
    const local = resolveLocalModuleTarget(root, importerRel, specifierNode.text);
    if (local && local.exists) {
      const key = toCanonicalPathKey(local.absPath);
      if (fileMap.has(key)) return key;
    }

    return null;
  }

  console.log(
    "[ReferenceGraph] Percorrendo AST para resolver chamadas, instâncias e usos...",
  );
  const edges: ReferenceEdge[] = [];

  for (const sourceFile of program.getSourceFiles()) {
    if (sourceFile.isDeclarationFile) continue;

    const filePath = sourceFile.fileName;
    const currentFileKey = toCanonicalPathKey(filePath);
    if (!fileMap.has(currentFileKey) && filePath.includes("node_modules")) {
      continue;
    }

    const currentRelPath = normalizePath(filePath, root);
    if (currentRelPath.startsWith("../") || currentRelPath === "..") {
      continue;
    }

    function visit(node: ts.Node) {
      // Re-exports: `export { a, b as c } from "./mod"` and `export * from "./mod"`
      if (ts.isExportDeclaration(node) && node.moduleSpecifier) {
        const line =
          sourceFile.getLineAndCharacterOfPosition(node.getStart(sourceFile))
            .line + 1;
        const reexportSourceId = `${currentRelPath}::<re-export>`;
        const targetFileKey = resolveModuleSpecifierFileKey(
          sourceFile,
          node.moduleSpecifier,
        );

        if (node.exportClause && ts.isNamedExports(node.exportClause)) {
          for (const el of node.exportClause.elements) {
            const exportedName = el.propertyName?.text ?? el.name.text;
            let resolved: { targetId: string; targetFileKey: string } | null =
              null;

            const specSym = checker.getSymbolAtLocation(
              el.propertyName ?? el.name,
            );
            if (specSym) {
              resolved = resolveSymbolToNodeId(specSym, exportedName);
            }

            if (!resolved && targetFileKey && targetFileKey !== currentFileKey) {
              const targetSyms = fileMap.get(targetFileKey) ?? [];
              const matched =
                exportedName === "default"
                  ? targetSyms.find((s) => s.defaultExport)
                  : targetSyms.find(
                      (s) => s.exported && s.name === exportedName,
                    );
              if (matched && nodes.has(matched.id)) {
                resolved = { targetId: matched.id, targetFileKey };
              }
            }

            if (resolved && resolved.targetFileKey !== currentFileKey) {
              edges.push({
                source: reexportSourceId,
                target: resolved.targetId,
                type: "reexports",
                line,
              });
            }
          }
        } else {
          // `export * from "./mod"` or `export * as NS from "./mod"`
          const isNamespaceReexport = Boolean(
            node.exportClause && ts.isNamespaceExport(node.exportClause),
          );
          const modSym = checker.getSymbolAtLocation(node.moduleSpecifier);
          const emittedTargets = new Set<string>();

          if (modSym) {
            try {
              const modExports = checker.getExportsOfModule(modSym);
              for (const expSym of modExports) {
                if (!isNamespaceReexport && expSym.name === "default") continue;
                const resolved = resolveSymbolToNodeId(expSym, expSym.name);
                if (resolved && resolved.targetFileKey !== currentFileKey) {
                  emittedTargets.add(resolved.targetId);
                }
              }
            } catch {
              // fallback abaixo
            }
          }

          if (
            emittedTargets.size === 0 &&
            targetFileKey &&
            targetFileKey !== currentFileKey
          ) {
            for (const sym of fileMap.get(targetFileKey) ?? []) {
              if (!sym.exported) continue;
              if (!isNamespaceReexport && sym.defaultExport) continue;
              if (nodes.has(sym.id)) {
                emittedTargets.add(sym.id);
              }
            }
          }

          for (const targetId of emittedTargets) {
            edges.push({
              source: reexportSourceId,
              target: targetId,
              type: "reexports",
              line,
            });
          }
        }
        return;
      }

      if (ts.isIdentifier(node)) {
        const parent = node.parent;
        const isDeclName =
          parent &&
          ((ts.isVariableDeclaration(parent) && parent.name === node) ||
            (ts.isFunctionDeclaration(parent) && parent.name === node) ||
            (ts.isClassDeclaration(parent) && parent.name === node) ||
            (ts.isInterfaceDeclaration(parent) && parent.name === node) ||
            (ts.isTypeAliasDeclaration(parent) && parent.name === node) ||
            (ts.isEnumDeclaration(parent) && parent.name === node));

        const isImportOrExportClause =
          parent &&
          (ts.isImportSpecifier(parent) ||
            ts.isImportClause(parent) ||
            ts.isNamespaceImport(parent) ||
            ts.isImportEqualsDeclaration(parent) ||
            ts.isNamedImports(parent) ||
            ts.isExportSpecifier(parent));

        if (!isDeclName && !isImportOrExportClause) {
          const tsSymbol = checker.getSymbolAtLocation(node);
          if (tsSymbol) {
            const resolved = resolveSymbolToNodeId(tsSymbol, node.text);
            if (resolved) {
              const sourceNodeId = getEnclosingSymbolId(node, filePath);
              const line =
                sourceFile.getLineAndCharacterOfPosition(
                  node.getStart(sourceFile),
                ).line + 1;
              const type = detectEdgeType(node);

              if (sourceNodeId) {
                if (resolved.targetId !== sourceNodeId) {
                  edges.push({
                    source: sourceNodeId,
                    target: resolved.targetId,
                    type,
                    line,
                  });
                }
              } else if (resolved.targetFileKey !== currentFileKey) {
                // Referência em statement top-level de outro arquivo
                edges.push({
                  source: `${currentRelPath}::<top-level>`,
                  target: resolved.targetId,
                  type,
                  line,
                });
              }
            }
          }
        }
      }
      ts.forEachChild(node, visit);
    }

    ts.forEachChild(sourceFile, visit);
  }

  console.log(
    "[ReferenceGraph] Consolidando grafo, removendo redundâncias e escrevendo o JSON...",
  );
  const uniqueEdges = new Map<string, ReferenceEdge>();

  for (const edge of edges) {
    const key = `${edge.source}->${edge.target}:${edge.type}`;
    if (!uniqueEdges.has(key)) {
      uniqueEdges.set(key, edge);

      const sNode = nodes.get(edge.source);
      const tNode = nodes.get(edge.target);

      if (sNode && tNode) {
        sNode.dependencies.push({
          id: tNode.id,
          name: tNode.name,
          type: edge.type,
          line: edge.line,
        });

        tNode.dependents.push({
          id: sNode.id,
          name: sNode.name,
          type: edge.type,
          line: edge.line,
        });
      } else if (tNode) {
        const virtualName = edge.source.endsWith("::<re-export>")
          ? "<re-export>"
          : "<top-level>";
        tNode.dependents.push({
          id: edge.source,
          name: virtualName,
          type: edge.type,
          line: edge.line,
        });
      }
    }
  }

  const edgeTypes: Partial<Record<ReferenceEdgeType, number>> = {};
  for (const edge of uniqueEdges.values()) {
    edgeTypes[edge.type] = (edgeTypes[edge.type] || 0) + 1;
  }

  const graph: ReferenceGraph = {
    metadata: {
      generatedAt: new Date().toISOString(),
      description:
        "Grafo de referências diretas construído via AST TS e Type Checker.",
    },
    stats: {
      totalNodes: nodes.size,
      totalEdges: uniqueEdges.size,
      edgeTypes,
    },
    nodes: Array.from(nodes.values()),
  };

  writeTextFile(outputFile, JSON.stringify(graph, null, 2));

  console.log(
    `Grafo gerado com sucesso em '${outputFile}'! Nodes: ${graph.stats.totalNodes}, Edges: ${graph.stats.totalEdges}`,
  );
  return {
    totalNodes: graph.stats.totalNodes,
    totalEdges: graph.stats.totalEdges,
    outputPath: outputFile,
  };
}
