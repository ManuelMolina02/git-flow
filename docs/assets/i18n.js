/* ==========================================================================
   GitFlow Documentation — Multilingual Dictionary (EN / PT / ES)
   Zero-dependency static i18n payload for GitHub Pages & Vercel
   ========================================================================== */
(function (global) {
  'use strict';

  global.GITFLOW_I18N = {
    en: {
      meta: {
        title: 'GitFlow — Interactive Git TUI & TypeScript AST Engine',
        description:
          'Zero-flicker interactive Git workflow TUI paired with an incremental TypeScript AST Context & Audit Engine.'
      },
      nav: {
        overview: 'Overview',
        engine: 'Engine & Config',
        ariaTabs: 'Documentation sections',
        ariaLang: 'Select language'
      },
      ui: {
        copy: 'Copy',
        copied: 'Copied ✓',
        prevStage: 'Previous stage',
        nextStage: 'Next stage'
      },
      hero: {
        titleHtml:
          'Interactive Git TUI &amp; <span class="gradient-text">TypeScript AST Engine</span>',
        subtitle:
          'A zero-flicker terminal workflow for selective commits and branch orchestration — paired with an incremental TypeScript AST engine for symbol indexing, semantic slicing, and dead code audits.'
      },
      carousel: {
        stage1: '1. Branch',
        stage2: '2. Select',
        stage3: '3. Commit',
        stage4: '4. Push',
        ariaGroup: 'Interactive TUI workflow stages'
      },
      flow: {
        heading: 'How GitFlow Works',
        subtitle:
          'One CLI that adapts automatically: universal Git TUI in any repository, plus TypeScript AST intelligence when tsconfig.json is present.',
        ariaDiagram: 'GitFlow workflow and decision tree diagram',
        nodeRootTitle: 'gitflow',
        nodeRootSub: 'Run in any Git repo',
        nodeTuiBadge: 'UNIVERSAL',
        nodeTuiTitle: 'Interactive Git TUI',
        nodeTuiSteps: 'Branch → Select → Commit → Push → Sync',
        nodeTuiNote: 'Zero-flicker Bash + ANSI · Any language',
        nodeDecisionTitle: 'tsconfig.json detected?',
        nodeDecisionYes: 'Yes',
        nodeGuardTitle: 'Silent Preflight Guard',
        nodeGuardSub: 'In-memory broken-import check on launch',
        nodeAstBadge: 'OPTIONAL AST ENGINE',
        nodeAstTitle: 'Context, Slicing & Audits',
        nodeAstFlow1: 'init → context → --slice',
        nodeAstFlow2: 'audit --analyze-dead-code · recover'
      },
      quickStart: {
        heading: 'Quick Start',
        subtitle: 'Install once globally and launch in any local Git repository.',
        reqLabel: 'Requirements',
        reqTerminal: 'ANSI Terminal',
        installTitle: 'Install & Launch',
        installBadge: 'Universal',
        installDesc:
          'Installs the <code>gitflow</code> CLI globally with the compiled AST engine included.',
        installComment1: '# Install globally via npm',
        installComment2: '# Launch interactive TUI in any repo',
        astTitle: 'Optional AST Context',
        astBadge: 'TS / JS',
        astDesc:
          'Generate config, build incremental symbol maps, and run broken-import or dead-code audits.',
        astComment1: '# Generate context.config.json',
        astComment2: '# Build symbol index & reference graph',
        astComment3: '# Run broken-import & dead-code audit'
      },
      engine: {
        heading: 'AST Engine & Configuration',
        subtitleHtml:
          'TypeScript Compiler API &amp; TypeChecker tooling built directly into <code>gitflow</code> for fast indexing, semantic slicing, and architectural audits.',
        subcommandsTitle: 'CLI Subcommands',
        colCommand: 'Command',
        colPurpose: 'Purpose',
        colOutputs: 'Primary Outputs',
        cmdInitPurposeHtml:
          'Generates a clean <code>context.config.json</code> template in the project root',
        cmdContextPurposeHtml:
          'Runs the incremental symbol index, reference graph, import maps, and audit orchestrator',
        cmdAuditPurposeHtml:
          'Runs AST/TypeChecker broken-import diagnostics (and optional dead-code check)',
        cmdRecoverPurposeHtml:
          'Searches <code>git log -G</code> for lost exported symbols and extracts AST declarations',
        capGuardTitle: 'Automatic Preflight Guard',
        capGuardBadge: 'Zero Disk Writes',
        capGuardDescHtml:
          'Runs an in-memory broken-import check before opening the TUI whenever <code>tsconfig.json</code> is detected.',
        capCacheTitle: 'Incremental SHA-1 Cache',
        capCacheDescHtml:
          'Hashes source files in <code>.gitflow-cache.json</code> to skip unchanged modules, prune deletions, and update <code>reference-graph.json</code>.',
        capSliceTitle: 'Semantic Slicing',
        capSliceDescHtml:
          'Extract exact AST symbol blocks (<code>path::Symbol</code>) for focused LLM context without loading full files.',
        capSliceComment: '# Extract specific AST symbol blocks',
        capDeadTitle: 'Dead Code Analysis',
        capDeadDescHtml:
          'Finds exported symbols with zero dependents while automatically excluding framework entry points and your <code>safeList</code>.',
        capDeadComment: '# Output unused exports report'
      },
      config: {
        heading: 'Configuration',
        subtitleHtml:
          'Customize scanned directories, dependency trees, and dead-code exclusions in <code>context.config.json</code>.',
        refTitle: 'Configuration Reference',
        refSymbolDescHtml:
          'Directories indexed by the SHA-1 incremental AST scanner for <code>symbol-index.json</code> and semantic slicing.',
        refImportDescHtml:
          'Directories scanned to build the domain-grouped <code>importMap.md</code> catalog.',
        refDepDescHtml:
          'Entry <code>pages</code> traced recursively up to <code>maxDepth</code> with cycle protection.',
        refDeadDescHtml:
          'Glob patterns, file paths, or exact <code>path::Symbol</code> entries excluded from dead-code reports.'
      },
      dev: {
        heading: 'Local Development & Release',
        buildDesc: 'Compile TS engine',
        checkDesc: 'Validate Bash syntax',
        testDesc: 'Run TUI smoke suite',
        releaseDesc: 'Check, bump & publish'
      },
      footer: {
        licenseHtml: '<strong>◆ GITFLOW</strong> · Released under the MIT License',
        npm: 'NPM Package',
        github: 'GitHub Repository',
        backToOverview: 'Back to Overview'
      }
    },

    pt: {
      meta: {
        title: 'GitFlow — TUI Interativa para Git & Motor AST TypeScript',
        description:
          'TUI interativa sem flickering para commits seletivos e branches, combinada com um motor AST TypeScript incremental.'
      },
      nav: {
        overview: 'Visão Geral',
        engine: 'Motor & Config',
        ariaTabs: 'Seções da documentação',
        ariaLang: 'Selecionar idioma'
      },
      ui: {
        copy: 'Copiar',
        copied: 'Copiado ✓',
        prevStage: 'Etapa anterior',
        nextStage: 'Próxima etapa'
      },
      hero: {
        titleHtml:
          'TUI Interativa para Git &amp; <span class="gradient-text">Motor AST TypeScript</span>',
        subtitle:
          'Um fluxo de terminal sem flickering para commits seletivos e gestão de branches — combinado com um motor AST TypeScript incremental para indexação, slicing semântico e auditoria de código morto.'
      },
      carousel: {
        stage1: '1. Branch',
        stage2: '2. Selecionar',
        stage3: '3. Commit',
        stage4: '4. Push',
        ariaGroup: 'Etapas interativas da TUI'
      },
      flow: {
        heading: 'Como o GitFlow Funciona',
        subtitle:
          'Uma CLI que se adapta automaticamente: TUI universal para Git em qualquer repositório, mais inteligência AST TypeScript quando tsconfig.json existe.',
        ariaDiagram: 'Diagrama de fluxo e árvore de decisão do GitFlow',
        nodeRootTitle: 'gitflow',
        nodeRootSub: 'Execute em qualquer repo Git',
        nodeTuiBadge: 'UNIVERSAL',
        nodeTuiTitle: 'TUI Interativa para Git',
        nodeTuiSteps: 'Branch → Selecionar → Commit → Push → Sync',
        nodeTuiNote: 'Bash + ANSI sem flickering · Qualquer linguagem',
        nodeDecisionTitle: 'tsconfig.json detectado?',
        nodeDecisionYes: 'Sim',
        nodeGuardTitle: 'Preflight Guard Silencioso',
        nodeGuardSub: 'Checagem em memória de imports quebrados',
        nodeAstBadge: 'MOTOR AST OPCIONAL',
        nodeAstTitle: 'Contexto, Slicing & Auditorias',
        nodeAstFlow1: 'init → context → --slice',
        nodeAstFlow2: 'audit --analyze-dead-code · recover'
      },
      quickStart: {
        heading: 'Início Rápido',
        subtitle: 'Instale globalmente uma vez e execute em qualquer repositório Git local.',
        reqLabel: 'Requisitos',
        reqTerminal: 'Terminal ANSI',
        installTitle: 'Instalar & Executar',
        installBadge: 'Universal',
        installDesc:
          'Instala o comando <code>gitflow</code> globalmente com o motor AST compilado incluso.',
        installComment1: '# Instalar globalmente via npm',
        installComment2: '# Abrir a TUI interativa em qualquer repo',
        astTitle: 'Contexto AST Opcional',
        astBadge: 'TS / JS',
        astDesc:
          'Gere a configuração, crie mapas incrementais de símbolos e audite imports ou código morto.',
        astComment1: '# Gerar context.config.json',
        astComment2: '# Indexar símbolos e grafo de referências',
        astComment3: '# Auditar imports quebrados e código morto'
      },
      engine: {
        heading: 'Motor AST & Configuração',
        subtitleHtml:
          'Ferramentas com TypeScript Compiler API &amp; TypeChecker integradas ao <code>gitflow</code> para indexação rápida, slicing semântico e auditorias de arquitetura.',
        subcommandsTitle: 'Subcomandos da CLI',
        colCommand: 'Comando',
        colPurpose: 'Finalidade',
        colOutputs: 'Saídas Principais',
        cmdInitPurposeHtml:
          'Gera um modelo limpo de <code>context.config.json</code> na raiz do projeto',
        cmdContextPurposeHtml:
          'Executa o índice incremental de símbolos, grafo de referências, mapas de imports e auditorias',
        cmdAuditPurposeHtml:
          'Executa diagnósticos AST/TypeChecker de imports quebrados (e análise opcional de código morto)',
        cmdRecoverPurposeHtml:
          'Busca símbolos exportados perdidos no <code>git log -G</code> e extrai declarações AST',
        capGuardTitle: 'Preflight Guard Automático',
        capGuardBadge: 'Sem Escrita em Disco',
        capGuardDescHtml:
          'Executa uma checagem em memória de imports quebrados antes de abrir a TUI quando <code>tsconfig.json</code> é detectado.',
        capCacheTitle: 'Cache Incremental SHA-1',
        capCacheDescHtml:
          'Calcula hashes em <code>.gitflow-cache.json</code> para pular arquivos inalterados, limpar remoções e atualizar <code>reference-graph.json</code>.',
        capSliceTitle: 'Slicing Semântico',
        capSliceDescHtml:
          'Extrai blocos exatos de símbolos AST (<code>path::Symbol</code>) para contexto de LLMs sem carregar arquivos inteiros.',
        capSliceComment: '# Extrair blocos específicos de símbolos AST',
        capDeadTitle: 'Análise de Código Morto',
        capDeadDescHtml:
          'Detecta símbolos exportados sem dependentes, ignorando automaticamente entry points de frameworks e sua <code>safeList</code>.',
        capDeadComment: '# Gerar relatório de exports não utilizados'
      },
      config: {
        heading: 'Configuração',
        subtitleHtml:
          'Personalize diretórios escaneados, árvores de dependências e exclusões de código morto em <code>context.config.json</code>.',
        refTitle: 'Referência de Configuração',
        refSymbolDescHtml:
          'Diretórios indexados pelo scanner AST incremental SHA-1 para <code>symbol-index.json</code> e slicing semântico.',
        refImportDescHtml:
          'Diretórios escaneados para construir o catálogo <code>importMap.md</code> agrupado por domínio.',
        refDepDescHtml:
          'Páginas de entrada (<code>pages</code>) rastreadas recursivamente até <code>maxDepth</code> com proteção contra ciclos.',
        refDeadDescHtml:
          'Padrões glob, caminhos de arquivo ou entradas exatas <code>path::Symbol</code> excluídas dos relatórios.'
      },
      dev: {
        heading: 'Desenvolvimento Local & Release',
        buildDesc: 'Compilar motor TS',
        checkDesc: 'Validar sintaxe Bash',
        testDesc: 'Rodar testes smoke TUI',
        releaseDesc: 'Validar, versionar e publicar'
      },
      footer: {
        licenseHtml: '<strong>◆ GITFLOW</strong> · Distribuído sob a Licença MIT',
        npm: 'Pacote NPM',
        github: 'Repositório GitHub',
        backToOverview: 'Voltar para Visão Geral'
      }
    },

    es: {
      meta: {
        title: 'GitFlow — TUI Interactiva de Git y Motor AST TypeScript',
        description:
          'TUI interactiva sin parpadeo para commits selectivos y ramas, junto con un motor AST TypeScript incremental.'
      },
      nav: {
        overview: 'Visión General',
        engine: 'Motor & Config',
        ariaTabs: 'Secciones de la documentación',
        ariaLang: 'Seleccionar idioma'
      },
      ui: {
        copy: 'Copiar',
        copied: 'Copiado ✓',
        prevStage: 'Etapa anterior',
        nextStage: 'Siguiente etapa'
      },
      hero: {
        titleHtml:
          'TUI Interactiva de Git y <span class="gradient-text">Motor AST TypeScript</span>',
        subtitle:
          'Un flujo de terminal sin parpadeo para commits selectivos y gestión de ramas — junto a un motor AST TypeScript incremental para indexado de símbolos, slicing semántico y auditoría de código muerto.'
      },
      carousel: {
        stage1: '1. Rama',
        stage2: '2. Seleccionar',
        stage3: '3. Commit',
        stage4: '4. Push',
        ariaGroup: 'Etapas interactivas de la TUI'
      },
      flow: {
        heading: 'Cómo Funciona GitFlow',
        subtitle:
          'Una CLI que se adapta automáticamente: TUI universal de Git en cualquier repositorio, más inteligencia AST TypeScript cuando existe tsconfig.json.',
        ariaDiagram: 'Diagrama de flujo y árbol de decisión de GitFlow',
        nodeRootTitle: 'gitflow',
        nodeRootSub: 'Ejecuta en cualquier repo Git',
        nodeTuiBadge: 'UNIVERSAL',
        nodeTuiTitle: 'TUI Interactiva de Git',
        nodeTuiSteps: 'Rama → Seleccionar → Commit → Push → Sync',
        nodeTuiNote: 'Bash + ANSI sin parpadeo · Cualquier lenguaje',
        nodeDecisionTitle: '¿tsconfig.json detectado?',
        nodeDecisionYes: 'Sí',
        nodeGuardTitle: 'Preflight Guard Silencioso',
        nodeGuardSub: 'Revisión en memoria de imports rotos',
        nodeAstBadge: 'MOTOR AST OPCIONAL',
        nodeAstTitle: 'Contexto, Slicing y Auditorías',
        nodeAstFlow1: 'init → context → --slice',
        nodeAstFlow2: 'audit --analyze-dead-code · recover'
      },
      quickStart: {
        heading: 'Inicio Rápido',
        subtitle: 'Instala globalmente una vez y ejecútalo en cualquier repositorio Git local.',
        reqLabel: 'Requisitos',
        reqTerminal: 'Terminal ANSI',
        installTitle: 'Instalar y Ejecutar',
        installBadge: 'Universal',
        installDesc:
          'Instala el comando <code>gitflow</code> globalmente con el motor AST compilado incluido.',
        installComment1: '# Instalar globalmente vía npm',
        installComment2: '# Iniciar la TUI interactiva en cualquier repo',
        astTitle: 'Contexto AST Opcional',
        astBadge: 'TS / JS',
        astDesc:
          'Genera la configuración, crea mapas incrementales de símbolos y audita imports o código muerto.',
        astComment1: '# Generar context.config.json',
        astComment2: '# Indexar símbolos y grafo de referencias',
        astComment3: '# Auditar imports rotos y código muerto'
      },
      engine: {
        heading: 'Motor AST y Configuración',
        subtitleHtml:
          'Herramientas con TypeScript Compiler API y TypeChecker integradas en <code>gitflow</code> para indexado rápido, slicing semántico y auditorías de arquitectura.',
        subcommandsTitle: 'Subcomandos CLI',
        colCommand: 'Comando',
        colPurpose: 'Propósito',
        colOutputs: 'Salidas Principales',
        cmdInitPurposeHtml:
          'Genera una plantilla limpia de <code>context.config.json</code> en la raíz del proyecto',
        cmdContextPurposeHtml:
          'Ejecuta el índice incremental de símbolos, grafo de referencias, mapas de imports y auditorías',
        cmdAuditPurposeHtml:
          'Ejecuta diagnósticos AST/TypeChecker de imports rotos (y análisis opcional de código muerto)',
        cmdRecoverPurposeHtml:
          'Busca símbolos exportados perdidos en <code>git log -G</code> y extrae declaraciones AST',
        capGuardTitle: 'Preflight Guard Automático',
        capGuardBadge: 'Sin Escritura en Disco',
        capGuardDescHtml:
          'Ejecuta una revisión en memoria de imports rotos antes de abrir la TUI cuando se detecta <code>tsconfig.json</code>.',
        capCacheTitle: 'Caché Incremental SHA-1',
        capCacheDescHtml:
          'Calcula hashes en <code>.gitflow-cache.json</code> para omitir archivos sin cambios, limpiar borrados y actualizar <code>reference-graph.json</code>.',
        capSliceTitle: 'Slicing Semántico',
        capSliceDescHtml:
          'Extrae bloques exactos de símbolos AST (<code>path::Symbol</code>) para contexto de LLMs sin cargar archivos completos.',
        capSliceComment: '# Extraer bloques específicos de símbolos AST',
        capDeadTitle: 'Análisis de Código Muerto',
        capDeadDescHtml:
          'Detecta símbolos exportados sin dependientes, excluyendo automáticamente puntos de entrada de frameworks y tu <code>safeList</code>.',
        capDeadComment: '# Generar reporte de exports sin uso'
      },
      config: {
        heading: 'Configuración',
        subtitleHtml:
          'Personaliza directorios escaneados, árboles de dependencias y exclusiones de código muerto en <code>context.config.json</code>.',
        refTitle: 'Referencia de Configuración',
        refSymbolDescHtml:
          'Directorios indexados por el escáner AST incremental SHA-1 para <code>symbol-index.json</code> y slicing semántico.',
        refImportDescHtml:
          'Directorios escaneados para construir el catálogo <code>importMap.md</code> agrupado por dominio.',
        refDepDescHtml:
          'Páginas de entrada (<code>pages</code>) trazadas recursivamente hasta <code>maxDepth</code> con protección contra ciclos.',
        refDeadDescHtml:
          'Patrones glob, rutas de archivo o entradas exactas <code>path::Symbol</code> excluidas de los reportes.'
      },
      dev: {
        heading: 'Desarrollo Local y Release',
        buildDesc: 'Compilar motor TS',
        checkDesc: 'Validar sintaxis Bash',
        testDesc: 'Ejecutar tests smoke TUI',
        releaseDesc: 'Validar, versionar y publicar'
      },
      footer: {
        licenseHtml: '<strong>◆ GITFLOW</strong> · Publicado bajo la Licencia MIT',
        npm: 'Paquete NPM',
        github: 'Repositorio GitHub',
        backToOverview: 'Volver a Visión General'
      }
    }
  };
})(window);
