# ==========================================================================
# codex.Dockerfile — precompiled "full codex" base (ocs-codex-full).
#
# NOT a selectable profile (name does not match the Dockerfile.* glob).
# `ocs rebuild` builds it into the local image `ocs-codex-full` BEFORE a
# `codex-full` profile build. It inherits EVERYTHING expensive that codex
# needs from `ocs-opencode-base` (the NEUTRAL full dev toolchain apt set + the large
# pip data/office/PDF/OCR/sci stack — config/opencode-base.Dockerfile, NO engine CLI),
# so this file does NOT re-run any of that — it only adds the codex-specific
# bake: the prebuilt Node.js toolchain + the pinned codex CLI. (The ollama
# provider config — config.toml — is per-project, baked by the codex-full tail
# from the CODEX_BASE_URL build arg.)
#
# DELIBERATELY carries NO opencode/pi CLI: ocs-opencode-base is engine-neutral, so the
# codex chain never inherits other engines' tooling.
#
# Layers: python:3.13-slim-bookworm <- ocs-base <- ocs-opencode-base <- ocs-codex-full
#          <- Dockerfile.codex-full (per-project tail)
#
# Rebuilt automatically when OCS_CODEX_BASE_DEPS changes (bump in
# bin/ocs-rebuild-container; the script also stamps ocs-codex-upstream-api ==
# OCS_BASE_API on this image, so a neutral-base-chain bump re-bakes it) or the
# host uid:gid changes (stamped via --label, single source: the script).
# ==========================================================================

FROM ocs-opencode-base

# USER_ID/GROUP_ID: the dev user already exists in ocs-base with these IDs.
# The script stamps the codex-base reuse labels on this image (single source:
# OCS_CODEX_BASE_DEPS + ocs-codex-upstream-api in bin/ocs-rebuild-container);
# labels do not survive `FROM`, so nothing is stamped here itself.
ARG USER_ID
ARG GROUP_ID

# --- Node.js + npm prebuilt (full codex base only) ------------------------------
# Same prebuilt Node install as codex-minimal.Dockerfile (baked once per host
# here instead of on every project). The official "linux-x64" tarball is the
# plain glibc build (the musl variants are separate `-musl` files). The binary
# bundles npm/npx — no separate install needed.
ARG NODE_VERSION="v24.22.3"
RUN set -e ; \
    NODE_DIST="node-${NODE_VERSION}-linux-x64.tar.gz" ; \
    curl -fsSL "https://nodejs.org/dist/${NODE_VERSION}/${NODE_DIST}" \
    | tar -xzf - -C /usr/local --strip-components=1 \
    && ln -sf /usr/local/bin/node /usr/local/bin/codex-node \
    && chmod +x /usr/local/bin/node /usr/local/bin/npm /usr/local/bin/npx \
    && rm -rf /var/cache/apt/archives/*

# --- codex CLI (baked, pinned) ---------------------------------------------------
# Same managed recipe as codex-minimal.Dockerfile: the codex CLI installed to
# the explicit global prefix via `--prefix`, version-guarded (the build fails
# on drift). The config.toml (ollama provider: base_url + wire_api) is baked
# by the codex-full tail from the CODEX_BASE_URL build arg, so the base stays
# host-shared.
ARG CODEX_DIR="/opt/ocs/codex"
ARG CODEX_VERSION="0.174.0"
RUN set -e ; \
    mkdir -p "${CODEX_DIR}" \
    && npm install -g --ignore-scripts --prefix "${CODEX_DIR}" "@openai/codex@${CODEX_VERSION}" \
    && test "$(PATH="${CODEX_DIR}/bin:$PATH" codex --version | awk '{print $2}')" = "${CODEX_VERSION}" \
    && chown -R "${USER_ID}:${GROUP_ID}" "${CODEX_DIR}"

WORKDIR ${WORKSPACE_DIR}