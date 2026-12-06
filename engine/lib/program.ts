import path from "path";
import ts from "typescript";

/**
 * Localiza o tsconfig.json a partir de `root` e cria o ts.Program do projeto.
 * Fonte única para a carga de configuração usada por todo o pipeline.
 */
export function createProjectProgram(root: string): ts.Program {
  const tsconfig = ts.findConfigFile(root, ts.sys.fileExists, "tsconfig.json");

  if (!tsconfig) {
    throw new Error("tsconfig.json não encontrado.");
  }

  const config = ts.readConfigFile(tsconfig, ts.sys.readFile);

  if (config.error) {
    throw new Error(
      ts.flattenDiagnosticMessageText(config.error.messageText, "\n"),
    );
  }

  const parsedConfig = ts.parseJsonConfigFileContent(
    config.config,
    ts.sys,
    path.dirname(tsconfig),
  );

  return ts.createProgram({
    rootNames: parsedConfig.fileNames,
    options: parsedConfig.options,
  });
}
