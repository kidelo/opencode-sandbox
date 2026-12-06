# ==========================================================================
# pi.Dockerfile — precompiled "full pi" base (ocs-pi-full).
#
# NOT a selectable profile (name does not match the Dockerfile.* glob).
# `ocs rebuild` builds it into the local image `ocs-pi-full` BEFORE a
# `pi-full` profile build. It inherits EVERYTHING expensive that pi needs
# from `ocs-opencode-base` (the NEUTRAL full dev toolchain apt set + the large pip
# data/office/PDF/OCR/sci stack — config/opencode-base.Dockerfile, NO engine CLI), so
# this file does NOT re-run any of that — it only adds the pi-specific bake:
# the prebuilt Node.js toolchain + the pi-agent managed tree + extensions.
# (models.json is per-project, baked by the pi-full tail from the
# PI_BASE_URL build arg — the URL derived from config/opencode.jsonc's
# providers.ollama.settings.baseURL since v0.27.)
#
# DELIBERATELY carries NO opencode CLI: ocs-opencode-base is engine-neutral, so the
# pi chain never inherits opencode tooling. The opencode-specific full layer
# (CLI + community LSP plugin) lives in config/opencode-full.Dockerfile.
#
# Layers: python:3.13-slim-bookworm <- ocs-base <- ocs-opencode-base <- ocs-pi-full
#          <- Dockerfile.pi-full (per-project tail)
#
# Rebuilt automatically when OCS_PI_BASE_DEPS changes (bump in
# bin/ocs-rebuild-container; the script also stamps ocs-pi-upstream-api ==
# OCS_BASE_API on this image, so an opencode-base-chain bump re-bakes it) or
# the host uid:gid changes (stamped via --label, single source: the script).
# ==========================================================================

FROM ocs-opencode-base

# USER_ID/GROUP_ID: the dev user already exists in ocs-base with these IDs.
# The script stamps the pi-base reuse labels on this image (single source:
# OCS_PI_BASE_DEPS + ocs-pi-upstream-api in bin/ocs-rebuild-container);
# labels do not survive `FROM`, so nothing is stamped here itself.
ARG USER_ID
ARG GROUP_ID

# --- Node.js + npm prebuilt (full pi base only) -----------------------------
# Same prebuilt Node install as pi-minimal.Dockerfile (baked once per host
# here instead of on every project). The official "linux-x64" tarball is the
# plain glibc build (the musl variants are separate `-musl` files; a
# "linux-x64-glibc.tar.gz" URL 404s). The binary bundles npm/npx — no
# separate install needed.
ARG NODE_VERSION="v24.22.3"
RUN set -e ; \
    NODE_DIST="node-${NODE_VERSION}-linux-x64.tar.gz" ; \
    curl -fsSL "https://nodejs.org/dist/${NODE_VERSION}/${NODE_DIST}" \
    | tar -xzf - -C /usr/local --strip-components=1 \
    && ln -sf /usr/local/bin/node /usr/local/bin/pi-node \
    && chmod +x /usr/local/bin/node /usr/local/bin/npm /usr/local/bin/npx \
    && rm -rf /var/cache/apt/archives/*

# --- pi-agent managed tree (baked, pinned; models.json is per-project) -----
# Same managed recipe as pi-minimal.Dockerfile: the pi CLI (installed to the
# explicit global prefix via `--prefix`) + the extra plugin (pi-subagents).
# models.json (which points the ollama provider at the project's intranet
# endpoint) is baked by the pi-full tail from the PI_BASE_URL build arg, so
# the base stays host-shared.
ARG PI_CODING_AGENT_DIR="/opt/ocs/pi-agent"
RUN set -e ; \
    mkdir -p "${PI_CODING_AGENT_DIR}" \
    && npm install -g --ignore-scripts --prefix "${PI_CODING_AGENT_DIR}" @earendil-works/pi-coding-agent@1.8.0 \
    && PI_CODING_AGENT_DIR="${PI_CODING_AGENT_DIR}" \
       "${PI_CODING_AGENT_DIR}/bin/pi" install npm:pi-subagents@0.90.0 \
    && chown -R "${USER_ID}:${GROUP_ID}" "${PI_CODING_AGENT_DIR}"

# --- pi extensions (built-in LSP + offline extras) --------------------------
# Same extension set as pi-minimal.Dockerfile (see there). In this chain
# pyright-langserver comes from the pip pyright package (the full toolchain
# baked in ocs-opencode-base — the `command -v` guard makes the bake FAIL if it is
# ever absent: the server is part of the pi engine's built-in LSP surface).
# pi-lens auto-detects the server with zero config (its own global config
# lives in ~/.pi-lens/). context-mode, ponytail, rpiv-todo,
# rpiv-ask-user-question, pi-goal-x and pi-better-edit are the same offline
# extensions as in the lean base; pi-memory is NOT baked (its runtime backend
# qmd needs GGUF models the offline pi base cannot fetch at runtime).
RUN set -e ; \
    command -v pyright-langserver \
    && PI_CODING_AGENT_DIR="${PI_CODING_AGENT_DIR}" \
        "${PI_CODING_AGENT_DIR}/bin/pi" install npm:pi-lens@4.5.3 \
    && PI_CODING_AGENT_DIR="${PI_CODING_AGENT_DIR}" \
        "${PI_CODING_AGENT_DIR}/bin/pi" install npm:context-mode@2.2.7 \
    && PI_CODING_AGENT_DIR="${PI_CODING_AGENT_DIR}" \
        "${PI_CODING_AGENT_DIR}/bin/pi" install npm:pi-better-edit@2.22.0 \
    && PI_CODING_AGENT_DIR="${PI_CODING_AGENT_DIR}" \
        "${PI_CODING_AGENT_DIR}/bin/pi" install npm:@dietrichgebert/ponytail@5.3.3 \
    && PI_CODING_AGENT_DIR="${PI_CODING_AGENT_DIR}" \
        "${PI_CODING_AGENT_DIR}/bin/pi" install npm:@juicesharp/rpiv-todo@2.16.0 \
    && PI_CODING_AGENT_DIR="${PI_CODING_AGENT_DIR}" \
        "${PI_CODING_AGENT_DIR}/bin/pi" install npm:@juicesharp/rpiv-ask-user-question@2.16.0 \
    && PI_CODING_AGENT_DIR="${PI_CODING_AGENT_DIR}" \
        "${PI_CODING_AGENT_DIR}/bin/pi" install npm:pi-goal-x@0.35.6 \
    && chown -R "${USER_ID}:${GROUP_ID}" "${PI_CODING_AGENT_DIR}"

WORKDIR ${WORKSPACE_DIR}