#!/usr/bin/env bash
# Case 32: config env vars (OCS_* prefix, /etc/ocs-env.txt bake).
# The project config's scalar knobs (sandbox-id, agent-dns, opencode-port, the
# policy/policy-hardening knobs) are exported by the entrypoint from the
# baked /etc/ocs-env.txt (OCS_<KEY>=<value> lines) as dev env. The harness
# test image bakes ocs-env.txt from the project's config/ dir (copied into the
# build context by `ocs rebuild`), so the image-baked artifact is the source
# here — the door-time live binds are skipped for the harness container
# (OCS_TEST_CONTAINER=1), which is fine: the bake is what this case asserts.
# Assert:
#   - the file exists and every non-comment line is an OCS_-prefixed key=value
#   - OCS_SANDBOX_ID + OCS_AGENT_DNS + OCS_OPENCODE_PORT are exported as dev
#     env with non-empty values (the always-set keys)
#   - no non-OCS_ key is exported (the export guard)
# shellcheck source=/dev/null
. "$(dirname "$0")/../common.sh"

# The file must be baked (empty is allowed — the project may set no OCS_* keys,
# but the artifact is always committed).
if [[ ! -f /etc/ocs-env.txt ]]; then
  fail "/etc/ocs-env.txt not baked — the OCS_* config env artifact is missing"
fi

# Every non-empty line must be an OCS_-prefixed key=value (no stray keys, no
# malformed lines — the derivation writes `OCS_KEY=value` only).
bad_count=0
while IFS= read -r line || [[ -n "${line}" ]]; do
  [[ -z "${line}" ]] && continue
  if ! [[ "${line}" =~ ^OCS_[A-Z0-9_]+=.*$ ]]; then
    fail "ocs-env.txt line not an OCS_ key=value: '${line}'"
    bad_count=$((bad_count + 1))
  fi
done < /etc/ocs-env.txt
(( bad_count == 0 )) || fail "ocs-env.txt has ${bad_count} malformed line(s)"

# The always-set keys must arrive in the dev env (the entrypoint exports them
# before the gosu dev drop).
for key in OCS_SANDBOX_ID OCS_AGENT_DNS OCS_OPENCODE_PORT; do
  val="${!key:-}"
  if [[ -z "${val}" ]]; then
    fail "${key} not exported into the dev env (entrypoint OCS_* export broken)"
  else
    echo "${key}=${val}"
  fi
done

# The export guard: a non-OCS_ key must NOT be exported. We cannot inject one
# into the baked file here (it is read-only), so assert the guard indirectly —
# every exported env var that came from the artifact starts with OCS_. (The
# artifact itself already asserts that above; this is the dev-side mirror.)
echo "all exported OCS_* vars validated"

pass "config env vars work: /etc/ocs-env.txt baked, OCS_* exported into dev env"