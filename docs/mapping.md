# Mapping

Indexação da estrutura atual do projeto **GitFlow**, com a responsabilidade principal de cada pasta e arquivo.

# bin

## `git-up`

Entrypoint executável da CLI. Resolve o caminho físico do próprio script, inclusive quando chamado por symlink criado pelo npm, determina a raiz do pacote, carrega os módulos de `config/` e `src/` na ordem necessária e inicia a aplicação por meio de `main`.

# config

## `defaults.sh`

Centraliza as definições visuais e constantes padrão usadas pela interface de terminal, incluindo cores ANSI, estilos de texto, controle de cursor e alternate screen.

# src

## `branches.sh`

Concentra o gerenciamento de branches. Responsável por detectar branches locais e remotas, criar novas branches, atualizar referências remotas, selecionar branches, realizar switch, configurar tracking, sincronizar com `pull --ff-only` e retornar à branch de origem da sessão.

## `change-stats.sh`

Renderiza o resumo visual de distribuição das alterações no início do fluxo. Calcula e apresenta a proporção das mudanças por arquivo para oferecer contexto antes da decisão de permanecer na branch atual ou criar uma nova.

## `git.sh`

Agrupa operações e validações fundamentais de Git. Verifica repositório, remote `origin`, estado da branch e operações Git em andamento; controla proteção do working tree; carrega alterações do `git status`; reseta o estado das mudanças e executa o push da branch atual.

## `main.sh`

Orquestrador principal da aplicação. Executa o preflight, inicializa o estado da sessão, coordena escolha de branch, ciclos de commit e fluxo pós-push, além de finalizar a sessão com o estado adequado.

## `selector.sh`

Implementa o seletor interativo de alterações. Gerencia árvore de arquivos e diretórios, seleção individual ou em grupo, status Git, filtros, busca, expansão de diretórios, preview de diff, ajuda, atalhos de teclado e resumo dos arquivos selecionados.

## `ui.sh`

Centraliza a apresentação e o ciclo de vida da interface de terminal. Controla alternate screen e cursor, mensagens de sucesso/alerta/erro e renderiza tanto o progresso compacto das etapas concluídas quanto o relatório final da sessão.

## `workflow.sh`

Concentra o estado e os fluxos de alto nível da sessão. Registra os dados `FLOW_*`, coordena seleção e commit, integração entre branches, tratamento de conflitos, cleanup de branches e menu pós-push, mantendo os dados necessários para o resumo progressivo e final.

# tests

## `smoke-test.sh`

Suíte de testes de fumaça para validar comportamentos essenciais do GitFlow, incluindo preflight, estados de arquivos, seletor, filtros, busca, preview, ajuda e cenários fundamentais de commit.

## `integration-test.sh`

Suíte de integração destinada a validar fluxos completos envolvendo branches, push, troca e retorno de branch, merge, cleanup, bloqueios por alterações pendentes e outros cenários que dependem da interação entre múltiplos módulos.

## `test-lib.sh`

Biblioteca compartilhada pelos testes. Resolve o executável local `bin/git-up`, prepara fixtures e repositórios temporários, controla artefatos, registra resultados PASS/FAIL/SKIP e fornece helpers para execução e asserções.

## `pty_driver.py`

Driver de terminal pseudo-interativo utilizado pela suíte para automatizar a interação com a TUI. Envia sequências de teclas e permite testar comportamentos que dependem de navegação, atalhos e prompts interativos em terminal.

# Root

## `package.json`

Metadados e configuração de distribuição npm. Define nome e versão do pacote, expõe o comando global `gitflow`, delimita os arquivos publicados e fornece scripts para validação de sintaxe e execução das suítes de teste.

## `README.md`

Documentação principal de uso do GitFlow. Apresenta propósito, funcionalidades, requisitos, instalação, comando `gitflow`, atalhos, workflow, desenvolvimento, estrutura do projeto e licença.

## `CHANGELOG.md`

Histórico de evolução da ferramenta. Registra funcionalidades adicionadas, melhorias e mecanismos de segurança introduzidos em cada versão.

## `LICENSE`

Licença MIT aplicada ao projeto, definindo as permissões de uso, modificação, distribuição e as limitações de responsabilidade.

## `.gitignore`

Define arquivos e diretórios que não devem ser versionados no Git, como dependências, artefatos de teste, pacotes `.tgz`, logs, arquivos temporários, configurações locais de IDE e arquivos de sistema.

## `.npmignore`

Define conteúdo de desenvolvimento que deve permanecer fora do pacote publicado no npm, como testes, metadados do repositório, arquivos locais de ambiente, logs, temporários e artefatos de desenvolvimento.
