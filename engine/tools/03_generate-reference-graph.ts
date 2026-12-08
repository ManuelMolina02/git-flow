import fs from "fs";
import path from "path";
import ts from "typescript";
import {
  REFERENCE_GRAPH_PATH,
  ROOT,
  SYMBOL_INDEX_PATH,
} from "../lib/constants";
import { normalizePath, writeTextFile } from "../lib/fs-utils";
import { loadCompilerOptions } from "../lib/program";
import type {
  IndexedSymbol,
  ReferenceGraph,
  ReferenceNode,
  ReferenceEdge,
  ReferenceEdgeType,
} from "../lib/types";

export interface GenerateReferenceGraphOptions {
  root?: string;
  indexFile?: string;
  outputFile?: string;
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
    const normalizedPath = absolutePath.replace(/\\/g, "/");

    filePaths.add(normalizedPath);

    nodes.set(sym.id, {
      id: sym.id,
      name: sym.name,
      kind: sym.kind,
      category: sym.category,
      file: sym.file,
      dependencies: [],
      dependents: [],
    });

    if (!fileMap.has(normalizedPath)) {
      fileMap.set(normalizedPath, []);
    }
    fileMap.get(normalizedPath)!.push(sym);
  }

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
  const program = ts.createProgram(Array.from(filePaths), compilerOptions);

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

  console.log(
    "[ReferenceGraph] Percorrendo AST para resolver chamadas, instâncias e usos...",
  );
  const edges: ReferenceEdge[] = [];

  for (const sourceFile of program.getSourceFiles()) {
    if (sourceFile.isDeclarationFile) continue;

    const filePath = sourceFile.fileName;
    if (!fileMap.has(filePath)) continue;

    function visit(node: ts.Node) {
      const sourceNodeId = getEnclosingSymbolId(node, filePath);

      if (sourceNodeId && ts.isIdentifier(node)) {
        if (
          !(
            node.parent &&
            ((ts.isVariableDeclaration(node.parent) &&
              node.parent.name === node) ||
              (ts.isFunctionDeclaration(node.parent) &&
                node.parent.name === node) ||
              (ts.isClassDeclaration(node.parent) &&
                node.parent.name === node) ||
              (ts.isInterfaceDeclaration(node.parent) &&
                node.parent.name === node) ||
              (ts.isTypeAliasDeclaration(node.parent) &&
                node.parent.name === node))
          )
        ) {
          const tsSymbol = checker.getSymbolAtLocation(node);
          if (tsSymbol) {
            const resolvedSymbol =
              tsSymbol.flags & ts.SymbolFlags.Alias
                ? checker.getAliasedSymbol(tsSymbol)
                : tsSymbol;

            if (
              resolvedSymbol &&
              resolvedSymbol.declarations &&
              resolvedSymbol.declarations.length > 0
            ) {
              const targetDecl = resolvedSymbol.declarations[0];
              const targetFile = targetDecl?.getSourceFile();

              if (targetFile && !targetFile.isDeclarationFile) {
                const targetFilePath = targetFile.fileName;

                if (fileMap.has(targetFilePath)) {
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
                      targetName = node.text;
                    }
                  }

                  const targetRelPath = normalizePath(targetFilePath, root);
                  const targetId = `${targetRelPath}::${targetName}`;

                  if (nodes.has(targetId) && targetId !== sourceNodeId) {
                    if (
                      !ts.isImportSpecifier(node.parent) &&
                      !ts.isImportClause(node.parent) &&
                      !ts.isImportEqualsDeclaration(node.parent) &&
                      !ts.isNamedImports(node.parent)
                    ) {
                      let type: ReferenceEdgeType = "uses";

                      if (
                        ts.isCallExpression(node.parent) &&
                        node.parent.expression === node
                      ) {
                        type = "calls";
                      } else if (
                        (ts.isJsxOpeningElement(node.parent) &&
                          node.parent.tagName === node) ||
                        (ts.isJsxSelfClosingElement(node.parent) &&
                          node.parent.tagName === node)
                      ) {
                        type = "instantiates_jsx";
                      } else if (
                        ts.isNewExpression(node.parent) &&
                        node.parent.expression === node
                      ) {
                        type = "instantiates";
                      }

                      edges.push({
                        source: sourceNodeId,
                        target: targetId,
                        type,
                        line:
                          sourceFile.getLineAndCharacterOfPosition(
                            node.getStart(),
                          ).line + 1,
                      });
                    }
                  }
                }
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
