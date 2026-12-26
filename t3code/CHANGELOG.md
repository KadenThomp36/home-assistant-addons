# Changelog

## 0.7.15

T3 0.1.17 → 0.1.18. Routine bump via the `/update-t3` skill; release notes were
reviewed for changes to the add-on's CLI/API surfaces before running.


## 0.7.14

T3 0.1.16 → 0.1.17. Routine bump via the `/update-t3` skill; release notes were
reviewed for changes to the add-on's CLI/API surfaces before running.


## 0.7.13

T3 0.1.15 → 0.1.16. Routine bump via the `/update-t3` skill; release notes were
reviewed for changes to the add-on's CLI/API surfaces before running.


## 0.7.12

**Fixes HA hostname resolution broken by 0.7.11.** 0.7.11 let tailscaled take over
`/etc/resolv.conf` (MagicDNS). Its forwarder doesn't go through Docker's embedded
DNS, and it dropped the `local.hass.io` search domain. The result: `homeassistant`
and add-on hostnames like `core-mosquitto` stopped resolving inside the add-on,
and their `.local.hass.io` names all returned 172.30.32.1.

Tailscale now runs with `--accept-dns=false`, and a local `dnsmasq` on
127.0.0.53 splits lookups. Names under the tailnet's MagicDNS suffix go to
100.100.100.100, and everything else goes to Docker's resolver (127.0.0.11)
exactly as before. `resolv.conf` keeps Docker's `search local.hass.io` and
options. If the split can't start or its self-check fails, the add-on keeps
Docker DNS and logs a warning.

## 0.7.11

**Security fix and outbound tailnet access.**

- **The ingress proxy now only serves HA's Supervisor.** It injects a full-scope
  bearer token, and it listened on `0.0.0.0:3773` with no source check. Because
  tailscaled forwards inbound tailnet connections to local ports, anyone on the
  tailnet could open `http://<tailscale_hostname>:3773` and get an authenticated
  T3 session without pairing. The proxy now accepts only `172.30.32.2` (HA
  ingress and the watchdog) and returns 403 to everything else, WebSockets
  included. Tailnet clients keep using `https://<tailscale_hostname>` with T3
  pairing, which is unchanged.
- **Kernel-mode Tailscale.** The add-on now asks for `NET_ADMIN` and
  `/dev/net/tun` and runs tailscaled with a real `tailscale0` interface and
  MagicDNS. The T3 server and agents can now reach other tailnet nodes and resolve
  `*.ts.net`: linking other T3 environments, sending to their threads, and
  reaching tailnet services. In userspace mode this add-on was inbound-only
  (`ENOTFOUND`).
  - If MagicDNS ever breaks resolution of `supervisor`, the add-on turns tailnet
    DNS off by itself and logs a warning.
  - New option `tailscale_userspace` (default `false`) brings back the old
    userspace mode. The add-on also falls back to it if `/dev/net/tun` is missing.
  - Home Assistant lowers the add-on's security rating for the extra privilege.

## 0.7.10

T3 0.1.13 → 0.1.15. Routine bump via the `/update-t3` skill; release notes were
reviewed for changes to the add-on's CLI/API surfaces before running.


## 0.7.9

T3 0.1.11 → 0.1.13. Routine bump via the `/update-t3` skill; release notes were
reviewed for changes to the add-on's CLI/API surfaces before running.


## 0.7.8

New `environment_label` option (default "Home Assistant"): the name this
environment shows in T3's environment picker, thread search, linked-environment
lists and pairing prompts. Before, it fell back to the container hostname
(`dcc88dd2-t3code`). run.sh writes it to `/etc/machine-info` as
`PRETTY_HOSTNAME`, which T3 reads at startup. Clear it to go back to the hostname.


## 0.7.7

T3 0.1.10 → 0.1.11. Routine bump via the `/update-t3` skill; release notes were
reviewed for changes to the add-on's CLI/API surfaces before running.


## 0.7.6

Fixes the ingress web UI (HA sidebar / "Open Web UI"), which showed "T3 Code
failed to start" and, once past that, "Still connecting". Three proxy bugs:

- **Vite preloads hit HA's root.** The SPA's preload helper builds dependency
  URLs as `/assets/...`, so they 404'd on HA core; the failed CSS preload aborted
  boot. The injected shim now also re-prefixes `<link href>` / `<script src>`.
- **Bearer sent as the session cookie.** The proxy injected the bearer token as
  the `t3_session_*` cookie too. For requests with a browser `Origin`, T3
  validates that cookie as a browser session and rejects it (401
  `invalid_credential`) on every API call and the `/ws` upgrade. The proxy now
  sends only `Authorization: Bearer` and strips `t3_session_*` cookies; the
  cookie-name discovery is gone.
- **Fonts in CSS hit HA's root.** Stylesheets use `url(/assets/...)`. The proxy
  now rewrites `text/css` bodies, and drops conditional headers on `.css`
  requests so browsers holding a pre-fix copy get the rewritten one.

Tailnet access is unaffected (it goes straight to `t3 serve`).


## 0.7.5

T3 0.1.7 → 0.1.10. Routine bump via the `/update-t3` skill; release notes were
reviewed for changes to the add-on's CLI/API surfaces before running.


## 0.7.4

T3 0.1.5 → 0.1.7. Routine bump via the `/update-t3` skill; release notes were
reviewed for changes to the add-on's CLI/API surfaces before running.


## 0.7.3

The bundled `spawn-t3` skill no longer pins a model. It used to hardcode
`claude-opus-5` (effort high, 1M context), so spawned threads stayed on Opus 5
after T3's default moved to Opus 5.5. Spawned threads now take T3 Code's own
default model (`defaultModelSelection` in `settings.json`), and new projects no
longer get a default model stamped on them.


## 0.7.2

T3 0.1.3 → 0.1.5. Routine bump via the `/update-t3` skill; release notes were
reviewed for changes to the add-on's CLI/API surfaces before running.


## 0.7.1

T3 0.1.1 → 0.1.3. Routine bump via the `/update-t3` skill; release notes were
reviewed for changes to the add-on's CLI/API surfaces before running.


## 0.7.0

**T3 0.1.0 → 0.1.1, and a new way of installing T3 in the image.**

- T3 0.1.1 changed its npm packaging. The `t3` package is now a pure-JS launcher
  with no `@t3code/t3-linux-<arch>` dependency (that package was never published
  at 0.1.1). On first run it downloads the release archive from GitHub into
  `$T3CODE_HOME/runtime/versions/<ver>`. Here `T3CODE_HOME` is `/data/t3code`, so
  each new version would mean a ~300 MB download at boot, with old versions
  piling up in `/data` and in HA backups.
- The Dockerfile now fetches `t3-<ver>-linux-<arch>.tar.gz` from the GitHub
  Release at build time, checks it against the release's `SHA256SUMS`, unpacks
  it to `/usr/local/lib/t3code`, and symlinks `/usr/local/bin/t3`. The npm `t3`
  package is no longer installed. Bumping is still the one `ARG T3_VERSION` line.
- Release notes were checked against the add-on's surfaces before the bump
  (`t3 serve` flags, `t3 auth session` JSON, `/api/auth/session` cookie metadata,
  `/api/projects[/mutate]`, the `orchestration.dispatchCommand` WS RPC). All are
  unchanged; a sandboxed 0.1.1 ran the full spawn-t3 flow.

## 0.6.1

**Fix: T3's browser (preview tabs, `html_preview`/`html_render`) never started.**

- The Debian base lacked the shared libraries chrome-headless-shell links against
  (`PreviewBrowserLibrariesError`). The image now installs the same set as
  `t3 browser setup`, plus DejaVu/Liberation/Noto Color Emoji fonts.
- Chrome refuses its sandbox as root, and the add-on runs as root. T3 0.1.0 reports
  this as an AppArmor block (pingdotgg/t3code#18938). `run.sh` now exports
  `T3CODE_SERVER_BROWSER_SANDBOX=0`, T3's documented switch, so the browser runs
  with `--no-sandbox` inside the add-on container.

## 0.6.0

T3 0.0.45 → **0.1.0 — Orchestrator V2** (upstream breaking release).

- **Data:** on first start V2 copies `state.sqlite` → `statev2.sqlite` and migrates
  the copy (one-way). Thread text, titles, projects and settings carry over; live
  provider sessions, old checkpoints/diffs and tool activity do not. The first new
  message in an old thread starts a fresh Claude session.
- **Clients:** a V2 server refuses V1 clients — the iOS/Android app must be on
  T3 Code 2.0 (the web UI ships in this image, so ingress/tailnet are fine).
- **spawn-t3 skill rewritten:** V2 removed `POST /api/orchestration/dispatch` and
  `GET /api/orchestration/snapshot`. Projects now use `GET /api/projects` +
  `POST /api/projects/mutate`; `thread.create` + `message.dispatch`
  (`start_immediately`) go over the `/ws` RPC via the new bundled `t3-rpc.mjs`.
- Verified unchanged against 0.1.0: `t3 serve` flags, `t3 auth session` CLI/JSON
  (only an additive `--scope` flag), `/api/auth/session` `.auth.sessionCookieName`,
  SPA base-URL resolution (still `window.location.origin` → ingress shim still
  needed), and the seeded `default-settings.json`.

## 0.5.2

T3 0.0.42 → 0.0.45. Routine bump via the `/update-t3` skill; release notes were
reviewed for changes to the add-on's CLI/API surfaces before running.


## 0.5.1

**Fix: `spawn-t3` pinned a model this account cannot run.** The bundled
`skills/spawn-t3/spawn-t3.sh` hardcoded `"model":"claude-fable-5"` in
`MODEL_SELECTION`, and `claude-fable-5` returns *"You're out of usage credits"* on
this account — verified 2026-09-17 on both the add-on and the Proxmox host, while
`claude-opus-5` replies normally on both. Every project spawned by the skill
therefore died on its first turn.

This is also the correct diagnosis of the 0.4.7 "verification spawn failure", which
was recorded at the time as the add-on being out of credits / an auth problem. It
was neither: the account is funded and the add-on's own `claude_model:
claude-opus-5` default always worked. The bad note has been corrected in the wiki
and the context dump.

- `MODEL_SELECTION` now pins `claude-opus-5` (same options: effort high, 1M
  context), with a comment recording why so it is not silently reverted.
- The summary line hardcoded the model name separately and kept printing
  `claude-fable-5` after the pin changed; it now derives the label from
  `MODEL_SELECTION` via `jq -r .model` so it cannot drift again.
- The host copy at `~/.claude/skills/spawn-t3/` got the identical change — these
  two copies must stay in sync. Verified on the host with a throwaway spawn: the
  thread's stored `model_selection` is `claude-opus-5` and the agent read its
  CLAUDE.md and answered the canary correctly.


## 0.5.0

**Base image migrated from Alpine to Debian (bookworm), and T3 0.0.40 → 0.0.42.**

This is not a routine bump — 0.0.42 forced it. T3 no longer ships its app through
npm: the `t3` package is now a ~3 KB shim (down from 115 MB, zero dependencies)
that spawns a self-contained executable delivered as the optional dependency
`@t3code/t3-<platform>-<arch>`. That executable is dynamically linked against
**glibc** (`interpreter /lib64/ld-linux-x86-64.so.2`; NEEDED `libc.so.6`,
`libstdc++.so.6`, `libgcc_s.so.1`, `libatomic1`), and upstream publishes no musl
build — so it cannot run on the Alpine base used through 0.4.7. The old Dockerfile
would also have failed outright at build time, since its musl `ffi-rs` workaround
reads `$(npm root -g)/t3/node_modules/ffi-rs/package.json` and the new package has
no `node_modules` at all.

- `build.yaml`: `{arch}-base:3.21` → `{arch}-base-debian:bookworm`. Verified the
  Debian base still provides s6-overlay (`/init`), `/usr/bin/with-contenv` and
  `/usr/lib/bashio/bashio`, which `run.sh` depends on.
- Dockerfile: `apk` → `apt-get`; Node 22 from NodeSource (bookworm ships 18, and
  Node is still needed for the `t3` shim, Claude Code, `proxy.mjs` and
  `persistent_npm_packages`); Tailscale from the official Debian repo.
- **Removed entirely:** the `ffi-rs` musl binding workaround and the
  `build-base`/`python3` toolchain. The T3 executable bundles its own runtime
  (node-pty included), so nothing native is compiled at image build time any more.
  This is also the most likely cure for the emulated-aarch64 CI failure below.
- CI (`.github/workflows/build-test-t3code.yml`) hardcoded the Alpine base in its
  `BUILD_FROM` build-arg independently of `build.yaml`, so it had to be repointed
  at the Debian base too; hadolint now ignores `DL3008` (pin apt versions) in
  place of the Alpine-only `DL3018`.
- `persistent_apk_packages` → **`persistent_apt_packages`**. The old key is still
  accepted (and treated as apt names) so existing add-on configs keep validating
  through the migration; `run.sh` logs a deprecation warning when it is non-empty.

Unchanged and re-verified against 0.0.42 before shipping: `t3 serve` flags
(`--host --port --base-dir --no-browser`), `t3 auth session issue/list/revoke`
(`--json`, `--ttl`, `--label`, `.token`, `.[].sessionId`, `.[].client.label`),
`t3 project add`, and `/api/auth/session` — so the ingress proxy, its cookie
injection and the WebSocket shim all keep working as-is.

Prior aarch64 CI caveat (0.4.7): the emulated ARM build died with
`Illegal instruction (core dumped)` inside `npm install -g t3`. With no native
compilation left in the build, this should now pass — watch this run to confirm.


## 0.4.7

T3 0.0.38 → 0.0.40. Routine bump via the `/update-t3` skill; release notes were
reviewed for changes to the add-on's CLI/API surfaces before running: `t3 serve`
flags, the `project.create` / `thread.create` / `thread.turn.start` dispatch
schemas, `sessionCookieName` in `/api/auth/session`, and the SPA's
`window.location.origin`-only base-URL resolution are all unchanged, so the
ingress proxy and its fetch/WebSocket shim keep working as-is.

Known CI caveat: the **aarch64** validation build fails on 0.0.40 with
`Illegal instruction (core dumped)` partway through `npm install -g t3@0.0.40`
under QEMU emulation (reproduced twice; amd64 builds and passes every smoke
test). This add-on is only ever run on amd64 here, so the bump ships with that
job red. Re-check it on the next bump.


## 0.4.6

T3 0.0.36 → 0.0.38. Routine bump via the `/update-t3` skill; release notes were
reviewed for changes to the add-on's CLI/API surfaces before running.


## 0.4.5

**T3 0.0.33 → 0.0.36.** Release notes for 0.0.34–0.0.36 show no changes to the CLI or
server API surfaces the add-on depends on (`t3 serve`/`auth session` flags,
`/api/orchestration/dispatch` schemas, `/api/auth/session` metadata); verified live
post-update: ingress proxy cookie discovery + auth, tailnet serve, and a throwaway
`spawn-t3` end-to-end spawn. Note 0.0.36's "replay all un-applied events during
projection bootstrap" can make the first post-update start slower — covered by the
v0.4.4 probe timeout + watchdog.

## 0.4.4

**Fix: startup could wedge silently after an update.** `wait_for_t3`'s health-probe
`curl` had no timeout; a request that connected while t3 was still booting (first
start after an update runs DB migrations) could hang forever, leaving the add-on
"started" with `t3 serve` running but the ingress proxy and tailscaled never
launched — sidebar and tailnet both dead. The probe now uses `--max-time 2` so the
60-iteration loop actually bounds the wait. Also adds a **Supervisor watchdog** on
the ingress proxy (`/api/auth/session`), so HA auto-restarts the add-on if the proxy
stops answering for any reason.

## 0.4.3

**New option `claude_oauth_token`** — a long-lived Claude Code token from
`claude setup-token`, exported as `CLAUDE_CODE_OAUTH_TOKEN` before `t3 serve` starts so
every `claude` subprocess inherits it. Motivation: the Claude login copied from the
herdr add-on's volume got orphaned ("OAuth session expired and could not be refreshed")
because browser-login credentials rotate their refresh token — two installs sharing a
copied `.credentials.json` invalidate each other. The setup-token flow does no rotation,
so it's immune. DOCS now cover both auth paths and the recovery procedure.

## 0.4.2

**Bundles the `spawn-t3` skill (add-on edition), replacing `spawn-project-t3`.**
Port of the host `spawn-t3` skill: the orchestrator thread (the `/config` project)
writes a context dump to `/config/herdr-context/<slug>.md`, and the script symlinks it
as the project-dir CLAUDE.md, mints a short-lived bearer (`t3 auth session issue`),
then drives `POST /api/orchestration/dispatch` on the loopback `t3 serve` (:3774) to
find-or-create the project (dedupe by workspace root) and dispatch `thread.create` +
`thread.turn.start` — a context-loaded claude-fable-5 thread starts working
immediately and the script prints its tailnet URL. (Two dispatches on purpose: the
HTTP path rejects `bootstrap.createThread` on `thread.turn.start`.) The old
`spawn-project-t3` (register-only, no thread) is removed, and `run.sh` now purges it
from the persistent `~/.claude/skills` on start. Verified end-to-end in the running
add-on with a throwaway spawn before shipping.

## 0.4.1

**Fix: HA sidebar showed "Primary environment request failed during fetch-session-state
(HTTP 404)".** T3 ≥0.0.33's SPA resolves its API/WS base from `window.location.origin`
only (`resolvePrimaryEnvironmentHttpUrl` overwrites the URL pathname), so under HA
ingress every runtime call dropped the `/api/hassio_ingress/<token>` sub-path and hit
HA core instead of the add-on. The 0.0.28-era SPA followed `location.pathname`; that
behavior is gone upstream and the `VITE_HTTP_URL` override is build-time-only. The
ingress proxy now injects a shim into `index.html` that patches
`fetch`/`WebSocket`/`EventSource` to re-prefix same-host requests with the ingress
path. Tailnet/pairing access is unaffected (served at origin root).

## 0.4.0

**Add-on revived** (was decommissioned 2026-07-21) as the in-HA replacement for the
"Claude Terminal (herdr)" add-on, and modernized for current T3:

- **T3 0.0.28 → 0.0.33.** All CLI surfaces the add-on scripts use (`t3 serve`,
  `t3 auth session issue/list/revoke`, `t3 project add`) verified unchanged against a
  live 0.0.33 server.
- **Ingress auth fixed for T3 ≥0.0.33:** the session cookie name is now
  instance-scoped (`t3_session_<port>_<id>`), so the old hardcoded `t3_session=`
  injection was silently ignored and ingress would have landed on a pairing screen.
  The proxy now discovers the cookie name from `/api/auth/session` and additionally
  injects an `Authorization: Bearer` header (both verified accepted by 0.0.33).
- Default Claude model bumped `claude-opus-4-8` → `claude-opus-5` (settings schema
  itself is unchanged in 0.0.33; the `claude_model`/`claude_effort` options still
  seed it on first run only).

## 0.3.0

Bundles the **`spawn-project-t3`** Claude skill (add-on edition), installed to
`~/.claude/skills` on every start. It lets the orchestrator (the `/config` project's
Claude thread) split off a new project — write a context dump under
`/config/herdr-context/<slug>.md` and register it with this add-on's T3 server
(`t3 project add --base-dir /data/t3code`) so it appears live in the T3 GUI. The
in-add-on analogue of the host `spawn-project-t3`.

## 0.2.0

Optional **tailnet-only access**. Set `tailscale_authkey` (and optionally
`tailscale_hostname`, default `t3code-ha`) and the add-on joins your tailnet in
userspace-networking mode (no TUN/privileges) and `tailscale serve`s the T3 server
over HTTPS at `https://<hostname>.<your-tailnet>.ts.net`. Tailnet clients connect
with T3's native pairing (`t3 auth pairing create`), so you can add the add-on as a
Remote-link **environment** in the T3 desktop/mobile client. The HA ingress path is
unchanged — both proxy to the same loopback `t3 serve`. Leave the key empty to stay
ingress-only.

## 0.1.0

Initial release of the **T3 Code** add-on — T3 Code's chat GUI (the harness that
drives the Claude Code CLI) embedded directly in the Home Assistant dashboard via
ingress. The T3 Code counterpart to the "Claude Terminal (herdr)" add-on: where that
gives you a web *terminal* running `claude`, this gives you T3 Code's own thread-based
chat GUI in the HA sidebar.

- Installs `t3` and `@anthropic-ai/claude-code` from npm (`@latest`, rebuilt each
  image build — nothing to hand-bump). Multi-arch: amd64 + aarch64.
- Runs `t3 serve` headless on loopback behind an in-container reverse proxy that
  injects a T3 session cookie, so the already-HA-authenticated user is transparently
  authorized — **no T3 pairing prompt**. The proxy also rewrites the SPA's static
  asset paths for the HA ingress sub-path.
- Ships a default `settings.json` that pins the **Claude** provider and a Claude
  text-generation model, so threads and auto-title/branch-name generation never fall
  back to the (uninstalled) `codex` model.
- Persists everything under `/data`: T3 state (projects, threads, auth, settings) in
  `/data/t3code`, and Claude Code's login in `/data/home/.claude`.
- Sets `IS_SANDBOX=1` so T3's `claude --dangerously-skip-permissions` runs as root
  inside the container.
