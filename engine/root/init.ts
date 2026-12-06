import fs from "fs";
import path from "path";
import { assertSupportedNodeVersion, reportGitFlowError } from "../lib/cli";
import { CONTEXT_CONFIG_FILE, ROOT } from "../lib/constants";
import { DEFAULT_CONTEXT_CONFIG } from "../lib/context-config";
import { toPosixPath, writeTextFile } from "../lib/fs-utils";

try {
  assertSupportedNodeVersion();

  const targetPath = path.join(ROOT, CONTEXT_CONFIG_FILE);

  if (fs.existsSync(targetPath)) {
    console.log(
      `[GitFlow]: Arquivo '${CONTEXT_CONFIG_FILE}' já existe em: ${toPosixPath(targetPath)}`,
    );
    process.exit(0);
  }

  writeTextFile(
    targetPath,
    `${JSON.stringify(DEFAULT_CONTEXT_CONFIG, null, 2)}\n`,
  );

  console.log(
    `[GitFlow]: Template '${CONTEXT_CONFIG_FILE}' criado com sucesso em: ${toPosixPath(targetPath)}`,
  );
} catch (err: unknown) {
  reportGitFlowError(err);
  process.exit(1);
}
