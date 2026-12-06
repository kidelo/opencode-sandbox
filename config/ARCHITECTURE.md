# Unified model catalog (opencode + pi + codex + claude)

## Single source of truth

`config/opencode.jsonc` -> `providers.ollama.models` is the ONLY place the model
catalog is declared for the engines that consume it (opencode, pi, codex).
One edit, all engines follow. Every other location that
previously hardcoded the model list (the pi Dockerfile bakes, the test image
bake, case 30) is now DERIVED from this file — at **door time** (see below),
not just at build time.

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
- codex reads its model + provider from `config.toml` (`$CODEX_HOME/config.toml`),
  NOT from the opencode.jsonc mount (same reason as pi).
- `build_codex_config_toml()` (in `bin/shared`) transforms the same catalog:
  `model` = the FIRST catalog model id, `model_context_window` from the
  first model's `limit.context`, `web_search = "disabled"`, and the
  `model_providers.ollama-local` block from the jsonc
  `providers.ollama.settings.baseURL` (`base_url` with `/v1`, `wire_api = "responses"`,
  `requires_openai_auth = false`). The provider id must NOT be `ollama` —
  codex reserves built-in ids and hard-fails overrides.
- Same door-time derivation: every door re-derives + re-binds the
  `config.toml` read-only (`/home/dev/.codex/config.toml`); the entrypoint
  seeds it into the writable `$CODEX_HOME` (with `TMPDIR` outside `/tmp` —
  codex refuses PATH helper binaries under `/tmp`).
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

## Why the transforms exist

The engines use different on-disk (or env-var) shapes and pi/codex/claude's
containers have no runtime internet and can't read the ro opencode.jsonc
mount. Deriving pi's models.json / codex's config.toml from the
opencode.jsonc catalog keeps ONE config file authoritative — and since the
derivation happens at door time (not just at rebuild), the catalog is the
source of truth for every engine without any manual bake step.
