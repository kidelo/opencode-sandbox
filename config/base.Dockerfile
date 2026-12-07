# ==========================================================================
# base.Dockerfile — precompiled NEUTRAL base for every sandbox profile.
#
# NOT a selectable profile (name does not match the `Dockerfile.*` glob that
# `ocs init` / `ocs rebuild` enumerate; it is built by `ocs rebuild` as the
# local image `ocs-base`, then every engine-specific base (config/
# opencode-minimal.Dockerfile, config/pi-minimal.Dockerfile) and every
# profile (`config/Dockerfile.<profile>`) builds on it.
#
# DELIBERATELY ENGINE-NEUTRAL: this base carries NO engine CLI (no opencode,
# no pi, no Node). It is the shared harness floor — the common apt set +
# dev user + dirs + locales + git-hook neutralization + xdg-open stub — that
# BOTH engines (opencode and pi) build their own bases on top of. This is the
# "neutral base container": every engine-specific layer (the opencode CLI for
# opencode-minimal/full, the Node+pi stack for pi-minimal/full) sits in its
# own base, so the harness floor is built exactly once per host and shared by
# both engines.
#
# Why it exists: apt + dev-user creation are the expensive, project- and
# engine-independent layers. Without this base, `ocs init`/`ocs rebuild`
# re-runs all of them for EVERY engine + EVERY project. With this base, each
# engine base only adds its engine-specific layers on top of a cached floor.
# The base is built once per host (and re-built only when its layer set /
# structure or the baked uid/gid changes — see the ocs-base-api /
# ocs-base-uid / ocs-base-gid labels checked in `ensure_base_image`).
# ==========================================================================

FROM python:3.13-slim-bookworm

ARG USER_ID
ARG GROUP_ID
ARG WORKSPACE_DIR=/workspace

ENV WORKSPACE_DIR=${WORKSPACE_DIR} \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# --- OS packages (the intersection of every profile's set) ----------------
# All of these are installed by at least one of the minimal / full / test
# profiles; hoisting them here means a profile no longer re-runs apt for the
# shared set. A profile still re-declares anything it uniquely needs.
# NOTE: this is the NEUTRAL harness set — it contains NO engine CLI (the
# opencode CLI is installed by config/opencode-minimal.Dockerfile and
# config/opencode-full.Dockerfile; the pi stack by config/pi-minimal.Dockerfile
# and config/pi.Dockerfile).
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        build-essential \
        curl \
        ca-certificates \
        git \
        jq \
        xdg-utils \
        gosu \
        procps \
        squid \
        tmux \
        iptables \
        iproute2 \
        iputils-ping \
        netcat-openbsd \
        dnsutils \
        whois \
    && rm -rf /var/lib/apt/lists/*

# --- Locales (host-detected, passed as build args by `ocs rebuild`) ----------
# `ocs rebuild` detects the host's UTF-8-capable locales (`locale -a`) and
# its own LANG (as the default) and passes both here. Only what is requested
# (beyond glibc's built-in C.UTF-8 / POSIX) gets generated, and LANG is set
# so every door — especially the detached TUI's tmux pane — runs with a
# working UTF-8 locale (without it, e.g. typing 'ü' renders as '_').
ARG OCS_LOCALES="C.UTF-8"
ARG OCS_DEFAULT_LOCALE="C.UTF-8"
RUN needs="" ; \
    for l in ${OCS_LOCALES}; do \
        case "${l}" in C*|POSIX*) ;; *) needs="${needs} ${l}" ;; esac ; \
    done ; \
    if [[ -n "${needs}" ]]; then \
        apt-get update \
            && apt-get install -y --no-install-recommends locales \
            && for l in ${needs}; do printf '%s UTF-8\n' "${l}" >> /etc/locale.gen; done \
            && locale-gen \
            && rm -rf /var/lib/apt/lists/*; \
    fi
ENV LANG=${OCS_DEFAULT_LOCALE}

# --- user / group ----------------------------------------------------------
# Baked with the host's uid/gid (passed as build args by `ocs rebuild`). If
# they differ from a previously built base, `ensure_base_image` rebuilds this
# image, so the dev user always matches the active host user.
RUN if ! getent group ${GROUP_ID} > /dev/null 2>&1; then \
    groupadd -g ${GROUP_ID} dev; \
fi
RUN if ! getent passwd ${USER_ID} > /dev/null 2>&1; then \
    useradd -m -l -u ${USER_ID} -g ${GROUP_ID} --shell /bin/bash dev; \
fi

# --- workspace + user dirs ---------------------------------------------------
# /etc/opencode is the (run-time) ro mount point for config/opencode.jsonc.
RUN mkdir -p /etc/opencode
RUN mkdir -p \
        "${WORKSPACE_DIR}" \
        /home/dev/.local \
        /home/dev/.config \
        /home/dev/.cache \
    && chown -R "${USER_ID}:${GROUP_ID}" \
        "${WORKSPACE_DIR}" /home/dev/.local /home/dev/.config /home/dev/.cache

# --- git hook neutralization (H1) --------------------------------------------
# Every container starts with `core.hooksPath` pointing at /dev/null at the
# SYSTEM gitconfig scope. Consequences:
#   - In-container `git commit`/`add`/`push` never fire user/planted
#     hooks (they'd have to sit in `.git/hooks/` which is ro-mounted anyway).
#   - A pre-existing repo that has `core.hooksPath` set at the local scope
#     (`.git/config`) is still neutralized, because the system scope wins...
#     actually NOT — local scope overrides system scope in git's precedence.
#
# So the real defence is:
#   (a) the read-only bind overlay on `.git/hooks` (in bin/shared)
#   (b) the read-only bind overlay on `.git/config` (in bin/shared)
#   (c) this system-scope neutralization catches the case where the user's
#       own repo doesn't pin `core.hooksPath` but a sub-branch/alt-clone
#       resolves it to some unexpected location — belt and braces.
#
# The HOST-SIDE git (a different fs scope, different container) is unaffected
# — this only bakes the SYSTEM gitconfig of THIS container's image.
RUN git config --system core.hooksPath /dev/null

# --- headless xdg-open stub --------------------------------------------------
RUN printf '#!/bin/sh\nexit 0\n' > /usr/local/bin/xdg-open \
    && chmod +x /usr/local/bin/xdg-open

# --- glab (GitLab CLI) — pinned release .deb, sha256-verified ---------------
# Version-pinned (1.135.0) like the opencode CLI. The .deb is fetched from
# the GitLab project's GENERIC PACKAGE registry (stable API path, no apt
# third-party repo needed — apt.gitlab.com is not reachable from this build
# host). The sha256 is checked unless GLAB_SHA256 is "none" (mirrors the
# LSP-plugin pattern). Version-guard via `glab --version`, which prints
# "glab <version> (<commit>)" — the version is field $2. Single source:
# GLAB_VERSION + GLAB_SHA256 in bin/ocs-rebuild-container (passed as
# --build-args and stamped as the ocs-base-glab label; bump them whenever
# the glab bake changes — the base-API equivalent of TEST_API). The .deb
# depends only on git (already installed above), so `dpkg -i` needs no
# dependency resolution.
ARG GLAB_VERSION=1.135.0
ARG GLAB_SHA256="none"
RUN curl -fsSL -o /tmp/glab.deb \
      "https://gitlab.com/api/v4/projects/gitlab-org%2Fcli/packages/generic/glab/${GLAB_VERSION}/glab_${GLAB_VERSION}_linux_amd64.deb" \
    && if [ "${GLAB_SHA256}" != "none" ]; then \
         printf '%s  %s\n' "${GLAB_SHA256}" /tmp/glab.deb | sha256sum -c -; \
       else \
         echo "WARNING: GLAB_SHA256 unset — glab installed WITHOUT integrity check (see AGENTS.md)"; \
       fi \
    && dpkg -i /tmp/glab.deb \
    && rm -f /tmp/glab.deb \
    && glab_ver="$(glab --version | awk '{print $2}')" \
    && [ "${glab_ver}" = "${GLAB_VERSION}" ]

WORKDIR ${WORKSPACE_DIR}