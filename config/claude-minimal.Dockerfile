# ==========================================================================
# claude-minimal.Dockerfile — precompiled lean claude base (ocs-claude-minimal).
#
# NOT a selectable profile (name does not match the Dockerfile.* glob).
# `ocs rebuild` builds it into the local image `ocs-claude-minimal` BEFORE a
# `claude-mini` profile build, so the expensive claude-specific parts (the
# Node.js toolchain + the claude CLI) are installed ONCE per host and reused by
# every claude-mini-profile project. (The endpoint config is env-based —
# ANTHROPIC_BASE_URL / ANTHROPIC_AUTH_TOKEN exported by the entrypoint from
# the per-project claude-base-url / claude-model state — so nothing engine-
# specific is baked per-project at all; the base stays fully host-shared.)
#
# Layers on ocs-base (config/base.Dockerfile — the NEUTRAL harness floor:
# apt base set, locales, dev user + dirs, git-hook neutralization, xdg-open
# stub, NO engine CLI). Everything common to both engines is inherited; this
# file adds ONLY the claude-specific layers: the prebuilt Node.js toolchain and
# the pinned claude CLI.
# The claude-full chain (`config/claude.Dockerfile`) is the counterpart: it
# rides on ocs-full (the full toolchain) instead of re-implementing it.
#
# DELIBERATELY INDEPENDENT of the opencode/pi/codex chains: claude needs NO
# other engine CLI, and ocs-base carries none — so neither does this base.
#
# Layers: python:3.13-slim-bookworm <- ocs-base <- ocs-claude-minimal
#          <- Dockerfile.claude-mini (per-project tail)
#
# Rebuilt automatically when OCS_CLAUDE_BASE_DEPS changes (bump in
# bin/ocs-rebuild-container), when OCS_BASE_API changes (stamped as the
# ocs-claude-upstream-api reuse key — a neutral-chain re-bake of ocs-base
# invalidates this base), or the host uid:gid changes (the dev user is
# baked in ocs-base with them; the claude tree is chowned with them here).
# ==========================================================================

FROM ocs-base

ARG USER_ID
ARG GROUP_ID

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# --- Node.js + npm prebuilt (lean claude base only) ------------------------------
# claude's npm package needs Node.js (>=18). python:3.13 ships no Node, so
# install a prebuilt Node + its bundled npm ONCE per host here. Same recipe as
# the pi/codex bases (see config/pi-minimal.Dockerfile). The official
# "linux-x64" tarball is the plain glibc build. The binary bundles npm/npx (no
# separate npm install). NOTE: this is a prebuilt, not a source build.
ARG NODE_VERSION="v24.22.3"
RUN set -e ; \
    NODE_DIST="node-${NODE_VERSION}-linux-x64.tar.gz" ; \
    curl -fsSL "https://nodejs.org/dist/${NODE_VERSION}/${NODE_DIST}" \
    | tar -xzf - -C /usr/local --strip-components=1 \
    && ln -sf /usr/local/bin/node /usr/local/bin/claude-node \
    && chmod +x /usr/local/bin/node /usr/local/bin/npm /usr/local/bin/npx \
    && rm -rf /var/cache/apt/archives/*

# --- claude CLI (baked, pinned) ---------------------------------------------------
# `npm install -g --prefix /opt/ocs/claude @anthropic-ai/claude-code@X.Y.Z`
# installs the claude CLI + its bundled ripgrep to the explicit global prefix
# (the `--prefix` flag, NOT the NPM_PREFIX env which npm 11 ignores). The
# version is GUARDED below: the build fails if the installed CLI does not
# report the pinned version (the opencode-minimal.Dockerfile pattern).
# NOTE: npm 11+ blocks lifecycle scripts by default (the allowScripts warn —
# even WITHOUT --ignore-scripts the postinstall does not run), and claude's
# package needs its postinstall to place the platform-native binary
# ("claude native binary not installed" otherwise). The deterministic fix:
# install with --ignore-scripts (no scripts run implicitly), then invoke the
# pinned package's OWN installer manually — `node .../install.cjs` copies the
# native binary from the platform optional dependency (which --ignore-scripts
# still installs; verified: install.cjs exits 0 and `claude --version` works).
# Only the pinned version's own script runs — no extra supply-chain surface.
ARG CLAUDE_DIR="/opt/ocs/claude"
ARG CLAUDE_VERSION="2.1.337"
RUN set -e ; \
    mkdir -p "${CLAUDE_DIR}" \
    && npm install -g --ignore-scripts --prefix "${CLAUDE_DIR}" "@anthropic-ai/claude-code@${CLAUDE_VERSION}" \
    && node "${CLAUDE_DIR}/lib/node_modules/@anthropic-ai/claude-code/install.cjs" \
    && test "$(PATH="${CLAUDE_DIR}/bin:$PATH" claude --version)" = "${CLAUDE_VERSION} (Claude Code)" \
    && chown -R "${USER_ID}:${GROUP_ID}" "${CLAUDE_DIR}"

WORKDIR ${WORKSPACE_DIR}