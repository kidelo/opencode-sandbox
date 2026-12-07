# ==========================================================================
# pi-minimal.Dockerfile — precompiled lean pi base (ocs-pi-minimal).
#
# NOT a selectable profile (name does not match the Dockerfile.* glob).
# `ocs rebuild` builds it into the local image `ocs-pi-minimal` BEFORE a
# `pi-mini` profile build, so the expensive pi-specific parts (the Node.js
# toolchain + the pi-agent managed tree + its extensions) are installed ONCE
# per host and reused by every pi-mini-profile project. (models.json is NOT
# baked here — it is per-project, derived host-side and staged as pi-models.json
# by the tail build so the base stays host-shared.)
#
# Layers on ocs-base (config/base.Dockerfile — the NEUTRAL harness floor:
# apt base set, locales, dev user + dirs, git-hook neutralization, xdg-open
# stub, NO engine CLI). Everything common to both engines is inherited; this
# file adds ONLY the pi-specific layers: ripgrep + fd-find (pi tooling), the
# prebuilt Node.js toolchain, and the pi-agent managed tree + extensions.
# The pi-full chain (`config/pi.Dockerfile`) is the counterpart: it rides on
# ocs-full (the full toolchain) instead of re-implementing it.
#
# DELIBERATELY INDEPENDENT of the opencode chain: pi needs NO opencode CLI,
# and ocs-base carries none — so neither does this base.
#
# Layers: python:3.13-slim-bookworm <- ocs-base <- ocs-pi-minimal
#          <- Dockerfile.pi-mini (per-project tail)
#
# Rebuilt automatically when OCS_PI_BASE_DEPS changes (bump in
# bin/ocs-rebuild-container), when OCS_BASE_API changes (stamped as the
# ocs-pi-upstream-api reuse key — a neutral-chain re-bake of ocs-base
# invalidates this base), or the host uid:gid changes (the dev user is
# baked in ocs-base with them; the pi-agent tree is chowned with them here).
# ==========================================================================

FROM ocs-base

ARG USER_ID
ARG GROUP_ID

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# --- pi tooling apt packages -------------------------------------------------
# ripgrep + fd-find for pi: pi's built-in tool manager looks for
# `fd`/`fdfind` on PATH at startup and, when missing, prints
# "fd not found. Offline mode enabled, skipping download." on every door run
# — the container has no runtime internet, so baking it silences the warning
# permanently (bookworm's package is fd-find; upstream fd is not packaged).
# fd-find ships as `fdfind` on Debian; symlink so `fd ...` invocations work
# too (pi's tool manager also accepts `fdfind` from PATH).
RUN apt-get update \
    && apt-get install -y --no-install-recommends ripgrep fd-find \
    && rm -rf /var/lib/apt/lists/* \
    && if [ -x /usr/bin/fdfind ]; then \
        ln -sf /usr/bin/fdfind /usr/local/bin/fd; \
    fi

# --- Node.js + npm prebuilt (lean pi base only) -----------------------------
# pi's engine needs Node.js (>=22.19.0, the bundled `engines.node`). python:3.13
# ships no Node, so install a prebuilt Node + its bundled npm ONCE per host
# here. The official "linux-x64" tarball is the plain glibc build (the musl
# variants are separate `-musl` files; a "linux-x64-glibc.tar.gz" URL 404s).
# The binary bundles npm/npx (no separate npm install). NOTE: this is a
# prebuilt, not a source build.
ARG NODE_VERSION="v24.22.3"
RUN set -e ; \
    NODE_DIST="node-${NODE_VERSION}-linux-x64.tar.gz" ; \
    curl -fsSL "https://nodejs.org/dist/${NODE_VERSION}/${NODE_DIST}" \
    | tar -xzf - -C /usr/local --strip-components=1 \
    && ln -sf /usr/local/bin/node /usr/local/bin/pi-node \
    && chmod +x /usr/local/bin/node /usr/local/bin/npm /usr/local/bin/npx \
    && rm -rf /var/cache/apt/archives/*

# --- pi-agent managed tree (baked, pinned; models.json is per-project) -----
# `npm install -g --ignore-scripts @earendil-works/pi-coding-agent@1.8.0`
# installs the pi CLI to the explicit global prefix (the `--prefix` flag, NOT
# the NPM_PREFIX env which npm 11 ignores). Then the managed recipe bakes the
# extra plugin (pi-subagents) — REQUIRED for offline use (the container has no
# internet). models.json (which points the ollama provider at the project's
# intranet endpoint) is derived host-side at `ocs rebuild` and staged as
# pi-models.json for the pi-mini/pi-full tails, so the base stays host-shared.
ARG PI_CODING_AGENT_DIR="/opt/ocs/pi-agent"
RUN set -e ; \
    mkdir -p "${PI_CODING_AGENT_DIR}" \
    && npm install -g --ignore-scripts --prefix "${PI_CODING_AGENT_DIR}" @earendil-works/pi-coding-agent@1.8.0 \
    && chown -R "${USER_ID}:${GROUP_ID}" "${PI_CODING_AGENT_DIR}"
RUN set -e ; \
    PI_CODING_AGENT_DIR="${PI_CODING_AGENT_DIR}" \
        "${PI_CODING_AGENT_DIR}/bin/pi" install npm:pi-subagents@0.90.0 \
    && chown -R "${USER_ID}:${GROUP_ID}" "${PI_CODING_AGENT_DIR}"

# --- pi extensions (built-in LSP + offline extras) --------------------------
# pi-lens (npm:pi-lens) is baked in by default: it registers LLM tools
# (lsp_diagnostics, lsp_hover, lsp_definition, lsp_references, lsp_symbols)
# and appends diagnostics to write/edit results. It zero-config
# auto-detects the language server (no lsp.json needed — pi-lens reads its own
# global config from ~/.pi-lens/config.json). The PYRIGHT server (the
# reference language server — pip package in the pi-full chain, npm package
# here because the lean pi base has no pip stack) is baked the same way: in
# the pi-full chain pyright-langserver is already on PATH (see pi.Dockerfile)
# — the `command -v` guard makes this npm install a no-op there; in the lean
# base the npm package provides it. Note: pi-lens's runtime auto-installs
# (biome/prettier/yamllint, GitHub-release binaries) need internet — the
# container has none at runtime, so they fail gracefully; the core LSP path
# works offline.
# context-mode is the context-window saver (FTS5 search over recent files +
# the working tree, sandboxed code execution, session continuity).
# @dietrichgebert/ponytail is the "lazy senior dev" code-reviewer.
# @juicesharp/rpiv-todo is the live todo overlay; @juicesharp/rpiv-ask-user-question
# is the structured questionnaire prompt; pi-goal-x the goal planner;
# pi-better-edit the hash-anchored read/edit/undo extension. All of these are
# pi extensions with no external runtime deps, so they work fully offline.
# pi-memory (npm:pi-memory) is NOT baked: its runtime backend (qmd) needs
# GGUF models the offline pi base cannot fetch at runtime — dropped to keep
# the bake lean.
RUN set -e ; \
    command -v pyright-langserver || npm install -g --ignore-scripts pyright@1.1.414 \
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