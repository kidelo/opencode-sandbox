#!/bin/bash
set -euo pipefail

# ---------------------------------------------------------------------------
# Read-only rootfs + tmpfs note. Every door runs with `--read-only` plus a sized
# tmpfs map (see build_run_flags in bin/shared), so the overlay image is
# immutable at runtime and temp/home writes are memory-bounded. The bounding
# capability set is deliberately {NET_ADMIN,SETUID,SETGID,DAC_OVERRIDE} —
# NO CAP_CHOWN (DAC_OVERRIDE exists for squid's daemon startup, see
# compute_cap_flags in bin/shared) — and Docker's --tmpfs has no uid/gid
# option, so this entrypoint chowns nothing.
# The dirs the unprivileged users write are mounted mode=1777 (sticky
# world-writable): dev creates its own ~/.cache|.config and ~/.local/state; the
# opencode state bind at ~/.local/share/opencode stays untouched (never recurse
# a chown into ~/.local — that path can sit over host files). squid needs no
# proxy-owned dir: docker/squid.conf uses `pid_filename none`.
# ---------------------------------------------------------------------------

# --- Egress audit (opt-in, `egress-audit: on`) -------------------------------
# When active, squid runs with a config copied into the /run tmpfs with the
# access_log redirected to /run/squid-access.log (bounded by the 64m /run
# tmpfs, so the log cannot exhaust disk and disappears with the container).
# The rootfs is read-only, so we cannot sed the baked config in place; the /run
# copy is the only viable path. The copy is world-readable 0644: any user may
# read the log, but it only contains URLs the proxy forwarded, which are
# already on the whitelisted domains the agent was allowed to hit.
# ---------------------------------------------------------------------------
_SQUID_CONF=/etc/squid/squid.conf
_EGRESS_AUDIT="$(tr -d '[:space:]' < /etc/egress-audit 2>/dev/null || echo off)"
if [[ "${_EGRESS_AUDIT}" == "on" ]]; then
  _SQUID_CONF=/run/squid.conf
  cp /etc/squid/squid.conf "${_SQUID_CONF}"
  chmod 0644 "${_SQUID_CONF}"
  sed -i 's|^access_log none|access_log /run/squid-access.log squid|' "${_SQUID_CONF}"
  echo ">> egress-audit ON (squid -> /run/squid-access.log, bounded by /run tmpfs)"
else
  echo ">> egress-audit OFF (default)"
fi

# ---------------------------------------------------------------------------
# Proxy: start squid ONLY when outbound domains are whitelisted. With an empty
# http-domain-whitelist there is no external server the agent needs to reach,
# so we skip squid entirely (no squid process, no proxy env); the firewall
# below still default-denies all other egress. Note: the SETUID/SETGID caps are
# granted UNCONDITIONALLY by the host (see compute_cap_flags in bin/shared)
# because every door drops root -> dev via gosu, which needs them regardless of
# whether squid runs.
# ---------------------------------------------------------------------------
if [[ -s /etc/squid/squid-whitelist.txt ]]; then
  echo ">> starting squid proxy (squid startup messages below are expected)"
  # NOTE: the config path is a POSITIONAL argument to squid — `squid -c FILE`
  # is an unrecognized-option FATAL. squid daemonizes (no -N), then the
  # readiness curl below waits for it.
  squid "${_SQUID_CONF}"
  timeout 30 bash -c 'until curl --silent --output /dev/null --max-time 1 http://127.0.0.1:3128; do sleep 0.2; done'
  echo ">> squid is ready"
else
  echo ">> no http-domain-whitelist -> skipping squid proxy (firewall-only egress)"
fi

# ---------------------------------------------------------------------------
# Firewall: default-deny outbound traffic. Allow only what is required:
# - loopback traffic (OpenCode -> local squid)
# - established/related packets
# - squid process (proxy user) DNS + HTTP/HTTPS to the internet
# - host TCP ports listed in /etc/host-ports.txt
# ---------------------------------------------------------------------------
echo ">> configuring firewall"
# Flush existing OUTPUT rules to avoid duplicates on container restart
iptables  -F OUTPUT
ip6tables -F OUTPUT
# Note: ip6tables is run unconditionally. On kernels without IPv6 support this will
# fail and abort startup. We accept this risk to keep the setup simple.

# Default-deny outbound for both IPv4 and IPv6
iptables  -P OUTPUT DROP
ip6tables -P OUTPUT DROP

# ---------------------------------------------------------------------------
# DNS-tunnel mitigation: the AGENT (dev uid) must not be able to use Docker's
# built-in resolver (127.0.0.11:53) as an exfil/C2 channel (DNS-tunnelling).
#
# Mechanism (verified in this project — see moby/moby#40515):
#   Filter-table `-m owner --uid-owner <dev>` does NOT match DNS packets to
#   127.0.0.11; the socket-owner context for that path is dockerd's resolver
#   socket, not the sending agent's socket. So a filter-table DROP rule is
#   useless here even when placed before `-o lo ACCEPT`.
#   The nat-table, on the other hand, IS traversed for 127.0.0.11 traffic
#   (Docker's own DOCKER_OUTPUT DNAT lives there), and its `-m owner` match
#   DOES match the sending socket's uid. So we install our drop-equivalent
#   in the nat table at the position where Docker already operates.
#
# We use "DNAT to 127.0.0.1:1" (UDP+TCP, v4) as the drop-equivalent: for the
# agent's uid, all :53 egress to 127.0.0.11 is redirected to a dead local
# socket — effectively a black-hole (no listener, no error visible to the
# sender beyond timeout). The rule is scoped to the dev uid, so squid
# (proxy uid) keeps its resolver access for whitelisted domains. IPv6 :53
# (rarely used by the embedded resolver) is covered by the filter-table rules
# below as a defence-in-depth belt.
# Disabled by 'agent-dns: allow' in the project config (needed ONLY when an
# endpoint is a hostname, e.g. the model baseURL).
# ---------------------------------------------------------------------------
AGENT_DNS="$(tr -d '[:space:]' < /etc/agent-dns 2>/dev/null || echo deny)"
if [[ "${AGENT_DNS}" != "allow" ]]; then
  DEV_UID="$(id -u dev)"
  # Primary: nat-table, insert at the FRONT so we intercept before Docker's
  # DOCKER_OUTPUT DNAT. Scoped to dev uid only. (Use DNAT-to-dead because
  # iptables v1.8.9's nft backend refuses DROP in the nat table.)
  iptables   -t nat -I OUTPUT 1 -d 127.0.0.11 -p udp --dport 53 -m owner --uid-owner "${DEV_UID}" -j DNAT --to-destination 127.0.0.1:1
  iptables   -t nat -I OUTPUT 2 -d 127.0.0.11 -p tcp --dport 53 -m owner --uid-owner "${DEV_UID}" -j DNAT --to-destination 127.0.0.1:1
  # IPv6 — Docker's embedded DNS is IPv4-only (127.0.0.11), but cover ::1
  # as defence-in-depth.
  ip6tables  -t nat -I OUTPUT 1 -d ::1 -p udp --dport 53 -m owner --uid-owner "${DEV_UID}" -j DNAT --to-destination ::1%lo:1 2>/dev/null || true
  ip6tables  -t nat -I OUTPUT 2 -d ::1 -p tcp --dport 53 -m owner --uid-owner "${DEV_UID}" -j DNAT --to-destination ::1%lo:1 2>/dev/null || true
  # Secondary (defence-in-depth, harmless if the nat rule already catches it):
  iptables   -A OUTPUT -m owner --uid-owner "${DEV_UID}" -p udp --dport 53 -j DROP
  iptables   -A OUTPUT -m owner --uid-owner "${DEV_UID}" -p tcp --dport 53 -j DROP
  ip6tables  -A OUTPUT -m owner --uid-owner "${DEV_UID}" -p udp --dport 53 -j DROP
  ip6tables  -A OUTPUT -m owner --uid-owner "${DEV_UID}" -p tcp --dport 53 -j DROP
  echo ">> agent-DNS tunnel BLOCKED (dev uid ${DEV_UID} :53 to 127.0.0.11 black-holed via nat-table; filter-table DROP as backup)"
else
  echo ">> agent-DNS tunnel OPEN (agent-dns: allow — explicit config choice)"
fi

# ---------------------------------------------------------------------------
# QUIC / DoT / DoH hardening (defence-in-depth, applied UNCONDITIONALLY).
# The dev uid has no legitimate QUIC (HTTP/3 over UDP:443), DNS-over-TLS
# (UDP/TCP:853) or DNS-over-HTTPS (TCP:8853) need. These are the classic
# "slips past a TCP:443-only allowlist" exfil channels — an explicit per-UID
# DROP here makes the intent visible in `iptables -S` and survives even if a
# future config accidentally adds a broad ACCEPT. Squid's proxy uid is the
# only dev-facing egress and it uses plain TCP:443, so it is unaffected.
# Independent of the agent-dns gate above (works in both modes).
# ---------------------------------------------------------------------------
_DEV_UID="$(id -u dev)"
for _dport in 443 853; do
  iptables   -A OUTPUT -m owner --uid-owner "${_DEV_UID}" -p udp --dport "${_dport}" -j DROP
  ip6tables   -A OUTPUT -m owner --uid-owner "${_DEV_UID}" -p udp --dport "${_dport}" -j DROP 2>/dev/null || true
done
for _dport in 853 8853; do
  iptables   -A OUTPUT -m owner --uid-owner "${_DEV_UID}" -p tcp --dport "${_dport}" -j DROP
  ip6tables   -A OUTPUT -m owner --uid-owner "${_DEV_UID}" -p tcp --dport "${_dport}" -j DROP 2>/dev/null || true
done
echo ">> QUIC/DoT/DoH BLOCKED for dev uid ${_DEV_UID} (udp:443,udp:853,tcp:853,tcp:8853 — no QUIC/DNS-over-TLS/DNS-over-HTTPS exfil)"

# Allow loopback (needed for proxy connections to squid on 127.0.0.1:3128)
iptables  -A OUTPUT -o lo -j ACCEPT
ip6tables -A OUTPUT -o lo -j ACCEPT
# Allow packets that belong to already established connections
iptables  -A OUTPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
ip6tables -A OUTPUT -m state --state ESTABLISHED,RELATED -j ACCEPT

# Allow squid process DNS lookups
iptables  -A OUTPUT -m owner --uid-owner proxy -p udp --dport 53 -j ACCEPT
iptables  -A OUTPUT -m owner --uid-owner proxy -p tcp --dport 53 -j ACCEPT
ip6tables -A OUTPUT -m owner --uid-owner proxy -p udp --dport 53 -j ACCEPT
ip6tables -A OUTPUT -m owner --uid-owner proxy -p tcp --dport 53 -j ACCEPT
# Allow squid process outbound HTTP / HTTPS
iptables  -A OUTPUT -m owner --uid-owner proxy -p tcp --dport 80  -j ACCEPT
iptables  -A OUTPUT -m owner --uid-owner proxy -p tcp --dport 443 -j ACCEPT
ip6tables -A OUTPUT -m owner --uid-owner proxy -p tcp --dport 80  -j ACCEPT
ip6tables -A OUTPUT -m owner --uid-owner proxy -p tcp --dport 443 -j ACCEPT

# Allow host TCP ports (databases etc.) — one port number per line in /etc/host-ports.txt.
# Rules target a CONCRETE IP (docker.host resolves to the host gateway) so the
# entrypoint never depends on iptables' own hostname resolution. If docker.host
# is not resolvable in this container (e.g. a helper container started without
# --add-host=docker.host), skip the host-port rules entirely instead of letting
# set -e abort startup.
HOST_IP=$(getent hosts docker.host 2>/dev/null | awk '$1 ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ {print $1; exit}' || true)
if [[ -n "${HOST_IP:-}" ]]; then
  while IFS= read -r port || [[ -n "${port:-}" ]]; do
    iptables -A OUTPUT -d "${HOST_IP}" -p tcp --dport "${port}" -j ACCEPT
  done < /etc/host-ports.txt
fi

# Allow intranet ip:port endpoints (bypass the proxy) — one ip:port per line in /etc/intranet-endpoints.txt
INTRANET_IPS=()
while IFS= read -r endpoint || [[ -n "${endpoint:-}" ]]; do
  [[ -z "${endpoint}" ]] && continue
  iptables -A OUTPUT -d "${endpoint%%:*}" -p tcp --dport "${endpoint##*:}" -j ACCEPT
  INTRANET_IPS+=("${endpoint%%:*}")
done < /etc/intranet-endpoints.txt

# Hostname endpoint pins (`hostname=ipv4`, one per line in
# /etc/endpoint-pins.txt — the intranet-endpoints hostnames + the model
# endpoint, resolved HOST-SIDE at derivation, empty when every host is an
# IPv4 literal). NOT baked into the image (the pin files carry host-resolved
# IPs that can change) — they arrive via the door-time ro-bind of the freshly
# derived artifacts; absent = no hostnames (clean skip below). The door pins
# them via --add-host into this container's /etc/hosts (Docker REGENERATES
# /etc/hosts at every container start, so a changed host IP is picked up on
# the next start; host-side resolution, IPv4 only — see bin/shared
# resolve_host_ipv4); the firewall rule already targets the resolved IP via
# the intranet-endpoints entry. What remains for the proxy: the hostnames
# must be in no_proxy/NO_PROXY so HTTP clients (codex reqwest, opencode
# fetch, claude, pi) talk DIRECTLY to the endpoint instead of routing the
# hostname through squid (whose priv_dst ACL would deny a private-IP
# destination anyway).
EP_HOSTS=()
if [[ -s /etc/endpoint-pins.txt ]]; then
  while IFS='=' read -r ep_host ep_ip || [[ -n "${ep_host:-}" ]]; do
    [[ -z "${ep_host:-}" || -z "${ep_ip:-}" ]] && continue
    EP_HOSTS+=("${ep_host}")
  done < /etc/endpoint-pins.txt
fi

# Hostname model-endpoint pins (`hostname=ipv4`, one per line in
# /etc/model-endpoint.txt — empty when the model baseURL host is an IPv4
# literal). Same mechanism as the endpoint pins above (not baked; ro-bound
# live by the door, absent = clean skip).
MODEL_EP_HOSTS=()
if [[ -s /etc/model-endpoint.txt ]]; then
  while IFS='=' read -r me_host me_ip || [[ -n "${me_host:-}" ]]; do
    [[ -z "${me_host:-}" || -z "${me_ip:-}" ]] && continue
    MODEL_EP_HOSTS+=("${me_host}")
  done < /etc/model-endpoint.txt
fi

# ---------------------------------------------------------------------------
# Environment: route outbound traffic through squid — only when squid is
# active (a non-empty whitelist). When it is not active, no_proxy is left
# unset so client tools talk directly (and only the firewall decides egress).
# ---------------------------------------------------------------------------
if [[ -s /etc/squid/squid-whitelist.txt ]]; then
  export http_proxy="http://127.0.0.1:3128"
  export https_proxy="http://127.0.0.1:3128"
  export HTTP_PROXY="http://127.0.0.1:3128"
  export HTTPS_PROXY="http://127.0.0.1:3128"
  _no_proxy_hosts="localhost,127.0.0.1,docker.host"
  [[ -n "${HOST_IP}" ]] && _no_proxy_hosts="${_no_proxy_hosts},${HOST_IP}"
  for _ip in ${INTRANET_IPS[@]+"${INTRANET_IPS[@]}"}; do
    _no_proxy_hosts="${_no_proxy_hosts},${_ip}"
  done
  for _h in ${EP_HOSTS[@]+"${EP_HOSTS[@]}"} ${MODEL_EP_HOSTS[@]+"${MODEL_EP_HOSTS[@]}"}; do
    _no_proxy_hosts="${_no_proxy_hosts},${_h}"
  done
  export no_proxy="${_no_proxy_hosts}"
  export NO_PROXY="${_no_proxy_hosts}"
fi

# ---------------------------------------------------------------------------
# Landlock (opt-in, `landlock: on`): kernel-enforced write boundary on top of
# the other layers (caps drop, ro rootfs, ro mount overlays, seccomp).
# Defence-in-depth: if a capability leak grants write to a ro path, Landlock
# still denies it. Opt-in; skipped silently on kernels without Landlock.
# Must run BEFORE `gosu dev` — it only restricts the current process tree.
# A machine-readable marker (/run/.landlock-<state>) is left for the test
# suite; state is one of {applied, skipped, off, failed}.
# ---------------------------------------------------------------------------
_LANDLOCK="$(tr -d '[:space:]' < /etc/landlock 2>/dev/null || echo off)"
if [[ "${_LANDLOCK}" == "on" ]]; then
  _LL_OUT="$(LL_RW_PATHS="/workspace:/home/dev:/tmp:/run:/var/tmp" python3 /opt/ocs/landlock.py 2>&1 || true)"
  # surface the helper's log
  printf '%s\n' "${_LL_OUT}"
  _LL_STATE="$(printf '%s' "${_LL_OUT}" | grep -oE 'LL_STATE=[a-z]+' | head -n1 | cut -d= -f2 || true)"
  case "${_LL_STATE}" in
    applied)  : > /run/.landlock-applied;  echo ">> landlock marker: /run/.landlock-applied" ;;
    skipped)  : > /run/.landlock-skipped; echo ">> landlock marker: /run/.landlock-skipped (kernel lacks Landlock)" ;;
    *)        : > /run/.landlock-failed;  echo "!! landlock marker: /run/.landlock-failed" ;;
  esac
else
  : > /run/.landlock-off 2>/dev/null || true
  echo ">> landlock OFF (default); marker: /run/.landlock-off"
fi

# ---------------------------------------------------------------------------
# Git hook neutralization (H1) — entrypoint half. The other half is the
# `RUN git config --system core.hooksPath /dev/null` baked into each profile
# (Dockerfile.opencode-minimal/.opencode-full/.test) — the image's /etc/gitconfig already sets
# the in-container hook path to a null sink, so any in-container `git commit`
# by the agent is a no-op for hook firing. What remains for the entrypoint:
# (a) a belt-and-braces re-assert in case the bake is removed (best-effort,
#     silently skipped on a read-only /etc), and (b) a note that the HOST-
#     SIDE hooks are unaffected (different scope, different fs).
# ---------------------------------------------------------------------------
if command -v git >/dev/null 2>&1; then
  # Best-effort (ro rootfs may make this a no-op — the profile bake is the
  # real enforcement).
  if git config --system core.hooksPath >/dev/null 2>&1; then
    echo ">> git hooks neutralized (system core.hooksPath=$(git config --system --get core.hooksPath))"
  else
    echo ">> git hooks neutralization (baked); host-side hooks unaffected either way"
  fi
else
  echo ">> git hooks neutralization SKIPPED (no git binary in this profile)"
fi

# ---------------------------------------------------------------------------
# OpenCode credentials — opencode door only.
# The pi door (a separate engine with no web server / basic-auth password) has
# no /opencode-password, so this block is skipped for it. The `: OPENCODE_PORT`
# export below stays unconditional — harmless for pi.
# ---------------------------------------------------------------------------
if [[ -f /opencode-password ]]; then
  OPENCODE_SERVER_PASSWORD="$(cat /opencode-password)"
  export OPENCODE_SERVER_PASSWORD
  # OpenCode 2 auth is role-split: the SERVER reads OPENCODE_SERVER_PASSWORD
  # (above); a CLIENT that connects with --server presents its password via
  # OPENCODE_PASSWORD. Export both so in-container client commands (e.g. an
  # opencode TUI attached to this server via --server) authenticate.
  OPENCODE_PASSWORD="${OPENCODE_SERVER_PASSWORD}"
  export OPENCODE_PASSWORD
fi
: "${OPENCODE_PORT:=4096}"
export OPENCODE_PORT

# ---------------------------------------------------------------------------
# pi-agent seeding (pi one-shot door).
# The pi CLI + its managed tree (node_modules, models.json, settings.json) are
# baked into the image at /opt/ocs/pi-agent (build time — the container has no
# internet, so this is the only way to get pi's offline model resolution). Seed
# them into the workspace's persistent pi-agent dir (the single rw dir) and
# export PI_CODING_AGENT_DIR so the `pi` CLI resolves its settings/node_modules
# from there. models.json points the ollama provider at the intranet endpoint;
# pi is local ollama only — no auth/login. Skipped when /opt/ocs/pi-agent is
# absent (the opencode minimal/full profiles never bake it), so opencode
# projects stay clean.
# ---------------------------------------------------------------------------
if [[ -d /opt/ocs/pi-agent ]]; then
  # Seed the pi-agent tree (models.json, settings.json, node_modules) into the
  # workspace's persistent pi-agent dir (the single rw dir) — the container has
  # no internet, so the baked image is the only source. First-run-only: if a
  # dev-owned pi-agent already exists, skip it (the user owns the files after
  # the first run — e.g. to edit pi-agent/lsp.json to add servers). A root-owned
  # leftover (from a pre-fix entrypoint that seeded as root) is cleared and
  # reseeded. Seeding runs AS dev (NOT root): the cap set has no CAP_CHOWN, so
  # a root-side `cp -a` (preserve ownership) + `chown -R` fails EPERM; dev
  # creates the tree dev-owned directly.
  _pi_seed="${WORKSPACE_DIR}/pi-agent"
  _pi_owner="$(stat -c %u "${_pi_seed}" 2>/dev/null || echo -1)"
  if [[ "${_pi_owner}" != "$(id -u dev)" ]]; then
    # Not seeded yet, or a root-owned leftover — clear and reseed. (root may
    # rm a root-owned dir even without CAP_CHOWN; the workspace is a rw bind.)
    rm -rf "${_pi_seed}"
    # SC2016: single quotes are intentional — WORKSPACE_DIR expands in the dev
    # user's shell, not root's.
    # shellcheck disable=SC2016
    gosu dev bash -c 'mkdir -p "$WORKSPACE_DIR/pi-agent" && cp -a /opt/ocs/pi-agent/. "$WORKSPACE_DIR/pi-agent/"'
  fi
  # models.json is DERIVED, not user-owned: it is baked from the project's
  # unified model catalog (config/opencode.jsonc) at build time, so it must
  # always match the image bake — a stale workspace copy (from an older
  # catalog) would shadow the new model set. Refresh it on EVERY door run
  # (the rest of the tree — lsp.json, sessions, settings — stays user-owned).
  # dev-owned target, dev writes the file (no CAP_CHOWN needed).
  gosu dev cp -f /opt/ocs/pi-agent/models.json "${_pi_seed}/models.json"
  export PI_CODING_AGENT_DIR="${WORKSPACE_DIR}/pi-agent"
  # pi-lens (the built-in LSP + memory extension) auto-detects the language
  # server with zero config (its own global config lives in ~/.pi-lens/); it
  # does NOT read PI_AGENT_DIR for an lsp.json — the export is harmless.
  export PI_AGENT_DIR="${WORKSPACE_DIR}/pi-agent"
  # Make the baked pi CLI (installed to <agent-dir>/bin by the global npm
  # prefix) reachable on PATH for the pi door; harmless for the opencode door.
  export PATH="${PI_CODING_AGENT_DIR}/bin:${PATH}"
  echo ">> pi-agent seeded at ${PI_CODING_AGENT_DIR} (PI_CODING_AGENT_DIR exported for the pi door)"
fi

# ---------------------------------------------------------------------------
# codex engine seeding (codex one-shot door).
# The codex CLI + its config.toml + the derived model catalog (models.json,
# referenced via model_catalog_json in the config) are baked into the image at
# /opt/ocs/codex (build time — the container has no internet, so this is the
# only way to get codex's offline model resolution). The config.toml points
# the ollama-local provider at the intranet endpoint. codex reads its config
# from $CODEX_HOME/config.toml (the user-level config — project-scoped .codex
# cannot set provider keys). Seed $CODEX_HOME into the dev home and export
# CODEX_HOME so the codex CLI resolves config.toml from there.
#
# The door-time ro-binds mount the freshly derived artifacts over the IMAGE
# BAKE paths (/opt/ocs/codex/config.toml + /opt/ocs/codex/models.json — see
# build_run_flags), NOT over $CODEX_HOME. The entrypoint SEEDS both into
# $CODEX_HOME (fresh tmpfs on every door run) as dev-owned copies, so a
# catalog/base-url edit reaches codex without `ocs rebuild` AND codex's
# config service can write back into $CODEX_HOME/config.toml (it persists
# memory settings — use_memories/generate_memories — + trust settings there;
# a ro-bind on that path made those writes fail with "failed to store memory
# settings"). The image bake is the fallback for contexts that skip the binds
# (the ocs test harness containers). Skipped when
# /opt/ocs/codex/config.toml is absent (non-codex projects), so their
# start-up stays clean.
# ---------------------------------------------------------------------------
if [[ -f /opt/ocs/codex/config.toml ]]; then
  export CODEX_HOME="/home/dev/.codex"
  # $CODEX_HOME is on the /home/dev tmpfs — fresh (empty) on every door run,
  # and dev-owned (the entrypoint copies AS dev via gosu). No root-owned
  # bind-parent dir to fix up any more: the binds land on the /opt/ocs bake
  # paths, and the seed copies below create the dir dev-owned. codex's
  # in-process app-server writes inside $CODEX_HOME (socket + state +
  # config.toml write-back), so everything there must be dev-writable.
  # shellcheck disable=SC2016
  gosu dev bash -c 'mkdir -p "$CODEX_HOME" && cp -f /opt/ocs/codex/config.toml "$CODEX_HOME/config.toml"'
  # The derived model catalog — codex's model_catalog_json points at
  # $CODEX_HOME/models.json; seed it too (inert empty stub on non-codex
  # test images; the real derived catalog on codex projects).
  if [[ -f /opt/ocs/codex/models.json ]]; then
    # shellcheck disable=SC2016
    gosu dev bash -c 'cp -f /opt/ocs/codex/models.json "$CODEX_HOME/models.json"'
  fi
  # Make the baked codex CLI (installed to /opt/ocs/codex/bin) reachable on
  # PATH for the codex door; harmless for other doors.
  export PATH="/opt/ocs/codex/bin:${PATH}"
  echo ">> codex config seeded at ${CODEX_HOME}/config.toml (CODEX_HOME exported for the codex door)"
fi

# ---------------------------------------------------------------------------
# claude engine env (claude one-shot door).
# Claude Code is configured ENTIRELY by env vars — there is no per-project
# image bake. The door-time ro-bind mounts the committed claude-base-url
# artifact at /etc/claude-base-url (see build_run_flags); the entrypoint reads
# it and exports ANTHROPIC_BASE_URL (the intranet ollama endpoint, WITHOUT a
# /v1 suffix — Claude Code appends /v1/messages itself), ANTHROPIC_AUTH_TOKEN
# (a fixed placeholder — ollama needs no real auth), and ANTHROPIC_API_KEY
# (emptied so Claude Code does not fall back to a real Anthropic key). Skipped
# when /etc/claude-base-url is absent (non-claude projects), so their start-up
# stays clean.
# ---------------------------------------------------------------------------
if [[ -f /etc/claude-base-url ]]; then
  _claude_base_url="$(cat /etc/claude-base-url 2>/dev/null || true)"
  if [[ -n "${_claude_base_url}" ]]; then
    export ANTHROPIC_BASE_URL="${_claude_base_url}"
    export ANTHROPIC_AUTH_TOKEN="ollama"
    export ANTHROPIC_API_KEY=""
    # Model aliases — claude is env-only and has no config file. Without these
    # it requests Anthropic model names (claude-opus-5-5 / -sonnet / -haiku)
    # that the ollama endpoint does not serve ("There's an issue with the
    # selected model"; verified live against ollama 0.40.21). Point ALL THREE
    # aliases (opus/sonnet/haiku) + the background small-model requests at the
    # catalog model id so every request resolves against the intranet ollama.
    # CLAUDE_CODE_MAX_CONTEXT_TOKENS keeps claude from assuming a huge context
    # and truncating/looping against the catalog's 64k+ window. The id comes
    # from the door-time derived /etc/claude-model artifact (ro-bind; the image
    # bake is the fallback for the test harness). Empty artifact (should not
    # happen — derive/rebuild always write it) => skip the exports silently so
    # a mis-shipped image still starts.
    if [[ -f /etc/claude-model ]]; then
      _claude_model="$(cat /etc/claude-model 2>/dev/null || true)"
      if [[ -n "${_claude_model}" ]]; then
        export ANTHROPIC_DEFAULT_OPUS_MODEL="${_claude_model}"
        export ANTHROPIC_DEFAULT_SONNET_MODEL="${_claude_model}"
        export ANTHROPIC_DEFAULT_HAIKU_MODEL="${_claude_model}"
        export CLAUDE_CODE_MAX_CONTEXT_TOKENS=64000
        echo ">> claude model aliases exported (ANTHROPIC_DEFAULT_*_MODEL=${_claude_model})"
      fi
    fi
    # Make the baked claude CLI (installed to /opt/ocs/claude/bin by the base)
    # reachable on PATH for the claude door; harmless for other doors. The
    # marker file only exists for claude projects, so this never runs on
    # non-claude engines.
    export PATH="/opt/ocs/claude/bin:${PATH}"
    echo ">> claude engine env exported (ANTHROPIC_BASE_URL=${ANTHROPIC_BASE_URL})"
  fi
fi

# ---------------------------------------------------------------------------
# Config env vars (`OCS_*`) — exported from /etc/ocs-env.txt (`key=value`
# per line; empty when the project sets none). The artifact is derived from
# config/opencode-sandbox-config.yaml at every door/rebuild and ro-bound
# over the image bake, so a config edit reaches the container on the next
# door run. Exported here (before the `gosu dev` drop) so every door —
# opencode/pi/codex/claude — sees them.
# ---------------------------------------------------------------------------
if [[ -s /etc/ocs-env.txt ]]; then
  while IFS='=' read -r ocs_key ocs_val || [[ -n "${ocs_key:-}" ]]; do
    [[ -z "${ocs_key:-}" ]] && continue
    # Only OCS_-prefixed names are exported — the artifact is project-owned
    # policy, never a channel for arbitrary env injection.
    case "${ocs_key}" in
      OCS_*) export "${ocs_key}=${ocs_val}" ;;
      *) echo ">> ocs-env: skipped non-OCS_ entry '${ocs_key}'" >&2 ;;
    esac
  done < /etc/ocs-env.txt
  echo ">> config env vars exported from /etc/ocs-env.txt (OCS_*)"
fi

# ---------------------------------------------------------------------------
# Dynamic Context Pruning (DCP) config dir (`full` profiles only). The baked
# opencode-dcp plugin reads its own config from $OPENCODE_CONFIG_DIR/dcp.jsonc
# (jsonc over a .json fallback; it defaults to $XDG_CONFIG_HOME/opencode/
# dcp.jsonc or $HOME/.config/opencode/dcp.jsonc when the var is unset). Export
# it BEFORE the `gosu dev` drop below so the plugin — which runs as the dev
# user — resolves the path (the var is not a config knob, it is the engine's
# own config-dir, so it is NOT written to /etc/ocs-env.txt). Harmless on other
# doors (the var simply never resolves a dcp.jsonc there).
# ---------------------------------------------------------------------------
export OPENCODE_CONFIG_DIR="${OPENCODE_CONFIG_DIR:-/etc/opencode}"
echo ">> DCP config dir exported (OPENCODE_CONFIG_DIR=${OPENCODE_CONFIG_DIR})"

# ---------------------------------------------------------------------------
# `insecure-tls:` knob (opt-in, default off) — trust ALL TLS certificates.
# When OCS_INSECURE_TLS=on, Node's TLS layer stops rejecting untrusted chains
# (self-signed / internal-CA model endpoints, e.g. a self-signed LiteLLM
# proxy). The env var is read by Node (undici fetch — the LiteLLM plugin's
# transport — and any other Node TLS client) and inherited by every door
# process via the gosu dev drop below. SECURITY: this removes the cert
# validation for EVERY Node connection in the container — a deliberate
# opt-in for trusted private networks, not a default.
# ---------------------------------------------------------------------------
if [[ "${OCS_INSECURE_TLS:-off}" == "on" ]]; then
  export NODE_TLS_REJECT_UNAUTHORIZED=0
  echo ">> insecure-tls: on — NODE_TLS_REJECT_UNAUTHORIZED=0 (all TLS cert validation disabled)"
fi

# ---------------------------------------------------------------------------
# LiteLLM proxy baseURL (Python litellm client — full profiles only).
# The door-time derivation (derive_door_config in bin/shared) ro-binds the
# project's providers.litellm.settings.baseURL at /etc/litellm-base-url
# (empty when the project has no litellm provider — standard variant).
# Export it as LITELLM_PROXY_API_BASE so `from litellm import completion,
# embedding` with model="litellm_proxy/<id>" finds the proxy without
# hard-coding the endpoint in user scripts. The API key is NOT exported
# here: it arrives on the env-passthrough channel as LITELLM_PROXY_API_KEY
# (`ocs init -c litellm` injects the passthrough from the host
# LITELLM_API_KEY). Skipped silently when the artifact is absent/empty.
# ---------------------------------------------------------------------------
if [[ -s /etc/litellm-base-url ]]; then
  _litellm_base_url="$(cat /etc/litellm-base-url 2>/dev/null || true)"
  case "${_litellm_base_url}" in
    http://*|https://*)
      export LITELLM_PROXY_API_BASE="${_litellm_base_url}"
      echo ">> LiteLLM proxy base exported (LITELLM_PROXY_API_BASE=${LITELLM_PROXY_API_BASE})"
      ;;
  esac
fi

# ---------------------------------------------------------------------------
# Start OpenCode as the dev user (gosu drops root, env is inherited).
# - OPCODE_CMD set: run that command (used by ocs-interactive / ocs-run, which
#   pin the model themselves), e.g. OPCODE_CMD='opencode' for the interactive TUI.
# - OPCODE_CMD unset: default to the web server (ocs-start-container).
# ---------------------------------------------------------------------------
echo ">> start opencode"
# SC2016: single quotes are intentional — expressions must expand in the dev user's shell, not root's
# shellcheck disable=SC2016
exec gosu dev bash -c '
  : "${WORKSPACE_DIR:?WORKSPACE_DIR is not set — was the container built without the WORKSPACE_DIR build arg?}"
  cd "${WORKSPACE_DIR}"
  if [[ -n "${OPCODE_CMD:-}" ]]; then
    eval "${OPCODE_CMD}"
  else
    # OpenCode 2 dropped the web/attach subcommands and the --mdns flag;
    # serve is the foreground server (API and web UI). --hostname 0.0.0.0
    # gives host reachability (what the old --mdns provided via its
    # bind side-effect). OPENCODE_SERVER_PASSWORD (seeded above) still
    # gates the server with HTTP basic auth.
    exec /usr/local/bin/opencode serve --hostname 0.0.0.0 --port "${OPENCODE_PORT:-4096}"
  fi
'
