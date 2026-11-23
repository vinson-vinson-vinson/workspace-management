# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/cmd_create.sh — `workspaces create`: cut matching frontend+backend
# worktrees into a session dir, write a .code-workspace, and open the
# configured IDE(s). (Teardown lives in `workspaces remove`.)
# -----------------------------------------------------------------------------

cmd_create_usage() {
  cat <<'USAGE'
Usage:
  ws create <NAME_OR_TASK_AND_NAME> [BASE_BRANCH[@REMOTE]] [--branch NAME]
            [--remote NAME] [-n|--neanderthal] [--dry-run]
  ws create --branch <NAME> [...]                 (workspace named after NAME)

Rules:
  - With task:    CU-<taskId>_<feature-name>  -> slug/branch CU-<taskId>_<feature-name>
  - Without task: <feature-name>              -> slug/branch <feature-name>
  - Both repos' branches share that name. FRONTEND_BRANCH_PREFIX /
    BACKEND_BRANCH_PREFIX in config.sh namespace it per repo ("admin-next/" ->
    admin-next/CU-<taskId>_<feature-name>). An existing branch is checked out
    (the prefixed name first, then the bare one); a missing one is cut from
    that repo's base.
  - BASE_BRANCH bases the new workspace branches on an existing branch instead
    of the configured base (main) — e.g. to stack follow-up work on a feature
    still in review. Applied per repo where the branch exists (locally or on
    its remote); a repo without it falls back to its configured base, with a
    warning. Missing in both repos is an error.
  - BASE_BRANCH@REMOTE takes the branch from that git remote instead of the
    repo's own one — e.g. a bot branch pushed to a fork. The suffix is only treated
    as a remote when a remote of that name is configured in one of the repos;
    the branch is fetched from it and the new branches are cut from
    <REMOTE>/<BASE_BRANCH>.
  - The workspace opens automatically in the IDE(s) named by FRONTEND_IDE /
    BACKEND_IDE in config.sh (disable with NO_OPEN_AFTER_CREATE=true). When
    that is VS Code, it also starts one terminal running `ws serve`, and when
    it finishes, one terminal per default app running `yarn serve-<app>`.
    Otherwise — another IDE, or no window (NO_OPEN_AFTER_CREATE=true) —
    create runs `ws serve` itself and then opens the session terminals
    (TERMINAL_APP: Terminal or Warp) with `yarn serve-<app>` and SESSION_TABS.
    With DEV_SERVERS_ON_VSCODE_OPEN=true (VS Code, no window) it skips the
    `yarn serve-<app>` terminals: opening the VS Code window later starts them.

Options:
  --branch NAME        Put the worktrees on this branch instead of one named
                       after the slug — the way to open a workspace on a branch
                       whose name can't be a directory name (an agent's
                       "cursor/my-feature-05ff", say). Each repo's prefix still
                       applies; a NAME given with one (admin-next/x) has it
                       stripped first. Existing locally or on the remote, it is
                       checked out; otherwise it is created from the base. With
                       no slug given, the workspace is named
                       after the branch's last segment, so
                       --branch cursor/my-feature-05ff creates the workspace
                       "my-feature-05ff".
  --remote NAME        Fetch/track branches through this remote in BOTH repos,
                       overriding FRONTEND_REMOTE/BACKEND_REMOTE for this run.
                       BASE_BRANCH@REMOTE still wins for the base branch alone.
  -n, --neanderthal    Bare workspace: skip the auto-started serve/dev-server
                       terminals (you run everything by hand, like it's 2024).
  --dry-run            Print actions without executing them.
  -v, --verbose        Narrate each step.
  -h, --help           Show this help.

Examples:
  ws create CU-1234_Test-Project
  ws create CU-5678_follow-up CU-1234_Test-Project
  ws create form-timing cursor/delayed-legal-documents-df2a@github
  ws create MyNewProject --neanderthal
  ws create CU-1234_Test-Project --dry-run
  ws create CU-1234_Test-Project --remote upstream
  ws create CU-1234_Test-Project --branch cursor/test-project-05ff
  ws create --branch cursor/test-project-05ff     # workspace "test-project-05ff"
USAGE
}

# normalize_task_id / slugify_name / workspace_slug_for live in common.sh so
# `ws create` and `ws open` share one normalisation and can never drift.

resolve_base_ref() {
  local repo="$1" branch="$2" remote="${3:-}" default_remote
  # Explicit BASE_BRANCH@REMOTE: the user named the remote, so only its
  # (freshly fetched) remote-tracking ref counts — no local fallback.
  if [[ -n "$remote" ]]; then
    if git -C "$repo" show-ref --verify --quiet "refs/remotes/$remote/$branch"; then
      printf '%s/%s' "$remote" "$branch"; return
    fi
    # Dry-run skipped the fetch that would have created this ref; the branch's
    # existence on the remote was already verified via ls-remote.
    if "$DRY_RUN"; then printf '%s/%s' "$remote" "$branch"; return; fi
    err "Base branch '$branch' not found on remote '$remote' in $repo"; exit 1
  fi
  # No explicit @REMOTE: the repo's own remote (FRONTEND_REMOTE/BACKEND_REMOTE,
  # or --remote), which is "origin" unless configured otherwise.
  default_remote="$(remote_for_repo "$repo")"
  # USE_REMOTE_MAIN flips the preference: base on <remote>/<branch> (freshly
  # fetched by cmd_create) instead of the local checkout, falling back to the
  # local branch only when no remote-tracking ref exists.
  if "$USE_REMOTE_MAIN" && git -C "$repo" show-ref --verify --quiet "refs/remotes/$default_remote/$branch"; then
    printf '%s/%s' "$default_remote" "$branch"; return
  fi
  if git -C "$repo" show-ref --verify --quiet "refs/heads/$branch"; then
    printf '%s' "$branch"; return
  fi
  if git -C "$repo" show-ref --verify --quiet "refs/remotes/$default_remote/$branch"; then
    printf '%s/%s' "$default_remote" "$branch"; return
  fi
  err "Base branch '$branch' not found in $repo (local or $default_remote/$branch)"; exit 1
}

worktree_registered() {
  git -C "$1" worktree list --porcelain | grep -Fqx "worktree $2"
}

# branch_exists_local / remote_branch_exists / branch_available and the
# workspace-branch naming (prefixes) live in common.sh, shared with `ws open`
# and `ws remove`.

remote_exists() {
  git -C "$1" remote get-url "$2" >/dev/null 2>&1
}

# Records how the branch was obtained, so the milestone check can say what
# actually happened rather than always claiming "created".
BRANCH_ORIGIN=""

add_worktree() {
  local repo="$1" branch="$2" worktree_path="$3" base_ref="$4" remote
  remote="$(remote_for_repo "$repo")"
  if branch_exists_local "$repo" "$branch"; then
    vlog "Reusing existing local branch '$branch' in $repo"
    BRANCH_ORIGIN="reused existing local branch"
    run_quiet git -C "$repo" worktree add "$worktree_path" "$branch"
    return
  fi
  if remote_branch_exists "$repo" "$branch"; then
    vlog "Checking out existing remote branch '$remote/$branch' in $repo"
    BRANCH_ORIGIN="checked out from $remote"
    run_quiet git -C "$repo" fetch "$remote" "$branch"
    run_quiet git -C "$repo" worktree add --track -b "$branch" "$worktree_path" "$remote/$branch"
    return
  fi
  vlog "Creating new branch '$branch' from '$base_ref' in $repo"
  BRANCH_ORIGIN="created from $base_ref"
  # --no-track: when the base is <remote>/<base-branch> (USE_REMOTE_MAIN), git
  # would otherwise set THAT as upstream and the feature branch would look like
  # it pushes to main. No-op for a local base.
  run_quiet git -C "$repo" worktree add --no-track -b "$branch" "$worktree_path" "$base_ref"
}

# Open the workspace in the configured IDE(s) and print the milestone check —
# or, with NO_OPEN_AFTER_CREATE=true in the config, do neither and say so
# instead. Uses cmd_create's session paths (dynamic scope).
open_workspace() {
  local workspace_file="$1"
  # Custom post-create steps run HERE — the workspace is fully provisioned and
  # its .code-workspace written, but the IDE hasn't opened yet, so a hook can
  # create session-local dirs (and adjust the workspace file) before the window
  # comes up. Non-fatal: the workspace already exists, so a failing hook only
  # warns — it never undoes the create. Context is exported for the hooks.
  export WS_SLUG="$branch_slug" WS_SESSION_DIR="$session_dir" \
         WS_FRONTEND="$frontend_worktree" WS_BACKEND="$backend_worktree" \
         WS_FRONTEND_DIR_NAME="$FRONTEND_DIR_NAME" WS_BACKEND_DIR_NAME="$BACKEND_DIR_NAME" \
         WS_WORKSPACE_FILE="$workspace_file" WS_DRY_RUN="$DRY_RUN"
  run_hooks post-create || warn "a post-create hook failed — the workspace was still created."

  if "$NO_OPEN_AFTER_CREATE"; then
    ok "IDE not opened (config: NO_OPEN_AFTER_CREATE)"
    return 0
  fi
  open_workspace_editors "$frontend_worktree" "$backend_worktree" \
    "$workspace_file" "$session_dir" "$branch_slug"
}

# The .code-workspace auto-serve tasks only fire in a VS Code window that
# create opens, so with another IDE — or no window at all
# (NO_OPEN_AFTER_CREATE=true) — `ws create` would finish with an unserved
# workspace and no indication why. Run `ws serve` directly in that case, to
# match the zero-step VS Code flow. Idempotent: safe on an already-served
# workspace.
auto_serve_if_needed() {
  if ! "$AUTO_SERVE"; then
    vlog "Neanderthal mode — skipping auto-serve."
    return 0
  fi
  # VS Code handles serve + dev servers via .code-workspace tasks.
  if vscode_runs_dev_tasks; then
    return 0
  fi
  # The child process parses its own flags, so --dry-run would NOT propagate —
  # without this guard a dry-run create performed a fully real serve (env
  # writes, dependency install, nginx + sudo) on an existing workspace.
  if "$DRY_RUN"; then
    printf '[dry-run] %s serve %s\n' "$WSM_HOME/workspaces" "$branch_slug"
    return 0
  fi
  # `|| true`: a failed serve must not abort create — the worktrees exist and
  # are usable, and serve prints its own diagnosis.
  #
  # WS_TERMINALS_PENDING: serve is a separate process, so it can't see that
  # create is about to open the terminals — without this its landing box hands
  # over a `yarn serve-…` command that would start a second copy. Only claimed
  # when the terminals will actually open (TERMINAL_ENABLED, and VS Code is not
  # the one running the dev tasks); otherwise serve's manual `yarn serve-…`
  # hint is exactly what we want.
  local terminals_pending=false
  if [[ "$TERMINAL_ENABLED" == "true" ]] && ! vscode_starts_dev_servers_on_open; then
    terminals_pending=true
  fi
  log "Serving workspace…"
  WS_TERMINALS_PENDING="$terminals_pending" WSM_HOME="$WSM_HOME" "$WSM_HOME/workspaces" serve "$branch_slug" || true
}

# contrast_foreground lives in lib/common.sh (shared with `ws recolor`).

# Emit the workspace "tasks" block that auto-starts the dev terminals when the
# workspace opens: one terminal running `ws serve`, then — once serve has
# finished — one terminal per default app running `yarn serve-<app>`. The dev
# servers MUST wait for serve: on a fresh worktree it copies .env.yarn (the
# private-registry tokens .yarnrc.yml needs, e.g. ANNY_NPM_TOKEN) and installs
# node_modules; started in parallel, yarn dies immediately on the missing env.
# Each yarn task therefore dependsOn "ws serve" directly — VS Code dedupes the
# shared dependency, so serve runs once and both terminals start when it's done.
# (Deliberately NOT a command-less "dev servers" compound between them: nested
# compounds are exactly what VS Code sequenced unreliably.) "folderOpen" makes
# VS Code run it automatically (first open may ask once to allow automatic
# tasks / trust the folder) — but only when VS Code is what serves the
# workspace (vscode_runs_dev_tasks). When create serves it and opens terminals
# instead, the tasks are still written, to run by hand ("Tasks: Run Task" →
# "workspace up"), but never on open: opening the window later would start a
# second `yarn serve-<app>` on a port the terminal already holds.
# NOTE: built with printf, not a captured heredoc — macOS bash 3.2 mishandles
# heredocs inside $(...) (same caveat as the nginx block in cmd_serve.sh).
emit_workspace_tasks() {
  local frontend_dir="$1" backend_dir="$2" run_on_open="$3"
  local app labels="" run_options=""
  if "$run_on_open"; then
    run_options='        "runOptions": { "runOn": "folderOpen" },'
  fi
  printf '%s\n' \
'  "tasks": {' \
'    "version": "2.0.0",' \
'    "tasks": [' \
'      {' \
'        "label": "ws serve",' \
'        "type": "shell",' \
'        "command": "ws serve",' \
"        \"options\": { \"cwd\": \"\${workspaceFolder:${backend_dir}}\" }," \
'        "presentation": { "panel": "dedicated", "reveal": "always", "group": "dev-servers" },' \
'        "problemMatcher": []' \
'      },'
  for app in ${DEFAULT_APPS[@]+"${DEFAULT_APPS[@]}"}; do
    printf '%s\n' \
'      {' \
"        \"label\": \"yarn serve-${app}\"," \
'        "type": "shell",' \
"        \"command\": \"yarn serve-${app}\"," \
"        \"options\": { \"cwd\": \"\${workspaceFolder:${frontend_dir}}\" }," \
'        "isBackground": true,' \
'        "dependsOn": ["ws serve"],' \
'        "presentation": { "panel": "dedicated", "reveal": "always", "group": "dev-servers" },' \
'        "problemMatcher": []' \
'      },'
    [[ -n "$labels" ]] && labels+=", "
    labels+="\"yarn serve-${app}\""
  done
  printf '%s\n' \
'      {' \
'        "label": "workspace up",' \
"        \"dependsOn\": [${labels}]," \
${run_options:+"$run_options"} \
'        "problemMatcher": []' \
'      }' \
'    ]' \
'  },'
}

write_workspace_file() {
  # frontend_dir/backend_dir are relative to the workspace file, which now lives
  # inside the session dir next to the two worktrees — so the paths are just the
  # worktree directory names and the whole session dir is self-contained.
  local workspace_file="$1" frontend_dir="$2" backend_dir="$3" accent_color="$4"
  local tasks_note=""
  "$AUTO_SERVE" && tasks_note=" (with auto-serve terminal tasks)"
  if "$DRY_RUN"; then
    printf '[dry-run] write workspace file %s%s\n' "$workspace_file" "$tasks_note"; return
  fi
  local active_fg inactive_fg
  if [[ "$(contrast_foreground "$accent_color")" == "dark" ]]; then
    active_fg="#000000"; inactive_fg="#000000cc"
  else
    active_fg="#ffffff"; inactive_fg="#ffffffcc"
  fi
  # --neanderthal writes the same file minus the tasks block (and minus the
  # setting that lets the block run unprompted — pointless without it).
  local tasks_block="" allow_tasks=""
  if "$AUTO_SERVE"; then
    if vscode_starts_dev_servers_on_open; then
      tasks_block="$(emit_workspace_tasks "$frontend_dir" "$backend_dir" true)"$'\n'
      allow_tasks=$'\n    "task.allowAutomaticTasks": "on",'
    else
      tasks_block="$(emit_workspace_tasks "$frontend_dir" "$backend_dir" false)"$'\n'
    fi
  fi
  # Shared local packages etc. from the config, appended as extra workspace
  # folders (absolute paths — they live outside the session dir). Paths missing
  # on this machine are skipped so a config written elsewhere can't produce
  # dead folders.
  local extra_folders="" extra
  for extra in ${EXTRA_WORKSPACE_FOLDERS[@]+"${EXTRA_WORKSPACE_FOLDERS[@]}"}; do
    if [[ -d "$extra" ]]; then
      extra_folders+=$',\n    { "path": "'"$extra"'" }'
    else
      warn "extra workspace folder not found (skipped): $extra"
    fi
  done
  cat >"$workspace_file" <<EOF
{
  "folders": [
    { "path": "$frontend_dir" },
    { "path": "$backend_dir" }$extra_folders
  ],
${tasks_block}  "settings": {${allow_tasks}
    "git.autoRepositoryDetection": false,
    "git.openRepositoryInParentFolders": "never",
    "window.titleBarStyle": "custom",
    "workbench.colorCustomizations": {
      "titleBar.activeBackground": "$accent_color",
      "titleBar.inactiveBackground": "$accent_color",
      "titleBar.activeForeground": "$active_fg",
      "titleBar.inactiveForeground": "$inactive_fg",
      "commandCenter.foreground": "$active_fg",
      "commandCenter.activeForeground": "$active_fg",
      "commandCenter.inactiveForeground": "$inactive_fg",
      "commandCenter.border": "$inactive_fg",
      "commandCenter.inactiveBorder": "$inactive_fg"
    }
  }
}
EOF
}

# _rand_below and random_workspace_color (the accent picker) live in
# lib/common.sh — `ws recolor` draws from the same picker.

cmd_create() {
  local positional=() combined=""
  DRY_RUN=false
  AUTO_SERVE=true
  local BASE_OVERRIDE="" BRANCH_OVERRIDE=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -n|--neanderthal) AUTO_SERVE=false; shift ;;
      --remote)
        [[ $# -ge 2 && -n "$2" ]] || { err "--remote needs a remote name."; exit 1; }
        REMOTE_OVERRIDE="$2"; shift 2 ;;
      --branch)
        [[ $# -ge 2 && -n "$2" ]] || { err "--branch needs a branch name."; exit 1; }
        BRANCH_OVERRIDE="$2"; shift 2 ;;
      --dry-run)   DRY_RUN=true; shift ;;
      -v|--verbose) VERBOSE=true; shift ;;
      -h|--help)   cmd_create_usage; exit 0 ;;
      --)
        shift
        while [[ $# -gt 0 ]]; do positional+=("$1"); shift; done ;;
      -*) err "Unknown option: $1"; cmd_create_usage; exit 1 ;;
      *)  positional+=("$1"); shift ;;
    esac
  done

  # The slug is optional when --branch names the branch: the workspace takes
  # the branch's last segment, so an agent branch needs no second name.
  if [[ ${#positional[@]} -eq 0 && -n "$BRANCH_OVERRIDE" ]]; then
    positional=("${BRANCH_OVERRIDE##*/}")
  fi
  if [[ ${#positional[@]} -lt 1 || ${#positional[@]} -gt 2 ]]; then
    cmd_create_usage; exit 1
  fi
  # A name typed with a repo prefix (admin-next/CU-1234_x, copied from the
  # frontend) names the same workspace as CU-1234_x — the prefix is added back
  # per repo below, never doubled.
  combined="$(branch_base_name "${positional[0]}")"
  BASE_OVERRIDE="${positional[1]:-}"

  # Optional BASE_BRANCH@REMOTE form: split on the LAST '@'. Deferred remote
  # validation (below, after require_repo) decides whether the suffix really
  # names a remote — branch names may legitimately contain '@'.
  local BASE_REMOTE=""
  if [[ "$BASE_OVERRIDE" == *@* ]]; then
    BASE_REMOTE="${BASE_OVERRIDE##*@}"
    if [[ -z "$BASE_REMOTE" || -z "${BASE_OVERRIDE%@*}" ]]; then
      err "Invalid BASE_BRANCH@REMOTE: '$BASE_OVERRIDE'"; exit 1
    fi
  fi

  require_command git
  require_command sed
  # The IDE launcher(s) are only needed to open the workspace at the end.
  "$NO_OPEN_AFTER_CREATE" || require_configured_ides
  require_repo "$FRONTEND_REPO"
  require_repo "$BACKEND_REPO"

  local branch_slug session_dir frontend_worktree backend_worktree
  local workspace_file workspace_color="" frontend_ref backend_ref

  branch_slug="$(workspace_slug_for "$combined")"

  # The workspace is named by its slug; the branches are normally named the
  # same. --branch splits the two, which is the only way onto a branch whose
  # name is not a legal directory name — "cursor/x-05ff" has a slash in it.
  # Either way both repos share one branch NAME, and each repo's
  # *_BRANCH_PREFIX namespaces it there (admin-next/CU-1234_x).
  local wt_name
  wt_name="$(branch_base_name "${BRANCH_OVERRIDE:-$branch_slug}")"
  local fe_branch be_branch
  fe_branch="$(with_branch_prefix "$FRONTEND_BRANCH_PREFIX" "$wt_name")"
  be_branch="$(with_branch_prefix "$BACKEND_BRANCH_PREFIX" "$wt_name")"
  local candidate
  for candidate in "$fe_branch" "$be_branch"; do
    if ! git check-ref-format --branch "$candidate" >/dev/null 2>&1; then
      err "Not a valid branch name: '$candidate'"
      exit 1
    fi
    # A prefix can turn a harmless name into a base branch: "head" becomes
    # admin-next/head.
    if is_protected_branch "$candidate"; then
      err "Refusing to put a workspace on '$candidate' — that is a base branch."
      exit 1
    fi
  done

  session_dir="$WORKSPACES_ROOT/$branch_slug"
  frontend_worktree="$session_dir/$FRONTEND_DIR_NAME"
  backend_worktree="$session_dir/$BACKEND_DIR_NAME"
  workspace_file="$(workspace_file_for "$branch_slug")"

  # Both remotes up front: a typo'd --remote (or a wrong FRONTEND_REMOTE) must
  # fail here, not halfway through with one worktree already added.
  local fe_remote be_remote
  fe_remote="$(remote_for_repo "$FRONTEND_REPO")"
  be_remote="$(remote_for_repo "$BACKEND_REPO")"
  require_remote "$FRONTEND_REPO" "$fe_remote"
  require_remote "$BACKEND_REPO" "$be_remote"
  vlog "Remotes: $FRONTEND_DIR_NAME -> $fe_remote, $BACKEND_DIR_NAME -> $be_remote"

  # Optional BASE_BRANCH argument: base the workspace on an existing branch
  # instead of the configured base — per repo, since a feature branch may only
  # exist in one of them (the other keeps its configured base).
  local fe_base="$FRONTEND_BASE_BRANCH" be_base="$BACKEND_BASE_BRANCH"
  # Non-empty = base that repo on <remote>/<branch> from an explicit @REMOTE.
  local fe_base_remote="" be_base_remote=""
  # The '@' suffix only counts as a remote if a remote of that name is
  # configured in at least one repo; otherwise it's part of the branch name.
  if [[ -n "$BASE_REMOTE" ]]; then
    if remote_exists "$FRONTEND_REPO" "$BASE_REMOTE" || remote_exists "$BACKEND_REPO" "$BASE_REMOTE"; then
      BASE_OVERRIDE="${BASE_OVERRIDE%@*}"
    else
      vlog "No remote '$BASE_REMOTE' in either repo — treating '$BASE_OVERRIDE' as a branch name."
      BASE_REMOTE=""
    fi
  fi
  if [[ -n "$BASE_OVERRIDE" && -n "$BASE_REMOTE" ]]; then
    local fe_has=false be_has=false
    remote_exists "$FRONTEND_REPO" "$BASE_REMOTE" \
      && remote_branch_exists "$FRONTEND_REPO" "$BASE_OVERRIDE" "$BASE_REMOTE" && fe_has=true
    remote_exists "$BACKEND_REPO" "$BASE_REMOTE" \
      && remote_branch_exists "$BACKEND_REPO" "$BASE_OVERRIDE" "$BASE_REMOTE" && be_has=true
    if ! "$fe_has" && ! "$be_has"; then
      err "Base branch '$BASE_OVERRIDE' not found on remote '$BASE_REMOTE' in either repo."
      exit 1
    fi
    if "$fe_has"; then fe_base="$BASE_OVERRIDE"; fe_base_remote="$BASE_REMOTE"; else
      warn "'$BASE_REMOTE/$BASE_OVERRIDE' not found in $FRONTEND_DIR_NAME — using '$fe_base' there."
    fi
    if "$be_has"; then be_base="$BASE_OVERRIDE"; be_base_remote="$BASE_REMOTE"; else
      warn "'$BASE_REMOTE/$BASE_OVERRIDE' not found in $BACKEND_DIR_NAME — using '$be_base' there."
    fi
  elif [[ -n "$BASE_OVERRIDE" ]]; then
    local fe_has=false be_has=false
    branch_available "$FRONTEND_REPO" "$BASE_OVERRIDE" && fe_has=true
    branch_available "$BACKEND_REPO" "$BASE_OVERRIDE" && be_has=true
    if ! "$fe_has" && ! "$be_has"; then
      err "Base branch '$BASE_OVERRIDE' not found in either repo (local or on its remote)."
      exit 1
    fi
    if "$fe_has"; then fe_base="$BASE_OVERRIDE"; else
      warn "'$BASE_OVERRIDE' not found in $FRONTEND_DIR_NAME — using '$fe_base' there."
    fi
    if "$be_has"; then be_base="$BASE_OVERRIDE"; else
      warn "'$BASE_OVERRIDE' not found in $BACKEND_DIR_NAME — using '$be_base' there."
    fi
  fi

  # USE_REMOTE_MAIN promises the LIVE remote: refresh the remote-tracking refs
  # first, or <remote>/<base-branch> would just mean "as of the last fetch". A
  # failed fetch (e.g. offline) degrades to that last-fetched state with a
  # warning rather than aborting. An explicit @REMOTE base is always fetched —
  # its remote-tracking ref may not exist locally at all yet.
  local fe_fetch=false be_fetch=false
  "$USE_REMOTE_MAIN" && { fe_fetch=true; be_fetch=true; }
  [[ -n "$fe_base_remote" ]] && fe_fetch=true
  [[ -n "$be_base_remote" ]] && be_fetch=true
  if "$fe_fetch" || "$be_fetch"; then
    local fetch_ok=true
    spin "fetching base branches"
    ! "$fe_fetch" || run_quiet git -C "$FRONTEND_REPO" fetch "${fe_base_remote:-$fe_remote}" "$fe_base" || fetch_ok=false
    ! "$be_fetch" || run_quiet git -C "$BACKEND_REPO" fetch "${be_base_remote:-$be_remote}" "$be_base" || fetch_ok=false
    if "$fetch_ok"; then
      spin_ok "base branches fetched"
    else
      spin_stop
      warn "fetch failed — branching from the last-fetched remote state instead."
    fi
  fi

  frontend_ref="$(resolve_base_ref "$FRONTEND_REPO" "$fe_base" "$fe_base_remote")"
  backend_ref="$(resolve_base_ref "$BACKEND_REPO" "$be_base" "$be_base_remote")"

  vlog "Session slug: $branch_slug (branch name: $wt_name)"
  vlog "Frontend worktree: $frontend_worktree"
  vlog "Backend worktree: $backend_worktree"
  vlog "Workspace file: $workspace_file"

  local frontend_exists=false backend_exists=false
  [[ -d "$frontend_worktree" ]] && frontend_exists=true
  [[ -d "$backend_worktree" ]] && backend_exists=true

  if "$frontend_exists" && "$backend_exists"; then
    if worktree_registered "$FRONTEND_REPO" "$frontend_worktree" && worktree_registered "$BACKEND_REPO" "$backend_worktree"; then
      vlog "Session already exists completely. Opening workspace only."
      ok "workspace already exists ($branch_slug)"
      if [[ ! -f "$workspace_file" ]]; then
        workspace_color="$(random_workspace_color)"
        vlog "Workspace color: $workspace_color"
        write_workspace_file "$workspace_file" "$FRONTEND_DIR_NAME" "$BACKEND_DIR_NAME" "$workspace_color"
        ok "workspace file written"
      fi
      sync_scm_ignores
      # Idempotent; also retrofits workspaces created before test DBs existed.
      # Everything in CONDITIONS — a bare `x && y` in a body trips set -e. The
      # helper stops the spinner itself before any warning.
      if "$TEST_DB_ENABLED"; then
        spin "creating test database"
        if test_db_ensure "$branch_slug"; then
          spin_ok "test DB ready ($(resolve_test_db "$branch_slug"))"
        fi
      fi
      open_workspace "$workspace_file"
      auto_serve_if_needed
      auto_open_terminals_if_needed "$frontend_worktree" "$backend_worktree" ${DEFAULT_APPS[@]+"${DEFAULT_APPS[@]}"}
      exit 0
    fi
    err "Both worktree paths exist, but at least one is not registered as git worktree. Refusing."
    exit 1
  fi

  if "$frontend_exists" || "$backend_exists"; then
    err "Partial existing session detected. Refusing to continue."
    exit 1
  fi

  local created_frontend=false created_backend=false
  cleanup_on_error() {
    local status=$?
    if [[ $status -ne 0 ]] && ! "$DRY_RUN"; then
      err "Creation failed. Rolling back newly created worktrees."
      "$created_backend"  && git -C "$BACKEND_REPO" worktree remove -f "$backend_worktree" || true
      "$created_frontend" && git -C "$FRONTEND_REPO" worktree remove -f "$frontend_worktree" || true
      # The session dir too, if nothing else is in it: an empty one left behind
      # reads as an existing workspace, and the next `ws open` of that slug
      # fails with "No workspace file" instead of creating it. rmdir never
      # deletes a dir with content in it.
      rmdir "$session_dir" 2>/dev/null || true
    fi
    exit "$status"
  }
  trap cleanup_on_error EXIT

  run_cmd mkdir -p "$session_dir"

  # Can be slow: may fetch from the remote before adding each worktree.
  local fe_branch_origin be_branch_origin
  spin "creating worktrees"
  # Which branch each worktree goes on: an existing one (the prefixed name
  # first, then the bare one), else the prefixed name, cut from the repo's base.
  if ! fe_branch="$(resolve_workspace_branch "$FRONTEND_REPO" "$FRONTEND_BRANCH_PREFIX" "$wt_name")"; then
    vlog "No $FRONTEND_DIR_NAME branch '$fe_branch' yet — cutting it from $frontend_ref."
  fi
  if ! be_branch="$(resolve_workspace_branch "$BACKEND_REPO" "$BACKEND_BRANCH_PREFIX" "$wt_name")"; then
    vlog "No $BACKEND_DIR_NAME branch '$be_branch' yet — cutting it from $backend_ref."
  fi
  add_worktree "$FRONTEND_REPO" "$fe_branch" "$frontend_worktree" "$frontend_ref"
  created_frontend=true
  fe_branch_origin="$BRANCH_ORIGIN"
  add_worktree "$BACKEND_REPO" "$be_branch" "$backend_worktree" "$backend_ref"
  created_backend=true
  be_branch_origin="$BRANCH_ORIGIN"
  spin_stop
  # Usually both repos get the same branch the same way. A prefix, a branch
  # found in only one repo, or a BASE_BRANCH that exists in only one makes them
  # differ — then say per repo what happened.
  if [[ "$fe_branch_origin" == "$be_branch_origin" && "$fe_branch" == "$be_branch" ]]; then
    ok "branches ${fe_branch_origin} ($fe_branch)"
  else
    ok "branches: $FRONTEND_DIR_NAME $fe_branch (${fe_branch_origin}), $BACKEND_DIR_NAME $be_branch (${be_branch_origin})"
  fi
  ok "worktrees added ($FRONTEND_DIR_NAME, $BACKEND_DIR_NAME)"

  workspace_color="$(random_workspace_color)"
  vlog "Workspace color: $workspace_color"
  write_workspace_file "$workspace_file" "$FRONTEND_DIR_NAME" "$BACKEND_DIR_NAME" "$workspace_color"
  ok "workspace file written"

  vlog "Worktrees created successfully. Opening workspace."
  sync_scm_ignores
  # Warn-and-continue: workspace creation must not fail over an optional
  # convenience (no MySQL, bad creds); `ws test` re-ensures on demand. The
  # helper stops the spinner itself before any warning.
  if "$TEST_DB_ENABLED"; then
    spin "creating test database"
    if test_db_ensure "$branch_slug"; then
      spin_ok "test DB ready ($(resolve_test_db "$branch_slug"))"
    fi
  fi
  # Record the birth (with its accent color — the .code-workspace that holds it
  # is gone once the workspace is removed, so `ws stats` needs it stored here).
  "$DRY_RUN" || log_ws_event create "$branch_slug" ${workspace_color:+"color=$workspace_color"}
  # Checked last, once it has actually happened — not announced in advance.
  open_workspace "$workspace_file"
  auto_serve_if_needed
  auto_open_terminals_if_needed "$frontend_worktree" "$backend_worktree" ${DEFAULT_APPS[@]+"${DEFAULT_APPS[@]}"}

  trap - EXIT
}
