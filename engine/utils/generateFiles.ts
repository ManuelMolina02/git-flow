import fs from "fs";
import path from "path";
import { REPORT_FOLDER } from "../lib/constants";
import { formatFsError, writeTextFile } from "../lib/fs-utils";
import type {
  BrokenImport,
  ModuleSummary,
  ModuleSummaryJson,
} from "../lib/types";

export function ensureReportsFolder(reportFolder: string = REPORT_FOLDER) {
  try {
    fs.mkdirSync(reportFolder, {
      recursive: true,
    });
  } catch (err: unknown) {
    throw new Error(formatFsError("write", reportFolder, err));
  }
}

export function toModuleSummaryJson(item: ModuleSummary): ModuleSummaryJson {
  return {
    module: item.module,
    occurrences: item.occurrences,
    files: [...item.files],
    folders: [...item.folders],
    namedExports: [...item.namedExports],
    defaultExports: [...item.defaultExports],
    namespaceImports: [...item.namespaceImports],
  };
}

export function writeJson(
  brokenImports: BrokenImport[],
  ranking: ModuleSummary[],
  reportFolder: string = REPORT_FOLDER,
) {
  writeTextFile(
    path.join(reportFolder, "broken-imports.json"),
    JSON.stringify(brokenImports, null, 2),
  );

  writeTextFile(
    path.join(reportFolder, "module-summary.json"),
    JSON.stringify(ranking.map(toModuleSummaryJson), null, 2),
  );
}

export function writeCsv(
  ranking: ModuleSummary[],
  reportFolder: string = REPORT_FOLDER,
) {
  const rows: string[] = [];

  rows.push(["module", "occurrences", "files", "exports"].join(","));

  for (const item of ranking) {
    const exportsList = [
      ...item.namedExports,

      ...item.defaultExports,

      ...item.namespaceImports,
    ].join("|");

    rows.push(
      [
        `"${item.module}"`,

        item.occurrences,

        `"${item.files.size}"`,

        `"${exportsList}"`,
      ].join(","),
    );
  }

  writeTextFile(path.join(reportFolder, "missing-modules.csv"), rows.join("\n"));
}

export function writeMarkdown(
  brokenImports: BrokenImport[],
  reportFolder: string = REPORT_FOLDER,
) {
  const lines: string[] = [];

  lines.push("# Broken Imports");

  lines.push("");

  let currentFolder = "";

  for (const issue of brokenImports) {
    if (issue.folder !== currentFolder) {
      currentFolder = issue.folder;

      lines.push(`## ${currentFolder}`);

      lines.push("");
    }

    lines.push(`### ${path.basename(issue.file)}`);

    lines.push("");

    lines.push(`**Módulo:** \`${issue.module}\``);

    lines.push("");

    lines.push(`**Linha:** ${issue.line}`);

    lines.push("");

    lines.push(`**Erro:** TS${issue.code}`);

    lines.push("");

    if (issue.named.length) {
      lines.push("**Exports necessários**");

      lines.push("");

      issue.named.forEach((name) => {
        lines.push(`- ${name}`);
      });

      lines.push("");
    }

    if (issue.defaultImport) {
      lines.push(`Default: ${issue.defaultImport}`);

      lines.push("");
    }

    if (issue.namespaceImport) {
      lines.push(`Namespace: ${issue.namespaceImport}`);

      lines.push("");
    }

    lines.push("---");

    lines.push("");
  }

  writeTextFile(path.join(reportFolder, "broken-imports.md"), lines.join("\n"));
}

export function writeRecoveryPlan(
  ranking: ModuleSummary[],
  reportFolder: string = REPORT_FOLDER,
) {
  const lines: string[] = [];

  lines.push("# Recovery Plan");

  lines.push("");

  ranking.forEach((item, index) => {
    lines.push(`# ${index + 1}`);

    lines.push("");

    lines.push(`## ${item.module}`);

    lines.push("");

    lines.push(`Ocorrências: **${item.occurrences}**`);

    lines.push("");

    lines.push("### Arquivos");

    lines.push("");

    [...item.files].sort().forEach((file) => {
      lines.push(`- ${file}`);
    });

    lines.push("");

    lines.push("### Exports necessários");

    lines.push("");

    [...item.namedExports].sort().forEach((name) => {
      lines.push(`- ${name}`);
    });

    if (item.defaultExports.size) {
      lines.push("");

      lines.push("### Default exports");

      lines.push("");

      [...item.defaultExports].forEach((name) => {
        lines.push(`- ${name}`);
      });
    }

    if (item.namespaceImports.size) {
      lines.push("");

      lines.push("### Namespace imports");

      lines.push("");

      [...item.namespaceImports].forEach((name) => {
        lines.push(`- ${name}`);
      });
    }

    lines.push("");

    lines.push("---");

    lines.push("");
  });

  writeTextFile(path.join(reportFolder, "recovery-plan.md"), lines.join("\n"));
}
