# ==========================================================================
# opencode-minimal.Dockerfile — precompiled opencode-engine floor
# (ocs-opencode-minimal).
#
# NOT a selectable profile (name does not match the `Dockerfile.*` glob that
# `ocs init` / `ocs rebuild` enumerate; it is built by `ocs rebuild` as the
# local image `ocs-opencode-minimal`, then `config/Dockerfile.minimal` does
# `FROM ocs-opencode-minimal`).
#
# This is the opencode engine's MINIMAL floor: the NEUTRAL shared base
# (ocs-base, config/base.Dockerfile — harness apt set + dev user + dirs, NO
# engine CLI) PLUS the opencode CLI and the DCP plugin bake (which needs a
# Node runtime). It is the base of the `minimal` profile and the engine
# floor the `full` opencode chain (ocs-opencode-full) mirrors.
#
# Why a separate engine floor: the opencode CLI download is the expensive,
# project-independent opencode layer. The NEUTRAL ocs-base deliberately does
# NOT carry it (so the pi chain never inherits it), so the opencode engine
# installs it here — once per host — and every opencode project build reuses
# it. The pi engine has its own floor (config/pi-minimal.Dockerfile).
# ==========================================================================

FROM ocs-base

ARG USER_ID
ARG GROUP_ID

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# --- opencode CLI ------------------------------------------------------------
# Pinned to a specific release so the sandbox does not silently track "latest".
# The sandbox depends on specific OpenCode 2 CLI behaviour: `opencode serve
# --hostname --port` (web server, basic auth via OPENCODE_SERVER_PASSWORD), the
# full-TUI --standalone/--server/--continue/-s --session client surface (auth
# via OPENCODE_PASSWORD), `opencode run --standalone -m ... -` (one-shot), and
# OPENCODE_CONFIG + the v2 config shape. Any of these can drift between releases.
# To bump, change the default below *and* the OPENCODE_BUILD_VERSION constant in
# bin/ocs-rebuild-container (single source passed as --build-arg), then bump
# OCS_BASE_API there so a stale cached base image gets re-baked.
# NOTE: OpenCode 2 uses the /v2/install endpoint — the v1 installer at
# opencode.ai/install refuses 2.x releases by design.
#
# Version guard: `opencode --version` prints "opencode v<VERSION>" (OpenCode 2),
# so the check strips the "opencode v" prefix (POSIX # expansion) before
# comparing to the pinned bare version. NOTE: no inline comments are allowed
# inside the \-continuation chain below — a comment line there breaks the
# `&&` sequence (the RUN uses bash via the SHELL directive).
#
# Integrity note (review 2026-11-04): a hash pin of the downloaded binary
# was evaluated and deferred — the v2 installer (curl | bash) publishes NO
# checksum for the release binary, and baking in a locally captured copy
# would carry unverifiable provenance while risking every host rebuild.
# The binding controls are: HTTPS-only fetch, the explicit --version pin,
# and the version guard below (a build in which the endpoint serves a
# different version fails here instead of silently drifting).
ARG OPENCODE_BUILD_VERSION=2.6.7
RUN curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path --version "${OPENCODE_BUILD_VERSION}" \
    && cp /root/.opencode/bin/opencode /usr/local/bin/opencode \
    && chown "${USER_ID}:${GROUP_ID}" /usr/local/bin/opencode \
    && chmod a+rx /usr/local/bin/opencode \
    && opencode_ver="$(opencode --version)" \
    && [ "${opencode_ver#opencode v}" = "${OPENCODE_BUILD_VERSION}" ]

# --- Node.js runtime (for the DCP plugin below) --------------------------------
# The DCP plugin's dist/index.js is ESM and needs Node on PATH. The minimal
# floor bakes the pinned Node tarball (same v24.22.3 as opencode-full /
# pi bases) — it stays engine-local here, NOT in the neutral ocs-base.
ARG NODE_VERSION="v24.22.3"
RUN set -e ; \
    NODE_DIST="node-${NODE_VERSION}-linux-x64.tar.gz" ; \
    curl -fsSL "https://nodejs.org/dist/${NODE_VERSION}/${NODE_DIST}" \
    | tar -xzf - -C /usr/local --strip-components=1 \
    && chmod +x /usr/local/bin/node /usr/local/bin/npm /usr/local/bin/npx

# --- DCP plugin (opencode-specific, SHA-checked) ---
# tarquinen/opencode-dcp — Dynamic Context Pruning: a model-driven `compress`
# tool plus automatic deduplication/purgeErrors pruning on each LLM fetch.
# Its config is $OPENCODE_CONFIG_DIR/dcp.jsonc (defaults maxContextLimit
# 100000 / minContextLimit 50000 for the 128k Muse Glimmer 1.5 model). The tarball has
# a single top-level dir `opencode-dcp/` (repacked npm `package/` layout),
# so it is extracted without --strip-components.
# Build arg: SHA256 of the pinned tarball ("none" = skip the integrity
# check — see AGENTS.md "OpenCode DCP plugin").
# dist/index.js externalizes @opencode-ai/plugin (a peer/dev dependency of
# the plugin, NOT in its `dependencies`) and @anthropic-ai/tokenizer, so a
# bare extract cannot load: the runtime deps are installed from the plugin's
# own package.json and @opencode-ai/plugin is added with --no-save (the
# package.json is left untouched). The build-time import smoke fails the
# build if the result is unloadable.
ARG DCP_SHA256="none"
COPY plugin-dcp.tar.gz /opt/ocs/opencode-dcp.tar.gz
RUN chmod a+r /opt/ocs/opencode-dcp.tar.gz \
    && if [ "${DCP_SHA256}" != "none" ]; then \
           printf '%s  %s\n' "${DCP_SHA256}" /opt/ocs/opencode-dcp.tar.gz \
             | sha256sum -c - ; \
         else \
           echo "WARNING: DCP_SHA256 unset — plugin installed WITHOUT integrity check (see AGENTS.md)"; \
         fi \
    && tar -xzf /opt/ocs/opencode-dcp.tar.gz -C /opt/ocs \
    && rm /opt/ocs/opencode-dcp.tar.gz \
    && cd /opt/ocs/opencode-dcp \
    && npm install --omit=dev --ignore-scripts --legacy-peer-deps --no-audit --no-fund \
    && npm install --no-save --ignore-scripts --legacy-peer-deps --no-audit --no-fund '@opencode-ai/plugin@^1.18.29' \
    && node -e 'import("/opt/ocs/opencode-dcp/dist/index.js").then(m=>{if(!m.default)process.exit(1)}).catch(e=>{console.error(e);process.exit(1)})' \
    && rm -rf /root/.npm \
    && chmod -R a+rX /opt/ocs/opencode-dcp

# --- planning-with-files plugin (opencode-specific, SHA-checked) ---
# OthmanAdi/planning-with-files (npm package
# `opencode-planning-with-files`) — per-turn plan injection, write
# reminders, compaction flush, a session-idle completion gate, and the
# pwf_init / pwf_status / pwf_check tools. The tarball has a single
# top-level dir `opencode-planning-with-files/` (repacked npm `package/`
# layout), so it is extracted without --strip-components. Its only
# runtime dependency is `zod` (a plain dependency), so a single
# `npm install --omit=dev` suffices — unlike DCP, no peer/dev
# dependency has to be added by hand. The build-time import smoke fails
# the build if the result is unloadable. Build arg: SHA256 of the
# pinned tarball ("none" = skip the integrity check — see AGENTS.md
# "OpenCode planning-with-files plugin").
ARG PWF_SHA256="none"
COPY plugin-pwf.tar.gz /opt/ocs/opencode-planning-with-files.tar.gz
RUN chmod a+r /opt/ocs/opencode-planning-with-files.tar.gz \
    && if [ "${PWF_SHA256}" != "none" ]; then \
           printf '%s  %s\n' "${PWF_SHA256}" /opt/ocs/opencode-planning-with-files.tar.gz \
             | sha256sum -c - ; \
         else \
           echo "WARNING: PWF_SHA256 unset — plugin installed WITHOUT integrity check (see AGENTS.md)"; \
         fi \
    && tar -xzf /opt/ocs/opencode-planning-with-files.tar.gz -C /opt/ocs \
    && rm /opt/ocs/opencode-planning-with-files.tar.gz \
    && cd /opt/ocs/opencode-planning-with-files \
    && npm install --omit=dev --ignore-scripts --legacy-peer-deps --no-audit --no-fund \
    && node -e 'import("/opt/ocs/opencode-planning-with-files/dist/index.js").then(m=>{if(!m.default)process.exit(1)}).catch(e=>{console.error(e);process.exit(1)})' \
    && rm -rf /root/.npm \
    && chmod -R a+rX /opt/ocs/opencode-planning-with-files

WORKDIR ${WORKSPACE_DIR}