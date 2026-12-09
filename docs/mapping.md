# Mapping

Indexação da estrutura atual do projeto **GitFlow** (`gitflow-engine`), com a responsabilidade principal de cada pasta e arquivo.

# bin

## `git-flow`

Entrypoint executável da CLI (`gitflow`). Resolve o caminho físico do próprio script (inclusive via symlinks criados pelo npm), despacha os subcomandos da engine AST (`init`, `context`, `audit`, `recover`) para `engine/dist/root/*.js` com `--root "$(pwd -P)"` e, no modo interativo, carrega `src/init.sh` e executa `main`.

# config

## `defaults.sh`

Centraliza os tokens do design system de terminal (cores ANSI 256-color com suporte a `NO_COLOR`, glifos, dimensões de layout, sequências de cursor/alternate screen/synchronized output) e os códigos de retorno (`RC_*` e `ERR_*`).

# src

## `init.sh`

Motor de inicialização do modo TUI. Resolve a versão do pacote via `package.json`, declara o estado global centralizado (`FLOW_CYCLE_DEFAULTS`, estado dos seletores e sessão) e carrega os módulos na ordem de dependência (com verificação opcional `bash -n` via `GITFLOW_DEV_CHECK=1`).

## `branches.sh`

Concentra o gerenciamento de branches: listagem local/remota, criação de novas branches, `fetch --prune`, seletor interativo de branches, switch/tracking seguro, sincronização com `pull --ff-only` e retorno à branch de origem.

## `change-stats.sh`

Pré-computa o card visual de distribuição de alterações por diretório e o resumo por status (`A`, `M`, `D`, `R`, `C`, `?`) diretamente dos arrays em memória, sem subshells ou chamadas extras ao Git.

## `git.sh`

Agrupa operações e validações fundamentais de Git: repositório, remote `origin`, estado de branch (incluindo detecção de detached `HEAD` e unborn `HEAD`), operações em andamento, leitura NUL-delimited do `git status`, push com configuração de upstream e remoção segura de branches locais/remotas com guarda de transação (`gitflow-ref-guard`).

## `main.sh`

Orquestrador principal da aplicação interativa. Executa preflight, aciona o guard AST (`engine/dist/root/guard.js --root "$PWD"`) quando há `tsconfig.json`, captura snapshot transacional da sessão, coordena ciclos de commit e menu pós-push, e executa rollback ou resumo final.

## `selector.sh`

Implementa o seletor interativo zero-flicker de alterações. Gerencia árvore de diretórios/arquivos, seleção individual ou em lote, filtros por status, busca, preview de diff em tela cheia, ajuda e atalhos de teclado.

## `ui.sh`

Centraliza o ciclo de vida e primitivas da interface de terminal: alternate screen, cursor, limpeza determinística de `WINCH` e arquivos temporários (`UI_STEP_TMPFILE`), wordmark, stepper horizontal, `run_git_step` com supressão de ruído do Git e card de resumo final.

## `workflow.sh`

Coordena os fluxos de alto nível da sessão: snapshot e rollback transacional, staging/commit seletivo, integração entre branches com proteção contra conflitos, cleanup seguro e menu pós-push.

# engine

## `engine/lib/`

Biblioteca compartilhada da engine TypeScript AST: resolução de CLI/raiz (`cli.ts`), constantes de saída (`constants.ts`), carregamento de `context.config.json` (`context-config.ts`), utilitários seguros de sistema de arquivos com guarda de path traversal `resolveWithinDir` (`fs-utils.ts`), parser de imports (`imports.ts`), carga de `tsconfig.json`/`ts.Program` (`program.ts`) e tipos centrais (`types.ts`).

## `engine/root/`

Entrypoints compilados para `engine/dist/root/`:

- `init.ts` (`gitflow init`): gera template `context.config.json`.
- `context.ts` (`gitflow context`): orquestrador completo de mapeamento, auditoria, dead-code e semantic slicing.
- `audit.ts` (`gitflow audit`): auditoria de imports quebrados e análise opcional de dead-code.
- `recover.ts` (`gitflow recover`): recuperação de símbolos ausentes no histórico Git.
- `guard.ts`: diagnóstico rápido em JSON usado no preflight da TUI.

## `engine/tools/` & `engine/utils/`

Ferramentas AST modulares: análise de imports quebrados (`00_analyze-broken-imports.ts`), geração de relatórios (`01_ensure-reportsFolder.ts`, `utils/generateFiles.ts`), índice incremental SHA-1 de símbolos (`01_generate-symbol-index.ts`, `02_symbol-indexer.ts`), grafo de referências com suporte a `tsconfig.json` (`03_generate-reference-graph.ts`), recuperação segura via `execFileSync("git", ...)` (`03_recover-from-git.ts`, `utils/recover-symbols.ts`, `utils/saveFiles.ts`), extração de símbolos (`04_extract-symbol.ts`), mapa de imports (`04_generate-import-map.ts`), árvore de dependências (`05_generate-page-dependency-tree.ts`), mapa de queries Supabase (`06_generate-supabase-query-map.ts`), snapshot de código (`07_generate-source-snapshot.ts`), semantic slicer (`08_semantic-slicer.ts`) e detector de dead-code (`09_analyze-dead-code.ts`).

# tests

## `smoke-test.sh`

Suíte de testes de fumaça para validar preflight, estados de arquivos, seletor, filtros, busca, preview, ajuda e cenários fundamentais de commit.

## `integration-test.sh`

Suíte de integração para fluxos completos envolvendo branches, push, troca/retorno de branch, merge, cleanup e proteções contra alterações pendentes.

## `cancel-transaction-test.sh`

Suíte focada em cancelamento transacional e rollback completo de branches, commits, staging e working tree.

## `test-lib.sh`

Biblioteca compartilhada pelos testes: resolve `bin/git-flow`, prepara fixtures e repositórios temporários, gerencia artefatos e fornece helpers de execução e asserções.

## `pty_driver.py`

Driver ConPTY utilizado pelos testes caixa-preta para automatizar a interação com a TUI.

# Root

## `package.json`

Metadados e configuração de distribuição npm do pacote `gitflow-engine`, expondo o binário `gitflow` (`./bin/git-flow`) e scripts de build, check, testes e release.

## `README.md`

Documentação principal de instalação e uso do `gitflow-engine` e link para a documentação interativa em `flow/`.

## `CHANGELOG.md`

Histórico de versões do GitFlow.

## `LICENSE`

Licença MIT aplicada ao projeto.

## `.gitattributes`

Garante finais de linha LF (`eol=lf`) para todos os scripts Shell (`*.sh` e `bin/*`).

## `.gitignore` & `.npmignore`

Definem arquivos ignorados pelo Git e artefatos de desenvolvimento excluídos do pacote publicado no npm.
