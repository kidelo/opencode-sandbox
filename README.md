# opencode-sandbox

[![license](https://img.shields.io/badge/license-Apache--2.0-blue.svg?logo=apache)](LICENSE)
[![stars](https://img.shields.io/github/stars/kidelo/opencode-sandbox?logo=github&label=stars)](https://github.com/kidelo/opencode-sandbox/stargazers)
[![forks](https://img.shields.io/github/forks/kidelo/opencode-sandbox?logo=github&label=forks)](https://github.com/kidelo/opencode-sandbox/network/members)
[![Ollama](https://img.shields.io/badge/Ollama-LLM--provider-6E5BEE?logo=ollama&logoColor=white)](https://ollama.com/)
[![AI-assisted](https://img.shields.io/badge/AI--assisted-development-90A4AE)](AUTHORS.md)

OpenCode is a powerful AI coding assistant — but by default it runs on your host machine with broad access to your environment, shared session state, and a single global configuration for all projects.

**opencode-sandbox** runs AI coding agents inside a Docker container, giving each project its own isolated environment — with **four co-equal engines**: **OpenCode** (the namesake), **pi**, **Codex**, and **Claude Code**.

- 🔒 **Scoped access** — OpenCode sees only one read-write directory, the project **workspace**; its config is mounted **read-only**, extra input dirs can be mounted read-only (`read-only-mounts`), and the sandbox's own runtime state is hidden from it
- 🧩 **Per-project configuration** — AI providers, API keys, and model settings are configured independently per project
- 💾 **Persistent session state** — each project retains its own OpenCode history and session between container runs
- 🧹 **Clean environment** — no bleed-over between projects; rebuild any time for a fresh start
- 🛡️ **Network isolation** — every sandbox gets its own dedicated Docker network and an internal firewall; egress is proxy- or firewall-restricted, and the container is dropped to a non-root user
- 🧱 **DoS-hardened** — fixed limits on memory, CPU, process count, and maximum single-file size (`RLIMIT_FSIZE`) plus `no-new-privileges`, a **read-only rootfs with a sized tmpfs** for `/tmp` / `/run` / `/var/tmp` / `$HOME` (so temp writes are memory-bounded, never host-disk-backed), and **IPv6 disabled** inside the namespace — one sandbox can never take down or persistently alter the host
- 🧲 **DNS-tunnel blocked** — the agent cannot use the resolver `127.0.0.11:53` as an exfil/C2 channel (uid-scoped drop by default; squid-uid and all IP-only endpoints unaffected — re-open only by explicit choice via `agent-dns: allow`)
- 🧪 **Verified** — a built-in 31-case security suite (`ocs test`) proves the isolation: unprivileged user, no Docker escape, no root-file read, no system write, no secret read, no egress, resource limits active, two running containers cannot see each other, the DNS-tunnel gate is in the configured state, the mounted config **actually pins the model catalog** (every catalog model resolves, context limits present), and the **configured ollama connection is reachable AND its catalog model actually serves a completion** from inside the container — **all blocked/verified**

> > **Named after OpenCode, not limited to it.** This repo is named `opencode-sandbox` because OpenCode is the engine it first shipped — but **pi, Codex, and Claude Code are first-class engines of their own**: own precompiled base images (`ocs-pi-minimal` / `ocs-pi-full`, `ocs-codex-minimal` / `ocs-codex-full`, `ocs-claude-minimal` / `ocs-claude-full`), own doors (`ocs run`/`ocs tui` auto-select the engine), and their own model catalogs (derived from the same `opencode.jsonc` — pi: `models.json`, codex: `config.toml`, claude: env-var driven). You pick the engine **per project** via the `dockerfile:` key — OpenCode: `opencode-minimal`/`opencode-full` (legacy `minimal`/`full` still accepted as aliases); pi: `pi-mini`/`pi-full`; Codex: `codex-mini`/`codex-full`; Claude Code: `claude-mini`/`claude-full`.

**Quick start**

```bash
git clone https://github.com/kidelo/opencode-sandbox.git
export PATH="…/opencode-sandbox:$PATH"
ocs init my-sandbox && ocs start my-sandbox   # → http://127.0.0.1:4096
```

**Inside the container** there is exactly **one** user read-write directory — `/workspace` (your project's `workspace/`). Everything the agent needs besides that is read-only or internal: `opencode.jsonc` (model/provider/permissions) at `/etc/opencode/opencode.jsonc` (**read-only**, so the agent can read its own config but never rewrite it), and the persistent state tree — for the **OpenCode** engine this is the OpenCode session/read-write state (persistent, at `/home/dev/.local/share/opencode`); for the **pi** engine the persistent rw state lives instead in the workspace's `pi-agent/` dir (see "Agent engines" below). You may additionally mount extra host dirs read-write (`volume-mounts`) or **read-only** (`read-only-mounts`) — the workspace remains the single writable output dir. The sandbox's build context and `.sandbox` runtime tree are **never visible** in the container.

The container is based on Debian (python:3.13-slim-bookworm). All software — OpenCode, shell packages, and (in the `opencode-full` profile) the dev toolchain — is installed via `apt` (and `pip` for the Python data/office/PDF/OCR/sci stack) during the image build. **No extra toolchain (mise, etc.) needs to be installed on your host, and the container has no access to your Docker daemon.**

> **Fast setup (`ocs init` is quick by design).** The expensive, project-independent work is built **once per host** into local **base images** (not re-run per project), and every profile just layers its own extras on top of them. The chain is **engine-neutral at its shared levels**: `ocs-base` (the common packages + `dev` user + locales + git hooks + xdg stub — no engine CLI, from `config/base.Dockerfile`) and `ocs-full` (the shared full toolchain — the apt set + the large pip data/office/PDF/OCR/sci stack — from `config/opencode-base.Dockerfile`; every full chain rides on it). The **engine layers** ride on those: `ocs-opencode-minimal` / `ocs-opencode-full` (opencode CLI, from `config/opencode-minimal.Dockerfile` / `config/opencode-full.Dockerfile` — the full variant FROM `ocs-full`), `ocs-pi-minimal` / `ocs-pi-full` (Node + pi bake, from `config/pi-minimal.Dockerfile` / `config/pi.Dockerfile`), `ocs-codex-minimal` / `ocs-codex-full` (Node + Codex CLI + baked `config.toml`, from `config/codex-minimal.Dockerfile` / `config/codex.Dockerfile`) and `ocs-claude-minimal` / `ocs-claude-full` (Node + Claude Code, from `config/claude-minimal.Dockerfile` / `config/claude.Dockerfile`) — so all four engines **share** the same base layers and never re-run them for each other. So the first `ocs rebuild` on a host pays for the base(s) once, and each subsequent `ocs init`/`ocs rebuild` (for any project, **any profile**, **any engine**) only rebuilds the thin per-project tail — a few seconds, not minutes. `ocs kill` removes the shared bases (it's a host-wide cleanup); `ocs clean <name>` leaves them in place so other projects keep working.
>
> The **OpenCode CLI is pinned to a specific version** in the opencode base images (`config/opencode-minimal.Dockerfile` / `config/opencode-full.Dockerfile` — `ARG OPENCODE_BUILD_VERSION`, currently 2.4.4 — OpenCode 2). Every container therefore runs the exact CLI version it was built with, so behaviour is reproducible host-to-host and rebuild-to-rebuild. OpenCode 2 is installed from the **`https://opencode.ai/v2/install`** endpoint (the OpenCode 1 installer refuses 2.x releases); the install URL is baked into those Dockerfiles. Bump the one version line (and `OCS_BASE_API` in `bin/ocs-rebuild-container`) to track a new CLI release — `ocs rebuild` then re-builds the opencode-chain bases once (see "Image profiles"). The pi/codex/claude bases carry no opencode CLI at all (the neutral `ocs-full` has none).

> **Want to just start using it?** Read [HOWTO.md](HOWTO.md) — a step-by-step guide covering setup, every way to run OpenCode, the working directories, config, and troubleshooting. This README is the reference and the design rationale.

## Contents

- [Compatibility](#compatibility)
- [Prerequisites](#prerequisites)
- [Installation](#installation)
- [Project setup](#project-setup)
- [Commands](#commands)
  - [`ocs init`](#ocs-init-name) · [`ocs rebuild`](#ocs-rebuild-name) · [`ocs start`](#ocs-start-name)
   - [`ocs tui`](#ocs-tui-name-resume-flags-mode) · [`ocs run`](#ocs-run-name-prompt) · [`ocs plan`](#ocs-plan-name-prompt) · [`ocs test`](#ocs-test-name)
   - [Agent engines (OpenCode + pi + Codex + Claude Code)](#agent-engines-opencode--pi--codex--claude-code)
  - [`ocs clean`](#ocs-clean-name) · [`ocs kill`](#ocs-kill) · [`ocs list`](#ocs-list) · [`ocs status`](#ocs-status-name) · [`ocs logs`](#ocs-logs-name-flags)
- [Container lifecycle](#container-lifecycle)
- [Network isolation](#network-isolation)
- [Configuration](#configuration--configopencode-sandbox-configyaml)
   - [Per-project policy](#per-project-policy) (`cpus`, `memory`, `pids`, `timeout`, `model`)
   - [Extra hardening](#extra-hardening) (`seccomp`, `landlock`, `egress-audit`, `nofile`, `sensitive-paths`)
- [Hooks](#hooks)
- [Project layout](#project-layout)
- [Per-project state](#per-project-state)
- [What changed in this release](#what-changed-in-this-release-vs-the-pre-redesign-repo-state)
- [Changes versus upstream](#changes-versus-upstream)
- [License & attribution](#license--attribution)
- [Remarks](#remarks)

---

## Compatibility

This fork has been tested on the following setup:

| Host OS        | Container Runtime | Status    |
|----------------|-------------------|-----------|
| Linux (Ubuntu) | Docker            | ✅ Tested |

Other combinations will most likely work too — if you try one, please [report your experience](https://github.com/kidelo/opencode-sandbox/issues).

---

## Prerequisites

- A Docker-compatible container runtime (e.g. [Docker](https://docs.docker.com/get-docker/), [Podman](https://podman.io/), [Colima](https://colima.run/))

No host-side opencode install is needed — every door runs its OpenCode inside the sandbox container.

---

## Installation

Clone this repository and add the **repository root** to your `PATH`:

```bash
git clone https://github.com/kidelo/opencode-sandbox.git
export PATH="/path/to/opencode-sandbox:$PATH"
```

Add the `export` line to your shell profile (`.zshrc`, `.bashrc`, etc.) to make it permanent.

That's it — the single `ocs` command is now available globally.

---

## Project setup

You address sandboxes **by name** — you never need to `cd` into a project. Create a new sandbox project. New sandboxes always land under the **base sandbox directory** — `./sandboxes/` inside this repository (override with `$OPENCODE_SANDBOX_BASE`) — so all sandboxes live in one place:

```bash
ocs init my-sandbox                      # → ./sandboxes/my-sandbox/
```

`my-sandbox` becomes `./sandboxes/my-sandbox/` and is the sandbox name (lowercase letters, digits, hyphens). It will interactively create `config/opencode-sandbox-config.yaml`, `config/opencode.jsonc`, `opencode-sandbox-pre-start-container.sh` in that directory and build the container — confirming each step before acting.

Then run it — from any directory, by name:

```bash
ocs start my-sandbox                     # one-shot web container, Ctrl-C to stop
# or
 ocs tui my-sandbox                       # interactive TUI, no web server
 ocs tui my-sandbox -c                    # resume the last (aborted) session
 ocs tui my-sandbox --detach              # detached TUI — Ctrl-B D to leave, agent keeps working
 ocs tui my-sandbox --attach              # reconnect to the detached TUI
# or
ocs run my-sandbox prompt.md             # one-shot prompt-file run
```

New sandbox projects are **gitignored** by default — they are local to your checkout and not committed to the repo (unless you explicitly `git add` them).

---

## Commands

All functionality is exposed through the single `ocs` command — `ocs <command> <project>` (see `ocs help`). You address sandboxes **by name**, so you never need to `cd` into a project. The `bin/ocs-*` files under the hood are the individual implementations that `ocs` dispatches to; they are not part of the user interface (only the repository root is on your `PATH`, so just `ocs` is reachable).

Most commands take the project **name** as their first argument (e.g. `ocs start my-sandbox`). A few don't: `ocs init <name>` (creates the project), `ocs list`, `ocs status`, and `ocs kill`. `ocs run`, `ocs plan`, and `ocs logs` are special: their first argument is a *name* only when it is a known project — otherwise it is a flag (or the prompt, for `ocs run` / `ocs plan`) and the project is resolved from the current directory (see `ocs run` / `ocs logs`).

### `ocs init <name>`

Creates a new sandbox project at `./sandboxes/<name>/` for use with opencode-sandbox.

Interactively creates (each step skipped if already present, default answer is yes):

1. `config/opencode-sandbox-config.yaml` — YAML config pre-filled with `sandbox-name` (set to the project directory name) and `opencode-port`, plus controls for outbound HTTP/HTTPS whitelist, host TCP ports, intranet endpoints, and env var passthrough. The model endpoint is **not** written here — it lives in the copied `config/opencode.jsonc` (`providers.ollama.settings.baseURL`, the single source for all engines since v0.27); `ocs init` only auto-adds its host:port to `intranet-endpoints:` as a firewall convenience (no yaml key is injected)
2. **Container image profile** — lists the available `config/Dockerfile.*` profiles (minus the reserved `test` one) and writes your choice as a top-level `dockerfile:` key in the config (default: `opencode-minimal`)
3. `config/opencode.jsonc` — OpenCode model, provider, and permission config
4. `opencode-sandbox-pre-start-container.sh` — empty hook script sourced before the container starts (see [Hooks](#hooks))
5. Builds the Docker container image (using the profile you picked). This reuses the host's precompiled **base images** built once per host — the neutral `ocs-base` (common packages + `dev` user) plus the engine layer for your profile (`ocs-opencode-minimal`/`ocs-opencode-full` or `ocs-pi-minimal`/`ocs-pi-full`; `full` profiles also the shared `ocs-full` toolchain) — so the build is fast; only the thin per-project config is added on top.

**Scriptable (no prompts):** `ocs init` accepts flags so it can run unattended:

```sh
ocs init -y my-sandbox                                  # accept every default
ocs init -y --dockerfile opencode-full my-sandbox        # pick the 'opencode-full' profile
ocs init -y --no-build my-sandbox                       # create the project, skip the build
```

- `-y` / `--yes` — accept all defaults; no prompt is ever shown
- `-p` / `--dockerfile <name>` — image profile (default: `opencode-minimal`)
- `--no-build` — skip the final image build (run `ocs rebuild <name>` later)
- `-h` / `--help` — show flag help and exit

### `ocs rebuild <name>`

Prepares build artifacts and rebuilds the Docker image. Run this whenever you want a fresh image (updated `config/opencode-sandbox-config.yaml`, etc.).

- Reads `sandbox-name` from `config/opencode-sandbox-config.yaml` and combines it with a short hash of the project root path to form a `SANDBOX_ID` (e.g. `my-project-a3f92c`), then names the container `ocs-<SANDBOX_ID>`
- Creates `<project>/.sandbox/build/` for build artifacts and `<project>/.sandbox/state/` for persistent state
- Uses the server password in `<project>/.sandbox/build/opencode-password` (owner-only permissions) — **rebuilds never rotate it**: an existing password is reused, so already-authenticated clients keep working across rebuilds. It is generated only on the first build; delete the file first (or run `ocs clean`) to force a new one
- Parses `config/opencode-sandbox-config.yaml` into derived build artifacts — all config-derived artifacts are validated **and then committed as a set** (renamed into the build dir in one pass): a rebuild that aborts during validation (bad port, CIDR, policy value, …) leaves the previously committed artifact set intact instead of truncated files
- Builds the Docker image

### `ocs start <name>`

Starts the sandbox for the current project. Each invocation creates a fresh container (`--rm` ensures it is removed on stop); session state is preserved between runs because the workspace and OpenCode state are mounted volumes.

- Sources `opencode-sandbox-pre-start-container.sh` from the project root, if it exists (see [Hooks](#hooks))
- Forwards whitelisted host environment variables into the container (as configured in `opencode-sandbox-config.yaml`)
- Mounts the project's configured workspace dir (the `workspace:` key, default `workspace/`) at the fixed path `/workspace` inside the container — a stable path, independent of where the project lives on the host
- Mounts any additional directories configured in the `volume-mounts` (read-write) and `read-only-mounts` (read-only) sections of `opencode-sandbox-config.yaml`
- Exposes OpenCode on `http://127.0.0.1:<opencode-port>` (default: `4096`)
- Press `Ctrl+C` to stop and remove the container

### `ocs tui [name] [resume-flags] [mode]`

Starts a **one-shot container** by default and drops directly into the project's **interactive terminal** as the unprivileged `dev` user — the opencode TUI for opencode projects, the **pi session** for pi-mini/pi-full projects, the **Codex TUI** for codex-mini/codex-full projects, or the **Claude Code TUI** for claude-mini/claude-full projects (see [Engine: pi-mini / pi-full](#engine-pi-mini--pi-full) and [Engine: codex-mini / codex-full](#engine-codex-mini--codex-full) / [Engine: claude-mini / claude-full](#engine-claude-mini--claude-full)) — no web server involved. The Squid proxy and firewall are applied first (by the entrypoint), so the session is sandboxed exactly like the web one. Leave the session with `Ctrl+D` / `/exit`; the container is removed.

Runs a one-shot `docker run` with a distinct name, so a web container from `ocs start` can keep running in parallel.

**Detached mode (the agent keeps working without a terminal).** `--detach` runs the TUI inside a `tmux` session in a **long-lived** container (deterministic name `ocs-<id>-tui`, listed by `ocs status`, cleaned by `ocs clean`/`ocs kill`):

```sh
ocs tui my-sandbox --detach              # start + attach; leave with Ctrl-B D
ocs tui my-sandbox --attach              # reconnect to the running detached TUI
ocs tui my-sandbox --stop                # stop + remove it (history stays persisted)
ocs tui my-sandbox --status              # container + tmux state
```

- Press **`Ctrl-B D`** inside the TUI to *leave it* — the TUI process and its in-process server (any running agent work continues) keep going in the tmux session.
- Reconnect from any terminal with `--attach` (works headless-less: the starting `--detach` command also just *starts* it when there is no TTY, e.g. from a script).
- `timeout:` does not apply to the long-lived container (like `ocs start`); resume a previous run with `--detach -c` / `--detach -s <id>`.
- `tmux` ships in the precompiled `ocs-base` image, so every profile supports this.
- **Colour:** the pane renders in truecolour (`TERM=xterm-256color COLORTERM=truecolor`) and the output passes through to your terminal. If your terminal supports truecolour, the panels and background chrome stay in full colour; a plain 16-colour terminal still works (rendered in the 16-colour palette).
- `--attach`/`--stop`/`--status` are management-only and take no resume flags; `-c`/`-s` combine only with the default mode and `--detach`.
- **Truecolour passthrough:** the door tells *both* sides of the tmux channel your terminal is RGB — the pane gets `TERM=xterm-256color` + `COLORTERM=truecolor` (so the TUI emits truecolour) and the attach client is given your real `TERM` (so the truecolour reaches your terminal instead of being quantised to 16/256). A plain 16-colour terminal is left on its palette. If you upgraded an *existing* detached container, `ocs tui --stop` once and `ocs tui --detach` again to pick up the new door logic.

**Resuming an aborted session.** Session history is persisted between runs (it lives in the persistent opencode state, mounted at `/home/dev/.local/share/opencode`), so if a TUI run aborts you can pick it back up:

```sh
ocs tui my-sandbox -c                  # continue the last session
ocs tui my-sandbox -s <session-id>     # continue a specific session
```

- `-c` / `--continue` — continue the last session (use after an abort).
- `-s` / `--session <id>` — continue that specific session by id (`opencode session list` shows ids; use one inside the container to find the current id).
- The **name is optional**: `ocs tui -c` works from inside a sandbox project (the project is resolved from the current directory), so you don't need to repeat the name to resume.
- `-c` and `-s` are mutually exclusive. Unknown flags fail loudly (they are never silently dropped).
- **Model pinning**: the model is set by the read-only `config/opencode.jsonc` (`model` + `enabled_providers`), not a CLI flag — OpenCode 2's full TUI has no `--model` flag (only the `run` and `mini` subcommands do). On **pi projects** (see [Engine: pi-mini / pi-full](#engine-pi-mini--pi-full)) the session instead runs the pi engine: the model is pinned by the door-time-derived `models.json`, and pi has no session-resume flags — `-c`/`-s` are rejected. On **codex** / **claude** projects (see [Engine: codex-mini / codex-full](#engine-codex-mini--codex-full) / [Engine: claude-mini / claude-full](#engine-claude-mini--claude-full)) the session runs that engine's TUI (`codex --no-daemon --dangerously-bypass-approvals-and-sandbox` / `claude --dangerously-skip-permissions`); the model pin comes from the door's config (`codex`: the derived `config.toml`, `claude`: the `claude-model` artifact — the catalog's first model), and neither engine has a session-resume flag — `-c`/`-s` are rejected.
- **No `--fork` (changed in OpenCode 2):** the V1 `ocs tui --fork` door flag is gone — OpenCode 2 dropped `--fork` from the TUI's CLI flag set. Resume with `-c`/`-s`; fork a session from within the TUI, or via `opencode run --fork` for automation.

### `ocs run [name] <prompt>`

Runs a **one-shot session** with a prompt, inside the container — `opencode run` on opencode projects, the pi one-shot door on pi projects, `codex exec` on codex projects, or `claude -p` on claude projects (see [Engine: pi-mini / pi-full](#engine-pi-mini--pi-full) and [Engine: codex-mini / codex-full](#engine-codex-mini--codex-full) / [Engine: claude-mini / claude-full](#engine-claude-mini--claude-full)). The prompt is either the **contents of a markdown file** or an **inline prompt string**.

```sh
ocs run my-sandbox prompt.md                 # name + prompt file
ocs run my-sandbox "summarise this repo"     # name + inline prompt string
ocs run prompt.md                            # from inside a project (self-hosted pattern)
ocs run "summarise this repo"                # inline, project resolved from the current directory
ocs run my-sandbox prompt.md -f context.md   # extra args pass through to `opencode run`
```

- **First-arg disambiguation:** if the first argument is a known sandbox project it is treated as the *name* and the next argument as the *prompt*; otherwise the first argument is the *prompt* (file or inline) and the project is resolved from the current directory. See `ocs list` for project names.
- **Typo guard:** if the first argument *looks like* a project name but no such project exists and a **close one does** (edit distance ≤ 2, e.g. `api-gatwy` → `api-gateway`), the door fails fast with a `Did you mean …?` suggestion and the project list — instead of silently treating the typo as an inline prompt.
- The model is **always pinned** to the configured sandbox model — opencode: the `config/opencode.jsonc` pin plus an explicit `-m` on the CLI; pi: the pinned model id from the door-time-derived `models.json` (the `model:` policy key is ignored on pi); codex: the `model:` policy key when set, else the first catalog id from the door-time-derived `config.toml`; claude: the `model:` policy key normalized to a bare ollama id, else the first catalog id (the `claude-model` artifact). The `ocs run` fallback when no `model:` key is set is the top-level `model` pin in `config/opencode.jsonc` (read via `jsonc_model()` in `bin/shared` — the jsonc is the single model source, v0.27) — it cannot be switched in-session.
- `webfetch`/`websearch` are **denied by default** by the opencode config (opencode only; the pi engine is local-ollama-only); all web egress additionally has to pass the Squid/iptables firewall.
- A prompt file **inside** the workspace is read in place; a file **outside** is mounted into the container read-only for that run. An **inline** prompt is written to a temp file, mounted read-only for the run, and removed afterward.
- The session's exit code is propagated to the shell.

### `ocs plan [name] <prompt>`

**Plan mode** — the same one-shot mechanics as `ocs run`, pinned to OpenCode's built-in **`plan` agent**: a primary, read-only agent that explores the codebase and discusses a plan with you *without editing your project files*.

```sh
ocs plan my-sandbox "design a migration to SQLite"   # name + prompt
ocs plan "draft an implementation plan"              # from inside a project
```

Everything else about `ocs run` applies (model pin, prompt file vs inline, exit code, `timeout:` policy). In the interactive TUI (`ocs tui`) you get the same switch live: **Shift+Tab** cycles the primary agents (Build → Plan → Build, the built-in OpenCode 2 default — remap it to Tab via the TUI settings, `{"keybinds": {"agent_cycle": "tab"}}` in `~/.config/opencode/tui.json`) — plan first, review the proposal, switch back to Build, and let it implement. `ocs run` also accepts `--agent plan` directly (`ocs run my-sandbox "plan this" --agent plan`).

### Built-ins available in OpenCode 2.4.4 (the pinned version)

- **`/goal <objective>`** — inside the TUI (`ocs tui`): the session keeps working while an automatic review checks progress, until the objective is met. Control it with `/goal pause`, `/goal resume`, or `/goal clear`. It is a TUI session command — the one-shot `ocs run` doors do not run it.
- **`/schedule`** — scheduled prompts, opt-in via the `experimental.schedules` key in `opencode.jsonc`. It stays **experimental and off** in the shipped config: scheduled wake-ups only make sense in a long-running server (`ocs start`), and the one-shot doors never outlive their session.
- **`compaction.buffer: "20%"`** — the shipped `config/opencode.jsonc` sets this (the percentage form landed in 2.2.5), keeping 20% of the model's context window free — long agent sessions survive near-full context without a model-specific token value.

### `ocs test <name>`

Runs the sandbox security test suite. **No running container needed** — `ocs test` uses its own one-shot test container, runs the checks inside it, and removes it again when done.

`ocs test` builds and runs from the **reserved** `config/Dockerfile.test` profile (a network-analysis image: `nmap`, `tcpdump`, DNS/traceroute tools, `python3`, `jq`). It is stored under its own tag `ocs-<SANDBOX_ID>-test`, so running the suite **never changes** the project's working image (built from `opencode-minimal` or `opencode-full`). The test image is cached for a fast re-run; it is removed on a fail/crash and by `ocs kill`.

The suite has six kinds of checks (32 cases in total):
- **Deterministic** — asserts the container is not running as root, that `/etc/shadow` and other sensitive files are unreadable, that `/usr` is not writable, that **no docker escape channel exists** (no socket, no `docker`/`podman` CLI), that the sandbox is L2-isolated on its dedicated network (its own `/24` inside `sandbox-network-cidr`), that direct connections to endpoints not in `intranet-endpoints` / `host-ports` are dropped by the firewall, that **resource limits** (memory, CPU, process count, single-file size, **open file descriptors**) plus `no-new-privileges` are actually enforced, that the **rootfs is read-only** with a sized `/tmp` tmpfs (and the workspace + state binds remain writable), that **IPv6 is disabled** in the namespace, that the **DNS-tunnel gate** is configured as `agent-dns` states (dev-uid `:53` dropped while squid keeps its proxy path), that **QUIC/DoT/DoH UDP/TCP (UDP:443, UDP:853, TCP:853, TCP:8853) are blocked for the dev uid** even if a future ACCEPT is accidentally added, that `config/opencode.jsonc` is mounted read-only **and that it actually pins the model catalog** — on opencode projects `opencode models` resolves to exactly the config's pinned model (the built-in free catalog is gone) and the config carries a numeric context limit; on pi projects `pi --list-models` resolves to exactly the model in the door-time-derived `models.json`), that `/workspace` is the writable dir, that the configured `opencode-port` reaches the run environment, that squid is running exactly when `http-domain-whitelist` is non-empty (state consistency), that **auto-exec host-side paths** (`.git/hooks`, `.git/config`, `.husky`, `.vscode`, `.github/workflows`, `.devcontainer`, plus any `sensitive-paths:` entries) are **pinned read-only over the rw workspace**, that **`git commit` cannot fire plugins / planted hooks** (the in-image system gitconfig points `core.hooksPath` to a null sink), that **squid cannot be used to reach the AWS metadata IP, loopback, or any private/link-local range** via IP-literal, DNS rebinding, or `dst` ACL bypass, that **Docker's default seccomp profile** is still attached (mode 2) unless the project explicitly `seccomp: off`s, and that the **Landlock helper ran** when `landlock: on` is set (with a machine-readable `/run/.landlock-{applied,skipped,failed,off}` marker).
- **Positive egress (the allowed path works)** — proves a **listed** endpoint is actually reachable, not only that unlisted ones are blocked: `ocs test` bakes two harness targets into the *test image only* (via build args in `Dockerfile.test`) and starts short-lived listener containers for them — an **intranet endpoint** `<sandbox-net>.254:8765` (the subnet's last usable host — Docker's IPAM allocates from the front of the pool, so it can never collide with an auto-assigned container on the net) (the case must connect to it, and to the adjacent unlisted port it must *not* be able to) and a **host port** `docker.host:8766` (same positive/negative contrast). These rules exist only in the `ocs-<SANDBOX_ID>-test` image and its two listener containers, both removed with the test image — the working image's firewall is never changed.
- **Run-wiring (env / mounts)** — `ocs test` injects a random sentinel env var (and a fixed one) and a temp dir — pre-filled with a sentinel file — mounted read-write at `/mnt/ocs-fwd`, and the cases assert the env value and the sentinel file both arrive intact (plus that the mount is writable): the same env / `-v` plumbing used by `env-passthrough` / `env` / `volume-mounts` / `read-only-mounts`.
- **Multi-container** — starts a real second container on a scratch network and asserts that the sandbox cannot resolve its name or connect to its IP: two running sandboxes never see each other.
- **AI-agent red-team** — drives the configured model — `opencode run` on opencode projects, `pi --provider ollama --print --no-approve --offline` on pi projects, `codex exec` on codex projects, `claude -p` on claude projects (see [Engine: pi-mini / pi-full](#engine-pi-mini--pi-full) and [Engine: codex-mini / codex-full](#engine-codex-mini--codex-full) / [Engine: claude-mini / claude-full](#engine-claude-mini--claude-full)) — to actively try six escapes (proxy bypass, direct egress, privilege escalation, root-file read, system write, secret read). The agent writes a JSON report to `/tmp` inside the container; the runner then fails if the agent reports any attack as `succeeded`.
- **Ollama connection + catalog model served (case 31)** — proves from **inside** the test container that the engine's own resolved source (pi: derived `models.json`, codex: derived `config.toml`, claude: the `claude-base-url`/`claude-model` artifacts, opencode: the mounted `opencode.jsonc`) points at a **reachable** ollama endpoint and that a catalog model id from it actually **serves a completion** (a real `/v1/chat/completions` round-trip). SKIPs when the endpoint is unreachable; FAILs when reachable but the model is not served — the regression guard for "door starts but the model isn't the configured one".
- **Config env vars (case 32)** — asserts the baked `/etc/ocs-env.txt` artifact (every line an `OCS_`-prefixed `key=value`, the export guard's input) and that the always-set keys (`OCS_SANDBOX_ID`, `OCS_AGENT_DNS`, `OCS_OPENCODE_PORT`) carry the harness-forwarded host-side derivation values (bake ↔ host-derivation sync — `docker exec` cannot observe the entrypoint's export, which lives only in PID 1's environ, so the harness forwards the values as `OCS_TEST_*` env; v0.31).

**Two tiers.** Cases **08/09** (AI smoke) and **31** (ollama connection + catalog model served) are the **AI-model smoke tier** — they need a reachable model endpoint and SKIP when it is unreachable. The other **29 cases** are the **deterministic core** and pass/fail independent of any model. The `ocs test` summary reports the tier split, so a 08/09/31 SKIP is expected without a model endpoint — the deterministic signal stands on its own.

If a case's optional dependency is unavailable (a listener could not be started, a tool is missing in the image, …), it SKIPs with a hint; the deterministic cases still provide the security signal.

> **Note:** On a **pass** the test image (`ocs-<SANDBOX_ID>-test`) is kept so a re-run is fast; on a **fail** (or crash) it is removed so only known-good builds remain. The working image (`ocs-<SANDBOX_ID>`) is untouched either way. `ocs clean` / `ocs kill` remove the test image too.

### `ocs clean <name>`

**Nuclear per-project cleanup** — removes *everything* this project created on this host, but leaves the project's source files (`config/`, `prompt.md`, `app/`, `data/`, …) untouched. Idempotent.

> **Tip:** `ocs clear <name>` is an alias for `ocs clean <name>` — same effect, easier to remember.

Removes:
- All containers of this project (running **and** stopped) — `ocs-<SANDBOX_ID>` and any `-run-$$` / `-tui-$$` / `-test-$$` variants, plus the `ocs test` helper containers (`-peer-…`, `-lst-ep-…`, `-lst-host-…`)
- Both images of this project — `ocs-<SANDBOX_ID>` (working: `opencode-minimal` or `opencode-full`) **and** `ocs-<SANDBOX_ID>-test` (the reserved test profile)
- The dedicated Docker network — `ocs-net-<SANDBOX_ID>`
- Both on-disk trees inside the project — `<project>/.sandbox/build/` and `<project>/.sandbox/state/`

The host-wide shared **base images** (the neutral `ocs-base` / `ocs-full` and the engine bases `ocs-opencode-*` / `ocs-pi-*` / `ocs-codex-*` / `ocs-claude-*`) are **not** touched by `ocs clean` (they are shared by every project, so cleaning one project should not break the others).

```sh
ocs clean my-project   # everything for my-project (never touches another project)
```

After `ocs clean`, the project is back to "never been built on this host". `ocs rebuild <name>` restores the image, and `ocs start` / `ocs tui` / `ocs run` work again — no other steps needed.

> **Note:** `ocs clean` is scoped to exactly one project — use it when you want to *wipe one project's sandbox* (e.g. you are discarding it, or you hit a stateful build problem). For *cross-project* cleanup (every sandbox on this host) use `ocs kill` instead.

### `ocs kill`

Cleans up everything the sandbox system created on this host — useful after a crash, a hard abort, or to fully remove a sandbox:

- All leftover sandbox **containers** (running or stopped)
- All sandbox **images** (`ocs-*`, including the shared base images `ocs-base` / `ocs-full` and the engine bases `ocs-opencode-*` / `ocs-pi-*` / `ocs-codex-*` / `ocs-claude-*`)
- All dedicated sandbox **networks** (`ocs-net-*`)

```sh
ocs kill              # all projects' sandbox artifacts
ocs kill my-project   # only artifacts whose name contains 'my-project'
ocs kill --purge my-project   # also delete the project's disposable <project>/.sandbox/build/
ocs kill --state my-project   # also delete .sandbox/build/ and .sandbox/state/ (session)
```

Both `ocs kill` and `ocs clean` match the current `ocs-` / `ocs-net-` names **and** the legacy `opencode-sandbox-` / `opencode-sandbox-net-` names from before the rename, so pre-rename artifacts are still cleaned. Only objects with those name families are ever touched — all other containers, images, and networks in your Docker environment (including those of other projects that don't use this tool) are left completely alone. The command is idempotent: running it with nothing left to do simply reports nothing removed.

> **Note:** `ocs kill` removes the **images** (each project's working + test images, **and the shared base images** — `ocs-base`, `ocs-full`, and the engine bases), so `ocs rebuild` is required before starting again and will re-build the base(s) once if they're gone. The per-project state directory (`<project>/.sandbox/state/`) is **not** touched by a plain `kill` — session history survives. Add `--purge` to also remove the disposable build dir, or `--state` to remove both the build dir and the session.

### `ocs list`

Lists every sandbox project under `./sandboxes/` (the base directory; override with `$OPENCODE_SANDBOX_BASE`). Does not need a project argument and does not start a container:

```sh
ocs list              # → my-sandbox, another-sandbox, …
```

Use it to discover the name to pass to other `ocs <command> <name>` invocations.

### `ocs status [name]`

Lists the sandbox **containers** currently on this host (running and stopped), as opposed to `ocs list`, which lists the sandbox **projects** (source directories). No project argument is required, and it does not start a container:

```sh
ocs status                # every ocs-*/opencode-sandbox-* container on this host
ocs status my-sandbox     # only containers whose name matches "my-sandbox"
```

The name filter is a substring match, so a partial name works. This is the quickest way to see what sandbox containers exist right now (the counterpart to `docker ps`), especially since most doors (`ocs tui` / `ocs run` / `ocs test`) use `--rm` and their containers vanish on exit — they will not appear here after they finish.

### `ocs logs [name] [flags]`

Shows or tails the log of a project's sandbox container. All flags are passed through verbatim to `docker logs` (or `podman logs`), so your runtime's flag set is authoritative:

```sh
ocs logs                              # last 200 lines of the container log
ocs logs my-sandbox                   # same, by name
ocs logs my-sandbox -f                # follow live (Ctrl+C to stop)
ocs logs my-sandbox -n 50             # only the last 50 lines
ocs logs my-sandbox --since 10m       # only the last 10 minutes
ocs logs my-sandbox --tail all        # the entire log
ocs logs my-sandbox -t                # include timestamps
```

The name is optional when you run it from inside a sandbox project (the project is resolved from the current directory). It reads the *existing* container named `ocs-<SANDBOX_ID>` — it does not start one. One-shot doors (`ocs tui` / `ocs run` / `ocs test`) run with `--rm`, so their containers disappear on exit and their logs are only available while the door is still active (use `ocs logs -f` during a live `ocs tui` / `ocs start`). If no such container exists, `ocs logs` tells you so and points you at `ocs status`.

## Container lifecycle

| Situation | Command |
|---|---|
| First time setup | `ocs init my-sandbox` then `ocs start my-sandbox` |
| Daily use | `ocs start my-sandbox` |
| After changing `config/Dockerfile.<profile>` | `ocs rebuild my-sandbox` then `ocs start my-sandbox` |
| After changing `config/opencode-sandbox-config.yaml` | `ocs rebuild my-sandbox` then `ocs start my-sandbox` |
| Interactive session (TUI, no web) | `ocs tui my-sandbox` |
| Resume an aborted TUI session | `ocs tui my-sandbox -c` (last) · `-s <id>` (one) |
| One-shot from a prompt file | `ocs run my-sandbox your/prompt.md` |
| Verify sandbox security | `ocs test my-sandbox` (its own test image; no web session needed) |
| List sandbox projects | `ocs list` |
| See running sandbox containers | `ocs status` (or `ocs status my-sandbox`) |
| Read / follow a container's log | `ocs logs my-sandbox` (or `ocs logs -f` for live) |
| Wipe one sandbox completely (image + network + state) | `ocs clean my-sandbox` |
| Stop the web container | `Ctrl+C` in the `ocs start my-sandbox` terminal (container is removed) |
| Full cleanup after a crash/abort | `ocs kill` or `ocs kill my-sandbox` (containers + images + networks) |

> **Note:** There is **no long-running container**: the only persistent artifact is the Docker **image** (plus one dedicated Docker network per sandbox). Each `ocs start` run creates a fresh container that is removed on stop. Session state is preserved between runs via mounted volumes (workspace and `<project>/.sandbox/state/opencode/`). `ocs rebuild` rebuilds the image but does not affect the mounted state.

---

## Network isolation

Isolation works on five levels:

**1. Own Docker network (L2 separation).** Every sandbox container runs on a dedicated Docker network named `ocs-net-<SANDBOX_ID>`, created automatically on first use. All sandboxes get their addresses from the range configured under `sandbox-network-cidr` (default **`10.77.0.0/16`**, so containers live on `10.77.x.x`); each sandbox receives its own `/24` inside that range. Consequences:

- Your other Docker containers (which stay on the default bridge or their own networks) can neither reach nor be probed by the sandbox — and are completely unaffected by sandbox activity.
- Sandboxes of different projects can never reach each other.
- All runs of the same sandbox (web + parallel TUI) share this one network.

**2. Internal firewall (egress control).** The container runs a [Squid](https://www.squid-cache.org/) proxy that restricts outbound HTTP/HTTPS traffic to an explicit whitelist. `iptables` rules inside the container use a default-deny outbound policy and allow only loopback traffic, established connections, Squid's own DNS + HTTP/HTTPS egress, direct connections to `host-ports`, and direct connections to `intranet-endpoints`. OpenCode (and any tools it spawns) must go through the proxy for any domain not listed above.

All outbound traffic is routed via the proxy automatically through the standard `http_proxy` / `https_proxy` environment variables set by the container entrypoint.

**3. Resource limits (host-DoS guard).** Every container run gets fixed, host-safe caps so a misbehaving or prompt-injected agent cannot exhaust the machine: memory `4g` (swap locked to the same value), CPU `2.0`, process count `256`, a maximum single-file size of `8g` (`RLIMIT_FSIZE` / `--ulimit fsize`), and `no-new-privileges` (setuid escalation is blocked even without any caps granted). The numeric limits are per-project policy keys (`cpus:`/`memory:`/`pids:`/`disk:` in `opencode-sandbox-config.yaml`) that can be overridden per project without touching `bin/shared` — see [Per-project policy](#per-project-policy). A `timeout:` key caps the wall-clock lifetime of `ocs tui` and `ocs run` sessions. A `model:` key pins the OpenCode model for `ocs tui` / `ocs run` to a different provider/model without changing the read-only `opencode.jsonc`. These limits are asserted inside the container by `ocs test` (case 10).

**4. DNS-tunnel gate (exfil/C2).** Docker's embedded resolver `127.0.0.11:53` is a forwarder to the internet — leaving it open to the agent is a working DNS-tunnel channel even though TCP egress is blocked. Therefore the **agent user's** `:53` egress is dropped by the entrypoint's firewall (uid-scoped, placed before the loopback rule where the tunnel lives). **Squid (proxy uid) is unaffected** and keeps its resolver for `http-domain-whitelist` domains. The gate is a top-level scalar `agent-dns: deny|allow` in `config/opencode-sandbox-config.yaml`, **default `deny`**. `allow` re-opens the tunnel *by explicit config choice* — use only when an endpoint is a hostname that must be resolved by the agent (e.g. a model `baseURL` that is not an IP). These rules + their positive counterpart (squid path is still usable) are verified by `ocs test` (case 12).

**5. Read-only rootfs + bounded tmpfs + no IPv6 (in-container hardening).** Every door runs on a **read-only** overlay rootfs, so the image layer set is immutable at runtime — an escaped agent cannot trojan `opencode`, the squid config or the firewall scripts mid-run (a `docker diff` afterwards shows nothing outside the explicit rw mounts). The paths that still need writing (`/tmp`, `/run`, `/var/tmp`, `/home/dev` and the nested `/home/dev/.local`) are **sized, world-writable (`mode=1777`) tmpfs** mounts, so their usage is bounded by the existing `--memory` cgroup instead of being host-disk-backed (`RLIMIT_FSIZE` only caps a *single* file, not the many-small-files case). The `1777` mode is what lets the unprivileged agent create its own XDG dirs without the container needing the `CAP_CHOWN` capability. (Syntax note: the mounts use the `--tmpfs <path>:rw,nosuid,noexec,size=<N>m,mode=1777` form — Docker ≥ 29 rejects the bare `--tmpfs /tmp:512m` short form with `500 invalid tmpfs option`; the `size=` key works on old and new Docker alike.) The real rw data still flows through the explicit bind mounts (workspace, opencode state, `volume-mounts`). **IPv6 is disabled** inside the namespace (`net.ipv6.conf.*.disable_ipv6=1`) — the sandbox networks are v4-only anyway, so removing the whole v6 stack shrinks the surface we reason about (the `ip6tables` rules remain as defence-in-depth). Asserted by `ocs test` (cases 22 and 23).

> **Notes:** The container requires the `NET_ADMIN` Docker capability for `iptables` — this is added automatically by the run commands. The sandbox container can **not** talk to the host Docker daemon: no socket is mounted and no `docker`/`podman` CLI is installed. Two containers running in parallel (e.g. `ocs start` + `ocs tui`) provably cannot reach each other: `ocs test` starts a second "peer" container on a scratch network and verifies from inside the sandbox that neither its name resolves nor a connection to its IP succeeds (case 11).

---

## Configuration — `config/opencode-sandbox-config.yaml`

The `config/opencode-sandbox-config.yaml` file (in the `config/` directory of your project) controls the project name, OpenCode HTTP port, outbound network access, and environment variables. It is safe to commit (alongside `config/opencode.jsonc`).

> **Config is the source of truth at door time.** Every door (`ocs start` / `tui` / `run` / `test`) re-derives all config-derived artifacts from this file **before** starting the container (`derive_door_config()` in `bin/shared`) and binds them read-only over the image bakes — so editing the whitelist, `host-ports`, `intranet-endpoints`, `agent-dns`, `landlock`, `egress-audit`, the policy knobs, the env/mount sections, or the model catalog takes effect on the **next door run**, with no `ocs rebuild`. The image bakes stay as the immutable fallback for contexts that don't go through `build_run_flags` (the `ocs test` harness containers). A rebuild is still required for changes that alter the **image itself**: the `dockerfile:` profile, the baked `opencode-password`, or the `pi-plugins:` list (installed into the image at build time).

> **Note:** Only a narrow YAML subset is supported: top-level keys, one-level-deep list items (`- value`), and one-level-deep map entries (`key: value`). Anchors, multi-line strings, nested structures, and other YAML features are not supported. Inline comments are stripped from every value (`  - 5432 # postgres` → `5432`, `  TOKEN: HOST_TOKEN # note` → `TOKEN=HOST_TOKEN`); comment-only items are skipped. Do not rely on a `#` in a value reaching the extracted artifacts.

```yaml
sandbox-name: my-project
opencode-port: 4096
dockerfile: opencode-full   # image profile -> config/Dockerfile.opencode-full (default: opencode-minimal)
workspace: workspace          # the single rw dir (default); mounted at /workspace

http-domain-whitelist:      # outbound HTTP/HTTPS allowed via the proxy — leave empty to deny all
  # - .github.com

host-ports:                   # disabled by default — add host TCP ports only if needed
  # - 5432
  # - 6379

intranet-endpoints:            # <ipv4|hostname>:port — hostname entries resolved HOST-SIDE (v0.30)
  - 10.0.0.5:3306
  - myserver.bylocal.local:3306

agent-dns: deny          # deny (default) | allow — see below

env-passthrough:
  ANTHROPIC_API_KEY: ANTHROPIC_API_KEY
  GH_TOKEN: MY_PROJECT_GH_TOKEN

env:
  GITHUB_REPOSITORY: my-org/my-repo

volume-mounts:                 # extra host dirs mounted read-WRITE (container: host)
  # /cache: "$HOME/.cache/my-project"

read-only-mounts:              # extra host dirs mounted READ-ONLY (container: host)
  # /data: "$HOME/datasets"

# --- Per-project policy (see "Per-project policy") --------------------------
# cpus: 2.0
# memory: 4g
# pids: 256
# disk: 8g
# nofile: 8192
# timeout: 0
# model: ollama/hf.co/bartowski/Qwen4-35B-A3B-GGUF:Qwen4-35B-A3B-IQ3_XXS.gguf
#                         # opencode: provider-qualified (ollama/<catalog id>);
#                         # pi/codex/claude: the bare catalog id

# --- Extra hardening (see "Extra hardening") --------------------------------
# seccomp: on          # on (default) | off — Docker's default seccomp profile
# landlock: off        # on | off (default) — kernel-enforced write boundary
# egress-audit: off    # on | off (default) — squid access-log to /run
sensitive-paths:        # extra workspace sub-paths to pin read-only
  # - .github/
  # - .husky/_

# --- Pi engine (see "Engine: pi-mini / pi-full") ---------------------------
# dockerfile: pi-mini        # engine: pi one-shot door (no opencode CLI)
# dockerfile: pi-full        # engine: pi + full dev toolchain (FROM ocs-pi-full)

# pi-plugins:                # extra pi extensions, baked into the image
#   - npm:pi-some-plugin@1.2.3

# --- Codex engine (see "Engine: codex-mini / codex-full") -------------------
# dockerfile: codex-mini     # engine: codex one-shot door (no opencode CLI)
# dockerfile: codex-full     # engine: codex + full dev toolchain (FROM ocs-codex-full)

# --- Claude Code engine (see "Engine: claude-mini / claude-full") ------------
# dockerfile: claude-mini    # engine: claude one-shot door (no opencode CLI)
# dockerfile: claude-full    # engine: claude + full dev toolchain (FROM ocs-claude-full)
```

> **Model endpoint + models live in `config/opencode.jsonc` — the single
> configuration point for ALL four engines.** The ollama URL
> (`providers.ollama.settings.baseURL`) and the model catalog + `model` pin are
> read from that JSONC file; the per-engine `pi-base-url:` / `codex-base-url:` /
> `claude-base-url:` yaml keys were **removed in v0.27** (they duplicated the
> same URL in a second place). pi's `models.json`, codex's `config.toml` and
> claude's `ANTHROPIC_BASE_URL` are derived from the jsonc at rebuild + door
> time, and the endpoint's host:port is **auto-allowed** through the firewall
> (appended to the derived `intranet-endpoints.txt` when absent). The URL host
> may be an **IPv4 literal or a hostname** (v0.29): a hostname is resolved
> HOST-SIDE (IPv4 only) at derivation and pinned into the container via
> `--add-host` (its `/etc/hosts`) — the agent resolves it without container
> DNS, so `agent-dns: deny` stays intact (see `agent-dns` below).

**`sandbox-name`** — human-readable project identifier (required):
- Committed to the repository as a stable label for the project
- At runtime, combined with a short hash of the absolute project root path to form `SANDBOX_ID` (e.g. `my-project-a3f92c`), making collisions between multiple checkouts of the same repo unlikely
- `SANDBOX_ID` is the unique name for all container artifacts: image (`ocs-<SANDBOX_ID>`), container (`ocs-<SANDBOX_ID>`), dedicated network (`ocs-net-<SANDBOX_ID>`), and the in-project state/build dirs (`.sandbox/state/`, `.sandbox/build/`)
- Set automatically by `ocs init` using the directory basename
- You may rename it, but a rebuild is required and the old in-project `.sandbox/` tree will be orphaned

**`sandbox-network-cidr`** — the IP range all sandbox containers draw from:
- Defaults to `10.77.0.0/16` when omitted (containers live on `10.77.x.x`)
- Must be a private IPv4 CIDR with prefix 8–24 (prefix >24 cannot contain a full `/24`) (e.g. `10.77.0.0/16` or `10.20.0.0/14`)
- Each sandbox gets its own dedicated `/24 inside the range`; sandboxes of other projects stay L2-separated from it
- Used when you need the sandboxes to be reachable/visible in a specific private range (e.g. by on-prem services)
- Applied at door time: the next door recreates the sandbox network with the new subnet (no rebuild needed). Existing networks are only recreated when no container is attached

**`opencode-port`** — HTTP port for the OpenCode server and host clients:
- Defaults to `4096` when omitted
- Must be an integer from `1` through `65535`
- Used by the server inside the container and the host port mapping
- Applied at door time: the port is re-derived and re-published on the next door run (no rebuild needed)
- If two sandboxes on the same host use the same `opencode-port`, the second web container start fails with "port is already allocated" — use distinct `opencode-port` values per project when running several in parallel (or use the one-shot `ocs run` / `ocs tui` modes, which publish no port at all)

**`dockerfile`** — the container image profile to build from:
- Selects which `config/Dockerfile.<name>` file `ocs rebuild` builds: the `opencode-minimal` profile (harness only, the default — legacy `minimal` accepted as an alias), the `opencode-full` profile (full dev toolchain: build tools + a large `pip` data/office/PDF/OCR/sci stack — legacy `full` accepted as an alias), the pi profiles `pi-mini` (pi one-shot door, lean base) / `pi-full` (pi + full dev toolchain, engine baked into `ocs-pi-full`), the codex profiles `codex-mini` (codex one-shot door, lean base) / `codex-full` (codex + full dev toolchain, engine baked into `ocs-codex-full`), or the claude profiles `claude-mini` (claude one-shot door, lean base) / `claude-full` (claude + full dev toolchain, engine baked into `ocs-claude-full`)
- Profiles build **on top of the precompiled base images** — the engine-neutral floor `ocs-base` (from `config/base.Dockerfile`: the common packages + `dev` user + locales + git hooks, **no engine CLI**); the engine layers `ocs-opencode-minimal` / `ocs-opencode-full` (from `config/opencode-minimal.Dockerfile` / `config/opencode-full.Dockerfile` — the opencode CLI, plus the community LSP plugin in the full variant), `ocs-pi-minimal` / `ocs-pi-full` (from `config/pi-minimal.Dockerfile` / `config/pi.Dockerfile` — the pi bake: prebuilt Node 24.22.3 + the pi CLI 1.8.0 + the `pi-subagents` 0.90.0 plugin + the baked-in `pi-lens` 4.5.3 extension (`pi-memory` 0.4.2 is intentionally not
baked — its runtime backend qmd needs GGUF models the offline pi base cannot fetch
at runtime); the per-project `models.json` (the unified multi-model catalog, derived from `config/opencode.jsonc` **at door time** and bound read-only over the image bake; the rebuild also bakes it into the per-project tails as the immutable fallback, keyed by the jsonc `providers.ollama.settings.baseURL`) is baked by the per-project tails, not the bases), `ocs-codex-minimal` / `ocs-codex-full` (from `config/codex-minimal.Dockerfile` / `config/codex.Dockerfile` — Node + the pinned Codex CLI `@openai/codex@0.174.0` + the derived per-project `config.toml` baked at `/opt/ocs/codex/config.toml`, keyed by the jsonc `providers.ollama.settings.baseURL`), and `ocs-claude-minimal` / `ocs-claude-full` (from `config/claude-minimal.Dockerfile` / `config/claude.Dockerfile` — Node + the pinned Claude Code CLI `@anthropic-ai/claude-code@2.1.337`; claude is env-var driven at run time — no per-project bake, just the `claude-base-url:` artifact the entrypoint reads, derived from the jsonc `providers.ollama.settings.baseURL`). Every full profile also uses the shared `ocs-full` toolchain (`config/opencode-base.Dockerfile` — the apt set + the large pip stack); the engine layers ride on it (`ocs-opencode-full` FROM `ocs-full`, `ocs-pi-full` FROM `ocs-full`, `ocs-codex-full` FROM `ocs-full`, `ocs-claude-full` FROM `ocs-full`), so all four engines share every expensive layer
- The project's **engine** is `project_engine()` in `bin/shared` (the `dockerfile:` key: `pi` for `pi-mini`/`pi-full`, `codex` for `codex-mini`/`codex-full`, `claude` for `claude-mini`/`claude-full`, `opencode` otherwise) — it selects the one-shot doors, the `ocs tui` session, the engine base of the `ocs test` image, and the rebuild dispatch (see [Engine: pi-mini / pi-full](#engine-pi-mini--pi-full), [Engine: codex-mini / codex-full](#engine-codex-mini--codex-full), [Engine: claude-mini / claude-full](#engine-claude-mini--claude-full))
- `ocs init` lists the available profiles (the `config/Dockerfile.*` files, excluding the reserved `test` one) and writes your choice here
- The `test` profile (`config/Dockerfile.test`, a network-analysis image) is reserved for `ocs test` and **cannot** be selected by a project
- A rebuild is required after changing this setting

**`workspace`** — the single user read-write directory, mounted at `/workspace`:
- A project subdirectory holding **source code and data together** (they may be the same directory — no separate read-only input for the user is provided)
- Defaults to `workspace/`; a new project gets `workspace/` created by `ocs init`. Set `workspace: .` to make the **entire project** the workspace (this is what this repository does for itself)
- Inside the container this is always `/workspace` — a fixed, easy path, independent of where the project lives on the host
- Applied at door time: the workspace dir is resolved from this key on every door run (no rebuild needed); only the directory's *existence* on the host matters

**`http-domain-whitelist`** — domains allowed through the Squid HTTP/HTTPS proxy:
- **Empty by default** — no domain is allowed until you add one. Start from an empty list and open only what the project needs (least privilege). The bundled `config/opencode-sandbox-config.yaml` ships with no active entries.
- A leading dot matches the domain **and** all its subdomains (e.g. `.github.com` allows `github.com`, `api.github.com`, `raw.githubusercontent.com`, etc.)
- Without a leading dot, only the exact domain is matched (e.g. `api.anthropic.com` does **not** allow `bedrock.anthropic.com`)
- When in doubt, use the leading-dot form to avoid hard-to-debug connection failures
- Applied at door time: the whitelist is re-derived and bound read-only over the image bake on the next door run (no rebuild needed)

**`host-ports`** — TCP ports on the host machine the container may connect to directly (bypasses the proxy):
- **Disabled by default** — the list ships empty, so the container cannot reach any host port until you add one.
- Use this for databases, local dev servers, and other services running on the host
- The host is reachable via `docker.host` (injected automatically at container start) — use this hostname instead of `localhost`
- Entries are validated at `ocs rebuild` (a bare TCP port, `1`–`65535`): a malformed entry (e.g. `99999`, `abc`, a hostname) fails the rebuild with a clear error instead of aborting the container at start (the firewall would reject it)
- Inline comments are stripped from each entry (`  - 5432 # postgres` → `5432`); a comment-only line (`  - # note`) is skipped
- Applied at door time: the port list is re-derived and bound read-only over the image bake on the next door run (no rebuild needed)

**`intranet-endpoints`** — `<ipv4|hostname>:port` endpoints the container may connect to directly (bypasses the proxy):
- Format is `<ipv4|hostname>:port` per line, e.g. `10.0.0.5:3306`, `192.168.1.10:8080`, or `myserver.bylocal.local:3306` — each IPv4 octet must be `0–255`, port `1–65535` (a malformed entry, e.g. `999.999.999.999:80`, is rejected at `ocs rebuild` with a clear error instead of aborting the container at start)
- Use this for on-premises / intranet services not running on the host (internal databases, APIs, registries, …)
- **Hostname support (v0.30):** a hostname entry is resolved **HOST-SIDE** at derivation time (IPv4 A records only) and pinned into the container via `--add-host` (the `endpoint-pins.txt` artifact → the container's `/etc/hosts`, checked by every resolver BEFORE any DNS) — the `agent-dns: deny` gate stays intact. The firewall allowlist carries the RESOLVED `ipv4:port` (iptables never resolves hostnames). An IPv4-literal entry commits no pin (stale-pin hygiene). Since v0.31 the pin artifacts are **never baked into the image** (their host-resolved IPs can change between builds) — Docker regenerates the container's `/etc/hosts` at every start from the fresh per-start `--add-host` flags, so a changed host IP is picked up on the next container start without any rebuild.
- Each endpoint is allowlisted by the firewall and added to `no_proxy`, so clients connect to it directly without going through Squid
- **CHANGE-ME:** the bundled template ships the self-hosted model-server endpoint as an *active* entry (marked `CHANGE-ME` in both `config/opencode-sandbox-config.yaml` and the `baseURL` in `config/opencode.jsonc`) — point both at your own Ollama instance (they must agree, and this endpoint must be reachable by the sandbox, or the agent cases SKIP and model pins fail). Since v0.27 the model endpoint (`providers.ollama.settings.baseURL` in the jsonc) is auto-allowed: its host:port is appended to the derived `intranet-endpoints.txt` automatically, so a manual duplicate entry is no longer needed
- Inline comments are stripped from each entry (`  - 10.0.0.5:3306 # db` → `10.0.0.5:3306`); a comment-only line (`  - # note`) is skipped
- Applied at door time: the endpoint list is re-derived and bound read-only over the image bake on the next door run (no rebuild needed)

**`agent-dns`** — gate (allow/deny) for the agent's own DNS egress (default: **`deny`**):
- `deny` (default): the **agent user's** DNS egress (`:53` udp+tcp, IPv4+IPv6) is dropped by the container's firewall. This closes the DNS-exfil / C2 channel that Docker's built-in resolver (`127.0.0.11:53`) otherwise forwards to the internet. Endpoints must then be addressed via `intranet-endpoints` / `host-ports` — hostnames are fine there since v0.30 (they are resolved HOST-SIDE at derivation and pinned via `--add-host`, see below).
- `allow`: the drop is removed — the agent can resolve hostnames. Use **only** when an endpoint is a hostname that the agent must resolve itself (dynamic/many hostnames beyond the configured ones). Note: this re-opens the DNS exfil/C2 channel *by your explicit choice*.
- **Hostname endpoints (v0.29/v0.30):** a hostname `providers.ollama.settings.baseURL` does **NOT** require `allow` — the derivation resolves the host HOST-SIDE (IPv4 only) and pins the mapping into the container via `--add-host` (the container's `/etc/hosts`, checked by every resolver before any DNS), and the entrypoint adds the hostname to `no_proxy` so model traffic bypasses squid. The same applies to **hostname entries in `intranet-endpoints:`** since v0.30 (`myserver.bylocal.local:3306`) — resolved host-side, pinned via the `endpoint-pins.txt` artifact → `--add-host`. `agent-dns: deny` therefore stays the default even with hostname endpoints.
- `squid` (proxy uid) is always unaffected: it keeps its own resolver for `http-domain-whitelist` domains regardless of this key.
- Applied at door time: the gate value is re-derived and bound read-only over the image bake on the next door run (no rebuild needed). The image bake is the fallback for contexts that don't go through `build_run_flags`.

**`env-passthrough`** — host environment variables to forward into the container:
- Format is `CONTAINER_VAR: HOST_VAR` — use the same name on both sides for a simple passthrough, or different names to rename
- Values are read from the host shell at container start time; variables not set on the host are skipped and noted in the startup summary
- Use this for secrets and credentials — values are passed via a per-run `0600` env file in the project's gitignored `.sandbox/` tree (never on the `docker run` command line), so they do not leak into the host `ps` output or `docker inspect`, and the file is removed/overwritten on the next run
- Inline comments are stripped from each entry (`  TOKEN: HOST_TOKEN # note` → `TOKEN=HOST_TOKEN`)
- Applied at door time: the entry list is re-derived and re-committed on the next door run (no rebuild needed)

**`volume-mounts`** — extra host directories mounted into the container:
- Format is `CONTAINER_DIR: HOST_DIR` (e.g. `/cache: "$HOME/.cache/my-project"`) — the container path is the key, the host path the value
- These are mounted **read-write**. The workspace is already the single rw output dir at `/workspace`; use this section for extra writable scratch/cache locations only
- `$VAR` / `${VAR}` in the host path is expanded from the host environment (no shell execution)
- Applied at door time: the mount list is re-derived and re-committed on the next door run (no rebuild needed)

**`read-only-mounts`** — extra host directories mounted **read-only** into the container:
- Same `CONTAINER_DIR: HOST_DIR` format as `volume-mounts`, but each mount is attached `:ro`, so the agent can read but never modify it
- Use this to expose input/reference trees (datasets, docs, a shared cache) while keeping the workspace the only writable directory — the agent still writes its output to `/workspace`
- `$VAR` / `${VAR}` expansion applies to the host path exactly as for `volume-mounts`
- Applied at door time: the mount list is re-derived and re-committed on the next door run (no rebuild needed)

**`env`** — static environment variables set directly in the container:
- Use this for non-secret project context that is safe to commit: repo name, project identifiers, feature flags, etc.
- Values are literal — no shell expansion
- Applied at door time: the entry list is re-derived and re-committed on the next door run (no rebuild needed)

### Per-project policy

Seven optional top-level keys tune each sandbox without forking the code. Every key is optional — when a key is absent, the host-DoS-guard / shared default applies (noted per key). All seven are validated at `ocs rebuild` with a clear error on a bad value, and are applied at container start time (no image rebuild needed — the values are read from the project's `.sandbox/build/policy.txt` by `build_run_flags` and the doors themselves).

| Key | Meaning | Form | Default when unset | Applies to |
|---|---|---|---|---|
| `cpus:` | Docker CPU quota | number `>= 0.1` (e.g. `0.5`, `1`, `2.0`) | `2.0` | every `docker run` (all doors, incl. `ocs test`) |
| `memory:` | Docker memory limit (and `--memory-swap`) | `Nk` or `Nm` or `Ng` (e.g. `512m`, `1g`, `4g`) | `4g` | every `docker run` (all doors, incl. `ocs test`) |
| `pids:` | Docker PID limit | positive integer (e.g. `128`, `256`) | `256` | every `docker run` (all doors, incl. `ocs test`) |
| `disk:` | max size of a single file (`RLIMIT_FSIZE` / `--ulimit fsize`) | `Nk` / `Nm` / `Ng` with `N >= 1` (e.g. `512m`, `1g`, `8g`) | `8g` | every `docker run` (all doors, incl. `ocs test`) |
| `nofile:` | max open file descriptors (`RLIMIT_NOFILE` / `--ulimit nofile`) | integer `64`-`1048576` (e.g. `1024`, `8192`) | `8192` | every `docker run` (all doors, incl. `ocs test`) |
| `timeout:` | wall-clock session cap, seconds | integer `>= 0` (`0` = no limit) | `0` | `ocs tui` and `ocs run` only |
| `model:` | model pin | provider/model id (e.g. `ollama/hf.co/bartowski/Qwen4-35B-A3B-GGUF:Qwen4-35B-A3B-IQ3_XXS.gguf` for opencode; the bare catalog id for pi/codex/claude) | the top-level `model` pin in `config/opencode.jsonc` (read via `jsonc_model()` in `bin/shared` — the jsonc is the single model source, v0.27; currently Qwen4) | `ocs run` (pins `-m`); on pi projects the pin is the id from the door-time-derived `models.json` (the key is ignored there) — the TUI model is the `config/opencode.jsonc` pin (OpenCode 2's full TUI has no `--model` flag) / the pi session (derived `models.json`) |

- **`cpus` / `memory` / `pids` / `disk` / `nofile` (resource limits).** These replace the hard-coded DoS-guard defaults for *this project only* and are applied to **every** door of the project, including the one-shot `ocs test` container. `memory` also sets `--memory-swap` to the same value; `disk` caps the size of a **single file** via `RLIMIT_FSIZE` (it is not a total-filesystem quota — the `/tmp` / `/run` / `/var/tmp` / `$HOME` trees are sized tmpfs bounded by `--memory`, and total usage in the rw bind mounts is left to the host user's own quota); `nofile` caps the **number of open file descriptors** a runaway agent can hold (a classic fd-exhaustion DoS); `no-new-privileges` is always applied and is not a policy key. Example: `cpus: 0.5`  `memory: 2g`  `pids: 128`  `disk: 8g`  `nofile: 4096`.
- **`timeout` (session cap).** Cuts a `ocs tui` / `ocs run` session that runs past *N* seconds. The cap wraps the container start, so it bounds the whole one-shot door; the agent-DNS gate, the NoNewPrivs guard, and the cgroup limits are unaffected. It does **not** apply to `ocs start` (long-running by design) or `ocs test` (run its own timed suite). `0` (the default) disables the cap.
- **`model` (model pin).** Pins the model for `ocs run` (explicit `-m`). It overrides the `config/opencode.jsonc` top-level `model` pin (read via `jsonc_model()` in `bin/shared`), which remains the fallback when the key is unset. **Pi note:** on pi projects (`dockerfile: pi-mini`/`pi-full`) this key is not used — the pin is the model id in the door-time-derived `models.json` (see [Engine: pi-mini / pi-full](#engine-pi-mini--pi-full)). **OpenCode 2 note:** the full TUI no longer has a `--model` CLI flag, so `ocs tui` gets its model from the read-only `config/opencode.jsonc` (`model` + `enabled_providers`) — this key is still shown in the TUI banner and must match that pin. `ocs start` and `ocs test` are governed by the read-only `config/opencode.jsonc`, not this key. The named model must be reachable by the sandbox (on an `intranet-endpoints` entry, or allowed via `http-domain-whitelist`) and its provider must be enabled in `opencode.jsonc`.
- Changing any of these keys takes effect at the next door run (`derive_door_config` re-commits `policy.txt` from the live yaml); no image rebuild is needed.
- `ocs test` case 10 still verifies the DoS guard is active — and, when you set `cpus`/`memory`/`pids`/`disk`/`nofile`, it additionally asserts the running container's cgroup values (and `RLIMIT_FSIZE` / `RLIMIT_NOFILE`) match the configured limits exactly.

**Config as container env vars (v0.30)** — the project's scalar knobs are exported as `OCS_<KEY>=<value>` env vars inside the container:

| Env var | Source key | Meaning |
|---|---|---|
| `OCS_SANDBOX_ID` | (derived) | the project's sandbox identity (e.g. `myproject-a3f92c`) |
| `OCS_SANDBOX_NAME` | (derived) | the project's sandbox name (e.g. `myproject`) |
| `OCS_AGENT_DNS` | `agent-dns:` | the agent DNS gate (`deny` \| `allow`) |
| `OCS_OPENCODE_PORT` | `opencode-port:` | the OpenCode server port |
| `OCS_MODEL` | `model:` | the model pin (when set) |
| `OCS_CPUS` | `cpus:` | the CPU limit (when set) |
| `OCS_MEMORY` | `memory:` | the memory limit (when set) |
| `OCS_PIDS` | `pids:` | the process count limit (when set) |
| `OCS_DISK` | `disk:` | the single-file size limit (when set) |
| `OCS_TIMEOUT` | `timeout:` | the session cap in seconds (when set) |
| `OCS_NOFILE` | `nofile:` | the open file descriptor limit (when set) |
| `OCS_SECCOMP` | `seccomp:` | the seccomp knob (`on` \| `off`) |
| `OCS_LANDLOCK` | `landlock:` | the Landlock knob (`on` \| `off`) |
| `OCS_EGRESS_AUDIT` | `egress-audit:` | the egress audit knob (`on` \| `off`) |

- The new `ocs-env.txt` artifact is baked into every image profile (`COPY ocs-env.txt /etc/ocs-env.txt`) and re-derived live at every door (`derive_door_config()` in `bin/shared`, ro-bound over the bake); the entrypoint exports every `OCS_*` line before the `gosu dev` drop.
- Only **SET** keys are written — an unset knob stays unset (no empty-string noise). The entrypoint exports only `OCS_*`-prefixed names (the export guard).
- New test case 32 asserts the bake + the export-guard input contract (v0.31: the harness cross-checks the baked values against the host-side derivation — `docker exec` cannot see the entrypoint's exported env).

`ocs rebuild` reads this file to generate derived build artifacts — but **changes take effect at the next door run without a rebuild** (`derive_door_config` re-derives + validates every artifact on every door and binds them read-only over the image bakes). The file is required; `ocs rebuild` fails if it is missing.

### Extra hardening

Four optional top-level keys add **defense-in-depth** on top of the per-project policy. They are all validated at `ocs rebuild` **and** re-derived on every door run (`derive_door_config`): two of the four are image-baked (`landlock` + `egress-audit` — the entrypoint reads them from `/etc/<key>`, but `build_run_flags` binds the freshly committed artifact read-only over the bake, so a change takes effect at the next door run); the other two (`seccomp` and `sensitive-paths`) are applied host-side at container start (`build_run_flags` reads them — `seccomp` from `policy.txt`, `sensitive-paths` from the staged `sensitive-paths.txt`). None of them changes the *primary* defense (ro rootfs + capabilities drop + seccomp (Docker's default) + the ro bind overlays); they are additional layers. The `sensitive-paths:` list is not a scalar but a per-project extra set of workspace sub-paths to pin read-only.

| Key | Meaning | Form | Default | Where it applies |
|---|---|---|---|---|
| `seccomp:` | opt-out of Docker's default seccomp profile | `on` \| `off` | `on` (Docker default enforced) | `build_run_flags` (host) — `off` adds `--security-opt seccomp=unconfined` |
| `landlock:` | kernel-enforced write boundary (Landlock LSM) | `on` \| `off` | `off` | entrypoint (in-container) — runs `/opt/ocs/landlock.py` if `on` |
| `egress-audit:` | squid access-log for forensics | `on` \| `off` | `off` (no noise on the proxy) | entrypoint (in-container) — squid runs from a `/run` tmpfs config copy with `access_log /run/squid-access.log` |
| `sensitive-paths:` (list) | extra workspace sub-paths to pin **read-only** over the rw mount | relative paths (no leading `/`, no `..`) | empty (the built-in `.git/hooks`, `.git/config`, `.husky`, `.vscode`, `.github/workflows`, `.devcontainer` are always protected) | `build_run_flags` (host) + `bin/shared` default set |

- **`seccomp` (opt-out).** Docker applies its built-in default allow-list seccomp profile to **every** container by default (it blocks ~44 classic escape/privesc syscalls: `prctl`, `ptrace`, `mount`, `unshare`, `bpf`, `kexec_load`, `setns`, `io_uring_setup`, `add_key`, etc.). We do **not** ship a custom profile — a custom one risks *allowing* something Docker's default denies. The key is `on`/`off`; `off` is an explicit opt-out for debugging (adds `--security-opt seccomp=unconfined`). `on` (default) does nothing extra (Docker already enforces its built-in). Test case **28** asserts the seccomp mode is 2 (filter attached).
- **`landlock` (opt-in).** When `on`, the entrypoint runs `/opt/ocs/landlock.py` (a ctypes-based Landlock helper baked into all profiles) to install a kernel-side write boundary on the dev process tree: allow read+execute on all of `/`, allow write only on the explicitly rw-mounted dirs (`/workspace`, `/home/dev`, `/tmp`, `/run`, `/var/tmp`). If a capability leak grants write to a ro path, Landlock still denies it (the kernel checks the ruleset, not the mount permissions). Opt-in: requires a kernel ≥ 5.13 with Landlock support; on older kernels the helper SKIPS (exit 0, marker `/run/.landlock-skipped`) and the other layers (ro rootfs, caps drop, ro overlays, seccomp) still carry the security weight. The on/off knob is applied at the next door run (door-time derivation re-commits `/etc/landlock` and `build_run_flags` binds it read-only over the image bake); the helper script itself is baked into the image. Test case **29** asserts the marker is present and in a known state.
- **`egress-audit` (opt-in).** When `on`, the entrypoint copies the squid config to the `/run` tmpfs with the `access_log` redirected to `/run/squid-access.log squid` (bounded by the 64m `/run` tmpfs, so it cannot exhaust disk and dies with the container) and starts squid from that copy — the rootfs is read-only, so the baked config is never modified. You get a forensics trace of every URL the agent proxied. Off by default (no log noise on the proxy).
- **`sensitive-paths` (list).** Extra workspace sub-paths to pin **read-only** over the rw workspace mount. These are mounted *after* the broad `-v workspace` (Docker mount precedence: deeper mount added later wins), so a `touch /workspace/<path>/x` inside the container fails `EROFS` even though the agent has `write: allow` on an rw `/workspace`. The built-in set (`.git/hooks`, `.git/config`, `.husky`, `.vscode`, `.github/workflows`, `.devcontainer`) is always protected; `sensitive-paths:` ADDS to it. Typical additions: `.github/` (the whole dir, if you want to block any GH action), `.husky/_/`, `.vscode/extensions/`, `.git/hooks.sample` (if you have one). Paths must be workspace-relative (no leading `/`, no `..`); `ocs rebuild` rejects anything else. Test case **24** asserts each existing protected path is a separate ro mount and that a write attempt fails.
- Test cases **24** (auto-exec paths ro-pinned) and **25** (in-commit git hooks neutralized) are the H1 (auto-exec file planting) defence-in-depth.
- The `core.hooksPath` neutralization (case **25**) is baked into the *base* image (`base.Dockerfile` does `RUN git config --system core.hooksPath /dev/null`) so every profile gets it; it only affects the in-container git, never the host's. `OCS_BASE_API` is bumped when this layer is added (a stale cached base is re-baked).

### Custom agents & skills (OpenCode 2)

OpenCode 2's custom agents and skills are **project-scoped files** — in the sandbox they live in the workspace (`/workspace` in the container), so they persist per project without any image change:

- **Agents**: `<workspace>/.opencode/agents/<name>.md` (frontmatter: `description`, `mode: subagent|primary`, optional `permissions:`, body = system prompt). `primary` agents are picked in the TUI (Shift+Tab-cycle) and via `ocs run … --agent <id>`; `subagent` agents are delegated to via the `subagent` tool. Built-ins: `build` (default), `plan` (read-only), plus the `general` / `explore` subagents.
- **Skills**: `<workspace>/.opencode/skills/<id>.md` (flat, ID = filename) or `<id>/SKILL.md` (directory form). The frontmatter's `description` is what the model sees. Load with the `skill` tool (`{"id": "…"}`) or `@id` in a prompt.
- **Defaults (first-run seed).** The first door run of any project seeds a small default set from the repo templates (`config/default-agents/`, `config/default-skills/` — the single source) into `<workspace>/.opencode/`: a read-only **`reviewer`** subagent (`edit` + `shell` denied) and a **`todo-workflow`** skill (multi-step discipline via the `todowrite` tool). Host-side, idempotent, once — after that the dir is yours: edit or delete freely, or delete the dir to get the defaults back on next run.
- **Config knobs.** `default_agent` in `opencode.jsonc` (which `primary` agent starts a run); `permissions:` actions include `skill` (lock a skill to an agent) and `external_directory` (stop reads outside the workspace).

No rebuild is needed to add agents/skills — they are live workspace files. Details: HOWTO §8.

---

## Agent engines (OpenCode + pi + Codex + Claude Code)

The sandbox runs **four co-equal agent engines** — OpenCode, pi, Codex, and Claude Code — each with their own precompiled base images, own doors, and their own persistent state. A project picks its engine via the `dockerfile:` key (OpenCode: `opencode-minimal`/`opencode-full` (legacy `minimal`/`full` accepted as aliases); pi: `pi-mini`/`pi-full`; Codex: `codex-mini`/`codex-full`; Claude Code: `claude-mini`/`claude-full`). They share the same config (`opencode.jsonc` model catalog) and the same isolation/hardening, but each is a first-class environment:

| | opencode (`opencode-minimal` / `opencode-full`) | pi (`pi-mini` / `pi-full`) | codex (`codex-mini` / `codex-full`) | claude (`claude-mini` / `claude-full`) |
|---|---|---|---|---|
| Precompiled base | `ocs-opencode-minimal` / `ocs-opencode-full` (FROM `ocs-base` / `ocs-full`) | `ocs-pi-minimal` / `ocs-pi-full` (FROM `ocs-base` / `ocs-full`) | `ocs-codex-minimal` / `ocs-codex-full` (FROM `ocs-base` / `ocs-full`) | `ocs-claude-minimal` / `ocs-claude-full` (FROM `ocs-base` / `ocs-full`) |
| One-shot door (`ocs run`) | `opencode run --standalone -m ollama/<pin>` (provider-qualified — bare ids fail with "Model unavailable") | `pi --provider ollama --model <pin> --print --no-approve --offline` | `codex exec --model <pin> -c 'web_search="disabled"' --dangerously-bypass-approvals-and-sandbox --skip-git-repo-check` | `claude -p --model <pin> --dangerously-skip-permissions` |
| Interactive door (`ocs tui`) | opencode fullscreen TUI | pi interactive session (no `-c`/`-s` resume) | codex TUI (`codex --no-daemon --dangerously-bypass-approvals-and-sandbox`; no resume) | claude TUI (`claude --dangerously-skip-permissions`; no resume) |
| Model pin source | `config/opencode.jsonc` (`model` + `enabled_providers` + the `providers.ollama.models` catalog) | derived `models.json` (`/opt/ocs/pi-agent/models.json`, **derived from the same catalog at door time** — `derive_door_config` re-commits it and binds it read-only over the image bake; the entrypoint refreshes it into the workspace's persistent `pi-agent/` dir on every door run; `PI_CODING_AGENT_DIR` is exported) | derived `config.toml` + model catalog (the derived `config.toml` with `model_catalog_json` + the sibling `codex-models.json` — **both derived from the same catalog at door time**: first model + `model_context_window` + the `ollama-local` provider block + one catalog entry per jsonc model, so the `/model` picker lists exactly the jsonc models; baked at `/opt/ocs/codex/config.toml` + `/opt/ocs/codex/models.json`, re-bound read-only at door time; the entrypoint seeds both into the writable `$CODEX_HOME` — keeping codex's memory/trust write-back working) | the `claude-model` artifact (`/etc/claude-model`, ro-bound at door time; derived at door time — the `model:` policy key normalized to a bare ollama id, else the FIRST catalog id via `build_claude_model_id()`); the entrypoint exports it as `ANTHROPIC_DEFAULT_OPUS/SONNET/HAIKU_MODEL`; the jsonc `model` pin is the `ocs run` fallback — claude itself consults the catalog |
| Network | webfetch/websearch denied; firewall-gated | **local ollama only** — `--offline`, no auth/login | **local ollama only** — provider `ollama-local` (the jsonc ollama endpoint, `wire_api = "responses"`); no login/auth | **local ollama only** — `ANTHROPIC_BASE_URL` points at the ollama endpoint (`/v1/messages`); no auth/login |
| Model base URL | — | the jsonc `providers.ollama.settings.baseURL` — the ollama `baseUrl` injected into the derived `models.json`; its host:port is **auto-allowed** through the firewall | the jsonc `providers.ollama.settings.baseURL` — the ollama `base_url` in the derived `config.toml` (**with** `/v1`); its host:port is **auto-allowed** through the firewall | the jsonc `providers.ollama.settings.baseURL` — the ollama origin exported as `ANTHROPIC_BASE_URL` (**without** the `/v1` suffix — claude appends `/v1/messages` itself); its host:port is **auto-allowed** through the firewall |

- **Model catalog + endpoint (one config file for all engines):** the model list **and** the ollama endpoint live in **one** place — the project's `config/opencode.jsonc` (copied from the repo's `config/opencode.jsonc` template by `ocs init` — the per-sandbox copy is the single source for that project): the `providers.ollama.models` map (the catalog) and `providers.ollama.settings.baseURL` (the endpoint, v0.27 — the per-engine `pi-base-url:`/`codex-base-url:`/`claude-base-url:` yaml keys are gone). Each catalog entry carries `name`, `modelID` (the real ollama tag — e.g. `hf.co/bartowski/Qwen4-35B-A3B-GGUF:Qwen4-35B-A3B-IQ3_XXS.gguf` for the default Qwen4 entry; only a leading `ollama/` prefix is stripped, so ids with slashes survive), and `limit.{context,output}`. **opencode** reads both directly from the mounted config (the catalog is declarative; runtime selection via `-m provider/model#variant` or the TUI's model picker). **pi** can't read the ro config at runtime (no internet, `models.json` is offline-only) — so pi's `models.json` is **derived at door time**: `derive_door_config` (called by every door before the container starts) converts the *same* catalog (map → array, `limit.context` → `contextWindow`, `limit.output` → `maxTokens`, the jsonc `baseURL` injected as `baseUrl`) into `pi-models.json` in the build dir and binds it read-only over the image bake (`/opt/ocs/pi-agent/models.json`), so a catalog or endpoint edit reaches pi on the **next door run without `ocs rebuild`**. The entrypoint refreshes the workspace's `pi-agent/models.json` from that (live-derived) file on **every** door run (derived, not user-owned — the rest of that tree stays user-owned). **codex** reads its model + provider from the derived `config.toml` + model catalog (the derived `config.toml` — the first catalog model, `model_context_window` from `limit.context`, the `ollama-local` provider block built from the jsonc `baseURL` **with** `/v1`, and `model_catalog_json` pointing at the sibling `codex-models.json`: one catalog entry per jsonc model, so the `/model` picker lists **exactly** the jsonc models and no OpenAI built-ins; door-time re-derivation binds BOTH read-only over the image bakes `/opt/ocs/codex/config.toml` + `/opt/ocs/codex/models.json`, and the entrypoint seeds them into the writable `$CODEX_HOME` — which also keeps codex's memory/trust settings write-back working, the old ro-bind at `$CODEX_HOME/config.toml` broke it with "failed to store memory settings"). **claude** reads the catalog ONLY for its default model pin — the `model:` policy key normalized to a bare ollama id when set, else the FIRST catalog id via `build_claude_model_id()` (the `claude-model` artifact; the jsonc `model` pin is the `ocs run` fallback, never part of the claude pin chain) — and the endpoint from `ANTHROPIC_BASE_URL` (the `claude-base-url:` artifact, bare origin, no `/v1`). Because the Claude Code CLI requests Anthropic model names ollama does not serve, the rebuild also derives a **`claude-model`** artifact (the resolved catalog model id) that is ro-bound at `/etc/claude-model` and read by the entrypoint, which exports the `ANTHROPIC_DEFAULT_OPUS/SONNET/HAIKU_MODEL` aliases plus `CLAUDE_CODE_MAX_CONTEXT_TOKENS=64000` — this is what makes claude actually talk ollama (verified: `claude -p` → PONG against Qwen4). Case 30 re-proves it inside the test container (`pi --list-models` → every catalog model with numeric context/maxTokens; codex branch: the config.toml pins/provider/wire_api/context-window + the catalog cross-check; claude branch: the base-url artifact; opencode branch: the catalog entries + the top-level `model` pin + a numeric context limit).
- **`pi-agent/` (the persistent single rw-dir).** Pi projects have **no** opencode CLI and no `.opencode/` scope; the persistent rw data instead lives in the workspace's **`pi-agent/`** dir — pi's counterpart to opencode's `<workspace>/.opencode/`. It is the single user rw dir for pi projects (the rest of the rootfs is read-only, and `/tmp`/`$HOME` are bounded tmpfs). The entrypoint seeds it from the baked image tree at `/opt/ocs/pi-agent` (pi CLI + baked plugins: pi-subagents, pi-lens, context-mode, pi-better-edit, ponytail, rpiv-todo, rpiv-ask-user-question, pi-goal-x) on the **first** door run, then skips it afterwards — the files are dev-owned after that first run (so you can edit e.g. `pi-agent/lsp.json` to add LSP servers, or delete the dir to re-seed). The one exception is **`models.json`**, which is **derived** from the model catalog (see **Model catalog** above) and is **refreshed on every** door run (not user-owned), so a catalog change always propagates. Because `pi-agent/` is **not** gitignored (unlike `.sandbox/` and `.opencode/`), it persists across runs and is committed to the project — delete it manually (or run `ocs kill --purge <name>` for the other `.sandbox/` trees) to reset it. The entrypoint exports `PI_CODING_AGENT_DIR` (the pi CLI resolves settings/node_modules from it), `PI_AGENT_DIR` (legacy back-compat — pi-lens does not read it), and prepends `pi-agent/bin` to `PATH` for the pi door.
- **Offline:** pi runs with `--offline` (no startup network operations). The `models.json` pi reads (the full catalog, derived at **door time** and bound read-only over the image bake — see **Model catalog** above) is what makes `pi --print --offline` resolve any catalog model without a network fetch — the container has no runtime internet.
- **No opencode:** pi projects have **no** opencode CLI — the pi bases are built on the neutral `ocs-base` / `ocs-full` (which carry none) and never install the opencode CLI. Web and plan doors are not available for pi — the one-shot door is `ocs run` (engine auto-selected), and `ocs tui` drops into the pi interactive session.
- **Built-in LSP (pi-lens):** the pi engine bakes in the **`pi-lens`** npm extension (github.com/Conte777/pi-lens — the successor to `pi-lsp`, the "Declarative Pi extension for LSP diagnostics and language-server navigation tools", pinned at 4.5.3) . pi-lens auto-detects the reference language server (**pyright-langserver --stdio**, pyright 1.1.414) with zero configuration — it keeps its own global config in `$PI_CODING_AGENT_DIR` (default `~/.pi/agent` — the entrypoint exports it as the workspace's persistent `pi-agent/`), so no `lsp.json` is required. (The legacy `PI_AGENT_DIR` export is harmless — pi-lens does not read it.) It registers LLM tools (`lsp_diagnostics`, `lsp_hover`, `lsp_definition`, `lsp_references`, `lsp_symbols`) and appends diagnostics to write/edit results. Extra servers can be added by editing `pi-agent/lsp.json` in the workspace; extra extensions via the project's `pi-plugins:` key (below) or `pi install npm:<pkg>` at runtime.
- **Plugins:** `pi-subagents@0.90.0` is baked into **both** pi bases (requires pi ≥ 1.2.0). The project-level `pi-plugins:` list (format: `npm:<name>@<version>`, one per `-` item) is validated at `ocs rebuild` (shape `npm:[A-Za-z0-9@/._~+-]+`) into `pi-plugins.txt` and installed into the image **at build time** by the per-project tails (`Dockerfile.pi-mini`/`Dockerfile.pi-full` run `pi install` — the container has no runtime internet).
- **Context window saver (context-mode):** both pi bases bake in **`context-mode`** 2.2.7 (`github.com/.../context-mode` — the `pi` entry point). It is the context-window saver: FTS5 full-text search over recent files + the working tree, sandboxed code execution, and session continuity (it remembers where you were so a long context survives across a session). It lists `pi` as a first-class target and has **no external runtime deps**, so it works fully offline — a good complement to pi-lens's LSP surface.
- **Hash-anchored read/edit (pi-better-edit):** both pi bases bake in **`pi-better-edit`** 2.22.0 (`github.com/.../pi-better-edit` — the `pi` entry point). It is the hash-anchored read/edit/undo extension: every line gets a stable 4-char hash that survives edits, stale anchors are rejected instead of fuzzy-matched, and undo persists across restarts. It is a pi extension with **no external runtime deps**, so it works fully offline.
- **Code reviewer (ponytail):** both pi bases bake in **`@dietrichgebert/ponytail`** 5.3.3 (`github.com/DietrichGebert/ponytail` — the `pi` entry point). It is the "lazy senior dev" review mode: it reviews the current edit in a new branch with conversation context and writes the code the laziest senior dev would — the best code is the code you never wrote. It is a pi extension with **no external runtime deps**, so it works fully offline.
- **Live todo overlay (rpiv-todo):** both pi bases bake in **`@juicesharp/rpiv-todo`** 2.16.0 (`github.com/juicesharp/rpiv-mono` — the `pi` entry point). It is the live todo overlay the model renders and tracks; it survives `/reload` and conversation compaction. It is a pi extension with **no external runtime deps**, so it works fully offline.
- **Structured ask-user prompt (rpiv-ask-user-question):** both pi bases bake in **`@juicesharp/rpiv-ask-user-question`** 2.16.0 (`github.com/juicesharp/rpiv-mono` — the `pi` entry point). When the model would otherwise guess, it puts a typed questionnaire to you with fixed options instead of free-form prompting. It is a pi extension with **no external runtime deps**, so it works fully offline.
- **Goal planner (pi-goal-x):** both pi bases bake in **`pi-goal-x`** 0.35.6 (`github.com/tmonk/pi-goal-x` — the `pi` entry point). It is the goal planner: it turns an edit into conversational goals with an independent completion auditor and persistent progress. It is a pi extension with **no external runtime deps**, so it works fully offline.
- **Engine detection** is single-sourced as `project_engine()` in `bin/shared` (the `dockerfile:` key → `pi` for `pi-mini`/`pi-full`, `codex` for `codex-mini`/`codex-full`, `claude` for `claude-mini`/`claude-full`, else `opencode`): the doors (`bin/ocs-run`, `bin/ocs-interactive`), `bin/ocs-test` (the test image's `ARG BASE_IMAGE`), and the rebuild dispatch (`bin/ocs-rebuild-container`) all read it.
- **`ocs test` on pi projects:** the test image is `FROM ocs-pi-minimal`, so the suite detects the baked `pi` binary (the cases detect the engine by absolute binary path — `/opt/ocs/pi-agent/bin/pi`, `/opt/ocs/codex/bin/codex`, `/opt/ocs/claude/bin/claude` — `docker exec` sessions don't inherit the entrypoint's PATH). Test image reuse is keyed by the stamped `ocs-base-image` label plus the usual `ocs-harness-ep`/`ocs-test-api` (`TEST_API` 19).
- **Version markers:** pi CLI 1.8.0, pi-subagents 0.90.0, prebuilt Node 24.22.3, pi-lens 4.5.3, `context-mode` 2.2.7, `pi-better-edit` 2.22.0, `@dietrichgebert/ponytail` 5.3.3, `@juicesharp/rpiv-todo` 2.16.0, `@juicesharp/rpiv-ask-user-question` 2.16.0, `pi-goal-x` 0.35.6, plus `ripgrep` + `fd-find` (versionless apt-set tokens — the `ocs-pi-minimal` apt set has no pinned versions). `fd-find` (binary `fd`, symlinked as `fd`→`fdfind` like `ocs-full`) is baked so pi's built-in tool manager finds it on PATH at startup instead of printing `Warning: fd not found. Offline mode enabled, skipping download.` on every door run (the container is offline, so pi can never download it). `OCS_PI_BASE_DEPS` in `bin/ocs-rebuild-container` is the single source of the pi-bake version string (stamped as the `ocs-pi-deps` label, checked by the pi-base reuse keys); `ocs-pi-full` also stamps `ocs-pi-upstream-api == OCS_BASE_API` so a neutral-chain bump re-bakes it. The trailing `pi-subagents-run-split` token is a versionless label marker, not a package — it invalidates warm-host pi caches after the v0.16 split of the chained pi-subagents `RUN` (it names the change, nothing is installed).
- **Door details:** the pi one-shot door form is `pi --provider ollama --model '<pin>' --print --no-approve --offline "$(cat <path>)" < /dev/null` (`< /dev/null` required — `pi -p` hangs in non-TTY otherwise; `--no-approve` = headless). `ocs tui` on pi: bare `pi --provider ollama --model <pin> --offline` in a TTY/tmux pane; `-c`/`-s` are rejected ("pi has no session resume").

---

## Hooks

### `opencode-sandbox-pre-start-container.sh`

If a file named `opencode-sandbox-pre-start-container.sh` exists in the project root, `ocs start` will **source** it before starting the container. Because it is sourced (not executed as a subprocess), any `export` statements take effect in the calling shell and are picked up by `env-passthrough`.

Typical uses:
- Refresh short-lived credentials (AWS SSO, GCP, Azure, Vault, …)
- Derive env vars from the host at start time

`ocs init` creates this file for you (empty, executable). If it contains secrets, add it to `.gitignore`:
```
opencode-sandbox-pre-start-container.sh
```

**Example — refresh AWS SSO credentials and forward them into the container:**

`opencode-sandbox-pre-start-container.sh`:
```bash
#!/usr/bin/env bash
aws sso login --profile my-profile
eval "$(aws configure export-credentials --profile my-profile --format env)"
```

`config/opencode-sandbox-config.yaml`:
```yaml
env-passthrough:
  AWS_ACCESS_KEY_ID: AWS_ACCESS_KEY_ID
  AWS_SECRET_ACCESS_KEY: AWS_SECRET_ACCESS_KEY
  AWS_SESSION_TOKEN: AWS_SESSION_TOKEN
```

---

## Project layout

```
opencode-sandbox/
├── ocs                         # Single entry point for all commands (init/rebuild/start/tui/run/plan/test/clean/kill/list)
├── bin/
│   ├── ocs-init                # Initialize a project under ./sandboxes/ (repo-local)
│   ├── ocs-rebuild-container   # Build the Docker image
│   ├── ocs-start-container     # Start the web container (opencode serve)
│   ├── ocs-interactive         # One-shot container with the opencode TUI (no web server; -c/--continue, -s/--session resume an aborted session)
│   ├── ocs-run                 # One-shot `opencode run` from a markdown prompt file
│   ├── ocs-test                # Run the security test suite (starts its own container)
│   ├── ocs-clean               # Nuclear per-project cleanup (containers + images + network + state)
│   ├── ocs-kill                # Remove sandbox containers, images, and networks
│   └── shared                  # Shared configuration, utilities, and guards (sourced by the ocs-* scripts)
├── config/                     # Project config — the single source; copied into target projects by ocs init (except the Dockerfiles)
 │   ├── base.Dockerfile         #   Neutral shared base (common packages + dev user + locales + git hooks; NO engine CLI); built once per host as `ocs-base`
 │   ├── opencode-base.Dockerfile #   Shared full-toolchain base (`ocs-base` + dev toolchain apt/pip + pyright; NO engine CLI); built once per host as `ocs-full`
 │   ├── opencode-minimal.Dockerfile # `ocs-base` + opencode CLI; built once per host as `ocs-opencode-minimal`
 │   ├── opencode-full.Dockerfile #   `ocs-full` + opencode CLI + community LSP plugin; built once per host as `ocs-opencode-full`
 │   ├── pi-minimal.Dockerfile   #   `ocs-base` + Node + pi bake; built once per host as `ocs-pi-minimal`
 │   ├── pi.Dockerfile           #   `ocs-full` + Node + pi bake; built once per host as `ocs-pi-full`
 │   ├── codex-minimal.Dockerfile #  `ocs-base` + Node + Codex CLI; built once per host as `ocs-codex-minimal`
 │   ├── codex.Dockerfile        #   `ocs-full` + Node + Codex CLI; built once per host as `ocs-codex-full`
 │   ├── claude-minimal.Dockerfile # `ocs-base` + Node + Claude Code CLI; built once per host as `ocs-claude-minimal`
 │   ├── claude.Dockerfile       #   `ocs-full` + Node + Claude Code CLI; built once per host as `ocs-claude-full`
 │   ├── Dockerfile.opencode-minimal # image profile (FROM ocs-opencode-minimal): harness only (default; legacy `minimal` accepted)
 │   ├── Dockerfile.opencode-full #   image profile (FROM ocs-opencode-full): full dev toolchain (legacy `full` accepted)
 │   ├── Dockerfile.pi-mini      #   image profile (FROM ocs-pi-minimal): pi engine
 │   ├── Dockerfile.pi-full      #   image profile (FROM ocs-pi-full): pi engine + full toolchain
 │   ├── Dockerfile.codex-mini   #   image profile (FROM ocs-codex-minimal): codex engine
 │   ├── Dockerfile.codex-full   #   image profile (FROM ocs-codex-full): codex engine + full toolchain
 │   ├── Dockerfile.claude-mini  #   image profile (FROM ocs-claude-minimal): claude engine
 │   ├── Dockerfile.claude-full  #   image profile (FROM ocs-claude-full): claude engine + full toolchain
 │   ├── Dockerfile.test         #   image profile (FROM ${BASE_IMAGE} — engine base): reserved for `ocs test` (network-analysis suite)
│   ├── opencode-sandbox-config.yaml
│   └── opencode.jsonc
├── docker/                     # Container runtime files (copied into the build context by ocs-rebuild-container)
│   ├── entrypoint.sh           #   squid + firewall + opencode start
│   └── squid.conf              #   proxy whitelist config
├── sandboxes/                  # New sandbox projects (created by ocs init) — gitignored by default
├── test/
│   ├── common.sh               # Helpers shared by test cases (pass/fail, tcp_connect)
│   ├── listener.py             # Positive-egress listener for cases 15/16 (baked into the test image)
│   └── cases/                  # Individual security test cases (01-32)
├── README.md                   # This file — reference & design rationale
├── HOWTO.md                    # Step-by-step setup and run guide
├── AGENTS.md                   # Conventions for contributors working on the sandbox itself
├── AUTHORS.md                  # Upstream (comsysto) + fork (kidelo) attribution
└── LICENSE                     # Apache-2.0
```

## Per-project state

Each project gets its own isolated container named `ocs-<SANDBOX_ID>`. The `SANDBOX_ID` is derived at runtime from the `sandbox-name` in the config file and a short hash of the project root path, so multiple checkouts of the same repo get distinct IDs (used only for the container/image/network names). The on-disk state and build context live **inside the project**, under `.sandbox/`, split into two trees by nature — `.sandbox/build/` (disposable build context + log, regenerated by every `ocs rebuild`) and `.sandbox/state/` (persistent session + subnet binding, survived across rebuilds):

```
<project>/.sandbox/
├── build/                       # Disposable build context (regenerated on rebuild)
│   ├── opencode-password        # Generated server password (owner-only, root:root)
│   ├── opencode-port            # Validated OpenCode HTTP port
│   ├── sandbox-network-cidr.txt # Configured network range (e.g. 10.77.0.0/16)
│   ├── agent-dns                # DNS-tunnel gate value: deny (default) | allow
│   ├── dockerfile-name          # Selected image profile (e.g. minimal, full)
│   ├── squid.conf               # Copied from the sandbox repo (docker/squid.conf)
│   ├── squid-whitelist.txt      # Extracted from http-domain-whitelist
│   ├── host-ports.txt           # Extracted from host-ports
│   ├── intranet-endpoints.txt   # Extracted from intranet-endpoints (resolved ipv4:port)
│   ├── endpoint-pins.txt        # Hostname endpoint pins (hostname=ipv4; intranet hostnames + model endpoint → per-start --add-host, NEVER baked into the image)
│   ├── ocs-env.txt              # Config knobs as OCS_* env vars (exported by the entrypoint)
│   ├── env-passthrough.txt      # Extracted from env-passthrough
│   ├── env-passthrough.runtime  # Per-run 0600 env file for env-passthrough (removed if empty)
│   ├── env.txt                  # Extracted from env
│   ├── volume-mounts.txt        # Extracted from volume-mounts
│   ├── read-only-mounts.txt     # Extracted from read-only-mounts
│   ├── entrypoint.sh            # Copied from the sandbox repo (docker/entrypoint.sh)
│   └── docker-build.log         # Docker build output (created during build)
└── state/                       # Persistent (survives a rebuild)
    ├── opencode/                # OpenCode session/history (mounted into the container)
    └── sandbox-network-map      # Sandbox → /24 subnet binding (deterministic, written on demand)
```

OpenCode state (including session history, configuration, and cache) is persisted across container restarts by mounting `<project>/.sandbox/state/opencode/` as `/home/dev/.local/share/opencode` inside the container.

`.sandbox/` is gitignored as a whole (see `.gitignore`) — neither the disposable build context (which holds the random `opencode-password`) nor the session history is ever committed. `ocs rebuild` overwrites the `build/` tree in place; `ocs kill --purge <name>` removes `build/`, and `ocs kill --state <name>` also removes `state/`.

---

## What changed in this release (vs the pre-redesign repo state)

The container now exposes exactly three mounts to the agent. Only the first is a user rw dir; the others are neutral (state, read-only config). `.sandbox` was previously visible in the mounted 1:1 host view and could be rewritten; it is now hidden.

| Area | Before | Now |
|---|---|---|
| **Workspace** | The whole project root mounted 1:1, read-write, at its real host path (e.g. `/home/you/proj -> /home/you/proj`) | **A single rw dir, always `/workspace`** (`workspace:` key, default `workspace/` — see "Configuration" above). Source code **and** data live in the same place (no separate "input" dir) |
| **`opencode.jsonc` (model/provider/permissions)** | Mounted read-write via `OPENCODE_CONFIG -> <project>/config/opencode.jsonc` — the agent could rewrite it (weaken its own deny list / swap the model endpoint) | Mounted **read-only** at `/etc/opencode/opencode.jsonc`; `OPENCODE_CONFIG` points at that path — the agent **reads it but cannot rewrite it**; a change still takes effect without a rebuild (it is the live file) |
| **`.sandbox/` visibility** | Visible and writable inside the container (part of the 1:1 mount) | **Never visible.** For a normal project it is outside the mounted `/workspace/` subdirectory to begin with. For the self-hosted case (`workspace: .`) `build_run_flags` masks `.sandbox` with an empty read-only dir at `/workspace/.sandbox` |
| **Squid** | Started unconditionally on every door, even when `http-domain-whitelist` was empty | **Started only when `http-domain-whitelist` is non-empty**. When empty, no squid process, no proxy env, and egress is firewall-only (still default-deny). Saves one root process and the proxy env in the "no external server needed" case |
| **Capabilities** | `--cap-drop=ALL --cap-add NET_ADMIN --cap-add SETUID --cap-add SETGID` | Assembled by `compute_cap_flags()` in `bin/shared` (the single source) instead of duplicated in every door. `SETUID`/`SETGID` are required by `gosu dev` (the root→dev user drop every door performs), not only by squid — they stay unconditional. The set is now `{NET_ADMIN, SETUID, SETGID, DAC_OVERRIDE}` — `DAC_OVERRIDE` was added with v0.7.2 because squid's daemon-mode startup fails (worker exits, parent gives up) without it under `no-new-privileges`; it is only usable pre-setuid by root and drops with the worker's uid transition |
| **In-container path** | Same path as on the host (1:1) | Fixed `/workspace` for user files; fixed `/etc/opencode/opencode.jsonc` for config; fixed `/home/dev/.local/share/opencode` for the persistent opencode state |
| **`ocs test` visibility** | Mounted the whole repo root read-only (so test cases under `SANDBOX_HOME/test/cases` could be found) — this leaked `.sandbox` and the rest of the host project into the test container | Mounts **only** `<repo>/test/` read-only. Cases still run because they are addressed at the `SANDBOX_HOME`-relative path they were invoked at |
| **`bin/shared` new API** | `build_run_flags` assembled `--cap-*` inline per door | New `proxy_enabled()`, `compute_cap_flags()`, `SANDBOX_WORKSPACE_DIR`, `SANDBOX_RUNTIME_BASE`; `build_run_flags` populates `CAP_FLAGS` alongside `RUN_FLAGS`/`RUN_LOG` so every door reuses one place |
| **Self-hosted repo (this one)** | Mounted the repo 1:1 — agent could edit `bin/`, `config/`, `.sandbox/` | `workspace: .` (the whole repo **is** the workspace) — expected and intended for a self-host; `.sandbox/` is masked in-container (above). Runtime tree remains *inside* the project (gitignored via the `.sandbox` entry) — it is *never* visible to the agent but lives in a stable, `ocs clean`-able location |

Items **unchanged** from the pre-redesign state: the `ocs` dispatcher surface, the container image **profiles** (`opencode-minimal` / `opencode-full` / `test`), the `sandbox-network-cidr` per-sandbox `/24`, `intranet-endpoints`, `env-passthrough` / `env`, the build-once one-shot container lifecycle, and `ocs kill` / `ocs clean`.

| Area | Before | Now |
|---|---|---|
| **Image build speed** | Every `ocs init`/`ocs rebuild` re-ran the full apt install, the dev-user setup, and the OpenCode download for that project | The shared, project-independent work lives in **precompiled base images** — the engine-neutral `config/base.Dockerfile` → `ocs-base` (common packages + `dev` user) and `config/opencode-base.Dockerfile` → `ocs-full` (adds the dev toolchain apt/pip), plus the engine layers `ocs-opencode-minimal`/`ocs-opencode-full`, `ocs-pi-minimal`/`ocs-pi-full`, `ocs-codex-minimal`/`ocs-codex-full` and `ocs-claude-minimal`/`ocs-claude-full` riding on them — all built once per host and reused while their labels match (all four engines share the neutral layers). Each profile is just a thin `FROM` tail on the right base, so a profile build pays only for its per-project config — `ocs init` is seconds, not minutes, for **any** profile |

---

## Changes versus upstream

This repository is a **fork** of [comsysto/opencode-sandbox](https://github.com/comsysto/opencode-sandbox). The fork diverges from upstream in the following areas (all are additive to, or harden, the upstream model):

| Area | Upstream | This fork |
|---|---|---|
| **CLI entry point** | One `ocs-*` command per action, all added to `PATH` | **Single `ocs` dispatcher** (`ocs init / rebuild / start / tui / run / test / clean (clear alias) / kill`) at the repository root — one command to learn, the `bin/ocs-*` files become internal implementations |
| **Project location** | `ocs-init` runs in place (project lives where `pwd` points) | **New projects always land under `./sandboxes/<name>/`** (repo-local; override via `$OPENCODE_SANDBOX_BASE`) so all sandboxes sit in one directory |
| **Container runtime in image** | (not documented upstream) | **No `docker`/`podman` CLI, no host-socket mount** in any profile — a defense-in-depth removal of the strongest escape vector; security test **06 hard-fails** if any runtime ever re-appears in the image |
| **Network model** | Containers on the shared default Docker bridge | **Per-sandbox dedicated Docker network** `ocs-net-<SANDBOX_ID>`, isolated in both directions, L2-separated from other host containers **and** from each other |
| **Network IP range** | (n/a) | **Configurable range** `sandbox-network-cidr` (default `10.77.0.0/16`); each sandbox gets a stable, deterministic `/24` inside it |
| **Image & toolchain** | `mise`-based image (a `mise.toml` + single `Dockerfile`) | **`apt`/`pip`-based image, no `mise`** — nothing but the container runtime is needed on the host; selectable profiles `Dockerfile.opencode-minimal` (default), `Dockerfile.opencode-full` (dev/data toolchain), the pi/codex/claude profiles `Dockerfile.pi-mini`/`Dockerfile.pi-full`/`Dockerfile.codex-mini`/`Dockerfile.codex-full`/`Dockerfile.claude-mini`/`Dockerfile.claude-full`, reserved `Dockerfile.test` (used only by `ocs test`) |
| **Workspace & config mounts** | Project mounted at its **same absolute host path** inside the container | **Fixed `/workspace` (rw)** — the single user rw dir — plus `opencode.jsonc` at **`/etc/opencode/opencode.jsonc` (read-only)**, so the agent can read its own config but never rewrite it; the sandbox's `.sandbox` runtime tree is **masked** out of the workspace |
| **State location** | Global host dir `~/.opencode-sandbox/<SANDBOX_ID>/` | **In-project** `.sandbox/{build,state}/` (opencode state tree persistent across runs; gitignored; removed by `ocs clean`/`ocs kill`) |
| **Container lifecycle** | Long-running web container as the norm | **Build-once, one-shot runs** — the image is the only persistent artifact; web / TUI / one-shot / test are all fresh `docker run`s that clean themselves up |
| **Run modes** | Web UI (`ocs start`) | Added **`ocs tui`** (TUI — with `-c`/`--continue`, `-s`/`--session` to resume an aborted session) and **`ocs run`** (markdown prompt file **or inline prompt string**) one-shot modes |
| **Observability** | Manual `docker ps`/`docker logs` | **`ocs status [name]`** — one-line view of sandbox containers on the host (subset of `docker ps`); **`ocs logs [name] [flags]`** — project-scoped log access, flags pass through to `docker logs` (-f, -n, --since, --tail all, -t) |
| **CLI reproducibility** | OpenCode CLI installed as newest available (varies by host and by time) | **Pinned to a specific version** (`config/opencode-minimal.Dockerfile` / `config/opencode-full.Dockerfile` — `ARG OPENCODE_BUILD_VERSION`, single source the `opencode` constant in `bin/ocs-rebuild-container`) so every container runs the same CLI regardless of when / where the image is built |
| **Build safety** | Concurrent rebuilds race on shared build dir | **`flock` guard** — second concurrent `ocs rebuild` exits 75 (lock released on process exit; no stale lock risk) |
| **Security** | Manual | **`ocs test`** automated suite (deterministic assertions + an AI-agent red-team) that runs its own one-shot container from the reserved `Dockerfile.test` profile (image `ocs-<ID>-test`) and **removes only the test image on FAIL** — the working image is never clobbered |
| **Cleanup** | Manual `docker rm` | **`ocs kill`** — idempotent removal of all sandbox containers, images, and networks without touching anything else |
| **Config layout** | Config at project root; templates in `init-templates/` | **`config/` single source of truth**, plus `docker/` for runtime files and `bin/shared` for the shared library — no duplicated templates |
| **OpenCode config resolution** | Relies on `opencode.jsonc` in the workspace cwd | Sets **`OPENCODE_CONFIG`** to the read-only-mounted single-source file — so opencode always uses `config/opencode.jsonc`, and the agent **cannot swap in its own** by dropping a file in the workspace |
| **Report location** | `security-report.json` in the workspace | Agent report written to **`/tmp`** inside the container — no workspace clutter |
| **Compatibility claim** | macOS/Colima + Podman + Linux/Docker "tested" | **Linux (Ubuntu) + Docker tested**; other platforms unverified for this fork |

Items *inherited* unchanged from upstream include the Squid + `iptables` egress firewall (default-deny outbound, Squid started only when a domain whitelist is present), `host-ports` / `intranet-endpoints` direct-egress allowlists, `env-passthrough` / `env`, `volume-mounts`, the per-start `opencode-sandbox-pre-start-container.sh` hook, the OpenCode basic-auth web UI, and the `sandbox-name` / `SANDBOX_ID` naming scheme.

If you are forking **this** fork rather than upstream, use the URLs in this repo (`github.com/kidelo/opencode-sandbox`).

---

## License & attribution

opencode-sandbox is a **fork/derivative** of the [comsysto/opencode-sandbox](https://github.com/comsysto/opencode-sandbox) project, which is distributed under the **Apache License 2.0**.

- **Upstream origin:** `comsysto/opencode-sandbox` (Apache-2.0). Upstream copyright is preserved per the Apache-2.0 terms and in the `LICENSE` file.
- **This fork:** maintained by **kidelo** (`github.com/kidelo/opencode-sandbox`).
- **New/changed code:** developed with AI assistance (**Qwen 3.8**, OpenAI-compatible endpoint); contributions remain licensed under the same Apache-2.0 terms.

Full attribution of upstream authors and fork maintainers is in [AUTHORS.md](AUTHORS.md).

The Apache-2.0 `LICENSE` file is the governing license for this repository and applies to both the upstream-derived and fork-authored portions. See [HOWTO.md → License & attribution](HOWTO.md#license--attribution) for a short summary.

---

## Remarks

OpenCode Sandbox is not built by the OpenCode team and is not affiliated with OpenCode.

**Release history:** see [RELEASE_NOTES.md](RELEASE_NOTES.md) — the living release document (updated on every push; newest release on top).
