import fs from "fs";
import ts from "typescript";
import type { NamedImportBinding, ParsedImport } from "./types";

/**
 * Obtém o SourceFile de um arquivo, reaproveitando o ts.Program
 * quando disponível e lendo do disco caso contrário.
 */
export function getSourceFile(
  filePath: string,
  program?: ts.Program,
): ts.SourceFile {
  const fromProgram = program?.getSourceFile(filePath);

  if (fromProgram) return fromProgram;

  return ts.createSourceFile(
    filePath,
    fs.readFileSync(filePath, "utf8"),
    ts.ScriptTarget.Latest,
    true,
  );
}

/**
 * Extrai os imports estáticos (`import ... from`) e dinâmicos (`import("x")`)
 * de um arquivo via AST. Fonte única para análise de imports do pipeline.
 */
export function parseImports(source: ts.SourceFile): ParsedImport[] {
  const imports: ParsedImport[] = [];

  const position = (node: ts.Node) => {
    const pos = source.getLineAndCharacterOfPosition(node.getStart(source));

    return { line: pos.line + 1, column: pos.character + 1 };
  };

  const visit = (node: ts.Node) => {
    if (
      ts.isImportDeclaration(node) &&
      ts.isStringLiteral(node.moduleSpecifier)
    ) {
      const clause = node.importClause;

      const typeOnly = Boolean(clause?.isTypeOnly);

      const named: NamedImportBinding[] = [];

      let namespaceImport: string | undefined;

      const bindings = clause?.namedBindings;

      if (bindings && ts.isNamespaceImport(bindings)) {
        namespaceImport = bindings.name.text;
      }

      if (bindings && ts.isNamedImports(bindings)) {
        for (const element of bindings.elements) {
          named.push({
            name: element.name.text,
            imported: element.propertyName?.text ?? element.name.text,
            typeOnly: typeOnly || element.isTypeOnly,
          });
        }
      }

      imports.push({
        kind: "static",
        source: node.moduleSpecifier.text,
        ...position(node),
        typeOnly,
        defaultImport: clause?.name?.text,
        namespaceImport,
        named,
      });
    }

    if (
      ts.isCallExpression(node) &&
      node.expression.kind === ts.SyntaxKind.ImportKeyword
    ) {
      const [argument] = node.arguments;

      if (argument && ts.isStringLiteralLike(argument)) {
        imports.push({
          kind: "dynamic",
          source: argument.text,
          ...position(node),
          typeOnly: false,
          named: [],
        });
      }
    }

    ts.forEachChild(node, visit);
  };

  visit(source);

  return imports.sort(
    (a, b) => a.line - b.line || a.source.localeCompare(b.source),
  );
}

/**
 * Lista legível dos nomes importados, ex.: `["React", "* as NS", "a as b"]`.
 * Com `typePrefix`, imports de tipo recebem o prefixo `type `.
 */
export function formatImportNames(
  imp: ParsedImport,
  options: { typePrefix: boolean } = { typePrefix: false },
): string[] {
  if (imp.kind === "dynamic") return ["dynamic import"];

  const prefix = (typeOnly: boolean) =>
    options.typePrefix && typeOnly ? "type " : "";

  const names: string[] = [];

  if (imp.defaultImport) {
    names.push(`${prefix(imp.typeOnly)}${imp.defaultImport}`);
  }

  if (imp.namespaceImport) {
    names.push(`${prefix(imp.typeOnly)}* as ${imp.namespaceImport}`);
  }

  for (const binding of imp.named) {
    const label =
      binding.imported === binding.name
        ? binding.name
        : `${binding.imported} as ${binding.name}`;

    names.push(`${prefix(binding.typeOnly)}${label}`);
  }

  return names.length ? names : ["side-effect"];
}
