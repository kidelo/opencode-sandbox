# opencode-sandbox

[![license](https://img.shields.io/badge/license-Apache--2.0-blue.svg?logo=apache)](LICENSE)
[![stars](https://img.shields.io/github/stars/kidelo/opencode-sandbox?logo=github&label=stars)](https://github.com/kidelo/opencode-sandbox/stargazers)
[![forks](https://img.shields.io/github/forks/kidelo/opencode-sandbox?logo=github&label=forks)](https://github.com/kidelo/opencode-sandbox/network/members)
[![Ollama](https://img.shields.io/badge/Ollama-LLM--provider-6E5BEE?logo=ollama&logoColor=white)](https://ollama.com/)
[![AI-assisted](https://img.shields.io/badge/AI--assisted-development-90A4AE)](AUTHORS.md)

**opencode-sandbox** runs AI coding agents in a Docker container, one isolated sandbox per project — with **four co-equal engines**: **OpenCode** (the namesake), **pi**, **Codex**, and **Claude Code**.

- 🔒 **Scoped access** — the agent sees only one read-write dir (`/workspace`, your project's `workspace/`); its config is mounted read-only, extra input dirs can be mounted read-only, and the sandbox's own runtime tree is never visible to it
- 🧩 **Per-project configuration** — model endpoint, provider, and env vars are configured independently per project
- 💾 **Persistent session state** — each project keeps its own agent history between runs
- 🧹 **Clean environment** — no bleed-over between projects; rebuild any time for a fresh start
- 🛡️ **Network isolation** — dedicated Docker network per sandbox + an internal default-deny firewall (egress only via an explicit whitelist); the agent runs as a non-root user
- 🧱 **DoS-hardened** — memory/CPU/pid/file-size limits, read-only rootfs with sized tmpfs, `no-new-privileges`, IPv6 disabled
- 🧲 **DNS-tunnel blocked** — the agent cannot use the container resolver as an exfil channel (`agent-dns: deny` by default)
- 🧪 **Verified** — a built-in 32-case security suite (`ocs test`) proves the isolation
- 🧰 **git included** — `glab` (GitLab CLI) and `jq` ship in every base image; `glab` is reachable only when `gitlab.com` is in the whitelist

> **Named after OpenCode, not limited to it.** pi, Codex, and Claude Code are first-class engines with their own base images and doors; the engine is picked per project via the `dockerfile:` config key (see [Agent engines](#agent-engines-opencode--pi--codex--claude-code)).

**Quick start**

```bash
git clone https://github.com/kidelo/opencode-sandbox.git
export PATH="…/opencode-sandbox:$PATH"
ocs init my-sandbox && ocs start my-sandbox   # → http://127.0.0.1:4096
```

**Want to just start using it?** Read [HOWTO.md](HOWTO.md) — a step-by-step guide covering setup, every way to run the agent, the working directories, config, and troubleshooting. This README is the reference.

## Contents

- [Compatibility](#compatibility) · [Prerequisites](#prerequisites) · [Installation](#installation)
- [Project setup](#project-setup)
- [Commands](#commands) · [Agent engines](#agent-engines-opencode--pi--codex--claude-code)
- [Configuration](#configuration--configopencode-sandbox-configyaml) · [Per-project policy](#per-project-policy) · [Extra hardening](#extra-hardening)
- [Network isolation](#network-isolation) · [Project layout](#project-layout) · [Per-project state](#per-project-state)
- [Changes versus upstream](#changes-versus-upstream) · [License & attribution](#license--attribution) · [Remarks](#remarks)

---

## Compatibility

| Host OS        | Container Runtime | Status    |
|----------------|-------------------|-----------|
| Linux (Ubuntu) | Docker            | ✅ Tested |

Other combinations will most likely work too — if you try one, please [report your experience](https://github.com/kidelo/opencode-sandbox/issues).

## Prerequisites

- A Docker-compatible container runtime (e.g. [Docker](https://docs.docker.com/get-docker/), [Podman](https://podman.io/), [Colima](https://colima.run/))

No host-side agent install is needed — every door runs its agent inside the sandbox container. All tooling is installed via `apt`/`pip` during the image build; nothing extra is needed on the host.

## Installation

Clone this repository and add the **repository root** to your `PATH`:

```bash
git clone https://github.com/kidelo/opencode-sandbox.git
export PATH="/path/to/opencode-sandbox:$PATH"
```

Add the `export` line to your shell profile (`.zshrc`, `.bashrc`, etc.) to make it permanent. That's it — the single `ocs` command is now available globally.

## Project setup

Sandboxes are addressed **by name** — you never need to `cd` into a project. New sandboxes land under `./sandboxes/` (override with `$OPENCODE_SANDBOX_BASE`) and are gitignored by default:

```bash
ocs init my-sandbox                # create ./sandboxes/my-sandbox + build the image
ocs start my-sandbox               # one-shot web container, Ctrl-C to stop
ocs tui my-sandbox                 # interactive TUI, no web server
ocs run my-sandbox prompt.md       # one-shot prompt-file run
```

## Commands

All functionality is exposed through the single `ocs` command — `ocs <command> <project>` (see `ocs help`). The `bin/ocs-*` files under the hood are the internal implementations. Most commands take the project name as their first argument; `run`/`tui`/`logs` resolve the project from the current directory when no name is given (or when the first argument is a flag/prompt instead of a known project name).

### `ocs init <name>`

Creates a new sandbox project at `./sandboxes/<name>/`: interactive config file (`config/opencode-sandbox-config.yaml`), image-profile prompt, `config/opencode.jsonc` (model/provider/permissions — standard variant by default, the LiteLLM variant via `-c|--config litellm`), the pre-start hook script, then builds the image on top of the host's precompiled base images (fast — the shared bases are built once per host).

Scriptable, no prompts:

```sh
ocs init -y my-sandbox                               # accept every default
ocs init -y --dockerfile opencode-full my-sandbox   # pick the profile
ocs init -y --config litellm my-sandbox             # LiteLLM proxy variant (default provider)
ocs init -y --no-build my-sandbox                   # skip the build
```

### `ocs rebuild <name>`

Rebuilds the project image (after changing `config/opencode-sandbox-config.yaml`, the `dockerfile:` profile, or other build-relevant inputs). Reuses the host's precompiled base images when their labels still match. Concurrent rebuilds are serialised (a second one exits with a clear message).

### `ocs start <name>`

Starts the web container (fresh each time, removed on stop; session state persists via mounted volumes). Sources `opencode-sandbox-pre-start-container.sh` if present, forwards whitelisted host env vars, mounts the workspace + any extra mounts, and serves OpenCode on `http://127.0.0.1:<opencode-port>` (default `4096`). Press `Ctrl+C` to stop.

### `ocs tui [name] [flags]`

One-shot container with the project's **interactive terminal** (the opencode TUI, the pi session, the Codex TUI, or the Claude Code TUI — engine auto-selected, no web server). Leave with `Ctrl+D`.

- **Resume an aborted session:** `-c` / `--continue` (last session) or `-s` / `--session <id>` (one specific session). Not available on pi/codex/claude projects (those engines have no resume flag).
- **Detached mode:** `--detach` runs the TUI inside tmux in a long-lived container — leave with `Ctrl-B D` and the agent keeps working. Manage it with `--attach` / `--stop` / `--status`.
- **Model pinning:** the model comes from the read-only `config/opencode.jsonc` (OpenCode 2's full TUI has no `--model` flag).
- `tmux` ships in the base image, so every profile supports detached mode.

### `ocs run [name] <prompt>`

One-shot session with a prompt — a **markdown file** or an **inline string**. The engine's one-shot form is used (`opencode run`, the pi door, `codex exec`, or `claude -p`). The model is always pinned to the configured sandbox model. Prompt files outside the workspace are mounted read-only for the run; the session's exit code is propagated.

```sh
ocs run my-sandbox prompt.md            # name + prompt file
ocs run my-sandbox "summarise this repo"  # inline prompt
ocs run prompt.md                       # from inside a project
```

### `ocs plan [name] <prompt>`

Plan mode — the same mechanics as `ocs run`, pinned to OpenCode's built-in read-only **plan** agent (explores the codebase and discusses a plan without editing files). OpenCode projects only.

### `ocs test <name>`

Runs the security test suite in its own one-shot container (from the reserved `Dockerfile.test` profile — the working image is never touched). 32 cases: deterministic checks (non-root user, no docker escape, sensitive files unreadable, firewall drops, resource limits, ro rootfs, DNS-tunnel gate, model catalog pins, …) plus AI-model smoke cases that SKIP when the model endpoint is unreachable. On a pass the (cached) test image is kept for a fast re-run; on a fail it is removed.

### `ocs clean <name>`

Nuclear per-project cleanup — removes everything this project created on this host (containers, both images, network, `.sandbox/` trees) but never touches the project's source files. The shared base images are left in place. `ocs clear` is an alias.

### `ocs kill`

Host-wide cleanup — all sandbox containers, images (including the shared bases), and networks; idempotent. Optional name filter (`ocs kill my-project`); `--purge` / `--state` also delete the project's in-project trees. Nothing outside the `ocs-` / `ocs-net-` name families is ever touched.

### `ocs list` · `ocs status` · `ocs logs`

- `ocs list` — sandbox projects under `./sandboxes/` (no container needed)
- `ocs status [name]` — sandbox containers currently on this host (running and stopped)
- `ocs logs [name] [flags]` — the project's container log; all flags pass through to `docker logs` (`-f`, `-n`, `--since`, …). Name optional when run from inside a project.

## Agent engines (OpenCode + pi + Codex + Claude Code)

A project picks its engine via the `dockerfile:` config key:

| Engine | Profiles | One-shot door (`ocs run`) | Interactive door (`ocs tui`) |
|---|---|---|---|
| **OpenCode** | `opencode-minimal` (default) / `opencode-full` | `opencode run` | opencode TUI |
| **pi** | `pi-mini` / `pi-full` | pi one-shot door (offline) | pi interactive session |
| **Codex** | `codex-mini` / `codex-full` | `codex exec` | codex TUI |
| **Claude Code** | `claude-mini` / `claude-full` | `claude -p` | claude TUI |

- **One config for all engines:** the model catalog and the ollama endpoint live in `config/opencode.jsonc` (`providers.ollama.models` + `providers.ollama.settings.baseURL`). Each engine's model config (pi's `models.json`, codex's `config.toml`, claude's env vars) is **derived from it at door time** — editing the catalog or endpoint takes effect on the next door run without a rebuild.
- **All engines talk only to your local ollama endpoint** (no auth, no login). pi/codex/claude run offline; opencode additionally denies `webfetch`/`websearch` and all egress is firewall-gated anyway.
- **Two model-config variants, chosen at `ocs init`** (`-c|--config`): `standard` (default) — `config/opencode.jsonc`, the direct ollama endpoint only, no auth; `litellm` — `config/opencode.litellm.jsonc`, the LiteLLM proxy (OpenAI-compatible, Bearer auth via `LITELLM_API_KEY`, trace headers derived from sandbox + host identity) as the DEFAULT provider, with the ollama block kept as fallback + the pi/codex/claude endpoint source, plus the baked **LiteLLM plugin** (`opencode-plugin-litellm`) for dynamic model discovery from the proxy. `ocs init -c litellm` also injects the proxy endpoint into `intranet-endpoints` and the `LITELLM_API_KEY` / `OCS_TRACE_HOST` lines into `env-passthrough`. pi/codex/claude keep talking to the ollama endpoint (they are not LiteLLM-compatible). See [Configuration](#configuration--configopencode-sandbox-configyaml).
- **pi projects** keep their persistent state in the workspace's `pi-agent/` dir (seeded on first run, then yours to edit); opencode projects use the standard state mount.
- The pi engine bakes in useful extensions (pi-lens LSP, context-mode, pi-better-edit, ponytail, rpiv-todo, rpiv-ask-user-question, pi-goal-x); extra extensions go into `pi-plugins:` (baked at build time).
- The **`opencode-full` profile** additionally bakes the community LSP plugin + the pyright reference server (wired into the standard template) and, for the LiteLLM variant, the community **LiteLLM plugin** (`opencode-plugin-litellm` — dynamic model discovery from the proxy's `/v1/models`, wired into the litellm template only, baked into `ocs-opencode-full`): `full` projects get the `lsp` tool (documentSymbol/hover/references/…) + post-edit diagnostics out of the box, and litellm-variant `full` projects additionally get every LiteLLM proxy model auto-discovered at startup (on top of the static catalog); `minimal` projects carry no plugin (the config's `plugins:` entry is ignored when the path is absent — verified: opencode starts cleanly; the litellm template's static models catalog is the safety net there).
- **`litellm` + `qdrant-client` clients baked into `ocs-full` (v0.41, CPU-only, offline at runtime):** the raw `litellm==1.114.2` + `qdrant-client==1.20.1` + `portalocker==4.5.0` SDK is baked into `ocs-full` (engine-neutral — inherited by every `*-full` chain) so user scripts embed/query their model store through the host LiteLLM proxy (OpenAI-compatible `/v1/chat/completions` + `/v1/embeddings`) instead of running local model weights. Only the CLIENTS are baked — the proxy server itself is NOT (reached through `intranet-endpoints` like any other endpoint) and no local embedding model/weights are baked (no fastembed, no model weights — the sandbox stays offline at runtime). A door-time base-URL + key passthrough (like `claude-base-url`) exports `LITELLM_PROXY_API_BASE` (from `providers.litellm.settings.baseURL`) + `LITELLM_PROXY_API_KEY` (from the host `LITELLM_API_KEY`); `ocs init -c litellm` injects the proxy endpoint into `intranet-endpoints` + the key into `env-passthrough`. `numpy` stays pinned to 1.x (the qdrant-client numpy>=2.1 pin must not upgrade it). The `langchain_*` RAG wrappers are NOT baked (only the raw clients). A Qdrant SERVER (Rust binary) is deliberately not baked — local `:memory:`/disk mode only. `OCS_BASE_API` 26→27.
- The **`opencode-full` profile** additionally bakes the community **DCP plugin** (`@tarquinen/opencode-dcp`, Dynamic Context Pruning — wired into the standard `config/opencode.jsonc` template and, because the litellm variant copies the same `plugins:` list, also into `config/opencode.litellm.jsonc`, baked into `ocs-opencode-full`). DCP does **not** trim chunks by recency: it has a model-driven `compress` tool (replaces stale conversation spans with summaries; nudged toward it by reminders once context approaches `maxContextLimit`) plus two automatic prune paths that run on each LLM fetch — `deduplication` (keeps only the **most-recent** output of repeated tool calls) and `purgeErrors` (prunes the **input** of errored tool calls). Pruned content is replaced with placeholders in the outgoing request — the on-disk session history is never modified. It reads `$OPENCODE_CONFIG_DIR/dcp.jsonc`, defaults maxContextLimit 100000 / minContextLimit 50000 for the 128k Qwen4 model; `full` projects get context management out of the box, `minimal` projects carry no DCP bake (the config's `plugins:` entry is ignored when the path is absent — verified: opencode starts cleanly). DCP needs a Node runtime on PATH — only `full` bakes Node.
- Every engine inherits the same hardening: same firewall, limits, read-only rootfs, and `ocs test` suite.
- The **`full` profile's Python toolchain** also carries an MCP/auth stack for building and testing MCP servers inside sandboxes: `mcp` (official SDK), `fastmcp` (Pythonic servers/clients), `authlib` (OAuth 2.0/OIDC) and `pyjwt` (JWT) — the 2026-standard dev toolchain `pytest` (+asyncio/xdist/timeout/randomly/mock/benchmark, tests + coverage + async/parallel/benchmark runs), `ruff` (lint + format), `mypy` (type checking), `hypothesis` (property-based testing), `debugpy`, `freezegun` — plus code inspection (`bandit`, `pip-audit`, `deptry`, `vulture`, `radon`, `xenon`, `interrogate`), documentation (`mkdocs` + `mkdocs-material` + `mkdocstrings[python]` + `griffe`), profiling (`scalene`, `memray`, `pyinstrument`), workflow (`pre-commit`, `nox`, `pip-tools`, `ipython`), SQL analysis (`sqlfluff`, `sqlglot`) and text repair (`ftfy` — mojibake/Unicode fixer for scraped or mis-encoded text) — and **Docling** (`docling[rapidocr]`) for PDF/office document understanding + OCR with a CPU-only PyTorch (no CUDA) and the RapidOCR engine, with docling's pipeline models **baked into the image** (`/opt/ocs/docling-models`, `DOCLING_ARTIFACTS_PATH`) so conversion works fully offline — engine-neutral, inherited by every `*-full` chain (pi/codex/claude too). It also carries the **offline document backends** (v0.40, CPU-only): **Apache Tika** — the `tika` Python client (`from tika import parser`), a headless JRE (`default-jre-headless`, no X11/GPU) and the pinned, sha512-verified `tika-server-standard-3.3.2.jar` at `/opt/ocs/tika/` with `TIKA_SERVER_JAR`/`TIKA_SERVER_JAR_SHA512` set, so Tika parses files offline with no download — and **`rapidocr_onnxruntime`** (`from rapidocr_onnxruntime import RapidOCR`, models bundled in the wheel, installed without pulling a second non-headless opencv), alongside the already-baked `PyMuPDF` (`fitz`), `pypdf`, `cv2` (`opencv-python-headless`), `extract-msg`, `python-dotenv`, `rich` and `tesseract-ocr`/`pytesseract`.

## Configuration

The `config/opencode-sandbox-config.yaml` file controls the project name, port, outbound network access, and env vars. It is safe to commit. Only a narrow YAML subset is supported (top-level keys, one-level-deep lists and maps; inline comments are stripped).

```yaml
sandbox-name: my-project
opencode-port: 4096
dockerfile: opencode-minimal     # image profile / engine (default)
workspace: workspace             # the single rw dir (default); mounted at /workspace

http-domain-whitelist:           # outbound HTTP/HTTPS via the proxy — empty = deny all
  # - .github.com                # leading dot covers subdomains

host-ports:                      # host TCP ports the container may reach directly
  # - 5432

intranet-endpoints:              # <ipv4|hostname>:port — hostnames resolved host-side
  - 10.0.0.5:3306

agent-dns: deny                  # deny (default) | allow — see Network isolation

env-passthrough:                 # host env vars forwarded at start (for secrets)
  ANTHROPIC_API_KEY: ${ANTHROPIC_API_KEY}   # ${…} = host env expansion (v0.34)
  # LITELLM_API_KEY: ${LITELLM_API_KEY}     # Bearer key for the litellm provider
  #                                         # (`ocs init -c litellm` injects both uncommented)
  # OCS_TRACE_HOST: ${OCS_TRACE_HOST}       # host name in the litellm trace headers

env-literal:                     # static values written directly into the container
  SQL_HOST: db.internal.example.com

env:                             # static, non-secret project context
  GITHUB_REPOSITORY: my-org/my-repo

volume-mounts:                   # extra host dirs mounted read-WRITE (container: host)
read-only-mounts:                # extra host dirs mounted READ-ONLY

# Per-project policy — see "Per-project policy"
# cpus: 2.0
# memory: 4g
# pids: 256
# disk: 8g
# nofile: 8192
# timeout: 0
# model: ollama/<catalog id>

# Extra hardening — see "Extra hardening"
# seccomp: on
# landlock: off
# egress-audit: off
# insecure-tls: off
```

**How changes take effect:** most keys (whitelist, ports, endpoints, `agent-dns`, policy knobs, env/mount sections, the model catalog) are re-derived on **every door run** — editing them needs no rebuild. A rebuild is required only for changes that alter the image itself: the `dockerfile:` profile, `pi-plugins:`, or the baked server password.

Key details (all validated at `ocs rebuild` with a clear error on a bad value):

- **`http-domain-whitelist`** — empty by default (least privilege); a leading dot matches subdomains. Empty list = no squid, firewall-only egress.
- **`host-ports` / `intranet-endpoints`** — direct connections bypassing the proxy; the host is reachable via `docker.host` (not `localhost`). Endpoint hostnames are resolved host-side and pinned via `--add-host` (no container DNS needed).
- **`env-passthrough`** — secrets: `KEY: ${HOST_VAR}` expands the host env var at door time (v0.34 — the explicit `${…}` wrapper; a bare value is ALWAYS a literal string). Values are passed via a per-run `0600` env file (never visible in the host `ps`/`docker inspect`).
- **`env-literal`** — static non-secret values written literally into the container env (e.g. a SQL host/port). Delivered through the same `0600` env-file channel; duplicate keys auto-suffix (`KEY`, `KEY_1`, `KEY_2`, …).
- **`volume-mounts` / `read-only-mounts`** — extra host dirs; `$VAR` in host paths is expanded from the host environment. The workspace stays the single writable dir.
- **`model:` endpoint + catalog** live in `config/opencode.jsonc` — the single source for all engines. The endpoint host may be an IPv4 literal or a hostname (resolved host-side, pinned via `--add-host`); its host:port is auto-allowed through the firewall.
- **LiteLLM variant (opt-in, opencode only)** — `ocs init -c|--config litellm` copies `config/opencode.litellm.jsonc` (instead of the standard `config/opencode.jsonc`): a `providers.litellm` block (OpenAI-compatible proxy: `baseURL`, Bearer auth via `apiKey: "{env:LITELLM_API_KEY}"`, trace headers `x-litellm-*` derived from `OCS_SANDBOX_ID` + `OCS_TRACE_HOST`) with the default model pin on `litellm/<catalog id>`; `enabled_providers: ["ollama", "litellm"]` loads both, and the ollama block stays as fallback + the pi/codex/claude endpoint source. The variant also loads the baked **LiteLLM plugin** (`opencode-plugin-litellm`, `file:///opt/ocs/opencode-plugin-litellm` — only in the `full` image; it auto-discovers the proxy's models and injects them on top of the static `providers.litellm.models` catalog, entries defined in the catalog win). The init also injects the proxy's host:port into `intranet-endpoints` and `LITELLM_API_KEY: ${LITELLM_API_KEY}` + `OCS_TRACE_HOST: ${OCS_TRACE_HOST}` into `env-passthrough` (both `${…}` host-env expansion; unset host env → skipped + logged). A manual copy of the variant must do the same two yaml edits. The model endpoint is auto-derived from `providers.ollama.settings.baseURL`, falling back to `providers.litellm.settings.baseURL` when the ollama block is absent (opencode projects only — pi/codex/claude still require the ollama block); the fallback endpoint is auto-allowed through the firewall like any other. A self-signed / internal-CA proxy endpoint needs `insecure-tls: on` (see "Extra hardening").

### Per-project policy

Seven optional top-level keys tune each sandbox; all validated at `ocs rebuild`, applied at door time (no image rebuild needed). Defaults apply when unset.

| Key | Meaning | Form | Default |
|---|---|---|---|
| `cpus:` | CPU quota | number ≥ 0.1 | `2.0` |
| `memory:` | memory limit (also `--memory-swap`) | `Nk`/`Nm`/`Ng` | `4g` |
| `pids:` | process-count limit | positive integer | `256` |
| `disk:` | max single-file size (`RLIMIT_FSIZE`) | `Nk`/`Nm`/`Ng` (N ≥ 1) | `8g` |
| `nofile:` | max open file descriptors (`RLIMIT_NOFILE`) | integer 64–1048576 | `8192` |
| `timeout:` | wall-clock cap for `ocs tui` / `ocs run` | integer ≥ 0 (0 = none) | `0` |
| `model:` | model pin for `ocs run` (display-only for `ocs tui`) | provider/model id | the jsonc `model` pin |

`ocs test` verifies the limits are active — and when the knobs are set, that the running container's values match exactly.

### Extra hardening

Five optional top-level keys add defense-in-depth (or deliberate escape hatches) on top of the policy knobs (all validated at rebuild, re-derived on every door):

| Key | Meaning | Default |
|---|---|---|
| `seccomp:` | `off` = explicit opt-out of Docker's default seccomp profile | `on` |
| `landlock:` | kernel-enforced write boundary (requires kernel ≥ 5.13; skips cleanly on older kernels) | `off` |
| `egress-audit:` | squid access-log to `/run` (forensics trace, bounded tmpfs) | `off` |
| `sensitive-paths:` | extra workspace sub-paths pinned read-only (added to the built-in `.git/hooks`, `.git/config`, `.husky`, `.vscode`, `.github/workflows`, `.devcontainer` set) | empty |
| `insecure-tls:` | `on` = trust ALL TLS certificates (`NODE_TLS_REJECT_UNAUTHORIZED=0` for every door process — e.g. a self-signed LiteLLM proxy endpoint). **Disables cert validation for every Node connection in the container** — opt in only for trusted private networks | `off` |

### Custom agents & skills (OpenCode 2)

Project-scoped files in the workspace — `<workspace>/.opencode/agents/<name>.md` and `<workspace>/.opencode/skills/<id>.md` — persist per project without any image change. The first door run seeds a small default set (`reviewer` subagent + `todo-workflow` skill) from the repo templates; after that the dir is yours. Details: HOWTO §8.

## Network isolation

Isolation works on five levels:

1. **Own Docker network** — every sandbox runs on a dedicated network (`ocs-net-<SANDBOX_ID>`) inside the configured `sandbox-network-cidr` range (default `10.77.0.0/16`); sandboxes can neither reach nor be probed by other containers on the host, and can never reach each other.
2. **Internal firewall** — a Squid proxy restricts outbound HTTP/HTTPS to the `http-domain-whitelist`; iptables rules default-deny everything else, allowing only loopback, established connections, and the `host-ports` / `intranet-endpoints` entries (plus the model endpoint, auto-allowed).
3. **Resource limits** — memory/CPU/pids/file-size caps plus `no-new-privileges` on every run (see [Per-project policy](#per-project-policy)).
4. **DNS-tunnel gate** — the agent user's `:53` egress is dropped by default (`agent-dns: deny`), closing Docker's embedded resolver as an exfil/C2 channel; squid keeps its resolver for whitelisted domains. Hostname endpoints don't need `allow` — they are resolved host-side and pinned via `--add-host`.
5. **Read-only rootfs + bounded tmpfs + no IPv6** — the image layer set is immutable at runtime; `/tmp`, `/run`, `/var/tmp`, `$HOME` are sized world-writable tmpfs (bounded by `--memory`); IPv6 is disabled in the namespace.

The container cannot talk to the host Docker daemon: no socket is mounted and no container runtime CLI is installed. `NET_ADMIN` is added automatically (needed by the in-container iptables firewall).

## Project layout

```
opencode-sandbox/
├── ocs                    # single entry point (init/rebuild/start/tui/run/plan/test/…)
├── bin/                   # the ocs-* implementations + shared library
├── config/                # project config templates + the Dockerfile profiles
│   ├── opencode.jsonc           # standard model config (ollama only — the default)
│   ├── opencode.litellm.jsonc   # LiteLLM-variant model config (ocs init -c litellm)
│   ├── plugin.tar.gz           # LSP plugin tarball (build artifact — fetched by ocs rebuild, gitignored)
│   ├── plugin-litellm.tar.gz   # LiteLLM plugin tarball (build artifact — fetched by ocs rebuild, gitignored)
│   ├── plugin-dcp.tar.gz       # DCP plugin tarball (build artifact — fetched by ocs rebuild, gitignored)
│   ├── base.Dockerfile    # ocs-base — neutral shared base (packages, dev user, glab, jq)
│   └── Dockerfile.*       # image profiles (one per engine/profile + the reserved test one)
├── docker/                # entrypoint.sh + squid.conf (copied into the build context)
├── sandboxes/             # new sandbox projects (gitignored by default)
├── test/                  # the ocs test suite (cases run inside the test container)
├── README.md              # this file — reference
├── HOWTO.md               # step-by-step setup and run guide
└── AGENTS.md              # conventions for contributors working on the sandbox itself
```

## Per-project state

Everything a project creates on this host lives inside the project under `.sandbox/` (gitignored):

```
<project>/.sandbox/
├── build/    # disposable build context (regenerated on rebuild)
└── state/    # persistent session history + subnet binding (survives rebuilds)
```

OpenCode state (session history, cache) is mounted into the container, so it persists across runs. `ocs clean` wipes the project's trees; a plain `ocs kill` leaves them in place (session history survives).

## Changes versus upstream

This repository is a **fork** of [comsysto/opencode-sandbox](https://github.com/comsysto/opencode-sandbox). Highlights of the divergence (all additive or hardening):

- **Single `ocs` dispatcher** instead of many `ocs-*` commands on `PATH`; all sandboxes live under `./sandboxes/<name>/`
- **Four co-equal engines** (OpenCode, pi, Codex, Claude Code) with precompiled shared base images — `ocs init`/`ocs rebuild` are seconds on a warmed host
- **No container runtime in the image** — no docker/podman CLI, no socket mount (a defense-in-depth removal; the test suite hard-fails if one ever reappears)
- **Per-sandbox dedicated networks** with a configurable IP range, plus the internal firewall, read-only rootfs, resource limits, and the DNS-tunnel gate
- **`/workspace` as the single rw dir** + `opencode.jsonc` mounted read-only — the agent reads its config but cannot rewrite it; the `.sandbox/` tree is masked from the workspace
- **One-shot container lifecycle** — the image is the only persistent artifact; every door is a fresh `docker run`
- **`ocs test` security suite** (32 cases) + `ocs status` / `ocs logs` observability
- **`env-literal`** static config env values + **`glab`** (GitLab CLI) and **`jq`** baked into the base image

Inherited unchanged from upstream: the Squid + iptables egress firewall (default-deny, squid only when a whitelist is present), `host-ports` / `intranet-endpoints`, `env-passthrough` / `env`, `volume-mounts`, the pre-start hook, the OpenCode basic-auth web UI, and the `sandbox-name` / `SANDBOX_ID` naming scheme.

If you are forking **this** fork rather than upstream, use the URLs in this repo (`github.com/kidelo/opencode-sandbox`).

## License & attribution

opencode-sandbox is a **fork/derivative** of the [comsysto/opencode-sandbox](https://github.com/comsysto/opencode-sandbox) project, distributed under the **Apache License 2.0**. Upstream copyright is preserved per the Apache-2.0 terms and in the `LICENSE` file. This fork is maintained by **kidelo** (`github.com/kidelo/opencode-sandbox`); new/changed code is developed with AI assistance (**Qwen 3.8**) and remains Apache-2.0. Full attribution is in [AUTHORS.md](AUTHORS.md).

## Remarks

OpenCode Sandbox is not built by the OpenCode team and is not affiliated with OpenCode.

**Release history:** see [RELEASE_NOTES.md](RELEASE_NOTES.md) — the living release document (updated on every push; newest release on top).