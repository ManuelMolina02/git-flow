(function () {
  'use strict';

  var STORAGE_KEY = 'gitflow_docs_lang';
  var SUPPORTED_LANGS = ['en', 'pt', 'es'];
  var DICT = window.GITFLOW_I18N || {};
  var currentLang = 'en';

  /* ========================== ==============================================
     1. Helpers for Nested i18n Key Resolution & Safe Storage
     ======================================================================== */
  function getByPath(obj, path) {
    if (!obj || !path) return undefined;
    var parts = path.split('.');
    var cur = obj;
    for (var i = 0; i < parts.length; i += 1) {
      if (cur == null || typeof cur !== 'object') return undefined;
      cur = cur[parts[i]];
    }
    return cur;
  }

  function t(key) {
    var val = getByPath(DICT[currentLang], key);
    if (val !== undefined) return val;
    var fallback = getByPath(DICT.en, key);
    return fallback !== undefined ? fallback : '';
  }

  function readSavedLang() {
    try {
      var saved = window.localStorage.getItem(STORAGE_KEY);
      if (saved && SUPPORTED_LANGS.indexOf(saved) !== -1) return saved;
    } catch (_) {
      // Ignore storage restrictions
    }
    return null;
  }

  function saveLang(lang) {
    try {
      window.localStorage.setItem(STORAGE_KEY, lang);
    } catch (_) {
      // Ignore storage restrictions
    }
  }

  function detectInitialLang() {
    var saved = readSavedLang();
    if (saved) return saved;

    var navLang = (
      (navigator.languages && navigator.languages[0]) ||
      navigator.language ||
      'en'
    ).toLowerCase();

    if (navLang.indexOf('pt') === 0) return 'pt';
    if (navLang.indexOf('es') === 0) return 'es';
    return 'en';
  }

  /* ========================================================================
     2. Interactive 2-Tab System + URL Hash Sync + Animated Indicator
     ======================================================================== */
  var VALID_TABS = ['overview', 'engine'];
  var LEGACY_TAB_MAP = {
    'quick-start': 'overview',
    tui: 'overview',
    config: 'engine'
  };
  var tabButtons = Array.prototype.slice.call(document.querySelectorAll('.tab-btn[data-tab]'));
  var tabPanels = Array.prototype.slice.call(document.querySelectorAll('.tab-panel[data-panel]'));
  var tabIndicator = document.getElementById('tab-indicator');

  function positionIndicator(activeBtn) {
    if (!tabIndicator || !activeBtn) return;
    tabIndicator.style.width = activeBtn.offsetWidth + 'px';
    tabIndicator.style.transform = 'translateX(' + activeBtn.offsetLeft + 'px)';
  }

  function resolveTab(rawId) {
    if (VALID_TABS.indexOf(rawId) !== -1) return rawId;
    if (LEGACY_TAB_MAP[rawId]) return LEGACY_TAB_MAP[rawId];
    return 'overview';
  }

  function activateTab(tabId, updateHash) {
    var target = resolveTab(tabId);
    var activeBtn = null;

    tabButtons.forEach(function (btn) {
      var isMatch = btn.getAttribute('data-tab') === target;
      btn.setAttribute('aria-selected', isMatch ? 'true' : 'false');
      btn.setAttribute('tabindex', isMatch ? '0' : '-1');
      if (isMatch) activeBtn = btn;
    });

    tabPanels.forEach(function (panel) {
      var isMatch = panel.getAttribute('data-panel') === target;
      panel.classList.toggle('is-active', isMatch);
      panel.hidden = !isMatch;
    });

    positionIndicator(activeBtn);

    if (updateHash) {
      var nextHash = '#' + target;
      if (window.location.hash !== nextHash) {
        if (window.history && typeof window.history.pushState === 'function') {
          window.history.pushState(null, '', nextHash);
        } else {
          window.location.hash = nextHash;
        }
      }
    }
  }

  tabButtons.forEach(function (btn) {
    btn.addEventListener('click', function () {
      activateTab(btn.getAttribute('data-tab'), true);
    });

    btn.addEventListener('keydown', function (e) {
      var idx = tabButtons.indexOf(btn);
      if (e.key === 'ArrowRight') {
        e.preventDefault();
        var next = tabButtons[(idx + 1) % tabButtons.length];
        next.focus();
        activateTab(next.getAttribute('data-tab'), true);
      } else if (e.key === 'ArrowLeft') {
        e.preventDefault();
        var prev = tabButtons[(idx - 1 + tabButtons.length) % tabButtons.length];
        prev.focus();
        activateTab(prev.getAttribute('data-tab'), true);
      }
    });
  });

  document.addEventListener('click', function (e) {
    var link = e.target.closest('[data-jump-tab]');
    if (!link) return;
    e.preventDefault();
    activateTab(link.getAttribute('data-jump-tab'), true);
    window.scrollTo({ top: 0, behavior: 'smooth' });
  });

  function syncFromHash() {
    var raw = (window.location.hash || '').replace(/^#/, '').trim();
    activateTab(raw || 'overview', false);
  }

  window.addEventListener('hashchange', syncFromHash);
  window.addEventListener('resize', function () {
    var current = document.querySelector('.tab-btn[aria-selected="true"]');
    positionIndicator(current);
  });

  /* ========================================================================
     3. Zero-Reload Multilingual Engine (EN | PT | ES)
     ======================================================================== */
  var langButtons = Array.prototype.slice.call(document.querySelectorAll('.lang-btn[data-lang]'));

  function applyLanguage(lang, persist) {
    var target = SUPPORTED_LANGS.indexOf(lang) !== -1 ? lang : 'en';
    currentLang = target;
    document.documentElement.lang = target;

    if (persist) {
      saveLang(target);
    }

    var title = t('meta.title');
    if (title) document.title = title;

    var descMeta = document.querySelector('meta[name="description"]');
    var desc = t('meta.description');
    if (descMeta && desc) descMeta.setAttribute('content', desc);

    var textNodes = document.querySelectorAll('[data-i18n]');
    for (var i = 0; i < textNodes.length; i += 1) {
      var el = textNodes[i];
      var key = el.getAttribute('data-i18n');
      var value = t(key);
      if (value) el.textContent = value;
    }

    var htmlNodes = document.querySelectorAll('[data-i18n-html]');
    for (var j = 0; j < htmlNodes.length; j += 1) {
      var htmlEl = htmlNodes[j];
      var htmlKey = htmlEl.getAttribute('data-i18n-html');
      var htmlVal = t(htmlKey);
      if (htmlVal) htmlEl.innerHTML = htmlVal;
    }

    var ariaNodes = document.querySelectorAll('[data-i18n-aria]');
    for (var k = 0; k < ariaNodes.length; k += 1) {
      var ariaEl = ariaNodes[k];
      var ariaKey = ariaEl.getAttribute('data-i18n-aria');
      var ariaVal = t(ariaKey);
      if (ariaVal) ariaEl.setAttribute('aria-label', ariaVal);
    }

    langButtons.forEach(function (btn) {
      var active = btn.getAttribute('data-lang') === target;
      btn.classList.toggle('is-active', active);
      btn.setAttribute('aria-pressed', active ? 'true' : 'false');
    });

    // Reposition active tab indicator after translated label widths update
    var currentTab = document.querySelector('.tab-btn[aria-selected="true"]');
    positionIndicator(currentTab);
  }

  langButtons.forEach(function (btn) {
    btn.addEventListener('click', function () {
      applyLanguage(btn.getAttribute('data-lang'), true);
    });
  });

  /* ========================================================================
     4. 4-Stage Step-by-Step TUI Carousel
     ======================================================================== */
  var STAGES = ['branch', 'select', 'commit', 'push'];
  var currentStageIndex = 0;
  var simButtons = Array.prototype.slice.call(document.querySelectorAll('.sim-step-btn[data-sim]'));
  var simScreens = Array.prototype.slice.call(document.querySelectorAll('.sim-screen[data-sim-screen]'));
  var navButtons = Array.prototype.slice.call(document.querySelectorAll('.carousel-nav-btn[data-carousel-dir]'));

  function selectStageByIndex(index) {
    var safeIdx = ((index % STAGES.length) + STAGES.length) % STAGES.length;
    currentStageIndex = safeIdx;
    var stepId = STAGES[safeIdx];

    simButtons.forEach(function (btn) {
      var active = btn.getAttribute('data-sim') === stepId;
      btn.classList.toggle('is-active', active);
      btn.setAttribute('aria-pressed', active ? 'true' : 'false');
    });

    simScreens.forEach(function (screen) {
      var active = screen.getAttribute('data-sim-screen') === stepId;
      screen.classList.toggle('is-active', active);
    });
  }

  simButtons.forEach(function (btn) {
    btn.addEventListener('click', function () {
      var idx = STAGES.indexOf(btn.getAttribute('data-sim'));
      if (idx !== -1) selectStageByIndex(idx);
    });
  });

  navButtons.forEach(function (btn) {
    btn.addEventListener('click', function () {
      var dir = parseInt(btn.getAttribute('data-carousel-dir'), 10) || 1;
      selectStageByIndex(currentStageIndex + dir);
    });
  });

  /* ========================================================================
     5. One-Click Copy Buttons (Clipboard API + file:// Fallback)
     ======================================================================== */
  function copyTextToClipboard(text) {
    if (navigator.clipboard && typeof navigator.clipboard.writeText === 'function') {
      return navigator.clipboard.writeText(text).catch(function () {
        return legacyCopy(text);
      });
    }
    return Promise.resolve(legacyCopy(text));
  }

  function legacyCopy(text) {
    var textarea = document.createElement('textarea');
    textarea.value = text;
    textarea.setAttribute('readonly', '');
    textarea.style.position = 'fixed';
    textarea.style.opacity = '0';
    document.body.appendChild(textarea);
    textarea.select();
    try {
      document.execCommand('copy');
    } finally {
      document.body.removeChild(textarea);
    }
  }

  document.addEventListener('click', function (e) {
    var btn = e.target.closest('.copy-btn, .dev-chip[data-copy]');
    if (!btn) return;

    var text = btn.getAttribute('data-copy');
    if (!text) {
      var block = btn.closest('.code-block');
      var codeEl = block ? block.querySelector('pre code') : null;
      text = codeEl ? codeEl.textContent : '';
    }
    if (!text) return;

    var labelEl = btn.classList.contains('dev-chip')
      ? btn.querySelector('.dev-copy-hint')
      : btn;

    copyTextToClipboard(text.trim()).then(function () {
      if (labelEl) labelEl.textContent = t('ui.copied') || 'Copied ✓';
      btn.classList.add('is-copied');

      clearTimeout(btn._copyTimer);
      btn._copyTimer = setTimeout(function () {
        if (labelEl) labelEl.textContent = t('ui.copy') || 'Copy';
        btn.classList.remove('is-copied');
      }, 1800);
    });
  });

  /* ========================================================================
     6. Initialize State
     ======================================================================== */
  syncFromHash();
  applyLanguage(detectInitialLang(), false);
  selectStageByIndex(0);
})();
