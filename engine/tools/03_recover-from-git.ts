import {
  execFileSync,
  type ExecFileSyncOptionsWithStringEncoding,
} from "child_process";
import { ROOT } from "../lib/constants";
import type { GitRecovery } from "../lib/types";

function escapeRegex(value: string): string {
  return value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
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
    // Último commit onde o símbolo apareceu
    const commit = execFileSync(
      "git",
      ["log", "--all", `-G${escapeRegex(symbol)}`, "--format=%H", "-n", "1"],
      gitOptions,
    ).trim();

    if (!commit) return null;

    // Lista arquivos no commit delimitados por NUL (-z) para suportar espaços e caracteres especiais
    const files = execFileSync(
      "git",
      ["ls-tree", "-r", "-z", "--name-only", commit],
      gitOptions,
    )
      .split("\0")
      .filter(Boolean);

    for (const file of files) {
      try {
        const content = execFileSync("git", ["show", `${commit}:${file}`], {
          ...gitOptions,
          maxBuffer: 20 * 1024 * 1024,
        });

        if (content.includes(symbol)) {
          return {
            symbol,
            commit,
            file,
            content,
          };
        }
      } catch {
        // ignora arquivos removidos/binários
      }
    }

    return null;
  } catch {
    return null;
  }
}
