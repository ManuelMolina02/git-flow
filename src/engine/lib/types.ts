// ==========================================================
// Tipos centralizados do pipeline de recuperação
// ==========================================================

/** Import declarado em um arquivo-fonte, extraído da AST. */
export interface ImportInfo {
  module: string;
  named: string[];
  defaultImport?: string | undefined;
  namespaceImport?: string | undefined;
  file: string;
  folder: string;
  line: number;
  column: number;
}

/** Import que gerou um diagnóstico de módulo/export ausente. */
export interface BrokenImport {
  module: string;
  file: string;
  folder: string;
  line: number;
  column: number;
  message: string;
  code: number;
  named: string[];
  defaultImport?: string | undefined;
  namespaceImport?: string | undefined;
  brokenSymbol?: string | undefined;
}

/** Agregado em memória de todas as ocorrências de um módulo ausente. */
export interface ModuleSummary {
  module: string;
  occurrences: number;
  files: Set<string>;
  folders: Set<string>;
  namedExports: Set<string>;
  defaultExports: Set<string>;
  namespaceImports: Set<string>;
}

/** Formato serializado de ModuleSummary (reports/module-summary.json). */
export interface ModuleSummaryJson {
  module: string;
  occurrences: number;
  files: string[];
  folders: string[];
  namedExports: string[];
  defaultExports: string[];
  namespaceImports: string[];
}

/** Resultado completo da etapa de extração/análise. */
export interface AnalysisResult {
  sourceFileCount: number;
  importCount: number;
  brokenImports: BrokenImport[];
  /** Módulos ausentes ordenados por número de ocorrências (desc). */
  ranking: ModuleSummary[];
  /** Quantidade de imports quebrados por pasta. */
  folderSummary: Map<string, number>;
}

export type SymbolKind =
  | "function"
  | "class"
  | "interface"
  | "type"
  | "enum"
  | "variable";

/** Símbolo extraído da AST de um arquivo recuperado. */
export interface ExtractedSymbol {
  name: string;
  kind: SymbolKind;
  code: string;
}

/** Conteúdo de arquivo recuperado do histórico do git. */
export interface GitRecovery {
  symbol: string;
  commit: string;
  file: string;
  content: string;
}

// ==========================================================
// Imports (parser AST compartilhado)
// ==========================================================

export interface NamedImportBinding {
  /** Nome local (alias) usado no arquivo. */
  name: string;
  /** Nome exportado pelo módulo de origem (antes do `as`). */
  imported: string;
  typeOnly: boolean;
}

/** Import estático ou dinâmico extraído da AST de um arquivo. */
export interface ParsedImport {
  kind: "static" | "dynamic";
  source: string;
  line: number;
  column: number;
  typeOnly: boolean;
  defaultImport?: string | undefined;
  namespaceImport?: string | undefined;
  named: NamedImportBinding[];
}

// ==========================================================
// Context / flow: configuração
// ==========================================================

export interface ContextConfig {
  symbolIndex: {
    scanDirs: string[];
  };
  importMap: {
    scanDirs: string[];
  };
  dependencyTree: {
    pages: string[];
    /** Caminho relativo a flow/. */
    output: string;
    maxDepth: number;
    includeExternalImports: boolean;
  };
  supabaseQueryMap: {
    flow: string;
    sourceFiles: string[];
    flowKeywords: string[];
    tableKeywords: string[];
  };
  sourceSnapshot: {
    sourceDir: string;
    /** Caminho relativo a flow/. */
    output: string;
    recursive: boolean;
    extensions: string[];
  };
  deadCode: {
    ignorePatterns: string[];
    safeList: string[];
  };
}

export type ContextConfigOverrides = {
  [K in keyof ContextConfig]?: Partial<ContextConfig[K]>;
};

// ==========================================================
// Context / flow: índice de símbolos
// ==========================================================

export type IndexedSymbolKind =
  | "function"
  | "class"
  | "interface"
  | "type"
  | "enum"
  | "constant";

export type SymbolCategory =
  | "types"
  | "functions"
  | "classes"
  | "constants"
  | "others";

/** Entrada de flow/symbol-index.json. */
export interface IndexedSymbol {
  id: string;
  name: string;
  kind: IndexedSymbolKind;
  category: SymbolCategory;
  file: string;
  exported: boolean;
  defaultExport: boolean;
  async: boolean;
  line: number;
  imports: string[];
}

/** Entrada por arquivo no cache incremental de símbolos (.gitflow-cache.json). */
export interface SymbolCacheEntry {
  hash: string;
  symbols: IndexedSymbol[];
}

/** Estrutura do arquivo .gitflow-cache.json indexada pelo caminho normalizado (`normalizePath`). */
export type SymbolIndexCache = Record<string, SymbolCacheEntry>;

// ==========================================================
// Context / flow: grafo de referências
// ==========================================================

export type ReferenceEdgeType =
  | "uses"
  | "calls"
  | "instantiates"
  | "instantiates_jsx"
  | "reexports";

export interface ReferenceEdge {
  source: string;
  target: string;
  type: ReferenceEdgeType;
  line: number;
}

export interface ReferenceLink {
  id: string;
  name: string;
  type: ReferenceEdgeType;
  line: number;
}

export interface ReferenceNode {
  id: string;
  name: string;
  kind: IndexedSymbolKind;
  category: SymbolCategory;
  file: string;
  dependencies: ReferenceLink[];
  dependents: ReferenceLink[];
}

/** Conteúdo de flow/reference-graph.json. */
export interface ReferenceGraph {
  metadata: {
    generatedAt: string;
    description: string;
  };
  stats: {
    totalNodes: number;
    totalEdges: number;
    edgeTypes: Partial<Record<ReferenceEdgeType, number>>;
  };
  nodes: ReferenceNode[];
}

// ==========================================================
// Context / flow: mapa de uso de exports (symbol-usages)
// ==========================================================

export type SymbolImportKind =
  | "named"
  | "default"
  | "namespace"
  | "reexport"
  | "dynamic";

export interface SymbolImportReference {
  file: string;
  line: number;
  importedAs: string;
  kind: SymbolImportKind;
}

export type SymbolUsageContainerKind =
  | IndexedSymbolKind
  | "top-level"
  | "reexport";

export interface SymbolUsageReference {
  file: string;
  line: number;
  containerName: string;
  containerKind: SymbolUsageContainerKind;
  edgeType: ReferenceEdgeType;
}

export interface ExportUsageEntry {
  id: string;
  name: string;
  kind: IndexedSymbolKind;
  file: string;
  line: number;
  importedBy: SymbolImportReference[];
  usedBy: SymbolUsageReference[];
}

/** Conteúdo de flow/mapping/symbol-usages.json. */
export interface SymbolUsagesMap {
  metadata: {
    generatedAt: string;
    description: string;
  };
  stats: {
    totalExports: number;
    withImports: number;
    withUsages: number;
    unusedExports: number;
    staleImportOnly: number;
  };
  exports: ExportUsageEntry[];
}

// ==========================================================
// Context / flow: import map e árvore de dependências
// ==========================================================

export type ImportMapSection =
  | "APP"
  | "SRC"
  | "COMPONENTS"
  | "HOOKS"
  | "LIB"
  | "OUTROS";

export interface ImportMapEntry {
  file: string;
  line: number;
  source: string;
  names: string[];
  section: ImportMapSection;
  group: string;
}

export type ImportResolution =
  | { type: "internal" | "asset"; resolvedPath: string }
  | { type: "external" | "unresolved"; resolvedPath: null };

export interface PageDependencyStats {
  internalFilesCount: number;
  importsByCategory: [string, number][];
}

// ==========================================================
// Context / flow: mapa de queries do Supabase
// ==========================================================

export type SupabaseFunctionKind =
  | "function"
  | "const-arrow"
  | "const-arrow-single";

export interface SourceFunction {
  name: string;
  kind: SupabaseFunctionKind;
  file: string;
  rawFilePath: string;
  startLine: number;
  endLine: number;
  fullText: string;
  body: string;
}

export interface SourceConstant {
  name: string;
  file: string;
  startLine: number;
  value: string;
}

export interface SupabaseFromCall {
  table: string;
  raw: string;
}

export interface SupabaseFunctionAnalysis extends SourceFunction {
  domain: string;
  supabaseCalls: SupabaseFromCall[];
  selects: string[];
  methods: string[];
  filters: string[];
  internalCalls: string[];
  tableKeywords: string[];
  returnHints: string[];
}

// ==========================================================
// Context / flow: semantic slicing
// ==========================================================

export interface SemanticSliceOptions {
  root?: string | undefined;
  indexFile?: string | undefined;
  /** Quando verdadeiro, retorna a linha indicada no índice se o nó não for encontrado na AST. */
  fallbackToLine?: boolean | undefined;
  /** Quando verdadeiro, inclui comentários leading (JSDoc) usando getFullStart(). Padrão: false (usa getStart()). */
  includeLeadingComments?: boolean | undefined;
}

export interface SlicingResult {
  symbolId: string;
  ok: boolean;
  file?: string | undefined;
  name?: string | undefined;
  kind?: IndexedSymbolKind | undefined;
  startLine?: number | undefined;
  endLine?: number | undefined;
  startPos?: number | undefined;
  endPos?: number | undefined;
  code?: string | undefined;
  usedFallback?: boolean | undefined;
  error?: string | undefined;
}

/** Mapa de blocos de código extraídos indexados por symbolId (`path::name`). */
export type SemanticSliceMap = Record<string, string>;

export interface BatchSlicingResult {
  slices: SemanticSliceMap;
  details: Record<string, SlicingResult>;
  foundCount: number;
  errorCount: number;
}

// ==========================================================
// Context / flow: análise de dead code (símbolos órfãos)
// ==========================================================

export interface DeadCodeSymbol {
  id: string;
  name: string;
  kind: IndexedSymbolKind;
  category: SymbolCategory;
  file: string;
  folder: string;
  line: number;
  defaultExport: boolean;
}

export interface DeadCodeAnalysisOptions {
  root?: string | undefined;
  indexFile?: string | undefined;
  graphFile?: string | undefined;
  outputFile?: string | undefined;
  /** Padrões glob adicionais (ou substitutos) para ignorar arquivos entry point. */
  ignorePatterns?: string[] | undefined;
  /** Quando verdadeiro (padrão), mescla `ignorePatterns` com os padrões default. */
  includeDefaultIgnores?: boolean | undefined;
  /** Caminhos de arquivos (relativos à raiz) ou symbolIds (`path::name`) protegidos contra falsos positivos. */
  safeList?: string[] | undefined;
}

export interface DeadCodeAnalysisResult {
  totalExported: number;
  ignoredCount: number;
  analyzedCount: number;
  orphans: DeadCodeSymbol[];
  groupedByFolder: Record<string, DeadCodeSymbol[]>;
  outputPath: string;
}

// ==========================================================
// Orquestração
// ==========================================================

export interface StepResult {
  step: string;
  ok: boolean;
  outputs: string[];
  error?: string | undefined;
}
