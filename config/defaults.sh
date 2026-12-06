# [MODULE TARGET: config/defaults.sh]
# GitFlow terminal design system.
# All tokens are pure $'...' ANSI sequences (zero tput calls, zero subshells),
# so they can be concatenated freely inside buffered render loops.

# ==============================================================================
# 1. BASE ATTRIBUTES
# ==============================================================================
RESET=$'\033[0m'
BOLD=$'\033[1m'
DIM=$'\033[2m'
ITALIC=$'\033[3m'
UNDERLINE=$'\033[4m'

# ==============================================================================
# 2. PALETTE (256-color, tuned for dark terminals; degrades gracefully)
# ==============================================================================
# Brand / primary accent: crisp emerald-cyan.
C_ACCENT=$'\033[38;5;43m'
C_ACCENT_SOFT=$'\033[38;5;79m'
C_ACCENT_DEEP=$'\033[38;5;36m'

# Text hierarchy.
C_TEXT=$'\033[38;5;253m'      # primary text
C_SUBTLE=$'\033[38;5;248m'    # secondary values
C_MUTED=$'\033[38;5;245m'     # descriptions, hints
C_CHROME=$'\033[38;5;240m'    # borders, dividers, tree guides
C_FAINT=$'\033[38;5;238m'     # empty bar cells, inactive connectors

# Semantic change statuses.
C_ADDED=$'\033[38;5;114m'     # A  emerald green
C_MODIFIED=$'\033[38;5;221m'  # M  warm amber
C_DELETED=$'\033[38;5;204m'   # D  coral red
C_RENAMED=$'\033[38;5;141m'   # R  soft violet
C_COPIED=$'\033[38;5;176m'    # C  orchid
C_UNTRACKED=$'\033[38;5;117m' # ?  sky cyan

# Semantic feedback.
C_SUCCESS=$'\033[38;5;78m'
C_WARN=$'\033[38;5;214m'
C_ERROR=$'\033[38;5;203m'
C_INFO=$'\033[38;5;75m'

# Surfaces (keycaps, subtle active row highlight, badges, pills).
BG_KEY=$'\033[48;5;237m'
BG_ROW_ACTIVE=$'\033[48;5;236m'
BG_BADGE=$'\033[48;5;236m'
BG_ACCENT=$'\033[48;5;43m'
FG_ON_ACCENT=$'\033[38;5;16m'

# Legacy names used across modules, remapped onto the refined palette.
RED="$C_ERROR"
GREEN="$C_SUCCESS"
YELLOW="$C_WARN"
BLUE="$C_INFO"
MAGENTA="$C_RENAMED"
CYAN="$C_ACCENT"
WHITE="$C_TEXT"
BG_GRAY="$BG_ROW_ACTIVE"

# Respect https://no-color.org — keep layout, drop color.
if [[ -n "${NO_COLOR:-}" ]]; then
    ITALIC='' UNDERLINE=''
    C_ACCENT='' C_ACCENT_SOFT='' C_ACCENT_DEEP=''
    C_TEXT='' C_SUBTLE='' C_MUTED='' C_CHROME='' C_FAINT=''
    C_ADDED='' C_MODIFIED='' C_DELETED='' C_RENAMED='' C_COPIED='' C_UNTRACKED=''
    C_SUCCESS='' C_WARN='' C_ERROR='' C_INFO=''
    BG_KEY='' BG_ROW_ACTIVE='' BG_BADGE='' BG_ACCENT='' FG_ON_ACCENT=''
    RED='' GREEN='' YELLOW='' BLUE='' MAGENTA='' CYAN='' WHITE='' BG_GRAY=''
fi

# ==============================================================================
# 3. GLYPHS
# ==============================================================================
# Rounded box drawing.
BOX_TL='╭' BOX_TR='╮' BOX_BL='╰' BOX_BR='╯' BOX_H='─' BOX_V='│'
# Tree guides.
TREE_MID='├─' TREE_END='└─' TREE_PIPE='│ ' TREE_GAP='  '
# Status / interaction icons.
ICON_BRAND='◆'
ICON_OK='✓'
ICON_WARN='▲'
ICON_ERR='✗'
ICON_INFO='●'
ICON_STEP_DONE='✓'
ICON_STEP_ACTIVE='●'
ICON_STEP_TODO='○'
ICON_POINTER='❯'
ICON_PROMPT='?'
ICON_SPINNER='⠋'
ICON_ARROW='→'
ICON_DIR_OPEN='▾'
ICON_DIR_CLOSED='▸'
ICON_CHECK_ON='◉'
ICON_CHECK_OFF='○'
ICON_CHECK_PARTIAL='◐'
ICON_BULLET='•'
ICON_ELLIPSIS='…'
ICON_BAR_FULL='█'
ICON_BAR_EMPTY='░'
ICON_LEGEND='■'

# ==============================================================================
# 4. LAYOUT
# ==============================================================================
UI_GUTTER='  '        # left margin applied to every rendered line
UI_MAX_WIDTH=76       # content width cap so lines stay balanced and crisp
UI_MIN_WIDTH=40       # content width floor for tiny terminals

# ==============================================================================
# 5. CURSOR, SCREEN & SYNCHRONIZED OUTPUT
# ==============================================================================
HIDE_CURSOR=$'\033[?25l'
SHOW_CURSOR=$'\033[?25h'
ALT_SCREEN_ON=$'\033[?1049h'
ALT_SCREEN_OFF=$'\033[?1049l'
CURSOR_HOME=$'\033[H'
CLEAR_EOL=$'\033[K'
CLEAR_EOS=$'\033[J'
CLEAR_SCREEN=$'\033[H\033[J'
LINE_WRAP_OFF=$'\033[?7l'
LINE_WRAP_ON=$'\033[?7h'
SYNC_START=$'\033[?2026h'
SYNC_END=$'\033[?2026l'

# ==============================================================================
# RETURN CODES (Enums de Retorno)
# ==============================================================================
# Sucesso e Fluxo
readonly RC_SUCCESS=0
readonly RC_CONTINUE=10        # Indica que o usuário quer iniciar outro ciclo de commit
readonly RC_CLEAN_TREE=11      # Indica que não há alterações para commitar

# Erros Operacionais e de Fluxo
readonly ERR_OPERATIONAL=1     # Erro genérico, falha de comando ou crash
readonly ERR_CANCELLED=2       # Usuário cancelou a operação (ESC / n)
readonly ERR_CONFLICT=3        # Conflito de merge detected
readonly ERR_PUSH_FAILED=4     # O remoto rejeitou o push (ex: branch protegida)
readonly ERR_CLEANUP_BLOCKED=5  # Falha ao deletar branch local/remota
readonly ERR_CLEANUP_PARTIAL=6  # Deletou localmente, mas falhou no remoto
