# Unified model catalog (opencode + pi + codex + claude)

## Single source of truth

`config/opencode.jsonc` -> `providers.ollama.models` is the ONLY place the model
catalog is declared for the engines that consume it (opencode, pi, codex).
One edit, all engines follow. Every other location that
previously hardcoded the model list (the pi Dockerfile bakes, the test image
bake, case 30) is now DERIVED from this file — at **door time** (see below),
not just at build time.

The litellm variant (`config/opencode.litellm.jsonc` — the second template,
selected at `ocs init` via `-c|--config litellm`; see the litellm subsection
below) carries a `providers.litellm` block (an OpenAI-compatible LiteLLM
proxy) with its OWN catalog (`providers.litellm.models`); it is opencode-only
metadata and is never derived into any other engine's config (pi/codex/claude
are not LiteLLM-compatible and keep talking to the ollama endpoint).

## The catalog entry shape

```jsonc
"models": {
  "<key>": {
    "name": "Human readable name",
    "modelID": "<ollama canonical id, e.g. ornith-1.5:9b or hf.co/...:tag>",
    "limit": { "context": <int>, "output": <int> }
  }
}
```

- `modelID` is the id used by the ollama server API (`ollama show <id>`).
  It may be `provider/name` or `provider/name#variant` or an ollama `name:tag`.
- `limit.context` / `limit.output` are the per-model context/output token
  caps (what the TUI context meter reads).

## How each engine consumes it

### opencode (runtime)
- The `provider.models` map is **metadata only**. `opencode models` always lists
  the full ollama server library; the map does NOT restrict runtime selection.
- Runtime selection is always via `-m provider/model#variant` (ocs-run/ocs-
  interactive pin it), resolved against the ollama server at request time.
- The map's `name`/`limit` are informational (meter / config display).
- Therefore the opencode engine can list/use ANY of the catalog entries as long
  as the ollama server has that tag — no build bake is needed.

### pi (door time)
- pi resolves models from a `models.json` (`providers.ollama.models` =
  an ARRAY of `{id, name, contextWindow, maxTokens}`), NOT from the mounted
  opencode.jsonc (which is a read-only bind mount the pi engine can't read).
- The host-side transform (`build_pi_models_json()` in `bin/shared`) converts
  the opencode.jsonc catalog into pi's `models.json` schema (map -> array; id
  stripped of `provider/` prefix and `#variant` tail; limit.context ->
  contextWindow; limit.output -> maxTokens) and injects the jsonc
  `providers.ollama.settings.baseURL` (single URL source since v0.27 — the
  `pi-base-url:` yaml key is gone) into the baseUrl.
- The transform runs at **door time**, not only at `ocs rebuild`: every door
  (`ocs start`/`tui`/`run`/`test`) calls `derive_door_config()` (in
  `bin/shared`) which re-derives pi's `models.json` from the live catalog and
  binds it read-only over the image bake (`/opt/ocs/pi-agent/models.json:ro`),
  so a catalog edit reaches pi on the **next door run** without a rebuild. The
  image bake stays the fallback for contexts that don't go through
  `build_run_flags` (the `ocs test` harness containers, which keep their
  image-baked allow-lists).

### codex (door time)
- codex reads its model + provider from `config.toml` + the model catalog
  (`$CODEX_HOME/config.toml` + `$CODEX_HOME/models.json`), NOT from the
  opencode.jsonc mount (same reason as pi).
- `build_codex_config_toml()` (in `bin/shared`) transforms the same catalog
  into a COUPLED PAIR:
  - the `config.toml`: `model` = the FIRST catalog model id,
    `model_context_window` from the first model's `limit.context`,
    `web_search = "disabled"`, `model_catalog_json = "/home/dev/.codex/models.json"`
    (verified against codex 0.174.0 — it FULLY replaces the bundled catalog,
    so the `/model` picker lists exactly the jsonc models, no OpenAI
    built-ins), and the `model_providers.ollama-local` block from the jsonc
    `providers.ollama.settings.baseURL` (`base_url` with `/v1`, `wire_api = "responses"`,
    `requires_openai_auth = false`). The provider id must NOT be `ollama` —
    codex reserves built-in ids and hard-fails overrides.
  - the sibling `codex-models.json` (`{"models": [...]}`): one entry per
    jsonc catalog model with ALL 12 required `ModelInfo` fields
    (`slug`, `display_name`, `description`, `supported_reasoning_levels`,
    `shell_type: "unified_exec"`, `visibility: "list"`, `supported_in_api`,
    `priority`, `support_verbosity`, `default_verbosity`,
    `truncation_policy {tokens, 10000}`,
    `experimental_supported_tools: []` — the empty list is REQUIRED by serde,
    the field has no default) + the MANDATORY `base_instructions` (plain
    literal prose; codex errors "missing both base_instructions and
    model_messages.instructions_template" without it) + `context_window`.
    `apply_patch_tool_type` is deliberately OMITTED — `"freeform"` makes
    codex send the `apply_patch` tool as `{"type":"custom",…}`, which
    ollama's `/v1/responses` compat rejects ("Failed to parse tools:
    Unsupported tool type") → every turn fails with a generic "high demand"
    retry error; the enum accepts no other value, so omission is the only
    compatible choice (v0.32).
- Same door-time derivation: every door re-derives + re-binds BOTH artifacts
  read-only over the IMAGE-BAKE paths (`/opt/ocs/codex/config.toml` +
  `/opt/ocs/codex/models.json`); the entrypoint seeds them into the writable
  `$CODEX_HOME` (with `TMPDIR` outside `/tmp` — codex refuses PATH helper
  binaries under `/tmp`). The ro-bind deliberately targets the bake paths,
  NOT `$CODEX_HOME/config.toml`: codex's config service persists memory/trust
  settings into config.toml, and a ro-bind there broke the write-back
  ("failed to store memory settings", EROFS) — seeding a dev-owned copy into
  the tmpfs keeps those writes working while the host artifacts stay intact.
- Codex does NOT have per-model tables (`[models.<id>]`): TOML keys with `:`
  are invalid unquoted, so only `[models.new_thread]` exists.

### claude (runtime env vars)
- Claude Code does not read the catalog at all — the model is passed on the
  CLI (`--model <id>`; the `model:` policy key, fallback the jsonc top-level
  `model` pin via `jsonc_model()`)
  and the endpoint via `ANTHROPIC_BASE_URL` (the bare origin derived from the
  jsonc `providers.ollama.settings.baseURL`, **without** `/v1` — the Claude
  app appends `/v1/messages` itself).
- Its "doesn't recognize the model … assumes 1m context" warning is benign;
  every catalog id works against the ollama server.

### litellm (opencode only — the second template variant, chosen at `ocs init`)
- `config/opencode.litellm.jsonc` (the `ocs init -c|--config litellm`
  variant) carries a second provider block, `providers.litellm`
  (`aisdk:@ai-sdk/openai-compatible`, the same package as ollama — a LiteLLM
  proxy speaks the OpenAI wire protocol). Difference from the ollama block:
  Bearer auth via `settings.apiKey` (`"{env:LITELLM_API_KEY}"` — unset/empty
  means no auth header) and static `headers` carrying the LiteLLM trace
  headers (`x-litellm-trace-id` = `{env:OCS_SANDBOX_ID}-{env:OCS_TRACE_HOST}`,
  `x-litellm-end-user-id`, `x-litellm-tags`).
- `{env:VAR}` substitution inside provider `headers`/`settings` is resolved by
  opencode at request time (empirically verified on 2.4.2 with a local echo
  server: the substituted values arrive on the wire) — so the trace id is
  derived from the sandbox identity (`OCS_SANDBOX_ID`, exported by the
  entrypoint) + the host name (`OCS_TRACE_HOST`, forwarded via
  `env-passthrough`). Provider headers ride on EVERY request (main agent,
  subagents, title agent, compaction) — no per-call plumbing needed.
- In the variant BOTH providers load (`policies`: deny `*`, then allow `ollama` and `litellm`) and the default model pin is
  `litellm/<catalog id>` (the ollama block stays as fallback); a LiteLLM
  model is selected as `litellm/<catalog id>` (`ocs run` passes a
  `litellm/`-prefixed pin through untouched — `bin/ocs-run` only prepends
  `ollama/` when the pin has no provider prefix). The shipped variant keeps a
  full `providers.ollama` block (fallback + the pi/codex/claude endpoint
  source), but an opencode project may drop it: the endpoint derivation
  (`jsonc_config_field baseURL` in `bin/shared`) then falls back to
  `providers.litellm.settings.baseURL` WITH a warning — pi/codex/claude stay
  strict (their catalog transforms still require `providers.ollama.models`).
- The proxy endpoint reaches the firewall allowlist via the same derivation
  path as any model endpoint: the `providers.ollama` host:port when the block
  is kept, the litellm fallback baseURL when it is dropped (both auto-allowed).
  `ocs init -c litellm` additionally injects the proxy host:port into
  `intranet-endpoints` (+ the `LITELLM_API_KEY` / `OCS_TRACE_HOST`
  `env-passthrough` lines) into the new project's yaml — belt-and-suspenders
  for a manual copy whose proxy differs from the ollama baseURL, and the
  required step when the yaml's endpoint should be the proxy. A manual copy
  of the variant must do those yaml edits by hand. The litellm catalog is
  opencode-only metadata: pi/codex/claude keep reading `providers.ollama`
  (they are not LiteLLM-compatible). A self-signed / internal-CA proxy cert
  is trusted via the `insecure-tls:` knob (`NODE_TLS_REJECT_UNAUTHORIZED=0`
  for every door process — see the README's "Extra hardening" table).
  `ocs tui --detach` additionally passes the var to the tmux pane via
  `new-session -e` and recreates a running detached container whose derived
  `ocs-env.txt` hash no longer matches (a running container keeps the
  creation-time bind inode, so a plain re-invocation would otherwise keep
  the old TLS setting).
- **Dynamic model discovery (v0.39):** the variant's `plugins:` list also
  carries `"file:///opt/ocs/opencode-plugin-litellm"` (the community
  `opencode-plugin-litellm` npm package, baked into `ocs-opencode-full` from
  a pinned SHA-verified tarball — `config/plugin-litellm.tar.gz`, fetched by
  `ocs rebuild` when missing; the reuse key is the
  `ocs-opencode-full-litellm` label). At startup the plugin queries the
  proxy's `/v1/models` (+ `/v1/model/info` when available) and registers
  every proxy model under the `litellm` provider — on top of the static
  `providers.litellm.models` catalog (catalog entries win over discovered
  ones with the same key; the plugin preserves the configured
  `aisdk:@ai-sdk/openai-compatible` package and the `/v1` baseURL — its
  `normalizeBaseURL` strips a trailing `/v1` for discovery). Discovery auth
  reads `process.env.LITELLM_API_KEY` directly (belt-and-suspenders with the
  `{env:}` placeholder, which opencode resolves at request time). The plugin
  needs a **Node runtime on PATH** (empirically verified: without one it
  fails to load silently) — only `ocs-opencode-full` bakes Node; the minimal
  image logs a WARN for the unresolvable plugins entry and starts cleanly
  (the minimal image's Node runtime serves the DCP and planning-with-files
  bakes), and the
  static catalog is the safety net there. When the proxy is
  unreachable the plugin degrades gracefully ("No LiteLLM proxy found").

### Dynamic Context Pruning (DCP) — opencode-only, in both opencode bases

Both `config/opencode-minimal.Dockerfile` and `config/opencode-full.Dockerfile` bake the community **Dynamic Context Pruning** plugin into `ocs-opencode-minimal` and `ocs-opencode-full`: **tarquinen/opencode-dcp** (npm package `@tarquinen/opencode-dcp`, AGPL-3.0, V2-native since 3.2.0). It is a local plugin that does **not** trim chunks by recency: it exposes a model-driven `compress` tool (replaces stale conversation spans with summaries; nudged toward it by reminders once context approaches `maxContextLimit`) plus two automatic prune paths that run on each LLM fetch — `deduplication` (keeps only the **most-recent** output of repeated tool calls) and `purgeErrors` (prunes the **input** of errored tool calls). Pruned content is replaced with placeholders in the outgoing request — the on-disk session history is never modified. The shipped `dist/index.js` is prebuilt ESM that externalizes `@opencode-ai/plugin` and `@anthropic-ai/tokenizer`, so the bake installs the plugin's runtime deps and smoke-imports `dist/index.js` (a bare extract fails with `ERR_MODULE_NOT_FOUND`). Baked at `/opt/ocs/opencode-dcp/` (`dist/index.js` + `node_modules`). It is in **both** opencode bases (the test image inherits it via `FROM ocs-opencode-minimal`); pi/codex/claude have no DCP bake (the `ocs-full` toolchain the pi-full chain inherits carries no DCP plugin).

- **Wiring (opencode-only, standard + litellm templates):** `config/opencode.jsonc` (the single standard template — every project's copy) carries an additional `plugins:` entry, `"file:///opt/ocs/opencode-dcp"` (the standard template's existing `"file:///opt/ocs/opencode-v2-lsp-support"` entry is untouched), and the litellm-variant `config/opencode.litellm.jsonc` carries the same entry (its `plugins:` list is the standard template's list with the litellm plugin prepended — DCP is opencode-only but applies to both variants). The plugin reads its OWN config from `$OPENCODE_CONFIG_DIR/dcp.jsonc` (a `.jsonc`/`.json` file — opencode ships no `dcp:` config; a bare file is ignored without the plugin). DCP applies to the opencode model regardless of variant: it is in both `config/opencode.jsonc` and `config/opencode.litellm.jsonc`.
- **Config dir (`OPENCODE_CONFIG_DIR`, both opencode profiles):** the baked plugin reads `$OPENCODE_CONFIG_DIR/dcp.jsonc` (jsonc over a `.json` fallback; it defaults to `$XDG_CONFIG_HOME/opencode/dcp.jsonc` or `$HOME/.config/opencode/dcp.jsonc` when unset). The entrypoint exports `OPENCODE_CONFIG_DIR` **before** the `gosu dev` drop so the plugin — which runs as the dev user — resolves the path (it is the engine's own config-dir, a path, not a config knob, so it is NOT written to `/etc/ocs-env.txt`). The export is harmless on the other doors (the var simply never resolves a `dcp.jsonc` there). No CLI surface change — `ocs` usage text is unaffected.
- **Integrity + reuse (two sha layers, different meanings):** the FETCH is verified against the pinned raw-registry `DCP_SHA256` (the sha256 of the RAW npm registry tarball) BEFORE repacking, inside `ensure_dcp_plugin_tarball()` (`bin/ocs-rebuild-container`); the repacked file's sha is different by construction (gzip nondeterminism + the renamed top-level dir), so it is never compared to that pin. The build receives `--build-arg DCP_SHA256=<sha256 of the REPACKED config/plugin-dcp.tar.gz>` — the Dockerfile runs `sha256sum -c` against it (skipped when the arg is `none`), guarding the build-context copy. The tarball is `config/plugin-dcp.tar.gz` — a tarball with a single top-level dir `opencode-dcp/` (the repacked npm `package/` layout), unpacked with `tar -xzf … -C /opt/ocs` (no `--strip-components`, so the tarball's own top-level dir becomes `/opt/ocs/opencode-dcp/`), then the runtime deps are installed in place (`npm install --omit=dev --ignore-scripts --legacy-peer-deps`, then `npm install --no-save … '@opencode-ai/plugin@^1.18.29'`), smoke-imported, and `chmod -R a+rX` is applied. `config/plugin-dcp.tar.gz` is a **build artifact, not committed** (`.gitignore`). Single source: `DCP_VERSION` (npm release tag `3.2.2`) + `DCP_SHA256` (raw registry tarball sha) in `bin/ocs-rebuild-container`; the `ocs-opencode-minimal-dcp` and `ocs-opencode-full-dcp` labels (`<version>:<sha-of-repacked-tarball>`) are the **reuse keys** — a plugin-only change re-bakes the bases even without an `OCS_BASE_API` bump (the glab/litellm pattern). `OCS_BASE_API` 31→32 for the minimal Node+DCP layer set and the full-bake fix. No `TEST_API` bump — `Dockerfile.test` copies no DCP tarball and inherits the bake from `ocs-opencode-minimal`.
- **Node + runtime deps (the load failure fixed 26.12.2026):** both opencode bases bake the pinned Node v24.22.3 runtime (the minimal base's Node serves the DCP and planning-with-files bakes; `ocs-opencode-full`'s Node also serves pyright) and install the plugin's runtime deps as described above. Previously the templates pointed at the non-existent `/opt/ocs/opencode-dynamic-context-pruning`, the tarball was only extracted bare (no `node_modules`), and `ensure_base_image()` never passed the `_dcp_flags` to `docker build` — so `DCP_SHA256` always fell back to `none` and the plugin failed to load on every profile. Defaults (maxContextLimit 100000 / minContextLimit 50000 for the 128k Muse Glimmer 1.5 model) are generous; the model's own context limit still governs hard truncation.
- **Rebuild:** `ocs rebuild <project>` on any opencode project — both `ocs-opencode-minimal` and `ocs-opencode-full` re-bake once (the tarball is fetched from the npm registry into `config/plugin-dcp.tar.gz` when missing; the host needs internet at rebuild time only — the sandbox stays offline). On the next door run inside the container, the DCP plugin prunes context with a model-driven `compress` tool (replaces stale conversation spans with summaries, nudged toward it by reminders as context approaches `maxContextLimit`) plus automatic `deduplication` (keeps only the most-recent output of repeated tool calls) and `purgeErrors` (prunes the input of errored tool calls).

### Planning-with-files (PWF) — opencode-only, in both opencode bases

Both `config/opencode-minimal.Dockerfile` and `config/opencode-full.Dockerfile` bake the community **planning-with-files** plugin into `ocs-opencode-minimal` and `ocs-opencode-full`: **OthmanAdi/planning-with-files** (npm package `opencode-planning-with-files`, v1.2.3). It injects the active plan on each turn, issues write reminders, flushes plan state on compaction, gates on session-idle completion, and exposes the `pwf_init` / `pwf_status` / `pwf_check` tools. It is a local plugin baked into the image (offline sandbox — no runtime npm fetch). Baked at `/opt/ocs/opencode-planning-with-files/` (`dist/index.js` + installed `node_modules`). It is in **both** opencode bases (the test image inherits it via `FROM ocs-opencode-minimal`); pi/codex/claude have no PWF bake. The plugin's lifecycle automation pairs with the seeded `planning-with-files` skill (`config/default-skills/planning-with-files/`, the OpenCode-native copy) and the `pwf` / `pwf-status` commands (`config/default-commands/`) — seeded per-file missing-only on every door run; the skill's Claude-Code `hooks:`/`allowed-tools` frontmatter is ignored by OpenCode.

- **Wiring (opencode-only, standard + litellm templates):** `config/opencode.jsonc` carries a `plugins:` entry `"file:///opt/ocs/opencode-planning-with-files"` and the litellm-variant `config/opencode.litellm.jsonc` carries the same entry — PWF applies to the opencode model regardless of variant.
- **Integrity + reuse (two sha layers, different meanings):** the FETCH is verified against the pinned raw-registry `PWF_SHA256` (the sha256 of the RAW npm registry tarball) BEFORE repacking, inside `ensure_pwf_plugin_tarball()` (`bin/ocs-rebuild-container`); the repacked file's sha is different by construction (gzip nondeterminism + the renamed top-level dir), so it is never compared to that pin. The build receives `--build-arg PWF_SHA256=<sha256 of the REPACKED config/plugin-pwf.tar.gz>` — the Dockerfile runs `sha256sum -c` against it (skipped when the arg is `none`), guarding the build-context copy. The tarball is `config/plugin-pwf.tar.gz` — a tarball with a single top-level dir `opencode-planning-with-files/` (the repacked npm `package/` layout), unpacked with `tar -xzf … -C /opt/ocs` (no `--strip-components`), then `npm install --omit=dev --ignore-scripts --legacy-peer-deps` is run in place and `chmod -R a+rX` is applied. Unlike DCP, the plugin's only runtime dependency is `zod` (a plain dependency), so a single `npm install` suffices — no `@opencode-ai/plugin` second step. `config/plugin-pwf.tar.gz` is a **build artifact, not committed** (`.gitignore`). Single source: `PWF_VERSION` (npm release tag `1.2.3`) + `PWF_SHA256` (raw registry tarball sha) in `bin/ocs-rebuild-container`; the `ocs-opencode-minimal-pwf` and `ocs-opencode-full-pwf` labels (`<version>:<sha-of-repacked-tarball>`) are the **reuse keys** — a plugin-only change re-bakes the bases even without an `OCS_BASE_API` bump (the glab/litellm/DCP pattern). No `OCS_BASE_API` bump needed for this bake (both bases already carry the Node runtime the PWF import smoke needs). No `TEST_API` bump — `Dockerfile.test` copies no PWF tarball and inherits the bake from `ocs-opencode-minimal`.
- **Build-time import smoke:** the bake fails the build unless a `node -e 'import("/opt/ocs/opencode-planning-with-files/dist/index.js")'` smoke succeeds (exports `PlanningWithFiles` + `default`).
- **Rebuild:** `ocs rebuild <project>` on any opencode project — both `ocs-opencode-minimal` and `ocs-opencode-full` re-bake once (the tarball is fetched from the npm registry into `config/plugin-pwf.tar.gz` when missing; the host needs internet at rebuild time only — the sandbox stays offline).

## Why the transforms exist

The engines use different on-disk (or env-var) shapes and pi/codex/claude's
containers have no runtime internet and can't read the ro opencode.jsonc
mount. Deriving pi's models.json / codex's config.toml from the
opencode.jsonc catalog keeps ONE config file authoritative — and since the
derivation happens at door time (not just at rebuild), the catalog is the
source of truth for every engine without any manual bake step.

## The endpoint host: IPv4 literal or hostname (v0.29, generalized v0.30)

`providers.ollama.settings.baseURL` accepts `http(s)://<ipv4|hostname>:<port>[/path]`
(port required). Both derivation paths (`derive_door_config()` in `bin/shared`
and the rebuild path) validate it step-wise (scheme → authority → port
1–65535 → IPv4 octets 0–255 or hostname labels). When the host is a
**hostname**, it is resolved **HOST-SIDE** (IPv4 A records only —
`resolve_host_ipv4()` in `bin/shared`, python3 `socket.gethostbyname`;
unresolvable → the derivation/rebuild aborts with a clear error) and the
mapping is pinned into the container as `hostname=ipv4` in the
`model-endpoint.txt` artifact → `--add-host` → the container's `/etc/hosts`
(every resolver checks it BEFORE any DNS — the `agent-dns: deny` gate stays
intact). The firewall allowlist (`intranet-endpoints.txt`) carries the
RESOLVED `ipv4:port` (iptables never resolves hostnames), and the entrypoint
adds the hostname to `no_proxy`/`NO_PROXY` so model traffic bypasses squid.
An IPv4-literal baseURL commits an EMPTY `model-endpoint.txt` (stale-pin
hygiene). The pin artifacts are **never baked into the image** (v0.31 — their
host-resolved IPs can change between builds): no `Dockerfile.*` copies
`model-endpoint.txt`/`endpoint-pins.txt` anymore; Docker regenerates the
container's `/etc/hosts` at EVERY start from the per-start `--add-host` flags,
and the door ro-binds the freshly derived pin files live.

Since v0.30 the SAME mechanism is generalized for `intranet-endpoints`:
entries are `<ipv4|hostname>:port` (e.g. `myserver.bylocal.local:3306`). A
hostname entry is resolved host-side (same `resolve_host_ipv4()`) and its pin
goes into the new `endpoint-pins.txt` artifact — the canonical `--add-host`
+ `no_proxy` source for ALL endpoint hostnames (the model endpoint's pin is
also appended there when the baseURL host is a hostname). The resolved
`ipv4:port` is what lands in `intranet-endpoints.txt` (the firewall
allowlist). No squid, no container DNS needed for these endpoints.

The project config also reaches the container as env vars since v0.30: the
new `ocs-env.txt` artifact (`OCS_<KEY>=<value>` lines — sandbox identity,
agent-dns, port, policy + hardening knobs; unset keys dropped) is baked into
every image profile and ro-bound live at door time; the entrypoint exports
every `OCS_*` line before the `gosu dev` drop.
