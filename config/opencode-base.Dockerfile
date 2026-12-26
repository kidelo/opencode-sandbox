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
#   tensorflow, jax, cuda-*, torch/torchvision — GPU / DL stack. torch and
#   docling were removed 26.12.2026 (docling's PDF/office layout work is
#   covered by Tika / pdfplumber / PyMuPDF; RapidOCR is image OCR only).
#   opencv* — no separate opencv pin: opencv-python-headless rides in via
#   rapidocr==3.10.1 (OpenVINO engine — do NOT install the non-headless
#   opencv-python, and never onnxruntime: the OpenVINO route is CPU-only)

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
# Intentionally NO: tf/jax GPU stack; xgboost; pyxlsb; torch/docling
# (torch + docling removed 26.12.2026 — see the header comment above; the
# former torch CPU pre-install layer and CUDA guard are gone with them).
#
# Version pinning: pinned freeze config/requirements-full.txt (2026-12-26,
# plan §7) — the verified refresh-build result. yearfrac/xlcalculator and
# markitdown were removed during the refresh: yearfrac's setup.py forces
# numpy<2 and xlcalculator pulls the broken yearfrac==0.4.4 (invalid
# `numpy>=1.14.*`); markitdown pulls magika, which hard-depends on
# onnxruntime. formulas (wheel, numpy-2 compatible) covers spreadsheet
# calculation. Do not patch versions by hand — regenerate the freeze.
# ============================================================================
# Pinned freeze (26.12.2026, plan §7): install config/requirements-full.txt.
# The PyMuPDF trio (canonical freeze names: pymupdf, pymupdf_layout,
# pymupdf4llm) is held out of this layer and installed --no-deps below,
# so PyMuPDF >= 2.0.0's onnxruntime hard dependency never resolves. All other
# entries install with deps; the freeze is the single source of truth.
COPY requirements-full.txt /opt/ocs/requirements-full.txt
RUN python -m pip install --no-cache-dir --upgrade pip setuptools wheel \
    && grep -viE '^(pymupdf|pymupdf_layout|pymupdf4llm)==' /opt/ocs/requirements-full.txt > /tmp/requirements-main.txt \
    && python -m pip install --no-cache-dir -r /tmp/requirements-main.txt

# ============================================================================
# PyMuPDF — --no-deps, OpenVINO-only invariant (plan §6.4)
# ============================================================================
# PyMuPDF >= 2.0.0 hard-depends on onnxruntime, which must NOT enter this
# image (RapidOCR runs on the OpenVINO engine; see the backend layer
# below). Install PyMuPDF + its pure-Python layout companions with
# --no-deps (extracted from config/requirements-full.txt); the remaining
# declared deps are already in the freeze (networkx, psutil, tabulate, PyYAML). No onnxruntime, ever — if a
# future PyMuPDF smoke needs it, fall back to PyMuPDF==1.26.5 (no deps)
# instead of installing it.
RUN grep -iE '^(pymupdf|pymupdf_layout|pymupdf4llm)==' /opt/ocs/requirements-full.txt > /tmp/requirements-pymupdf.txt \
    && python -m pip install --no-cache-dir --no-deps -r /tmp/requirements-pymupdf.txt \
    && python - <<'EOF'
import importlib.util, sys
import fitz
doc = fitz.open()
page = doc.new_page()
page.insert_text((72, 72), "ocs pymupdf smoke")
doc.save("/tmp/pymupdf-smoke.pdf")
doc.close()
assert "ocs pymupdf smoke" in fitz.open("/tmp/pymupdf-smoke.pdf").load_page(0).get_text()
assert importlib.util.find_spec("onnxruntime") is None, "onnxruntime must not be installed"
print("PyMuPDF smoke ok:", fitz.__doc__.splitlines()[0])
EOF

# ============================================================================
# OFFLINE DOCUMENT BACKENDS — Apache Tika (headless JRE + server jar) +
# RapidOCR on the OpenVINO engine (precompiled)
# ============================================================================
# User document pipelines import these directly and the sandbox is offline at
# runtime, so every backend is baked here (this layer sits AFTER the big pip
# layer so a rebuild reuses it from the Docker cache):
#   - Apache Tika: `from tika import parser` needs a Java runtime + the
#     tika-server-standard jar locally. tika-python's documented offline mode
#     is TIKA_SERVER_JAR (an absolute path is never downloaded) plus the
#     pinned TIKA_SERVER_JAR_SHA512 digest (verified without network).
#     default-jre-headless: headless JRE only — no X11/desktop/GPU stack.
#   - RapidOCR (image OCR only — PDF/office layout extraction was docling,
#     removed 26.12.2026): `from rapidocr import RapidOCR` (models ship
#     inside the wheel — no download at first use). Pinned in
#     config/requirements-full.txt (installed with deps there:
#     opencv-python-headless, shapely, pyclipper, Pillow, PyYAML, tqdm,
#     omegaconf). The engine is selected per stage via
#     `params={"Det.engine_type": EngineType.OPENVINO, ...}` (params values
#     for engine_type must be EngineType enums — ParseParams.update_batch);
#     OpenVINOInferSession hardcodes device_name="CPU". onnxruntime is NOT
#     installed (the former default engine) — the smoke below asserts its
#     absence, and the OpenVINO OCR smoke is the proof the engine is wired.
#   - Already in the apt / pip layers above: tesseract-ocr (+ eng/deu/osd) +
#     pytesseract, PyMuPDF (fitz, --no-deps layer above), pypdf, cv2
#     (opencv-python-headless), ftfy, numpy, python-dotenv, extract-msg, rich.
#   - GPU guard: re-assert the CPU-only invariant (no CUDA/triton/
#     onnxruntime-gpu packages may land after the main pip layer).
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

# tika / rapidocr / openvino install from config/requirements-full.txt
# (main freeze layer above); this layer only smokes them.
RUN java -version \
    && python - <<'EOF'
import importlib.util, re, subprocess, sys
import cv2, fitz, ftfy, numpy, dotenv, extract_msg, pypdf, rich
from PIL import Image, ImageDraw
from rapidocr import EngineType, RapidOCR
from tika import parser

# OpenVINO engine smoke: OCR a generated test image, require non-empty text.
img = Image.new("RGB", (640, 160), "white")
ImageDraw.Draw(img).text((40, 60), "HELLO 123", fill="black")
img.save("/tmp/rapidocr-smoke.png")
result = RapidOCR(params={
    "Det.engine_type": EngineType.OPENVINO,
    "Cls.engine_type": EngineType.OPENVINO,
    "Rec.engine_type": EngineType.OPENVINO,
})("/tmp/rapidocr-smoke.png")
assert result.txts, "RapidOCR (OpenVINO) returned no text for the smoke image"
print("RapidOCR OpenVINO smoke ok:", result.txts)
assert importlib.util.find_spec("onnxruntime") is None, "onnxruntime must not be installed"
out = subprocess.run([sys.executable, "-m", "pip", "list", "--format=freeze"],
                     capture_output=True, text=True, check=True).stdout
bad = [ln for ln in out.splitlines()
       if re.match(r"^(nvidia-\w+-cu\d|cuda-|triton|onnxruntime)", ln, re.I)]
if bad:
    sys.exit("GPU/onnxruntime packages leaked into the offline doc stack: " + ", ".join(bad))
print("offline document backends import ok (CPU-only, OpenVINO OCR)")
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
#   - litellm==1.115.1 (with deps): `from litellm import completion,
#     embedding` with model="litellm_proxy/<model_name>" — the proxy
#     endpoint + key come from LITELLM_PROXY_API_BASE /
#     LITELLM_PROXY_API_KEY (the entrypoint derives the base from
#     providers.litellm.settings.baseURL in the project's
#     config/opencode.jsonc at door time; `ocs init -c litellm` injects
#     the LITELLM_PROXY_API_KEY passthrough — see bin/ocs-init).
#     LITELLM_LOCAL_MODEL_COST_MAP + LITELLM_OFFLINE_MODE (below) pin the
#     SDK to its bundled cost map / local catalogs so an import or a
#     call never tries to fetch remote metadata (verified against a local
#     mock proxy: completion + embedding + trace headers, env and explicit
#     api_base/api_key routes both work).
#   - qdrant-client==1.21.0 + portalocker==4.5.0 (the local-mode file lock),
#     installed WITH deps: `QdrantClient(":memory:")` / a local path
#     directory — single-process, brute-force search; a Qdrant SERVER
#     (Rust binary) is deliberately NOT baked. The numpy-2 move (26.12.2026)
#     removes the former --no-deps guard: qdrant-client 1.21.0 requires
#     numpy>=2.1.0 on Python 3.13, satisfied by the numpy 2.x in
#     config/requirements-full.txt.
#   - GPU guard re-asserted (same invariant as the document layers above):
#     no nvidia-*/cuda-*/triton/onnxruntime packages.
ENV LITELLM_LOCAL_MODEL_COST_MAP=True \
    LITELLM_OFFLINE_MODE=True

# litellm / qdrant-client / portalocker install from
# config/requirements-full.txt (main freeze layer above); this layer only
# smokes them.
RUN python - <<'EOF'
import importlib.metadata as m, importlib.util, re, subprocess, sys
import numpy
assert numpy.__version__.split(".")[0] == "2", (
    "numpy must be 2.x (qdrant-client 1.21.0 requires numpy>=2.1.0), got %s"
    % numpy.__version__)
assert importlib.util.find_spec("onnxruntime") is None, "onnxruntime must not be installed"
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
       if re.match(r"^(nvidia-\w+-cu\d|cuda-|triton|onnxruntime)", ln, re.I)]
if bad:
    sys.exit("GPU/onnxruntime packages leaked into the LiteLLM/Qdrant layer: " + ", ".join(bad))
print("litellm %s + qdrant-client %s import ok (numpy %s, CPU-only)"
      % (m.version("litellm"), m.version("qdrant-client"), numpy.__version__))
EOF

WORKDIR ${WORKSPACE_DIR}
