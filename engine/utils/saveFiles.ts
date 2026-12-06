import path from "path";
import { RECOVERY_FOLDER } from "../lib/constants";
import { writeTextFile } from "../lib/fs-utils";
import type { ExtractedSymbol } from "../lib/types";

/** Grava o símbolo recuperado em docs/reports/recovery/<nome>.ts e retorna o caminho. */
export function saveFiles(symbol: ExtractedSymbol): string {
  const target = path.join(RECOVERY_FOLDER, `${symbol.name}.ts`);

  writeTextFile(target, symbol.code);

  return target;
}
