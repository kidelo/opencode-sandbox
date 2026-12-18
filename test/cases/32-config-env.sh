#!/usr/bin/env bash
# Case 32: config env vars (OCS_* prefix, /etc/ocs-env.txt bake).
# The project config's scalar knobs (sandbox-id, agent-dns, opencode-port, the
# policy/hardening knobs) are derived host-side into the ocs-env.txt artifact,
# baked into the image (Dockerfile.test COPYs it to /etc/ocs-env.txt) and
# exported by the entrypoint (OCS_*-only guard) before the gosu dev drop.
# The harness test image bakes ocs-env.txt from the project's config/ dir
# (copied into the build context by `ocs rebuild`), so the image-baked
# artifact is the source here — the door-time live binds are skipped for the
# harness container (OCS_TEST_CONTAINER=1), which is fine: the bake is what
# this case asserts.
# NOTE: docker exec does NOT inherit the entrypoint's exported env (it lives
# only in PID 1's environ, unreadable by dev), so the export itself is not
# observable from here. Instead the harness forwards the host-side derivation
# values as OCS_TEST_* env (the established POLICY_* pattern) and this case
# asserts the BAKED artifact carries exactly those values — a mismatch means
# the image bake drifted from the host derivation. The entrypoint's export
# block reads this same artifact (its input is asserted here in full).
# Assert:
#   - the file exists and every non-comment line is an OCS_-prefixed key=value
#   - the always-set keys (OCS_SANDBOX_ID, OCS_AGENT_DNS, OCS_OPENCODE_PORT)
#     carry the harness-forwarded host-side values (derivation <-> bake sync)
#   - no non-OCS_ key is in the artifact (the export guard's input contract)
# shellcheck source=/dev/null
. "$(dirname "$0")/../common.sh"

# The file must be baked (empty is allowed — the project may set no OCS_* keys,
# but the artifact is always committed).
if [[ ! -f /etc/ocs-env.txt ]]; then
  fail "/etc/ocs-env.txt not baked — the OCS_* config env artifact is missing"
fi

# Every non-empty line must be an OCS_-prefixed key=value (no stray keys, no
# malformed lines — the derivation writes `OCS_KEY=value` only). This is also
# the export guard's input contract: the entrypoint only exports OCS_* lines.
bad_count=0
while IFS= read -r line || [[ -n "${line}" ]]; do
  [[ -z "${line}" ]] && continue
  if ! [[ "${line}" =~ ^OCS_[A-Z0-9_]+=.*$ ]]; then
    fail "ocs-env.txt line not an OCS_ key=value: '${line}'"
    bad_count=$((bad_count + 1))
  fi
done < /etc/ocs-env.txt
(( bad_count == 0 )) || fail "ocs-env.txt has ${bad_count} malformed line(s)"

# Helper: read one OCS_<KEY> value from the baked artifact.
baked_value() {
  local key="$1"
  sed -n "s/^${key}=//p" /etc/ocs-env.txt | head -1
}

# The always-set keys must carry the harness-forwarded host-side values
# (derivation <-> bake sync — a mismatch means a stale image bake).
# OCS_INSECURE_TLS is always written (default off) and forwarded since the
# v24 harness — an empty host value means ocs-test predates the forwarding
# (the fail() below covers it); a mismatch means a stale image bake.
for pair in "OCS_SANDBOX_ID:${OCS_TEST_SANDBOX_ID:-}" "OCS_AGENT_DNS:${OCS_TEST_AGENT_DNS:-}" "OCS_OPENCODE_PORT:${OCS_TEST_OPENCODE_PORT:-}" "OCS_INSECURE_TLS:${OCS_TEST_INSECURE_TLS:-}"; do
  key="${pair%%:*}"
  want="${pair#*:}"
  if [[ -z "${want}" ]]; then
    fail "harness did not forward ${key} (OCS_TEST_* env missing — ocs-test too old?)"
  fi
  got="$(baked_value "${key}")"
  if [[ "${got}" != "${want}" ]]; then
    fail "${key} bake drift: baked '${got}' != host-derived '${want}'"
  fi
  echo "${key}=${got} (bake == host derivation)"
done

# The export guard's input contract: every line in the artifact is OCS_*
# (asserted above), so no non-OCS_ key can ever reach the dev env via the
# entrypoint's export.
echo "all baked OCS_* vars validated (export-guard input contract holds)"

pass "config env vars work: /etc/ocs-env.txt baked + matches host derivation (OCS_*)"