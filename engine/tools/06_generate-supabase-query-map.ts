import fs from "fs";
import path from "path";
import { getSupabaseQueryMapPath, ROOT } from "../lib/constants";
import { normalizePath, writeTextFile, nowPtBr } from "../lib/fs-utils";
import type {
  SourceFunction,
  SourceConstant,
  SupabaseFromCall,
  SupabaseFunctionAnalysis,
  SupabaseFunctionKind,
} from "../lib/types";

export interface GenerateSupabaseQueryMapOptions {
  root?: string;
  flow?: string;
  outputFile?: string;
  sourceFiles?: string[];
  flowKeywords?: string[];
  tableKeywords?: string[];
}

function readFile(filePath: string): string {
  return fs.readFileSync(filePath, "utf8");
}

function getLineNumber(content: string, index: number): number {
  return content.slice(0, index).split("\n").length;
}

function findMatchingBrace(content: string, openBraceIndex: number): number {
  let depth = 0;
  let inString: string | null = null;
  let escaped = false;

  for (let index = openBraceIndex; index < content.length; index += 1) {
    const char = content[index];

    if (inString) {
      if (escaped) {
        escaped = false;
        continue;
      }
      if (char === "\\") {
        escaped = true;
        continue;
      }
      if (char === inString) {
        inString = null;
      }
      continue;
    }

    if (char === '"' || char === "'" || char === "`") {
      inString = char;
      continue;
    }

    if (char === "{") {
      depth += 1;
      continue;
    }

    if (char === "}") {
      depth -= 1;
      if (depth === 0) {
        return index;
      }
    }
  }

  return -1;
}

function extractFunctionsFromFile(
  filePath: string,
  root: string,
): SourceFunction[] {
  const content = readFile(filePath);
  const functions: SourceFunction[] = [];

  const patterns: { kind: SupabaseFunctionKind; regex: RegExp }[] = [
    {
      kind: "function",
      regex:
        /(?:export\s+)?(?:async\s+)?function\s+([A-Za-z_$][\w$]*)\s*\([^)]*\)\s*(?::\s*[^{]+)?\s*\{/g,
    },
    {
      kind: "const-arrow",
      regex:
        /(?:export\s+)?const\s+([A-Za-z_$][\w$]*)\s*(?::\s*[^=]+)?=\s*(?:async\s*)?\([^)]*\)\s*(?::\s*[^=]+)?=>\s*\{/g,
    },
    {
      kind: "const-arrow-single",
      regex:
        /(?:export\s+)?const\s+([A-Za-z_$][\w$]*)\s*(?::\s*[^=]+)?=\s*(?:async\s*)?[^=()]+\s*=>\s*\{/g,
    },
  ];

  for (const pattern of patterns) {
    for (const match of content.matchAll(pattern.regex)) {
      const name = match[1];
      if (!name) continue;
      const openBraceIndex = content.indexOf("{", match.index);
      const closeBraceIndex = findMatchingBrace(content, openBraceIndex);

      if (closeBraceIndex === -1) continue;

      const fullText = content.slice(match.index, closeBraceIndex + 1);
      const body = content.slice(openBraceIndex + 1, closeBraceIndex);

      functions.push({
        name,
        kind: pattern.kind,
        file: normalizePath(filePath, root),
        rawFilePath: filePath,
        startLine: getLineNumber(content, match.index ?? 0),
        endLine: getLineNumber(content, closeBraceIndex),
        fullText,
        body,
      });
    }
  }

  functions.sort((a, b) => a.startLine - b.startLine);
  return functions;
}

function extractConstantsFromFile(
  filePath: string,
  root: string,
): SourceConstant[] {
  const content = readFile(filePath);
  const constants: SourceConstant[] = [];

  const regex =
    /(?:export\s+)?const\s+([A-Z][A-Z0-9_]+)\s*(?::\s*[^=]+)?=\s*([\s\S]*?);/g;

  for (const match of content.matchAll(regex)) {
    const name = match[1];
    const value = match[2];
    if (name && value) {
      constants.push({
        name,
        file: normalizePath(filePath, root),
        startLine: getLineNumber(content, match.index ?? 0),
        value: value.trim(),
      });
    }
  }

  return constants;
}

function isFlowRelated(fn: SourceFunction, flowKeywords: string[]): boolean {
  if (flowKeywords.length === 0) {
    return /\.from\s*\(/.test(fn.body);
  }
  const target = `${fn.name}\n${fn.body}`.toLowerCase();
  return flowKeywords.some((keyword) => target.includes(keyword.toLowerCase()));
}

function extractSupabaseFromCalls(body: string): SupabaseFromCall[] {
  const calls: SupabaseFromCall[] = [];
  const fromRegex =
    /\.from\s*\(\s*(?:([A-Za-z_$][\w$]*)\.([A-Z0-9_]+)|["'`]([^"'`]+)["'`])\s*\)/g;

  for (const match of body.matchAll(fromRegex)) {
    calls.push({
      table: match[1] && match[2] ? `${match[1]}.${match[2]}` : match[3] || "",
      raw: match[0],
    });
  }

  return calls;
}

function extractSelects(body: string): string[] {
  const selects: string[] = [];
  const selectRegex =
    /\.select\s*\(\s*(`[\s\S]*?`|"[\s\S]*?"|'[\s\S]*?')\s*\)/g;

  for (const match of body.matchAll(selectRegex)) {
    if (match[1]) selects.push(match[1].trim());
  }

  return selects;
}

function extractMutations(body: string): string[] {
  const methods = [
    "insert",
    "update",
    "upsert",
    "delete",
    "select",
    "eq",
    "neq",
    "in",
    "is",
    "order",
    "limit",
    "single",
    "maybeSingle",
    "range",
    "returns",
  ];

  const found: string[] = [];
  for (const method of methods) {
    const regex = new RegExp(`\\.${method}\\s*\\(`, "g");
    if (regex.test(body)) {
      found.push(method);
    }
  }

  return found;
}

function extractFilters(body: string): string[] {
  const filters: string[] = [];
  const filterRegex =
    /\.(eq|neq|in|is|gt|gte|lt|lte|like|ilike|contains|containedBy|order|limit|range)\s*\(([\s\S]*?)\)/g;

  for (const match of body.matchAll(filterRegex)) {
    const rawArgs = (match[2] || "")
      .replace(/\s+/g, " ")
      .trim()
      .slice(0, 180);

    filters.push(`.${match[1]}(${rawArgs})`);
  }

  return filters;
}

function extractFunctionCalls(
  body: string,
  allFunctionNames: string[],
  currentName: string,
): string[] {
  const calls: string[] = [];

  for (const functionName of allFunctionNames) {
    if (functionName === currentName) continue;
    const regex = new RegExp(`\\b${functionName}\\s*\\(`, "g");
    if (regex.test(body)) {
      calls.push(functionName);
    }
  }

  return [...new Set(calls)].sort();
}

function extractReferencedTablesByKeyword(
  body: string,
  tableKeywords: string[],
): string[] {
  const target = body.toLowerCase();
  return tableKeywords.filter((table) => target.includes(table.toLowerCase()));
}

function extractReturnHints(body: string): string[] {
  const hints: string[] = [];

  if (/return\s+\{/.test(body)) hints.push("object");
  if (/return\s+\[/.test(body)) hints.push("array");
  if (/\.map\s*\(/.test(body)) hints.push("maps rows");
  if (/\.reduce\s*\(/.test(body)) hints.push("reduces rows");
  if (/adapt[A-Za-z0-9_]+/.test(body)) hints.push("uses adapter");
  if (/normalize[A-Za-z0-9_]+/.test(body)) hints.push("uses normalizer");
  if (/build[A-Za-z0-9_]+/.test(body)) hints.push("uses builder");
  if (/FormData/.test(body)) hints.push("uses FormData");
  if (/parseFiscalXml/.test(body)) hints.push("parses fiscal XML");

  return hints;
}

function classifyFunction(fn: SourceFunction): string {
  const name = fn.name.toLowerCase();
  const body = fn.body.toLowerCase();

  if (name.includes("supplier") || body.includes("supplier")) return "supplier";
  if (name.includes("product") || body.includes("product_catalog"))
    return "product catalog";
  if (name.includes("fiscal") || name.includes("xml") || body.includes("fiscal"))
    return "fiscal/xml";
  if (
    name.includes("stock") ||
    name.includes("inventory") ||
    body.includes("stock_allocation")
  )
    return "stock";
  if (name.includes("movement") || body.includes("inventory_movements"))
    return "movement";
  if (name.includes("allocation") || body.includes("allocation"))
    return "allocation";

  return "related";
}

function makeMarkdownTable(
  rows: (string | number)[][],
  headers: string[],
): string[] {
  const lines: string[] = [];
  lines.push(`| ${headers.join(" | ")} |`);
  lines.push(`| ${headers.map(() => "---").join(" | ")} |`);

  for (const row of rows) {
    lines.push(
      `| ${row.map((cell) => String(cell).replaceAll("\n", " ").replaceAll("|", "\\|")).join(" | ")} |`,
    );
  }

  return lines;
}

export function generateSupabaseQueryMap(
  options: GenerateSupabaseQueryMapOptions = {},
): {
  totalFunctions: number;
  relatedFunctions: number;
  outputPath: string | null;
} {
  const root = options.root ?? ROOT;
  const flow = options.flow ?? process.env.FLOW ?? "default";
  const outputFile = options.outputFile ?? getSupabaseQueryMapPath(flow);

  const sourceFiles = (options.sourceFiles ?? [])
    .map((file) => path.join(root, file))
    .filter((file) => fs.existsSync(file));

  if (sourceFiles.length === 0) {
    console.log(
      "Nenhum arquivo configurado/encontrado para supabase query map. Etapa ignorada.",
    );
    return {
      totalFunctions: 0,
      relatedFunctions: 0,
      outputPath: null,
    };
  }

  const flowKeywords = options.flowKeywords ?? [];
  const tableKeywords = options.tableKeywords ?? [];

  const allFunctions = sourceFiles.flatMap((f) =>
    extractFunctionsFromFile(f, root),
  );
  const allConstants = sourceFiles.flatMap((f) =>
    extractConstantsFromFile(f, root),
  );
  const allFunctionNames = allFunctions.map((fn) => fn.name);

  const relatedFunctions: SupabaseFunctionAnalysis[] = allFunctions
    .filter((fn) => isFlowRelated(fn, flowKeywords))
    .map((fn) => {
      const supabaseCalls = extractSupabaseFromCalls(fn.body);
      const selects = extractSelects(fn.body);
      const methods = extractMutations(fn.body);
      const filters = extractFilters(fn.body);
      const internalCalls = extractFunctionCalls(
        fn.body,
        allFunctionNames,
        fn.name,
      );
      const tblKeywords = extractReferencedTablesByKeyword(
        fn.body,
        tableKeywords,
      );
      const returnHints = extractReturnHints(fn.body);
      const domain = classifyFunction(fn);

      return {
        ...fn,
        domain,
        supabaseCalls,
        selects,
        methods,
        filters,
        internalCalls,
        tableKeywords: tblKeywords,
        returnHints,
      };
    });

  const tableIndex = new Map<string, SupabaseFunctionAnalysis[]>();
  for (const fn of relatedFunctions) {
    const tableNames = [
      ...fn.supabaseCalls.map((call) => call.table),
      ...fn.tableKeywords,
    ];

    for (const table of new Set(tableNames)) {
      if (!tableIndex.has(table)) {
        tableIndex.set(table, []);
      }
      tableIndex.get(table)!.push(fn);
    }
  }

  const domainIndex = new Map<string, SupabaseFunctionAnalysis[]>();
  for (const fn of relatedFunctions) {
    if (!domainIndex.has(fn.domain)) {
      domainIndex.set(fn.domain, []);
    }
    domainIndex.get(fn.domain)!.push(fn);
  }

  const lines: string[] = [];
  lines.push("# Supabase Query Map — Product / Suppliers / Stock Flow");
  lines.push("");
  lines.push(
    "Mapeamento de funções, queries, selects, filtros e chamadas relacionadas ao fluxo operacional de produtos, fornecedores, estoque e importação fiscal/XML.",
  );
  lines.push("");
  lines.push(`Gerado em: ${nowPtBr()}`);
  lines.push("");

  lines.push("## Arquivos analisados");
  lines.push("");
  for (const file of sourceFiles) {
    lines.push(`- ${normalizePath(file, root)}`);
  }

  lines.push("");
  lines.push("## Resumo");
  lines.push("");
  lines.push(`- Funções encontradas nos arquivos analisados: ${allFunctions.length}`);
  lines.push(`- Funções relacionadas ao fluxo: ${relatedFunctions.length}`);
  lines.push(`- Constantes detectadas: ${allConstants.length}`);
  lines.push(`- Tabelas/chaves detectadas: ${tableIndex.size}`);
  lines.push("");

  lines.push("## Constantes relevantes detectadas");
  lines.push("");
  const relevantConstants = allConstants.filter((constant) => {
    const target = `${constant.name} ${constant.value}`.toLowerCase();
    return flowKeywords.some((keyword) => target.includes(keyword.toLowerCase()));
  });

  if (relevantConstants.length === 0) {
    lines.push("- Nenhuma constante relevante detectada.");
  } else {
    lines.push(
      ...makeMarkdownTable(
        relevantConstants.map((constant) => [
          constant.name,
          constant.file,
          constant.startLine,
          constant.value.slice(0, 220),
        ]),
        ["Constante", "Arquivo", "Linha", "Valor"],
      ),
    );
  }

  lines.push("");
  lines.push("## Funções relacionadas ao fluxo");
  lines.push("");
  lines.push(
    ...makeMarkdownTable(
      relatedFunctions.map((fn) => [
        fn.name,
        fn.domain,
        fn.file,
        `${fn.startLine}-${fn.endLine}`,
        fn.supabaseCalls.map((call) => call.table).join(", ") || "-",
        fn.methods.join(", ") || "-",
        fn.internalCalls.join(", ") || "-",
      ]),
      [
        "Função",
        "Domínio",
        "Arquivo",
        "Linhas",
        "Tabelas / from",
        "Métodos Supabase",
        "Chamadas internas",
      ],
    ),
  );

  lines.push("");
  lines.push("# Funções por domínio");
  lines.push("");

  for (const [domain, functions] of [...domainIndex.entries()].sort((a, b) =>
    a[0].localeCompare(b[0]),
  )) {
    lines.push(`## ${domain}`);
    lines.push("");

    for (const fn of functions.sort((a, b) => a.name.localeCompare(b.name))) {
      lines.push(`### ${fn.name}`);
      lines.push("");
      lines.push(`- Arquivo: \`${fn.file}\``);
      lines.push(`- Linhas: ${fn.startLine}-${fn.endLine}`);
      lines.push(`- Tipo: ${fn.kind}`);
      lines.push(
        `- Tabelas via \`.from()\`: ${fn.supabaseCalls.map((c) => `\`${c.table}\``).join(", ") || "nenhuma detectada"}`,
      );
      lines.push(
        `- Tabelas por keyword: ${fn.tableKeywords.map((t) => `\`${t}\``).join(", ") || "nenhuma detectada"}`,
      );
      lines.push(
        `- Métodos Supabase: ${fn.methods.map((m) => `.${m}()`).join(", ") || "nenhum detectado"}`,
      );
      lines.push(
        `- Chamadas internas: ${fn.internalCalls.map((c) => `\`${c}\``).join(", ") || "nenhuma detectada"}`,
      );
      lines.push(
        `- Hints de retorno/transformação: ${fn.returnHints.join(", ") || "nenhum"}`,
      );
      lines.push("");

      if (fn.selects.length > 0) {
        lines.push("#### Selects");
        lines.push("");
        for (const select of fn.selects) {
          lines.push("```ts");
          lines.push(select);
          lines.push("```");
        }
        lines.push("");
      }

      if (fn.filters.length > 0) {
        lines.push("#### Filtros / ordenação / limites");
        lines.push("");
        for (const filter of fn.filters) {
          lines.push(`- \`${filter}\``);
        }
        lines.push("");
      }
    }
  }

  lines.push("# Índice por tabela / chave");
  lines.push("");

  for (const [table, functions] of [...tableIndex.entries()].sort((a, b) =>
    a[0].localeCompare(b[0]),
  )) {
    lines.push(`## ${table}`);
    lines.push("");
    lines.push(
      ...makeMarkdownTable(
        functions.map((fn) => [
          fn.name,
          fn.domain,
          fn.file,
          `${fn.startLine}-${fn.endLine}`,
          fn.methods.join(", ") || "-",
        ]),
        ["Função", "Domínio", "Arquivo", "Linhas", "Métodos"],
      ),
    );
    lines.push("");
  }

  lines.push("# Grafo simplificado de chamadas internas");
  lines.push("");
  for (const fn of relatedFunctions.filter(
    (item) => item.internalCalls.length > 0,
  )) {
    lines.push(
      `- \`${fn.name}\` -> ${fn.internalCalls.map((call) => `\`${call}\``).join(", ")}`,
    );
  }

  lines.push("");
  lines.push("# Pontos de atenção para auditoria");
  lines.push("");
  lines.push(
    "- Este script usa análise estática heurística baseada em funções, strings, `.from()`, `.select()` e keywords.",
  );
  lines.push(
    "- Ele não substitui leitura humana ou validação com build/typecheck.",
  );
  lines.push(
    "- Funções grandes como repository/actions podem conter responsabilidades de múltiplos fluxos.",
  );
  lines.push(
    "- Presença de uma função no mapa indica relação provável com o fluxo, não necessariamente que toda a função pertence exclusivamente a ele.",
  );
  lines.push(
    "- Antes de remover ou alterar qualquer query, validar consumidores, retorno esperado e comportamento das páginas.",
  );
  lines.push(
    "- Não reduzir `select(\"*\")` apenas com base neste documento. Primeiro mapear campos efetivamente consumidos.",
  );
  lines.push(
    "- Server actions, repository central, auth, Supabase admin e read models são áreas sensíveis.",
  );

  writeTextFile(outputFile, `${lines.join("\n")}\n`);

  console.log(`Supabase query map gerado em: ${outputFile}`);
  console.log(`Funções analisadas: ${allFunctions.length}`);
  console.log(`Funções relacionadas ao fluxo: ${relatedFunctions.length}`);

  return {
    totalFunctions: allFunctions.length,
    relatedFunctions: relatedFunctions.length,
    outputPath: outputFile,
  };
}
