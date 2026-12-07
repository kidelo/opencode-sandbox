# ==========================================================================
# codex-minimal.Dockerfile — precompiled lean codex base (ocs-codex-minimal).
#
# NOT a selectable profile (name does not match the Dockerfile.* glob).
# `ocs rebuild` builds it into the local image `ocs-codex-minimal` BEFORE a
# `codex-mini` profile build, so the expensive codex-specific parts (the
# Node.js toolchain + the codex CLI) are installed ONCE per host and reused by
# every codex-mini-profile project. (The ollama provider config —
# config.toml with base_url + wire_api — is per-project, written by the
# codex-mini/codex-full tails from the CODEX_BASE_URL build arg so the base
# stays host-shared.)
#
# Layers on ocs-base (config/base.Dockerfile — the NEUTRAL harness floor:
# apt base set, locales, dev user + dirs, git-hook neutralization, xdg-open
# stub, NO engine CLI). Everything common to both engines is inherited; this
# file adds ONLY the codex-specific layers: the prebuilt Node.js toolchain and
# the pinned codex CLI.
# The codex-full chain (`config/codex.Dockerfile`) is the counterpart: it rides
# on ocs-full (the full toolchain) instead of re-implementing it.
#
# DELIBERATELY INDEPENDENT of the opencode/pi chains: codex needs NO opencode
# or pi CLI, and ocs-base carries none — so neither does this base.
#
# Layers: python:3.13-slim-bookworm <- ocs-base <- ocs-codex-minimal
#          <- Dockerfile.codex-mini (per-project tail)
#
# Rebuilt automatically when OCS_CODEX_BASE_DEPS changes (bump in
# bin/ocs-rebuild-container), when OCS_BASE_API changes (stamped as the
# ocs-codex-upstream-api reuse key — a neutral-chain re-bake of ocs-base
# invalidates this base), or the host uid:gid changes (the dev user is
# baked in ocs-base with them; the codex tree is chowned with them here).
# ==========================================================================

FROM ocs-base

ARG USER_ID
ARG GROUP_ID

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# --- Node.js + npm prebuilt (lean codex base only) -----------------------------
# codex's npm package needs Node.js (>=18). python:3.13 ships no Node, so
# install a prebuilt Node + its bundled npm ONCE per host here. Same recipe as
# the pi bases (see config/pi-minimal.Dockerfile). The official "linux-x64"
# tarball is the plain glibc build. The binary bundles npm/npx (no separate
# npm install). NOTE: this is a prebuilt, not a source build.
ARG NODE_VERSION="v24.22.3"
RUN set -e ; \
    NODE_DIST="node-${NODE_VERSION}-linux-x64.tar.gz" ; \
    curl -fsSL "https://nodejs.org/dist/${NODE_VERSION}/${NODE_DIST}" \
    | tar -xzf - -C /usr/local --strip-components=1 \
    && ln -sf /usr/local/bin/node /usr/local/bin/codex-node \
    && chmod +x /usr/local/bin/node /usr/local/bin/npm /usr/local/bin/npx \
    && rm -rf /var/cache/apt/archives/*

# --- codex CLI (baked, pinned) --------------------------------------------------
# `npm install -g --prefix /opt/ocs/codex @openai/codex@X.Y.Z` installs the
# codex CLI + its native platform binary to the explicit global prefix (the
# `--prefix` flag, NOT the NPM_PREFIX env which npm 11 ignores). The
# version is GUARDED below: the build fails if the installed CLI does not
# report the pinned version (the opencode-minimal.Dockerfile pattern). The
# config.toml (ollama provider: base_url + wire_api) is per-project, baked by
# the codex-mini/codex-full tails from the CODEX_BASE_URL build arg, so the
# base stays host-shared.
ARG CODEX_DIR="/opt/ocs/codex"
ARG CODEX_VERSION="0.174.0"
RUN set -e ; \
    mkdir -p "${CODEX_DIR}" \
    && npm install -g --ignore-scripts --prefix "${CODEX_DIR}" "@openai/codex@${CODEX_VERSION}" \
    && test "$(PATH="${CODEX_DIR}/bin:$PATH" codex --version | awk '{print $2}')" = "${CODEX_VERSION}" \
    && chown -R "${USER_ID}:${GROUP_ID}" "${CODEX_DIR}"

WORKDIR ${WORKSPACE_DIR}