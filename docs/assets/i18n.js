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
          'One zero-flicker CLI that adapts automatically: a universal Git TUI for selective commits and branch orchestration in any repo, unlocking TypeScript AST indexing, slicing, and audits whenever tsconfig.json is detected.'
      },
      carousel: {
        stage1: '1. Branch',
        stage2: '2. Select',
        stage3: '3. Commit',
        stage4: '4. Push',
        ariaGroup: 'Interactive TUI workflow stages'
      },
      flow: {
        ariaDiagram: 'GitFlow workflow and decision tree diagram',
        nodeRootTitle: 'gitflow',
        nodeRootSub: 'Run in any Git repo',
        nodeTuiTitle: 'Interactive Git TUI',
        nodeTuiSteps: 'Branch → Select → Commit → Push → Sync',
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
          'Built-in analysis inside <code>gitflow</code> to map your TypeScript project, catch broken imports, and send cleaner context to AI.',
        subcommandsTitle: 'CLI Subcommands',
        colCommand: 'Command',
        colOutputs: 'Primary Outputs',
        cmdInitPurposeHtml:
          'Generates a clean <code>context.config.json</code> template in the project root',
        cmdRevisePurposeHtml:
          'Interactive AST triage TUI with stale-import cleanup, transactional <code>tsc</code> verify &amp; rollback',
        cmdContextPurposeHtml:
          'Runs the incremental symbol index, export usages map (<code>symbol-usages.*</code>), reference graph, import maps, and audit orchestrator',
        cmdAuditPurposeHtml:
          'Runs AST/TypeChecker broken-import diagnostics (and optional dead-code check)',
        cmdRecoverPurposeHtml:
          'Searches <code>git log -G</code> for lost exported symbols and extracts AST declarations',
        capGuardTitle: 'Automatic Preflight Guard',
        capGuardBadge: 'Zero Disk Writes',
        capGuardDescHtml:
          'Before opening the terminal menu, checks in memory for broken imports across your project — without writing any files.',
        capCacheTitle: 'Incremental SHA-1 Cache',
        capCacheDescHtml:
          'Only re-scans files that actually changed (via <code>.gitflow-cache.json</code>), keeping project maps fast even on large codebases.',
        capSliceTitle: 'Semantic Slicing',
        capSliceDescHtml:
          'Extracts only the exact function, class, or type you need (<code>path::Symbol</code>), avoiding sending entire files to an AI.',
        capSliceComment: '# Extract specific AST symbol blocks',
        capDeadTitle: 'Dead Code Detector',
        capDeadDescHtml:
          'Finds exported functions, types, and components nothing uses — automatically skipping framework routes and your <code>safeList</code>.',
        capDeadComment: '# Output unused exports report'
      },
      config: {
        heading: 'Configuration',
        subtitleHtml:
          'Customize scanned directories, dependency trees, and dead-code exclusions in <code>context.config.json</code>.',
        refTitle: 'Configuration Reference',
        refSymbolDescHtml:
          'Folders scanned by GitFlow to index your code and power symbol slicing.',
        refImportDescHtml:
          "Folders scanned to build your project's import catalog (<code>importMap.md</code>).",
        refDepDescHtml:
          'Entry pages (<code>pages</code>) used to trace your dependency tree up to <code>maxDepth</code>.',
        refDeadDescHtml:
          'Folders, files, or symbols (<code>path::Symbol</code>) to exclude from dead-code reports.'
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
          'Uma CLI sem flickering que se adapta automaticamente: TUI universal para Git com commits seletivos e gestão de branches em qualquer repositório, ativando indexação AST TypeScript, slicing e auditorias sempre que tsconfig.json é detectado.'
      },
      carousel: {
        stage1: '1. Branch',
        stage2: '2. Selecionar',
        stage3: '3. Commit',
        stage4: '4. Push',
        ariaGroup: 'Etapas interativas da TUI'
      },
      flow: {
        ariaDiagram: 'Diagrama de fluxo e árvore de decisão do GitFlow',
        nodeRootTitle: 'gitflow',
        nodeRootSub: 'Execute em qualquer repo Git',
        nodeTuiTitle: 'TUI Interativa para Git',
        nodeTuiSteps: 'Branch → Selecionar → Commit → Push → Sync',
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
          'Análises automáticas direto no comando <code>gitflow</code> para mapear seu projeto TypeScript, evitar imports quebrados e enviar menos ruído para a IA.',
        subcommandsTitle: 'Subcomandos da CLI',
        colCommand: 'Comando',
        colOutputs: 'Saídas Principais',
        cmdInitPurposeHtml:
          'Gera um modelo limpo de <code>context.config.json</code> na raiz do projeto',
        cmdRevisePurposeHtml:
          'TUI interativa de triagem AST com co-limpeza de imports obsoletos, verificação <code>tsc</code> transacional e rollback',
        cmdContextPurposeHtml:
          'Executa o índice incremental de símbolos, mapa de uso de exports (<code>symbol-usages.*</code>), grafo de referências, mapas de imports e auditorias',
        cmdAuditPurposeHtml:
          'Executa diagnósticos AST/TypeChecker de imports quebrados (e análise opcional de código morto)',
        cmdRecoverPurposeHtml:
          'Busca símbolos exportados perdidos no <code>git log -G</code> e extrai declarações AST',
        capGuardTitle: 'Preflight Guard Automático',
        capGuardBadge: 'Sem Escrita em Disco',
        capGuardDescHtml:
          'Antes de abrir o menu no terminal, checa na memória se há algum import quebrado no projeto — sem criar nenhum arquivo.',
        capCacheTitle: 'Cache Incremental SHA-1',
        capCacheDescHtml:
          'Só reanalisa os arquivos que realmente mudaram (usando <code>.gitflow-cache.json</code>), mantendo o mapa do projeto rápido mesmo em bases grandes.',
        capSliceTitle: 'Extração Cirúrgica (Slicing)',
        capSliceDescHtml:
          'Recorta apenas a função, classe ou tipo exato que você precisa (<code>path::Symbol</code>), sem precisar mandar arquivos inteiros para a IA.',
        capSliceComment: '# Extrair blocos específicos de símbolos AST',
        capDeadTitle: 'Detector de Código Morto',
        capDeadDescHtml:
          'Encontra funções, tipos e componentes exportados que ninguém usa no projeto — ignorando rotas e exceções da sua <code>safeList</code>.',
        capDeadComment: '# Gerar relatório de exports não utilizados'
      },
      config: {
        heading: 'Configuração',
        subtitleHtml:
          'Personalize diretórios escaneados, árvores de dependências e exclusões de código morto em <code>context.config.json</code>.',
        refTitle: 'Referência de Configuração',
        refSymbolDescHtml:
          'Pastas que o GitFlow varre para mapear seu código e alimentar o recorte de funções.',
        refImportDescHtml:
          'Pastas analisadas para montar o catálogo de importações (<code>importMap.md</code>).',
        refDepDescHtml:
          'Páginas iniciais (<code>pages</code>) usadas para traçar a árvore de dependências até o limite <code>maxDepth</code>.',
        refDeadDescHtml:
          'Pastas, arquivos ou símbolos (<code>path::Symbol</code>) que não devem aparecer no alerta de código morto.'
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
          'Una CLI sin parpadeo que se adapta automáticamente: TUI universal de Git para commits selectivos y gestión de ramas en cualquier repositorio, activando indexado AST TypeScript, slicing y auditorías cuando se detecta tsconfig.json.'
      },
      carousel: {
        stage1: '1. Rama',
        stage2: '2. Seleccionar',
        stage3: '3. Commit',
        stage4: '4. Push',
        ariaGroup: 'Etapas interactivas de la TUI'
      },
      flow: {
        ariaDiagram: 'Diagrama de flujo y árbol de decisión de GitFlow',
        nodeRootTitle: 'gitflow',
        nodeRootSub: 'Ejecuta en cualquier repo Git',
        nodeTuiTitle: 'TUI Interactiva de Git',
        nodeTuiSteps: 'Rama → Seleccionar → Commit → Push → Sync',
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
          'Análisis automáticos dentro de <code>gitflow</code> para mapear tu proyecto TypeScript, evitar imports rotos y enviar contexto limpio a la IA.',
        subcommandsTitle: 'Subcomandos CLI',
        colCommand: 'Comando',
        colOutputs: 'Salidas Principales',
        cmdInitPurposeHtml:
          'Genera una plantilla limpia de <code>context.config.json</code> en la raíz del proyecto',
        cmdRevisePurposeHtml:
          'TUI interactiva de triaje AST con limpieza de imports obsoletos, verificación <code>tsc</code> transaccional y rollback',
        cmdContextPurposeHtml:
          'Ejecuta el índice incremental de símbolos, mapa de uso de exports (<code>symbol-usages.*</code>), grafo de referencias, mapas de imports y auditorías',
        cmdAuditPurposeHtml:
          'Ejecuta diagnósticos AST/TypeChecker de imports rotos (y análisis opcional de código muerto)',
        cmdRecoverPurposeHtml:
          'Busca símbolos exportados perdidos en <code>git log -G</code> y extrae declaraciones AST',
        capGuardTitle: 'Preflight Guard Automático',
        capGuardBadge: 'Sin Escritura en Disco',
        capGuardDescHtml:
          'Antes de abrir el menú en la terminal, revisa en memoria si hay imports rotos en el proyecto — sin crear archivos.',
        capCacheTitle: 'Caché Incremental SHA-1',
        capCacheDescHtml:
          'Solo reanaliza los archivos que cambiaron (vía <code>.gitflow-cache.json</code>), manteniendo el mapa del proyecto rápido incluso en repos grandes.',
        capSliceTitle: 'Extracción Quirúrgica (Slicing)',
        capSliceDescHtml:
          'Extrae solo la función, clase o tipo exacto que necesitas (<code>path::Symbol</code>), evitando enviar archivos enteros a la IA.',
        capSliceComment: '# Extraer bloques específicos de símbolos AST',
        capDeadTitle: 'Detector de Código Muerto',
        capDeadDescHtml:
          'Detecta funciones, tipos y componentes exportados sin uso — ignorando rutas de frameworks y tu <code>safeList</code>.',
        capDeadComment: '# Generar reporte de exports sin uso'
      },
      config: {
        heading: 'Configuración',
        subtitleHtml:
          'Personaliza directorios escaneados, árboles de dependencias y exclusiones de código muerto en <code>context.config.json</code>.',
        refTitle: 'Referencia de Configuración',
        refSymbolDescHtml:
          'Carpetas que GitFlow escanea para indexar tu código y habilitar el recorte de símbolos.',
        refImportDescHtml:
          'Carpetas escaneadas para generar el catálogo de imports (<code>importMap.md</code>).',
        refDepDescHtml:
          'Páginas iniciales (<code>pages</code>) para trazar el árbol de dependencias hasta <code>maxDepth</code>.',
        refDeadDescHtml:
          'Carpetas, archivos o símbolos (<code>path::Symbol</code>) excluidos de los reportes de código muerto.'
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
