# ==========================================================================
# opencode-base.Dockerfile — precompiled NEUTRAL "full" base
# (ocs-full).
#
# NOT a selectable profile (name does not match the Dockerfile.* glob).
# `ocs rebuild` builds it into the local image `ocs-full` BEFORE a
# `opencode-full`/`pi-full`/`codex-full`/`claude-full` profile build, so the
# expensive full toolchain (the dev apt set + the large pip
# data/office/PDF/OCR/sci stack) is installed ONCE per host and reused by
# EVERY full-profile project of ANY engine.
#
# Engine-specific in name only: like ocs-base (config/base.Dockerfile) this
# base carries NO engine CLI (no opencode, no pi, no codex, no claude) and NO
# plugin bake. It is the shared "full toolchain" floor that ALL full chains
# stand on:
#   - ocs-opencode-full (config/opencode-full.Dockerfile) = ocs-full + opencode CLI + LSP plugin
#   - ocs-pi-full       (config/pi.Dockerfile)             = ocs-full + Node + pi
#   - ocs-codex-full    (config/codex.Dockerfile)          = ocs-full + Node + codex
#   - ocs-claude-full   (config/claude.Dockerfile)         = ocs-full + Node + claude
# Together ocs-base + ocs-full make the full toolchain a 2-level
# precompile:
#   python:3.13-slim-bookworm  <-  ocs-base  <-  ocs-full  <-  engine base  <-  Dockerfile.<profile> (tail)
#
# The pyright pip package stays here (engine-neutral): pi-lens auto-detects
# pyright-langserver in EVERY full chain, and the opencode LSP plugin drives
# the same server. Only the opencode-specific plugin bake moved out.
#
# Rebuilt automatically when OCS_BASE_API changes (bump in
# bin/ocs-rebuild-container) or the host uid:gid changes (the dev user is
# baked with them in ocs-base).
# ==========================================================================

FROM ocs-base

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# Already in ocs-base (do NOT re-declare): build-essential, curl,
# ca-certificates, git, xdg-utils, gosu, procps, squid, tmux, iptables,
# iproute2, iputils-ping, netcat-openbsd, dnsutils, whois.

# Deliberately NOT installed (see AGENTS.md):
#   sudo — privilege-escalation; the red-team suite treats "sudo: not found" as the block
#   libreoffice*, pandoc, imagemagick, exiftool, …  — heavy native document tools
#   gdal-bin, libgdal-dev, proj-bin, libproj-dev, … — geospatial + HPC stack
#   tshark, wireshark-common — clashes with the firewall
#   torch, tensorflow, jax, transformers, cuda-* — GPU / DL stack
#   opencv* — not needed for this sandbox

# ============================================================================
# OS PACKAGES — the full dev toolchain (precompiled, shared, uid-agnostic)
# ============================================================================
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        \
        # Development / shell
        pkg-config \
        wget \
        shellcheck \
        \
        # CLI / search / file management
        coreutils \
        findutils \
        file \
        tree \
        rename \
        moreutils \
        parallel \
        fd-find \
        ripgrep \
        yq \
        xmlstarlet \
        \
        # Data-processing CLI
        csvkit \
        miller \
        \
        # Archives / compression / file detection
        tar \
        gzip \
        bzip2 \
        xz-utils \
        zstd \
        lz4 \
        zip \
        unzip \
        p7zip-full \
        unrar-free \
        libarchive-tools \
        libmagic1 \
        \
        # User / process / sandbox
        psmisc \
        \
        # Networking / sandbox
        net-tools \
        \
        # MySQL / database clients
        default-libmysqlclient-dev \
        mariadb-client \
        freetds-dev \
        \
        # PDF / document utilities
        poppler-utils \
        qpdf \
        mupdf-tools \
        ghostscript \
        \
        # OCR
        tesseract-ocr \
        tesseract-ocr-eng \
        tesseract-ocr-deu \
        tesseract-ocr-osd \
        \
        # Graphviz + fonts
        graphviz \
        fonts-dejavu \
        fonts-liberation \
        fonts-liberation2 \
        fonts-noto-core \
        fonts-noto-cjk \
        \
        # XML / HTML native dependencies
        libxml2-dev \
        libxslt1-dev \
        \
        # WeasyPrint / cairosvg / PDF rendering
        libpango-1.0-0 \
        libpangoft2-1.0-0 \
        libharfbuzz0b \
        libharfbuzz-subset0 \
        libfontconfig1 \
        libfreetype6 \
        libfreetype6-dev \
        libffi-dev \
        libcairo2 \
        \
        # Image / render native libs
        libjpeg62-turbo \
        libjpeg-dev \
        libpng16-16 \
        libpng-dev \
        libtiff-dev \
        libwebp-dev \
        libopenjp2-7-dev \
        libheif1 \
        \
    && rm -rf /var/lib/apt/lists/*

# fd-find ships as `fdfind` on Debian; symlink so `fd` works out of the box.
RUN if [ -x /usr/bin/fdfind ]; then \
        ln -sf /usr/bin/fdfind /usr/local/bin/fd; \
    fi

# ============================================================================
# PYTHON PACKAGES — data + office + PDF + HTML + OCR + ML (precompiled)
# Intentionally NO: torch/tf/jax/… GPU stack; xgboost; pyxlsb
#
# Version pinning (review 2026-11-04): evaluated and deferred. A pinned set
# must be captured with `pip freeze` from a WORKING full-stack build (Python
# 3.13, PyPI reachable) — environments without the installed stack (and the
# repo's own sandbox blocks PyPI egress) cannot produce a verified pin list,
# and pins copied from elsewhere would risk every `full` rebuild. Until a
# verified freeze is captured and committed, the build tracks the latest
# compatible release (the one documented exception: yearfrac, pinned below).
# ============================================================================
RUN python -m pip install --no-cache-dir --upgrade pip setuptools wheel \
    && python -m pip install --no-cache-dir \
        lifelines \
        \
        # DATABASES
        mysqlclient \
        PyMySQL \
        SQLAlchemy \
        alembic \
        psycopg[binary] \
        pymssql \
        redis \
        \
        # DATA / TABLES
        pandas \
        scipy \
        polars \
        pyarrow \
        pandera \
        openpyxl \
        xlsxwriter \
        xlrd \
        python-calamine \
        xlsx2csv \
        yearfrac==0.4.8 \
        formulas \
        xlcalculator \
        pyexcel-io \
        pyexcel-xlsx \
        python-dateutil \
        pytz \
        tzdata \
        \
        # VALIDATION / SERIALIZATION / CONFIG
        pydantic \
        pydantic-settings \
        PyYAML \
        toml \
        tomli \
        orjson \
        jsonschema \
        jsonpath-ng \
        jsonlines \
        jmespath \
        python-dotenv \
        \
        # HTTP / REST / API
        requests \
        httpx \
        urllib3 \
        aiohttp \
        websockets \
        \
        # MCP — Model Context Protocol + auth (v0.35: mcp SDK, FastMCP
        # servers/clients, OAuth 2.0/OIDC via Authlib, JWT via PyJWT)
        mcp \
        fastmcp \
        authlib \
        pyjwt \
        \
        # Professional dev toolchain (v0.36: tests/coverage/lint/format/
        # types/property-testing — the 2026 standard Python stack)
        pytest \
        pytest-cov \
        ruff \
        mypy \
        hypothesis \
        \
        # HTML / XML / SCRAPING
        beautifulsoup4 \
        lxml \
        html5lib \
        selectolax \
        feedparser \
        \
        # PDF
        pypdf \
        pypdfium2 \
        pdf2image \
        PyMuPDF \
        pdfplumber \
        pdfminer.six \
        pikepdf \
        pdfrw \
        borb \
        reportlab \
        weasyprint \
        fpdf2 \
        camelot-py \
        \
        # OCR
        pytesseract \
        \
        # OFFICE — python only (no libreoffice/pandoc)
        odfpy \
        python-docx \
        docx2txt \
        mammoth \
        docxcompose \
        docxtpl \
        python-docx-replace \
        docx2python \
        docx-mailmerge \
        python-pptx \
        pptx-tools \
        markdown \
        \
        # IMAGES / SVG / DOCUMENT SUPPORT
        Pillow \
        qrcode \
        cairosvg \
        svglib \
        \
        # ARCHIVES / FILES
        rarfile \
        py7zr \
        filetype \
        python-magic \
        \
        # TEXT / PARSING / SEARCH
        chardet \
        charset-normalizer \
        rapidfuzz \
        python-slugify \
        \
        # CALENDAR / TIME
        icalendar \
        humanize \
        \
        # CLI / TERMINAL
        rich \
        tqdm \
        click \
        typer \
        tabulate \
        great-tables \
        \
        # RETRIES / FILE WATCHING / SYSTEM
        tenacity \
        watchdog \
        psutil \
        \
        # SECURITY / CRYPTO / OFFICE-FILE PARSERS
        cryptography \
        bcrypt \
        passlib \
        msoffcrypto-tool \
        olefile \
        mail-parser \
        extract-msg \
        \
        # MARKDOWN / HTML CONVERSIONS
        markdown-it-py \
        mistune \
        markdownify \
        html2text \
        mdformat \
        python-frontmatter \
        markitdown \
        \
        # SCIENCE — cluster A: arrays / big-data
        xarray \
        dask \
        zarr \
        sparse \
        numexpr \
        \
        # SCIENCE — cluster B: plotting
        matplotlib \
        seaborn \
        plotly \
        bokeh \
        \
        # SCIENCE — cluster C: classical ML (xgboost dropped)
        scikit-learn \
        statsmodels \
        lightgbm \
        \
        # PYTHON LSP reference server — engine-neutral: pi-lens auto-detects
        # pyright-langserver in BOTH full chains (ocs-pi-full via
        # config/pi.Dockerfile), and the opencode community LSP plugin (baked
        # by config/opencode-full.Dockerfile, NOT here) drives the same
        # server. See AGENTS.md: "OpenCode LSP/Plugin — pyright + community plugin".
        pyright

WORKDIR ${WORKSPACE_DIR}