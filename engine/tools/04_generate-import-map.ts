import fs from "fs";
import path from "path";
import ts from "typescript";
import { IMPORT_MAP_PATH, ROOT, TS_EXTENSIONS } from "../lib/constants";
import { walkFiles, normalizePath, writeTextFile, nowPtBr } from "../lib/fs-utils";
import { parseImports, formatImportNames } from "../lib/imports";
import type { ImportMapEntry, ImportMapSection } from "../lib/types";

export interface GenerateImportMapOptions {
  root?: string;
  scanDirs?: string[];
  outputFile?: string;
}

function getSection(filePath: string): ImportMapSection {
  if (filePath.startsWith("./app/")) return "APP";
  if (filePath.startsWith("./src/")) return "SRC";
  if (filePath.startsWith("./components/")) return "COMPONENTS";
  if (filePath.startsWith("./hooks/")) return "HOOKS";
  if (filePath.startsWith("./lib/")) return "LIB";
  return "OUTROS";
}

function getGroup(filePath: string): string {
  const parts = filePath.replace("./", "").split("/");

  if (parts[0] === "app") {
    if (parts[1] === "(app)" && parts[2]) {
      return `./app/(app)/${parts[2]}`;
    }
    return `./${path.posix.dirname(parts.join("/"))}`;
  }

  if (parts[0] === "src") {
    return parts[1] && parts.length > 2 ? `./src/${parts[1]}` : "./src";
  }

  if (parts[0] === "components") {
    if (parts[1] === "features" && parts[2]) {
      return `./components/features/${parts[2]}`;
    }
    if (parts[1] === "global" && parts[2]) {
      return `./components/global/${parts[2]}`;
    }
    if (parts[1] === "ui") {
      return "./components/ui";
    }
    return `./components/${parts[1] ?? ""}`;
  }

  if (parts[0] === "hooks") {
    return parts[1] ? `./hooks/${parts[1]}` : "./hooks";
  }

  if (parts[0] === "lib") {
    if (parts[1] === "types") return "./lib/types";
    if (parts[1] === "utils" && parts[2]) return `./lib/utils/${parts[2]}`;
    if (parts[1] === "services" && parts[2]) return `./lib/services/${parts[2]}`;
    return `./lib/${parts[1] ?? ""}`;
  }

  return `./${parts[0]}`;
}

export function generateImportMap(options: GenerateImportMapOptions = {}): {
  filesAnalyzed: number;
  importsFound: number;
  outputPath: string;
} {
  const root = options.root ?? ROOT;
  const scanDirs = options.scanDirs ?? [
    "app",
    "src",
    "components",
    "hooks",
    "lib",
  ];
  const outputFile = options.outputFile ?? IMPORT_MAP_PATH;

  const allFiles = scanDirs
    .filter((dir) => fs.existsSync(path.join(root, dir)))
    .flatMap((dir) =>
      walkFiles(path.join(root, dir), {
        extensions: TS_EXTENSIONS,
      }),
    );

  const importEntries: ImportMapEntry[] = [];

  for (const filePath of allFiles) {
    const content = fs.readFileSync(filePath, "utf8");
    const sourceFile = ts.createSourceFile(
      filePath,
      content,
      ts.ScriptTarget.Latest,
      true,
    );
    const parsed = parseImports(sourceFile);
    const normalized = normalizePath(filePath, root);
    const section = getSection(normalized);
    const group = getGroup(normalized);

    for (const imp of parsed) {
      importEntries.push({
        file: normalized,
        line: imp.line,
        source: imp.source,
        names: formatImportNames(imp),
        section,
        group,
      });
    }
  }

  importEntries.sort((a, b) => {
    return (
      a.section.localeCompare(b.section) ||
      a.group.localeCompare(b.group) ||
      a.file.localeCompare(b.file) ||
      a.line - b.line ||
      a.source.localeCompare(b.source)
    );
  });

  const sections = new Map<ImportMapSection, Map<string, ImportMapEntry[]>>();

  for (const item of importEntries) {
    if (!sections.has(item.section)) {
      sections.set(item.section, new Map());
    }
    const groups = sections.get(item.section)!;
    if (!groups.has(item.group)) {
      groups.set(item.group, []);
    }
    groups.get(item.group)!.push(item);
  }

  const lines: string[] = [];
  lines.push("# Import Map");
  lines.push("");
  lines.push("Mapeamento de importações do projeto, agrupado por área principal.");
  lines.push("");
  lines.push(`Gerado em: ${nowPtBr()}`);
  lines.push("");

  for (const [section, groups] of sections) {
    lines.push(`# ${section}`);
    lines.push("");

    for (const [group, items] of groups) {
      lines.push(`## ${group}`);
      lines.push("");

      for (const item of items) {
        lines.push(
          `### ${item.file}:${item.line} -> ${item.source} -> [${item.names.join(", ")}]`,
        );
      }
      lines.push("");
    }
  }

  writeTextFile(outputFile, `${lines.join("\n")}\n`);

  console.log(`Import map gerado em: ${outputFile}`);
  console.log(`Arquivos analisados: ${allFiles.length}`);
  console.log(`Imports encontrados: ${importEntries.length}`);

  return {
    filesAnalyzed: allFiles.length,
    importsFound: importEntries.length,
    outputPath: outputFile,
  };
}
