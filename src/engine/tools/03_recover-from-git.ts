import {
  execFileSync,
  type ExecFileSyncOptionsWithStringEncoding,
} from "child_process";
import { ROOT } from "../lib/constants";
import type { GitRecovery } from "../lib/types";
import { extractSymbol } from "./04_extract-symbol";

function escapeRegex(value: string): string {
  return value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function isIgnoredRecoveryPath(filePath: string): boolean {
  const normalized = filePath.replace(/\\/g, "/");
  return (
    normalized.startsWith("node_modules/") ||
    normalized.startsWith("flow/") ||
    normalized.startsWith("docs/") ||
    normalized.startsWith("dist/") ||
    normalized.startsWith(".git/") ||
    !/\.(tsx?|jsx?|mjs|cjs)$/i.test(normalized)
  );
}

export function recoverFromGit(
  symbol: string,
  root: string = ROOT,
): GitRecovery | null {
  // Os comandos git rodam no repositório do projeto analisado, não no cwd do pipeline.
  const gitOptions: ExecFileSyncOptionsWithStringEncoding = {
    encoding: "utf8",
    cwd: root,
    stdio: ["ignore", "pipe", "ignore"],
  };

  try {
    const commits = execFileSync(
      "git",
      ["log", "--all", `-G${escapeRegex(symbol)}`, "--format=%H", "-n", "15"],
      gitOptions,
    )
      .split(/\r?\n/)
      .map((line) => line.trim())
      .filter(Boolean);

    if (commits.length === 0) return null;

    for (const commit of commits) {
      let touchedFiles: string[] = [];
      try {
        touchedFiles = execFileSync(
          "git",
          ["diff-tree", "--no-commit-id", "--name-only", "-r", "-z", commit],
          gitOptions,
        )
          .split("\0")
          .filter((f) => Boolean(f) && !isIgnoredRecoveryPath(f));
      } catch {
        touchedFiles = [];
      }

      const allFiles = execFileSync(
        "git",
        ["ls-tree", "-r", "-z", "--name-only", commit],
        gitOptions,
      )
        .split("\0")
        .filter((f) => Boolean(f) && !isIgnoredRecoveryPath(f));

      const touchedSet = new Set(touchedFiles);
      const orderedFiles = [
        ...touchedFiles,
        ...allFiles.filter((f) => !touchedSet.has(f)),
      ];

      for (const file of orderedFiles) {
        try {
          const content = execFileSync("git", ["show", `${commit}:${file}`], {
            ...gitOptions,
            maxBuffer: 20 * 1024 * 1024,
          });

          if (!content.includes(symbol)) continue;
          if (!extractSymbol(content, symbol)) continue;

          return {
            symbol,
            commit,
            file,
            content,
          };
        } catch {
          // ignora arquivos removidos/binários
        }
      }
    }

    return null;
  } catch {
    return null;
  }
}
