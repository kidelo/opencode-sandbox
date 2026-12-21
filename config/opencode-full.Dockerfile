# ==========================================================================
# opencode-full.Dockerfile — precompiled opencode "full" base
# (ocs-opencode-full).
#
# NOT a selectable profile (name does not match the Dockerfile.* glob).
# `ocs rebuild` builds it into the local image `ocs-opencode-full` BEFORE a
# `full` profile build, so the opencode-specific full layer (CLI + the
# community LSP plugin) is installed ONCE per host and reused by EVERY
# full-profile opencode project. A `Dockerfile.full` build on top is then
# just the per-project tail (squid/firewall config, password, entrypoint)
# — seconds, not minutes.
#
# Chain: ocs-base (neutral harness) <- ocs-full (neutral full toolchain)
#        <- ocs-opencode-full <- Dockerfile.full (per-project tail).
#
# Why this exists: the opencode CLI download is engine-specific and must not
# ride along on the pi chain (ocs-full is neutral — see config/opencode-base.Dockerfile),
# and the community LSP plugin is opencode-specific too. Both live HERE, so
# ocs-full stays shared and pi-neutral.
#
# Rebuilt automatically when OCS_BASE_API changes (bump in
# bin/ocs-rebuild-container), when OPENCODE_BUILD_VERSION changes, when the
# host uid:gid changes (stamped via --label, single source: the rebuild
# script), or when the LSP plugin tarball changes (ocs-opencode-full-lsp
# label + LSP_SHA256 arg — see AGENTS.md: OpenCode LSP/Plugin).
# ==========================================================================

FROM ocs-full

ARG USER_ID
ARG GROUP_ID

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# --- opencode CLI (opencode-specific — deliberately NOT in ocs-base/ocs-full) --
# Pinned to a specific release; version-guarded like config/opencode-minimal.
# Single source: OPENCODE_BUILD_VERSION in bin/ocs-rebuild-container, passed
# as --build-arg (the Dockerfile default must match).
ARG OPENCODE_BUILD_VERSION=2.4.4
RUN curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path --version "${OPENCODE_BUILD_VERSION}" \
    && cp /root/.opencode/bin/opencode /usr/local/bin/opencode \
    && chown "${USER_ID}:${GROUP_ID}" /usr/local/bin/opencode \
    && chmod a+rx /usr/local/bin/opencode \
    && opencode_ver="$(opencode --version)" \
    && [ "${opencode_ver#opencode v}" = "${OPENCODE_BUILD_VERSION}" ]

# --- pyright reference server (npm) -------------------------------------------
# The pip `pyright` package (in ocs-full) is only a WRAPPER: its
# `pyright-langserver` is `pyright-python-langserver`, which shells out to a
# Node.js runtime it downloads on first use — impossible offline (the proxy
# 403s the download) and pointless here. The npm `pyright` package ships a
# real `pyright-langserver` binary that runs WITHOUT a Node launch, which is
# what the LSP plugin actually needs (verified: the pip wrapper exits 1 with
# "server exited (1)" in a container; the npm package works). Same pin as the
# pi base's bake (pyright@1.1.414). npm comes from the pinned Node tarball,
# baked here — NOT in ocs-base/ocs-full (those stay engine-neutral; only the
# opencode chain needs it).
ARG NODE_VERSION="v24.22.3"
RUN set -e ; \
    NODE_DIST="node-${NODE_VERSION}-linux-x64.tar.gz" ; \
    curl -fsSL "https://nodejs.org/dist/${NODE_VERSION}/${NODE_DIST}" \
    | tar -xzf - -C /usr/local --strip-components=1 \
    && chmod +x /usr/local/bin/node /usr/local/bin/npm /usr/local/bin/npx \
    && rm -f /usr/local/bin/pyright /usr/local/bin/pyright-langserver \
    && npm install -g --ignore-scripts pyright@1.1.414 \
    && rm -rf /var/cache/apt/archives/*

# --- community LSP plugin (opencode-specific, SHA-checked) -------------------
# Build arg: SHA256 of the pinned plugin tarball ("none" = skip the integrity
# check — see AGENTS.md "OpenCode LSP/Plugin").
ARG LSP_SHA256="none"
COPY plugin.tar.gz /opt/ocs/opencode-v2-lsp-support.tar.gz
RUN chmod a+r /opt/ocs/opencode-v2-lsp-support.tar.gz \
    && if [ "${LSP_SHA256}" != "none" ]; then \
          printf '%s  %s\n' "${LSP_SHA256}" /opt/ocs/opencode-v2-lsp-support.tar.gz \
            | sha256sum -c - ; \
        else \
          echo "WARNING: LSP_SHA256 unset — plugin installed WITHOUT integrity check (see AGENTS.md)"; \
        fi \
    && tar -xzf /opt/ocs/opencode-v2-lsp-support.tar.gz -C /opt/ocs \
    && rm /opt/ocs/opencode-v2-lsp-support.tar.gz \
    && chmod a+r /opt/ocs/opencode-v2-lsp-support/index.ts \
    && chmod a+r /opt/ocs/opencode-v2-lsp-support/src/*.ts \
    && chmod a+r /opt/ocs/opencode-v2-lsp-support/*.ts

# --- community LiteLLM plugin (opencode-specific, SHA-checked) ---------------
# Build arg: SHA256 of the pinned LiteLLM plugin tarball ("none" = skip the
# integrity check — see AGENTS.md "OpenCode LiteLLM plugin"). The tarball has
# a single top-level dir `opencode-plugin-litellm/` (repacked by
# ensure_litellm_plugin_tarball from the npm `package/` layout — same pattern
# as the LSP plugin above), so it is extracted without --strip-components.
# Only the `full` profile carries this bake (the plugin needs a Node runtime
# on PATH — verified empirically); the minimal image logs a WARN and ignores
# the unresolvable plugins entry (the litellm template's static models catalog
# is the safety net there).
ARG LITELLM_SHA256="none"
COPY plugin-litellm.tar.gz /opt/ocs/opencode-plugin-litellm.tar.gz
RUN chmod a+r /opt/ocs/opencode-plugin-litellm.tar.gz \
    && if [ "${LITELLM_SHA256}" != "none" ]; then \
          printf '%s  %s\n' "${LITELLM_SHA256}" /opt/ocs/opencode-plugin-litellm.tar.gz \
            | sha256sum -c - ; \
        else \
          echo "WARNING: LITELLM_SHA256 unset — plugin installed WITHOUT integrity check (see AGENTS.md)"; \
        fi \
    && tar -xzf /opt/ocs/opencode-plugin-litellm.tar.gz -C /opt/ocs \
    && rm /opt/ocs/opencode-plugin-litellm.tar.gz \
    && chmod -R a+r /opt/ocs/opencode-plugin-litellm

# --- DCP plugin (opencode-specific, SHA-checked) ---
# DCP reads its own config file $OPENCODE_CONFIG_DIR/dcp.jsonc (defaults
# maxContextLimit 100000 / minContextLimit 50000 for the 128k Qwen4 model).
# The tarball has a single top-level dir `package/` (npm convention), so this
# repacks it under the fixed dir name `opencode-dcp/`.
# Only the `full` profile carries this bake (DCP needs a Node runtime on PATH,
# like the LiteLLM plugin above); the minimal image logs a WARN and ignores
# the unresolvable plugins entry.
ARG DCP_SHA256="none"
COPY opencode-dcp.tar.gz /opt/ocs/opencode-dcp.tar.gz
RUN chmod a+r /opt/ocs/opencode-dcp.tar.gz \
    && if [ "${DCP_SHA256}" != "none" ]; then \
          printf '%s  %s\n' "${DCP_SHA256}" /opt/ocs/opencode-dcp.tar.gz \
            | sha256sum -c - ; \
        else \
          echo "WARNING: DCP_SHA256 unset — plugin installed WITHOUT integrity check (see AGENTS.md)"; \
        fi \
    && tar -xzf /opt/ocs/opencode-dcp.tar.gz -C /opt/ocs \
    && rm /opt/ocs/opencode-dcp.tar.gz \
    && chmod -R a+r /opt/ocs/opencode-dcp