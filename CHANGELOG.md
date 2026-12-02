# Changelog

All notable changes to this project are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).
New entries are collected under **Unreleased** and moved into a version section
when a release is tagged.

## [Unreleased]

## [2.28.0] — 2026-12-02

### Added
- `ISOLATED_HORIZON=true`: a Horizon per workspace. `ws serve` gives the
  workspace's backend its own `REDIS_PREFIX` and `HORIZON_PREFIX`
  (`anny_<sub>_database_`, `anny_<sub>_horizon:`), so the jobs it dispatches
  land in its own queues and only its own `artisan horizon` works them, with
  its code. Before, every workspace and main shared one set of queues and
  whichever Horizon ran took every job — switching Horizon between workspaces
  was the only way to run a workspace's code. Its Redis cache, locks and
  Horizon dashboard are separate too. Default `false` keeps the shared
  queues; turning it off again removes the lines `ws serve` added. Applied to
  an existing workspace by its next `ws serve` (restart its Horizon).
- `DEV_SERVERS_ON_VSCODE_OPEN=true` (with `NO_OPEN_AFTER_CREATE=true` and VS
  Code as both IDEs): `ws create` still serves the workspace but opens no
  `yarn serve-<app>` terminals; the `.code-workspace` starts them whenever
  its VS Code window opens instead. For starting a workspace in T3 Code and
  only running the dev servers once you move to VS Code. `SESSION_TABS` still
  open after create; `POST_CREATE_TERMINALS` entries running `yarn serve-…`
  are skipped.

### Changed
- `ws sync` (run by create and remove) also brings every workspace's
  "workspace up" task in line with the config: run on folderOpen (with
  `task.allowAutomaticTasks`) when VS Code starts the dev servers, not
  otherwise. Existing workspaces follow a change both ways:
  - turning `DEV_SERVERS_ON_VSCODE_OPEN` on makes opening ANY existing
    workspace in VS Code start its dev servers — close a Warp/Terminal tab
    still running `yarn serve-<app>` for it first, or the second copy fails on
    the busy port;
  - with it off and `NO_OPEN_AFTER_CREATE=true`, sync REMOVES folderOpen from
    workspaces created while VS Code opened them, so opening those no longer
    starts their dev servers (run "workspace up" by hand).
  The main workspace is left alone.
- Warp tabs (`TERMINAL_APP=warp-tabs`) take the workspace's color: the one of
  Warp's eight tab colors nearest its accent (the color of its dot, favicon
  ring and T3 icon), instead of a color hashed from the name. Warp only
  accepts those eight names and its theme sets the shade, so it is the
  nearest hue, not the exact color.
- `ws remove` stops what the workspace still runs before deleting it: its dev
  servers and its horizon worker. A terminal tab or VS Code task outlives the
  remove, so they kept serving a deleted directory and holding the
  workspace's ports. Only a process that listens on one of the workspace's
  dev ports (or is an `artisan horizon`) AND runs from inside its directory is
  stopped, with SIGTERM — an agent or a shell sitting in the workspace is left
  alone. `--dry-run` lists what it would stop.
- `SESSION_TABS=()` now means no extra session tabs, just the
  `yarn serve-<app>` ones. Before, an empty list fell back to the default
  (a queue worker and two agents), so commenting every entry out brought them
  all back. The default still applies when the config leaves `SESSION_TABS`
  out entirely.

### Fixed
- `ws serve` ended silently with status 1, after all its work, when the
  backend `.env` had no `IAM_PUBLIC_KEY_PATH` line: under pipefail the empty
  grep stopped it before the documented default (`cognitor.key`) applied.
  `ws create` now runs `ws serve` itself whenever no VS Code window opens, so
  this hit every such create. (Same fix as in PR #23, which is still open.)

## [2.27.0] — 2026-11-17

### Added
- `ws slug <name> [--branch NAME] [--json]`: the slug and both branch names
  `ws create` would use for the same arguments, the two branch prefixes, and
  whether the workspace exists. It runs create's own normalisation, with no
  network and no repository access, so a tool can preview a create while you
  type (the Workspace Overview app does). It takes all of create's arguments
  (a base branch, `--remote`, … are accepted and only checked for form).
  Invalid input — argument errors included — exits non-zero, with
  `{"error": …}` under `--json`.
- `ws status --all --json`: the full report of every workspace as one JSON
  array, the same object `ws status <slug> --json` prints. A workspace that
  can't be reported (incomplete, or its collection failed) appears with an
  `error` field instead of being dropped. Up to six workspaces are collected
  at once, so 18 take about 3 s instead of about 20 s one by one. With `--mr`
  each repo's open MRs are listed once (a glab call per 100 MRs) instead of
  two calls per workspace.

### Changed
- `ws status` looks up the queue workers' folders with one `lsof` call
  instead of one per running horizon process (about 0.1 s each), and the
  `--all` table reads the listening ports once instead of once per app and
  workspace. Same output, faster.
- `ws status --json` outside a workspace, with no slug, is an error pointing
  to `--all`, instead of printing the human table. The JSON shape follows the
  arguments, never the directory: one object for a workspace, an array with
  `--all`.

- `NO_OPEN_AFTER_CREATE=true` with VS Code no longer leaves a new workspace
  unserved: the `.code-workspace` tasks that run `ws serve` and
  `yarn serve-<app>` only fire in a window create opens, so without one
  create now serves the workspace itself and opens the session terminals
  (`TERMINAL_APP`: Terminal or Warp, with `yarn serve-<app>` and
  `SESSION_TABS`) — the same path other IDEs take. The workspace file still
  gets the tasks, to run by hand, but not on open: opening the window later
  would start a second dev server on a port the terminal already holds.

### Fixed
- `ws create` / `ws open` took a name with nothing usable after the task id
  (`CU-1234_!!!`) or an empty task id (`CU-_feat`), printed an error, and then
  created the workspace `CU-1234_` / `_feat` anyway. They now stop at the
  error.

## [2.26.0] — 2026-11-16

### Added
- `hooks.example/{post-create,pre-remove}/t3-project.sh`: register each
  workspace as a [T3 Code](https://t3.codes) project on `ws create`, with the
  admin app's favicon ringed in the workspace color as its icon (another app
  with `T3_FAVICON_APP`), and unregister it on `ws remove` (its threads are
  kept). When `ws create` runs inside T3 Code, the new project also opens in
  T3 (`T3_OPEN=always|never` to override). They detect the `t3` CLI and do
  nothing when T3 Code isn't installed, so they're safe to enable on every
  machine.
- Hooks get `WSM_HOME` in their environment, to reach the tool's `lib/`.
- `FRONTEND_BRANCH_PREFIX` / `BACKEND_BRANCH_PREFIX`: both repos' branches
  share the workspace's name, and a per-repo prefix namespaces it there —
  `"admin-next/"` puts the frontend on `admin-next/CU-1234_x`, the backend on
  `CU-1234_x`. `ws create` cuts new branches under it and finds existing ones
  by it (then by the bare name, so branches cut before the prefix still
  open); `ws remove` deletes the prefixed branch too. Idempotent: a name typed
  with the prefix (`admin-next/CU-1234_x`, as a slug or `--branch`) is the
  same workspace, and a prefix is never doubled. Unset, both default to empty
  and nothing changes.
- `ws open --yes` / `-y`: create brand-new branches without asking (for
  scripts; see the `ws open` change below).

### Changed
- The favicon ring drawing moved from an inline heredoc in `cmd_serve.sh` to
  `lib/favicon_ring.py`, so hooks can reuse it. Output is byte-identical.
- `ws open` on a missing workspace looks for its branch in both repos first.
  Found in at least one: that repo checks it out, the other gets a new branch
  of the same name (prefix applied), no question asked. Found in neither: it
  asks "Create them as new work? [y/N]" instead of silently cutting fresh
  branches. Without a terminal (a script) it creates nothing unless `--yes` is
  given — the one behaviour change for callers; deep links run in a terminal
  and get the prompt.

### Fixed
- `ws create` / `ws open` took a branch for present when only a namespaced one
  ended in its name (`git ls-remote` matches ref tails: `CU-1_x` hit
  `admin-next/CU-1_x`), then died with "couldn't find remote ref". The remote
  check now asks for the exact `refs/heads/<branch>`.
- A failed `ws create` left its empty session dir behind, so the next
  `ws open` of that slug took the workspace for existing and failed with "No
  workspace file". The rollback now removes the dir when it is empty.

## [2.25.0] — 2026-10-08

### Added
- `ws envdiff [N|slug]`: what a workspace's `.env` files have that MAIN's
  don't — keys MAIN lacks, changed values, commented-out lines — comparing
  `bookings-api/.env` and every `anny-ui/app-*/.env` with its MAIN counterpart.
  What `ws serve` rewrites (the workspace host in URLs, the pinned
  HOST/PORT/HMR_PORT/STORAGE_PREFIX) is ignored, so the report only shows what
  was added by hand. Secret-looking values are masked (`--show-secrets` shows
  them). `.env.yarn` is out of scope.
- `ws remove` runs that report after the confirmation and before deleting
  anything, and backs the compared files up to `ENV_BACKUP_DIR/<slug>/`
  (default `~/Projects/ws_envs`, a sibling of the planning backup) together
  with a `DIFF.txt` of the unmasked report. An earlier backup for the slug is
  moved aside, never overwritten; a failed backup aborts the teardown. Nothing
  is ever written into MAIN's envs — porting keys over stays a manual step.
  `--show-secrets` applies here too; `--dry-run` reports and writes nothing.

### Changed
- `ws help` lists the commands alphabetically.

## [2.24.0] — 2026-10-05

### Added
- `ws recolor [N|slug]`: give an existing workspace a new accent color. Uses the
  same picker as `ws create` (random from the more-isolated half of the unused
  palette); the workspace's current color counts as taken, so the new one is
  always clearly different. Only the color keys in the `.code-workspace` are
  rewritten, so an open VS Code window recolors live and hand edits survive.
  `--color '#rrggbb'` sets an exact color; `--dry-run` previews. The tinted
  favicons follow on the next `ws serve`, the Chrome (MCP) window on its next
  launch, and `ws stats` draws the workspace in its new color.

### Changed
- The accent picker (`random_workspace_color`, `_rand_below`,
  `contrast_foreground`) moved from `lib/cmd_create.sh` to `lib/common.sh` so
  `create` and `recolor` share one implementation. No behavior change.

## [2.23.1] — 2026-09-14

### Fixed
- `app-designer` was missing from the `APPS` registry, so `ws serve --all-apps`
  silently skipped it: no `.env` was copied into the worktree and no
  `/designer` location was added to the workspace's nginx block. Registered as
  `designer:app-designer:/designer:6` (port offset 6 — the next free slot in the
  10-port block). Existing installs: add the line to your `config.sh` and re-run
  `ws serve <slug> --all-apps` to pick it up.

## [2.23.0] — 2026-09-07

### Added
- `TERMINAL_ENABLED` config/env switch (default `true`): set it to `false` to
  stop `ws create` auto-opening the session terminals — the serve box then
  prints the manual `yarn serve-<app>` hint instead of "starting the dev servers
  in …". The environment beats the config file, so a one-off
  `TERMINAL_ENABLED=true ws create <slug>` opens them on demand; since create is
  idempotent on an existing workspace, that doubles as "open this workspace's
  terminals now".
- `TERMINAL_APP="warp-tabs"`: open a workspace's terminals as tabs in the Warp
  window you're already in, instead of a new window per workspace. Each tab is
  a generated tab config (`~/.warp/tab_configs/ws-<slug>--tab<n>-<name>.toml`)
  opened via `warp://tab_config/<stem>`, colored per workspace and titled
  `<tab> · <slug>`; `ws remove` deletes them again. Warp still can't script a
  tab group (warp#13898), so grouping stays a right-click away — "New group
  with selected tabs".

## [2.22.1] — 2026-09-07

### Changed
- `ws stats` no longer lists every live workspace in its header. The graph's
  accent colors already identify them, and dropping the legend gives the
  scroll view more room for the timeline itself.

## [2.22.0] — 2026-09-07

### Added
- `ws stats`: usage stats and a scrollable timeline of your workspaces. The
  header shows how many workspaces you've created, removed and have live, the
  most that ever existed at once (and when), the longest-lived one, average and
  median lifespans, and how often each command was used. Below it, a timeline
  in the shape of a git branch graph: time flows DOWN with today at the top,
  one row per day, and each workspace is a slim vertical bar (`┃`) in its own
  accent color with dot caps — a `•` on the day it was created, a `•` on the
  day it was removed, open-ended while live — with notches where it was served/shared/
  MR'd/tested/opened and per-day "+ created" / "× removed" annotations. Columns
  are packed the way git packs lanes (a removed workspace frees its column), so
  the graph is only as wide as your peak number of parallel workspaces. Scroll
  DOWN into the past (`j/k`, `space/b`, `g/G`, `q`). When output isn't a
  terminal, or with `--no-scroll`, it prints once; `--json` emits the numbers
  and every lifespan.
- The append-only event log behind it (`.ws-history.jsonl`, gitignored; path
  overridable with `WSM_HISTORY_FILE`). `create`, `remove`, `serve`, `share`,
  `mr`, `test` and `open` each record what they did — never on `--dry-run`.
  Nothing is reconstructed from before logging began, but the workspaces that
  exist when `ws stats` first runs are seeded from their creation date, so the
  timeline is useful on day one. A workspace removed outside `ws remove` shows
  as "untracked", ended at the last thing the log saw happen to it.

## [2.21.1] — 2026-08-28

### Fixed
- `ws remove` run from INSIDE the workspace could abort mid-teardown and strand a
  half-removed session directory: the git worktrees and branches were gone, but
  the frontend directory survived, and because `ws list` enumerates by directory
  the workspace kept showing as if it still existed — while remove had already
  printed a clean `✓`. Removing the shell's own cwd left a later step operating on
  a deleted directory, which aborts under `set -e`. `ws remove` now steps out of
  the workspace (to the tool's home) before deleting anything, so no step runs
  from the directory being removed; it also verifies the session directory is
  actually gone, retries once, and on failure warns loudly and reports the
  removal as incomplete instead of a false success.

## [2.21.0] — 2026-08-25

### Added
- `FRONTEND_REMOTE` / `BACKEND_REMOTE` config: the git remote each repo is
  fetched from and pushed to, replacing the hard-coded `origin` in `ws create`
  (fetch, checkout, tracking) and `ws mr` (push). Per repo, so a forked
  frontend and an upstream backend work side by side; both default to `origin`,
  so existing setups are unchanged. `--remote <name>` on `create`, `open` and
  `mr` overrides both for one run, and an unknown name fails up front with the
  repo's actual remote list instead of a raw git error.
- `--branch <name>` on `ws create` / `ws open` (and `?branch=` on a deep link):
  put the worktrees on an existing branch instead of one named after the
  workspace. This is the only way onto a branch whose name can't be a directory
  name — an agent's `cursor/anny-customer-stateless-mcp-05ff` — and with no slug
  given the workspace takes the branch's last segment, so
  `ws open --branch cursor/x-05ff` opens the workspace `x-05ff` on that branch
  and `ws://open?branch=cursor/x-05ff` is a complete link.
- `ws open <slug>` creates the workspace when it doesn't exist yet, then opens
  it (`--no-create` restores the old error; `--remote`/`--base` pick where the
  branch comes from). This is what makes an `ws://open/<slug>` link portable —
  the machine following it doesn't need the session dir already. A slug is also
  normalised the way `ws create` normalises it, so `CU-1234_My-Feature` finds
  the `CU-1234_my-feature` workspace instead of creating a second one.
- `ws url`: clickable `ws://` deep links. `ws url --install` builds and
  registers a small AppleScript handler app in `~/Applications`, after which
  `ws://create/<slug>?base=<branch>`, `ws://open/<slug>` and
  `ws://serve/<slug>` open the matching workspace command in a new terminal
  window — so a ClickUp task or an MR description can carry a link straight to
  its workspace. `ws url --link <slug>` prints a link to paste (plus the served
  https URL), `--print` resolves one without running it, `--uninstall` removes
  the app. A followed link runs its command in a Terminal window opened via a
  generated `.command` file rather than an AppleScript `do script`, so it needs
  no Automation consent — an Apple Event from the handler app would put a modal
  permission dialog between the click and the window, and silence the error
  path (which also posts through osascript) if it were denied. Links are
  treated as untrusted: the verb is a whitelist and every
  field is character-class validated before it reaches a command line, and
  `remove` is not linkable at all. `?remote=<name>` picks the remote on create
  and open links; it takes a remote name, never a URL.

## [2.20.0] — 2026-08-17

### Added
- `bin/chrome-mcp-launch.sh`: a per-workspace launcher for the Chrome DevTools
  MCP (`chrome-devtools-mcp`). Register it once, user-scoped —
  `claude mcp add chrome -s user -- <repo>/bin/chrome-mcp-launch.sh` — and every
  workspace gets its OWN browser instead of sharing one. The launcher reads its
  real launch directory (`pwd -P`, never `$PWD` — an IDE can leak a stale one
  from another window), derives the workspace slug, and hands Chrome a
  persistent per-slug profile (`~/.chrome-mcp/<slug>`), so agents in different
  workspaces drive separate, isolated browsers — logins preserved — from a
  single registration, with nothing for the agent to choose (the profile follows
  the directory you run `claude` in). This routes around Claude Code collapsing a
  git worktree onto its main repo for MCP config, which makes per-worktree
  registration impossible. Each window is tinted to its workspace's accent color
  (the `titleBar.activeBackground` hex, via Chrome's
  `--install-autogenerated-theme`, which survives the automation launch's
  `--disable-extensions`), so the browsers are distinguishable at a glance.
  Outside a workspace it falls back to a shared `_default` profile. Requires the
  `claude` CLI; remove the old shared `chrome-devtools` server once this is set
  up so a stray extra browser doesn't linger.

## [2.19.0] — 2026-08-14

### Changed
- `ws create` picks a new workspace's color by weighted random over the
  more-isolated half of the palette, instead of the single farthest-point
  color. Each unused color is scored by its distance to the colors already
  live, ranked, the top half kept, and one drawn at random from that half —
  so accents stay well spread from what's live without the pick being
  deterministic. The old strict argmax could only ever return ~7 of the 25
  colors (max-min RGB distance is biased toward the palette's primary-cube
  corners), so back-to-back creates cycled the same handful of hues; all 25
  are now reachable.

## [2.18.0] — 2026-08-14

### Added
- `TEST_MEMORY_LIMIT` (default `1G`): the `memory_limit` `ws test` passes to
  php. The CLI php.ini default is often 128M, which a full suite exhausts
  partway through — surfacing as an "Allowed memory size exhausted" fatal
  rather than a test failure.

### Fixed
- `ws mr` aborted with `branch\xe2: unbound variable` instead of pushing, so an
  MR could only be opened after pushing the branch by hand. The log line before
  the push interpolated `"$branch…"`, and bash 3.2 — still `/bin/bash` on
  macOS — reads the first byte of the following multibyte ellipsis as part of
  the variable name in a UTF-8 locale. That name is unset, which `set -u` makes
  fatal. Braced to `${branch}`; this was the only such interpolation in the
  tree.
- A failed push in `ws mr` now prints git's own output instead of swallowing it
  behind "push failed — resolve it and re-run", which named no cause and left
  nothing to act on. The push still runs once; its output is captured and
  replayed only on failure.
- `ws serve` now preserves the URL scheme when pointing a workspace `.env` at
  its own host, instead of matching `https://` only. An `http://` entry — which
  is how `BASE_URL` is written, because that exact string is the registered
  OAuth redirect URI — was left pointing at the main host, so the workspace
  authenticated against main and login or API calls failed in ways that look
  like anything but an env problem.
- `ws serve`: the backend worktree's `public/storage` now links the
  WORKTREE's own `storage/app/public` instead of the main repo's. Laravel
  writes uploads to the worktree's storage (filesystem roots resolve against
  `base_path`), so the old main-pointing link made every upload saved in a
  workspace 404 the moment it was stored — while old main-side files kept
  serving. serve seeds main's existing uploads into the worktree once
  (no-clobber copy, so the shared main DB's older records still resolve) and
  heals a link that is wrongly aimed — including the one earlier ws versions
  and the legacy post-checkout hook created — or that no longer resolves, on
  every run, so a plain `ws serve` repairs existing workspaces.

## [2.17.0] — 2026-08-12

### Added
- `post-create` lifecycle hook: `ws create` runs every executable in
  `$WSM_HOOKS_DIR/post-create/` after the workspace is provisioned and its
  `.code-workspace` is written, before the IDE opens — for machine-specific
  setup steps. A failing hook only warns; it never undoes the create. The
  context is exported (`WS_SLUG`, `WS_SESSION_DIR`, `WS_FRONTEND`, `WS_BACKEND`,
  the dir names, and `WS_WORKSPACE_FILE`). Shipped example
  `post-create/init-planning.sh` gives a workspace a session-local, git-ignored
  `planning/` dir and adds it to the VS Code window; the updated
  `pre-remove/backup-planning.sh` archives that dir on teardown.

## [2.16.1] — 2026-08-07

### Fixed
- `ws share` now rewrites the `Host` header to the target's own domain
  (`--host-header`). Valet is name-based virtual hosting, but ngrok forwards the
  ngrok domain as `Host` by default — which matched no site, so nginx served its
  default server (main) or a "Not Found" page instead of the intended workspace.
  (`valet share` sets this for you, which is why it only bit hand-rolled tunnels.)

## [2.16.0] — 2026-08-07

### Added
- `ws share [SLUG]`: expose a served workspace — or main — to the internet
  through your reserved ngrok domain, like `valet share`. Runs in the
  foreground; the public URL is live only while the command runs (Ctrl-C stops
  it), so there's no state to track and free ngrok's one-tunnel limit is a
  non-issue. Defaults to the workspace you're in, else main; `main`/`0` forces
  main. Config: `NGROK_DOMAIN` (your reserved domain, required),
  `NGROK_MAIN_UPSTREAM` (how main is reached; workspaces are derived), `NGROK_BIN`.

## [2.15.0] — 2026-07-30

### Changed
- `ws create` assigns the workspace color by farthest-point selection: the
  unused palette color with the greatest minimum RGB distance to every color
  already in use. Accents stay maximally spread as workspaces accumulate
  (~36° apart at 10 live, ~18° at 20) instead of a plain random pick that could
  land two look-alikes; ties are broken randomly.

## [2.14.1] — 2026-07-30

### Fixed
- `ws create` picked the workspace color with `$RANDOM` inside a command
  substitution, and bash 3.2 seeds `$RANDOM` from the PID there — so back-to-back
  creates walked adjacent palette hues and came out near-identical (a run of
  greens). The index now comes from `/dev/urandom`, so it's genuinely random.

## [2.14.0] — 2026-07-30

### Changed
- `ws create` draws a new workspace's accent color from a cohesive 25-color
  Neon palette (evenly-spaced, high-saturation hues) and no longer reuses a
  color another open workspace is already wearing — it picks an unused one, so
  workspaces stay visually distinct in `ws list`, the title bar, and the banner.
  It only recycles once more than 25 are live at the same time.

## [2.13.0] — 2026-07-29

### Added
- Lifecycle hooks: `ws remove` runs every executable in
  `$WSM_HOOKS_DIR/pre-remove/` after you confirm and before it deletes anything
  (both worktrees still present), so you can splice in machine-specific steps —
  a failing hook aborts the teardown, so nothing is lost. The context is
  exported (`WS_SLUG`, `WS_SESSION_DIR`, `WS_FRONTEND`, `WS_BACKEND`, and the
  repo dir names); the hooks dir is gitignored like `config.sh`, with templates
  under `hooks.example/` (including a `backup-planning.sh` that archives a
  workspace's backend `planning/` before teardown). Each hook gets the usual
  spinner/✓ step, with its own output shown under `-v` and on failure.

## [2.12.0] — 2026-07-27

### Added
- `WS_BANNER_COLORS` config controls the `ws list` wordmark banner's gradient:
  `ws-colors` (default) fades it through your current workspaces' accent colors
  in list order — falling back to the static fade until at least two colored
  workspaces exist; `recent-commits` fades through this repo's last 3 commit
  colors (first 6 hex of each SHA), so the banner shifts as commits land;
  `static` keeps the fixed pink→sky brand fade (same as `ws help`).
- `ws_grad` gained a multi-stop mode: when `WSM_GRAD_STOPS_*` hold two or more
  colors it fades through all of them, not just the two brand endpoints.

## [2.11.0] — 2026-07-27

### Added
- `MR_DRAFT` config (default `true`) controls whether `ws mr` creates merge
  requests as drafts. With `false`, MRs are created ready for review. The new
  `ws mr --draft` forces a draft and `ws mr --nd` forces no-draft, each
  overriding the config for that run (giving both is an error).

## [2.10.0] — 2026-07-27

### Added
- `ws serve` prepends a per-workspace prefix (the subdomain, hyphens mapped to
  underscores) to each app's `STORAGE_PREFIX`, so a workspace's cookies and
  localStorage keys can't collide with main's or another workspace's on setups
  that share the parent cookie domain — `bookings_admin_` -> `cu_1234_bookings_admin_`.
  Applied on fresh envs and re-pinned on kept ones; idempotent. Existing
  workspaces pick it up on their next `ws serve` (one re-login per workspace as
  cookies move to the new names).

### Fixed
- `ws serve`: a missing `STORAGE_PREFIX` line no longer aborts the whole serve
  under `set -euo pipefail` (guarded the `grep | tail | cut` lookup with `|| true`).
- `ws serve --dry-run` no longer mutates worktree `.env` files — the kept-env
  path used to re-pin HOST/PORT for real; it now prints a `[dry-run] keep …` line.

## [2.9.1] — 2026-07-27

### Fixed
- `ws remove` accepts a `ws list` index (the # column), like `ws open` — so
  `ws remove 3` works; `0`/`MAIN` are refused, out-of-range errors clearly.
  Previously a number was treated as a literal slug: it "removed" a phantom
  workspace and printed a full set of ✓ steps while touching nothing.
- `ws remove` output is honest: a bogus slug now errors `Workspace not found`
  instead of running the teardown over nothing, and each ✓ (worktree removed,
  branches deleted) prints only when that step actually did something.
- `ws serve` heals a symlinked frontend `node_modules` instead of trusting it:
  the old `[[ -d ]]` check followed a symlink (e.g. pointed at the main clone),
  skipped `yarn`, and left the worktree unservable. Any symlink is now replaced
  with a real install. Gave the backend `node_modules` the same dangling-symlink
  guard `vendor` already had, so all deps handlers are consistent.

## [2.9.0] — 2026-07-23

### Added
- `ws create <slug> [BASE_BRANCH@REMOTE]`: the optional base argument now
  accepts `branch@remote` to cut the new worktree branches from a branch on a
  non-origin remote (e.g. a bot branch pushed to a fork). The `@` suffix is
  only treated as a remote when a remote of that name is configured in one of
  the repos, so branch names containing `@` keep working. An explicit
  `@REMOTE` base is always fetched first and resolved strictly to
  `<remote>/<branch>`, applied per repo, falling back to the configured base
  (with a warning) in a repo where the branch doesn't exist.

## [2.8.1] — 2026-07-23

### Changed
- `ws remove` reports worktree teardown as one step per repo ("removing
  frontend worktree (anny-ui)", then backend) instead of a single combined
  step. Removing a served worktree deletes its cloned `vendor/` and installed
  `node_modules/`, so the old single step could sit silent for seconds and
  read as stuck.

## [2.8.0] — 2026-07-23

### Added
- `ws mr`: `MR_ASSIGNEE` config sets a default GitLab assignee (a username or
  comma-separated list) for newly created MRs, via `glab mr create --assignee`.
  Empty by default; existing MRs are left untouched.
- `ws mr --nd`: create the MR ready for review instead of as a draft (the
  default stays draft).

## [2.7.0] — 2026-07-23

### Added
- `ws mr [SLUG] [--fe|--be|--all] [--target <branch>]`: for each repo of a
  workspace, open its GitLab merge request or create a draft — but only where
  the branch is actually ahead of its target, so a repo with nothing to merge
  is skipped and the two sides are handled independently. The target defaults
  per repo to the branch it was cut from (`FRONTEND_BASE_BRANCH` /
  `BACKEND_BASE_BRANCH`, both `main` by default); `--target` overrides. The
  branch is pushed first when the remote is missing or behind, and glab auth
  (`GITLAB_TOKEN` or `glab auth login`) is checked up front rather than failing
  after the push. `--dry-run` shows the plan without pushing or touching GitLab.
- `ws list` shows the current version, centered in grey under the wordmark
  banner. TTY-only — the plain piped output is unchanged.

## [2.6.0] — 2026-07-22

### Added
- `ws status [SLUG]`: a workspace health report styled to match `ws list` and
  `ws serve` — the workspace's own accent swatch over the brand gradient rule,
  then a frontend and a backend block. Each shows branch, git state, and its
  running servers: the served apps' dev-server liveness on the frontend, the
  Horizon queue worker on the backend. Only served apps appear (no more
  panels/outlook noise), and dependency checks (node_modules, vendor, cognitor
  key, test DB) move to `--json`, which emits the full machine-readable report.
  With no SLUG it reports the workspace you're in; from anywhere else a
  one-line-per-workspace overview, which `--all` forces. MR links per repo are
  a network call, so they're behind `--mr`; `TASK_URL_TEMPLATE` adds a tracker
  link. The default report is local and ~0.5s.

## [2.5.0] — 2026-07-21

### Added
- One definition of the workspace's terminal tabs, shared by every terminal.
  The app tabs are derived — one `yarn serve-<app>` per served app, since
  serving those is what `ws serve` does — and everything else is declared in
  the new `SESSION_TABS` config as `"NAME:frontend|backend:COMMAND"`: queue
  workers, schedulers, however many agents you want, in whichever repo, or
  none. Only the first two colons split, so a command may contain them
  (`php artisan schedule:work`). The default is a queue worker plus one agent
  per repo, since an agent inherits the conventions of the directory it starts
  in. `POST_CREATE_TERMINALS` overrides the whole set instead of being the only
  way to define it, and each tab carries its own cwd so commands no longer need
  a `cd` prefix.
- `ws create` no longer tells you to start the dev servers it just started. The
  landing box's `start it with: cd … && yarn serve-<app>` hand-over is right
  for a bare `ws serve`, which starts nothing, but after `ws create` the
  session terminals are already running those commands — following the advice
  would start a second copy on a port the first one holds. `create` now tells
  `serve` (a separate process, so it can't otherwise know) that terminals are
  coming, and the box says so instead.
- `ws remove` deletes the Warp launch configuration `ws create` wrote for the
  workspace. Without it every workspace ever created left a file behind in
  `~/.warp/launch_configurations/`, cluttering Warp's launch-config picker
  permanently.

## [2.4.0] — 2026-07-20

### Changed
- Test-DB provisioning got proper spinner/check steps: `ws create` shows
  "✓ test DB ready (<name>)", `ws remove` shows "✓ test DB dropped (<name>)".
  The ✓ is honest — any skipped or failed DDL prints its warning instead of a
  checkmark (helpers stop the spinner before warning so nothing gets eaten).

### Fixed
- The Source Control ignore-list sync now covers the main workspace
  (`MAIN_WORKSPACE_FILE`) as well, not just the session workspaces — its VS Code
  window listed every task worktree of both repos, since it lives outside
  `WORKSPACES_ROOT` and the sync loop never visited it. It now shows only the
  two main clones. Set `SYNC_MAIN_WORKSPACE=false` to leave that file untouched
  (the sync rewrites it as plain JSON, dropping comments and custom
  formatting).
- `ws serve`: the backend's own JS dependencies are now provisioned too —
  `node_modules` is cloned from the main repo exactly like `vendor/`. Without
  it, `php artisan horizon:watch` died in every worktree (chokidar, via mjml,
  couldn't resolve) and mail rendering lacked mjml. Warn-only when the main
  repo has no `node_modules`; existing workspaces pick it up on the next
  `ws serve`.

## [2.3.0] — 2026-07-20

### Added
- Per-workspace test databases: `ws create` provisions an empty MySQL DB per
  workspace (`<TEST_DB_PREFIX>_<short-label>`, e.g.
  `anny_bookings_test_cu_1234`), `ws remove` drops it, and the new `ws test
  [slug] [phpunit args…]` runs the backend suite against it — so concurrent
  test runs in different workspaces can't `migrate:fresh` over each other.
  Works because phpunit.xml declares `DB_DATABASE` without `force="true"`, so
  the exported variable wins. Fails closed: no isolated DB → no run, never a
  silent fallback to the shared DB. Dropping is guarded hard (tool-derived
  names only, prefix+suffix pattern, dev DB / shared DB / system schemas
  denylisted) — a skipped drop always beats a wrong one. Config:
  `TEST_DB_ENABLED` (default true), `TEST_DB_PREFIX/HOST/USER/PASSWORD`;
  disabled = exactly the old behavior.

## [2.2.1] — 2026-07-20

### Fixed
- `ws remove`: self-heals from half-deleted worktrees (directory present but
  its `.git` link gone — e.g. after an interrupted removal). Stale
  registrations are pruned before the worktree/branch steps, since they fail
  `git worktree remove`'s validation and pin the branch against deletion; a
  branch that still can't be deleted warns instead of aborting the teardown.
- `ws list`: long branch names in the MAIN row are elided like workspace
  slugs already were (each branch individually when the repos disagree), so
  they can't stretch the WORKSPACE column and push SERVE URL off-screen.

## [2.2.0] — 2026-07-20

### Added
- `ws create` now serves the workspace for non-VS-Code setups. The
  `.code-workspace` tasks block only ever fires in VS Code, so since IDEs became
  configurable in 2.1.0 a Zed/PhpStorm user finished `ws create` with an
  unserved workspace and nothing saying why. `ws create` now runs `ws serve`
  itself when either IDE isn't vscode, matching the zero-step VS Code flow.
  `--neanderthal` still skips it, and an all-VS-Code workspace is untouched.
- `POST_CREATE_TERMINALS` config (default empty): commands auto-started in
  their own terminal tabs after `ws create` — the non-VS-Code counterpart to
  the tasks block, e.g. `yarn serve-<app>` per app plus an agent.
  `$WT_FRONTEND` / `$WT_BACKEND` are substituted with the session worktree
  paths at runtime — single-quote the entries so the literal `$WT_…` survives
  config loading. The new `TERMINAL_APP` setting picks the terminal:
  `terminal` (default, via `osascript`) or `warp` (via a generated launch
  configuration — Warp's URL scheme can't carry commands). Skipped entirely
  for all-VS-Code workspaces, which would otherwise start every dev server
  twice and collide on ports.

## [2.1.1] — 2026-07-20

### Fixed
- `ws serve`: re-pin `HOST`/`PORT` in an app's `.env` even when the file already
  exists. The "keep the existing env" guard returned before the port rewrite, so
  any `.env` already in the worktree — dropped by an editor, a worktree hook, or
  an earlier checkout — kept the main repo's port while nginx proxied to the
  workspace's. The result was a permanent 502 that looked like success from
  every angle: serve printed "envs copied successfully", `ws list` showed the
  workspace as served, and the dev server started cleanly on the wrong port.
  Only `--force` fixed it, and nothing said so. Everything else in the file is
  still preserved.
- `ws serve`: `set_env_var` no-ops when the exact `KEY=value` line is already
  present, so the HOST/PORT re-pin on every serve run doesn't bump the `.env`
  mtime — a running dev server watching the file would restart for nothing.

## [2.1.0] — 2026-07-17

### Added
- Configurable IDEs: new `FRONTEND_IDE` / `BACKEND_IDE` config settings
  (default `vscode`; also `phpstorm`, `webstorm`, `zed`). `ws open` and
  `ws create` open the workspace in the configured IDE(s): the same IDE on
  both sides opens ONE combined window (vscode: the `.code-workspace`; zed:
  one multi-folder window; phpstorm/webstorm — no multi-root projects — the
  session dir as a single project), while different IDEs open each worktree
  separately in its own IDE. Each IDE needs its CLI launcher on `PATH`
  (`code` / `phpstorm` / `webstorm` / `zed`); a missing one fails with an
  install hint.

## [2.0.0] — 2026-07-16

The tool is now simply **workspaces** — new single-row wordmark with a
gradient racing stripe, a redesigned `ws list`, and everything the 1.3–1.7
series built up to (auto-serve terminals, badged favicons, `ws open`,
`ws trust`, base-branch stacking). No breaking changes; the major bump marks
the identity change.

### Added
- `ws open 0` (or `ws open MAIN`) opens the main workspace: the new optional
  `MAIN_WORKSPACE_FILE` config names its .code-workspace; without it, both
  main repos open together in one new VS Code window. `ws list` numbers the
  MAIN row 0 and links its name to that file.

### Changed
- The in-tool wordmark is now "WORKSPACES" (one banner row instead of the
  stacked "WORKSPACE MANAGEMENT" two-row block) — the tool goes by the
  command's own name; the repo, sudoers file, and XDG config path keep the
  long name.
- `ws list` got a redesign: the wordmark banner over a rounded box-drawing
  table (`#` / `Workspace` / `Serve URL`), with a spinner while the rows are
  collected. The color swatch moved into the Workspace column next to the
  clickable name, and the current workspace is starred in the `#` column.
  Piped output keeps the plain aligned column format (and `--quiet` is
  untouched), so scripts keep working.

## [1.7.0] — 2026-07-16

### Added
- `REQUIRE_CONFIRM_REMOVE` config (default `true`): set to `false` to skip
  `ws remove`'s "Continue? [y/N]" prompt. Only the prompt — the
  protected-branch guard and the uncommitted/unpushed-work check still apply.
- `ws trust`: one-time sudoers drop-in (like `valet trust`) that allows
  exactly `nginx -t` and `nginx -s reload` without a password — the password
  is entered once to install the rule and never stored. Every nginx-touching
  command (`ws serve`, `ws remove`, and thus `ws create`'s auto-serve
  terminal) skips its sudo prompt when the rule is present, via one shared
  check (a `sudo -v` would still prompt despite the command-scoped rule, so
  it's bypassed, not attempted). `ws trust --revoke` removes the rule; the
  generated file is visudo-validated before it touches /etc/sudoers.d.

## [1.6.0] — 2026-07-16

### Added
- `ws open <N|slug>`: open a workspace's VS Code window by its `ws list` row
  index (or slug) — just the editor, no other side effects. `ws list` gained
  a `#` column with the row numbers; both commands enumerate workspaces
  through one shared helper so the indices can't drift apart.

## [1.5.0] — 2026-07-16

### Added
- `ws create <name> [BASE_BRANCH]`: base the new workspace branches on an
  existing branch instead of the configured base — e.g. to stack follow-up
  work on a feature still in review. Applied per repo where the branch exists
  (locally or on origin); a repo without it falls back to its configured base
  with a warning, and the "branches created from" milestone spells out both
  bases when they differ. Missing in both repos is an error.

### Removed
- Homebrew packaging (`packaging/`, `PACKAGING.md`, README install section):
  the tap was unused — everyone installs via git clone + `install.sh`. The
  `vinson-vinson-vinson/homebrew-tap` repo is orphaned by this and can be deleted.

## [1.4.0] — 2026-07-16

### Added
- `ws serve`: browser-tab favicons in served workspaces are badged with the
  workspace's accent color — the app's own icon shrunk to the middle with a
  ring around it in the workspace color (same as the VS Code title bar and
  the `ws list` swatch). Icons are generated per app into the session dir
  (`.favicons/`, pure python3 — no image tooling) and nginx shadows the apps'
  `/_favicons/` icon URLs with exact-match locations; the repos are never
  touched.

### Fixed
- `ws serve`: sudo is requested *before* the nginx block is rewritten. A
  denied/cancelled sudo used to leave the new block on disk unreloaded — and
  every later run then judged the routing "unchanged" and never reloaded it.
- `ws serve`: `/storage/*` URLs (gallery images, logos — user uploads) 404ed
  in served workspaces because the worktree has no `public/storage` link and
  the workspace nginx block serves static files straight from `public/`.
  serve now links `public/storage` to the main repo's `storage/app/public`,
  matching the shared main DB whose records point at main's uploads.

## [1.3.2] — 2026-07-16

### Added
- `EXTRA_WORKSPACE_FOLDERS` config: an array of absolute paths (e.g. shared
  local packages like `~/Projects/packages/laravel-integrations`) appended as
  additional folders to every generated `.code-workspace`. Paths missing on
  the machine are skipped with a warning.

## [1.3.1] — 2026-07-16

### Added
- `NO_OPEN_AFTER_CREATE` config: with `true`, `ws create` builds the workspace
  as usual but doesn't launch VS Code at the end (and no longer requires the
  `code` CLI).
- `USE_REMOTE_MAIN` config: with `true`, `ws create` fetches
  `origin/<base-branch>` in both repos and cuts new workspace branches from
  the live remote instead of the possibly-stale local checkout. A failed
  fetch (e.g. offline) degrades to the last-fetched origin state with a
  warning. New branches are created `--no-track`.

## [1.3.0] — 2026-07-16

### Added
- `ws create` writes VS Code tasks into the `.code-workspace`: on folder open,
  one terminal runs `ws serve`, and when it finishes one terminal per default
  app starts `yarn serve-<app>`. All three share a split panel. Opt out per
  workspace with `ws create -n|--neanderthal`.
- `ws list`: workspace names are clickable (OSC 8 `file://` hyperlinks) and
  open the workspace in VS Code.

### Changed
- `ws serve`: backend vendor clone and yarn install are separate
  spinner/checked steps ("backend vendor cloned", "yarn installed"); yarn's
  output is hidden unless `-v` or the install fails.

## [1.2.0] — 2026-07-16

### Changed
- Slow steps (worktree creation, env copying, nginx reload, SCM ignore sync)
  run behind spinners that resolve into their milestone checks.

## [1.1.0] — 2026-07-15

### Added
- Gradient wordmark banner; condensed command output down to milestone checks.

### Fixed
- `ws serve`: seed the Cognitor JWT key the backend `.env` actually points at
  (missing key made every authenticated request 500).
- `ws serve`: a missing Cognitor key counts as incomplete dependencies — the
  run warns and exits non-zero instead of claiming success.
- `ws serve`: clone the backend vendor before the (slow, network-dependent)
  yarn install so an interrupted install can't leave the backend unbootable;
  exit code reflects degraded runs.

## [1.0.0] — 2026-07-13

### Added
- Unified `workspaces` CLI (alias `ws`) with subcommands `create`, `list`,
  `serve`, `remove`, `sync` — replaces the separate per-action scripts.
- `ws sync` + automatic VS Code Source Control ignore-list syncing, so each
  workspace window only shows its own two repos instead of every worktree.
- `ws list`: aligned table with color swatches, current-workspace marker, and
  served-URL links.

### Changed
- Consistent "workspaces" naming throughout (formerly "worktrees").
- The `.code-workspace` file lives inside the session directory, making each
  workspace self-contained.

## [0.1.0] — 2026-07-06

### Added
- Initial tagged release: per-task git-worktree workspaces cutting matching
  branches across both repos (`anny-ui` + `bookings-api`), VS Code workspace
  generation with per-workspace title-bar colors, serving workspaces at their
  own `<sub>.anny.dev` subdomain via Laravel Valet/nginx, Cognitor key
  seeding, `install.sh`, and Homebrew tap packaging.

[Unreleased]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.28.0...HEAD
[2.28.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.27.0...v2.28.0
[2.27.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.26.0...v2.27.0
[2.26.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.25.0...v2.26.0
[2.25.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.24.0...v2.25.0
[2.24.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.23.1...v2.24.0
[2.23.1]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.23.0...v2.23.1
[2.23.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.22.1...v2.23.0
[2.22.1]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.22.0...v2.22.1
[2.22.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.21.1...v2.22.0
[2.21.1]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.21.0...v2.21.1
[2.21.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.20.0...v2.21.0
[2.20.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.19.0...v2.20.0
[2.19.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.18.0...v2.19.0
[2.18.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.17.0...v2.18.0
[2.17.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.16.1...v2.17.0
[2.16.1]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.16.0...v2.16.1
[2.16.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.15.0...v2.16.0
[2.15.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.14.1...v2.15.0
[2.14.1]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.14.0...v2.14.1
[2.14.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.13.0...v2.14.0
[2.13.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.12.0...v2.13.0
[2.12.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.11.0...v2.12.0
[2.11.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.10.0...v2.11.0
[2.10.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.9.1...v2.10.0
[2.9.1]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.9.0...v2.9.1
[2.9.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.8.1...v2.9.0
[2.8.1]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.8.0...v2.8.1
[2.8.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.7.0...v2.8.0
[2.7.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.6.0...v2.7.0
[2.6.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.5.0...v2.6.0
[2.5.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.4.0...v2.5.0
[2.4.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.3.0...v2.4.0
[2.3.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.2.1...v2.3.0
[2.2.1]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.2.0...v2.2.1
[2.2.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.1.1...v2.2.0
[2.1.1]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.1.0...v2.1.1
[2.1.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v2.0.0...v2.1.0
[2.0.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v1.7.0...v2.0.0
[1.7.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v1.6.0...v1.7.0
[1.6.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v1.5.0...v1.6.0
[1.5.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v1.4.0...v1.5.0
[1.4.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v1.3.2...v1.4.0
[1.3.2]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v1.3.1...v1.3.2
[1.3.1]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v1.3.0...v1.3.1
[1.3.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/vinson-vinson-vinson/workspace-management/compare/v0.1.0...v1.0.0
[0.1.0]: https://github.com/vinson-vinson-vinson/workspace-management/releases/tag/v0.1.0
