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
- In the variant BOTH providers load (`enabled_providers:
  ["ollama", "litellm"]`) and the default model pin is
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
  image logs a WARN for the unresolvable plugins entry and starts cleanly,
  and the static catalog is the safety net there. When the proxy is
  unreachable the plugin degrades gracefully ("No LiteLLM proxy found").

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
