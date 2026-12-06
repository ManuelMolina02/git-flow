import { execSync, type ExecSyncOptionsWithStringEncoding } from "child_process";
import { ROOT } from "../lib/constants";
import type { GitRecovery } from "../lib/types";

// Os comandos git rodam no repositório do projeto analisado, não no cwd do pipeline.
const GIT_OPTIONS: ExecSyncOptionsWithStringEncoding = {
  encoding: "utf8",
  cwd: ROOT,
  stdio: ["ignore", "pipe", "ignore"],
};

export function recoverFromGit(symbol: string): GitRecovery | null {
  try {
    // Último commit onde o símbolo apareceu

    const commit = execSync(
      `git log --all -G"${symbol}" --format="%H" -n 1`,
      GIT_OPTIONS,
    ).trim();

    if (!commit) return null;

    // Lista arquivos modificados nesse commit
    const files = execSync(`git ls-tree -r --name-only ${commit}`, GIT_OPTIONS)
      .trim()
      .split("\n");
    for (const file of files) {
      try {
        const content = execSync(`git show ${commit}:${file}`, {
          ...GIT_OPTIONS,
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
