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
# engine CLI) PLUS the opencode CLI. It is the base of the `minimal` profile
# and the engine floor the `full` opencode chain (ocs-opencode-full) mirrors.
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
ARG OPENCODE_BUILD_VERSION=2.4.4
RUN curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path --version "${OPENCODE_BUILD_VERSION}" \
    && cp /root/.opencode/bin/opencode /usr/local/bin/opencode \
    && chown "${USER_ID}:${GROUP_ID}" /usr/local/bin/opencode \
    && chmod a+rx /usr/local/bin/opencode \
    && opencode_ver="$(opencode --version)" \
    && [ "${opencode_ver#opencode v}" = "${OPENCODE_BUILD_VERSION}" ]

WORKDIR ${WORKSPACE_DIR}