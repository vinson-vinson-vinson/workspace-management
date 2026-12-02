# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/common.sh — shared helpers for the `workspaces` CLI.
#
# Sourced by the `workspaces` dispatcher (and thus by every subcommand). Not
# executable on its own. Relies on $WSM_HOME (the real dir of the dispatcher)
# being set before it is sourced.
# -----------------------------------------------------------------------------

WSM_VERSION="2.27.0"

# Sudoers drop-in installed by `ws trust` (NOPASSWD for the exact nginx
# commands `ws serve` runs). Shared: trust writes it, serve checks for it.
WSM_SUDOERS_FILE="/etc/sudoers.d/workspace-management"

# ------------------------------- colors -------------------------------------
# Only emit ANSI when stdout is a terminal; piped/redirected output stays clean.
if [[ -t 1 ]]; then
  C_RESET=$'\033[0m'; C_BOLD=$'\033[1m'; C_DIM=$'\033[2m'
  C_RED=$'\033[31m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'
  C_BLUE=$'\033[34m'; C_MAGENTA=$'\033[35m'; C_CYAN=$'\033[36m'
  TTY=true
else
  C_RESET=""; C_BOLD=""; C_DIM=""
  C_RED=""; C_GREEN=""; C_YELLOW=""; C_BLUE=""; C_MAGENTA=""; C_CYAN=""
  TTY=false
fi

# ---------------------------- brand gradient --------------------------------
# The wordmark fade (vaporwave: pink -> sky) from `ws help`. Shared here so the
# banner and `ws serve`'s summary box use one accent.
WSM_GRAD_R1=255; WSM_GRAD_G1=113; WSM_GRAD_B1=206     # pink
WSM_GRAD_R2=1;   WSM_GRAD_G2=205; WSM_GRAD_B2=254     # sky

# Optional multi-stop override: when these parallel arrays hold >=2 colors,
# ws_grad fades THROUGH them (stop0 -> stop1 -> …) instead of the pink->sky
# pair above. Empty by default; `ws list` fills them from the last 3 commits.
WSM_GRAD_STOPS_R=(); WSM_GRAD_STOPS_G=(); WSM_GRAD_STOPS_B=()

# Per-char slicing of multibyte glyphs only works in a UTF-8 locale — under a
# byte-oriented one (LC_ALL=C) ${#} counts bytes and we'd cut a glyph in half.
# Probe with a single box-drawing char: 1 = char-wise, 3 = byte-wise.
_WS_UTF8_PROBE='─'
if [[ ${#_WS_UTF8_PROBE} -eq 1 ]]; then WS_UTF8=true; else WS_UTF8=false; fi

if "$TTY"; then
  WSM_GRAD_START=$'\033[1;38;2;255;113;206m'
  WSM_GRAD_END=$'\033[1;38;2;1;205;254m'
else
  WSM_GRAD_START=""; WSM_GRAD_END=""
fi

# Echo $1 with the brand fade interpolated per character across a ramp of $2
# columns (default: the text's own width). No indent, no trailing newline.
# Prints plain text when stdout isn't a TTY or the locale is byte-oriented.
ws_grad() {
  local text="$1"
  local ramp="${2:-${#text}}"
  local n=${#text} i t r g b
  if ! "$TTY" || ! "$WS_UTF8"; then printf '%s' "$text"; return; fi
  (( ramp < 2 )) && ramp=2
  local stops=${#WSM_GRAD_STOPS_R[@]} pos seg rem nxt
  for ((i = 0; i < n; i++)); do
    t=$i; (( t > ramp - 1 )) && t=$(( ramp - 1 ))
    if (( stops >= 2 )); then
      # Fade THROUGH the stop colors: map t (0..ramp-1) onto 0..stops-1 and
      # blend the two nearest stops (same math as the commit-dot ribbon).
      pos=$(( t * (stops - 1) ))
      seg=$(( pos / (ramp - 1) ))
      rem=$(( pos - seg * (ramp - 1) ))
      nxt=$(( seg + 1 )); (( nxt > stops - 1 )) && nxt=$(( stops - 1 ))
      r=$(( WSM_GRAD_STOPS_R[seg] + (WSM_GRAD_STOPS_R[nxt] - WSM_GRAD_STOPS_R[seg]) * rem / (ramp - 1) ))
      g=$(( WSM_GRAD_STOPS_G[seg] + (WSM_GRAD_STOPS_G[nxt] - WSM_GRAD_STOPS_G[seg]) * rem / (ramp - 1) ))
      b=$(( WSM_GRAD_STOPS_B[seg] + (WSM_GRAD_STOPS_B[nxt] - WSM_GRAD_STOPS_B[seg]) * rem / (ramp - 1) ))
    else
      r=$(( WSM_GRAD_R1 + (WSM_GRAD_R2 - WSM_GRAD_R1) * t / (ramp - 1) ))
      g=$(( WSM_GRAD_G1 + (WSM_GRAD_G2 - WSM_GRAD_G1) * t / (ramp - 1) ))
      b=$(( WSM_GRAD_B1 + (WSM_GRAD_B2 - WSM_GRAD_B1) * t / (ramp - 1) ))
    fi
    printf '\033[1;38;2;%d;%d;%dm%s' "$r" "$g" "$b" "${text:i:1}"
  done
  printf '%s' "$C_RESET"
}

# ------------------------ configurable gradient source ----------------------
# Fill the gradient stops (WSM_GRAD_STOPS_*) from the CURRENT workspaces' accent
# colors — the same #rrggbb `ws list` swatches each row — in list order. Needs
# >=2 colored workspaces; otherwise the stops stay empty and ws_grad falls back
# to the default pink→sky.
_ws_load_workspace_gradient() {
  "$TTY" || return 0
  local slugs=() s hex
  while IFS= read -r s; do slugs+=("$s"); done < <(workspace_slugs)
  WSM_GRAD_STOPS_R=(); WSM_GRAD_STOPS_G=(); WSM_GRAD_STOPS_B=()
  for s in ${slugs[@]+"${slugs[@]}"}; do
    hex="$(_ws_color "$s")"; hex="${hex#\#}"
    [[ ${#hex} -eq 6 ]] || continue
    WSM_GRAD_STOPS_R+=($((16#${hex:0:2})))
    WSM_GRAD_STOPS_G+=($((16#${hex:2:2})))
    WSM_GRAD_STOPS_B+=($((16#${hex:4:2})))
  done
  (( ${#WSM_GRAD_STOPS_R[@]} >= 2 )) || { WSM_GRAD_STOPS_R=(); WSM_GRAD_STOPS_G=(); WSM_GRAD_STOPS_B=(); }
}

# Same stops, but from the tool's last 3 commits (oldest→newest), so the fade
# shifts as new commits land.
_ws_load_commit_gradient() {
  "$TTY" || return 0
  git -C "$WSM_HOME" rev-parse --git-dir >/dev/null 2>&1 || return 0
  local hashes=() h hex
  while IFS= read -r h; do hashes+=("$h"); done \
    < <(git -C "$WSM_HOME" log -3 --reverse --format='%H' 2>/dev/null)
  (( ${#hashes[@]} >= 2 )) || return 0
  WSM_GRAD_STOPS_R=(); WSM_GRAD_STOPS_G=(); WSM_GRAD_STOPS_B=()
  for h in "${hashes[@]}"; do
    hex="${h:0:6}"
    WSM_GRAD_STOPS_R+=($((16#${hex:0:2})))
    WSM_GRAD_STOPS_G+=($((16#${hex:2:2})))
    WSM_GRAD_STOPS_B+=($((16#${hex:4:2})))
  done
}

# Point ws_grad at the source chosen by WS_BANNER_COLORS, for any gradient.
# static leaves the stops empty, so ws_grad uses the default pink→sky.
ws_load_banner_gradient() {
  case "$WS_BANNER_COLORS" in
    ws-colors)                       _ws_load_workspace_gradient ;;
    recent-commits|"recent commits") _ws_load_commit_gradient ;;
    static)                          : ;;
    *) vlog "Unknown WS_BANNER_COLORS='$WS_BANNER_COLORS' — using static." ;;
  esac
}

# Truecolor SGR for a #rrggbb accent, or nothing (non-TTY / bad hex). The raw
# escape, so callers can wrap any text — e.g. a section bar — in the colour.
_accent_seq() {
  local hex="${1#\#}"
  [[ ${#hex} -eq 6 ]] || return 0
  "$TTY" || return 0
  printf '\033[38;2;%d;%d;%dm' "$((16#${hex:0:2}))" "$((16#${hex:2:2}))" "$((16#${hex:4:2}))"
}

# A filled circle in a workspace's accent colour (from its #rrggbb), or nothing.
_ws_swatch() {
  local seq; seq="$(_accent_seq "$1")"
  [[ -n "$seq" ]] || return 0
  printf '%s●%s' "$seq" "$C_RESET"
}

# Echo char $1 repeated $2 times (bash-3.2 safe).
ws_rule() {
  local ch="$1" n="$2" i out=""
  for ((i = 0; i < n; i++)); do out+="$ch"; done
  printf '%s' "$out"
}

# ---------------------------- wordmark banner --------------------------------
# "WORKSPACES" in the Calvin S box-drawing font (3 rows, 3 cols per glyph).
# The tool goes by the command's own name; the repo keeps its longer one.
# Shown by `ws help` and above the `ws list` table.
_WSM_L1='╦ ╦╔═╗╦═╗╦╔═╔═╗╔═╗╔═╗╔═╗╔═╗╔═╗'
_WSM_L2='║║║║ ║╠╦╝╠╩╗╚═╗╠═╝╠═╣║  ╠═ ╚═╗'
_WSM_L3='╚╩╝╚═╝╩╚═╩ ╩╚═╝╩  ╩ ╩╚═╝╚═╝╚═╝'

_WSM_RAMP=30

# Print the WORKSPACES wordmark. Optional $1: left indent (default 2).
# Optional $2: total width — when wider than the wordmark, a racing stripe of
# '═' flanks the middle row on both sides: it starts/ends halfway between the
# outer edge and the mark and runs up to the mark, and the pink->sky fade
# spans the WHOLE width (wordmark included) so stripe and mark read as one.
wsm_banner() {
  local indent="${1:-2}" width="${2:-$_WSM_RAMP}" l pad
  pad="$(ws_rule ' ' "$indent")"
  # Flank widths (2-space gap on both sides of the mark); the right one takes
  # the integer-division remainder so the row always fills exactly $width.
  local flank=$(( (width - _WSM_RAMP) / 2 - 2 ))
  if (( flank < 4 )); then
    printf '\n'
    for l in "$_WSM_L1" "$_WSM_L2" "$_WSM_L3"; do
      printf '%s%s\n' "$pad" "$(ws_grad "$l" "$_WSM_RAMP")"
    done
    return 0
  fi
  local flank_r=$((width - _WSM_RAMP - 4 - flank))
  # Inner half of each flank: from the halfway point up to the mark.
  local stripe_l=$((flank / 2)) stripe_r=$((flank_r / 2))
  local row1 row2 row3
  row1="$(ws_rule ' ' "$flank")  ${_WSM_L1}"
  row2="$(ws_rule ' ' $((flank - stripe_l)))$(ws_rule '═' "$stripe_l")  ${_WSM_L2}  $(ws_rule '═' "$stripe_r")"
  row3="$(ws_rule ' ' "$flank")  ${_WSM_L3}"
  printf '\n'
  for l in "$row1" "$row2" "$row3"; do
    printf '%s%s\n' "$pad" "$(ws_grad "$l" "$width")"
  done
}

# ------------------------------- logging ------------------------------------
# The dispatcher sets LOG_PREFIX to the running subcommand, so messages read
# like "[serve] …" / "[create] …".
LOG_PREFIX="ws"
log()  { printf '[%s] %s\n' "$LOG_PREFIX" "$*"; }
# A completed milestone: green check, no [prefix] noise.
ok()   { printf '  %s✓%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
# Step detail: shown only under -v. A normal run prints just the milestone
# checks. (`return 0` keeps a false VERBOSE from surfacing as a non-zero status
# under `set -e`.)
vlog() { "$VERBOSE" && log "$@"; return 0; }
err()  { printf '[%s] ERROR: %s\n' "$LOG_PREFIX" "$*" >&2; }
warn() { printf '[%s] WARN: %s\n' "$LOG_PREFIX" "$*" >&2; }

# ------------------------------- hooks --------------------------------------
# Run every executable file in $WSM_HOOKS_DIR/<event>/ (lexical order) to let
# you splice machine-specific steps into a command's lifecycle — e.g. a
# `pre-remove` hook that archives docs before `ws remove` tears a workspace
# down. The dir is gitignored (like config.sh); the repo ships templates under
# hooks.example/. Callers export the context the hooks need (WS_SLUG, the
# worktree paths, …) beforehand. Returns non-zero if any hook fails, so a
# caller can abort; under --dry-run it only lists what would run.
run_hooks() {
  local event="$1" dir hook name rc=0 hrc
  dir="$WSM_HOOKS_DIR/$event"
  [[ -d "$dir" ]] || return 0
  export WSM_HOME                                 # so hooks can reach lib/
  for hook in "$dir"/*; do
    [[ -f "$hook" && -x "$hook" ]] || continue    # skip non-exec files (READMEs)
    name="${hook##*/}"
    if "${DRY_RUN:-false}"; then
      printf '[dry-run] run %s hook: %s\n' "$event" "$hook"
      continue
    fi
    # Spinner + ✓ like every other step. The hook's own stdout is hidden on
    # success (run_quiet shows it under -v, and on failure where it's the error).
    spin "$event hook: $name"
    hrc=0; run_quiet "$hook" || hrc=$?
    if (( hrc == 0 )); then
      spin_ok "$event hook: $name"
    else
      spin_stop
      warn "$event hook failed (exit $hrc): $hook"
      rc=1
    fi
  done
  return $rc
}

# ------------------------------- spinner ------------------------------------
# Shows "<spinner> doing the thing" while a step runs, then replaces that line
# in place with the "✓ thing done" check. Usage:
#
#     spin "removing worktrees"
#     ...work...
#     spin_ok "worktrees removed"        # clears the spinner, prints the check
#
# Deliberately inert unless stdout is a TTY: piped output would otherwise fill
# with \r frames. Also inert under -v, where step narration prints freely and
# would shred a single redrawn line. In both cases spin_ok still prints its ✓,
# so callers need no branching.
if "$WS_UTF8"; then
  _WS_SPIN_FRAMES=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
else
  _WS_SPIN_FRAMES=('|' '/' '-' '\')
fi
_WS_SPIN_PID=""

_ws_spin_active() { "$TTY" && ! "$VERBOSE" && ! "$DRY_RUN"; }

spin() {
  _WS_SPIN_MSG="$1"
  _ws_spin_active || return 0
  spin_stop                      # never leave two spinners racing one line
  printf '\033[?25l'             # hide cursor; restored by spin_stop
  (
    local i=0 n=${#_WS_SPIN_FRAMES[@]}
    while :; do
      printf '\r\033[2K  %s%s%s %s' \
        "$C_CYAN" "${_WS_SPIN_FRAMES[i % n]}" "$C_RESET" "$_WS_SPIN_MSG"
      i=$((i + 1))
      sleep 0.08
    done
  ) &
  _WS_SPIN_PID=$!
}

# Kill the spinner and wipe its line. Safe to call when none is running, so
# error paths can call it unconditionally before printing.
spin_stop() {
  [[ -n "$_WS_SPIN_PID" ]] || return 0
  # `|| true` on both: if the spinner already exited, kill/wait return non-zero
  # and `set -e` would abort the caller mid-step — with the cursor still hidden.
  kill "$_WS_SPIN_PID" 2>/dev/null || true
  wait "$_WS_SPIN_PID" 2>/dev/null || true
  _WS_SPIN_PID=""
  printf '\r\033[2K\033[?25h'    # clear line, show cursor
  return 0
}

# Stop the spinner and replace its line with the ✓ check.
spin_ok() { spin_stop; ok "${1:-$_WS_SPIN_MSG}"; }

# A stray spinner would leave the cursor hidden and a background loop running.
# INT/TERM only — an EXIT trap here would be clobbered by cmd_create's own.
trap 'spin_stop; exit 130' INT
trap 'spin_stop; exit 143' TERM

# Run a command with its output hidden, so it can't shred the spinner line.
# Output is shown under -v, or on failure (where it's the error message and must
# never be swallowed). Mirrors run_cmd's dry-run behaviour.
run_quiet() {
  if "$DRY_RUN"; then printf '[dry-run] %s\n' "$*"; return 0; fi
  if "$VERBOSE"; then "$@"; return $?; fi
  local out status=0
  out="$("$@" 2>&1)" || status=$?
  if [[ $status -ne 0 ]]; then
    spin_stop
    printf '%s\n' "$out" >&2
  fi
  return $status
}

# --------------------------- shared flag defaults ---------------------------
# Each subcommand parses whatever subset it supports; these defaults keep the
# helpers below safe under `set -u` before parsing runs.
DRY_RUN=false
VERBOSE=false
# `--remote <name>` (or a deep link's ?remote=): applies to BOTH repos for this
# one run, overriding FRONTEND_REMOTE/BACKEND_REMOTE. Empty = use the config.
REMOTE_OVERRIDE=""

run_cmd() {
  if "$DRY_RUN"; then printf '[dry-run] %s\n' "$*"; else "$@"; fi
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || { err "Required command not found: $1"; exit 1; }
}

require_repo() {
  [[ -d "$1/.git" ]] || { err "Not a git repo: $1"; exit 1; }
}

# ---------------------------- configuration ---------------------------------
# Resolution order:
#   1. $WSM_CONFIG                                     (explicit override)
#   2. config.sh next to the `workspaces` command      (git clone / install.sh)
#   3. $XDG_CONFIG_HOME/workspace-management/config.sh  (Homebrew / packaged)
# Also derives TASK_ID_PREFIX_LC for case-insensitive slug matching.
load_config() {
  local xdg="${XDG_CONFIG_HOME:-$HOME/.config}/workspace-management/config.sh"
  local cfg
  if [[ -n "${WSM_CONFIG:-}" ]]; then
    cfg="$WSM_CONFIG"
  elif [[ -f "$WSM_HOME/config.sh" ]]; then
    cfg="$WSM_HOME/config.sh"
  else
    cfg="$xdg"
  fi
  if [[ ! -f "$cfg" ]]; then
    err "config file not found: $cfg"
    printf 'Copy config.example.sh to config.sh next to the `workspaces` command, or to\n' >&2
    printf '  %s\n' "$xdg" >&2
    printf 'or point WSM_CONFIG at your config file.\n' >&2
    exit 1
  fi
  # TERMINAL_ENABLED from the environment (ws-cli --terminals / a manual
  # `TERMINAL_ENABLED=true ws create …`) must beat the config file's value.
  local _env_terminal_enabled="${TERMINAL_ENABLED:-}"
  # shellcheck source=/dev/null
  source "$cfg"
  if [[ -n "$_env_terminal_enabled" ]]; then
    TERMINAL_ENABLED="$_env_terminal_enabled"
  fi
  TASK_ID_PREFIX_LC="$(printf '%s' "$TASK_ID_PREFIX" | tr '[:upper:]' '[:lower:]')"
  # Optional settings — defaulted here so configs predating them keep working
  # under `set -u`.
  NO_OPEN_AFTER_CREATE="${NO_OPEN_AFTER_CREATE:-false}"
  ISOLATED_HORIZON="${ISOLATED_HORIZON:-false}"
  DEV_SERVERS_ON_VSCODE_OPEN="${DEV_SERVERS_ON_VSCODE_OPEN:-false}"
  USE_REMOTE_MAIN="${USE_REMOTE_MAIN:-false}"
  REQUIRE_CONFIRM_REMOVE="${REQUIRE_CONFIRM_REMOVE:-true}"
  # Banner gradient source for `ws list`: ws-colors | recent-commits | static.
  WS_BANNER_COLORS="${WS_BANNER_COLORS:-ws-colors}"
  # Directory of custom lifecycle hooks (see run_hooks). Machine-specific, so it
  # defaults next to the command and is gitignored, like config.sh.
  WSM_HOOKS_DIR="${WSM_HOOKS_DIR:-$WSM_HOME/hooks}"
  # Append-only event log behind `ws stats` (see log_ws_event). Gitignored, like
  # config.sh — it's this machine's history.
  WSM_HISTORY_FILE="${WSM_HISTORY_FILE:-$WSM_HOME/.ws-history.jsonl}"
  MAIN_WORKSPACE_FILE="${MAIN_WORKSPACE_FILE:-}"
  # Where `ws remove` backs up a workspace's .env files (see lib/envs.sh). A
  # sibling of the planning backup (~/Projects/ws_docs) by default.
  ENV_BACKUP_DIR="${ENV_BACKUP_DIR:-$HOME/Projects/ws_envs}"
  # Git remote per repo — the two sides can live on different remotes (a fork
  # of one, upstream for the other), so this is not one global setting. Both
  # default to "origin", which is what every command used to hard-code.
  FRONTEND_REMOTE="${FRONTEND_REMOTE:-origin}"
  BACKEND_REMOTE="${BACKEND_REMOTE:-origin}"
  # Per-repo branch prefix. Both repos' branches share one name (the
  # workspace's, CU-1234_my-feature); a prefix namespaces it in that repo, so
  # FRONTEND_BRANCH_PREFIX="admin-next/" -> admin-next/CU-1234_my-feature.
  # Empty (the default) = the bare name.
  FRONTEND_BRANCH_PREFIX="${FRONTEND_BRANCH_PREFIX:-}"
  BACKEND_BRANCH_PREFIX="${BACKEND_BRANCH_PREFIX:-}"
  SYNC_MAIN_WORKSPACE="${SYNC_MAIN_WORKSPACE:-true}"
  # IDE per repo role (see config.example.sh); defaulted and validated here so
  # configs predating the settings keep working and typos fail loudly.
  FRONTEND_IDE="$(printf '%s' "${FRONTEND_IDE:-vscode}" | tr '[:upper:]' '[:lower:]')"
  BACKEND_IDE="$(printf '%s' "${BACKEND_IDE:-vscode}" | tr '[:upper:]' '[:lower:]')"
  _validate_ide FRONTEND_IDE "$FRONTEND_IDE"
  _validate_ide BACKEND_IDE "$BACKEND_IDE"
  # Array default, bash-3.2/set -u safe: keeps an unset EXTRA_WORKSPACE_FOLDERS
  # from blowing up expansion in configs predating the setting.
  EXTRA_WORKSPACE_FOLDERS=(${EXTRA_WORKSPACE_FOLDERS[@]+"${EXTRA_WORKSPACE_FOLDERS[@]}"})
  # Per-workspace test database (see cmd_test.sh); defaults keep configs
  # predating the feature working, with the feature ON — creation is
  # warn-and-continue, so machines without MySQL lose nothing.
  # URL template for a task tracker, {id} replaced by the task id parsed from a
  # task slug. Empty (default) = no task link. e.g. ClickUp:
  # "https://app.clickup.com/t/{id}".
  TASK_URL_TEMPLATE="${TASK_URL_TEMPLATE:-}"
  # Default assignee for MRs created by `ws mr` — a GitLab username (or a
  # comma-separated list) passed to `glab mr create --assignee`. Empty
  # (default) = don't assign. Only applies to freshly created MRs, not ones
  # that already exist.
  MR_ASSIGNEE="${MR_ASSIGNEE:-}"
  # Whether `ws mr` creates MRs as drafts. true (default) = draft; false =
  # ready-for-review. `--draft` / `--nd` override per invocation.
  MR_DRAFT="${MR_DRAFT:-true}"
  # `ws share` (ngrok): your reserved domain, how main is reached, the binary.
  NGROK_DOMAIN="${NGROK_DOMAIN:-}"
  NGROK_MAIN_UPSTREAM="${NGROK_MAIN_UPSTREAM:-https://$BASE_DOMAIN}"
  NGROK_BIN="${NGROK_BIN:-ngrok}"
  TEST_DB_ENABLED="${TEST_DB_ENABLED:-true}"
  TEST_DB_PREFIX="${TEST_DB_PREFIX:-anny_bookings_test}"
  TEST_DB_HOST="${TEST_DB_HOST:-127.0.0.1}"
  TEST_DB_USER="${TEST_DB_USER:-root}"
  TEST_DB_PASSWORD="${TEST_DB_PASSWORD:-}"
  # memory_limit handed to php for `ws test`. The CLI php.ini default (often
  # 128M) runs out partway through a full suite.
  TEST_MEMORY_LIMIT="${TEST_MEMORY_LIMIT:-1G}"
  # Terminal opened for post-create commands (e.g. yarn serve-*, an agent).
  TERMINAL_APP="${TERMINAL_APP:-terminal}"
  # Whether `ws create` auto-opens the session terminals at all. Config or
  # env; the ws-cli wrapper's --terminals/--no-terminals flags export this.
  TERMINAL_ENABLED="${TERMINAL_ENABLED:-true}"
  # Set by `ws create` when it opens the terminals itself (see cmd_create).
  WS_TERMINALS_PENDING="${WS_TERMINALS_PENDING:-false}"
  # Commands auto-started in terminal tabs after ws create. $WT_FRONTEND and
  # $WT_BACKEND are substituted at runtime. Same +"" guard as above.
  POST_CREATE_TERMINALS=(${POST_CREATE_TERMINALS[@]+"${POST_CREATE_TERMINALS[@]}"})
  # Tabs beyond the served apps: "NAME:frontend|backend:COMMAND". The default
  # applies only when the config doesn't set SESSION_TABS at all. An explicit
  # SESSION_TABS=() — every entry commented out, say — means no extra tabs,
  # not "bring the defaults back".
  if declare -p SESSION_TABS >/dev/null 2>&1; then
    SESSION_TABS=(${SESSION_TABS[@]+"${SESSION_TABS[@]}"})
  else
    SESSION_TABS=(
      "queue:backend:php artisan horizon"
      "agent (api):backend:claude"
      "agent (ui):frontend:claude"
    )
  fi
}

# ------------------------------ session tabs --------------------------------
# One definition of a workspace's terminals, rendered by whichever terminal is
# configured, so the backends can't drift apart. App tabs are derived (one
# `yarn serve-<app>` each); everything else comes from SESSION_TABS, and
# POST_CREATE_TERMINALS replaces the whole set.
#
# Emits NAME<TAB>CWD<TAB>COMMAND per line — tab-separated because the commands
# contain spaces, quotes and &&.
session_tabs() {
  local fe="$1" be="$2"; shift 2
  local -a apps=("$@")
  local app cmd

  if [[ ${#POST_CREATE_TERMINALS[@]} -gt 0 ]]; then
    for cmd in "${POST_CREATE_TERMINALS[@]}"; do
      # VS Code starts the dev servers on open (SESSION_TABS_NO_DEV_SERVERS,
      # set by auto_open_terminals_if_needed): a `yarn serve-…` entry here
      # would run a second copy on the port VS Code's task then wants.
      if "$SESSION_TABS_NO_DEV_SERVERS" && [[ "$cmd" == *"yarn serve-"* ]]; then
        continue
      fi
      cmd="${cmd//\$WT_FRONTEND/$fe}"
      cmd="${cmd//\$WT_BACKEND/$be}"
      # Name the tab after the tail of the command ("… && yarn serve-admin").
      printf '%s\t%s\t%s\n' "${cmd##*&& }" "$(dirname "$fe")" "$cmd"
    done
    return 0
  fi

  for app in ${apps[@]+"${apps[@]}"}; do
    printf '%s\t%s\t%s\n' "$app" "$fe" "yarn serve-$app"
  done
  # "NAME:SIDE:COMMAND" — split on the FIRST two colons only, so a command may
  # contain them (`php artisan schedule:work` is the obvious case).
  local entry name side rest
  for entry in ${SESSION_TABS[@]+"${SESSION_TABS[@]}"}; do
    name="${entry%%:*}"; rest="${entry#*:}"
    side="${rest%%:*}"; cmd="${rest#*:}"
    case "$side" in
      frontend) printf '%s\t%s\t%s\n' "$name" "$fe" "$cmd" ;;
      backend)  printf '%s\t%s\t%s\n' "$name" "$be" "$cmd" ;;
      *) warn "SESSION_TABS entry '$entry' has side '$side'; expected frontend|backend — skipped." ;;
    esac
  done
}

# --------------------------- post-create terminals --------------------------
# Terminal.app: one `do script` per command, each opening its own tab.
open_terminal_window() {
  local cmd="$1"
  if "$DRY_RUN"; then
    printf '[dry-run] open %s terminal: %s\n' "$TERMINAL_APP" "$cmd"
    return 0
  fi
  osascript -e "tell application \"Terminal\" to do script \"$cmd\""
}

# Warp: one launch configuration holding every tab, opened by name. Warp has no
# CLI and its URI scheme can't carry a command, so a config file is the only
# way to start a tab that runs something. A launch config always opens its own
# WINDOW; for tabs in the window you're already in see open_warp_tabs below.
# Grouping the tabs needs warpdotdev/warp#13898 (+#13937), still open.
#
# Two constraints that fail SILENTLY if broken:
#   - warp://launch/ resolves a NAME inside ~/.warp/launch_configurations, not
#     a path, so the file has to be written there first.
#   - cwd must be absolute; a tilde or relative path makes Warp skip the config
#     without any error.
open_warp_session() {
  local name="$1"; shift
  local dir="$HOME/.warp/launch_configurations"
  local file="$dir/${name}.yaml"

  if "$DRY_RUN"; then
    printf '[dry-run] write %s ; open warp://launch/%s\n' "$file" "$name"
    printf '%s\n' "$@" | while IFS=$'\t' read -r n c cmd; do
      printf '[dry-run]   tab %-14s cwd=%s  cmd=%s\n' "$n" "$c" "$cmd"
    done
    return 0
  fi

  mkdir -p "$dir"
  # Emitted by python3 (already a dependency) because these commands contain
  # &&, $ and quotes — hand-rolled YAML quoting is how you get a config Warp
  # silently refuses to load. JSON is valid YAML, so json.dump is safe.
  printf '%s\n' "$@" | python3 -c '
import json, sys
name = sys.argv[1]
tabs = []
for line in sys.stdin.read().splitlines():
    if not line.strip():
        continue
    tab_name, cwd, cmd = line.split("\t", 2)
    tabs.append({"title": tab_name,
                 "layout": {"cwd": cwd, "commands": [{"exec": cmd}]}})
print(json.dumps({"name": name, "windows": [{"tabs": tabs}]}, indent=2))
' "$name" > "$file" || { warn "Could not write the Warp launch config."; return 1; }

  vlog "Wrote Warp launch config: $file"
  open "warp://launch/${name}"
}

# Warp, into the CURRENT window: one tab config per tab, each opened by name.
# `warp://tab_config/<stem>` adds a tab to the active window (a launch config
# can't — it always opens a window), so this is what keeps one Warp window per
# machine instead of one per workspace. The tabs arrive ungrouped: Warp has no
# scripted way to make a tab group yet (warp#13898), so group them by hand —
# select the tabs, right-click, "New group with selected tabs".
#
# Same silent-failure rules as launch configs, plus:
#   - <stem> is the FILE name (case-insensitive), not the `name` field, so the
#     stem doubles as the id. `ws-<slug>--tab<n>-<name>` keeps one workspace's
#     files distinct from a slug that merely extends another ("foo", "foo-bar")
#     — the `--tab` marker can't occur inside a slug.
#   - Each `open` is asynchronous; without a pause between them Warp has been
#     seen to swallow one or open a second window, hence the sleep.
open_warp_tabs() {
  local name="$1"; shift
  local dir="$HOME/.warp/tab_configs"
  local color; color="$(warp_tab_color "$name")"
  local -a stems=()
  local n=0 tab_name cwd cmd stem file line

  mkdir -p "$dir"
  for line in "$@"; do
    [[ -n "$line" ]] || continue
    IFS=$'\t' read -r tab_name cwd cmd <<<"$line"
    n=$(( n + 1 ))
    stem="$(warp_tab_stem "$name" "$n" "$tab_name")"
    file="$dir/${stem}.toml"
    stems+=("$stem")
    if "$DRY_RUN"; then
      printf '[dry-run] write %s ; open warp://tab_config/%s\n' "$file" "$stem"
      printf '[dry-run]   tab %-14s cwd=%s  cmd=%s\n' "$tab_name" "$cwd" "$cmd"
      continue
    fi
    # python3 for the quoting (see open_warp_session); a TOML basic string
    # accepts every escape json.dumps emits.
    python3 -c '
import json, sys, functools
json.dumps = functools.partial(json.dumps, ensure_ascii=False)
name, title, color, cwd, cmd = sys.argv[1:6]
print("# Generated by ws — removed again by `ws remove`.")
print("name = " + json.dumps(name))
print("title = " + json.dumps(title))
print("color = " + json.dumps(color))
print("")
print("[[panes]]")
print("id = \"main\"")
print("type = \"terminal\"")
print("directory = " + json.dumps(cwd))
print("commands = [" + json.dumps(cmd) + "]")
' "$name · $tab_name" "$tab_name · ${name#ws-}" "$color" "$cwd" "$cmd" > "$file" \
      || { warn "Could not write the Warp tab config: $file"; return 1; }
    vlog "Wrote Warp tab config: $file"
  done
  "$DRY_RUN" && return 0

  for stem in "${stems[@]}"; do
    open "warp://tab_config/${stem}" || { warn "Could not open Warp tab config: $stem"; return 1; }
    sleep 0.5
  done
}

# File stem for one tab config: `ws-<slug>--tab<n>-<name>`, NAME reduced to
# [A-Za-z0-9_-] so "agent (api)" becomes "agent-api" and the stem stays a
# clean URI path segment.
warp_tab_stem() {
  local name="$1" n="$2" tab_name="$3"
  local safe; safe="$(printf '%s' "$tab_name" | tr -c 'A-Za-z0-9_-' '-' | sed -E 's/-+/-/g; s/^-//; s/-$//')"
  printf '%s--tab%s-%s' "$name" "$n" "${safe:-tab}"
}

# The Warp tab color for tab-config NAME ("ws-<slug>"): the one nearest the
# workspace's accent (titleBar.activeBackground — the color of its dot,
# favicon ring and T3 icon). Warp takes only the eight ANSI color names (its
# settings schema: AnsiColorIdentifier) and the theme decides the shade, so
# this is the nearest hue, not the exact color. Without an accent (no
# workspace file), a hash of NAME, so a workspace's tabs still share a color.
warp_tab_color() {
  local name="$1" hex sum
  hex="$(_ws_color "${name#ws-}")"
  if [[ -n "$hex" ]]; then
    warp_color_for_hex "$hex"
    return 0
  fi
  local -a colors=(red green yellow blue magenta cyan)
  sum="$(printf '%s' "$name" | cksum | cut -d' ' -f1)"
  printf '%s' "${colors[$(( sum % 6 ))]}"
}

# The Warp tab color nearest #RRGGBB, by hue: red 0°, yellow 60°, green 120°,
# cyan 180°, blue 240°, magenta 300°. A near-gray color (little chroma) maps to
# white or black by its lightness. Pure bash arithmetic, no fork.
warp_color_for_hex() {
  local hex="${1#\#}" r g b max min d h
  local -a hues=(red yellow green cyan blue magenta)
  r=$(( 16#${hex:0:2} )); g=$(( 16#${hex:2:2} )); b=$(( 16#${hex:4:2} ))
  max=$r; min=$r
  if (( g > max )); then max=$g; fi
  if (( b > max )); then max=$b; fi
  if (( g < min )); then min=$g; fi
  if (( b < min )); then min=$b; fi
  d=$(( max - min ))
  if (( d < 32 )); then
    if (( max >= 128 )); then
      printf 'white'
    else
      printf 'black'
    fi
    return 0
  fi
  if (( max == r )); then
    h=$(( (60 * (g - b) / d + 360) % 360 ))
  elif (( max == g )); then
    h=$(( 60 * (b - r) / d + 120 ))
  else
    h=$(( 60 * (r - g) / d + 240 ))
  fi
  printf '%s' "${hues[$(( ((h + 30) % 360) / 60 ))]}"
}

# Remove the Warp configs `ws create` wrote for SLUG — the launch config
# (TERMINAL_APP=warp) and/or the tab configs (warp-tabs); both are looked for
# regardless of the current setting, since it may have changed since create.
# Separate from revert_serve_setup, which returns early without an nginx
# block — a workspace can have session configs without having been served.
remove_session_configs() {
  local slug="$1"
  local -a files=()
  local f
  f="$HOME/.warp/launch_configurations/ws-${slug}.yaml"
  [[ -f "$f" ]] && files+=("$f")
  for f in "$HOME/.warp/tab_configs/ws-${slug}--tab"[0-9]*.toml; do
    [[ -f "$f" ]] && files+=("$f")
  done
  [[ ${#files[@]} -gt 0 ]] || return 0
  for f in "${files[@]}"; do
    if "$DRY_RUN"; then
      printf '[dry-run] rm -f %s\n' "$f"
      continue
    fi
    # Explicit if, not `rm && vlog`: a failed rm (permissions) would otherwise
    # trip set -e in the caller and abort the teardown over a leftover file.
    if rm -f "$f"; then
      vlog "Removed Warp session config: $f"
    else
      warn "Could not remove Warp session config: $f"
    fi
  done
  return 0
}

# Open the session's terminals. $1/$2 are the frontend and backend worktrees,
# the rest are the served app keys.
auto_open_terminals() {
  local wt_fe="$1" wt_be="$2"; shift 2
  local -a apps=("$@")
  local -a tabs=()
  local line
  while IFS= read -r line; do
    [[ -n "$line" ]] && tabs+=("$line")
  done <<TABS
$(session_tabs "$wt_fe" "$wt_be" ${apps[@]+"${apps[@]}"})
TABS
  [[ ${#tabs[@]} -gt 0 ]] || return 0

  # Named after the workspace so re-creating it overwrites its own configs
  # instead of littering ~/.warp.
  case "$TERMINAL_APP" in
    warp)
      open_warp_session "ws-$(basename "$(dirname "$wt_fe")")" "${tabs[@]}"
      ;;
    warp-tabs)
      open_warp_tabs "ws-$(basename "$(dirname "$wt_fe")")" "${tabs[@]}"
      ;;
    *)
      local n c cmd
      for line in "${tabs[@]}"; do
        IFS=$'\t' read -r n c cmd <<<"$line"
        open_terminal_window "cd ${c} && ${cmd}"
      done
      ;;
  esac
}

# True when VS Code starts the workspace's dev terminals: both IDEs are VS Code
# AND `ws create` opens the window, whose .code-workspace tasks run `ws serve`
# and `yarn serve-<app>` on folderOpen. Otherwise `ws create` serves and opens
# the session terminals itself — that includes VS Code with
# NO_OPEN_AFTER_CREATE=true: no window, so no tasks (work driven from T3 Code
# or the Overview app, say).
vscode_runs_dev_tasks() {
  if [[ "$FRONTEND_IDE" != "vscode" || "$BACKEND_IDE" != "vscode" ]]; then
    return 1
  fi
  if "$NO_OPEN_AFTER_CREATE"; then
    return 1
  fi
  return 0
}

# True when every opening of the workspace's VS Code window starts its dev
# servers (the .code-workspace "workspace up" task runs on folderOpen): when
# create opens that window itself, and with DEV_SERVERS_ON_VSCODE_OPEN=true
# also when it doesn't — work starts elsewhere (T3 Code, say) and the dev
# servers only come up once the window is opened later.
vscode_starts_dev_servers_on_open() {
  if [[ "$FRONTEND_IDE" != "vscode" || "$BACKEND_IDE" != "vscode" ]]; then
    return 1
  fi
  if vscode_runs_dev_tasks; then
    return 0
  fi
  "$DEV_SERVERS_ON_VSCODE_OPEN"
}

SESSION_TABS_NO_DEV_SERVERS=false

# When VS Code runs the dev tasks, opening terminals too would start every dev
# server twice on the same port. When VS Code will start them on a later
# open (DEV_SERVERS_ON_VSCODE_OPEN), only the extra SESSION_TABS open now.
auto_open_terminals_if_needed() {
  local wt_fe="$1" wt_be="$2"; shift 2
  if [[ "$TERMINAL_ENABLED" != "true" ]]; then
    return 0
  fi
  if vscode_runs_dev_tasks; then
    return 0
  fi
  if vscode_starts_dev_servers_on_open; then
    # No apps, and no `yarn serve-…` from POST_CREATE_TERMINALS either.
    SESSION_TABS_NO_DEV_SERVERS=true
    auto_open_terminals "$wt_fe" "$wt_be"
    SESSION_TABS_NO_DEV_SERVERS=false
    return 0
  fi
  auto_open_terminals "$wt_fe" "$wt_be" "$@"
}

# ------------------------------- IDE launchers -------------------------------
# Workspaces open in the IDE(s) named by FRONTEND_IDE / BACKEND_IDE in the
# config (vscode | phpstorm | webstorm | zed; default vscode). The same value
# on both sides opens the workspace combined in ONE window; different values
# open each worktree separately in its own IDE. The launcher/label/open
# mechanics live here so cmd_open and cmd_create share one implementation.

# The CLI launcher an IDE is driven through.
ide_command() {
  case "$1" in
    vscode) printf 'code' ;;
    *)      printf '%s' "$1" ;;
  esac
}

# Human-readable IDE name for milestone messages.
ide_label() {
  case "$1" in
    vscode)   printf 'VS Code' ;;
    phpstorm) printf 'PhpStorm' ;;
    webstorm) printf 'WebStorm' ;;
    zed)      printf 'Zed' ;;
    *)        printf '%s' "$1" ;;
  esac
}

# Reject anything that isn't a supported IDE. $1 is the config variable's NAME
# (for the error message), $2 its value.
_validate_ide() {
  case "$2" in
    vscode|phpstorm|webstorm|zed) return 0 ;;
    *)
      err "Invalid $1 in config: '$2' (allowed: vscode, phpstorm, webstorm, zed)"
      exit 1 ;;
  esac
}

# Make sure the launcher for IDE $1 is on PATH, with an install hint per IDE.
require_ide() {
  local ide="$1" cmd
  cmd="$(ide_command "$ide")"
  command -v "$cmd" >/dev/null 2>&1 && return 0
  err "Required command not found: $cmd ($(ide_label "$ide"))"
  case "$ide" in
    vscode)
      printf "Install it from VS Code: Cmd+Shift+P -> \"Shell Command: Install 'code' command in PATH\".\n" >&2 ;;
    phpstorm|webstorm)
      printf 'Enable the launcher in JetBrains Toolbox (Settings -> Generate shell scripts)\n' >&2
      printf 'or in the IDE: Tools -> Create Command-line Launcher.\n' >&2 ;;
    zed)
      printf 'Install it from Zed: Zed menu -> Install CLI.\n' >&2 ;;
  esac
  exit 1
}

# Every launcher the current IDE config needs (one combined, two when split).
require_configured_ides() {
  require_ide "$FRONTEND_IDE"
  [[ "$FRONTEND_IDE" == "$BACKEND_IDE" ]] || require_ide "$BACKEND_IDE"
}

# Open ONE directory in IDE $1, in a new window where the CLI supports it.
open_dir_in_ide() {
  local ide="$1" dir="$2"
  case "$ide" in
    vscode) run_cmd code -n "$dir" ;;
    zed)    run_cmd zed -n "$dir" ;;
    *)      run_cmd "$(ide_command "$ide")" "$dir" ;;
  esac
}

# Open a workspace in the configured IDE(s):
#
#   open_workspace_editors FRONTEND_PATH BACKEND_PATH WORKSPACE_FILE COMBINED_DIR LABEL
#
# Identical FRONTEND_IDE/BACKEND_IDE -> ONE combined window: vscode opens
# WORKSPACE_FILE (falling back to both folders in one window when it's empty or
# missing), zed opens both folders as one multi-folder workspace, and
# phpstorm/webstorm — which have no multi-root projects — open COMBINED_DIR
# (the session dir) as a single project, or both dirs as two project windows
# when COMBINED_DIR is empty (MAIN has no session dir). Different IDEs -> each
# worktree opens separately in its own IDE.
open_workspace_editors() {
  local fe_path="$1" be_path="$2" workspace_file="$3" combined_dir="$4" label="$5"
  if [[ "$FRONTEND_IDE" != "$BACKEND_IDE" ]]; then
    open_dir_in_ide "$FRONTEND_IDE" "$fe_path"
    ok "$(ide_label "$FRONTEND_IDE") opened ($label — $FRONTEND_DIR_NAME)"
    open_dir_in_ide "$BACKEND_IDE" "$be_path"
    ok "$(ide_label "$BACKEND_IDE") opened ($label — $BACKEND_DIR_NAME)"
    return 0
  fi
  case "$FRONTEND_IDE" in
    vscode)
      if [[ -n "$workspace_file" && -f "$workspace_file" ]]; then
        run_cmd code -n "$workspace_file"
      else
        [[ -n "$workspace_file" ]] \
          && warn "workspace file not found ($workspace_file) — opening the folders directly."
        run_cmd code -n "$fe_path" "$be_path"
      fi
      ok "VS Code opened ($label)"
      ;;
    zed)
      run_cmd zed -n "$fe_path" "$be_path"
      ok "Zed opened ($label)"
      ;;
    phpstorm|webstorm)
      if [[ -n "$combined_dir" ]]; then
        run_cmd "$(ide_command "$FRONTEND_IDE")" "$combined_dir"
        ok "$(ide_label "$FRONTEND_IDE") opened ($label — one project)"
      else
        open_dir_in_ide "$FRONTEND_IDE" "$fe_path"
        open_dir_in_ide "$FRONTEND_IDE" "$be_path"
        ok "$(ide_label "$FRONTEND_IDE") opened ($label — $FRONTEND_DIR_NAME + $BACKEND_DIR_NAME as separate projects)"
      fi
      ;;
  esac
}

# ------------------------- git / workspace helpers --------------------------
# The branch a worktree currently has checked out (empty if detached/unknown).
worktree_branch() {
  git -C "$1" symbolic-ref --quiet --short HEAD 2>/dev/null || true
}

# ------------------------------- git remotes --------------------------------
# The remote name to fetch/push a given repo through. Takes any path on either
# side — a main clone or one of its worktrees — because a worktree is named
# after its repo's directory, and resolves:
#
#   --remote <name> (REMOTE_OVERRIDE)  ->  BACKEND_REMOTE / FRONTEND_REMOTE
#
# Nothing here validates that the remote exists; require_remote does, at the
# point where a wrong name would otherwise surface as a raw git error.
remote_for_repo() {
  local repo="$1"
  [[ -z "$REMOTE_OVERRIDE" ]] || { printf '%s' "$REMOTE_OVERRIDE"; return 0; }
  case "$repo" in
    "$BACKEND_REPO"|*/"$BACKEND_DIR_NAME")   printf '%s' "$BACKEND_REMOTE" ;;
    "$FRONTEND_REPO"|*/"$FRONTEND_DIR_NAME") printf '%s' "$FRONTEND_REMOTE" ;;
    *)
      # Neither name matched (an unusual FRONTEND_REPO basename, say). The
      # frontend remote is the better guess than a hard-coded "origin", which
      # would be wrong for everyone who configured a remote at all.
      vlog "Can't tell which side '$repo' is — using FRONTEND_REMOTE ($FRONTEND_REMOTE)."
      printf '%s' "$FRONTEND_REMOTE" ;;
  esac
}

# Fail with the repo's actual remote list rather than letting a typo'd name
# reach git, where it reads as "'upstream' does not appear to be a git
# repository" and looks like a network problem.
require_remote() {
  local repo="$1" remote="$2"
  git -C "$repo" remote get-url "$remote" >/dev/null 2>&1 && return 0
  spin_stop
  err "No remote named '$remote' in $repo."
  printf '  %sremotes here:%s %s\n' "$C_DIM" "$C_RESET" \
    "$(git -C "$repo" remote 2>/dev/null | tr '\n' ' ' | sed 's/ $//')" >&2
  printf '  %sset FRONTEND_REMOTE/BACKEND_REMOTE in config.sh, or pass --remote.%s\n' \
    "$C_DIM" "$C_RESET" >&2
  exit 1
}

# ---------------------------- workspace branches ----------------------------
# Both repos' branches carry one name, the workspace's (CU-1234_my-feature).
# FRONTEND_BRANCH_PREFIX / BACKEND_BRANCH_PREFIX namespace it per repo
# ("admin-next/" -> admin-next/CU-1234_my-feature). Shared by create, open and
# remove, so the three always agree on what a workspace's branches are called.

branch_exists_local() {
  git -C "$1" show-ref --verify --quiet "refs/heads/$2"
}

# Read-only check whether a branch exists on a remote — an explicit one, or
# the repo's configured remote. Uses the already-fetched remote-tracking ref
# first, then a network query that mutates nothing locally. The query names
# the FULL ref: ls-remote matches a bare pattern against the end of every ref,
# so "CU-1234_x" would also hit refs/heads/admin-next/CU-1234_x — and the
# fetch that follows would then fail with "couldn't find remote ref".
remote_branch_exists() {
  local repo="$1" branch="$2" remote="${3:-}"
  if [[ -z "$remote" ]]; then
    remote="$(remote_for_repo "$repo")"
  fi
  if git -C "$repo" show-ref --verify --quiet "refs/remotes/$remote/$branch"; then
    return 0
  fi
  git -C "$repo" ls-remote --heads --exit-code "$remote" "refs/heads/$branch" >/dev/null 2>&1
}

# True if BRANCH exists in REPO at all — locally or on its remote.
branch_available() {
  branch_exists_local "$1" "$2" || remote_branch_exists "$1" "$2"
}

# The bare workspace branch name: every leading repo prefix stripped, however
# often it repeats. admin-next/CU-1234_x (copied from the frontend) and even
# admin-next/admin-next/CU-1234_x both become CU-1234_x.
branch_base_name() {
  local name="$1" stripped=true
  while "$stripped"; do
    stripped=false
    if [[ -n "$FRONTEND_BRANCH_PREFIX" && "$name" == "$FRONTEND_BRANCH_PREFIX"?* ]]; then
      name="${name#"$FRONTEND_BRANCH_PREFIX"}"
      stripped=true
    fi
    if [[ -n "$BACKEND_BRANCH_PREFIX" && "$name" == "$BACKEND_BRANCH_PREFIX"?* ]]; then
      name="${name#"$BACKEND_BRANCH_PREFIX"}"
      stripped=true
    fi
  done
  printf '%s' "$name"
}

# NAME under PREFIX — idempotent: a name that already carries the prefix comes
# back unchanged, so nothing ever ends up on admin-next/admin-next/CU-1234_x.
# The one place a prefix is put in front of a branch name.
with_branch_prefix() {
  local prefix="$1" name="$2"
  if [[ -z "$prefix" ]]; then
    printf '%s' "$name"
    return 0
  fi
  if [[ "$name" == "$prefix"* ]]; then
    printf '%s' "$name"
    return 0
  fi
  printf '%s%s' "$prefix" "$name"
}

# Echo the branch REPO's worktree goes on for workspace branch NAME under the
# repo's PREFIX. Returns 0 when it already exists (locally or on the remote):
# the prefixed name first, then the bare one (a branch cut before the prefix
# was configured, or an agent's). Returns 1 when neither exists, echoing the
# prefixed name — the branch `ws create` cuts from the repo's base. NAME may
# arrive prefixed already; it is reduced to the bare name first.
resolve_workspace_branch() {
  local repo="$1" prefix="$2" name prefixed
  name="$(branch_base_name "$3")"
  prefixed="$(with_branch_prefix "$prefix" "$name")"
  if branch_available "$repo" "$prefixed"; then
    printf '%s' "$prefixed"
    return 0
  fi
  if [[ "$prefixed" != "$name" ]] && branch_available "$repo" "$name"; then
    printf '%s' "$name"
    return 0
  fi
  printf '%s' "$prefixed"
  return 1
}

# The local branch names a workspace's worktree in one repo can sit on, one
# per line: the prefixed name, plus the bare one when there is a prefix.
workspace_branch_candidates() {
  local prefix="$1" name prefixed
  name="$(branch_base_name "$2")"
  prefixed="$(with_branch_prefix "$prefix" "$name")"
  printf '%s\n' "$prefixed"
  if [[ "$prefixed" != "$name" ]]; then
    printf '%s\n' "$name"
  fi
}

# True if BRANCH is one of the protected base ("main") branches we must never
# serve over or remove.
is_protected_branch() {
  local branch="$1"
  [[ -n "$branch" ]] || return 1
  case "$branch" in
    "$FRONTEND_BASE_BRANCH"|"$BACKEND_BASE_BRANCH"|main|master) return 0 ;;
    *) return 1 ;;
  esac
}

# ---------------------------- slug normalisation ----------------------------
# `ws create CU-1234_My-Feature` does not produce a directory spelled that way,
# so anything that has to FIND the workspace an argument refers to (`ws open`,
# a deep link) must normalise it the same way create does. Shared here for that
# reason — the two must never drift.

normalize_task_id() {
  local raw="$1" body
  body="$(printf '%s' "$raw" | tr -d '[:space:]')"
  # Strip the prefix in either case (e.g. CU- / cu-) before re-adding it.
  body="${body#"${TASK_ID_PREFIX}"-}"
  body="${body#"${TASK_ID_PREFIX_LC}"-}"
  body="$(printf '%s' "$body" | tr -cd '[:alnum:]-')"
  if [[ -z "$body" ]]; then
    err "Invalid task id: '$raw'"; exit 1
  fi
  printf '%s-%s' "$TASK_ID_PREFIX" "$body"
}

slugify_name() {
  local raw="$1" out
  out="$(printf '%s' "$raw" | tr '[:upper:]' '[:lower:]')"
  out="$(printf '%s' "$out" | sed -E 's/[[:space:]_]+/-/g')"
  out="$(printf '%s' "$out" | sed -E 's/[^a-z0-9-]//g')"
  out="$(printf '%s' "$out" | sed -E 's/-+/-/g; s/^-+//; s/-+$//')"
  if [[ -z "$out" ]]; then
    err "Feature name produces empty slug: '$raw'"; exit 1
  fi
  printf '%s' "$out"
}

# The workspace name for a branch: its last segment, slugified. Namespaced
# branches — "cursor/anny-customer-stateless-mcp-05ff" from an agent, or
# "feature/x" — can't name a directory, and the namespace is noise in a
# workspace list anyway, so it is dropped: that branch becomes the workspace
# "anny-customer-stateless-mcp-05ff". Two namespaces with the same tail
# (cursor/foo and codex/foo) would want the same workspace; the second one is
# `ws create <your-own-slug> --branch codex/foo` away.
slug_from_branch() {
  workspace_slug_for "${1##*/}"
}

# The canonical workspace slug for whatever the user typed: the task form
# (<PREFIX>-<id>_<feature>, prefix case-insensitive) keeps a normalised task id
# and a slugified feature name; anything else is slugified whole.
workspace_slug_for() {
  local combined="$1" combined_lc task="" feature="$1" name_slug
  combined_lc="$(printf '%s' "$combined" | tr '[:upper:]' '[:lower:]')"
  if [[ "$combined_lc" == "${TASK_ID_PREFIX_LC}"-*_* ]]; then
    task="${combined%%_*}"
    feature="${combined#*_}"
    [[ -n "$feature" ]] || { err "Missing feature name after '_' in '$combined'"; exit 1; }
  fi
  # A helper's `exit` only ends its own $(…) subshell. `|| exit 1` passes the
  # failure on, so no caller is handed a half-built slug ("CU-1234_" from
  # "CU-1234_!!!", "_feat" from "CU-_feat") to create a workspace under.
  name_slug="$(slugify_name "$feature")" || exit 1
  if [[ -n "$task" ]]; then
    local task_id
    task_id="$(normalize_task_id "$task")" || exit 1
    printf '%s_%s' "$task_id" "$name_slug"
  else
    printf '%s' "$name_slug"
  fi
}

# Path to a workspace's VS Code .code-workspace file. It lives INSIDE the session
# dir (alongside the two worktrees) so the whole workspace is self-contained.
workspace_file_for() { printf '%s' "$WORKSPACES_ROOT/$1/$1.code-workspace"; }

# Pre-move location (project root). Kept so `list`/`remove` still handle
# workspaces created before the file moved into the session dir.
legacy_workspace_file_for() { printf '%s' "$ROOT_DIR/$1.code-workspace"; }

# All workspace slugs (immediate subdirectories of WORKSPACES_ROOT), one per
# line, in fixed glob order. `ws list` numbers this exact sequence and
# `ws open <N>` indexes into it — both MUST use this helper so the indices
# can never drift apart.
workspace_slugs() {
  local entry
  [[ -d "$WORKSPACES_ROOT" ]] || return 0
  for entry in "$WORKSPACES_ROOT"/*/; do
    [[ -d "$entry" ]] || continue
    printf '%s\n' "$(basename "$entry")"
  done
}

# ------------------------------- event history -------------------------------
# `ws stats` reads an append-only JSONL log of what happened to workspaces: one
# object per line, `ts` in epoch seconds (bash 3.2 can't parse dates, so we
# never store them). Slug-less events (the raccoon timer) and per-event extras
# (color, duration) are allowed. Commands must NOT log on --dry-run — the same
# rule as hooks — so the log only ever holds things that really happened.
#
#   log_ws_event <event> <slug or ""> [key=value ...]
#
# A value that is a plain integer is written as a JSON number; anything else as
# a string. Writing is best-effort: a failure to append must never break the
# command that was logging.
# A JSON string body: control characters dropped (they would make the JSON
# invalid, and names never carry them), backslash and quote escaped. Pure
# bash, no fork, so it is cheap enough to call per field. Shared by the usage
# history and `ws slug --json`.
json_str() {
  local s="$1"
  s="${s//[[:cntrl:]]/}"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  printf '%s' "$s"
}

_log_ws_event_at() {
  local ts="$1" event="${2:-}" slug="${3:-}"
  if [[ $# -ge 3 ]]; then shift 3; else shift $#; fi
  local line kv k v
  line="{\"v\":1,\"ts\":$ts,\"event\":\"$(json_str "$event")\""
  [[ -n "$slug" ]] && line+=",\"slug\":\"$(json_str "$slug")\""
  for kv in "$@"; do
    k="${kv%%=*}"; v="${kv#*=}"
    if [[ "$v" =~ ^-?[0-9]+$ ]]; then
      line+=",\"$(json_str "$k")\":$v"
    else
      line+=",\"$(json_str "$k")\":\"$(json_str "$v")\""
    fi
  done
  line+="}"
  mkdir -p "$(dirname "$WSM_HISTORY_FILE")" 2>/dev/null || true
  printf '%s\n' "$line" >> "$WSM_HISTORY_FILE" 2>/dev/null || true
}

log_ws_event() {
  _log_ws_event_at "$(date +%s)" "$@"
}

# Make sure every workspace that exists on disk is tracked as live. Idempotent:
# a slug whose last lifecycle event is already an open `create` is left alone;
# one with no history (made before logging existed, or outside the tool) — or
# whose last event is a `remove` — gets a `create` stamped with its directory
# mtime and accent color. Run at the start of `ws stats`, so the picture is
# right even for workspaces the log never saw created.
history_seed_live() {
  local slug last mtime color
  while IFS= read -r slug; do
    [[ -n "$slug" ]] || continue
    last="$( { grep -F "\"slug\":\"$slug\"" "$WSM_HISTORY_FILE" 2>/dev/null \
               | grep -E '"event":"(create|remove)"' | tail -n1 \
               | grep -o '"event":"[a-z]*"' | cut -d'"' -f4; } 2>/dev/null || true )"
    [[ "$last" == "create" ]] && continue
    mtime="$(stat -f '%B' "$WORKSPACES_ROOT/$slug" 2>/dev/null || date +%s)"
    color="$(_ws_color "$slug")"
    _log_ws_event_at "$mtime" create "$slug" ${color:+"color=$color"} seeded=1
  done < <(workspace_slugs)
}

# Echo the workspace slug for the current directory (first path component under
# WORKSPACES_ROOT), or return 1 if the cwd isn't inside a workspace. No output on
# failure so callers can print their own error (avoids exit-in-subshell).
slug_from_cwd() {
  local cwd="$PWD"
  [[ "$cwd" == "$WORKSPACES_ROOT/"* ]] || return 1
  local rel="${cwd#"$WORKSPACES_ROOT/"}"
  local slug="${rel%%/*}"
  [[ -n "$slug" ]] || return 1
  printf '%s' "$slug"
}

# ---------------------- VS Code SCM ignore-list sync ------------------------
# Every worktree of a repo shares one .git, so VS Code's built-in Source Control
# lists ALL of them (plus the main clone) in every window. VS Code has no
# allow-list setting — only the `git.ignoredRepositories` deny-list — so each
# workspace must explicitly ignore the OTHER workspaces' repos. That list is
# pure derived state (a function of which worktrees currently exist), so we
# generate it here and never hand-maintain it. See `ws sync`.

# Overwrite settings["git.ignoredRepositories"] in a .code-workspace file with
# the given repo paths, preserving every other setting. python3 keeps the JSON
# valid; the tool is macOS-only, where git (via the Xcode CLT) brings python3.
# $2 is on|off|keep: whether the "workspace up" task runs on folderOpen, so a
# change of DEV_SERVERS_ON_VSCODE_OPEN (or NO_OPEN_AFTER_CREATE) reaches the
# workspaces that already exist. A file without that task (--neanderthal) is
# left as it is.
update_workspace_ignores() {
  local file="$1" run_on_open="$2"; shift 2
  python3 - "$file" "$run_on_open" "$@" <<'PY'
import json, sys
path, run_on_open, ignores = sys.argv[1], sys.argv[2], sys.argv[3:]
with open(path) as fh:
    data = json.load(fh)
data.setdefault("settings", {})["git.ignoredRepositories"] = ignores
tasks = data.get("tasks")
if run_on_open != "keep" and isinstance(tasks, dict):
    for task in tasks.get("tasks") or []:
        if not isinstance(task, dict) or task.get("label") != "workspace up":
            continue
        if run_on_open == "on":
            task["runOptions"] = {"runOn": "folderOpen"}
            data["settings"]["task.allowAutomaticTasks"] = "on"
        else:
            task.pop("runOptions", None)
    # Off: drop the permission too, the way create writes the file, unless
    # some other task (one added by hand) still runs on folderOpen.
    if run_on_open == "off":
        still_auto = any(
            isinstance(t, dict) and (t.get("runOptions") or {}).get("runOn") == "folderOpen"
            for t in tasks.get("tasks") or []
        )
        if not still_auto:
            data["settings"].pop("task.allowAutomaticTasks", None)
with open(path, "w") as fh:
    json.dump(data, fh, indent=2)
    fh.write("\n")
PY
}

# Recompute git.ignoredRepositories for every workspace so each VS Code window
# shows only the repos inside its own session dir (its frontend/backend
# worktrees) and hides the other workspaces' worktrees and the main clones.
# Idempotent; safe to run anytime. Called by create/remove and `ws sync`.
#
# Always its own spinner + check step. It shells out to python3 once per
# workspace, which is slow enough to look like a hang if it hides inside a
# neighbouring step's spinner.
sync_scm_ignores() {
  if "$DRY_RUN"; then
    printf '[dry-run] re-sync VS Code Source Control ignore-lists across all workspaces\n'
    return 0
  fi
  # Silent work (nothing on stdout) — spinner-shaped.
  spin "syncing Source Control repo lists"
  if ! command -v python3 >/dev/null 2>&1; then
    spin_stop
    warn "python3 not found — skipping SCM ignore-list sync (run 'ws sync' after installing it)."
    return 0
  fi

  # Every repo VS Code would otherwise surface: both repos' worktrees, incl. each
  # main clone (git lists it first). Absolute, real paths, one per line.
  local -a all_repos=()
  local line
  while IFS= read -r line; do
    [[ -n "$line" ]] && all_repos+=("$line")
  done < <(
    { git -C "$FRONTEND_REPO" worktree list --porcelain 2>/dev/null
      git -C "$BACKEND_REPO"  worktree list --porcelain 2>/dev/null
    } | awk '/^worktree /{ print substr($0, 10) }'
  )
  [[ ${#all_repos[@]} -gt 0 ]] || { warn "No worktrees found; nothing to sync."; return 0; }

  # Whether VS Code starts the dev servers whenever a workspace window opens.
  local run_on_open=off
  if vscode_starts_dev_servers_on_open; then
    run_on_open=on
  fi

  local session slug wf repo synced=0
  for session in "$WORKSPACES_ROOT"/*/; do
    [[ -d "$session" ]] || continue
    session="${session%/}"
    slug="${session##*/}"
    # The workspace file lives in the session dir (current) or project root (legacy).
    wf="$(workspace_file_for "$slug")"
    [[ -f "$wf" ]] || wf="$(legacy_workspace_file_for "$slug")"
    [[ -f "$wf" ]] || continue

    # Ignore every repo NOT directly inside this session dir — i.e. keep this
    # workspace's own worktrees visible, hide the siblings and the main clones.
    local -a ignores=()
    for repo in "${all_repos[@]}"; do
      [[ "${repo%/*}" == "$session" ]] && continue
      ignores+=("$repo")
    done

    if update_workspace_ignores "$wf" "$run_on_open" ${ignores[@]+"${ignores[@]}"}; then
      vlog "SCM sync: $slug -> ${#ignores[@]} repo(s) hidden"
      synced=$((synced + 1))
    else
      warn "SCM sync: failed to update $wf (left unchanged)"
    fi
  done

  # The main workspace is not a session dir, so the loop above never sees it —
  # without this it keeps listing every task worktree of both repos. Its own
  # repos are the two main clones; everything else gets hidden.
  if [[ "$SYNC_MAIN_WORKSPACE" == true && -n "$MAIN_WORKSPACE_FILE" && -f "$MAIN_WORKSPACE_FILE" ]]; then
    local -a main_ignores=()
    for repo in "${all_repos[@]}"; do
      [[ "$repo" == "$FRONTEND_REPO" || "$repo" == "$BACKEND_REPO" ]] && continue
      main_ignores+=("$repo")
    done
    if update_workspace_ignores "$MAIN_WORKSPACE_FILE" keep ${main_ignores[@]+"${main_ignores[@]}"}; then
      vlog "SCM sync: MAIN -> ${#main_ignores[@]} repo(s) hidden"
      synced=$((synced + 1))
    else
      warn "SCM sync: failed to update $MAIN_WORKSPACE_FILE (left unchanged)"
    fi
  fi

  vlog "Synced VS Code Source Control ignore-lists for $synced workspace(s)."
  spin_ok "Source Control repo lists synced ($synced workspace(s))"
}

# Extract a workspace's accent color (titleBar.activeBackground) from its
# .code-workspace file. Echoes a hex like "#571f74", or nothing. Used by `list`
# (color swatch) and `serve` (tinted favicons).
_ws_color() {
  local file
  file="$(workspace_file_for "$1")"
  [[ -f "$file" ]] || file="$(legacy_workspace_file_for "$1")"
  [[ -f "$file" ]] || return 0
  grep -o '"titleBar\.activeBackground"[[:space:]]*:[[:space:]]*"#[0-9a-fA-F]\{6\}"' "$file" 2>/dev/null \
    | grep -o '#[0-9a-fA-F]\{6\}' | head -n1
}

# Pick a legible title-bar foreground ("dark"/"light") for a "#rrggbb" bg using
# the W3C relative-luminance threshold.
contrast_foreground() {
  local hex="${1#\#}" r g b lum
  r=$((16#${hex:0:2})); g=$((16#${hex:2:2})); b=$((16#${hex:4:2}))
  lum=$(((r * 299 + g * 587 + b * 114) / 1000))
  if ((lum > 150)); then printf 'dark'; else printf 'light'; fi
}

# Uniform random index in [0, $1) from /dev/urandom. We deliberately do NOT use
# $RANDOM: cmd_create picks the color via `$(random_workspace_color)`, and inside
# command substitution bash 3.2 seeds $RANDOM straight from the PID — so
# `$RANDOM % n` on consecutive `ws create` runs walks ADJACENT palette entries,
# i.e. near-identical hues (the "same green every time" bug). urandom sidesteps
# the PID entirely.
_rand_below() {
  local n="$1" r
  r="$(od -An -N4 -tu4 /dev/urandom 2>/dev/null | tr -dc '0-9')"
  [[ -n "$r" ]] || r="${RANDOM}${RANDOM}$$"   # fallback if /dev/urandom is missing
  printf '%s' "$(( r % n ))"
}

# Neon palette: 25 evenly-spaced hues at high saturation (HSL 90/61). A new
# workspace's color is drawn at RANDOM from the more-isolated HALF of the unused
# colors: each unused color is scored by the distance (min squared RGB) to the
# colors already live, ranked most-isolated first, the top half kept, and one of
# those picked at random. Keeps accents well spread without always returning the
# same argmax (which in RGB is biased toward the palette's primary-cube corners,
# so a plain farthest-point pick cycled the same 5-7 colors). Recycles only once
# more than 25 are live at the same time.
random_workspace_color() {
  local -a palette=(
    '#f54242' '#f56d42' '#f59842' '#f5c342' '#f5ee42'
    '#d1f542' '#a6f542' '#7bf542' '#50f542' '#42f55f'
    '#42f58a' '#42f5b5' '#42f5e0' '#42e0f5' '#42b5f5'
    '#428af5' '#425ff5' '#5042f5' '#7b42f5' '#a642f5'
    '#d142f5' '#f542ee' '#f542c3' '#f54298' '#f5426d'
  )
  # Colors already worn by existing workspaces (any color, not just palette ones).
  local -a used=()
  local slug c
  while IFS= read -r slug; do
    [[ -n "$slug" ]] || continue
    c="$(_ws_color "$slug")"
    [[ "$c" =~ ^#[0-9a-fA-F]{6}$ ]] && used+=("$c")
  done < <(workspace_slugs)

  # Nothing to stay clear of yet — pick any palette color at random.
  if (( ${#used[@]} == 0 )); then
    printf '%s' "${palette[$(_rand_below "${#palette[@]}")]}"
    return
  fi

  # Candidates: palette colors no one's wearing (no reuse). If all 25 are taken,
  # allow the whole palette so we still return the most-isolated one.
  local -a cand=() u seen
  for c in "${palette[@]}"; do
    seen=0
    for u in "${used[@]}"; do [[ "$u" == "$c" ]] && { seen=1; break; }; done
    (( seen )) || cand+=("$c")
  done
  (( ${#cand[@]} > 0 )) || cand=( "${palette[@]}" )

  # Decompose the used colors into RGB once.
  local -a ur=() ug=() ub=()
  for c in "${used[@]}"; do
    c="${c#\#}"; ur+=($((16#${c:0:2}))); ug+=($((16#${c:2:2}))); ub+=($((16#${c:4:2})))
  done

  # Score each candidate by its NEAREST used color (min squared RGB distance),
  # then rank most-isolated first and keep the top half — a weighted shortlist
  # of the colors most distinct from what's live.
  local cr cg cb i mind d dr dg db h
  local -a scored=()
  for c in "${cand[@]}"; do
    h="${c#\#}"; cr=$((16#${h:0:2})); cg=$((16#${h:2:2})); cb=$((16#${h:4:2}))
    mind=-1
    for i in "${!ur[@]}"; do
      dr=$((cr - ur[i])); dg=$((cg - ug[i])); db=$((cb - ub[i]))
      d=$((dr * dr + dg * dg + db * db))
      if (( mind < 0 || d < mind )); then mind=$d; fi
    done
    scored+=("$mind $c")
  done
  # Rank by score (desc); slice off the more-isolated half (ceil, so always >=1).
  local -a ranked=()
  local line
  while IFS= read -r line; do ranked+=("${line#* }"); done \
    < <(printf '%s\n' "${scored[@]}" | sort -rn -k1,1)
  local half=$(( (${#ranked[@]} + 1) / 2 ))
  local -a top=( "${ranked[@]:0:$half}" )
  # Pick one of that half at random.
  printf '%s' "${top[$(_rand_below "${#top[@]}")]}"
}

# Derive a DNS-safe subdomain label from a slug: the task id for a task slug
# (CU-1234_x -> cu-1234), else the whole slug, lowercased with non-DNS chars
# collapsed to '-'. Returns 1 if nothing usable remains.
resolve_subdomain() {
  local slug="$1" sub
  sub="$(printf '%s' "${slug%%_*}" | tr '[:upper:]' '[:lower:]')"
  sub="$(printf '%s' "$sub" | sed -E 's/[^a-z0-9-]+/-/g; s/-+/-/g; s/^-+//; s/-+$//')"
  [[ -n "$sub" ]] || return 1
  printf '%s' "$sub"
}

# Make sure upcoming `sudo nginx` calls won't die on authentication: quiet
# when the `ws trust` rule is installed or credentials are still cached,
# otherwise a visible `sudo -v` prompt. NOTE: with the (command-scoped) trust
# rule, `sudo -v` would STILL prompt — it validates general credentials, not
# command rules — so it must be skipped, not attempted. Returns non-zero if
# the user can't/won't authenticate; callers add their own context.
ensure_sudo_for_nginx() {
  if [[ -f "$WSM_SUDOERS_FILE" ]]; then
    vlog "ws trust rule present — no sudo prompt needed."
    return 0
  fi
  if sudo -n true 2>/dev/null; then
    return 0
  fi
  log "Requesting sudo (needed to reload nginx)…"
  log "(Run 'ws trust' once to stop these prompts for good.)"
  sudo -v
}

# --------------------------- per-workspace test DB ---------------------------
# Every workspace gets its own MySQL test database so concurrent suite runs in
# different workspaces can't `migrate:fresh` over each other (phpunit.xml pins
# the SHARED anny_bookings_test, but declares DB_DATABASE without force="true",
# so an exported shell variable wins — that's what `ws test` does). Created by
# `ws create` / on demand by `ws test`, dropped by `ws remove`.

# Echo the test-DB name for a slug: TEST_DB_PREFIX + the same short label the
# subdomain uses (task id for task slugs), '-' mapped to '_', truncated to
# MySQL's 64-char identifier cap. Deliberately simple — if two very long slugs
# ever truncate to the same name, they're semantically related anyway.
resolve_test_db() {
  local slug="$1" label name
  label="$(resolve_subdomain "$slug")" || return 1
  name="${TEST_DB_PREFIX}_$(printf '%s' "$label" | tr '-' '_')"
  name="${name:0:64}"
  while [[ "$name" == *_ ]]; do name="${name%_}"; done
  printf '%s' "$name"
}

# Validation gate in front of ANY test-DB DDL. Refuses everything that is not
# unmistakably a tool-generated per-workspace test DB:
#   - must be TEST_DB_PREFIX + "_" + non-empty suffix — the bare prefix IS the
#     shared anny_bookings_test and must never be touched
#   - [a-z0-9_] only, <= 64 chars
#   - never the dev DB (read live from the backend .env), never a system schema
_test_db_name_ok() {
  local name="$1"
  [[ "$name" == "${TEST_DB_PREFIX}_"?* ]] || return 1
  [[ "$name" =~ ^[a-z0-9_]+$ ]] || return 1
  [[ ${#name} -le 64 ]] || return 1
  local dev_db=""
  dev_db="$(grep -E '^DB_DATABASE=' "$BACKEND_REPO/.env" 2>/dev/null \
    | tail -1 | cut -d= -f2- | tr -d '"'"'"' ')"
  case "$name" in
    "$TEST_DB_PREFIX"|mysql|information_schema|performance_schema|sys) return 1 ;;
  esac
  [[ -n "$dev_db" && "$name" == "$dev_db" ]] && return 1
  return 0
}

# Run one SQL statement with the configured credentials.
_test_db_sql() {
  local -a args=(-h "$TEST_DB_HOST" -u "$TEST_DB_USER")
  [[ -n "$TEST_DB_PASSWORD" ]] && args+=("-p${TEST_DB_PASSWORD}")
  mysql "${args[@]}" -e "$1" 2>&1
}

# Ensure the workspace's test DB exists. Empty on purpose: RefreshDatabase
# loads the schema on the first run (~35s), and a clone-from-template would
# trade that once-off wait for a staleness failure mode that's far harder to
# debug. Returns non-zero on failure but never exits — `ws create` must not
# fail over an optional convenience; `ws test` checks the status and DOES fail
# (closed) on it.
test_db_ensure() {
  local slug="$1" name out
  "$TEST_DB_ENABLED" || { vlog "Per-workspace test DB disabled."; return 0; }
  # spin_stop before every warn: callers wrap this in a spinner, whose redrawn
  # line would otherwise eat the warning. Safe no-op when none is running.
  name="$(resolve_test_db "$slug")" \
    || { spin_stop; warn "No test-DB name derivable from '$slug'."; return 1; }
  if ! _test_db_name_ok "$name"; then
    spin_stop
    warn "Refusing to create test DB '$name' (fails the safety checks)."
    return 1
  fi
  if "$DRY_RUN"; then
    printf '[dry-run] mysql: CREATE DATABASE IF NOT EXISTS \`%s\`\n' "$name"
    return 0
  fi
  command -v mysql >/dev/null 2>&1 \
    || { spin_stop; warn "mysql client not found — skipping test DB."; return 1; }
  if out="$(_test_db_sql "CREATE DATABASE IF NOT EXISTS \`$name\`")"; then
    vlog "Test DB ready: $name"
    return 0
  fi
  spin_stop
  warn "Could not create test DB '$name': ${out:-unknown error}"
  return 1
}

# Drop the workspace's test DB. Guarded to the teeth — see _test_db_name_ok;
# a skipped drop (warning) is always preferable to a wrong one. Never aborts
# the caller: `ws remove` must finish its teardown regardless.
# Returns 0 only when the drop actually went through (or was a dry-run), so
# the caller's ✓ check can't claim "dropped" over the top of a warning; every
# non-zero return has already printed its own warn. Callers must treat a
# failure as non-fatal — teardown continues either way.
test_db_drop() {
  local slug="$1" name out
  "$TEST_DB_ENABLED" || return 1
  name="$(resolve_test_db "$slug")" || { spin_stop; warn "No test-DB name derivable from '$slug' — nothing dropped."; return 1; }
  if ! _test_db_name_ok "$name"; then
    spin_stop
    warn "NOT dropping '$name' — it fails the test-DB safety checks."
    return 1
  fi
  if "$DRY_RUN"; then
    printf '[dry-run] mysql: DROP DATABASE IF EXISTS \`%s\`\n' "$name"
    return 0
  fi
  command -v mysql >/dev/null 2>&1 \
    || { spin_stop; warn "mysql client not found — test DB '$name' not dropped."; return 1; }
  if out="$(_test_db_sql "DROP DATABASE IF EXISTS \`$name\`")"; then
    vlog "Dropped test DB: $name"
    return 0
  fi
  spin_stop
  warn "Could not drop test DB '$name': ${out:-unknown error}"
  return 1
}

# Run an nginx command, hiding valet-wide deprecation warnings on success.
# Output is shown only with --verbose (VERBOSE=true), or always when it fails.
run_nginx() {
  local out status=0
  # `|| status=$?` keeps `set -e` from aborting so we can print captured output.
  out="$(sudo nginx "$@" 2>&1)" || status=$?
  if [[ $status -ne 0 ]]; then
    printf '%s\n' "$out" >&2
    return "$status"
  fi
  if "$VERBOSE"; then
    printf '%s\n' "$out"
  fi
  return 0
}
