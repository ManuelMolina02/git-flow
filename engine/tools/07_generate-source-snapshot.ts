import fs from "fs";
import path from "path";
import { API_SOURCE_SNAPSHOT_PATH, ROOT } from "../lib/constants";
import { walkFiles, normalizePath, writeTextFile, nowPtBr } from "../lib/fs-utils";

export interface GenerateSourceSnapshotOptions {
  root?: string;
  sourceDir?: string;
  outputFile?: string;
  recursive?: boolean;
  extensions?: string[];
}

export function generateSourceSnapshot(
  options: GenerateSourceSnapshotOptions = {},
): {
  filesCopied: number;
  outputPath: string | null;
} {
  const root = options.root ?? ROOT;
  const sourceRelDir = options.sourceDir ?? "app/api";
  const sourceDir = path.join(root, sourceRelDir);
  const outputFile = options.outputFile ?? API_SOURCE_SNAPSHOT_PATH;
  const recursive = options.recursive ?? true;
  const extensions = options.extensions ?? [
    ".ts",
    ".tsx",
    ".js",
    ".jsx",
    ".mjs",
    ".cjs",
  ];

  if (!fs.existsSync(sourceDir)) {
    console.log(
      `Diretório '${sourceRelDir}' não encontrado. Source snapshot ignorado.`,
    );
    return { filesCopied: 0, outputPath: null };
  }

  const files = walkFiles(sourceDir, {
    extensions,
    recursive,
  }).sort();

  const md: string[] = [];
  md.push("# Source Snapshot");
  md.push("");
  md.push(`Gerado em: ${nowPtBr()}`);
  md.push("");
  md.push("## Índice");
  md.push("");

  for (const file of files) {
    md.push(`- ${path.basename(file)}`);
  }

  md.push("");

  for (const file of files) {
    const ext = path.extname(file).slice(1);

    md.push("---");
    md.push("");
    md.push(`# ${path.basename(file)}`);
    md.push("");
    md.push("## Caminho");
    md.push("");
    md.push("```text");
    md.push(normalizePath(file, root));
    md.push("```");
    md.push("");
    md.push("## Código");
    md.push("");
    md.push(`\`\`\`${ext}`);
    md.push(fs.readFileSync(file, "utf8"));
    md.push("```");
    md.push("");
  }

  writeTextFile(outputFile, md.join("\n"));

  console.log(`Snapshot criado: ${outputFile}`);
  console.log(`Arquivos copiados: ${files.length}`);

  return { filesCopied: files.length, outputPath: outputFile };
}
