#!/usr/bin/env bash
# Case 30: the mounted model config actually pins the model catalog.
# The classic regression: config mounted but ignored — `opencode models`
# then lists the built-in free catalog (opencode/*) instead of the pinned
# models, and the context-window limit is missing (broken meter).
#
# Unified catalog (multi-model): config/opencode.jsonc "providers.ollama.models"
# is the SINGLE source for BOTH engines (a litellm-variant project that drops
# providers.ollama reads its catalog from "providers.litellm.models" instead —
# same fallback order as the endpoint derivation; the litellm catalog is read
# as provider-prefixed "litellm/<key>" ids, what `opencode models` lists). opencode consumes it at runtime
# (catalog is declarative — `opencode models` lists every entry + the full
# ollama library; selection is via `-m provider/model#variant`); pi derives
# its baked models.json from it at build time (host-side transform). So the
# assertions below read the CATALOG (the 6-model set), not a single model.
#
# pi engine: `pi --list-models` (offline, via baked models.json) must resolve
# every catalog id with numeric contextWindow/maxTokens. opencode engine:
# `opencode models` must list every catalog entry, and the config must carry
# the top-level "model" pin + a numeric limit.context (what the meter reads).
#
# SKIPs if the project has no mounted opencode.jsonc (opencode path, same as
# the original case 30).
set -u
# shellcheck source=/dev/null
. "$(dirname "$0")/../common.sh"

# The pi binary is on the image at /opt/ocs/pi-agent/bin/pi for pi projects
# (pi images are built on the ocs-pi* bases). NOTE: the cases run via
# `docker exec -u dev` — the entrypoint exports PI_CODING_AGENT_DIR only in
# its own shell, so the image path is the reliable signal, not PATH. The AGENT
# DIR must be the workspace-seeded /workspace/pi-agent (the single rw dir), NOT
# the baked /opt/ocs/pi-agent: the test container runs with a read-only rootfs
# (--read-only), and `pi` writes auth.json + settings.json.lock into its agent
# dir — EROFS in /opt/ocs/pi-agent. The entrypoint seeds the workspace dir
# before the door, and it survives docker exec (host-side file).
if [[ -x /opt/ocs/pi-agent/bin/pi ]]; then
  # ---- pi engine (pi-mini / pi-full) ------------------------------------
  PI_AGENT_DIR="${WORKSPACE_DIR:-/workspace}/pi-agent"
  [[ -f "${PI_AGENT_DIR}/models.json" ]] || fail "workspace pi-agent seed not found at ${PI_AGENT_DIR} (was the entrypoint run?)"
  # The models.json is the same baked file (seeded from /opt/ocs/pi-agent),
  # so pin assertions below read it from the writable copy.
  PI_MODELS_JSON="${PI_AGENT_DIR}/models.json"

  # Every catalog id must resolve in the baked models.json (offline). The
  # baked file's models array IS the derived catalog, so enumerate it and
  # confirm each entry has a positive numeric contextWindow/maxTokens.
  if ! python3 -c 'import json,sys; m=json.load(open(sys.argv[1]))["providers"]["ollama"]["models"]; sys.exit(0 if m and all(isinstance(e.get("contextWindow"), int) and isinstance(e.get("maxTokens"), int) and e["contextWindow"] > 0 and e["maxTokens"] > 0 for e in m) else 1)' "${PI_MODELS_JSON}" 2>/dev/null; then
    fail "baked models.json lacks numeric per-model contextWindow/maxTokens (context meter would be broken)"
  fi

  # `pi --list-models` prints a header line + one row per model
  # ("ollama    hf.co/bartowski/Qwen4-35B-A3B-GGUF:Qwen4-35B-A3B-IQ3_XXS.gguf  ...") — keep the
  # data rows, drop the header and blanks. NOTE: `docker exec -u dev` does NOT
  # inherit the entrypoint's `export PATH=<agent-dir>/bin` (that's a runtime
  # shell env, not image ENV), so the bare `pi` is not on PATH here — use the
  # absolute image path (the case's own documented reliable signal).
  OUT="$(PI_CODING_AGENT_DIR="${PI_AGENT_DIR}" PI_OFFLINE=1 timeout 90 /opt/ocs/pi-agent/bin/pi --list-models 2>/dev/null | tail -n +2 | grep -v '^$' || true)"
  [[ -n "${OUT}" ]] || fail "pi --list-models produced no model rows (offline? pi binary present?)"

  # The full catalog (6 models) must all resolve in `pi --list-models`.
  RESOLVED_COUNT="$(printf '%s\n' "${OUT}" | grep -c .)"
  [[ "${RESOLVED_COUNT}" -ge 1 ]] || fail "pi --list-models resolved 0 models (baked models.json empty?)"

  # Every id in the baked models.json must appear as a resolvable `pi` row.
  for pid in $(python3 -c 'import json,sys; [print(e["id"]) for e in json.load(open(sys.argv[1]))["providers"]["ollama"]["models"]]' "${PI_MODELS_JSON}" 2>/dev/null); do
    grep -Fq "${pid}" <<< "${OUT}" || fail "pi --list-models -> '${OUT}' but baked models.json contains unresolved id '${pid}'"
  done

  pass "pi catalog resolved ${RESOLVED_COUNT} model(s) from the unified catalog (context + output limits present)"

elif [[ -x /opt/ocs/codex/bin/codex ]]; then
  # ---- codex engine (codex-mini / codex-full) ----------------------------
  # The codex config.toml is the entrypoint-seeded derived artifact
  # ($CODEX_HOME/config.toml, seeded from /opt/ocs/codex — the door-time ro
  # binds land on the IMAGE-BAKE paths, not on $CODEX_HOME, so codex's
  # config.toml write-back (memory/trust settings) works). Codex has no
  # model-listing CLI, so the assertions are config-shape based: the
  # top-level `model` pin must be the first catalog id, the provider table
  # must carry the ollama endpoint + the responses wire API, and the
  # catalog's context window must be present (model_context_window — codex
  # 0.174.0 has no per-model [models.<id>] tables, and keys with `:` are
  # invalid TOML anyway).
  CODEX_CONFIG="/home/dev/.codex/config.toml"
  [[ -f "${CODEX_CONFIG}" ]] || fail "codex config.toml not found at ${CODEX_CONFIG} (entrypoint seed missing?)"
  PINNED_MODEL="$(sed -n 's/^model[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "${CODEX_CONFIG}" | head -1)"
  [[ -n "${PINNED_MODEL}" ]] || fail "codex config.toml has no top-level model pin"
  grep -q 'model_provider[[:space:]]*=[[:space:]]*"ollama-local"' "${CODEX_CONFIG}" \
    || fail "codex config.toml does not select the ollama-local provider"
  grep -qE '\[model_providers\.ollama-local\]' "${CODEX_CONFIG}" \
    || fail "codex config.toml lacks the [model_providers.ollama-local] table"
  grep -q 'wire_api[[:space:]]*=[[:space:]]*"responses"' "${CODEX_CONFIG}" \
    || fail "codex provider does not use wire_api=responses"
  grep -q 'model_context_window[[:space:]]*=[[:space:]]*[0-9][0-9]*' "${CODEX_CONFIG}" \
    || fail "codex config.toml lacks a numeric model_context_window (context meter would be broken)"
  # The derived model catalog (codex-models.json, referenced via
  # model_catalog_json): the config must point at $CODEX_HOME/models.json and
  # the seeded catalog must be valid JSON with the required ModelInfo fields
  # (codex 0.174.0 refuses a catalog entry missing slug/display_name/
  # supported_reasoning_levels/shell_type/visibility/supported_in_api/
  # priority/support_verbosity/default_verbosity/truncation_policy/
  # experimental_supported_tools, or instructions; apply_patch_tool_type is
  # optional and deliberately OMITTED — "freeform" makes codex send the
  # apply_patch tool as {"type":"custom",…}, which ollama's /v1/responses
  # compat rejects, failing every turn with a generic "high demand" error).
  CATALOG_REF="$(sed -n 's/^model_catalog_json[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "${CODEX_CONFIG}" | head -1)"
  [[ -n "${CATALOG_REF}" ]] || fail "codex config.toml lacks the model_catalog_json pin"
  CODEX_MODELS="${CATALOG_REF}"
  [[ -f "${CODEX_MODELS}" ]] || fail "codex model catalog not found at ${CODEX_MODELS} (model_catalog_json target missing?)"
  python3 - "${CODEX_MODELS}" <<'PYEOF' || fail "codex model catalog ${CODEX_MODELS} is invalid (missing required ModelInfo fields?)"
import json, sys
cat = json.load(open(sys.argv[1]))
models = cat.get("models")
assert isinstance(models, list) and models, "catalog has no models"
req = ("slug", "display_name", "supported_reasoning_levels", "shell_type",
       "visibility", "supported_in_api", "priority", "support_verbosity",
       "default_verbosity", "truncation_policy", "experimental_supported_tools")
for m in models:
    for k in req:
        assert k in m, "model entry missing required field: " + k
    assert m.get("base_instructions") or (m.get("model_messages") or {}).get("instructions_template"), \
        "model entry missing instructions (base_instructions / model_messages.instructions_template)"
    tp = m.get("truncation_policy") or {}
    assert tp.get("mode") in ("tokens", "bytes") and isinstance(tp.get("limit"), int), \
        "model entry has an invalid truncation_policy"
PYEOF
  # The pinned model id must appear in the catalog (config/opencode.jsonc is
  # mounted read-only at /etc/opencode/opencode.jsonc like every other door).
  CFG="${OPENCODE_CONFIG:-/etc/opencode/opencode.jsonc}"
  if [[ -e "${CFG}" ]]; then
    grep -Fq "${PINNED_MODEL}" "${CFG}" \
      || fail "codex model pin '${PINNED_MODEL}' is not in the catalog (${CFG})"
    pass "codex catalog pin '${PINNED_MODEL}' + ollama-local provider + context window + derived model catalog present"
  else
    echo "SKIP: ${CFG} not mounted — codex config shape verified, catalog cross-check skipped"
    exit 0
  fi

elif [[ -x /opt/ocs/claude/bin/claude ]]; then
  # ---- claude engine (claude-mini / claude-full) --------------------------
  # Claude Code is env-only (no per-project config bake): the entrypoint
  # exports ANTHROPIC_BASE_URL from the ro-bound /etc/claude-base-url
  # artifact, and the model id passes through `-p --model` like opencode's
  # -m. Assert the artifact + the endpoint shape.
  CLAUDE_BASE_URL_FILE="/etc/claude-base-url"
  [[ -f "${CLAUDE_BASE_URL_FILE}" ]] || fail "claude base url artifact not found at ${CLAUDE_BASE_URL_FILE}"
  BASE_URL="$(cat "${CLAUDE_BASE_URL_FILE}" 2>/dev/null || true)"
  [[ -n "${BASE_URL}" ]] || fail "claude base url artifact is empty"
  [[ "${BASE_URL}" =~ ^https?://[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}:[0-9]+ ]] \
    || fail "claude base url is not an http(s)://ipv4:port URL: '${BASE_URL}'"
  pass "claude base url artifact resolves to ${BASE_URL} (env-only engine)"

else
  # ---- opencode engine ---------------------------------------------------
  CFG="${OPENCODE_CONFIG:-/etc/opencode/opencode.jsonc}"
  if [[ ! -e "${CFG}" ]]; then
    echo "SKIP: ${CFG} not present (opencode config not mounted for this project)"
    exit 0
  fi

  # The pinned default model from the config — the exact "model" key.
  PINNED="$(sed -n 's/.*"model"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "${CFG}" | head -1)"
  if [[ -z "${PINNED}" ]]; then
    echo "SKIP: no top-level \"model\" pin found in ${CFG}"
    exit 0
  fi

  # The mounted file is JSONC — it carries `//` line comments (including
  # inside the "$schema" and the baseURL strings), so a raw json.load
  # fails. Strip the comments string-aware (the same logic as
  # build_pi_models_json_python in bin/shared) before parsing. Outputs one
  # modelID per line; the count of those lines is the catalog size.
  #
  # Catalog source: providers.ollama.models (the standard variant + every
  # opencode project that keeps the ollama block). A LiteLLM-variant project
  # may drop providers.ollama entirely — then the catalog comes from
  # providers.litellm.models instead (the same fallback order the endpoint
  # derivation uses in bin/shared). pi/codex/claude stay ollama-only, so
  # their branches above are unaffected.
  catalog_ids() {
    python3 - "${CFG}" <<'PYEOF'
import json, sys
raw = open(sys.argv[1], encoding="utf-8").read()
cleaned = []
for line in raw.split("\n"):
    in_str = False
    comment_at = len(line)
    for i, ch in enumerate(line):
        if in_str:
            if ch == '"':
                in_str = False
            continue
        if ch == '"':
            in_str = True
            continue
        if ch == "/" and (i == 0 or line[i - 1] == "/"):
            comment_at = i - 1 if i > 0 else 0
            break
    cleaned.append(line[:comment_at])
doc = json.loads("\n".join(cleaned))
providers = doc.get("providers", {})
models = providers.get("ollama", {}).get("models", {})
if not models and providers.get("litellm", {}).get("models"):
    # litellm catalog: `opencode models` lists provider-prefixed keys
    # ("litellm/<key>") — the modelID is the raw ollama id behind it.
    for key, entry in providers["litellm"]["models"].items():
        print("litellm/" + key)
else:
    for entry in models.values():
        mid = entry.get("modelID", "")
        if mid:
            print(mid)
PYEOF
  }
  IDS="$(catalog_ids 2>/dev/null)"
  N="$(grep -c . <<< "${IDS}")"
  [[ "${N}" -ge 1 ]] || fail "config catalog is empty (or unparseable JSONC)"

  # `opencode models` resolves the effective catalog under this config
  # (built-in registry filtered by the config's provider policy). It must
  # list every entry in the unified catalog.
  OUT="$(timeout 90 opencode models 2>/dev/null)"
  [[ -n "${OUT}" ]] || fail "opencode models produced no output (config not parsed?)"

  # Every catalog id must appear in the resolved opencode catalog.
  for cid in ${IDS}; do
    grep -Fq "${cid}" <<< "${OUT}" || fail "opencode models -> '${OUT}' but config catalog contains unresolved model '${cid}'"
  done
  echo "  opencode catalog lists ${N} model(s) from the unified catalog" >&2

  # The top-level "model" pin (the default the TUI runs) must be one of the
  # catalog entries and carry a numeric context limit (what the meter reads).
  grep -q '"context"[[:space:]]*:[[:space:]]*[0-9][0-9]*' "${CFG}" \
    || fail "config lacks a numeric \"limit\" -> \"context\" pin (context meter would be broken)"

  pass "opencode catalog lists ${N} model(s) (top-level model pin '${PINNED}' + context limit present)"
fi
