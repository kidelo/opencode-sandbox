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
#   tensorflow, jax, cuda-* — GPU / DL stack
#   torch is installed CPU-ONLY (from the official CPU wheel index — see the
#   TORCH CPU PRE-INSTALL layer below; docling needs it, and the PyPI Linux
#   torch wheel would drag the full CUDA stack). transformers rides in as a
#   docling-ibm-models dependency (CUDA-free).
#   opencv* — no separate opencv pin: opencv-python-headless rides in via
#   docling-ibm-models / rapidocr (rapidocr-onnxruntime reuses it — do NOT
#   install the non-headless opencv-python)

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
# TORCH CPU PRE-INSTALL — docling requirement, CUDA-free by construction
# ============================================================================
# docling (via docling-ibm-models) requires torch>=2.2.2,<3.0 + torchvision.
# The PyPI Linux torch wheel drags the FULL CUDA stack (cuda-toolkit,
# nvidia-cudnn-cu13 ~500 MB, nvidia-nccl-cu13 ~200 MB, …) — hundreds of MB of
# dead weight in a CPU sandbox. Pre-installing the +cpu wheels from the
# official PyTorch CPU wheel index BEFORE the main pip layer makes docling's
# dependency resolution see torch already satisfied (2.15.0+cpu satisfies
# <3.0,>=2.2.2), so pip never pulls the CUDA wheels. The CUDA guard layer
# after the main install fails the build if any nvidia-*/cuda-* package ever
# lands anyway. Version-free by the repo's pinning policy (tracks latest).
RUN python -m pip install --no-cache-dir --upgrade pip \
    && python -m pip install --no-cache-dir torch torchvision \
        --index-url https://download.pytorch.org/whl/cpu \
    && python -c "import torch; assert '+cpu' in torch.__version__, torch.__version__; print('torch CPU ok:', torch.__version__)"

# ============================================================================
# PYTHON PACKAGES — data + office + PDF + HTML + OCR + ML (precompiled)
# Intentionally NO: tf/jax GPU stack; xgboost; pyxlsb
# (torch IS here — CPU-only, pre-installed in the layer above)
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
        # Professional dev toolchain (v0.37: tests/coverage/lint/format/
        # types/property-testing + async/parallel/benchmark + code inspection
        # + docs + profiling + workflow — the 2026 standard Python stack)
        pytest \
        pytest-cov \
        pytest-asyncio \
        pytest-xdist \
        pytest-timeout \
        pytest-randomly \
        pytest-mock \
        pytest-benchmark \
        ruff \
        mypy \
        hypothesis \
        debugpy \
        freezegun \
        \
        # CODE INSPECTION
        vulture \
        deptry \
        radon \
        xenon \
        bandit \
        pip-audit \
        interrogate \
        \
        # DOCUMENTATION
        mkdocs \
        mkdocs-material \
        "mkdocstrings[python]" \
        griffe \
        \
        # PROFILING / PERFORMANCE
        pyinstrument \
        scalene \
        memray \
        \
        # DEVELOPMENT WORKFLOW
        pre-commit \
        nox \
        pip-tools \
        ipython \
        \
        # SQL ANALYSIS
        sqlfluff \
        sqlglot \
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
        # DOCUMENT AI / OCR — CPU (RapidOCR backend = onnxruntime CPU only;
        # torch+torchvision are ALREADY satisfied by the CPU pre-install
        # above, so no CUDA wheels resolve)
        "docling[rapidocr]" \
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
        ftfy \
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

# ============================================================================
# DOCLING MODEL BAKE — offline conversion in the sandbox
# ============================================================================
# Docling downloads its pipeline models on FIRST USE from Hugging Face
# (layout/tableformer/classifiers/code-formula) and modelscope.cn (RapidOCR) —
# both unreachable from the sandbox (default-deny egress + agent-dns: deny).
# Prefetch the DEFAULT model set into the image at build time and point
# DOCLING_ARTIFACTS_PATH at it (docling's documented offline mechanism — the
# env var is read on every converter start, no per-project setup needed).
# ~1.2 GB: layout-heron, tableformer, form-field + picture classifiers,
# code-formula, rapidocr det/cls/rec (ch, all ~52 v6 languages are covered by
# the single multilingual PP-OCRv6 checkpoints). Chart-extraction VLM models
# are NOT baked (on-demand, GB-sized) — chart extraction is the only default
# feature that still needs network on first use.
RUN docling-tools models download --output-dir /opt/ocs/docling-models \
    && python - <<'EOF'
import re, subprocess, sys
out = subprocess.run([sys.executable, "-m", "pip", "list", "--format=freeze"],
                     capture_output=True, text=True, check=True).stdout
bad = [ln for ln in out.splitlines()
       if re.match(r"^(nvidia-\w+-cu\d|cuda-|triton)", ln, re.I)]
if bad:
    sys.exit("CUDA runtime packages leaked into the CPU image: " + ", ".join(bad))
import torch
assert "+cpu" in torch.__version__, torch.__version__
print("CUDA guard ok: no nvidia-*-cu*/cuda-*/triton packages; torch", torch.__version__)
EOF

ENV DOCLING_ARTIFACTS_PATH=/opt/ocs/docling-models

# ============================================================================
# OFFLINE DOCUMENT BACKENDS — Apache Tika (headless JRE + server jar) +
# rapidocr-onnxruntime (v1 import compat) (precompiled)
# ============================================================================
# User document pipelines import these directly and the sandbox is offline at
# runtime, so every backend is baked here (this layer sits AFTER the big pip /
# docling layers so a rebuild reuses all of them from the Docker cache):
#   - Apache Tika: `from tika import parser` needs a Java runtime + the
#     tika-server-standard jar locally. tika-python's documented offline mode
#     is TIKA_SERVER_JAR (an absolute path is never downloaded) plus the
#     pinned TIKA_SERVER_JAR_SHA512 digest (verified without network).
#     default-jre-headless: headless JRE only — no X11/desktop/GPU stack.
#   - rapidocr_onnxruntime: provides the v1 `from rapidocr_onnxruntime import
#     RapidOCR` module (models ship inside the wheel — no download at first
#     use). Docling already pulls `rapidocr` + all Python deps (onnxruntime
#     CPU, opencv-python-headless, shapely, pyclipper, Pillow, PyYAML, tqdm),
#     so install ONLY the v1 package with --no-deps (avoids the non-headless
#     opencv-python it declares) and --ignore-requires-python (the wheel is
#     py3-none-any and works on 3.13 despite its `<3.13` metadata; verified
#     import + offline OCR).
#   - Already in the apt / pip layers above: tesseract-ocr (+ eng/deu/osd) +
#     pytesseract, PyMuPDF (fitz), pypdf, cv2 (opencv-python-headless), ftfy,
#     numpy, python-dotenv, extract-msg, rich.
#   - GPU guard: re-assert the CPU-only invariant (no CUDA/triton/
#     onnxruntime-gpu packages may land after the docling guard).
# USER_ID/GROUP_ID: the dev user's ids baked into ocs-base (passed by `ocs
# rebuild` as build args). Used to chown the Tika jar to dev — tika-python
# 3.4+ refuses a jar owned by another uid.
ARG USER_ID
ARG GROUP_ID
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        default-jre-headless \
    && rm -rf /var/lib/apt/lists/*

# Apache Tika server jar — pinned release + pinned SHA-512 (matches
# tika-python 3.4.0's own TikaServerJarDigests['3.3.2'] entry). The jar is
# chowned to the baked dev uid/gid and must not be group/other-writable:
# tika-python 3.4+ reads the jar only if its owner is the current uid and
# refuses a world/group-writable file (verified: root-owned jar → RuntimeError
# as dev). chmod 0644 keeps it readable and passes that check.
ARG TIKA_SERVER_VERSION=3.3.2
ARG TIKA_SERVER_SHA512=fb1f2fe57ac458b09d44d41d816f582e1d2fc93488acff6275caf414d8d5ef94e42166edc0b488dc2fb6ef3aa21fab62b107c43b9060385ff6d675e393c2c9e9
RUN mkdir -p /opt/ocs/tika \
    && curl -fsSL -o /opt/ocs/tika/tika-server-standard.jar \
         "https://repo1.maven.org/maven2/org/apache/tika/tika-server-standard/${TIKA_SERVER_VERSION}/tika-server-standard-${TIKA_SERVER_VERSION}.jar" \
    && printf '%s  %s\n' "${TIKA_SERVER_SHA512}" /opt/ocs/tika/tika-server-standard.jar \
         | sha512sum -c - \
    && chown "${USER_ID}:${GROUP_ID}" /opt/ocs/tika/tika-server-standard.jar \
    && chmod 0644 /opt/ocs/tika/tika-server-standard.jar

ENV TIKA_VERSION=${TIKA_SERVER_VERSION} \
    TIKA_SERVER_JAR=/opt/ocs/tika/tika-server-standard.jar \
    TIKA_SERVER_JAR_SHA512=${TIKA_SERVER_SHA512}

RUN python -m pip install --no-cache-dir "tika==3.4.0" \
    && python -m pip install --no-cache-dir --no-deps --ignore-requires-python \
         "rapidocr-onnxruntime==1.4.4" \
    && java -version \
    && python - <<'EOF'
import re, subprocess, sys
from rapidocr_onnxruntime import RapidOCR
from tika import parser
import cv2, fitz, ftfy, numpy, dotenv, extract_msg, pypdf, rich
out = subprocess.run([sys.executable, "-m", "pip", "list", "--format=freeze"],
                     capture_output=True, text=True, check=True).stdout
bad = [ln for ln in out.splitlines()
       if re.match(r"^(nvidia-\w+-cu\d|cuda-|triton|onnxruntime-gpu)", ln, re.I)]
if bad:
    sys.exit("GPU runtime packages leaked into the offline doc stack: " + ", ".join(bad))
print("offline document backends import ok (CPU-only)")
EOF

# ============================================================================
# LITELLM CLIENT + QDRANT — proxy models for Python scripts (v0.41, full only)
# ============================================================================
# User scripts embed / query via the host LiteLLM proxy (OpenAI-compatible
# /v1/chat/completions + /v1/embeddings) instead of running local models, so
# only the CLIENTS are baked here (no proxy server, no fastembed, no local
# embedding model weights — the sandbox stays offline at runtime; the proxy
# itself is reached through the intranet-endpoints firewall allowlist like
# any other model endpoint):
#   - litellm==1.114.2: `from litellm import completion, embedding` with
#     model="litellm_proxy/<model_name>" — the proxy endpoint + key come
#     from LITELLM_PROXY_API_BASE / LITELLM_PROXY_API_KEY (the entrypoint
#     derives the base from providers.litellm.settings.baseURL in the
#     project's config/opencode.jsonc at door time; `ocs init -c litellm`
#     injects the LITELLM_PROXY_API_KEY passthrough — see bin/ocs-init).
#     LITELLM_LOCAL_MODEL_COST_MAP + LITELLM_OFFLINE_MODE (below) pin the
#     SDK to its bundled cost map / local catalogs so an import or a
#     call never tries to fetch remote metadata (verified against a local
#     mock proxy: completion + embedding + trace headers, env and explicit
#     api_base/api_key routes both work).
#   - qdrant-client==1.20.1 + portalocker==4.5.0 (the local-mode file lock):
#     `QdrantClient(":memory:")` / a local path directory — single-process,
#     brute-force search; a Qdrant SERVER (Rust binary) is deliberately NOT
#     baked. Installed --no-deps: the wheel's numpy>=2.1 pin must NOT
#     upgrade the baked numpy 1.26.4 (yearfrac==0.4.8 requires numpy<2) —
#     the guard asserts numpy stays on 1.x.
#   - GPU guard re-asserted (same invariant as the docling / document
#     layers above): no nvidia-*/cuda-*/triton/onnxruntime-gpu packages.
ENV LITELLM_LOCAL_MODEL_COST_MAP=True \
    LITELLM_OFFLINE_MODE=True

RUN python -m pip install --no-cache-dir "litellm==1.114.2" \
    && python -m pip install --no-cache-dir --no-deps \
         "qdrant-client==1.20.1" "portalocker==4.5.0" \
    && python - <<'EOF'
import importlib.metadata as m, re, subprocess, sys
import numpy
assert numpy.__version__.split(".")[0] == "1", (
    "numpy upgraded to %s — yearfrac==0.4.8 requires numpy<2" % numpy.__version__)
import litellm
from litellm import completion, embedding
from qdrant_client import QdrantClient, models
assert callable(completion) and callable(embedding)
c = QdrantClient(":memory:")
c.create_collection("ocs-smoke", vectors_config=models.VectorParams(
    size=3, distance=models.Distance.COSINE))
c.upsert("ocs-smoke", points=[models.PointStruct(
    id=1, vector=[0.1, 0.2, 0.3], payload={"smoke": True})])
assert c.count("ocs-smoke").count == 1
c.close()
out = subprocess.run([sys.executable, "-m", "pip", "list", "--format=freeze"],
                     capture_output=True, text=True, check=True).stdout
bad = [ln for ln in out.splitlines()
       if re.match(r"^(nvidia-\w+-cu\d|cuda-|triton|onnxruntime-gpu)", ln, re.I)]
if bad:
    sys.exit("GPU runtime packages leaked into the LiteLLM/Qdrant layer: " + ", ".join(bad))
print("litellm %s + qdrant-client %s import ok (numpy %s, CPU-only)"
      % (m.version("litellm"), m.version("qdrant-client"), numpy.__version__))
EOF

WORKDIR ${WORKSPACE_DIR}