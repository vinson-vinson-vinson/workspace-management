# workspace-management

> **macOS only** (for now). It relies on BSD `sed`, `open`, the `code`
> CLI, and Laravel Valet. Linux support isn't there yet.

**TL;DR** — `ws create <slug>` spins up an isolated workspace (frontend + backend
git worktrees on their own branch) and opens VS Code; `ws serve` puts it on its
own local subdomain; `ws list` shows them; `ws remove` tears it down. Run several
tasks in parallel without them colliding.

A "workspace" is one self-contained session directory holding a **frontend** and
a **backend** worktree of two sibling repos, cut from the same branch, plus the
VS Code workspace file that opens them together (see
[Directory structure](#directory-structure)).

The tooling was extracted from a specific two-repo setup (a Nuxt-style
multi-app frontend + a Laravel/PHP backend, served through Laravel Valet), but
**all machine- and project-specific values live in a single `config.sh`**, so it
adapts to your own repos, branches, domain, and app layout.

## Requirements

- **macOS** — required for now; it uses BSD `sed` (`sed -i ''`), `open`, and the `code` CLI.
- **git** with worktree support.
- **VS Code** with the `code` command on your `PATH` (for `ws create`).
- **python3** — for `ws sync`, `ws stats`, `ws envdiff` (and the env report in
  `ws remove`), `ws mr`, `ws status`, and the tinted favicons of `ws serve`;
  usually already present. Steps that need it degrade with a warning where they
  can (sync, favicons); stats and envdiff require it.
- For `ws serve` only: **Laravel Valet** (nginx + a wildcard cert for
  your domain), `nginx`, `yarn`, and `sudo` access to reload nginx. If you don't
  serve workspaces you can ignore that command entirely.

## Install

You get two command names — `workspaces` and its short alias **`ws`** — and you
supply a machine-specific `config.sh` (see [Configuration](#configuration)).

Before it works, edit at least these in `config.sh`: **`ROOT_DIR`** (where your
two repos live), **`WORKSPACES_ROOT`** (where session worktrees get created,
usually `$ROOT_DIR/workspaces`), and — if you use `ws serve` — **`BASE_DOMAIN`**.
Use a reserved dev TLD like `.test` (e.g. `anny.test`) rather than `.dev`: `.dev`
is a real, HSTS-preloaded TLD and browsers force HTTPS on it, which fights local
serving.

```bash
git clone git@github.com:vinson-vinson-vinson/workspace-management.git
cd workspace-management

# Copy the template and edit it for your machine.
cp config.example.sh config.sh
$EDITOR config.sh

# (optional) put the command on your PATH — adds `workspaces` and `ws`:
./install.sh                 # symlinks into ~/.local/bin (override: ./install.sh ~/bin)
```

The `workspaces` command is committed executable, so a fresh clone runs directly
(`./workspaces help`) with no `chmod`. `install.sh` symlinks `workspaces` and
`ws` into a bin directory; the symlinks point back at the checkout, so `git pull`
updates the command in place. If `~/.local/bin` isn't on your `PATH`, `install.sh`
tells you the line to add.

## Configuration

`config.sh` is gitignored, so your local paths never get committed. `workspaces`
finds its config in this order:

1. `$WSM_CONFIG`, if set (explicit override)
2. `config.sh` next to the `workspaces` command (git-clone / `install.sh` layout)
3. `~/.config/workspace-management/config.sh` (`$XDG_CONFIG_HOME`)

```bash
WSM_CONFIG=~/dotfiles/wsm.config.sh ws list   # override anytime
```

Every setting is documented inline in [`config.example.sh`](config.example.sh).
The essentials:

| Setting | Meaning |
| --- | --- |
| `ROOT_DIR` | Directory holding your two repos and `workspaces/`. |
| `FRONTEND_DIR_NAME` / `BACKEND_DIR_NAME` | Directory names of the two repos. |
| `FRONTEND_REPO` / `BACKEND_REPO` | Full paths to the main clones. |
| `WORKSPACES_ROOT` | Where session worktrees are created. |
| `FRONTEND_BASE_BRANCH` / `BACKEND_BASE_BRANCH` | Branch new worktrees are cut from. |
| `FRONTEND_BRANCH_PREFIX` / `BACKEND_BRANCH_PREFIX` | Prefix namespacing the shared branch name per repo: with `FRONTEND_BRANCH_PREFIX="admin-next/"`, workspace `CU-1234_x` puts the frontend on `admin-next/CU-1234_x` and the backend on `CU-1234_x`. Used by `create`, `open` and `remove`; idempotent (`admin-next/CU-1234_x` typed in is the same workspace, never `admin-next/admin-next/…`); a branch cut before the prefix is still found under its bare name. Default empty. |
| `FRONTEND_REMOTE` / `BACKEND_REMOTE` | Git remote each repo fetches from and pushes to (both default to `origin`). Per repo, so a forked frontend and an upstream backend both work. `--remote <name>` on `create`/`open`/`mr` overrides both for one run. |
| `FRONTEND_IDE` / `BACKEND_IDE` | IDE each repo opens in: `vscode` (default), `phpstorm`, `webstorm`, or `zed`. Same value → one combined window; different values → separate windows per worktree. |
| `TASK_ID_PREFIX` | Prefix that marks a "task" workspace (default `CU`, for ClickUp). |
| `BASE_DOMAIN`, `ADMIN_PATH`, `PORT_RANGE_START`, `VALET_*` | `ws serve` routing. |
| `APPS`, `DEFAULT_APPS` | Frontend app registry (`key:dir:route:port-offset`). |
| `ISOLATED_HORIZON` | `true`: each workspace gets its own Redis/Horizon prefixes (`ws serve` sets `REDIS_PREFIX` and `HORIZON_PREFIX` in its backend `.env`), so each workspace's `artisan horizon` works only that workspace's jobs and several run side by side. `false` (default): one shared set of queues, as before. |

**Task vs. plain slugs.** A `CU-1234_my-feature` slug
(`<TASK_ID_PREFIX>-<id>_<feature>`) gets a short subdomain from the task id
(`cu-1234.<domain>`); any other name (`admin-test`, `my-feature`) is served under
a subdomain derived from the whole slug. Both are created, served, and removed
the same way — the only thing `serve`/`remove` refuse is a worktree on a
protected base branch, so your main checkout is never touched.

## Workflow and commands

Typical flow — `create` → `serve` → `list` → `remove`:

1. **create** — cut matching branches in both repos into one session dir; VS Code
   opens and auto-starts one terminal each for `ws serve` and the default apps'
   `yarn serve-<app>` dev servers (opt out with `--neanderthal`).
2. **serve** (optional) — the workspace answers on its own subdomain. Only the
   self-domain and dev-server ports are rewritten, so the DB, keys, and shared
   infra keep pointing at your main setup. Then start the dev servers it prints.
3. **list** — see what's live and where.
4. **remove** — reverses everything, guarding against unpushed work.

Everything is one command, `workspaces` (alias `ws`), with subcommands:

| Command | What it does |
| --- | --- |
| `ws create <slug> [base[@remote]]` | Create (or reopen) a workspace: add both worktrees, write a `.code-workspace`, open the configured IDE(s) (`FRONTEND_IDE`/`BACKEND_IDE`, VS Code by default). An optional second argument bases the branches on an existing branch instead of the configured base; `branch@remote` takes it from another git remote (e.g. a bot branch on a GitHub fork). When that's VS Code, it auto-runs `ws serve` and then `yarn serve-<app>` per default app, each in its own terminal; `--neanderthal` skips those tasks. With another IDE, or with no window (`NO_OPEN_AFTER_CREATE=true`), create runs `ws serve` itself and opens those terminals in `TERMINAL_APP` (Terminal or Warp) instead. With `DEV_SERVERS_ON_VSCODE_OPEN=true` (VS Code, no window) it skips the `yarn serve-<app>` terminals; opening the VS Code window later starts them. |
| `ws list` (or bare `ws`) | List all workspaces, star the one you're in, link each served one to its landing URL. The `#` column numbers the rows for `ws open`. |
| `ws status [slug] [--all] [--json]` | Health report for one workspace: branches, git state, served URL, dev servers, horizon, and (`--json` only) the dependency checks. `--mr` adds each repo's MR link (network calls; with `--all`, one MR listing per repo). With no slug outside a workspace, or with `--all`, a one-line-per-workspace table; `--all --json` prints the full report of every workspace as one JSON array (a workspace that can't be reported appears with an `error` field). The JSON shape follows the arguments, not the directory: `--json` outside a workspace needs a slug or `--all`. |
| `ws open <N\|slug>` | Open a workspace by its `ws list` index (or slug) in the IDE(s) named by `FRONTEND_IDE`/`BACKEND_IDE` — VS Code by default, or PhpStorm/WebStorm/Zed. Same IDE on both sides → one combined window; different IDEs → each worktree opens separately. Index 0 (or `MAIN`) opens the main workspace (`MAIN_WORKSPACE_FILE`, or both main repos). A **slug with no workspace behind it is created first** when its branch exists in at least one repo (locally or on the remote, each repo's `*_BRANCH_PREFIX` applied): that branch is checked out, and the other repo gets a new one of the same name cut from its base. With no branch in either repo it asks `Create them as new work? [y/N]` before cutting both from their bases; with no terminal it creates nothing unless `--yes` is given. `--no-create` opts out; `--remote`/`--base` say where the branch comes from and what the missing side is cut from. This is what makes an `ws://open/<slug>` link work on a machine that has never seen that workspace. |
| `ws serve [slug]` | Make a workspace reachable at `<sub>.<domain>` via Valet/nginx: rewrite envs, write the nginx block, install deps. Slug defaults to the current directory. Does **not** start dev servers — it prints the `yarn serve-*` commands. |
| `ws recolor [N\|slug]` | Give a workspace a new accent color, drawn from the same picker `ws create` uses (random, from the unused colors farthest from everything live — its own current color included, so the result always looks different). Rewrites only the color keys in the `.code-workspace`; an open VS Code window updates at once. `--color '#rrggbb'` sets an exact color. Slug defaults to cwd. |
| `ws remove [slug]` | Tear a workspace down safely: stop its dev servers and horizon worker (only processes on its own dev ports or its `artisan horizon`, running from inside it), revert routing, remove worktrees, delete branches, clean the session dir. Refuses on unpushed work unless `--force`. Before deleting, runs the `envdiff` report and backs the workspace's `.env` files up to `ENV_BACKUP_DIR/<slug>/` (default `~/Projects/ws_envs`), so keys that only ever lived in the workspace are neither lost nor silently merged into MAIN. Slug defaults to cwd. |
| `ws envdiff [N\|slug]` | What a workspace's `.env` files carry that MAIN's don't: keys MAIN lacks, changed values, commented-out lines, with `ws serve`'s host/port rewrites filtered out. Secret-looking values are masked unless `--show-secrets`. Run it before `remove` to port keys into MAIN by hand; nothing is ever written into MAIN's envs. |
| `ws test [slug] [args]` | Run the backend suite against the workspace's **own** MySQL test DB (created on demand; args pass through to phpunit), so concurrent runs in different workspaces can't `migrate:fresh` over each other. Fails closed: no isolated DB → no run. Slug defaults to cwd. |
| `ws trust` | One-time sudoers rule (like `valet trust`) so `ws serve` can test/reload nginx without password prompts. Covers exactly `nginx -t` and `nginx -s reload`; never stores the password. `--revoke` removes it. |
| `ws url` | Clickable `ws://` deep links: `--install` registers a tiny macOS handler app, `--link <slug>` prints a link to paste into a task or an MR. Following a link runs the matching `ws create`/`open`/`serve` in a new terminal window. See [Deep links](#deep-links). |
| `ws slug <name> [--branch NAME] [--json]` | Print the slug and both branch names `ws create` would use for the same arguments (it takes all of create's arguments), and whether that workspace exists. Local only: no network, no repository access, so it is fast enough for a live preview while typing. Invalid input exits non-zero (`{"error": …}` with `--json`, argument errors included). |
| `ws sync` | Recompute each workspace's VS Code Source Control ignore-list so every window shows only its own two worktrees. Runs automatically on `create`/`remove`. |
| `ws help` / `ws version` | Banner + command overview / print the version. |

Every subcommand takes `--dry-run` (print actions without doing them) and
`-h`/`--help`. Add `-v` for full step-by-step detail.

```bash
ws create CU-1234_my-feature                 # worktrees + VS Code
ws create form-timing cursor/some-branch@github  # base on a branch from another remote
cd workspaces/CU-1234_my-feature && ws serve # serve the one you're in
ws serve CU-1234_my-feature --all-apps       # every app in the registry
ws                                           # list (bare `ws`)
ws remove                                     # tear down (auto-detects slug from cwd)
ws remove CU-1234_my-feature --force          # discard local-only work
```

## Deep links

`ws url --install` builds a small AppleScript app in `~/Applications` and
registers it as the owner of the `ws://` scheme, so a link in a ClickUp task, an
MR description or a chat message can open the workspace for that task:

```bash
ws url --install                                    # one-time
ws url --link CU-1234_my-feature                    # -> ws://create/CU-1234_my-feature
ws url --link CU-1234_my-feature --base CU-1200_parent
ws url --link CU-1234_my-feature --verb open        # -> ws://open/CU-1234_my-feature
ws url --link CU-1234_my-feature --verb open --remote upstream
```

| Link | Runs |
| --- | --- |
| `ws://open?branch=<name>` | `ws open --branch <name>` — workspace named after the branch |
| `ws://create/<slug>?branch=<name>&base=<branch>&remote=<name>&bare=1` | `ws create <slug> [base] [--branch name] [--remote name] [--neanderthal]` |
| `ws://open/<slug>?branch=<name>&remote=<name>&base=<branch>` | `ws open <slug> [--branch name] [--remote name] [--base branch]` |
| `ws://serve/<slug>?all-apps=1` | `ws serve <slug> [--all-apps]` |

**A branch is not a slug.** A workspace slug is a directory name, so it can't
contain `/` — which is exactly what an agent branch like
`cursor/anny-customer-stateless-mcp-05ff` has. The branch therefore travels in
its own `branch` field, and the workspace takes the branch's **last segment**:
that link opens the workspace `anny-customer-stateless-mcp-05ff` with both
worktrees checked out on `cursor/anny-customer-stateless-mcp-05ff`. Since the
branch already names the workspace, the link needs nothing else:

```bash
ws url --link --verb open --branch cursor/anny-customer-stateless-mcp-05ff
# -> ws://open?branch=cursor/anny-customer-stateless-mcp-05ff
```

Pass a slug as well (`ws url --link CU-1234_x --branch cursor/…`) when you want
the workspace called something other than the branch tail — two namespaces with
the same tail (`cursor/foo`, `codex/foo`) would otherwise want the same
workspace.

`remote` and `base` matter on an **open** link too, because opening a slug the
machine doesn't have creates it first (when its branch exists in at least one
repo): they decide which remote the branch is fetched from and what the other
repo's branch is cut from. `remote` is a
remote *name* the repos already have (`FRONTEND_REMOTE`/`BACKEND_REMOTE`), never
a URL — a link can pick between your remotes, it can't introduce one.

The slug can also travel as a query field (`ws://open?slug=<slug>`), which is
what most trackers produce when you build a link in their UI. Clicking a link
opens a terminal (`TERMINAL_APP`: a Terminal.app window, a new Warp window, or
with `warp-tabs` a tab in your current Warp window) running the command, so you
see its output and `serve` can still ask for sudo. `ws url '<link>' --print` resolves a
link to the command without running it.

**What a link cannot do.** A link that reaches you from outside is untrusted
input that ends in an exec, so the verb is a whitelist (`create`, `open`,
`serve`) and every field is validated against a strict character class before it
touches a command line. `remove` is deliberately not linkable — one click should
never be able to tear a workspace down.

One detail worth knowing: the app hard-codes the path of this checkout, so
re-run `ws url --install` if you move it. Following a link needs no permission
grant — the command runs through a generated `.command` file opened with
`open`, not an AppleScript Apple Event, which would put a one-time Automation
consent dialog between the click and the window. `WSM_URL_SCHEME` and
`WSM_URL_APP` override the scheme and the bundle location — Launch Services
only routes links to an app that lives in `~/Applications` or `/Applications`.
Remove it all again with `ws url --uninstall`.

The other deep link needs no handler at all: a served workspace is a plain
`https://<sub>.<domain>` URL, which `ws list` and `ws url --link` both print.

## A Horizon per workspace (`ISOLATED_HORIZON`)

By default every workspace's backend `.env` is a copy of main's, so all of
them (and main) derive the same Redis and Horizon prefixes from `APP_NAME` and
share one set of queues: whichever `artisan horizon` runs takes every job,
with its own code. To run a workspace's jobs with that workspace's code you
had to stop Horizon in one workspace and start it in the other.

With `ISOLATED_HORIZON=true`, `ws serve` writes two lines into the
workspace's backend `.env` (`<sub>` is its subdomain, `cu_1234` for
`CU-1234_x`):

```
REDIS_PREFIX=anny_<sub>_database_
HORIZON_PREFIX=anny_<sub>_horizon:
```

Nothing tells `artisan horizon:watch` which workspace it belongs to: the
directory does. `php artisan …` boots the app in the directory that holds that
`artisan` and reads that directory's `.env`. Started in
`workspaces/CU-1234_x/bookings-api`, Horizon gets that workspace's prefix and
works the keys `anny_cu_1234_database_queues:*`; started in the main clone, it
gets main's. The jobs come from the same file: nginx serves
`https://cu-1234.anny.dev` from that workspace's `bookings-api/public`, so
whatever it dispatches is written under the same prefix. Dispatch and worker
agree because both read the one `.env` of that worktree, and several
workspaces' Horizons run side by side.

Worth knowing:

- A workspace's jobs wait until its own Horizon runs; main's no longer takes
  them.
- Its Redis cache, locks and Horizon dashboard (`/horizon`) are its own too.
  Broadcasting (Pusher), cookie sessions and the shared database are not
  affected.
- The `.env` is read at startup: after the `ws serve` that writes the
  prefixes, restart a Horizon that was already running. Jobs queued earlier
  under the shared keys stay there, for main's Horizon.
- A shell that exports `REDIS_PREFIX` or `HORIZON_PREFIX` overrides the
  `.env` (Laravel prefers the real environment).
- Setting it back to `false` makes the next `ws serve` remove the two lines
  again, but only while they still hold the values it wrote.

## OAuth config: wildcard redirects

A served workspace answers on a subdomain (`cu-1234.anny.dev`) but still
authenticates against your **main** OAuth server. That server must accept the
subdomain as a valid redirect target — otherwise the page loads and then auth
fails with *"authorization is invalid"*. Enable wildcard redirects **per OAuth
client**, once:

1. **Ensure the `allow_wildcard_redirect` column exists** (once per database):

   ```bash
   /opt/homebrew/opt/php@8.4/bin/php artisan migrate
   ```

2. **Set the flag and add the `*.` subdomain variant** to the client's existing
   redirect URL:

   ```sql
   UPDATE oauth_clients
   SET redirect = 'https://anny.dev/admin/login/callback,https://*.anny.dev/admin/login/callback',
       allow_wildcard_redirect = 1
   WHERE name = 'admin';
   ```

   The existing URL is kept; the `*.` variant is added alongside it. Repeat for
   each client, using that client's own callback path.

## Hooks

Splice machine-specific steps into a command's lifecycle with **hooks** — small
executable scripts the tool runs at a defined point. Two events:

| Event | When it runs |
| --- | --- |
| `post-create` | During `ws create`, after the workspace is provisioned and its `.code-workspace` is written, **before the IDE opens**. A failing hook only **warns** — it never undoes the create. |
| `pre-remove` | During `ws remove`, after you confirm and **before anything is deleted** (both worktrees still exist). A hook that exits non-zero **aborts** the removal, so nothing is lost. |

Hooks live in `$WSM_HOOKS_DIR/<event>/` (default `hooks/` next to the command),
which is **gitignored** — like `config.sh`, it's yours per machine. The repo
ships templates under [`hooks.example/`](hooks.example/); copy them in and mark
them executable to enable:

```bash
cp -R hooks.example/ hooks/
chmod +x hooks/**/*.sh
```

Every executable file in the event dir runs in lexical order. Each is a normal
process; the tool exports the context it needs:

| Variable | Meaning |
| --- | --- |
| `WS_SLUG` | The workspace slug. |
| `WS_SESSION_DIR` | The session directory (parent of both worktrees). |
| `WS_FRONTEND` / `WS_BACKEND` | The two worktree paths. |
| `WS_FRONTEND_DIR_NAME` / `WS_BACKEND_DIR_NAME` | The repo directory names. |
| `WS_WORKSPACE_FILE` | The `.code-workspace` file (`post-create` only). |

The shipped examples pair up: `post-create/init-planning.sh` gives a new
workspace a session-local `planning/` directory (a sibling of the worktrees,
outside both repos, so it's never git-tracked) and adds it to the VS Code
window; `pre-remove/backup-planning.sh` then copies that `planning/` to
`~/Projects/ws_docs/<slug>/` before teardown (destination overridable with
`WS_DOCS_DIR`). Both `ws create` and `ws remove` support `--dry-run`, which
lists the hooks they would run without executing them.

The `t3-project.sh` pair keeps [T3 Code](https://t3.codes) in step:
`post-create` registers the session dir as a T3 project (so its threads see both
worktrees) and links `<session>/favicon.ico`, which T3 shows as the project icon:
the admin app's favicon ringed in the workspace color, the same badge `ws serve`
puts in browser tabs (plain icon if the workspace has no color). `pre-remove`
unregisters the project again, keeping its threads. Both look for the `t3` CLI (`$T3_CLI`, then `t3` on `PATH`,
then `~/.t3/bin/t3`) and do nothing when T3 Code isn't installed, so they're safe
to enable on every machine. `T3_FAVICON_APP` picks another app's icon (default
`admin`). Run inside T3 (its terminal, or an agent you ask to `ws create`), the
hook also opens the new project in T3; `T3_OPEN=always|never` overrides that. To add
workspaces that existed before you enabled the hook, run it once per workspace
from the workspace-management checkout (set `WORKSPACES_ROOT` to the value in
your `config.sh`). `T3_OPEN=never` keeps T3 from switching to every project in
turn when you run it inside T3:

```bash
for d in "$WORKSPACES_ROOT"/*/; do d="${d%/}"
  WSM_HOME="$PWD" T3_OPEN=never WS_SLUG="${d##*/}" WS_SESSION_DIR="$d" \
    WS_FRONTEND="$d/anny-ui" hooks/post-create/t3-project.sh
done
```

T3 reads a project's icon only when the project is added, so the loop refreshes
the ringed icon on disk but not one T3 already shows. For those, set the icon to
`<session>/.favicons/admin/favicon.ico` in the project's settings.

## Per-workspace Chrome (MCP)

Optional. If you drive a browser from Claude via the
[Chrome DevTools MCP](https://github.com/ChromeDevTools/chrome-devtools-mcp), a
single shared server makes every workspace fight over **one** browser — one
"selected page", one profile — so parallel sessions clobber each other.
[`bin/chrome-mcp-launch.sh`](bin/chrome-mcp-launch.sh) gives **each workspace its
own isolated Chrome** instead.

Register it **once**, user-scoped (run from the repo root), then drop the old
shared server so you don't get a stray extra browser:

```bash
claude mcp add chrome -s user -- "$PWD/bin/chrome-mcp-launch.sh"
claude mcp remove chrome-devtools -s user   # if you had the shared one
```

How it works: Claude Code spawns an MCP server with its working directory set to
wherever you launched `claude`. The launcher reads that **real** directory
(`pwd -P`, never `$PWD` — an IDE can leak a stale one from another window),
derives the workspace slug, and hands Chrome a persistent per-slug profile at
`~/.chrome-mcp/<slug>`. So browsers in different workspaces never collide, logins
persist, and there's nothing for the agent to pick — the profile follows the
directory you run `claude` in. This is needed because Claude Code collapses a git
worktree onto its main repo for MCP config, which makes a per-worktree
registration impossible; keying off the spawn directory sidesteps that. Each
window is tinted to its workspace's accent color (the `.code-workspace`
`titleBar.activeBackground`, via Chrome's `--install-autogenerated-theme`) so the
browsers are distinguishable at a glance. Outside a workspace it falls back to a
shared `_default` profile.

Requires the `claude` CLI and `chrome-devtools-mcp` (fetched via `npx`). It's a
single global registration — **not** wired into `ws create` and **not**
auto-enabled by `git pull`; each person opts in with the command above.

## Directory structure

What lives where on disk once you're set up:

```
<ROOT_DIR>/                          # your projects root (config: ROOT_DIR)
├── <frontend-repo>/                 # main frontend clone (FRONTEND_REPO)
├── <backend-repo>/                  # main backend clone  (BACKEND_REPO)
└── workspaces/                      # all session worktrees (WORKSPACES_ROOT)
    └── CU-1234_my-feature/          # one workspace = one session dir (the slug)
        ├── <frontend-repo>/         #   frontend worktree on branch CU-1234_my-feature
        ├── <backend-repo>/          #   backend  worktree on branch CU-1234_my-feature
        └── CU-1234_my-feature.code-workspace   # the VS Code workspace file
```

- **The two main clones stay put.** `ws create` never touches them beyond adding
  a git *worktree* — a second working copy of the same repo, on its own branch,
  sharing the original's `.git`. That's why a workspace is cheap to spin up and
  throw away.
- **Each workspace is one self-contained session dir** under `WORKSPACES_ROOT`,
  named by its slug. It holds both worktrees plus the `.code-workspace` file that
  opens them together — so removing the workspace is just deleting this directory
  (which `ws remove` does, after its safety checks).
- **`ws serve` adds gitignored files inside the worktrees** — rewritten `.env`s, a
  cloned `vendor/`, an installed `node_modules/` — none of which touch your main
  clones. They vanish with the session dir on `ws remove`.
- **The tooling itself** (this repo) lives wherever you cloned it; only `config.sh`
  ties it to the `ROOT_DIR` above.

## License

[MIT](LICENSE)
