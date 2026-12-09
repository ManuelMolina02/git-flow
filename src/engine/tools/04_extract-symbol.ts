import ts from "typescript";
import type { ExtractedSymbol, SymbolKind } from "../lib/types";

export function extractSymbol(
  sourceCode: string,
  symbolName: string,
): ExtractedSymbol | null {
  const source = ts.createSourceFile(
    "recovered.ts",
    sourceCode,
    ts.ScriptTarget.Latest,
    true,
    ts.ScriptKind.TS,
  );

  const printer = ts.createPrinter({
    newLine: ts.NewLineKind.LineFeed,
  });

  let result: ExtractedSymbol | null = null;

  function save(node: ts.Node, kind: SymbolKind) {
    result = {
      name: symbolName,

      kind,

      code: printer.printNode(ts.EmitHint.Unspecified, node, source),
    };
  }

  function visit(node: ts.Node) {
    if (result) return;

    // export function foo()

    if (ts.isFunctionDeclaration(node)) {
      if (node.name?.text === symbolName) {
        save(node, "function");

        return;
      }
    }

    // export class Foo

    if (ts.isClassDeclaration(node)) {
      if (node.name?.text === symbolName) {
        save(node, "class");

        return;
      }
    }

    // export interface Foo

    if (ts.isInterfaceDeclaration(node)) {
      if (node.name.text === symbolName) {
        save(node, "interface");

        return;
      }
    }

    // export type Foo

    if (ts.isTypeAliasDeclaration(node)) {
      if (node.name.text === symbolName) {
        save(node, "type");

        return;
      }
    }

    // export enum Foo

    if (ts.isEnumDeclaration(node)) {
      if (node.name.text === symbolName) {
        save(node, "enum");

        return;
      }
    }

    // export const foo = ...
    // export let foo = ...
    // export var foo = ...

    if (ts.isVariableStatement(node)) {
      for (const declaration of node.declarationList.declarations) {
        if (!ts.isIdentifier(declaration.name)) continue;

        if (declaration.name.text !== symbolName) continue;

        save(node, "variable");

        return;
      }
    }

    ts.forEachChild(node, visit);
  }

  visit(source);

  return result;
}
