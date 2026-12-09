# Mapping

Indexação da estrutura atual do projeto **GitFlow** (`gitflow-engine`), com a responsabilidade principal de cada pasta e arquivo.

# bin

## `git-flow`

Entrypoint executável da CLI (`gitflow`). Resolve o caminho físico do próprio script (inclusive via symlinks criados pelo npm), despacha os subcomandos da engine AST (`init`, `context`, `audit`, e `recover --headless` / não-TTY) para `src/engine/dist/root/*.js` com `--root "$(pwd -P)"`, abre `src/main/revise/init.sh` para `revise` e `recover` em TTY (ou `-i`/`--interactive`), e carrega `src/main/save/init.sh` para `gitflow` / `gitflow save`.

# src/config

## `defaults.sh`

Centraliza os tokens do design system de terminal (cores ANSI 256-color com suporte a `NO_COLOR`, glifos, dimensões de layout, sequências de cursor/alternate screen/synchronized output) e os códigos de retorno (`RC_*` e `ERR_*`).

# src/components

## `ui.sh`

Centraliza o ciclo de vida e primitivas da interface de terminal: alternate screen, cursor, limpeza determinística de `WINCH` e arquivos/diretórios temporários (`UI_STEP_TMPFILE`, `REVISE_TMPDIR`), wordmark (com suporte a `UI_TITLE_SUFFIX`), stepper horizontal (com suporte a `UI_CUSTOM_STEPS`), `run_git_step` com supressão de ruído do Git e card de resumo final.

## `selector.sh`

Implementa o seletor interativo zero-flicker de alterações. Gerencia árvore de diretórios/arquivos, seleção individual ou em lote, filtros por status, busca, preview de diff em tela cheia, ajuda e atalhos de teclado.

## `change-stats.sh`

Pré-computa o card visual de distribuição de alterações por diretório e o resumo por status (`A`, `M`, `D`, `R`, `C`, `?`) diretamente dos arrays em memória, sem subshells ou chamadas extras ao Git.

# src/main/save

## `init.sh`

Motor de inicialização do fluxo `save`. Resolve a versão do pacote via `package.json`, declara o estado global centralizado (`FLOW_CYCLE_DEFAULTS`, estado dos seletores e sessão) e carrega os módulos na ordem de dependência (com verificação opcional `bash -n` via `GITFLOW_DEV_CHECK=1`).

## `branches.sh`

Concentra o gerenciamento de branches: listagem local/remota, criação de novas branches, `fetch --prune`, seletor interativo de branches, switch/tracking seguro, sincronização com `pull --ff-only` e retorno à branch de origem.

## `git.sh`

Agrupa operações e validações fundamentais de Git: repositório, remote `origin`, estado de branch (incluindo detecção de detached `HEAD` e unborn `HEAD`), operações em andamento, leitura NUL-delimited do `git status`, push com configuração de upstream e remoção segura de branches locais/remotas com guarda de transação (`gitflow-ref-guard`).

## `root.sh`

Orquestrador principal da aplicação interativa `save`. Executa preflight, aciona o guard AST (`src/engine/dist/root/guard.js --root "$PWD"`) quando há `tsconfig.json`, captura snapshot transacional da sessão, coordena ciclos de commit e menu pós-push, e executa rollback ou resumo final.

## `workflow.sh`

Coordena os fluxos de alto nível da sessão: snapshot e rollback transacional, staging/commit seletivo, integração entre branches com proteção contra conflitos, cleanup seguro e menu pós-push.

# src/main/revise

## `init.sh`

Motor de inicialização do fluxo `revise` / `recover` interativo. Carrega `src/config/defaults.sh`, `src/components/*` e os módulos do `revise`.

## `pipeline.sh`

Executa a pipeline silenciosa de análise AST (`src/engine/dist/root/revise.js`, incluindo captura de baseline de diagnósticos e mapa `symbol-usages.json`), lê o resumo e os achados em TSV sem depender de `jq`, constrói o card de distribuição por pasta, dispara ações AST com journal transacional (`src/engine/dist/root/revise-action.js`) e executa verificação/rollback (`src/engine/dist/root/revise-verify.js`).

## `tui.sh`

Implementa a TUI zero-flicker de triagem AST (`◆ GITFLOW · Revise`, stepper `Scan -> Triage -> Verify -> Summary`): árvore dobrável de achados (`R` recuperáveis, `B` imports quebrados, `D` dead code), filtros, busca, preview em tela cheia (`V`), restauração de símbolos (`R`), remoção segura de imports/exports via AST com co-limpeza de imports obsoletos (`D`), inclusão em `safeList` (`S`), ignorar (`I`), re-scan (`G`), verificação pós-edição contra baseline TypeScript e rollback interativo (`[U]` tudo, `[P]` escolher edição, `[K]` manter).

## `root.sh`

Orquestrador principal do `gitflow revise` e `gitflow recover` interativo: valida o repositório Git, executa o scan inicial, trata repositórios sem `tsconfig.json` ou sem pendências, executa verificação/rollback transacional e exibe o resumo final da sessão (salvando o resumo limpo de auditoria em `flow/reports/revise-journal.json` quando houver mutações).

# src/engine

## `src/engine/lib/`

Biblioteca compartilhada da engine TypeScript AST: resolução de CLI/raiz (`cli.ts`), constantes de saída (`constants.ts`), carregamento de `context.config.json` (`context-config.ts`), utilitários seguros de sistema de arquivos com guarda de path traversal `resolveWithinDir` (`fs-utils.ts`), parser de imports (`imports.ts`), descoberta inteligente de `tsconfig.json` e `ts.Program` (`program.ts`), journal transacional, diff de diagnósticos e rollback seguro (`revise-journal.ts`) e tipos centrais (`types.ts`).

## `src/engine/root/`

Entrypoints compilados para `src/engine/dist/root/`:

- `init.ts` (`gitflow init`): gera template `context.config.json`.
- `context.ts` (`gitflow context`): orquestrador completo de mapeamento (`symbol-index.json`, `symbol-usages.json/.md`, `importMap.md`), arquitetura, auditoria, dead-code e semantic slicing.
- `audit.ts` (`gitflow audit`): auditoria de imports quebrados e análise opcional de dead-code.
- `recover.ts` (`gitflow recover --headless`): recuperação em lote de símbolos ausentes no histórico Git para `flow/reports/recovery/`.
- `guard.ts`: diagnóstico rápido em JSON usado no preflight da TUI.
- `revise.ts`: scan silencioso incremental que captura baseline de diagnósticos TypeScript e gera TSVs, `symbol-usages.json` e previews para `src/main/revise/`.
- `revise-action.ts`: executor de mutações AST (`--dry-run` e `--apply` com `--journal` e co-limpeza de imports obsoletos) para restauração, remoção de imports/exports e atualização de `safeList`.
- `revise-verify.ts`: verificação pós-edição (`--verify` comparando `ts.getPreEmitDiagnostics` contra baseline), listagem do journal (`--list-journal`), rollback exato via snapshots (`--rollback`) e exportação do resumo limpo (`--export-summary` -> `flow/reports/revise-journal.json`).

## `src/engine/tools/` & `src/engine/utils/`

Ferramentas AST modulares: análise de imports quebrados (`00_analyze-broken-imports.ts`), geração de relatórios (`01_ensure-reportsFolder.ts`, `utils/generateFiles.ts`), índice incremental SHA-1 de símbolos (`01_generate-symbol-index.ts`, `02_symbol-indexer.ts`), grafo de referências com suporte a `tsconfig.json`, top-level e re-exports (`03_generate-reference-graph.ts`), recuperação segura via `execFileSync("git", ...)` (`03_recover-from-git.ts`, `utils/recover-symbols.ts`, `utils/saveFiles.ts`), extração de símbolos (`04_extract-symbol.ts`), mapa de imports (`04_generate-import-map.ts`), árvore de dependências (`05_generate-page-dependency-tree.ts`), mapa de queries Supabase (`06_generate-supabase-query-map.ts`), snapshot de código (`07_generate-source-snapshot.ts`), semantic slicer (`08_semantic-slicer.ts`), detector de dead-code (`09_analyze-dead-code.ts`), mutações AST seguras com co-limpeza de imports obsoletos (`10_ast-mutations.ts`) e mapa de usos de exports `flow/mapping/symbol-usages.{json,md}` (`11_generate-symbol-usages.ts`).

# docs

Documentação estática interativa (GitHub Pages) e mapeamento arquitetural do projeto (`docs/index.html`, `docs/assets/*`, `docs/mapping.md`).

# tests

## `smoke-test.sh`

Suíte de testes de fumaça para validar preflight, estados de arquivos, seletor, filtros, busca, preview, ajuda e cenários fundamentais de commit.

## `integration-test.sh`

Suíte de integração para fluxos completos envolvendo branches, push, troca/retorno de branch, merge, cleanup e proteções contra alterações pendentes.

## `cancel-transaction-test.sh`

Suíte focada em cancelamento transacional e rollback completo de branches, commits, staging e working tree.

## `revise-test.sh`

Suíte focada em `gitflow save`, descoberta de `tsconfig.json` (incluindo repositórios não-TS e configs aninhados), `EXCLUDED_DIRS`, `gitflow recover` (headless e TUI) e ações AST do `gitflow revise` (`V`, `R`, `D`, `S`, `I`).

## `test-lib.sh`

Biblioteca compartilhada pelos testes: resolve `bin/git-flow`, prepara fixtures e repositórios temporários, gerencia artefatos e fornece helpers de execução e asserções.

## `pty_driver.py`

Driver ConPTY utilizado pelos testes caixa-preta para automatizar a interação com as TUIs (`save` e `revise`).

# Root

## `package.json`

Metadados e configuração de distribuição npm do pacote `gitflow-engine`, expondo o binário `gitflow` (`./bin/git-flow`) e scripts de build, check, testes e release.

## `README.md`

Documentação principal de instalação e uso do `gitflow-engine` e link para a documentação interativa em `docs/`.

## `CHANGELOG.md`

Histórico de versões do GitFlow.

## `LICENSE`

Licença MIT aplicada ao projeto.

## `.gitattributes`

Garante finais de linha LF (`eol=lf`) para todos os scripts Shell (`*.sh` e `bin/*`).

## `.gitignore` & `.npmignore`

Definem arquivos ignorados pelo Git (`src/engine/dist/`, `flow/`, `.gitflow-cache.json`) e artefatos de desenvolvimento excluídos do pacote publicado no npm.
