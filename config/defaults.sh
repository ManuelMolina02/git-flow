# [MODULE TARGET: config/defaults.sh]
# Shared visual/default tokens used by the CLI.
# ---------- Colors ----------
RESET='\033[0m'
BOLD='\033[1m'
DIM='\033[2m'

RED='\033[31m'
GREEN='\033[32m'
YELLOW='\033[33m'
BLUE='\033[34m'
MAGENTA='\033[35m'
CYAN='\033[36m'
WHITE='\033[37m'

BG_GRAY='\033[100m'

HIDE_CURSOR='\033[?25l'
SHOW_CURSOR='\033[?25h'
ALT_SCREEN_ON='\033[?1049h'
ALT_SCREEN_OFF='\033[?1049l'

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
readonly ERR_CONFLICT=3        # Conflito de merge detectCted
readonly ERR_PUSH_FAILED=4     # O remoto rejeitou o push (ex: branch protegida)
readonly ERR_CLEANUP_BLOCKED=5  # Falha ao deletar branch local/remota
readonly ERR_CLEANUP_PARTIAL=6  # Deletou localmente, mas falhou no remoto