import * as path from "node:path";
import { RECOVERY_FOLDER } from "../lib/constants";
import { resolveWithinDir, writeTextFile } from "../lib/fs-utils";
import type { ExtractedSymbol } from "../lib/types";

export const VALID_SYMBOL_NAME_RE = /^[A-Za-z_$][\w$]*$/;

/** Grava o símbolo recuperado em flow/reports/recovery/<nome>.ts e retorna o caminho. */
export function saveFiles(symbol: ExtractedSymbol, root?: string): string {
  if (!VALID_SYMBOL_NAME_RE.test(symbol.name)) {
    throw new Error(
      `Nome de símbolo inválido para recuperação: '${symbol.name}'.`,
    );
  }

  const recoveryFolder = root
    ? path.join(root, "flow", "reports", "recovery")
    : RECOVERY_FOLDER;

  const target = resolveWithinDir(recoveryFolder, `${symbol.name}.ts`);

  writeTextFile(target, symbol.code);

  return target;
}
