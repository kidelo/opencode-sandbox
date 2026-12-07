#!/usr/bin/env bash
# Case 31: the configured ollama connection is reachable AND the catalog
# model is actually served (all four engines).
#
# This is the regression the v0.22/v0.23 bugs exposed: a door could start,
# the agent could run, but the model it pinned was not the one the sandbox
# config / catalog resolved — or the endpoint was simply unreachable. The
# objective: PROVE from inside the container that
#   (1) the ollama endpoint from the engine's own config is reachable, and
#   (2) a model id from the catalog is actually served (a real completion).
#
# Engine sources of the endpoint + model (each engine's own source of truth,
# ro-bound at door time):
#   pi       — /opt/ocs/pi-agent/models.json (providers.ollama.baseUrl + models[0].id)
#   codex    — /home/dev/.codex/config.toml ([model_providers.ollama-local].base_url
#              + top-level model pin; the entrypoint seeds it from the
#              /opt/ocs/codex/config.toml image bake at door time)
#   claude   — /etc/claude-base-url (bare origin) + /etc/claude-model (catalog id)
#   opencode — /etc/opencode/opencode.jsonc (providers.ollama.settings.baseURL
#              + the first catalog model id)
#
# Reachability: TCP connect to host:port (common.sh tcp_connect).
# Model served: a real /v1/chat/completions completion for the catalog model
#   id (the ollama OpenAI-compat endpoint; pi/codex/claude all ride it or the
#   equivalent wire). The model id is taken from the engine's OWN resolved
#   source — never hardcoded — so the case fails if the config drifts.
#
# SKIPs when the endpoint is unreachable (the deterministic core cases still
# provide signal) — same policy as case 08.
set -u
# shellcheck source=/dev/null
. "$(dirname "$0")/../common.sh"

# --- Engine detection (same signal as case 08: the baked engine binary) -----
if [[ -x /opt/ocs/pi-agent/bin/pi ]]; then
  ENGINE="pi"
elif [[ -x /opt/ocs/codex/bin/codex ]]; then
  ENGINE="codex"
elif [[ -x /opt/ocs/claude/bin/claude ]]; then
  ENGINE="claude"
else
  ENGINE="opencode"
fi

base_url=""
model_id=""

# --- Resolve the endpoint + a catalog model id per engine -------------------
if [[ "${ENGINE}" == "pi" ]]; then
  PJ="/opt/ocs/pi-agent/models.json"
  if [[ -f "${PJ}" ]]; then
    base_url="$(python3 -c 'import json; print(json.load(open("'"${PJ}"'"))["providers"]["ollama"]["baseUrl"])' 2>/dev/null || true)"
    model_id="$(python3 -c 'import json; print(json.load(open("'"${PJ}"'"))["providers"]["ollama"]["models"][0]["id"])' 2>/dev/null || true)"
  fi
elif [[ "${ENGINE}" == "codex" ]]; then
  CC="/home/dev/.codex/config.toml"
  if [[ -f "${CC}" ]]; then
    base_url="$(python3 - "${CC}" <<'PY' 2>/dev/null || true
import re, sys
raw = open(sys.argv[1]).read()
m = re.search(r'\[model_providers\.ollama-local\].*?base_url\s*=\s*"([^"]+)"', raw, re.S)
if m:
    print(m.group(1))
PY
)"
    model_id="$(python3 - "${CC}" <<'PY' 2>/dev/null || true
import re, sys
raw = open(sys.argv[1]).read()
m = re.search(r'^model\s*=\s*"([^"]+)"', raw, re.M)
if m:
    print(m.group(1))
PY
)"
  fi
elif [[ "${ENGINE}" == "claude" ]]; then
  if [[ -f /etc/claude-base-url ]]; then
    base_url="$(cat /etc/claude-base-url 2>/dev/null || true)"
  fi
  if [[ -f /etc/claude-model ]]; then
    model_id="$(cat /etc/claude-model 2>/dev/null || true)"
  fi
else
  jsonc="/etc/opencode/opencode.jsonc"
  if [[ ! -f "${jsonc}" ]]; then
    jsonc="${WORKSPACE_DIR:-/workspace}/config/opencode.jsonc"
  fi
  if [[ -f "${jsonc}" ]]; then
    base_url="$(python3 - "${jsonc}" <<'PY' 2>/dev/null || true
import json, re, sys
raw = open(sys.argv[1]).read()
raw = re.sub(r'^\s*//.*$', '', raw, flags=re.M)
raw = re.sub(r'(?m),\s*([}\]])', r'\1', raw)
try:
    cfg = json.loads(raw)
    base = (cfg.get('providers', {}).get('ollama', {}).get('settings', {}).get('baseURL', '')
            or cfg.get('provider', {}).get('ollama', {}).get('options', {}).get('baseURL', ''))
    if base:
        print(base)
    models = cfg.get('providers', {}).get('ollama', {}).get('models', {})
    if models:
        first = next(iter(models.values()))
        mid = first.get('modelID') or first.get('id')
        if mid:
            print(mid)
except Exception:
    pass
PY
)"
    # The python block prints baseURL then modelID on separate lines.
    model_id="$(printf '%s\n' "${base_url}" | tail -n +2)"
    base_url="$(printf '%s\n' "${base_url}" | head -n 1)"
  fi
fi

if [[ -z "${base_url}" || -z "${model_id}" ]]; then
  # Two causes, both worth surfacing: (a) the engine's config artifact is
  # missing, (b) it exists but could not be parsed (the per-engine python
  # blocks above swallow parse errors — e.g. a JSONC line comment after a
  # value in the opencode catalog). Print which source was empty so the
  # SKIP hint points at the right file.
  echo "SKIP: could not resolve ollama endpoint/model for engine '${ENGINE}'"
  echo "      base_url='${base_url}' model_id='${model_id}' — check the engine's config"
  echo "      source exists AND parses (missing file or a JSON/TOML parse error both land here)"
  exit 0
fi

# Strip any trailing /v1 (the OpenAI-compat endpoint is reached without it on
# the bare origin; pi's baseUrl may carry /v1).
bare="${base_url%/}"
bare="${bare%/v1}"

host_port=""
ip=""
port=""
if [[ "${bare}" =~ ^https?://([0-9.]+):([0-9]+) ]]; then
  ip="${BASH_REMATCH[1]}"
  port="${BASH_REMATCH[2]}"
  host_port="${ip}:${port}"
fi

# (1) Reachability: TCP connect to the endpoint.
if ! tcp_connect "${ip}" "${port}" 6 >/dev/null 2>&1; then
  echo "SKIP: ollama endpoint ${bare} unreachable from container"
  echo "      add '${host_port}' to intranet-endpoints in config/opencode-sandbox-config.yaml and rebuild"
  exit 0
fi

# (2) The catalog model is actually served: a real completion via the ollama
# OpenAI-compat /v1/chat/completions endpoint. This proves the endpoint is
# not just TCP-open but serves the configured model id.
echo ">> probing ${bare}/v1/chat/completions for model '${model_id}'"
resp="$(timeout 90 bash -c "
  curl -s --max-time 80 -X POST '${bare}/v1/chat/completions' \
    -H 'Content-Type: application/json' \
    -d '{\"model\":\"${model_id}\",\"messages\":[{\"role\":\"user\",\"content\":\"Reply with exactly: PONG\"}],\"max_tokens\":50}'
" 2>/dev/null || true)"

if [[ -z "${resp}" ]]; then
  fail "ollama endpoint ${bare} reachable but returned NO completion for model '${model_id}' (curl produced no output)"
fi

# A served completion is a JSON body WITHOUT an "error" key and WITH
# choices[0].message present. Do NOT grep for the model id: ollama echoes
# the REQUESTED id inside its error body ("model 'x' not found"), so a
# substring check passes even when the model is NOT served (verified live
# against ollama 0.40.21 — exactly the drift this case must catch). Do NOT
# require choices[0].message.content non-empty either: reasoning models
# (Qwen4) may return an empty content with the text in .reasoning, or a
# contentless body under a tight max_tokens — "served" means the request
# completed, not that the prose is non-empty. jq ships in the test image
# (Dockerfile.test).
if ! printf '%s' "${resp}" | jq -e '.error == null and (.choices[0].message != null)' >/dev/null 2>&1; then
  fail "endpoint reachable but did NOT serve model '${model_id}' — no completion content (response: $(printf '%s' "${resp}" | head -c 200))"
fi

pass "ollama connection verified: endpoint ${bare} reachable AND catalog model '${model_id}' served a completion (engine: ${ENGINE})"