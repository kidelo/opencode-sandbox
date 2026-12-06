# ==========================================================================
# claude.Dockerfile — precompiled "full claude" base (ocs-claude-full).
#
# NOT a selectable profile (name does not match the Dockerfile.* glob).
# `ocs rebuild` builds it into the local image `ocs-claude-full` BEFORE a
# `claude-full` profile build. It inherits EVERYTHING expensive that claude
# needs from `ocs-opencode-base` (the NEUTRAL full dev toolchain apt set + the large
# pip data/office/PDF/OCR/sci stack — config/opencode-base.Dockerfile, NO engine CLI),
# so this file does NOT re-run any of that — it only adds the claude-specific
# bake: the prebuilt Node.js toolchain + the pinned claude CLI.
#
# DELIBERATELY carries NO opencode/pi/codex CLI: ocs-opencode-base is engine-neutral,
# so the claude chain never inherits other engines' tooling.
#
# Layers: python:3.13-slim-bookworm <- ocs-base <- ocs-opencode-base <- ocs-claude-full
#          <- Dockerfile.claude-full (per-project tail)
#
# Rebuilt automatically when OCS_CLAUDE_BASE_DEPS changes (bump in
# bin/ocs-rebuild-container; the script also stamps ocs-claude-upstream-api ==
# OCS_BASE_API on this image, so a neutral-base-chain bump re-bakes it) or the
# host uid:gid changes (stamped via --label, single source: the script).
# ==========================================================================

FROM ocs-opencode-base

# USER_ID/GROUP_ID: the dev user already exists in ocs-base with these IDs.
# The script stamps the claude-base reuse labels on this image (single source:
# OCS_CLAUDE_BASE_DEPS + ocs-claude-upstream-api in bin/ocs-rebuild-container);
# labels do not survive `FROM`, so nothing is stamped here itself.
ARG USER_ID
ARG GROUP_ID

# --- Node.js + npm prebuilt (full claude base only) ------------------------------
# Same prebuilt Node install as claude-minimal.Dockerfile (baked once per host
# here instead of on every project). The official "linux-x64" tarball is the
# plain glibc build (the musl variants are separate `-musl` files). The binary
# bundles npm/npx — no separate install needed.
ARG NODE_VERSION="v24.22.3"
RUN set -e ; \
    NODE_DIST="node-${NODE_VERSION}-linux-x64.tar.gz" ; \
    curl -fsSL "https://nodejs.org/dist/${NODE_VERSION}/${NODE_DIST}" \
    | tar -xzf - -C /usr/local --strip-components=1 \
    && ln -sf /usr/local/bin/node /usr/local/bin/claude-node \
    && chmod +x /usr/local/bin/node /usr/local/bin/npm /usr/local/bin/npx \
    && rm -rf /var/cache/apt/archives/*

# --- claude CLI (baked, pinned) ---------------------------------------------------
# Same managed recipe as claude-minimal.Dockerfile: the claude CLI installed
# to the explicit global prefix via `--prefix`, version-guarded (the build
# fails on drift). The endpoint config is env-based (ANTHROPIC_BASE_URL /
# ANTHROPIC_AUTH_TOKEN exported by the entrypoint), so nothing per-project is
# baked here. NOTE: npm 11+ blocks lifecycle scripts by default and claude's
# package needs its postinstall to place the platform-native binary — the
# install runs with --ignore-scripts, then the pinned package's own install.cjs
# is invoked manually (see the claude-minimal.Dockerfile comment).
ARG CLAUDE_DIR="/opt/ocs/claude"
ARG CLAUDE_VERSION="2.1.337"
RUN set -e ; \
    mkdir -p "${CLAUDE_DIR}" \
    && npm install -g --ignore-scripts --prefix "${CLAUDE_DIR}" "@anthropic-ai/claude-code@${CLAUDE_VERSION}" \
    && node "${CLAUDE_DIR}/lib/node_modules/@anthropic-ai/claude-code/install.cjs" \
    && test "$(PATH="${CLAUDE_DIR}/bin:$PATH" claude --version)" = "${CLAUDE_VERSION} (Claude Code)" \
    && chown -R "${USER_ID}:${GROUP_ID}" "${CLAUDE_DIR}"

WORKDIR ${WORKSPACE_DIR}