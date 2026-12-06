(function () {
  'use strict';

  /* ========================================================================
     1. Interactive Tab System + URL Hash Sync + Animated Indicator
     ======================================================================== */
  var VALID_TABS = ['overview', 'quick-start', 'tui', 'engine', 'config'];
  var tabButtons = Array.prototype.slice.call(document.querySelectorAll('.tab-btn[data-tab]'));
  var tabPanels = Array.prototype.slice.call(document.querySelectorAll('.tab-panel[data-panel]'));
  var tabIndicator = document.getElementById('tab-indicator');

  function positionIndicator(activeBtn) {
    if (!tabIndicator || !activeBtn) return;
    tabIndicator.style.width = activeBtn.offsetWidth + 'px';
    tabIndicator.style.transform = 'translateX(' + activeBtn.offsetLeft + 'px)';
  }

  function activateTab(tabId, updateHash) {
    var target = VALID_TABS.indexOf(tabId) !== -1 ? tabId : 'overview';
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

    if (activeBtn && typeof activeBtn.scrollIntoView === 'function') {
      activeBtn.scrollIntoView({ behavior: 'smooth', inline: 'nearest', block: 'nearest' });
    }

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

  // Cross-links inside page (e.g. "Jump to Quick Start")
  document.addEventListener('click', function (e) {
    var link = e.target.closest('[data-jump-tab]');
    if (!link) return;
    e.preventDefault();
    var tabId = link.getAttribute('data-jump-tab');
    activateTab(tabId, true);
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

  syncFromHash();

  /* ========================================================================
     2. Interactive 4-Step TUI Simulator
     ======================================================================== */
  var simButtons = Array.prototype.slice.call(document.querySelectorAll('.sim-step-btn[data-sim]'));
  var simScreens = Array.prototype.slice.call(document.querySelectorAll('.sim-screen[data-sim-screen]'));
  var simBadge = document.getElementById('sim-stage-badge');
  var simCaption = document.getElementById('sim-stage-caption');

  var SIM_META = {
    branch: {
      badge: 'Stage 1 / 4 · Branch',
      caption: 'Preflight guard runs in-memory before choosing or creating your working branch.'
    },
    select: {
      badge: 'Stage 2 / 4 · Select',
      caption: 'Inspect change distribution and toggle files or directories with zero flicker.'
    },
    commit: {
      badge: 'Stage 3 / 4 · Commit',
      caption: 'Review compact summary, write your commit message, and keep unrelated staged files intact.'
    },
    push: {
      badge: 'Stage 4 / 4 · Push',
      caption: 'Auto-tracks upstream branches and renders a clean framed execution summary.'
    }
  };

  function selectSimStep(stepId) {
    simButtons.forEach(function (btn) {
      var active = btn.getAttribute('data-sim') === stepId;
      btn.classList.toggle('is-active', active);
      btn.setAttribute('aria-pressed', active ? 'true' : 'false');
    });

    simScreens.forEach(function (screen) {
      var active = screen.getAttribute('data-sim-screen') === stepId;
      screen.classList.toggle('is-active', active);
    });

    var meta = SIM_META[stepId];
    if (meta) {
      if (simBadge) simBadge.textContent = meta.badge;
      if (simCaption) simCaption.textContent = meta.caption;
    }
  }

  simButtons.forEach(function (btn) {
    btn.addEventListener('click', function () {
      selectSimStep(btn.getAttribute('data-sim'));
    });
  });

  /* ========================================================================
     3. One-Click Copy Buttons (Clipboard API + file:// Fallback)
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
    var btn = e.target.closest('.copy-btn');
    if (!btn) return;

    var text = btn.getAttribute('data-copy');
    if (!text) {
      var block = btn.closest('.code-block');
      var codeEl = block ? block.querySelector('pre code') : null;
      text = codeEl ? codeEl.textContent : '';
    }
    if (!text) return;

    copyTextToClipboard(text.trim()).then(function () {
      var original = btn.getAttribute('data-label') || btn.textContent;
      if (!btn.getAttribute('data-label')) {
        btn.setAttribute('data-label', original);
      }
      btn.textContent = 'Copied ✓';
      btn.classList.add('is-copied');

      clearTimeout(btn._copyTimer);
      btn._copyTimer = setTimeout(function () {
        btn.textContent = btn.getAttribute('data-label') || 'Copy';
        btn.classList.remove('is-copied');
      }, 1800);
    });
  });

  /* ========================================================================
     4. Keyboard Shortcuts Search & Category Filter (TUI Tab)
     ======================================================================== */
  var searchInput = document.getElementById('shortcut-search');
  var filterPills = Array.prototype.slice.call(document.querySelectorAll('.filter-pill[data-cat]'));
  var shortcutRows = Array.prototype.slice.call(document.querySelectorAll('#shortcuts-tbody tr'));
  var matchCountEl = document.getElementById('shortcut-match-count');
  var emptyStateEl = document.getElementById('shortcuts-empty');
  var activeCategory = 'all';

  function applyShortcutFilter() {
    if (!shortcutRows.length) return;
    var query = (searchInput ? searchInput.value : '').trim().toLowerCase();
    var visible = 0;

    shortcutRows.forEach(function (row) {
      var cat = row.getAttribute('data-category') || '';
      var haystack = (row.getAttribute('data-search') || row.textContent || '').toLowerCase();
      var matchesCat = activeCategory === 'all' || cat === activeCategory;
      var matchesQuery = !query || haystack.indexOf(query) !== -1;
      var show = matchesCat && matchesQuery;
      row.style.display = show ? '' : 'none';
      if (show) visible += 1;
    });

    if (matchCountEl) {
      matchCountEl.textContent = visible + ' / ' + shortcutRows.length + ' shortcuts';
    }
    if (emptyStateEl) {
      emptyStateEl.classList.toggle('is-visible', visible === 0);
    }
  }

  if (searchInput) {
    searchInput.addEventListener('input', applyShortcutFilter);
  }

  filterPills.forEach(function (pill) {
    pill.addEventListener('click', function () {
      activeCategory = pill.getAttribute('data-cat') || 'all';
      filterPills.forEach(function (p) {
        p.classList.toggle('is-active', p === pill);
      });
      applyShortcutFilter();
    });
  });

  applyShortcutFilter();
})();
