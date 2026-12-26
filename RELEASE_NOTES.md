# Release notes

The **living** release document for the `opencode-sandbox` fork.

**Update this file on every push** — newest release on top, one section per
release (see AGENTS.md → "Release notes"). When publishing on GitHub: paste
the newest section into the release body and tag `RELEASE_v<X.Y>-KIDELO`.

Last published GitHub releases: `RELEASE_v0.47-KIDELO` (2026-12-26),
`RELEASE_v0.46-KIDELO` (2026-12-26),
`RELEASE_v0.45-KIDELO` (2026-12-26),
`RELEASE_v0.44-KIDELO` (2026-12-26),
`RELEASE_V0.43-KIDELO` (2026-12-21),
`RELEASE_V0.39-KIDELO` (2026-12-18),
`RELEASE_V0.38-KIDELO` (2026-12-16),
`RELEASE_V0.37-KIDELO` (2026-12-12),
`RELEASE_V0.36-KIDELO` (2026-12-11),
`RELEASE_V0.35-KIDELO` (2026-12-11),
`RELEASE_V0.34-KIDELO` (2026-12-11),
`RELEASE_V0.33-KIDELO` (2026-12-07),
`RELEASE_V0.32-KIDELO` (2026-12-07),
`RELEASE_V0.28-KIDELO` (2026-12-06),
`RELEASE_V0.27-KIDELO` (2026-12-06),
`RELEASE_V0.26-KIDELO` (2026-12-06),
`RELEASE_V0.25-KIDELO` (2026-12-06),
`RELEASE_V0.24-KIDELO` (2026-12-06),
`RELEASE_V0.23-KIDELO` (2026-12-06),
`RELEASE_V0.18-KIDELO` (2026-12-04),
`RELEASE_V0.17-KIDELO` (2026-11-30),
`RELEASE_V0.16-KIDELO` (2026-11-30),
`RELEASE_V0.15-KIDELO` (2026-11-23),
`RELEASE_V0.14-KIDELO` (2026-11-23),
`RELEASE_V0.11-KIDELO` (2026-11-21),
`RELEASE_V0.9-KIDELO` (2026-11-04),
`RELEASE_V0.8.2-KIDELO`, `RELEASE_V0.8.1-KIDELO`, `RELEASE_V0.8-KIDELO`,
`RELEASE_V0.7.2-KIDELO` and `RELEASE_V0.7-KIDELO`
(the latter five all 2026-11-03); v0.7.1 ships in the v0.7.2 push.
Releases v0.2–v0.6 and v0.12–v0.13 below are local milestones shipped in the
repo without GitHub release tags. v0.19–v0.22 and v0.10 carry local git tags
but have no published GitHub release.

---
## v0.47 — `ocs tui --detach` picks up `insecure-tls:` changes (stale detached-container env)

**Highlights**

- **`--detach` no longer ignores `insecure-tls:` edits on a running container.** Root cause (reproduced on `sandboxes/tlse2e`, `insecure-tls: on`): a fresh `docker run` derives `ocs-env.txt` and the entrypoint exports `NODE_TLS_REJECT_UNAUTHORIZED=0` into the first tmux server snapshot, so fresh detach and non-detach both worked. But re-running `ocs tui --detach` against a *running* container was a no-op, and bind mounts are only re-resolved on `docker start` (derive commits by atomic rename), so the pane kept the creation-time `OCS_INSECURE_TLS` — flipping `off → on` left a self-signed LiteLLM proxy rejected in detach while non-detach worked. Fix in `bin/ocs-interactive`: (1) `NODE_TLS_REJECT_UNAUTHORIZED=0` is now passed explicitly to the pane via `tmux new-session -e` (fresh `OPCODE_CMD` and `detach_start_session()`), independent of the server snapshot; (2) before reusing a running detached container, its `/etc/ocs-env.txt` sha256 is compared against the freshly derived host file — on mismatch the container is stopped/removed and recreated. No image/`TEST_API`/`OCS_BASE_API` bump (host-side door script only; no rebuild needed).
- Docs synced in the same change: README (extra-hardening table), HOWTO (TLS troubleshooting), `config/ARCHITECTURE.md` (litellm subsection), `config/opencode-sandbox-config.yaml` (knob comment), AGENTS.md (detach surface description).

**Upgrade steps**

- None — the next `ocs tui --detach` invocation applies the fix automatically (a running detached container with a stale derived env is recreated once, then reused normally).

**Breaking changes**

- None.

**Verification**

- Repro before fix: `insecure-tls: on` fresh detach → pane `NODE_TLS_REJECT_UNAUTHORIZED=0`; flip to `off` + re-run `--detach` → no-op, pane still `on`, container `/etc/ocs-env.txt` still `on`. After fix: `off` baseline pane has no `NODE_TLS...`; flip to `on` + re-run `--detach` → "has stale config … recreating it", new opencode process has `NODE_TLS_REJECT_UNAUTHORIZED=0`; killing the tmux session and re-running `--detach` (`detach_start_session`) also yields `NODE_TLS_REJECT_UNAUTHORIZED=0` in the new pane. `docker start` of a stopped container already re-resolved the bind (verified). `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` clean.

**Release metadata**

- Tag (pending publish): `RELEASE_v0.47-KIDELO`
- Date: 2026-12-26
- Commit: `<filled in the mark-published commit>`

---
## v0.46 — DCP plugin fixed in both bases, planning-with-files plugin, tmux truecolour fix, Muse Glimmer 1.5 standard model

**Highlights**

- **DCP plugin load failure fixed (both opencode bases).** Three bugs: both templates pointed at the non-existent `/opt/ocs/opencode-dynamic-context-pruning` (the bake extracts to `/opt/ocs/opencode-dcp`); the tarball was extracted bare — `dist/index.js` externalizes `@opencode-ai/plugin` and failed with `ERR_MODULE_NOT_FOUND`; and `ensure_base_image()` built `_dcp_flags` but never expanded them in `docker build`, so `DCP_SHA256` always fell back to `none`. Both templates now use `file:///opt/ocs/opencode-dcp`; both Dockerfiles install the runtime deps in two steps (`npm install --omit=dev --ignore-scripts --legacy-peer-deps`, then `npm install --no-save … '@opencode-ai/plugin@^1.18.29'`) plus a build-time `node` import smoke; `bin/ocs-rebuild-container` passes `DCP_SHA256` for both bases with `ocs-opencode-minimal-dcp` / `ocs-opencode-full-dcp` reuse labels. `OCS_BASE_API` 31→32. Verified: `DCP OK [ 'default' ]` in both rebuilt bases, 0 `failed to load plugin` (except the expected minimal-only LSP entry) in a fresh minimal container, `compress` tool executed live.
- **planning-with-files plugin baked into both opencode bases** (`OthmanAdi/planning-with-files`, npm `opencode-planning-with-files` v1.2.3): per-turn plan injection, write reminders, compaction flush, session-idle completion gate, `pwf_init`/`pwf_status`/`pwf_check` tools. Single `npm install` (only runtime dep `zod`) + build-time import smoke; `PWF_VERSION`/`PWF_SHA256` single source in `bin/ocs-rebuild-container`, `ensure_pwf_plugin_tarball()`, `ocs-opencode-minimal-pwf` / `ocs-opencode-full-pwf` reuse labels, `file:///opt/ocs/opencode-planning-with-files` in both templates. Paired with the seeded OpenCode-native `planning-with-files` skill and `pwf` / `pwf-status` commands (13 skills, 7 commands total). Verified: `PWF OK [ 'PlanningWithFiles', 'default' ]` in both bases, `pwf_status` executed live.
- **Default agents now picker-visible.** All five `config/default-agents/*.md` changed from `mode: subagent` to `mode: all` (only the built-in `build`/`plan` were `primary`, so the TUI picker hid the custom agents) and the unsupported `temperature:` frontmatter was dropped.
- **tmux truecolour / attach fix** (`bin/ocs-interactive`): host `TERM` values outside the container's 12-entry terminfo set (alacritty, ghostty, kitty, wezterm, foot, …) are normalized to `xterm-256color` (without a loadable terminfo the tmux client renders nothing); `term_is_truecolor()` now also accepts `xterm*`/`tmux*`/`screen*` without `COLORTERM`, so MobaXterm (`TERM=xterm`) and host-tmux (`TERM=tmux-256color`) take the `terminal-features …:RGB` path. Verified empirically with `38;2;`/`48;2;` sequences for all four host environments.
- **Standard model is now `muse-glimmer-1.5:latest`** (Ollama, context fixed at `131072`, output `16384`) — first catalog entry in both `config/opencode.jsonc` and `config/opencode.litellm.jsonc` so pi/codex/claude first-entry fallbacks stay on the standard model; both Qwen4 catalog entries removed from both templates (the LiteLLM template's `litellm/qwen-ollama` pins are untouched). Docs synced (README/HOWTO/AGENTS/ARCHITECTURE/config template).

**Upgrade steps**

- Run `ocs rebuild` on opencode projects — both `ocs-opencode-minimal` and `ocs-opencode-full` re-bake once (host needs internet at rebuild time only for the plugin tarballs; the sandbox stays offline). Existing seeded `.opencode/agents/*.md` with `mode: subagent` are not overwritten (per-file missing-only seeding) — delete the stale seeded files once to pick up `mode: all`.

**Breaking changes**

- The Qwen4 catalog entries are gone; projects pinning `Qwen4 …` must switch to `ollama/muse-glimmer-1.5:latest` (or another catalog entry). DCP's config path remains `$OPENCODE_CONFIG_DIR/dcp.jsonc` (unchanged).

**Verification**

- Full rebuild (`./ocs rebuild`) and minimal rebuild (`./ocs rebuild test02`) both EXIT=0; `opencode v2.6.7`; node import smokes `DCP OK [ 'default' ]` and `PWF OK [ 'PlanningWithFiles', 'default' ]` in both bases. Fresh minimal-container E2E: all 5 agents `mode: all`, 7 commands, 13 skills incl. `planning-with-files/SKILL.md`, 0 `failed to load plugin`, `opencode run -m ollama/muse-glimmer-1.5:latest` rc=0 with `pwf_status` and `compress` tools executed. tmux pty probes: RGB passthrough (`38;2;`/`48;2;`, 0× 256-palette) for `xterm-256color`, `tmux-256color`, `xterm` and normalized alacritty/ghostty/kitty values. `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` clean; both JSONC templates parse.

**Release metadata**

- Tag (published): `RELEASE_v0.46-KIDELO` (2026-12-26)
- Date: 2026-12-26
- Commit: `f5e51e6`

---
## v0.45 — Review/Python default skills (waybarrios + Jeffallan)

**Highlights**

- **7 Review/Python skills added to the default seeds** (`config/default-skills/`, now 11 skills total), seeded per-file missing-only on every door run like the existing pack — no image rebuild or `OCS_BASE_API`/`TEST_API` bump (host-side seed only):
  - From `waybarrios/opencode-power-pack` (567★, MIT/Apache-2.0, OpenCode 1+2 + Codex): `code-review`, `code-reviewer`, `security-review`, `code-quality`, `code-architect`, and `differential-review` (with its `methodology.md`, `adversarial.md`, `reporting.md`, `patterns.md` companions referenced by its `SKILL.md`).
  - From `Jeffallan/claude-skills` (12,802★, MIT): `python-pro` (with its `references/{async-patterns,packaging,standard-library,testing,type-system}.md`).
  - Codex-only `agents/openai.yaml` sidecars were dropped (unreferenced by the `SKILL.md` files); the duplicate Jeffallan `code-reviewer`/`security-reviewer` were not taken.
- Docs synced in the same change: README “Custom agents & skills”, HOWTO §8.1 (agents/skills/commands list), and AGENTS.md’s default-seeds bullet now describe the 11-skill set and the every-door-run missing-only seeding (previously: first-run-only `reviewer` + `todo-workflow`).

**Upgrade steps**

- None — next door run (`ocs start`/`tui`/`run`/`test`) seeds the 7 new skill dirs into `<workspace>/.opencode/skills/` automatically. Existing user edits are preserved; a deleted default is restored.

**Breaking changes**

- None.

**Verification**

- Frontmatter checked for all 11 skills (`name` == directory name, non-empty `description`); no Claude-tool references in the selected skill bodies. Fresh probe workspace seeded 30 files (5 agents + 5 commands + 20 skill files); edit to `python-pro/SKILL.md` preserved on re-seed, deleted `code-review/SKILL.md` restored, 0 `agents/openai.yaml` seeded. `opencode --standalone --print-logs debug agents` (v2.6.7) rc=0: 12 agents listed with correct `edit`/`shell` denies on the 4 read-only agents, `.opencode/skills` watcher started, `command.updated` present, no skill errors. `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` clean. No image rebuild needed (seed-only change).

**Release metadata**

- Tag (published): `RELEASE_v0.45-KIDELO` (2026-12-26)
- Date: 2026-12-26
- Commit: `d4102e1`

---
## v0.44 — OpenCode 2.6.7, pinned Python freeze (numpy 2.x), autonomous-engineering agent pack

**Highlights**

- **OpenCode 2.4.4 → 2.6.7** (`OPENCODE_BUILD_VERSION` in `bin/ocs-rebuild-container`, `ARG OPENCODE_BUILD_VERSION` in both opencode base Dockerfiles): V1 `enabled_providers` replaced by the V2 `policies` gate (deny `*`, then allow `ollama` — verified on 2.6.7: `opencode models` lists only the configured providers; the LiteLLM variant allows `ollama` + `litellm`), plus `compaction` (`auto`, `buffer: "20%"`), explicit read-only `plan` primary agent, `tool_output` limits (2000 lines / 51200 bytes), `media.image` (`auto_resize`, 2048×2048), `warming: false`, and the catalog rename `lfm3:1.7b-q8_0` → `lfm3:1.7b`. Both templates validate against the live `https://opencode.ai/config.json` schema.
- **Python stack refreshed and frozen** (`config/requirements-full.txt`, generated 2026-12-26, 407 pins, case-insensitive sorted, no `--require-hashes`): the unpinned refresh-build was installed with deps (Python 3.13/bookworm) and frozen, then installed in one `pip install --requirement` layer — the PyMuPDF trio (`pymupdf`, `pymupdf_layout`, `pymupdf4llm` at 2.3, extracted from the same file by canonical `pip freeze` names) separately with `--no-deps` because PyMuPDF ≥ 2.0 hard-depends on `onnxruntime`. numpy 1.x → **2.5.5**; `networkx` now explicit. Removed: `torch`/`torchvision`, `docling`, `onnxruntime` (incl. `markitdown` → `magika` → `onnxruntime` chain), `yearfrac` (its `setup.py` declares a real `numpy>=1.14,<2` constraint) and `xlcalculator` (pulls the broken `yearfrac==0.4.4` sdist). OCR is now **CPU-only RapidOCR 3.10.1 on OpenVINO 2026.5.1** (`EngineType.OPENVINO`), Tika 3.4.0, LiteLLM 1.115.1, Qdrant client 1.21.0 + portalocker 4.5.0. `OCS_BASE_API` 27→31 (freeze layer set), `TEST_API` 24→25.
- **tini signal fix:** `compute_cap_flags()` adds `--cap-add KILL` so tini (PID 1, `--cap-drop=ALL`) can forward signals to dev-owned children — no more `[FATAL] Unexpected error when forwarding signal: 'Operation not permitted'` (CapBnd now `00000000000010e2`).
- **Autonomous-engineering agent pack** (default seeds, replaces the old `reviewer` + `todo-workflow` defaults): agents `strategist`, `architect`, `researcher`, `reviewer` (read-only, `edit`/`shell` denied via `permissions:`) + `implementer` (unrestricted); skills `architecture-quality`, `implementation-quality`, `plan-optimization`, `strategic-thinking` as `<id>/SKILL.md` dirs; commands `review`, `improve`, `challenge`, `audit`, `architecture` (`agent: build`). `seed_workspace_opencode()` is now recursive, includes `default-commands`, and seeds per-file missing-only on every door run (user edits preserved, deleted defaults restored). `AGENTS.md` carries the pack's autonomous-engineering guidelines.
- **Detached-tmux truecolour:** `term_is_truecolor()` gate broadened (`*kitty*`, `ghostty`, `st`, `contour*`, `konsole`, `gnome`, `COLORTERM=truecolour` variants) and the fallback attach now passes `-e TERM` (no `COLORTERM`), so the TUI no longer falls back to a 16-colour `xterm` pane. Host-only change in `bin/ocs-interactive`; the `xterm-256color` handshake (client TERM + `terminal-features …:RGB`) verified to pass `38;2` through; kitty/ghostty attach still needs an in-image terminfo entry (not yet baked — follow-up).
- Docs synced in the same change (README/HOWTO/AGENTS/ARCHITECTURE/config template): Docling/torch/numpy-1.x wording replaced by the freeze/OpenVINO description, `enabled_providers` → `policies`, CapBnd corrected to `…10e2`.

**Upgrade steps**

- Any project: one `ocs rebuild` re-bakes the opencode CLI (2.6.7) and, for `*-full` projects, `ocs-full`/`ocs-opencode-full` once (`OCS_BASE_API` 27→31). Rebuilt containers then seed the new agent pack into `<workspace>/.opencode/` automatically — existing user edits in `.opencode/` are preserved, missing files appear. `ocs test` re-bakes the `-test` image once (`TEST_API` 24→25).

**Breaking changes**

- The `ocs-full` Python stack is a pinned freeze on numpy 2.x: `torch`/`torchvision`, `docling`, `onnxruntime`/`markitdown`, `yearfrac` and `xlcalculator` are gone. Scripts importing them need a different stack (PyMuPDF `pypdfium2` for PDF rendering, RapidOCR/OpenVINO for OCR).
- `config/opencode.jsonc` / `opencode.litellm.jsonc` templates use `policies` instead of `enabled_providers` (OpenCode 2.6.7 still accepts the deprecated key, but new projects get `policies`).
- Default seeds are now refreshed on every door run (missing files only), not first-run only — a deleted default agent/skill/command reappears on the next door run.
- Catalog id `lfm3:1.7b-q8_0` renamed to `lfm3:1.7b` (the `-q8_0` tag does not exist on ollama.com).

**Verification**

- Freeze reproduction in an isolated `python:3.13-slim-bookworm` container (canonical greps, main minus PyMuPDF trio + trio `--no-deps`): `install_main_rc=0`, `install_pymupdf_rc=0`, regenerated freeze `407` == expected `407`, diff empty, `onnxruntime` absent, numpy 2.5.5. Python-3.13 dry-run audit: both dry-runs rc=0 (no resolver conflicts), 398 wheels + 5 sdists (`mysqlclient` covered by `pkg-config` + `default-libmysqlclient-dev`).
- `ocs rebuild` (2026-12-26): `ocs-base`, `ocs-full`, `ocs-opencode-full` and the per-project image all built, rc=0. Post-rebuild: `opencode v2.6.7`, CapBnd `00000000000010e2`, no tini `[FATAL]`, numpy 2.5.5, PyMuPDF 2.3, RapidOCR/OpenVINO, qdrant `:memory:` round-trip, `onnxruntime` absent. Seeded probe workspace: `opencode --standalone debug agents` lists all 5 custom agents with the correct `edit`/`shell` denies, `--print-logs` shows `.opencode/skills` watchers + `command.updated`. `ocs test`: **31 passed, 0 failed, 1 skipped** (rc=0, incl. AI cases 08/09/31 against the live ollama endpoint). `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` clean.

**Release metadata**

- Tag (published): `RELEASE_v0.44-KIDELO` (2026-12-26)
- Date: 2026-12-26
- Commit: `5b302ce`

---
## v0.43 — DCP `COPY` filename fix + README/AGENTS consolidation

**Highlights**

- **DCP plugin build fix:** `config/opencode-full.Dockerfile` copied `opencode-dcp.tar.gz`, but `ensure_dcp_plugin_tarball()` writes `config/plugin-dcp.tar.gz` (the LSP/LiteLLM naming pattern) — an `ocs-opencode-full` build from a clean checkout failed at that `COPY`. Dockerfile now copies `plugin-dcp.tar.gz`; the matching comment in `bin/ocs-rebuild-container` was corrected. No `OCS_BASE_API` bump needed (same layer, same content, same reuse labels); no `TEST_API` bump (`Dockerfile.test` copies no DCP tarball).
- **README.md consolidated:** the four long plugin/toolchain paragraphs collapsed into a plugin table (LSP / LiteLLM / DCP) plus one `full`-toolchain paragraph; the project-layout tree now lists the precompiled engine bases and the `default-agents/` / `default-skills/` seeds.
- **AGENTS.md consolidated:** contents index added; the six pi-extension bullets collapsed into one version table; the duplicated `seccomp` host-side sentence in Extra hardening removed.

**Upgrade steps**

- Any `full`-profile opencode project: one `ocs rebuild <project>` re-bakes `ocs-opencode-full` once if the cached base predates the fix (hosts whose base was already built after the fix — as verified here — just rebuild the thin per-project tail). `minimal` projects: nothing changes.

**Breaking changes**

- None — build fix + documentation only.

**Verification**

- `ocs rebuild` on the self-hosted `opencode-full` project (2026-12-21): all three precompiled bases reused, per-project image `ocs-opencode-sandbox-378aeb` built cleanly; image check shows `opencode v2.4.4` with `opencode-dcp`, `opencode-plugin-litellm` and `opencode-v2-lsp-support` under `/opt/ocs/`. `ocs test` deterministic cases 01–07 PASS (run aborted by a local 520 s timeout inside AI case 08 — no FAIL; the suite previously passed 30/0/2 on this profile). `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` clean.

**Release metadata**

- Tag (published): `RELEASE_V0.43-KIDELO` (2026-12-21)
- Date: 2026-12-21
- Commit: `9fa32a2`

---
## v0.40 — Offline document backends in `ocs-full`: Apache Tika + `rapidocr_onnxruntime` (CPU-only)

**Highlights**

- **Apache Tika baked offline into the neutral `ocs-full`** (inherited by every `*-full` chain): `tika==3.4.0` Python client + `default-jre-headless` (headless JRE only — no X11/desktop/GPU stack) + the pinned, sha512-verified `tika-server-standard-3.3.2.jar` at `/opt/ocs/tika/tika-server-standard.jar` (the digest matches tika-python 3.4.0's `TikaServerJarDigests['3.3.2']`). `ENV TIKA_SERVER_JAR` (absolute path — never downloaded) + `TIKA_SERVER_JAR_SHA512` select tika-python's documented offline mode, so `from tika import parser; parser.from_file(...)` starts the local server and parses with no network. The jar is chowned to the baked dev uid/gid + `0644`: tika-python 3.4+ refuses a jar owned by another uid or group/other-writable (verified: root-owned jar → `RuntimeError` as dev).
- **`rapidocr_onnxruntime` v1 import restored** — `from rapidocr_onnxruntime import RapidOCR` now works in `ocs-full`: `rapidocr-onnxruntime==1.4.4` installed with `--no-deps --ignore-requires-python` (the wheel is `py3-none-any` and works on Python 3.13 despite its `<3.13` metadata; models ship inside the wheel, so no first-use download). `--no-deps` reuses the existing CPU `onnxruntime` + `opencv-python-headless` + `shapely`/`pyclipper`/`Pillow`/`PyYAML`/`tqdm` from the docling stack — no duplicate non-headless `opencv-python` gets pulled.
- **No GPU dependency** — CPU-only `onnxruntime` (providers: `AzureExecutionProvider`, `CPUExecutionProvider` — no CUDA/TensorRT), `default-jre-headless` only, CPU-only torch unchanged. A post-install guard re-asserts the CUDA-free invariant (`nvidia-*-cu*`/`cuda-*`/`triton`/`onnxruntime-gpu`) and import-smokes the document stack (`cv2`, `fitz`, `ftfy`, `numpy`, `dotenv`, `extract_msg`, `pypdf`, `rich`, `rapidocr_onnxruntime.RapidOCR`, `tika.parser`). `tesseract-ocr` (+ `eng`/`deu`/`osd`) + `pytesseract`, `PyMuPDF` (`fitz`), `pypdf`, `extract-msg`, `python-dotenv`, `cv2` (`opencv-python-headless`), `ftfy`, `numpy`, `rich` were already in the `ocs-full` layers.
- `OCS_BASE_API` 25→26 so a cached `ocs-full` (and every `*-full` chain riding it) re-bakes once. No `TEST_API` bump — no `-test`-baked artifact changed.
- **Docs updated in the same change** (doc-consistency rule): README.md (`full` profile Python toolchain paragraph), HOWTO.md (Document AI full-profile paragraph), AGENTS.md (`ocs-full` base-table row + the `OCS_BASE_API` value).

**Upgrade steps**

- Any `*-full` project: one `ocs rebuild <project>` re-bakes `ocs-full` once (host internet needed at rebuild time only: pip packages + the Maven Central jar; the sandbox itself stays offline). The new layers sit after the big pip/docling layers, so Docker's build cache reuses those layers. `minimal` projects: nothing changes.

**Breaking changes**

- None — additive.

**Verification**

- **Offline end-to-end (2026-12-21, scratch image from `ocs-full` + the new layers, `--network none --read-only` as the dev uid with tmpfs `/tmp`/`/home/dev`):** all imports from the user document pipeline succeed (`os, re, sys, time, shutil, traceback, logging, pathlib, typing, dataclasses, cv2, fitz, ftfy, numpy, dotenv, rapidocr_onnxruntime, tika.parser, pypdf, extract_msg, rich, ...`); `RapidOCR()` detects text on a synthetic cv2 image offline; `tika.parser.from_file()` parses a TXT file and a generated PDF offline (Tika server starts locally in ~5 s, one expected startup-log retry); `java -version` + `tesseract 5.3.0` present. Pinned jar sha512 verified at download. Package audit: `onnxruntime==1.32.0` CPU-only (`CPUExecutionProvider`), `torch==2.16.0+cpu`, no `nvidia-*-cu*`/`cuda-*`/`triton`/`onnxruntime-gpu`; only `opencv-python-headless` (no non-headless `opencv-python`). shellcheck clean.

**Release metadata**

- Tag (unpublished): —
- Date: 2026-12-21
- Commit: pending

---

## v0.41 — LiteLLM + Qdrant Python clients baked into `ocs-full` (CPU-only, offline at runtime)

**Highlights**

- **The `litellm` + `qdrant-client` Python SDK is baked into the neutral `ocs-full`** (engine-neutral — inherited by every `*-full` chain) so user scripts embed / query their model store through the host LiteLLM proxy (OpenAI-compatible `/v1/chat/completions` + `/v1/embeddings`) instead of running local model weights: `litellm==1.114.2` (`from litellm import completion, embedding`) + `qdrant-client==1.20.1` + `portalocker==4.5.0` (the local-mode file lock for `QdrantClient`). Only the CLIENTS are baked — NOT the LiteLLM proxy server (reached through `intranet-endpoints` like any other endpoint) and NOT a local embedding model (no fastembed, no model weights — the sandbox stays offline at runtime, the proxy is reached through the firewall allowlist like any other model endpoint).
- **Door-time base-URL + key passthrough (like `claude-base-url`):** `bin/shared`'s `jsonc_litellm_base_url()` reads `providers.litellm.settings.baseURL` (non-fatal when the block is absent → empty artifact → export skipped), writes the `litellm-base-url` artifact; the entrypoint ro-binds it to `/etc/litellm-base-url` and exports `LITELLM_PROXY_API_BASE` before the `gosu dev` drop so the baked SDK imports with a pre-resolved base. `ocs init -c litellm` injects the proxy endpoint into `intranet-endpoints` + `LITELLM_PROXY_API_KEY` (from the host `LITELLM_API_KEY`) into `env-passthrough` — so a user script does `litellm.embedding(model="litellm_proxy/<id>", input=[…])` and `QdrantClient(":memory:")` with no host setup.
- **Offline SDK pins + numpy-1.x guard:** `ENV LITELLM_LOCAL_MODEL_COST_MAP=True LITELLM_OFFLINE_MODE=True` pin the SDK to its bundled cost map / local catalogs (an import or a call never fetches remote metadata), and a post-install guard asserts numpy stays on 1.x (the qdrant-client wheel's numpy>=2.1 pin must NOT upgrade the baked numpy 1.26.4 — `yearfrac==0.4.8` requires numpy<2). A Qdrant SERVER (Rust binary) is deliberately NOT baked — local memory/disk mode only. GPU guard re-asserted (no nvidia-*/cuda-*/triton/onnxruntime-gpu).
- `OCS_BASE_API` 26→27 so a cached `ocs-full` (and every `*-full` chain riding it) re-bakes once. No `TEST_API` bump — no `-test`-baked artifact changed.
- **Docs updated in the same change** (doc-consistency rule): README.md (full-profile Python toolchain paragraph + the litellm variant note), HOWTO.md (Document AI paragraph + a LiteLLM Python-client note), AGENTS.md (`ocs-full` base-table row + the `OCS_BASE_API` value + the "at 27" reference), config/ARCHITECTURE.md (the litellm-client subsection), config/opencode-sandbox-config.yaml (the litellm `env-passthrough`/`intranet-endpoints` template comments — re-verified), `ocs` usage + `ocs-init` help unchanged.

**Upgrade steps**

- Any `*-full` project: one `ocs rebuild <project>` re-bakes `ocs-full` once (host internet needed at rebuild time only: the pip packages; the sandbox itself stays offline). `minimal` projects: nothing changes. The door then exports `LITELLM_PROXY_API_BASE` (derived from `providers.litellm.settings.baseURL`) + `LITELLM_PROXY_API_KEY` (from `env-passthrough`) to the baked SDK. To use it: `from litellm import completion, embedding` with `model="litellm_proxy/<id>"`, or `from qdrant_client import QdrantClient` with `QdrantClient(":memory:")` / a local path.

**Breaking changes**

- None — additive.

**Verification**

- **Offline end-to-end (2026-12-21, scratch image from `ocs-full` + the new layers, `--network none --read-only` as the dev uid with tmpfs `/tmp`/`/home/dev`, mock OpenAI-compatible proxy mounted read-only):** `import litellm` / `from litellm import completion, embedding` / `from qdrant_client import QdrantClient, models` all import; `QdrantClient(":memory:")` in-memory create_collection/upsert/count/search round-trips (brute-force search); env route (`LITELLM_PROXY_API_BASE`/`LITELLM_PROXY_API_KEY`) + explicit `api_base`/`api_key` route both reach the mock proxy; trace headers (`x-litellm-trace-id`, `x-litellm-end-user-id`, `x-litellm-tags`) ride on the request; `LITELLM_LOCAL_MODEL_COST_MAP` + `LITELLM_OFFLINE_MODE` keep the SDK offline (no remote metadata fetch). Package audit: `numpy==1.26.4` (still 1.x — the qdrant-client numpy>=2.1 pin did NOT upgrade it), `litellm==1.114.2`, `qdrant-client==1.20.1`, no `nvidia-*-cu*`/`cuda-*`/`triton`/`onnxruntime-gpu`. shellcheck clean.

**Release metadata**

- Tag (unpublished): —
- Date: 2026-12-21
- Commit: pending

## v0.42 — Dynamic Context Pruning (DCP) plugin baked into ocs-opencode-full: context management for the opencode model

**Highlights**

- **The community DCP plugin (`@tarquinen/opencode-dcp`, github.com/tarquinen/opencode-dcp — npm, AGPL-3.0) is baked into `ocs-opencode-full`** from a pinned, SHA-verified tarball: `config/plugin-dcp.tar.gz` (npm registry tarball of v3.2.2, repacked under the fixed top-level dir `opencode-dcp/` by `ensure_dcp_plugin_tarball()` in `bin/ocs-rebuild-container` — the LSP-plugin pattern; the Dockerfile runs `sha256sum -c` against `DCP_SHA256`, extract to `/opt/ocs/opencode-dcp`, `chmod -R a+r`). Single source: `DCP_VERSION`/`DCP_SHA256` in `bin/ocs-rebuild-container`; the `ocs-opencode-full-dcp` label (`<version>:<sha>`) is the reuse key — a plugin-only change re-bakes the base without an `OCS_BASE_API` bump.
- **Wired into both templates** (`config/opencode.jsonc` — the single standard template, every project's copy — and the litellm-variant `config/opencode.litellm.jsonc`, which carries the same `plugins:` list): `"file:///opt/ocs/opencode-dynamic-context-pruning"` added to the existing `plugins:` list (the LSP entry is untouched in both). DCP is a local plugin that manages context through three real mechanisms rather than trimming by recency: a model-driven `compress` tool (replaces stale conversation spans with summaries; nudged toward it by reminders once context approaches `maxContextLimit`), plus two automatic prune paths that run on each LLM fetch — `deduplication` (keeps only the **most-recent** output of repeated tool calls) and `purgeErrors` (prunes the **input** of errored tool calls). Pruned content is replaced with placeholders in the outgoing request — the on-disk session history is never modified. It reads its OWN config from `$OPENCODE_CONFIG_DIR/dcp.jsonc` (a `.jsonc`/`.json` file — OpenCode V2 ships no `dcp:` config; a bare file is ignored without the plugin; defaults maxContextLimit 100000 / minContextLimit 50000 for the 128k Qwen4 model). It applies to the opencode model regardless of variant — it is in both `config/opencode.jsonc` and `config/opencode.litellm.jsonc`.
- **Config dir (`OPENCODE_CONFIG_DIR`, full profile only):** the entrypoint exports `OPENCODE_CONFIG_DIR` **before** the `gosu dev` drop so the plugin — which runs as the dev user — resolves the path (it is the engine's own config-dir, a path, not a config knob, so it is NOT written to `/etc/ocs-env.txt`). The export is harmless on the other doors (the var simply never resolves a `dcp.jsonc` there). No CLI surface change — `ocs` usage text is unaffected.
- **Only the `full` profile carries the bake** — the plugin needs a **Node runtime on PATH** (empirically verified: without one it fails to load silently). `ocs-opencode-full` already bakes Node v24.22.3 (for pyright). The minimal image has no Node → the plugins entry is unresolvable → opencode logs a WARN and starts cleanly (verified) — the standard template's **static models catalog stays intact** (nothing to slim; DCP is orthogonal to the litellm variant). The litellm-variant template now carries the DCP entry too (the `plugins:` list is the standard template's list with the litellm plugin prepended — DCP is opencode-only but applies to both variants). No `TEST_API` bump — `Dockerfile.test` copies no DCP tarball (the test image is `FROM ocs-opencode-minimal`).
- **Reuse key (the glab/litellm pattern):** the `ocs-opencode-full-dcp` label (`<version>:<sha-of-repacked-tarball>`) is an additional reuse key for `ocs-opencode-full`, stamped via `--label` at build time. A plugin-only change re-bakes the base even without an `OCS_BASE_API` bump. No `TEST_API` bump (the `Dockerfile.test` copies no DCP tarball — the test image is `FROM ocs-opencode-minimal`).
- **Docs updated in the same change** (doc-consistency rule): README.md (engine-profile bullet + project-layout tree + config example), HOWTO.md (base-image chain step 4 + plugins paragraph + a DCP note + a troubleshooting hint), AGENTS.md (the base-image table row + the label-reuse paragraph + the "OpenCode DCP plugin" design-decision section), config/ARCHITECTURE.md (DCP subsection — wiring + the config-dir export + the integrity/reuse pattern + the full-only rationale).

**Upgrade steps**

- `ocs rebuild <project>` on any `full`-profile opencode project — `ocs-opencode-full` re-bakes once (the tarball is fetched from the npm registry into `config/plugin-dcp.tar.gz` when missing; the host needs internet at rebuild time only — the sandbox stays offline). On the next door run inside the container, the DCP plugin manages context through a model-driven `compress` tool (replaces stale spans with summaries, nudged toward it by reminders as context approaches `maxContextLimit`) plus automatic `deduplication` (keeps only the most-recent output of repeated tool calls) and `purgeErrors` (prunes the input of errored tool calls); pruned content is replaced with placeholders in the outgoing request, the on-disk session history is never modified. Both the standard and litellm-variant templates carry the DCP entry. Standard/minimal projects: nothing changes (no DCP entry in either template; the LSP wiring is untouched). To tune it, edit the project's `config/opencode.jsonc` copy (or set `OPENCODE_CONFIG_DIR`) — the defaults live in `$OPENCODE_CONFIG_DIR/dcp.jsonc`. Any `*-full` project re-bakes `ocs-full` once with the new `ftfy` package (`OCS_BASE_API` 25→27) — no config change needed.

**Breaking changes**

- None — additive. The standard template's existing `plugins:` list and the litellm template are unchanged; `ocs init` behaviour is unchanged.

**Verification**

- Empirical: the DCP plugin loads from a plain source directory (no `node_modules` — the TypeScript source is loaded directly, same as the LSP plugin); the `dist/index.js` entry resolves once Node is on PATH. An unresolvable `plugins:` entry logs a WARN and opencode starts cleanly (the minimal-image safety pattern). Pinned raw-registry tarball sha256 `deffbfa3…4406933` (v3.2.2) verified against `DCP_SHA256` in `bin/ocs-rebuild-container`; layout (`package/` top-level, repacked to `opencode-dcp/`, `opencode-dcp/dist/index.js`) confirmed. shellcheck clean. End-to-end context-trim against a live model still not possible from this host — verify on the target host.

**Release metadata**

- Tag (unpublished): —
- Date: 2026-12-21
- Commit: `34edcad`

---

## v0.39 — LiteLLM plugin baked into ocs-opencode-full: dynamic model discovery for the litellm variant

**Highlights**

- **The community LiteLLM plugin (`opencode-plugin-litellm`, github.com/yuseferi/opencode-litellm — npm, MIT) is baked into `ocs-opencode-full`** from a pinned, SHA-verified tarball: `config/plugin-litellm.tar.gz` (npm registry tarball of v1.13.0, repacked under the fixed top-level dir `opencode-plugin-litellm/` by `ensure_litellm_plugin_tarball()` in `bin/ocs-rebuild-container` — the LSP-plugin pattern; the Dockerfile runs `sha256sum -c` against `LITELLM_SHA256`, extract to `/opt/ocs/opencode-plugin-litellm`, `chmod -R a+r`). Single source: `LITELLM_PLUGIN_VERSION`/`LITELLM_PLUGIN_SHA256` in `bin/ocs-rebuild-container`; the `ocs-opencode-full-litellm` label (`<version>:<sha>`) is the reuse key — a plugin-only change re-bakes the base without an `OCS_BASE_API` bump.
- **Wired through the litellm-variant template** (`config/opencode.litellm.jsonc`): `"plugins": ["file:///opt/ocs/opencode-v2-lsp-support", "file:///opt/ocs/opencode-plugin-litellm"]`. At startup the plugin queries the proxy's `/v1/models` (+ `/v1/model/info` when available) and registers every proxy model under the `litellm` provider — **on top of** the static `providers.litellm.models` catalog (catalog entries win over discovered ones with the same key; the plugin preserves the configured `aisdk:@ai-sdk/openai-compatible` package and the `/v1` baseURL — its `normalizeBaseURL` strips a trailing `/v1` for discovery). Discovery auth reads `process.env.LITELLM_API_KEY` directly (belt-and-suspenders with the `{env:}` placeholder in `apiKey`, which opencode resolves at request time). Unreachable proxy → graceful degradation ("No LiteLLM proxy found").
- **Only the `full` profile carries the bake** — the plugin needs a **Node runtime on PATH** (empirically verified: symlink-farm test with node hidden → plugin silently fails, 0 litellm models, graceful; node present → discovery works; `ocs-opencode-full` already bakes Node v24.22.3 for pyright). The minimal image has no Node → the plugins entry is unresolvable → opencode logs a WARN and starts cleanly (verified) — the litellm template's **static models catalog stays as the minimal-profile safety net** (deliberately not slimmed). The standard template stays plugin-free of litellm (unresolvable entries ignored; the LSP entry it already carries is unchanged).
- `OCS_BASE_API` 23→24 (the `ocs-opencode-full` bake changed). No `TEST_API` bump — `Dockerfile.test` copies no plugin tarball (the test image is `FROM ocs-opencode-minimal`).
- **LiteLLM-variant opencode projects may drop `providers.ollama`** — the endpoint derivation (`jsonc_config_field baseURL` in `bin/shared`, read by both mirrored parsers via `jsonc_base_url`) falls back to `providers.litellm.settings.baseURL` WITH a warning when the ollama block is absent; the fallback endpoint is auto-allowed through the firewall like any other. pi/codex/claude stay strict — their catalog transforms (`build_pi_models_json*` / `build_codex_config_toml*` / `build_claude_model_id`) still require `providers.ollama.models` and fail with a clear error when the block is missing. The derive-side error strings generalized to "model endpoint" wording (they can no longer assume the ollama block).
- **New `insecure-tls:` yaml knob (opt-in, default `off`)** — trust ALL TLS certificates: `OCS_INSECURE_TLS=on|off` joins `ocs-env.txt` (always written since the v24 harness — default `off`), and the entrypoint maps `on` → `export NODE_TLS_REJECT_UNAUTHORIZED=0` before the `gosu dev` drop (inherited by every door process + the LiteLLM plugin's undici fetch) — for self-signed / internal-CA LiteLLM proxy endpoints. SECURITY: it disables cert validation for EVERY Node connection in the container — an opt-in for trusted private networks, not a default. Validated `on`/`off` in BOTH mirrored parsers. `TEST_API` 23→24 (the entrypoint + `ocs-env.txt` shape are baked into the `-test` image); test case 32 cross-checks the new line against the harness-forwarded host value.
- **`ftfy` baked into the neutral `ocs-full` pip stack** (TEXT / PARSING / SEARCH block in `config/opencode-base.Dockerfile`) — the mojibake/Unicode text fixer (`ftfy.fix_text`), inherited by every `*-full` chain (opencode/pi/codex/claude). `OCS_BASE_API` 24→25 so the cached `ocs-full` (and every chain riding it) re-bakes once. No `TEST_API` bump — no `-test`-baked artifact changed.
- **Test case 30 catalog reader follows the ollama-block fallback** — its opencode branch previously read only `providers.ollama.models` and failed ("config catalog is empty") on a litellm-variant project that drops the ollama block; it now prefers `providers.ollama.models` and falls back to `providers.litellm.models` (the same fallback order as the endpoint derivation), reading the litellm catalog as provider-prefixed `litellm/<key>` ids (what `opencode models` lists — not the raw modelIDs, which `opencode models` keeps behind the provider prefix). Cases are ro-bind-mounted at suite time (`-v test/:…:ro`), so no `TEST_API` bump is needed.
- **Docs updated in the same change** (doc-consistency rule): README.md (variant bullet + engine-profile bullet + project-layout tree + the new `insecure-tls:` row in the Extra-hardening table + config example), HOWTO.md (base-image chain step 4 + plugins paragraph + troubleshooting notes on auto-discovered models, the ollama-block fallback, and TLS errors vs. `insecure-tls:`), AGENTS.md (the base-image table row + the label-reuse paragraph + the "OpenCode LiteLLM plugin" + "opencode-only"/"Firewall" bullets + the endpoint-derivation and env-vars sections), config/ARCHITECTURE.md (litellm subsection — dynamic discovery + the ollama-block fallback + the firewall/TLS notes), `config/opencode-sandbox-config.yaml` (intranet-endpoints comment: the plugin + graceful degradation; the new `insecure-tls:` knob comment).

**Upgrade steps**

- `ocs rebuild <project>` on any litellm-variant `full`-profile project — `ocs-opencode-full` re-bakes once (the tarball is fetched from the npm registry into `config/plugin-litellm.tar.gz` when missing; the host needs internet at rebuild time only — the sandbox stays offline). On the next door run inside the container, the proxy's models are auto-discovered on top of the static catalog. Standard-variant projects: nothing changes (no litellm plugin entry; the LSP wiring is untouched). To use a project without `providers.ollama` (LiteLLM-only opencode): nothing to do — the endpoint falls back to `providers.litellm.settings.baseURL` (warning printed at derivation). To trust a self-signed proxy cert: set `insecure-tls: on` in the project yaml + one `ocs rebuild` (the entrypoint mapping is baked), then door runs pick it up. Any `*-full` project re-bakes `ocs-full` once with the new `ftfy` package (`OCS_BASE_API` 24→25) — no config change needed.

**Breaking changes**

- None — additive. The litellm template's static catalog and the standard template are unchanged; `ocs init` behaviour is unchanged.

**Verification**

- Empirical (host opencode 2.4.2, 2026-12-16): the plugin loads from a plain source directory (no `node_modules` — the TypeScript source is loaded directly, same as the LSP plugin); `opencode serve` against a live ollama endpoint discovered **81 models** through the plugin; degrades gracefully when the proxy is unreachable; an unresolvable `plugins:` entry logs a WARN and opencode starts cleanly (the minimal-image safety pattern, confirmed in `opencode.log`). Pinned tarball sha256 `3649c364…ae06e30` (83077 bytes) verified twice; layout (`package/` top-level, `package/src/index.ts` + `package/package.json`) confirmed. `qwen-ollama` (the template's default pin) comes from the static catalog, not a plugin fallback (no hardcoded model names in the plugin source). shellcheck clean. End-to-end against a real LiteLLM proxy still not possible from this host (`ai.testme.local` unresolvable) — verify on the target host.
- **ollama-block fallback (2026-12-18):** unit-level — `jsonc_base_url` on a litellm-only jsonc returns the litellm baseURL with the WARNING; on a jsonc with neither block it fails with a generic error. E2E — a fresh `ocs init -c litellm` project with `providers.ollama` removed entirely (and `enabled_providers: ["litellm"]`): `ocs rebuild` builds cleanly (no derivation error), the door derives + auto-allows the fallback endpoint, and `ocs run` returns a real completion (PONG) from the litellm-pinned catalog model on the live ollama endpoint.
- **insecure-tls knob (2026-12-18, self-signed TLS fixture on the host bridge):** with the litellm baseURL pointed at a self-signed HTTPS server, `insecure-tls: off` → opencode retries and dies with `DEPTH_ZERO_SELF_SIGNED_CERT` and the server's request log stays EMPTY (handshake rejected, no request sent); `insecure-tls: on` → the entrypoint prints `>> insecure-tls: on — NODE_TLS_REJECT_UNAUTHORIZED=0 …` and the sandbox's POSTs land on the TLS server (request log carries them — 13 arrivals incl. the full-payload retry). The residual client error (`stream ended without finish_reason`) is a fixture limitation — the minimal server answers non-streaming — not a knob failure: TLS acceptance and the export chain are what the two-phase contrast proves. The knob value + the entrypoint mapping were both proven live; the bake shape (`OCS_INSECURE_TLS` line in `ocs-env.txt`) is asserted by test case 32 against the harness-forwarded host value.
- **insecure-tls knob on `opencode-full` with the LiteLLM plugin (2026-12-21, end-to-end, two-phase contrast):** a fresh `ocs init -c litellm --dockerfile opencode-full` project (`sandboxes/tlsfull2e`) rebuilt against a self-signed HTTPS LiteLLM mock (`test/fixtures/tls-proxy.cjs`, cert generated by `openssl` into the gitignored `test/fixtures/tls/`), with the litellm baseURL + intranet endpoint pointed at it. `insecure-tls: on` → the entrypoint prints the mapping line, the baked LiteLLM plugin's undici discovery hits `GET /v1/models` (`auth=present` when `LITELLM_API_KEY` is set) + `GET /v1/model/info`, and `POST /v1/chat/completions` returns the streamed completion (`PONG`) — i.e. the plugin's fetch path accepts the self-signed TLS cert and the full model→completion flow works. Negative control with `insecure-tls: off` on the same project (door-derived, no rebuild): `DEPTH_ZERO_SELF_SIGNED_CERT: self signed certificate` after retries, and the mock's request log stays EMPTY (handshake rejected before any HTTP request). The fixture now answers SSE streaming, removing the earlier `stream ended without finish_reason` caveat.
- **Full suite re-run on the litellm-only project (2026-12-18):** `ocs test tlse2e` (opencode-minimal, litellm variant with `providers.ollama` dropped, `insecure-tls: on`) → **27 passed, 0 failed, 5 skipped** (the 5 skips are the AI-model smoke tier + the ollama-connection case, which correctly skips for a litellm-only project with no ollama endpoint to probe). This is the regression guard for the case-30 catalog fallback: the first suite run on this project failed case 30 ("config catalog is empty" → then "unresolved model" before the `litellm/<key>` id fix); after the fix the opencode branch lists the catalog entry through the provider-prefixed id and passes. Cases are ro-bind-mounted at suite time, so the fix needed no `TEST_API` bump.

**Release metadata**

- Tag (published): `RELEASE_V0.39-KIDELO` (2026-12-18)
- Date: 2026-12-16
- Commit: `75957dc`

---

## v0.38 — Selectable model-config variants at `ocs init`: standard (ollama) vs LiteLLM proxy

**Highlights**

- **Two model-config templates ship in `config/`, chosen at project creation** (`ocs init` prompts; `-c|--config <standard|litellm>` picks non-interactively; `-y` defaults to standard): `config/opencode.jsonc` (the **standard** variant — the direct ollama endpoint only, no auth, unchanged) and `config/opencode.litellm.jsonc` (the **LiteLLM variant** — a second `providers.litellm` block, OpenAI-compatible LiteLLM proxy: Bearer auth via `settings.apiKey: "{env:LITELLM_API_KEY}"` + static trace headers `x-litellm-trace-id: {env:OCS_SANDBOX_ID}-{env:OCS_TRACE_HOST}`, `x-litellm-end-user-id`, `x-litellm-tags`, with the DEFAULT model pin on `litellm/<catalog id>`). `{env:}` substitution in provider `headers`/`settings` is resolved by opencode at REQUEST time (empirically verified on 2.4.2 against a local echo server — all values arrive on the wire, including the Bearer auth), so the trace id rides on EVERY request (main agent, subagents, title agent, compaction) with no per-call plumbing.
- **The variant loads BOTH providers** (`enabled_providers: ["ollama", "litellm"]`) and keeps a full `providers.ollama` block — the fallback for the TUI picker and the SINGLE source pi/codex/claude derive from (the bash parsers in `bin/shared` + `bin/ocs-rebuild-container` read `providers.ollama` only; the litellm block is opencode-only metadata, its own `providers.litellm.models` catalog is never derived into another engine's config).
- **`ocs init -c litellm` injects the yaml wiring into the new project** (`inject_litellm_yaml()` in `bin/ocs-init` — idempotent, pre-scanned): the variant's `providers.litellm.settings.baseURL` host:port goes under `intranet-endpoints` (the framework only auto-derives the firewall allowlist from `providers.ollama`) and `LITELLM_API_KEY: ${LITELLM_API_KEY}` + `OCS_TRACE_HOST: ${OCS_TRACE_HOST}` under `env-passthrough` (host-env expansion; unset → skipped + logged at door time). The shared virtual key stays a host env var — `{env:}` substitution keeps the literal out of the committed jsonc. The template yaml ships both lines commented out (a standard init stays clean).
- **`bin/ocs-run` passes `litellm/`-prefixed model pins through untouched** (previously the `ollama/` prefix was hardcoded for every bare pin — the condition now skips both `ollama/`- and `litellm/`-prefixed pins; it only prepends `ollama/` when the pin has no provider prefix).
- **LiteLLM-side flag**: `require_trace_id_on_calls_by_agent: true` on the shared agent (outbound — enforces the trace id + enables per-session `max_iterations`/`max_budget_per_session`; NOT the A2A-inbound `require_trace_id_on_calls_to_agent`). Known LiteLLM caveat: session budget counters key on session-id only (upstream bug #43190) and expire after `LITELLM_MAX_BUDGET_PER_SESSION_TTL` (1h default) — a static trace id means one long-lived session per sandbox.
- **Docs updated in the same change** (doc-consistency rule): README.md (init docs + engine bullet + config key-details bullet + env-passthrough example + project-layout tree), HOWTO.md (§3 step 3, §7 LiteLLM paragraph + `enabled_providers` bullet, troubleshooting hints), AGENTS.md (surface line + design-decision section "LiteLLM model-config variant"), config/ARCHITECTURE.md (single-source note + litellm subsection), `ocs` usage + `ocs-init` help.

**Upgrade steps**

- Nothing to do for existing projects — the standard config is unchanged and remains the default. For a LiteLLM project: `ocs init -c|--config litellm <name>` (or copy `config/opencode.litellm.jsonc` over the project's `config/opencode.jsonc` manually — then also add the proxy endpoint under `intranet-endpoints` + the two `env-passthrough` lines by hand). Point the variant's `baseURL` at your LiteLLM proxy and replace its catalog with your `model_name`s, set `LITELLM_API_KEY` (and optionally `OCS_TRACE_HOST`) in your host shell env, then `ocs rebuild`.

**Breaking changes**

- None — the standard variant + every existing project are untouched. The litellm entries in `config/opencode-sandbox-config.yaml` moved from active to commented-example form (the init injects them for `-c litellm`); a project that never used them is unaffected.

**Verification**

- `{env:}` substitution in provider `headers`/`settings` verified empirically on host opencode 2.4.2 against a local echo server: `Authorization: Bearer …`, `x-litellm-trace-id: <sandbox>-<host>`, `x-litellm-end-user-id`, `x-litellm-tags` all arrive on the wire with the substituted values. `ocs init -y --config litellm/--config standard` smoke-tested (correct template copied, yaml injection + idempotency verified); both templates JSONC-valid; shellcheck clean (`ocs bin/* bin/shared docker/entrypoint.sh`). End-to-end against a real LiteLLM proxy not yet possible from this host (proxy unreachable — verify on the target host).

**Release metadata**

- Tag (published): `RELEASE_V0.38-KIDELO` (2026-12-16)
- Date: 2026-12-13
- Commit: `661eec6`

---

## v0.37 — Document AI + code inspection + full dev toolchain in ocs-full (docling CPU + torch CPU)

**Highlights**

- **Docling is now baked into `ocs-full`** (engine-neutral — inherited by every `*-full` chain): `docling[rapidocr]` for PDF/office document understanding + OCR, with the **RapidOCR engine** (onnxruntime **CPU only** — the `rapidocr` extra maps to plain `onnxruntime`, never `onnxruntime-gpu`) and **CPU-only PyTorch**: a dedicated pre-install layer pulls `torch`/`torchvision` `+cpu` wheels from the official PyTorch CPU wheel index (`https://download.pytorch.org/whl/cpu`) BEFORE the main pip layer, so docling's `torch>=2.2.2,<3.0` requirement resolves against the already-installed CPU build and the PyPI Linux torch wheel's CUDA stack (`cuda-toolkit`, `nvidia-cudnn-cu13` ~500 MB, `nvidia-nccl-cu13` ~200 MB, …) never lands. A build-time **CUDA guard** fails the image if any CUDA runtime package ever appears (`nvidia-*-cu*`, `cuda-*`, `triton` — verified against a real build; it correctly ignores the harmless `nvidia-ml-py` NVML-monitoring binding that rides in via `accelerate`) and asserts `torch.__version__` carries `+cpu`.
- **Docling's pipeline models are baked offline** (`docling-tools models download` → `/opt/ocs/docling-models` + `ENV DOCLING_ARTIFACTS_PATH=/opt/ocs/docling-models` — docling's documented offline mechanism): ~1.2 GB — layout-heron, tableformer (accurate+fast), form-field classifier, picture classifier v2.5, code-formula V2, rapidocr det/cls/rec (single multilingual PP-OCRv6 checkpoints cover ~52 languages). Fetched at BUILD time from huggingface.co + modelscope.cn (both unreachable at runtime — default-deny egress + `agent-dns: deny`). Chart-extraction VLM models are intentionally NOT baked (on-demand, GB-sized) — chart extraction is the only default feature that still needs network on first use.
- **Dev toolchain expanded** (same `ocs-full` pip layer): async/parallel/benchmark testing (`pytest-asyncio`, `pytest-xdist`, `pytest-timeout`, `pytest-randomly`, `pytest-mock`, `pytest-benchmark`), debugger + time-freeze (`debugpy`, `freezegun`), code inspection (`vulture`, `deptry`, `radon`, `xenon`, `bandit`, `pip-audit`, `interrogate`), documentation (`mkdocs`, `mkdocs-material`, `mkdocstrings[python]`, `griffe`), profiling (`pyinstrument`, `scalene`, `memray`), workflow (`pre-commit`, `nox`, `pip-tools`, `ipython`) and SQL analysis (`sqlfluff`, `sqlglot`). `pyright` stays as-is; duplicates deliberately avoided (no black/isort/flake8 — ruff covers them; no `coverage` — pytest-cov; no easyocr — RapidOCR is the CPU OCR backend; no basedpyright).
- `OCS_BASE_API` 22→23 (the `ocs-full` pip stack + the new torch/model layers changed → every full chain re-bakes).

**Upgrade steps**

- `ocs rebuild <project>` on any `full`-profile project — one-time re-bake of `ocs-full` (+ ~2.5–3 GB of new layers: torch+cpu, docling stack, models). Afterwards, inside the container: `docling file.pdf` converts fully offline; `python -c "import torch; print(torch.__version__)"` shows a `+cpu` version; `pip list | grep -iE 'nvidia|cuda'` is empty.

**Breaking changes**

- None — purely additive (new pip packages + new layers). The image grows by ~2.5–3 GB (torch+cpu ~250 MB, docling stack incl. onnxruntime + opencv-headless, ~1.2 GB of baked models).

**Verification**

- PyPI-verified (all wheels available for cp313 / pure-python; the image runs 3.13): docling 2.158.0 (`[rapidocr]` extra → `docling-slim[feat-ocr-rapidocr-onnx]` → plain `onnxruntime` 1.32.0 CPU wheels), torch 2.15.0+cpu + torchvision 0.29.2+cpu (cp313 manylinux wheels on the CPU index; every torch dependency mirrored there), memray/scalene/pyinstrument/debugpy cp313 wheels, deptry abi3-manylinux wheels, all remaining packages pure-python. Model sizes verified against the Hugging Face API (layout-heron 172 MB, tableformer 358 MB, code-formula V2 640 MB, figure classifier 34 MB, form-field classifier 1 MB). shellcheck clean.
- **Built and verified live on a real host** (`ocs rebuild lspwire`, full profile, 2026-12-12): `ocs-full` re-baked cleanly with `ocs-base-api=23` (the CUDA guard passed — no `nvidia-*-cu*`/`cuda-*`/`triton` package; only the harmless `nvidia-ml-py` NVML-monitoring binding is present, correctly not matched). Inside the built container: `torch.__version__` = `2.15.0+cpu`; `DOCLING_ARTIFACTS_PATH=/opt/ocs/docling-models` carries the baked ~1.4 GB model set; **`docling <pdf>` converted a real PDF fully offline with `--network none`** (7.7 s, text extracted correctly via the `DOCLING_ARTIFACTS_PATH` env alone — no `--artifacts-path` flag, no network); the expanded dev toolchain spot-checked in the image (`pytest`, `ruff`, `mypy`, `bandit`, `pyright`, `sqlfluff`, `mkdocs`, `docling`, `docling-tools` all on PATH).

**Release metadata**

- Tag (published): `RELEASE_V0.37-KIDELO` (2026-12-12)
- Date: 2026-12-12
- Commit: `f236c1d`

---

## v0.36 — professional dev toolchain in ocs-full (pytest + ruff + mypy + hypothesis)

**Highlights**

- **The 2026-standard Python dev toolchain is now baked into `ocs-full`** (engine-neutral — inherited by every `*-full` chain): `pytest` 9.2.0 (tests), `pytest-cov` 7.1.0 (coverage), `ruff` 0.17.7 (lint + format — the Rust-based standard that replaces flake8/black/isort in one), `mypy` 2.4.1 (static type checking) and `hypothesis` 6.173.0 (property-based testing). Together with the v0.35 MCP/auth stack (`mcp`/`fastmcp`/`authlib`/`pyjwt`) this covers the professional development loop inside sandboxes: write, lint, type-check, test, measure — all offline.
- `OCS_BASE_API` 21→22 (the `ocs-full` pip stack changed → every full chain re-bakes).

**Upgrade steps**

- `ocs rebuild <project>` on any `full`-profile project (re-bakes `ocs-full` + the engine full base + the tail). The new tools are then available as `pytest`/`pytest-cov`/`ruff`/`mypy`/`hypothesis` inside the container.

**Breaking changes**

- None — purely additive (new pip packages).

**Verification**

- PyPI-verified pins (all Python ≥3.11; the image runs 3.13): pytest 9.2.0, pytest-cov 7.1.0, ruff 0.17.7, mypy 2.4.1, hypothesis 6.173.0. shellcheck clean.

**Release metadata**

- Tag (published): `RELEASE_V0.36-KIDELO` (2026-12-11)
- Date: 2026-12-11
- Commit: `fa6e6b8`

---

## v0.34 — env-passthrough mixed modes: `${…}` expansion + literal values

**Highlights**

- **`env-passthrough` now supports two value forms** (resolved at door time):
  - `KEY: ${NAME}` — **host env expansion** (explicit wrapper; the value is read from the host shell at container start, never committed).
  - `KEY: VALUE` — **literal value** (always direct from config; use for non-secret constants like `DEBUG_LEVEL: 3`).
- The classic bare-name form (`KEY: NAME`) is no longer supported — always use `${…}` for host env lookups to avoid ambiguity. The template (`config/opencode-sandbox-config.yaml`) switched to the new `${GH_TOKEN}` syntax.
- Backwards compatibility: existing configs with bare names (e.g. `GH_TOKEN: GH_TOKEN`) now treat `GH_TOKEN` as a **literal string**, not a host env lookup — this is intentional and documented. Projects that want host env expansion must use the explicit `${…}` wrapper.
- `env-literal:` is unchanged (static values written directly into the container env).
- Values are delivered via a per-run `0600` `--env-file` (same channel as `env-literal` — never visible in host `ps`/`docker inspect`), parsed identically in both mirrored parsers (`derive_door_config()` + rebuild).

**Upgrade steps**

- Existing `env-passthrough:` entries with bare names (`GH_TOKEN: GH_TOKEN`) now pass the literal string `GH_TOKEN` — if you relied on host env expansion, wrap the value in `${…}`: `GH_TOKEN: ${GH_TOKEN}`.

**Breaking changes**

- `env-passthrough` values are no longer host env var names — `${…}` is the explicit wrapper. This is a breaking change for configs that relied on the bare-name form.

**Verification**

- `build_run_flags` with testenv34 sandbox shows correct expansion for `${GH_TOKEN}` and `${USER_ID}`, and literal passthrough for numeric/string values. shellcheck clean.

**Release metadata**

- Tag (published): `RELEASE_V0.34-KIDELO` (2026-12-11)
- Date: 2026-12-07
- Commit: `7218a4b`

---

## v0.35 — LSP plugin wiring + MCP/auth libraries in ocs-full

**Highlights**

- **LSP plugin wired into `config/opencode.jsonc`** (the single template): `"plugins": ["file:///opt/ocs/opencode-v2-lsp-support"]` + a V1-shaped `lsp:` block (`pyright`, command `["pyright-langserver", "--stdio"]`, extensions `.py`/`.pyi`). Only the `full` profile carries the bake; the minimal image has no plugin at that path — verified: opencode 2.4.4 starts cleanly with an unresolvable `plugins:` entry, so the wiring is safe for every profile.
- **pyright reference server (npm) baked into `ocs-opencode-full`:** the pip `pyright` package (in `ocs-full`) is only a wrapper (`pyright-python-langserver` shells out to a Node runtime it downloads on first use — impossible offline; verified: exits 1 with "server exited (1)"). `config/opencode-full.Dockerfile` now bakes the **npm `pyright@1.1.414`** package (real `pyright-langserver` binary, no Node launch) plus the pinned Node.js runtime (`v24.22.3` tarball — the same Node the pi bases bake; NOT in the neutral `ocs-base`/`ocs-full`, which stay engine-neutral).
- **MCP/auth libraries in `ocs-full` pip stack:** `mcp` 2.3.0 (official SDK), `fastmcp` 4.2.8 (Pythonic servers/clients), `authlib` 1.9.11 (OAuth 2.0/OIDC), `pyjwt` 2.15.1 (JWT) — engine-neutral, inherited by every full chain.
- `OCS_BASE_API` 20→21 (the `ocs-full` pip stack + the `ocs-opencode-full` bake changed).

**Upgrade steps**

- None — the changes are additive (new libraries, new plugin wiring). Existing `full`-profile projects get the LSP tool + MCP stack on the next `ocs rebuild`/door run.

**Breaking changes**

- None. The `plugins:` entry is ignored when the path is absent (minimal profiles).

**Verification**

- Real door test (lspwire sandbox, full profile, ollama at 192.168.0.139:11434, 2026-12-11): `ocs run lspwire` → the agent invoked the `lsp` tool `documentSymbol` on a `.py` file and got real symbols back (function `add` + parameters with line/column positions); `python -c 'import mcp, fastmcp, authlib, jwt'` succeeds in the image (mcp 2.3.0, fastmcp 4.2.8, authlib 1.9.11, PyJWT 2.15.1). shellcheck clean.

**Release metadata**

- Tag (published): `RELEASE_V0.35-KIDELO` (2026-12-11)
- Date: 2026-12-11
- Commit: `53c8893`

---

## v0.33 — env-passthrough template bug: `${…}` values never expanded (removed)

**Highlights**

- **`env-passthrough` values are HOST-VARIABLE NAMES, not shell expressions.** The parser (`derive_door_config()` in `bin/shared` + the rebuild gate in `bin/ocs-rebuild-container`) validates each value against `^[A-Za-z_][A-Za-z0-9_]*$` and forwards `HOST_VAR`'s runtime value into the container — it never performs `${…}` expansion. The template shipped two entries that violated this: `USER_ID: ${USER_ID}` and `GROUP_ID: ${GROUP_ID}`. The `${…}` values fail the name validation, so those two entries were **silently skipped** at every door (`env: USER_ID (skipped — invalid host variable name '${USER_ID}')`) — the `${USER_ID}` literal was never read as a variable. The fix removes both entries from `config/opencode-sandbox-config.yaml` (the DEFAULT template users copy). `env-passthrough` is for host env vars to forward (secrets like `GH_TOKEN`); `USER_ID`/`GROUP_ID` are build-time policy values, not host shell vars, so they never belonged there.

**Upgrade steps**

- Copy the fixed `env-passthrough:` block into any existing project config that still carries the two dead entries (they are harmless no-ops — the parser skips them — but removing them keeps the config honest). No re-bake, no `TEST_API`/`OCS_BASE_API` bump: this is a template-only change with no code or image impact.

**Breaking changes**

- None. The two entries were already dead (skipped at every door). Any project relying on `USER_ID`/`GROUP_ID` reaching the container was never getting them from this channel.

**Verification**

- The template's `env-passthrough:` block now lists only valid host-variable names (`GH_TOKEN: GH_TOKEN` + commented examples); `grep -n '${' config/opencode-sandbox-config.yaml` returns nothing. shellcheck clean.

**Release metadata**

- Tag (published): `RELEASE_V0.33-KIDELO` (2026-12-07)
- Date: 2026-12-07
- Commit: `9bbcbf0`

---

## v0.32 — env-literal config keys + glab/jq baked into ocs-base + codex catalog fix

**Highlights**

- **New config key `env-literal:`** — static (non-secret) env values live directly in `opencode-sandbox-config.yaml` and are written into the container env as `KEY=VALUE` lines. Duplicate keys auto-suffix: `SQL_PASSWORD: a` + `SQL_PASSWORD: b` → `SQL_PASSWORD=a`, `SQL_PASSWORD_1=b`, `SQL_PASSWORD_2=c` (bash 3.2 has no associative arrays, so the parser counts via a suffix variable). Values are delivered via a per-run `0600` `--env-file` (same channel as `env-passthrough` — never visible in the host `ps`/`docker inspect`), parsed identically in both mirrored config parsers (`derive_door_config()` in `bin/shared` + `bin/ocs-rebuild-container`). Use for non-secret constants (SQL host/port, API endpoint); secrets stay on `env-passthrough` (host env vars, never committed).
- **`glab` (GitLab CLI) is now baked into `ocs-base`.** Pinned release `.deb` (1.135.0) from the GitLab generic package registry, sha256-verified (`GLAB_SHA256` in `bin/ocs-rebuild-container`, LSP-plugin integrity pattern), version-guarded via `glab --version`. Single source: `GLAB_VERSION` + `GLAB_SHA256` (stamped as the `ocs-base-glab` reuse key, so a glab-only change re-bakes the base even without an `OCS_BASE_API` bump). **The bake does NOT open the firewall** — `gitlab.com` must be added to `http-domain-whitelist:` for the agent to reach it.
- **`jq` baked into `ocs-base`** (moved out of `Dockerfile.test`/`opencode-base` into the neutral shared apt set — every engine base now carries it). `OCS_BASE_API` 19→20 forces the re-bake of `ocs-base` + the full chain.
- **Engine-minimal bases now track the neutral chain.** `ensure_pi_base_minimal()` / `ensure_engine_base_minimal()` stamp + check `ocs-<engine>-upstream-api == OCS_BASE_API` (the same key the `*-full` bases already used): before this fix a cached `ocs-codex-minimal` built FROM the old ocs-base was silently reused after the jq bake — the codex test image had no `jq`, and test case 31 failed on `jq: command not found` (misread as an Ollama problem). A neutral-base bump now re-bakes all ten bases consistently.
- **codex door fix — "high demand" retry loop against ollama.** The derived `codex-models.json` catalog set `apply_patch_tool_type: "freeform"`, which makes codex 0.174.0 send the `apply_patch` tool as `{"type":"custom",…}`; ollama's `/v1/responses` compat rejects it (`Failed to parse tools: Unsupported tool type`), every turn failed and codex reported a generic "experiencing high demand" retry error. The optional field is now omitted from the generated catalog (the enum accepts no other value), so codex sends only standard function tools that ollama parses. `TEST_API` 22→23 (the catalog is `COPY`'d into codex `-test` images — a cached v22 image would still carry the freeform entry and fail case 30's codex branch). Verified end-to-end: `ocs run testcodex` completes a real turn against ollama 0.40.21.
- **`AGENTS.md` corrected:** `gh` remains deliberately dropped; `glab` is now documented as installed (previously wrongly listed as dropped).
- **README simplified:** the ~900-line reference was restructured into a ~320-line user-facing document (Commands, Agent engines, Configuration, Network isolation, Project layout, Per-project state, Changes versus upstream). Deep internals that were already covered in AGENTS.md/HOWTO.md were trimmed; all externally referenced section anchors (`#per-project-policy`, `#extra-hardening`, `#license--attribution`, …) are preserved. Stale test-case count corrected (31 → 32).

**Upgrade steps**

- `ocs rebuild` (re-bakes `ocs-base` with glab + jq + the new `ocs-base-glab` label, and — with the engine-minimal bases now tracking `OCS_BASE_API` — re-bakes `ocs-codex-minimal`/`ocs-pi-minimal`/`ocs-claude-minimal` on the new base), then `ocs test`.
- To use `glab` from inside a container, add `gitlab.com` to `http-domain-whitelist:` in the project config.

**Breaking changes**

- None. `env-literal` is a new opt-in key; existing configs are unaffected. The `ocs-base` re-bake is transparent (labels force a rebuild on the next `ocs rebuild`).

**Verification**

- `ocs test` passes all 32 cases (no new case — `env-literal` is start-time env, like `env`; glab/jq presence is asserted implicitly by the version guard in the base Dockerfile; case 31's jq assertion passes again after the engine-minimal re-bake).
- `env-literal` values arrive in the container env (verified via a door run: `SQL_HOST`/`SQL_PORT` visible as `KEY=value` in the container).
- `glab --version` prints `1.135.0` inside a freshly built `ocs-base`.
- codex door: `ocs run testcodex` returns a real model reply (PONG probe) against ollama 0.40.21 — previously every turn died in the "high demand" retry loop.
- Engine-minimal re-bake verified: `ocs-codex-minimal` carries `ocs-codex-upstream-api=20` with `jq-1.6` + `glab 1.135.0` present; `ocs test testcodex` = 30 passed / 0 failed / 2 skipped (case 31 PASS against ollama 0.40.21, 2026-12-07).

**Release metadata**

- Tag (published): `RELEASE_V0.32-KIDELO` (2026-12-07)
- Date: 2026-12-07
- Commit: `3bf9f31` (v0.32 main `34de55f` + engine-minimal reuse-key fix `3bf9f31`)

---

## v0.31 — endpoint pins never baked: /etc/hosts generated at every start

**Highlights**

- **Hostname pins are no longer baked into the image.** The `model-endpoint.txt` + `endpoint-pins.txt` artifacts carry HOST-RESOLVED IPs that can change between builds — baking them froze stale IPs into every image. All nine `Dockerfile.*` profiles + `Dockerfile.test` dropped the `COPY model-endpoint.txt`/`COPY endpoint-pins.txt` lines. The container's `/etc/hosts` is now generated by Docker at EVERY container start from the per-start `--add-host` flags (assembled by `build_run_flags` from the freshly derived `endpoint-pins.txt`) — a changed host IP is picked up on the next container start without any re-bake or restart-time drift.
- **The entrypoint reads the pins via the door-time ro-bind** (`/etc/endpoint-pins.txt`, `/etc/model-endpoint.txt` for `no_proxy`/`NO_PROXY`) and skips cleanly when the files are absent (harness/test containers without the live binds have no bake anymore — the `-s` guards already handled the missing-file case).
- **Case 32 reworked:** `docker exec` does NOT inherit the entrypoint's exported env (it lives only in PID 1's environ), so the export assertion was unobservable from a case. The harness now forwards the host-side derivation values as `OCS_TEST_SANDBOX_ID`/`OCS_TEST_AGENT_DNS`/`OCS_TEST_OPENCODE_PORT` (the established `POLICY_*` `-e` pattern) and case 32 asserts the BAKED `/etc/ocs-env.txt` carries exactly those values — a mismatch means the image bake drifted from the host derivation.
- **TEST_API bumped to 22** (the COPY removals change the `-test` bake — a cached v21 test image would silently test the old IP-carrying bakes).

**Upgrade steps**

- `ocs rebuild` (the image bakes lose the pin COPYs; the `TEST_API` 22 bump re-bakes the `-test` image), then `ocs test`.
- Nothing to configure: hostname endpoints keep working exactly as in v0.30 — the pins just arrive per start now instead of from the image.

**Breaking changes**

- None. A stale cached working image still carries the old bakes; the next `ocs rebuild` produces the new (COPY-free) image. The `--add-host` + `no_proxy` behaviour is unchanged from the agent's perspective.

**Verification**

- `ocs test` passes all 32 cases (case 32 now cross-checks the `ocs-env.txt` bake against the harness-forwarded host-side values; cases 15/16 keep passing — the firewall/EP allow-lists are unchanged).
- Changing a hostname's IP on the network + restarting the container (any door) picks up the new IP without `ocs rebuild` (the per-start `--add-host` flags are re-derived fresh; `/etc/hosts` is regenerated by Docker at start).

**Release metadata**

- Tag (unpublished): —
- Date: 2026-12-07
- Commit: —

---

## v0.30 — intranet-endpoints hostnames + config as env vars

**Highlights**

- **`intranet-endpoints` accepts hostnames.** Entries are now `<ipv4|hostname>:port` (e.g. `10.0.0.5:3306` or `myserver.bylocal.local:3306`). A hostname is resolved **HOST-SIDE** at derivation time (IPv4 A records only — `resolve_host_ipv4()` in `bin/shared`; unresolvable → a clear error, no half-committed artifacts) and pinned into the container via `--add-host` (the new `endpoint-pins.txt` artifact → the container's `/etc/hosts`, checked by every resolver BEFORE any DNS) — the `agent-dns: deny` gate stays intact for hostname endpoints. The firewall allowlist carries the RESOLVED `ipv4:port` (iptables never resolves hostnames). The entrypoint reads `endpoint-pins.txt` and adds the hostnames to `no_proxy`/`NO_PROXY` when squid runs. An IPv4-literal entry commits no pin (stale-pin hygiene).
- **Config as container env vars (`OCS_*` prefix).** The project's scalar knobs (sandbox-id, sandbox-name, agent-dns, opencode-port, the policy/policy-hardening knobs) are now exported as `OCS_<KEY>=<value>` env vars inside the container. The new `ocs-env.txt` artifact is baked into every image profile (`COPY ocs-env.txt /etc/ocs-env.txt`) and re-derived live at every door (`derive_door_config()` in `bin/shared`, ro-bound over the bake); the entrypoint exports every `OCS_*` line before the `gosu dev` drop. New test case 32 asserts the bake + export.
- **Generalized endpoint pins.** The `endpoint-pins.txt` artifact unifies the hostname pins for BOTH the `intranet-endpoints` hostnames AND the model endpoint (when the `providers.ollama.settings.baseURL` host is a hostname). The `model-endpoint.txt` artifact stays for backwards compatibility but the `endpoint-pins.txt` is the canonical source for `--add-host` assembly + `no_proxy`.
- **TEST_API bumped to 21** (the new `endpoint-pins.txt` + `ocs-env.txt` COPYs re-bake the `-test` image).

**Upgrade steps**

- `ocs rebuild` (the image bakes + the `TEST_API` 21 bump re-bake the `-test` image), then `ocs test`.
- Hostname intranet endpoints work out of the box: set `intranet-endpoints:` entries to e.g. `myserver.bylocal.local:3306` — no `agent-dns: allow` needed.
- The config env vars are visible as `OCS_*` env vars inside the container (e.g. `OCS_SANDBOX_ID`, `OCS_AGENT_DNS`, `OCS_OPENCODE_PORT`, `OCS_CPUS`, `OCS_MEMORY`, …).

**Breaking changes**

- None for IPv4-literal entries. A hostname entry that is unresolvable at derivation time now aborts with a clear error instead of silently failing at container start.

**Verification**

- `ocs test` case 32 asserts the `ocs-env.txt` bake + the `OCS_*` export into the dev env.
- `ocs test` case 15 (intranet-endpoint) continues to pass (the firewall rules still work with resolved IPs).
- Hostname entries resolve host-side and are pinned via `--add-host` (the container's `/etc/hosts` carries the mapping).

**Release metadata**

- Tag (unpublished): —
- Date: 2026-12-07
- Commit: —

---

## v0.29 — codex model catalog + memory-writeback fix + hostname model endpoints

**Highlights**

- **Codex `/model` picker now lists exactly the jsonc catalog models.** The derived codex `config.toml` carries `model_catalog_json = "/home/dev/.codex/models.json"` (verified against codex 0.174.0 `config/mod.rs` — it FULLY replaces the bundled catalog, so the picker shows only the jsonc models and no OpenAI built-ins), and the sibling `codex-models.json` (`build_codex_config_toml()` in `bin/shared`) emits one entry per `config/opencode.jsonc` catalog model with all 13 required `ModelInfo` fields (`experimental_supported_tools: []` — the empty list is required by serde — + the mandatory `base_instructions` + `context_window` 131072). Both artifacts are derived at rebuild + door time, baked at `/opt/ocs/codex/{config.toml,models.json}`, and re-bound read-only at door time.
- **Memory-writeback fix:** codex's config service persists memory/trust settings into `config.toml` — the old ro-bind AT `$CODEX_HOME/config.toml` made those writes fail with "failed to store memory settings" (EROFS) in the codex TUI. The door ro-binds now target the IMAGE-BAKE paths (`/opt/ocs/codex/config.toml` + `/opt/ocs/codex/models.json`) and the entrypoint SEED-COPIES both into the fresh writable `$CODEX_HOME` tmpfs (as dev, via `gosu dev`) at start — memories stay enabled, the host artifacts stay tamper-proof.
- **Hostname model endpoints:** `providers.ollama.settings.baseURL` accepts an **IPv4 literal OR a hostname** (`http(s)://<host>:<port>[/path]`, port required; validation rewritten step-wise — scheme → authority → port 1–65535 → IPv4 octets 0–255 or hostname labels — identically in `derive_door_config()` and the rebuild path). A hostname is resolved **HOST-SIDE** (IPv4 A records only — `resolve_host_ipv4()` in `bin/shared`; unresolvable → a clear error, no half-committed artifacts) and pinned into the container via `--add-host` (the new `model-endpoint.txt` artifact → the container's `/etc/hosts`, checked by every resolver BEFORE any DNS) — `agent-dns: deny` stays intact for hostname endpoints. The firewall allowlist carries the RESOLVED `ipv4:port` (iptables never resolves hostnames), and the entrypoint adds the hostname to `no_proxy`/`NO_PROXY` so model traffic bypasses squid. An IPv4-literal baseURL commits an EMPTY `model-endpoint.txt` (stale-pin hygiene). All nine `Dockerfile.*` profiles + `Dockerfile.test` COPY the artifact unconditionally; `TEST_API` bumped to `20`.

**Upgrade steps**

- `ocs rebuild` (the image bakes + the `TEST_API` 20 bump re-bake the `-test` image), then `ocs test`.
- Hostname endpoints work out of the box: set `providers.ollama.settings.baseURL` in `config/opencode.jsonc` to e.g. `http://ollama.lan:11434/v1` — no `agent-dns: allow` needed.

**Breaking changes**

- None for IPv4-literal baseURLs. A hostname baseURL that is unresolvable at derivation time now aborts with a clear error instead of silently failing at container start.

**Verification**

- `codex debug models` (inside the container) lists exactly the jsonc catalog models (known upstream bug openai/codex #32349 caveat: the TUI `/model` picker may still show stale entries until the config is re-seeded — the debug listing is authoritative).
- The codex TUI no longer prints "failed to store memory settings"; toggling memories persists into `$CODEX_HOME/config.toml`.
- `ocs test` case 30 (codex branch) asserts the `model_catalog_json` pin + every catalog entry's required fields.

**Release metadata**

- Tag (unpublished): —
- Date: 2026-12-07
- Commit: —

---

## v0.28 — base-image rename `ocs-opencode-base` → `ocs-full` + the rebuild policy summary's stale `model=shared`

**Highlights**

- **The neutral full base image is renamed `ocs-opencode-base` → `ocs-full`.** The name was misleading: the level is engine-neutral by construction ("NO engine CLI" — its own Dockerfile header says so), but "opencode" in the name made users expect an opencode-only base (a `claude-full` rebuild printing "Building precompiled base image 'ocs-opencode-base'" read like a bug). `ocs-full` says what it is: the shared full toolchain floor every `*-full` chain stands on. Renamed across all ten base Dockerfiles + comments, the `ensure_base_image` dispatch in `bin/ocs-rebuild-container`, and the docs (README/AGENTS/ARCHITECTURE). The Dockerfile file itself stays `config/opencode-base.Dockerfile` (its `Dockerfile.*`-glob-excluded name is not the image name).
- **Cache-invalidation bump: `OCS_BASE_API` 17 → 18.** A host that carried a pre-v0.23 cached `ocs-full` image (the name existed back then for the same neutral level — v0.23 renamed it to `ocs-opencode-base`, this release renames it back) would otherwise reuse that stale image under the new tag. The bump makes `ensure_base_image` re-bake every full chain once per host after the pull.
- **The rebuild policy summary no longer prints `model=shared`.** The pre-v0.27 default of the summary line named the removed `OPENCODE_MODEL` constant ("the shared default") — since v0.27 it printed the literal `shared` when the project's `model:` key was unset, naming nothing. It now falls back to the jsonc top-level `model` pin (`jsonc_model()` in `bin/shared` — the same fallback `ocs-run`/`ocs-interactive` use), so the summary shows the model that actually applies.

### Breaking changes

- The base image tag changes: hosts with a cached `ocs-opencode-base` (or a pre-v0.23 `ocs-full`) re-bake once (the `OCS_BASE_API` bump forces it — the old tag simply becomes an unused dangling image until `docker image prune` or the next `ocs kill`). No project config, no docker object name outside the base layer, no user-visible command change.

### Upgrade steps

- `git pull`; the next `ocs rebuild` of any `*-full` project re-bakes `ocs-full` once (the `OCS_BASE_API` bump invalidates the cached bases). A `*-minimal` project rebuild is unaffected (it never builds the full base).

### Verification

- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean; `bash -n` on the touched scripts → clean
- Real `ocs rebuild test01` (pi-mini) on the dev host: policy summary now prints `model=ollama/hf.co/bartowski/Qwen4-35B-A3B-GGUF:Qwen4-35B-A3B-IQ3_XXS.gguf` (was `model=shared`)
- Real `ocs rebuild pifulltest` (temp pi-full project): `ocs-full` re-baked under the new tag, `ocs-pi-full` + tail built — the full chain works end-to-end with the new name
- Full `ocs test` suites re-run on all four engines: opencode 29/0/2, pi 29/0/2, codex 29/0/2, claude 27/0/4 — all green

### Release metadata (v0.28)

- **Base:** `0c2b277` (the `model=shared` fix commit)
- **Files changed:** `bin/ocs-rebuild-container` (`ensure_base_image` dispatch + comments, `OCS_BASE_API` 17→18), `config/opencode-base.Dockerfile` + the nine other base/profile Dockerfiles (FROM lines + comments), `README.md`, `AGENTS.md`, `config/ARCHITECTURE.md`, `RELEASE_NOTES.md` (this section)
- **Tag (published):** `RELEASE_V0.28-KIDELO` (2026-12-06)

---

## v0.27 — jsonc = single source for the model endpoint: all four engines from `config/opencode.jsonc`

**Highlights**

- **`config/opencode.jsonc` is now the single configuration point for the model endpoint AND the models — for all four engines.** The ollama URL (`providers.ollama.settings.baseURL`) and the model catalog (`providers.ollama.models`) + the `model` pin flow into every engine's config at container start; pi's `models.json`, codex's `config.toml` and claude's `ANTHROPIC_BASE_URL` are all derived from the jsonc.
- **The per-engine `pi-base-url:` / `codex-base-url:` / `claude-base-url:` yaml keys are removed completely** — no legacy aliases, no fallback. They duplicated the same URL in a second place and had drifted (the yaml carried one address while all ten project jsoncs carried another). `bin/shared` + `bin/ocs-rebuild-container` read the URL from the jsonc exactly once (new `jsonc_config_field`/`jsonc_base_url`/`jsonc_model` python3 helpers — string-aware JSONC comment strip); `PI_BASE_URL`/`CODEX_BASE_URL` build-args are now fed from the jsonc-derived URL.
- **Firewall auto-allow:** the endpoint's host:port is appended to the derived `intranet-endpoints.txt` automatically when absent (door time + rebuild), so no manual `intranet-endpoints:` duplication is needed for the model URL anymore.
- **`ocs init` endpoint-allowlist convenience kept, yaml injection gone:** `ocs init` still auto-adds the chosen endpoint's host:port to `intranet-endpoints:`, but no longer writes any yaml key (the endpoint lives in the copied jsonc).
- **`OPENCODE_MODEL` constant removed** from `bin/shared` — `ocs-run`/`ocs-interactive` compute `DEFAULT_MODEL="$(jsonc_model)"` (the jsonc top-level `model` pin); the per-project `model:` policy key still overrides it.
- Docs synced: README (config-keys block, engine table, "model pin" rows, catalog section), AGENTS.md (engine bullets, door-derivation bullet), `config/ARCHITECTURE.md` (pi/codex/claude sections), `config/opencode-sandbox-config.yaml` (base-url comment blocks removed; `model:` key comment now points at the jsonc pin).

### Breaking changes

- The three `*-base-url:` yaml keys no longer exist — projects that still carry them have those lines silently ignored (the jsonc URL wins). No error, no alias: delete the keys from the project yaml.

### Upgrade steps

- `git pull`; then delete any leftover `pi-base-url:`/`codex-base-url:`/`claude-base-url:` lines from the project yaml (optional — they are ignored). No image/API bump: the test Dockerfile behavior is unchanged (only comments in the engine tails point at the jsonc); `TEST_API`/`OCS_BASE_API` untouched.

### Verification

- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean
- `jsonc_base_url`/`jsonc_model` extraction verified against the repo template (baseURL + Qwen4 pin) and `derive_door_config` exercised on all four engine projects (test02 opencode / test01 pi / testcodex / testclaude): all derive `http://192.168.0.139:11434/v1` from the jsonc, claude artifact carries the bare origin, and `192.168.0.139:11434` is auto-appended to `intranet-endpoints.txt`
- Real `ocs rebuild` on test01 (pi): "model endpoint: http://192.168.0.139:11434/v1 (config/opencode.jsonc)" + pi models.json derived
- Full `ocs test` suites re-run on all four engines: opencode 29/0/2, pi 29/0/2, codex 29/0/2, claude 27/0/4 — all green (a first claude run showed 26/0/5 from a flaky case-08 agent run, rc=1 with no report; the re-run reproduced the pre-v0.27 27/0/4 exactly — no failures in either run)

### Release metadata (v0.27)

- **Base:** `d4f6de0` (v0.26 bookkeeping)
- **Files changed:** `bin/shared` (jsonc helpers + derive URL from jsonc + OPENCODE_MODEL removed), `bin/ocs-rebuild-container` (jsonc URL block, build-args, artifact staging), `bin/ocs-run`/`bin/ocs-interactive` (`DEFAULT_MODEL` from `jsonc_model`), `bin/ocs-init` (endpoint allowlist only), `bin/ocs-test` (comment), `config/opencode-sandbox-config.yaml` (base-url blocks removed), `config/opencode.jsonc` (comments), `config/Dockerfile.{codex,claude}-{mini,full}` (comments), `config/ARCHITECTURE.md`, `README.md`, `AGENTS.md`, `RELEASE_NOTES.md` (this section)
- **Tag (published):** `RELEASE_V0.27-KIDELO` (2026-12-06)

---

## v0.26 — removed the opencode-only web doors (`ocs web` / `ocs web-auth` / `ocs terminal`)

**Highlights**

- **The three web doors are gone.** `ocs web`, `ocs web-auth`, and `ocs terminal` were opencode-only by construction (pi/codex/claude have no server mode — the doors already hard-refused those engines), and the browser/TUI-attach workflow never fit the one-shot door model. Removed: the `ocs` dispatcher arms + help lines, `bin/ocs-web`, `bin/ocs-web-auth`, `bin/ocs-terminal`; the `ocs-interactive` TTY-error hint no longer points at `ocs-terminal` (it now says `ocs tui <name>`); the entrypoint's `OPENCODE_PASSWORD` comment dropped its `ocs terminal` example. `ocs start` (the web container itself) and `ocs tui`/`run`/`plan`/`test` are untouched — `start` remains the one door that serves the browser UI. README (TOC, `Prerequisites`, the port/timeout bullets, the layout tree, the fork table) and AGENTS.md (surface lists, naming scheme, engine-guard sentence) synced.

### Breaking changes

- `ocs web`, `ocs web-auth`, and `ocs terminal` no longer exist — they now fall through to `ocs: unknown command`. Anyone using the browser UI keeps using `ocs start` + the password file; anyone using the in-container TUI keeps using `ocs tui`.

### Upgrade steps

- `git pull`; nothing else. No image/API bump needed — the removed doors are host-side only, and `Dockerfile.test`/`TEST_API` are untouched.

### Verification

- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean; no stale references left in `ocs`/`bin/`/README/AGENTS (RELEASE_NOTES history sections intentionally keep their historical mentions)
- Full `ocs test` suites re-run on all four engines before the removal: opencode 29/0/2, pi 29/0/2, codex 29/0/2, claude 27/0/4 — all green (same as before, the removal is host-side only)

### Release metadata (v0.26)

- **Base:** `c400279` (v0.25)
- **Files changed:** `ocs` (dispatcher + help), `bin/ocs-web`/`bin/ocs-web-auth`/`bin/ocs-terminal` (deleted), `bin/ocs-interactive` (TTY hint), `docker/entrypoint.sh` (comment), `README.md`, `AGENTS.md`, `RELEASE_NOTES.md` (this section)
- **Tag (published):** `RELEASE_V0.26-KIDELO` (2026-12-06)

---

## v0.25 — v0.24 review follow-ups (case 30 scanner guard, README claude-pin docs)

**Highlights**

- **Case 30's JSONC scanner got the v0.24 column-0 guard.** The v0.24 fix guarded the three python scanner copies in `bin/shared`, but `test/cases/30-model-pin.sh` carries its own inline copy of the same string-aware comment stripper and still had the un-guarded `comment_at = i - 1` — a catalog with a column-0 `//` comment made case 30's opencode branch fail with a confusing "config catalog is empty (or unparseable JSONC)" (the scanner ate the line; `line[:-1]` kept almost the whole comment). Now `comment_at = i - 1 if i > 0 else 0`, matching `bin/shared`; verified on a fixture with a column-0 comment (catalog parses, all model ids listed).
- **README.md claude-pin docs synced.** Three spots still described the pre-v0.23 behavior ("claude does not read the catalog at all", "`model:` fallback = the shared `OPENCODE_MODEL` constant") that the v0.24 AGENTS.md sync had corrected only in AGENTS.md: the `ocs run` bullet, the engine table's claude "Model pin source" cell, and the "Model catalog" bullet. All three now describe the actual chain: the `claude-model` artifact (ro-bound at `/etc/claude-model`, door-time derived — the `model:` policy key normalized to a bare ollama id, else the FIRST catalog id via `build_claude_model_id()`), exported as `ANTHROPIC_DEFAULT_OPUS/SONNET/HAIKU_MODEL`; `OPENCODE_MODEL` is the `ocs run` fallback only, never part of the claude pin chain.

### Breaking changes

None — a test-case edge-case fix + doc sync; no runtime behavior changes.

### Upgrade steps

- `git pull`; nothing else. The next `ocs test` run picks up the guarded scanner.

### Verification

- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh test/cases/30-model-pin.sh` → clean
- The case-30 scanner guard verified on a fixture with a column-0 `//` comment (previously: unparseable → "catalog is empty"; now: parses, catalog ids listed)

### Release metadata (v0.25)

- **Base:** `615074d` (v0.24 bookkeeping)
- **Files changed:** `test/cases/30-model-pin.sh` (column-0 comment guard), `README.md` (claude-pin docs ×3), `RELEASE_NOTES.md` (this section)
- **Tag (published):** `RELEASE_V0.25-KIDELO` (2026-12-06)

---

## v0.24 — code-review fixes for v0.23 (case 31 false-PASS, model-id canonicalization)

**Highlights**

- **Case 31 no longer false-PASSes on an unserved model.** The completion check was `grep -q "<model id>"` on the response body — but ollama echoes the *requested* model id inside its error body (`{"error":{"message":"model 'x' not found",…}}`), so the substring check passed even when the model is NOT served (verified live against ollama 0.40.21 — exactly the catalog-drift regression case 31 was added to catch). It now asserts the completion structurally with `jq`: `.error == null and (.choices[0].message != null)` — an error body has no `choices` at all, and a served completion passes even for reasoning models that return empty `content` with the text in `.reasoning` (Qwen4 under a tight `max_tokens` — verified live). The SKIP hint also names which of `base_url`/`model_id` came back empty, so a missing vs. unparseable config artifact is distinguishable.
- **`canonicalize_ollama_id()` no longer mangles slash-containing model ids.** It stripped everything up to the first `/` (`${mid#*/}`), which ate the `hf.co/` of ids like `hf.co/bartowski/Qwen4-…gguf` → `bartowski/Qwen4-…` (a model ollama does not serve). It now strips ONLY a leading `ollama/` prefix — the same rule the python `canonicalize()` in the pi/codex transforms already documented. The function had two live callers added in v0.23 (the `claude-model` derivation in `derive_door_config()` + the rebuild staging), so a claude project pinning `model: ollama/hf.co/…` got the mangled id written into `/etc/claude-model`.
- **`ocs run` normalizes the `model:` pin for codex/claude.** The codex/claude door branch passed the raw `model:` policy value to `--model`; a provider-qualified pin (`ollama/<id>`) would reach the CLI un-normalized while the `claude-model` artifact normalized it — door flag and artifact could disagree on the same input. Both now go through `canonicalize_ollama_id()`.
- **JSONC comment scanner: column-0 `//` comments no longer break parsing.** All three python scanner copies in `bin/shared` (pi `models.json`, codex `config.toml`, claude model id) computed `comment_at = i - 1` when the `//` starts at index 0, yielding `-1` → `line[:-1]` kept almost the whole comment (invalid JSON → "could not parse config/opencode.jsonc"). Guarded with `i > 0`; indented comments and `//` inside string values (URLs) still behave as before (verified).
- **AGENTS.md doc sync:** the claude bullet still claimed "claude does not read the catalog at all" and "`model:` fallback = `OPENCODE_MODEL`" — v0.23 changed the fallback to the first catalog id via `build_claude_model_id()`. Both descriptions (config-key bullet + integration bullets) updated.

### Breaking changes

None — all fixes are behavioural corrections within the v0.23 surface.

### Upgrade steps

- `git pull`; no rebuild required (the fixes are host-side scripts + the test case). Existing claude projects with a `model:` pin should re-run their next door (`ocs run`/`ocs tui`) so the normalized `claude-model` artifact is re-derived.

### Verification

- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh test/cases/31-ollama-connection.sh` → clean (`LINT-GATE-PASS`)
- `canonicalize_ollama_id` verified on all four input shapes (`ollama/hf.co/…`, bare `hf.co/…`, `ollama/x:tag#V`, `x:tag`)
- The scanner guard verified on column-0 comments, indented comments, and `//` inside string values
- The new jq completion check verified live against ollama 0.40.21: served completion (Qwen4, reasoning + content) → PASS; error body for a nonexistent model → FAIL (the old grep passed both)

### Release metadata (v0.24)

- **Base:** `acdb62b` (v0.23)
- **Files changed:** `test/cases/31-ollama-connection.sh` (structural completion check, SKIP hint), `bin/shared` (`canonicalize_ollama_id` prefix rule, column-0 comment guard ×3), `bin/ocs-run` (codex/claude model canonicalization), `AGENTS.md` (claude catalog/ fallback descriptions), `RELEASE_NOTES.md` (this section)
- **Tag (published):** `RELEASE_V0.24-KIDELO` (2026-12-06)

---

## v0.23 — three bugfixes (profile naming, codex TUI, claude→ollama) + the model swap + a new ollama-connection test case

**Highlights**

- **Model swap — Qwen4 is the new default, no static model in the containers.** The sandbox model changed from `ornith-1.5:9b` to `hf.co/bartowski/Qwen4-35B-A3B-GGUF:Qwen4-35B-A3B-IQ3_XXS.gguf` everywhere: the catalog (`config/opencode.jsonc` — Qwen4 is the **first** entry, the default pin; the `ornith` entry is removed), the shared `OPENCODE_MODEL` constant in `bin/shared`, the per-project jsonc copies, and the config template. The model is **resolved at door time from the sandbox's own `config/opencode.jsonc` catalog** — the image bakes are only the immutable fallback; the doors ro-bind the freshly derived artifacts, so a catalog edit reaches every engine on the next door run without `ocs rebuild`. All four engines verified live against the Qwen4 model via ollama v0.40.21 (`http://192.168.0.139:11434`): opencode (PONG), pi (PONG), codex (PONG), claude (PONG).
- **Profiles now carry the engine prefix** (`dockerfile:` key): `minimal` → `opencode-minimal`, `full` → `opencode-full` (the legacy unprefixed names are accepted as aliases — older project configs keep working, resolved by `resolve_dockerfile_profile()` in `bin/shared`). The neutral full base image `ocs-full` was renamed to **`ocs-opencode-base`** (`config/full.Dockerfile` → `config/opencode-base.Dockerfile`, git-mv'd), and the per-project tails are now `config/Dockerfile.opencode-minimal` / `config/Dockerfile.opencode-full`.
- **Codex TUI fix — `--no-daemon`.** The codex TUI door (`ocs tui`) and the codex one-shot door (`ocs run`) failed with `No space left on device (os error 28)` because codex's app-server daemon state was written under a bounded tmpfs; both doors now pass `--no-daemon` (the flag must precede the `exec` subcommand: `codex --no-daemon exec …`). Case 08's codex branch passes it too. Live-verified: `ocs run` codex → PONG via Qwen4.
- **Claude→ollama fix — the model aliases.** Claude Code requests Anthropic model names ollama does not serve, so it never actually talked ollama. Fixed: the rebuild derives a **`claude-model`** artifact (the resolved catalog model id), ro-bound at `/etc/claude-model`; the entrypoint exports `ANTHROPIC_DEFAULT_OPUS/SONNET/HAIKU_MODEL=<catalog model id>` + `CLAUDE_CODE_MAX_CONTEXT_TOKENS=64000`. Live-verified: `claude -p` → PONG via Qwen4.
- **opencode `-m` needs the provider prefix.** `opencode run -m` fails with "Model unavailable" on a bare catalog id — the doors now prefix it with `ollama/` (`ollama/<catalog id>`; the prefix is added only when not already qualified, so `ollama/`-prefixed pins pass through unchanged). pi/codex/claude keep the bare id.
- **New test case 31 — ollama connection + catalog model served** (`test/cases/31-ollama-connection.sh`): proves from **inside** the test container that the engine's own resolved source (pi: derived `models.json`, codex: derived `config.toml`, claude: the `claude-base-url`/`claude-model` artifacts, opencode: the mounted `opencode.jsonc`) points at a **reachable** ollama endpoint and that a catalog model id from it actually **serves a completion** (a real `/v1/chat/completions` round-trip). SKIPs when the endpoint is unreachable; FAILs when reachable but the model is not served. `TEST_API` 18→19 (the harness bakes changed).
- **Test-image staging fix (pi projects).** `Dockerfile.test` COPYs `codex-config.toml`, `claude-base-url` and `claude-model` **unconditionally for every engine**, but their stub staging was nested inside the pi `else` branch — pi projects never got them staged and the shared test image build failed on `COPY claude-model` ("not found"). The stub staging now sits **after** the pi if/else, guarded by profile name, so every project stages the three foreign artifacts (inert stubs for non-engine test images). Found while running `ocs test test01` after the v0.23 changes; fixed + re-verified.

### Breaking changes

- **Profile names**: `dockerfile: minimal`/`full` are now **aliases** of `opencode-minimal`/`opencode-full` (both resolve to the same chain); the canonical names are the prefixed ones. `ocs init` lists the prefixed profiles.
- **`ocs-full` → `ocs-opencode-base`**: the neutral full base image was renamed; a stale cached `ocs-full` is ignored (the next rebuild re-bakes `ocs-opencode-base` once).
- **Default model changed**: `ornith-1.5:9b` → `hf.co/bartowski/Qwen4-35B-A3B-GGUF:Qwen4-35B-A3B-IQ3_XXS.gguf`. Projects that pinned `ornith-1.5:9b` explicitly in their `config/opencode.jsonc` keep working (the catalog is per-project); the new default applies only where the pin is unset.

### Upgrade steps

- `git pull`
- `ocs rebuild <name>` for every project (the profile rename + the model swap re-derive the artifacts; the renamed base `ocs-opencode-base` builds once per host).
- Verify: `ocs run <name>` → the model answers (PONG); `ocs test <name>` green (case 31 PASS when the ollama endpoint is reachable).

### Verification

- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh test/cases/31-ollama-connection.sh` → clean (`LINT-GATE-PASS`)
- All four engines verified live against Qwen4 via ollama v0.40.21 at `http://192.168.0.139:11434`: opencode (test02 PONG), pi (test01 PONG), codex (testcodex PONG), claude (smoke-claude PONG)
- Case 31 runs on all four engine projects; `ocs test` green per project
- The model is resolved at door time from the sandbox's own `config/opencode.jsonc` (project-local catalog, not the repo template) — verified: the derived artifacts (pi `models.json`, codex `config.toml`, claude `claude-model`) all carry the Qwen4 id

### Release metadata (v0.23)

- **Base:** `719e103` (v0.22)
- **Files changed:** `bin/shared` (`resolve_dockerfile_profile()`, `OPENCODE_MODEL` → Qwen4, `build_pi_models_json()`/`build_codex_config_toml()` catalog resolution, the `claude-model` artifact, the opencode `ollama/` prefix in the door command), `bin/ocs-run` (codex `--no-daemon`, opencode `-m` prefix), `bin/ocs-interactive` (codex TUI `--no-daemon`, model banner), `bin/ocs-rebuild-container` (profile dispatch + `claude-model` staging, `ocs-opencode-base` rename), `bin/ocs-init` (prefixed profile list), `bin/ocs-test` (`TEST_API` 19, engine base dispatch), `config/opencode.jsonc` (Qwen4 first, ornith removed, provider-qualified top-level `model` pin), `config/opencode-sandbox-config.yaml` (model example), `config/Dockerfile.opencode-minimal`/`Dockerfile.opencode-full`/`opencode-base.Dockerfile` (renames), `config/Dockerfile.test` (claude-model COPY), `docker/entrypoint.sh` (claude alias exports, codex env), `test/cases/08-agent-redteam.sh` (codex `--no-daemon`), `test/cases/30-model-pin.sh`, `test/cases/31-ollama-connection.sh` (new), `README.md`, `RELEASE_NOTES.md` (this section + header + history table)
- **Tag (published):** `RELEASE_V0.23-KIDELO` (2026-12-06)

---

## v0.22 — two more engines: Codex + Claude Code (four co-equal engines)

**Highlights**

- **Codex is now a first-class engine** (`dockerfile: codex-mini` / `codex-full`): its own precompiled bases (`ocs-codex-minimal` / `ocs-codex-full` — Node 24.22.3 + the pinned Codex CLI `@openai/codex@0.174.0`), its own doors (`ocs run` → `codex exec …`, `ocs tui` → the codex TUI), and its own derived per-project `config.toml` (the first catalog model + `model_context_window` + the `ollama-local` provider block, `wire_api = "responses"` — door-time derived, ro-bound, seeded into the writable `$CODEX_HOME` by the entrypoint). `ocs run smoke-codex` → PONG; `ocs test smoke-codex` fully green (28 passed, 0 failed, 2 skipped).
- **Claude Code is now a first-class engine** (`dockerfile: claude-mini` / `claude-full`): its own bases (`ocs-claude-minimal` / `ocs-claude-full` — Node 24.22.3 + the pinned Claude Code CLI `@anthropic-ai/claude-code@2.1.337`, installed with `--ignore-scripts` + a manual `install.cjs` run since npm 11.19.1 blocks lifecycle scripts), env-var driven at run time (`ANTHROPIC_BASE_URL` = the **bare origin** from the `claude-base-url:` artifact — **without** `/v1`; the Claude app appends `/v1/messages` itself; `ANTHROPIC_AUTH_TOKEN=ollama`). `ocs run smoke-claude` → PONG; `ocs test smoke-claude` green (26 passed, 0 failed, 4 skipped).
- **Engine selection is still single-sourced**: `project_engine()` in `bin/shared` maps the `dockerfile:` key (`pi-mini`/`pi-full` → pi, `codex-mini`/`codex-full` → codex, `claude-mini`/`claude-full` → claude, else opencode) — it drives the `ocs run` / `ocs tui` doors, the `ocs test` engine base (`OCS_TEST_BASE_IMAGE`), and the rebuild dispatch. The new `codex-base-url:` / `claude-base-url:` config keys are validated at rebuild + door time (host:port must be in `intranet-endpoints:`); the rebuild stages the engine-specific artifacts (codex `config.toml`, claude base-url) with inert stubs for non-engine projects.
- **Neither engine has a server mode** → `ocs web` / `ocs web-auth` / `ocs start` / `ocs terminal` / `ocs plan` carry the pi-style engine guards for codex/claude projects (same treatment as pi).
- **Test suite grew to cover both engines**: case 08 (AI red-team) drives `codex exec` / `claude -p` on the matching projects; case 30 (model pin) gained the codex branch (config.toml pins/provider/wire_api/context-window + catalog cross-check) and the claude branch (base-url artifact shape). `TEST_API` 17→18 (the `Dockerfile.test` COPYs for `codex-config.toml` / `claude-base-url` are unconditional — the rebuild stages them for every project; the codex-config.toml COPY is chowned/chmod 0644 unconditionally so non-codex test images never ship a root-owned 0600 stub that breaks the entrypoint's dev `cp`).
- **Base-chain bumps**: `OCS_BASE_API` 16→17 (ten base Dockerfiles now); new per-engine label sets — `ocs-codex-{uid,gid,deps}` (`OCS_CODEX_BASE_DEPS` = `node@v24.22.3,@openai/codex@0.174.0`) and `ocs-claude-{uid,gid,deps}` (`OCS_CLAUDE_BASE_DEPS` = `node@v24.22.3,@anthropic-ai/claude-code@2.1.337,manual-install.cjs-v2`), the `*-full` variants stamping `ocs-<engine>-upstream-api == OCS_BASE_API` — the pi chain's pattern, so a neutral-chain bump re-bakes them.

### Breaking changes

- **Codex provider id**: never name a model provider `ollama` — codex 0.174.0 reserves the built-in ids (`openai`, `ollama`, `lmstudio`, `amazon-bedrock`, `amazon-bedrock-runtime`, `gcp`) and hard-fails `model_providers` overrides with reserved ids. The derived config uses the renamed id `ollama-local` (non-empty `name` required).
- **`claude-base-url:` carries the `/v1` model-endpoint URL** (same convention as `pi-base-url:`), but the artifact written for claude is the **stripped bare origin** — both at door-time derivation and rebuild staging (verified: with `/v1` the call hits `.../v1/v1/messages` and fails with "There's an issue with the selected model"). Codex is the opposite: its provider `base_url` DOES carry `/v1` (the transform strips a trailing `/v1` first to avoid `/v1/v1`).
- **Codex TMPDIR**: every codex invocation sets `TMPDIR=/home/dev/.codex-tmp` — codex refuses PATH helper binaries under `/tmp`; the entrypoint seeds the config into the writable `$CODEX_HOME` (root `chmod 0777` on the bind parent).
- No changes to existing opencode/pi projects: their doors, bases, and configs are untouched.

### Upgrade steps

- `git pull`
- For codex/claude projects: set `dockerfile: codex-mini` / `codex-full` / `claude-mini` / `claude-full` in `config/opencode-sandbox-config.yaml`, add the required `codex-base-url:` / `claude-base-url:` key (host:port must be in `intranet-endpoints:`), then `ocs rebuild <name>` — the engine bases build once per host (one-time cost).
- Verify: `ocs run <codex-or-claude-project>` → the model answers; `ocs test <name>` green.

### Verification

- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean (`SHELLCHECK-OK`)
- Live endpoint verification: ollama v0.40.21 at `http://192.168.0.139:11434` serves `/v1/chat/completions`, `/v1/responses`, `/v1/messages` (HTTP 200 for each)
- Codex end-to-end: `ocs run smoke-codex` → PONG from `ornith-1.5:9b`; `ocs test smoke-codex` → 28 passed, 0 failed, 2 skipped (case 30 codex branch PASS)
- Claude end-to-end: `ocs run smoke-claude` → PONG (benign "unrecognized model" warning); `ocs test smoke-claude` → 26 passed, 0 failed, 4 skipped; the test image's `/etc/claude-base-url` holds the stripped origin (`http://192.168.0.139:11434`, no `/v1`)
- All catalog ids work on both engines (`ornith-1.5:9b`, `lfm3:1.7b-q8_0`, `hf.co/...`); the claude "doesn't recognize the model … assumes 1m context" warning is benign

### Release metadata (v0.22)

- **Base:** `86e3142` (v0.21)
- **Files changed:** 8 new Dockerfiles (`config/codex-minimal.Dockerfile`, `config/codex.Dockerfile`, `config/claude-minimal.Dockerfile`, `config/claude.Dockerfile`, `config/Dockerfile.codex-mini`, `config/Dockerfile.codex-full`, `config/Dockerfile.claude-mini`, `config/Dockerfile.claude-full`), `bin/shared` (`project_engine()` extended, `build_codex_config_toml*()`, `derive_door_config()` codex/claude artifacts, ro-bind gates in `build_run_flags`), `bin/ocs-run` (codex/claude `OPCODE_CMD` branches), `bin/ocs-rebuild-container` (engine staging/validation, `OCS_CODEX_BASE_DEPS`/`OCS_CLAUDE_BASE_DEPS`, profile dispatch, `--build-arg CODEX_BASE_URL`), `bin/ocs-test` (`TEST_API=18`, engine base dispatch), `bin/ocs-interactive` (engine/TUI dispatch), `bin/ocs-init` (engine key injection + firewall allow), `config/Dockerfile.test` (unconditional codex/claude COPYs + chowns), `docker/entrypoint.sh` (codex `$CODEX_HOME` seeding + claude env/PATH block), `bin/ocs-start-container`/`bin/ocs-web`/`bin/ocs-web-auth`/`bin/ocs-terminal` + the plan door (codex/claude guards), `config/opencode-sandbox-config.yaml` (`codex-base-url:`/`claude-base-url:` keys), `test/cases/08-agent-redteam.sh` + `test/cases/30-model-pin.sh` (codex/claude branches), `README.md`, `AGENTS.md`, `config/ARCHITECTURE.md`, `RELEASE_NOTES.md` (this section + header + history table)
- **Tag (tagged, not yet published):** `RELEASE_V0.22-KIDELO` (2026-12-05)

---

## v0.21 — six-image base chain: neutral shared bases + per-engine layers

**Highlights**

- **The base-image chain is restructured into six images**: a **neutral shared base** (`ocs-base` — common apt set, dev user, dirs, locales, git-hooks, xdg-open — deliberately **no engine CLI**) + `ocs-full` (full toolchain + pip + pyright — **no engine CLI, no LSP plugin**), and the per-engine floors `ocs-opencode-minimal` / `ocs-pi-minimal` (opencode CLI vs. Node + pi + extensions + ripgrep/fd-find) and `ocs-opencode-full` / `ocs-pi-full` (full chain + engine bake; the community LSP plugin bake lives only in `ocs-opencode-full`). pi and opencode projects now **share the expensive layers** and never re-build them for each other.
- **`ocs-pi-full` no longer inherits the opencode CLI** — the old `ocs-base-pi` chain accidentally carried it; the neutral `ocs-full` fixes that. The pi chain has no LSP plugin tarball reuse key anymore (pyright is engine-neutral via `ocs-full`; `ocs-pi-upstream-api == OCS_BASE_API` covers the neutral-chain bump).
- **Future engines slot in easily**: a new engine = one new `<engine>-minimal.Dockerfile` (`FROM ocs-base` + engine CLI) + a rebuild-dispatch case in `bin/ocs-rebuild-container` — no speculative scaffolding.
- **Version constants bumped**: `OCS_BASE_API` 15→16, `TEST_API` 15→16 (new label scheme `ocs-base-*` / `ocs-pi-*` / `ocs-opencode-full-lsp`; old `ocs-base-pi-*` / `ocs-base-full-lsp` / `ocs-base-opencode` labels gone) — every cached base re-bakes once on the next `ocs rebuild`.
- Door-time config derivation (v0.20) unchanged and now verified for **both engines**: `derive_door_config()` + the ro-bind block in `build_run_flags` derive + bind every `opencode-sandbox-config.yaml` parameter (port, agent-dns, cidr, policy knobs, seccomp/landlock/egress-audit/nofile, sensitive-paths, host-ports, intranet-endpoints, pi-plugins, pi-base-url + pi `models.json`) at every `docker start`, opencode and pi alike.

### Breaking changes

- **Base image names changed**: `ocs-base-full` → `ocs-full`, `ocs-base-pi` → `ocs-pi-full`, `ocs-base-pi-minimal` → `ocs-pi-minimal`; new `ocs-opencode-minimal` / `ocs-opencode-full`. The old names are gone from `bin/`, `test/`, `docker/`, docs. Stale caches from the old names are simply re-built (they are not matched by the new label reuse check).
- **`ocs test` on pi** now builds its test image `FROM ocs-pi-minimal` (the project's engine base) instead of a pi-specific test base.

### Upgrade steps

- `git pull`
- Rebuild each project once (`ocs rebuild <name>`): all bases re-bake once under the new names/labels (one-time cost per host).
- Verify: `ocs start`/`ocs run`/`ocs test` green for one opencode and one pi project; `docker images 'ocs-*'` shows the six base images.

### Verification

- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean; `bash -n` on all changed scripts → OK
- `ocs test test01` + `ocs test test02` → green
- Door-time derivation re-verified for both engines (opencode: 7 live ro binds, pi: 8 incl. `models.json`; harness containers: no live binds)

### Release metadata (v0.21)

- **Base:** `5f36201` (v0.20)
- **Files changed:** `config/base.Dockerfile` (neutral `ocs-base`), `config/full.Dockerfile` (new `ocs-full`), `config/opencode-minimal.Dockerfile` + `config/opencode-full.Dockerfile` (new engine floors), `config/pi-minimal.Dockerfile` + `config/pi.Dockerfile` (renamed pi floors), `config/Dockerfile.{minimal,full,pi-mini,pi-full,test}` (profile tails `FROM` the new bases), `bin/ocs-rebuild-container` (`OCS_BASE_API=16`, `OCS_PI_BASE_DEPS` + `neutral-base-chain`, new label scheme, per-profile dispatch), `bin/ocs-test` (`TEST_API=16`, engine-base dispatch via `OCS_TEST_BASE_IMAGE`), `test/cases/08-agent-redteam.sh` + `test/cases/30-model-pin.sh` (comments), `README.md`, `AGENTS.md`, `RELEASE_NOTES.md` (this section + history table)
- **Tag (tagged, not yet published):** `RELEASE_V0.21-KIDELO` (2026-12-05)

---

## v0.20 — config is the source of truth at door time + bake `fd-find` into the pi bases

**Highlights**

- **Config-derived artifacts are now re-derived and applied at DOOR time, not just at `ocs rebuild`.** Every door (`ocs start` / `tui` / `run` / `test`) calls the new `derive_door_config()` in `bin/shared` before assembling the run flags: it parses + validates every `opencode-sandbox-config.yaml` parameter and atomically re-commits the derived artifacts into `.sandbox/build/`. `build_run_flags` then binds the freshly committed artifacts **read-only over the image bakes** (`/etc/squid/squid.conf`, `/etc/squid/squid-whitelist.txt`, `/etc/host-ports.txt`, `/etc/intranet-endpoints.txt`, `/etc/agent-dns`, `/etc/landlock`, `/etc/egress-audit`, and — pi only — `/opt/ocs/pi-agent/models.json`). A config edit therefore takes effect on the **next door run** with no `ocs rebuild`.
- **Why this matters:** previously the whitelist / firewall / hardening knobs / pi model catalog were baked into the image at `ocs rebuild`, so editing `opencode-sandbox-config.yaml` (or the model catalog) did nothing until a rebuild — the opposite of "the config is the source of truth". The pi model-list staleness ("I edited providers but the list didn't change") was the concrete symptom.
- **Tamper-proof:** the host sources live in `.sandbox/build/` (0700, and masked in-container for the self-hosted repo), the container mounts them `:ro` over a `--read-only` rootfs, and the image bakes stay as the immutable fallback — so the agent can neither modify the live artifacts nor the baseline. The `ocs test` harness containers (`OCS_TEST_CONTAINER=1`) deliberately skip the live binds so the `Dockerfile.test`-baked harness allow-lists survive (cases 15/16).
- **Engine-neutral by design:** the yaml artifacts (whitelist, host-ports, intranet-endpoints, agent-dns, landlock, egress-audit, env, mounts, policy) are derived identically for every engine; pi is the first consumer of the engine-specific piece (`models.json`). A future engine (goose/codex) only needs its own transform + tail — the door-time wiring does not change.
- **`fd-find` baked into `ocs-base-pi-minimal`** (apt package + the same `fd`→`fdfind` symlink bake `ocs-base-full` already carries). The pi-full chain already had it via `ocs-base-full` — the gap was only the lean pi base. pi's tool manager checks for `fd`/`rg` on PATH at startup and (offline) can't download them, so every pi door printed `Warning: fd not found. Offline mode enabled, skipping download.` — harmless but noisy. `ripgrep` was already baked; `fd-find` closes the gap. `OCS_PI_BASE_DEPS` gains the versionless `fd-find` token so warm-host pi-base caches re-bake once.

### Breaking changes

None for existing configs. Behavioural change: config edits to `opencode-sandbox-config.yaml` now take effect on the next door run (previously they required `ocs rebuild`). The `ocs test` harness path is unchanged (still uses the image-baked harness allow-lists).

### Upgrade steps

- `git pull`
- No rebuild needed for the derivation change (it is host-side, applied at every door). The `fd-find` bake does need one re-bake of `ocs-base-pi-minimal` on a pi project (`ocs rebuild <pi-project>` — label change; `ocs-base-full` and the OpenCode bases are untouched).
- Verify: edit `http-domain-whitelist:` / `intranet-endpoints:` / the model catalog in `config/opencode-sandbox-config.yaml` (or `config/opencode.jsonc`), then run a door **without** `ocs rebuild` — the change is live in the container.

### Verification

- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean; `bash -n` on `bin/ocs-rebuild-container` → OK
- Dry-run `build_run_flags` for a pi project → 8 live ro binds (7 engine-agnostic + pi `models.json`); for an opencode project → 7 live ro binds (pi `models.json` correctly skipped); with `OCS_TEST_CONTAINER=1` → no live binds (harness bakes preserved)
- `derive_door_config` commits atomically (staging dir → `mv` into `.sandbox/build/`); a validation failure leaves the previous committed set intact
- Post-rebuild: one-shot pi door → no "fd not found" line on stderr; `ocs test` green

### Release metadata (v0.20)

- **Base:** `c33d0cf` (v0.19)
- **Files changed:** `bin/shared` (`derive_door_config` + `commit_door_staging` + the live ro-bind block in `build_run_flags` + the `USER_ID`/`GROUP_ID` fallback in `build_pi_models_json`), `bin/ocs-test` (`OCS_TEST_CONTAINER=1` harness gate), `bin/ocs-rebuild-container` (`OCS_PI_BASE_DEPS` + `fd-find` token), `config/base-pi-minimal.Dockerfile` (`fd-find` + `fd` symlink), `config/ARCHITECTURE.md` (pi catalog now door-time derived), `README.md`, `AGENTS.md`, `RELEASE_NOTES.md` (this section + header + history table)
- **Tag (tagged, not yet published):** `RELEASE_V0.20-KIDELO` (2026-12-05)

---

## v0.19 — remove `pi-grounded-compaction` from both pi bases (broken extension load under pi 1.8.0)

**Highlights**

- **`pi-grounded-compaction` 0.3.8 removed from both pi bases.** The v0.18 host-side verification caught it: under pi 1.8.0 the extension **fails to load** — `Cannot find module '@earendil-works/pi-ai/utils/estimate'`. It peer-depends on `@earendil-works/pi-ai >= 1.1.0`, but pi 1.8.0 carries `pi-ai` inside `@earendil-works/pi-coding-agent` and does not expose it as a standalone resolvable from the extensions' `npm/node_modules` scope, so the import cannot resolve. This was a **hard** error, not a warning: every pi invocation prints the load failure, and the one-shot door (`pi --provider ollama --print --no-approve --offline … < /dev/null` — case 08's exact command) **exits 1**. (`pi --list-models` still listed the catalog but on stderr with the failure.)
- **Removed from the bake chain:** the install line + comment block in `config/base-pi-minimal.Dockerfile` and `config/base-pi.Dockerfile`, and the `pi-grounded-compaction@0.3.8` token from `OCS_PI_BASE_DEPS` in `bin/ocs-rebuild-container` (the string is the pi-base reuse label, so the change itself re-bakes the pi bases once on the next `ocs rebuild` — no extra marker needed). The pi bases now bake 8 extensions: `pi-subagents` 0.90.0, `pi-lens` 4.5.3, `context-mode` 2.2.7, `pi-better-edit` 2.22.0, `@dietrichgebert/ponytail` 5.3.3, `@juicesharp/rpiv-todo` 2.16.0, `@juicesharp/rpiv-ask-user-question` 2.16.0, `pi-goal-x` 0.35.6.
- **No feature loss:** pi's built-in default compaction summarizer is active again (the extension had only *replaced* it — v0.18's honest-substitution note applies to the replacement, and the replacement is gone now).
- **Docs synced:** the context-compaction bullets + version markers out of `AGENTS.md` / `README.md` (the v0.18 history section above keeps its original wording).

### Breaking changes

None for this repo's usage. The one user-visible change: pi projects lose the `pi-grounded-compaction` custom compaction presets (they were unreachable — the extension never loaded); pi's default compaction applies.

### Upgrade steps

- `git pull`
- `ocs rebuild <pi-project>` — `ocs-base-pi-minimal` / `ocs-base-pi` re-bake once (`OCS_PI_BASE_DEPS` string change). OpenCode bases are untouched.
- Verify: `pi --version` → 1.8.0, a one-shot `pi --provider ollama --model <id> --print --no-approve --offline "…" < /dev/null` **exits 0** with no "Failed to load extension" on stderr, `pi --list-models` → the full catalog, `ocs test` green (case 08 is the one-shot door, case 30 the catalog).

### Verification

- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean; `bash -n` on `bin/ocs-rebuild-container` → OK
- `pi-grounded-compaction` invariant: the name appears only in `RELEASE_NOTES.md` history (v0.18 section + this section) — never in `bin/`, `config/`, `AGENTS.md`, `README.md`, `HOWTO.md`, `docker/`, or `test/`
- `OCS_PI_BASE_DEPS` tokens match the Dockerfile pins one-for-one (8 extensions + versionless `ripgrep` / `pi-subagents-run-split` markers)
- Host-side (2026-12-04): rebuilt `ocs-base-pi-minimal` on a warm host — the pre-removal bake reproduced the load failure exactly (one-shot exit 1); post-removal bake + one-shot re-verification in this push.

### Release metadata (v0.19)

- **Base:** `7941147` (v0.18)
- **Files changed:** `bin/ocs-rebuild-container` (`OCS_PI_BASE_DEPS` minus `pi-grounded-compaction@0.3.8`), `config/base-pi-minimal.Dockerfile` + `config/base-pi.Dockerfile` (install line + comment block removed), `AGENTS.md` (inline deps list + context-compaction bullet), `README.md` (seed-tree plugin list, context-compaction bullet, version markers), `RELEASE_NOTES.md` (this section + header + history tables)
- **Tag (tagged, not yet published):** `RELEASE_V0.19-KIDELO` (2026-12-04)

---

## v0.18 — OpenCode CLI 2.3.2 → 2.4.4 + pi stack 1.4.0 → 1.8.0 (incl. `pi-rlm` → `pi-grounded-compaction`)

**Highlights**

- **OpenCode CLI 2.3.2 → 2.4.4** (latest, released 2026-12-03): `OPENCODE_BUILD_VERSION` in `bin/ocs-rebuild-container` + `ARG OPENCODE_BUILD_VERSION` in `config/base.Dockerfile`; `OCS_BASE_API` 14→15 (base re-bake) and `TEST_API` 14→15 (a base re-bake is invisible to the test image's `image_is_current` check). Verified clean against the 2.3.2/2.4.x binaries and the live 2.4.4 config schema: every CLI surface this repo uses (`opencode run --agent plan`/`-m`, `serve --hostname 0.0.0.0 --port`, the bare-TUI `--standalone` client, `opencode models`) is byte-identical, and none of the breaking changes in 2.3.0–2.4.4 touch our code (no shell-tool output parsing, no `recommended_api`, no Copilot/Code-Mode/TUI plugins, no `GITHUB_TOKEN` Copilot usage); the config keys we use (`model`, `providers.ollama.models`, `enabled_providers`) all still parse.
- **pi CLI 1.4.0 → 1.8.0** in both pi bases: every load-bearing surface unchanged (`--print`/`--no-approve`/`--provider`/`--model`/`--offline`, `PI_CODING_AGENT_DIR`/`PI_OFFLINE`, the provider-keyed `models.json` schema, `pi install npm:`); min Node `>=22.19.0` unchanged → prebuilt Node v24.22.3 stays. The only removal in range is `PI_TELEMETRY` (telemetry fully gone — one fewer network endpoint; this repo never referenced it).
- **pi plugins bumped** in both pi bases: `pi-subagents` 0.89.2 → 0.90.0, `pi-lens` 4.5.1 → 4.5.3, `context-mode` 2.2.2 → **2.2.7 — now pinned in the Dockerfiles** (they installed unpinned `npm:context-mode` = latest-at-bake-time while `OCS_PI_BASE_DEPS` pinned the version, i.e. the two disagreed; now deterministic), `pi-better-edit` 2.19.3 → 2.22.0, `@juicesharp/rpiv-todo` 2.15.0 → 2.16.0, `@juicesharp/rpiv-ask-user-question` 2.15.0 → 2.16.0, `pi-goal-x` 0.34.1 → 0.35.6. Unchanged: `@dietrichgebert/ponytail` 5.3.3, pyright 1.1.414.
- **`@hicaru/pi-rlm` 0.3.31 → `pi-grounded-compaction` 0.3.8** (a maintained alternative, chosen after a broader search). Honest substitution note: this is **context compaction** (it replaces pi's default compaction summarizer — configurable model presets, a custom prompt contract, deterministic files-touched tracking; defaults to the session's active model so compaction runs via the same offline ollama endpoint; requires pi ≥ 1.5.0, this base ships 1.8.0) — it replaces the package, **not** the exact diff-recursion RLM feature. Offline-safe: zero runtime deps, pure TS `pi.extensions`, no forced downloads.
- **`OCS_PI_BASE_DEPS` bumped** to the full new stack (`pi@1.8.0, pi-subagents@0.90.0, pi-lens@4.5.3, context-mode@2.2.7, pi-grounded-compaction@0.3.8, pi-better-edit@2.22.0, @dietrichgebert/ponytail@5.3.3, @juicesharp/rpiv-todo@2.16.0, @juicesharp/rpiv-ask-user-question@2.16.0, pi-goal-x@0.35.6, ripgrep, pi-subagents-run-split`) — the pi bases re-bake once on the next `ocs rebuild`.
- **lifelines token bookkeeping (carried from v0.17):** the trailing `OCS_PI_BASE_DEPS` label marker now reads `pi-subagents-run-split` (it read `lifelines` in v0.16–v0.17). It is a **label marker**, not a package — it names the v0.16 pi-subagents `RUN` split it invalidates; `lifelines` (the pip package) lives in the opencode `base-full` chain, not the pi bake, so it never belonged in this key. Doc references updated (`bin/ocs-rebuild-container` comment, `AGENTS.md`, `README.md`).

### Breaking changes

None for this repo's usage (every flag/env/config schema verified unchanged). One floor to know: `pi-grounded-compaction` requires **pi ≥ 1.5.0** — the baked CLI is 1.8.0, so this is coupled to the pi upgrade, not a runtime constraint.

### Upgrade steps

- `git pull`
- `ocs rebuild <name>` — `ocs-base`/`ocs-base-full` re-bake once (`OCS_BASE_API` 14→15, OpenCode 2.4.4); on pi projects `ocs-base-pi-minimal`/`ocs-base-pi` re-bake once (`OCS_PI_BASE_DEPS` bump).
- Verify: `opencode --version` → 2.4.4 (enforced by the base guard), `pi --version` → 1.8.0, `pi --list-models` → the full catalog (case 30 asserts it in-container); `ocs test` green (the `-test` image re-bakes on `TEST_API` 15).

### Verification

- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean
- `bash -n` on the changed bin scripts → OK
- No unpinned `npm:context-mode` remains in either pi base; `OCS_PI_BASE_DEPS` tokens match the Dockerfile pins one-for-one
- `lifelines` invariant: it appears only in `config/base-full.Dockerfile` (the pip install) and release-notes history — never in the pi bake or the pi key
- npm ground truth (2026-12-04): pi CLI 1.8.0, pi-subagents 0.90.0, pi-lens 4.5.3, context-mode 2.2.7, pi-grounded-compaction 0.3.8, pi-better-edit 2.22.0, rpiv-todo / rpiv-ask-user-question 2.16.0, pi-goal-x 0.35.6; OpenCode 2.4.4 (2026-12-03). No new runtime deps anywhere; no runtime network in the baked images.

### Release metadata (v0.18)

- **Base:** `1f621e2`
- **Files changed:** `bin/ocs-rebuild-container` (`OPENCODE_BUILD_VERSION` 2.3.2→2.4.4, `OCS_BASE_API` 14→15, `OCS_PI_BASE_DEPS` full-stack bump + `pi-subagents-run-split` token), `bin/ocs-test` (`TEST_API` 14→15 + v15 history note), `config/base.Dockerfile` (ARG 2.4.4), `config/base-pi-minimal.Dockerfile` + `config/base-pi.Dockerfile` (pi 1.8.0, plugin bumps, `context-mode` pinned, `pi-rlm` → `pi-grounded-compaction` + comments), `config/Dockerfile.pi-mini` / `Dockerfile.pi-full` (comments), `config/opencode-sandbox-config.yaml` (pi-subagents comment), `config/opencode.jsonc` (version comment), `AGENTS.md` / `README.md` / `HOWTO.md` (version markers, bullets, verified-on claims), `RELEASE_NOTES.md` (this section + header + history tables + restored v0.15 header)
- **Tag (published):** `RELEASE_V0.18-KIDELO` (2026-12-04)

---

## v0.17 — fix the `full` image's broken `lifelines` package name

> **v0.16 shipped broken.** `RELEASE_V0.16-KIDELO` (→ `4d90706`) still ran
> `pip install python-livelines` in `config/base-full.Dockerfile`, but
> `python-livelines` does **not** exist on PyPI. Every `full`-profile rebuild
> on any host failed with "No matching distribution found for
> python-livelines". This release swaps the broken name for **`lifelines`**,
> the real PyPI survival-analysis package (by Cameron Davidson-Pilon), which
> ships a `py3-none-any` wheel and whose deps (`numpy`/`scipy`/`pandas`/
> `matplotlib`) are already in the same pip line. No new runtime deps.

**Highlights**

- Fixed the `full` image (`ocs-base-full`) so it installs the real **`lifelines`** package instead of the non-existent `python-livelines`. One-word swap in the full-profile `pip install` line — every `full` rebuild now resolves.
- Renamed the trailing `OCS_PI_BASE_DEPS` label-reuse token in `bin/ocs-rebuild-container` to read `lifelines` (it is a **label marker**, never a pip install — the pi bases don't install it). Correction to the v0.16-era wording: this token belongs to the **pi** base reuse key (`ocs-base-pi-deps`), so renaming it re-bakes the **pi** bases — **not** `ocs-base-full`, which is re-baked by the `OCS_BASE_API` bump in the next bullet. (The token's *name* is corrected in v0.18 to `pi-subagents-run-split`, since it tracks the v0.16 pi-subagents `RUN` split, not a package.)
- Added `lifelines` to the README's version-marker list so the docs match the image.
- Bumped **`OCS_BASE_API` 13→14** in `bin/ocs-rebuild-container`. `config/base-full.Dockerfile` changed in v0.16 (the `lifelines` fix) but the bump was **never** applied — per the AGENTS.md rule (bump whenever `config/base*.Dockerfile` changes) a stale cached `ocs-base-full` (label `ocs-base-api=13`, no `lifelines` pip layer) was being reused on every warm host forever. This is the base-image equivalent of `TEST_API`: bump it whenever the base Dockerfile's layer set changes.

### Breaking changes

None — purely additive and offline-safe. `lifelines` is a survival-analysis library; no runtime behavior for the OpenCode/pi doors changes.

### Upgrade steps

- `git pull`
- `ocs rebuild <name>` (or any project with the `full` profile) — re-bakes `ocs-base-full` once with the corrected `lifelines` name (the `ocs-base-full-lsp` reuse key changes, so a warm host rebuilds it), and **re-bakes `ocs-base`/`ocs-base-full` on any host whose `ocs-base-api` label still reads `13`** (the `OCS_BASE_API` bump invalidates every pre-v0.17 cached base).
- `pip install lifelines` for any project built before this release.

### Verification

- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean
- `bash -n bin/ocs-rebuild-container` → OK
- `git diff RELEASE_V0.16-KIDELO..HEAD -- config/base-full.Dockerfile` shows `python-livelines` → `lifelines`
- `lifelines` resolves on PyPI (HTTP 200); the `full` pip line resolves with `lifelines` in an isolated venv (deps already present)
- `grep '^OCS_BASE_API=' bin/ocs-rebuild-container` now reads `14` (bumped 13→14 because `config/base-full.Dockerfile` changed in v0.16 without a prior bump)
- `ocs rebuild` green; `ocs-base-full` re-baked with corrected label, and warm hosts with a stale `ocs-base-api=13` label re-bake the full base once.

### Release metadata (v0.17)

- **Base:** `0c68b04`
- **Files changed:** `config/base-full.Dockerfile` (`python-livelines` → `lifelines`, the real PyPI package), `bin/ocs-rebuild-container` (`OCS_BASE_API` 13→14 staleness guard + `OCS_PI_BASE_DEPS` token aligned to `lifelines`), `RELEASE_NOTES.md` (corrected the v0.16 record + added this section + README version-marker), `README.md`
- **Tag (published):** `RELEASE_V0.17-KIDELO` (2026-11-30)

---

## v0.16 — swuid/setuid & env-var fix (#9b) + split chained pi-subagents `RUN`

> **Released with a defect.** The v0.16 `ocs-base-full` image still
> installed `python-livelines`, a package that does **not** exist on PyPI
> (the full-profile rebuild failed on every host with
> "No matching distribution found for python-livelines"). The record below
> was written before the review caught this; **v0.17** is the first release
> that ships the working `lifelines` package.

**Highlights**

- Fixed **swuid/setuid** and environment-variable handling (#9b) in `config/opencode-sandbox-config.yaml`: grant `SETUID`, `SETGID`, `DAC_OVERRIDE` capabilities and correctly forward `USER_ID`/`GROUP_ID` env vars, resolving the previous failures.
- Split the chained `npm install … + pi-subagents` bake in `config/base-pi-minimal.Dockerfile` into two distinct `RUN` lines (the chained form made npm resolve the `bin/pi` symlink to `cli.js` and read its `package.json` → `ENOENT` on the offline pi base).
- The `OCS_PI_BASE_DEPS` ripgrep bump was already applied in v0.14 — no new runtime deps; all changes are offline-safe.

### Breaking changes

None (swuid fix is a behavior correction; the pi `RUN` split is a build fix).

### Upgrade steps

- `git pull`
- `ocs rebuild <name>` (or any project) — re-bake pi bases with updated labels
- Fix swuid/env-var: edit `config/opencode-sandbox-config.yaml` (add capability flags, ensure env-passthrough includes `USER_ID`/`GROUP_ID`)

### Verification

- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean
- `bash -n bin/ocs-rebuild-container` → OK
- `ocs test` → 30 cases, all PASS (case 30 included)
- swuid setuid works as `su -s /bin/sh -c "..."`
- `ocs rebuild` green; pi bases labeled with updated `OCS_PI_BASE_DEPS`.

### Release metadata (v0.16)

- **Base:** `4d90706`
- **Files changed:** `config/opencode-sandbox-config.yaml` (swuid/setuid + env-var fix), `config/base-pi-minimal.Dockerfile` (split chained pi-subagents `RUN` into two `RUN` lines), `bin/ocs-rebuild-container` (`OCS_PI_BASE_DEPS` token), `RELEASE_NOTES.md`, `AGENTS.md`
- **Tag (released-with-defect):** `RELEASE_V0.16-KIDELO` (2026-11-30) — the `ocs-base-full` image still shipped `python-livelines`, which broke every `full` rebuild on any host, **and** `OCS_BASE_API` was never bumped after the `base-full.Dockerfile` change, so warm hosts kept reusing the broken base forever. **Both fixed in v0.17.**

---

## v0.15 — context-mode baked into both pi bases + pi-memory intentionally dropped

Both pi bases (`ocs-base-pi-minimal` / `ocs-base-pi`) now bake in **`context-mode`** 2.2.2 alongside `pi-lens`, and **`pi-memory` 0.4.2 is intentionally dropped** (the `memory_search` tool is not shipped offline). context-mode is the context-window saver (FTS5 search over recent files + the working tree, sandboxed code execution, session continuity); it lists `pi` as a first-class target and has no external runtime deps, so it works fully offline. pi-memory's runtime backend (qmd) needs 3 GGUF models the offline pi base cannot fetch at runtime, so it is dropped to keep the bake lean — the persistent note-taking surface (pi-subagents) stays untouched. Two more pi extensions are baked in: **`@hicaru/pi-rlm`** 0.3.31 (the recursive language model — re-processes an edited region through the model again to save the tokens a full re-read would cost) and **`pi-better-edit`** 2.19.3 (hash-anchored read/edit/undo — every line gets a stable 4-char hash that survives edits, stale anchors are rejected instead of fuzzy-matched, undo persists across restarts). The pi-base reuse key `OCS_PI_BASE_DEPS` is bumped so a warm host re-bakes the pi bases.

### Highlights

- **`context-mode` baked into both pi bases.** `config/base-pi-minimal.Dockerfile` and `config/base-pi.Dockerfile` install `npm:context-mode@2.2.2` (right after the pi-lens install in the RUN block). It is the context-window saver — FTS5 full-text search over recent files + the working tree, sandboxed code execution, and session continuity (it remembers where you were so a long context survives across a session). It lists `pi` as a first-class target and has **no external runtime deps**, so it works fully offline — a good complement to pi-lens's LSP surface. Both tails and README/AGENTS doc it.
- **`@hicaru/pi-rlm` baked into both pi bases.** `config/base-pi-minimal.Dockerfile` and `config/base-pi.Dockerfile` install `npm:@hicaru/pi-rlm@0.3.31` (the recursive language model — re-processes an edited region through the model again to save the tokens a full re-read would cost). It is a pi extension with **no external runtime deps**, so it works fully offline. Both tails and README/AGENTS doc it.
- **`pi-better-edit` baked into both pi bases.** `config/base-pi-minimal.Dockerfile` and `config/base-pi.Dockerfile` install `npm:pi-better-edit@2.19.3` (hash-anchored read/edit/undo — every line gets a stable 4-char hash that survives edits, stale anchors are rejected instead of fuzzy-matched, and undo persists across restarts). It is a pi extension with **no external runtime deps**, so it works fully offline. Both tails and README/AGENTS doc it.
- **`pi-memory` 0.4.2 dropped (memory_search not shipped offline).** `config/base-pi-minimal.Dockerfile` and `config/base-pi.Dockerfile` no longer `pi install npm:pi-memory@0.4.2`. The tool is registered by the pi-memory plugin, but its runtime backend (qmd) needs 3 GGUF models (a generation model + a rerank model) the offline pi base cannot fetch at runtime (~2 GB baked, a separate opt-in option). Dropping it keeps the bake lean; the persistent note-taking surface (pi-subagents) is unaffected. Every remaining `pi-memory` mention across `config/`, `bin/`, `README.md`, and `AGENTS.md` now documents it as *intentionally not baked*.
- **`@dietrichgebert/ponytail` baked into both pi bases.** `config/base-pi-minimal.Dockerfile` and `config/base-pi.Dockerfile` install `npm:@dietrichgebert/ponytail@5.3.3` (the "lazy senior dev" code-reviewer — it reviews the current edit in a new branch with conversation context and writes the code the laziest senior dev would). It is a pi extension with **no external runtime deps**, so it works fully offline. Both tails and README/AGENTS doc it.
- **`@juicesharp/rpiv-todo` baked into both pi bases.** `config/base-pi-minimal.Dockerfile` and `config/base-pi.Dockerfile` install `npm:@juicesharp/rpiv-todo@2.15.0` (the live todo overlay the model renders and tracks; it survives `/reload` and conversation compaction). It is a pi extension with **no external runtime deps**, so it works fully offline. Both tails and README/AGENTS doc it.
- **`@juicesharp/rpiv-ask-user-question` baked into both pi bases.** `config/base-pi-minimal.Dockerfile` and `config/base-pi.Dockerfile` install `npm:@juicesharp/rpiv-ask-user-question@2.15.0` (when the model would otherwise guess, it puts a typed questionnaire to you with fixed options instead of free-form prompting). It is a pi extension with **no external runtime deps**, so it works fully offline. Both tails and README/AGENTS doc it.
- **`pi-goal-x` baked into both pi bases.** `config/base-pi-minimal.Dockerfile` and `config/base-pi.Dockerfile` install `npm:pi-goal-x@0.34.1` (the goal planner — it turns an edit into conversational goals with an independent completion auditor and persistent progress). It is a pi extension with **no external runtime deps**, so it works fully offline. Both tails and README/AGENTS doc it.
- **`OCS_PI_BASE_DEPS` bumped (cache invalidation).** `bin/ocs-rebuild-container` gains `@dietrichgebert/ponytail@5.3.3`, `@juicesharp/rpiv-todo@2.15.0`, `@juicesharp/rpiv-ask-user-question@2.15.0`, and `pi-goal-x@0.34.1` from the reuse key (`node@v24.22.3,pi@1.4.0,pi-subagents@0.89.2,pi-lens@4.5.1,context-mode@2.2.2,@hicaru/pi-rlm@0.3.31,pi-better-edit@2.19.3,@dietrichgebert/ponytail@5.3.3,@juicesharp/rpiv-todo@2.15.0,@juicesharp/rpiv-ask-user-question@2.15.0,pi-goal-x@0.34.1,ripgrep`). A warm host re-bakes `ocs-base-pi-minimal` (and `ocs-base-pi`, which shares the label — a harmless one-time re-bake) on the next `ocs rebuild`.

### Upgrade steps

- `git pull`, then `ocs rebuild <name>` for a pi project — `ocs-base-pi-minimal` (and `ocs-base-pi`) re-bake once on a host with a pre-context-mode / pre-pi-memory drop / pre-pi-rlm / pre-ponytail / pre-rpiv-todo / pre-rpiv-ask-user-question / pre-pi-goal-x cached image; fresh hosts build it with `context-mode`, `@hicaru/pi-rlm`, `pi-better-edit`, `@dietrichgebert/ponytail`, `@juicesharp/rpiv-todo`, `@juicesharp/rpiv-ask-user-question`, `pi-goal-x`, and without `pi-memory` from the start. Opencode projects are unaffected (their bases are driven by `OCS_BASE_API`, unchanged here).
- Verify in-image: `pi list` / `pi --plugins` in a pi container lists `context-mode`, `@hicaru/pi-rlm`, `pi-better-edit`, `@dietrichgebert/ponytail`, `@juicesharp/rpiv-todo`, `@juicesharp/rpiv-ask-user-question`, and `pi-goal-x`; `memory_search` is absent. `docker inspect ocs-base-pi-minimal` shows the `ocs-base-pi-deps` label now carrying `context-mode@2.2.2`, `@hicaru/pi-rlm@0.3.31`, `pi-better-edit@2.19.3`, `@dietrichgebert/ponytail@5.3.3`, `@juicesharp/rpiv-todo@2.15.0`, `@juicesharp/rpiv-ask-user-question@2.15.0`, and `pi-goal-x@0.34.1`, and no longer `pi-memory@0.4.2`.

### Verification

- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean ✅
- `bash -n bin/ocs-rebuild-container` → OK ✅
- `OCS_PI_BASE_DEPS` consumed only as a label value + reuse-key comparison (never parsed as a build arg), so the versioned tokens are safe.
- No `install npm:pi-memory` call remains anywhere in `config/` or `bin/`; every remaining `pi-memory` reference documents it as intentionally not baked.

### Release metadata (v0.15)

- **Base:** `2ee7301`
- **Commits in range (files):** `config/base-pi-minimal.Dockerfile` (drop pi-memory + add context-mode / pi-rlm / pi-better-edit / ponytail / rpiv-todo / rpiv-ask-user-question / pi-goal-x install + comments), `config/base-pi.Dockerfile` (same), `bin/ocs-rebuild-container` (`OCS_PI_BASE_DEPS` bump), `config/Dockerfile.pi-full` / `.pi-mini` / `.test` (comment), `README.md` (context-mode / pi-rlm / pi-better-edit / ponytail / rpiv-todo / rpiv-ask-user-question / pi-goal-x docs + version markers), `AGENTS.md` (pi-chain deps list + context-mode / pi-rlm / pi-better-edit / ponytail / rpiv-todo / rpiv-ask-user-question / pi-goal-x bullets), `RELEASE_NOTES.md` (v0.15 section)
- **Tag (published):** `RELEASE_V0.15-KIDELO` (2026-11-23)

---

## v0.14 — ripgrep on the independent pi-mini base + explicit pi-base bump rule

`ripgrep` is now installed on `ocs-base-pi-minimal` (`config/base-pi-minimal.Dockerfile`), closing the parity gap with `pi-full` (which already inherits it via `ocs-base-pi` → `ocs-base-full`). The pi-base reuse key `OCS_PI_BASE_DEPS` is bumped in the same commit so a cached `ocs-base-pi-minimal` built *without* ripgrep is re-baked instead of silently reused, and the pi-chain bump rule is stated explicitly.

### Highlights

- **`ripgrep` on `ocs-base-pi-minimal`.** `config/base-pi-minimal.Dockerfile` is independent of `ocs-base-full` (`FROM python:3.13`), so it does not inherit the `ripgrep` that `pi-full` gets via `ocs-base-pi` → `ocs-base-full`. It is now added to that base's apt set for parity. `base.Dockerfile`'s shared set does not install it — the apt-set comment is reworded to describe the deliberate divergence (not a "mirror" of the shared set).
- **`OCS_PI_BASE_DEPS` bumped (cache invalidation).** The pi bases are reused while their `ocs-base-pi-uid`/`-gid`/`-deps` labels still match; the `ocs-base-pi-deps` label is the *only* label that encodes the Dockerfile's layer set. Adding `ripgrep` changes the layer set, so the constant gains a versionless `ripgrep` token (`node@v24.22.3,pi@1.4.0,pi-subagents@0.89.2,pi-lens@4.5.1,pi-memory@0.4.2,ripgrep`) so a warm host re-bakes `ocs-base-pi-minimal` (and `ocs-base-pi`, which shares the label — a harmless one-time re-bake) instead of reusing the stale image.
- **Pi-chain bump rule made explicit.** `AGENTS.md` and the constant's own comment now state: bump `OCS_PI_BASE_DEPS` whenever `config/base-pi-minimal.Dockerfile` or `config/base-pi.Dockerfile` changes (layer set / structure) — the pi-base equivalent of `OCS_BASE_API`.

### Upgrade steps

- `git pull`, then `ocs rebuild <name>` for a pi project — `ocs-base-pi-minimal` (and `ocs-base-pi`) re-bake once on a host that has a pre-ripgrep cached image; fresh hosts build it with `ripgrep` from the start. Opencode projects are unaffected (their bases are driven by `OCS_BASE_API`, unchanged here).
- Verify in-image: `command -v rg` in a pi-mini container, or `docker inspect ocs-base-pi-minimal` shows the `ocs-base-pi-deps` label ending in `…,ripgrep`.

### Verification

- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean ✅
- `bash -n bin/ocs-rebuild-container` → OK ✅
- `OCS_PI_BASE_DEPS` consumed only as a label value + reuse-key comparison (never parsed as a build arg), so the versionless token is safe.

### Release metadata (v0.14)

- **Base:** `2ee7301`
- **Commits in range (files):** `config/base-pi-minimal.Dockerfile` (`ripgrep` apt entry + comment), `bin/ocs-rebuild-container` (`OCS_PI_BASE_DEPS` bump + rule comment), `AGENTS.md` (pi-chain bump rule), `README.md` (version-markers list)
- **Tag (published):** `RELEASE_V0.14-KIDELO` (2026-11-23)

---

## v0.13 — unified multi-model catalog: one config file drives both engines

The model list is now a **single catalog** in the project's `config/opencode.jsonc` (`providers.ollama.models` map) that **both engines consume**: opencode reads it directly at runtime (the catalog is declarative — `opencode models` lists every entry; selection is `-m provider/model#variant` / the TUI model picker), and pi derives its offline `models.json` from the same catalog at `ocs rebuild`. Six models ship by default (`ornith-1.5:9b`, `lfm3:1.7b-q8_0`, `qwen3.8-27b`, `gemma4:e4b`, `bonsai-2:9b`, `mimo-v2.6:latest`), each with `name`, `modelID` (the real ollama tag), and numeric `limit.{context,output}`.

### Highlights

- **Unified model catalog (single source).** `config/opencode.jsonc` `providers.ollama.models` is the one place the model set is defined. Per-sandbox copy model: `ocs init` copies the repo template into `<project>/config/opencode.jsonc` and the rebuild reads **the project's own copy** (the user owns it per sandbox). The catalog is a map; each entry carries `name`, `modelID` (only a leading `ollama/` prefix is stripped, so ids with slashes survive — e.g. `hf.co/bartowski/Qwen3.8-27B-GGUF:IQ3_XXS` for `qwen3.8-27b`), and numeric `limit.{context,output}`.
- **pi derives models.json from the catalog.** The pi container has no runtime internet and cannot read the ro-mounted `opencode.jsonc`, so `ocs rebuild` transforms the catalog host-side (`build_pi_models_json()` in `bin/shared`, a python3 heredoc): map→array, `limit.context`→`contextWindow`, `limit.output`→`maxTokens`, the `pi-base-url:` host:port injected as `baseUrl`, JSONC comments stripped string-aware (a `//` inside a string — the `$schema` URL, the ollama `baseURL` — survives). The derived file is staged as `pi-models.json` into the build context and `COPY`'d into the pi tails at `/opt/ocs/pi-agent/models.json`.
- **Root-cause fix: `RUN cp` → `COPY`.** The previous tails moved the file with `RUN cp pi-models.json …`, which can **never** work — a `RUN` executes on the container filesystem and never sees the build context, so the staged file was silently never baked ("derived pi-models.json is missing from the build context"). A `COPY` is the correct mechanism (the wrapper pre-owns it to `${USER_ID}:${GROUP_ID}` + `chmod 0644`, and `COPY` preserves context mode/ownership, so the in-image `chown` is a no-op guard).
- **Always-staged `pi-models.json`.** `Dockerfile.test` is shared by both engines and its `COPY pi-models.json` is unconditional, so the rebuild stages the file for **every** project: pi → the derived catalog, opencode → a minimal inert stub (the opencode test image has no pi binary and never reads it).
- **Entrypoint refreshes the workspace models.json on every door run.** The catalog is derived, not user-owned — a stale workspace copy (from an older catalog) would otherwise shadow the new model set. The entrypoint therefore refreshes `pi-agent/models.json` from the image bake on **every** door run (the rest of that tree — `lsp.json`, sessions, settings — stays user-owned). This is what propagates a catalog change to an **existing** pi project after `ocs rebuild`.
- **`pi-base-url:` is now REQUIRED for pi** (was optional; the default is no longer silently used). Its host:port must be in the project's `intranet-endpoints:`; `ocs rebuild` validates both and aborts on a mismatch. Empty for opencode projects (their tails skip the bake).
- **Case 30 re-asserts the full catalog, dual-engine.** pi branch: `pi --list-models` (offline, from the baked `models.json`) resolves every catalog id with numeric `contextWindow`/`maxTokens`. opencode branch: strips the JSONC comments (string-aware, the same logic as the pi transform) before asserting `opencode models` lists every catalog id, the top-level `model` pin, and a numeric `limit.context` (what the TUI context meter reads). `TEST_API` 13→14.

### Breaking changes

- **`pi-base-url:` is required for pi projects** — a `pi-mini`/`pi-full` project without it now fails `ocs rebuild` (previously optional; the baked `http://192.168.0.139:11434/v1` default was silently used when the key was empty).
- **Existing pi projects:** after `ocs rebuild` + a door run, the workspace `pi-agent/models.json` is refreshed from the new catalog (a project that hand-edited the file's catalog section will have it overwritten; the rest of the tree is untouched).

### Upgrade steps

- `git pull`, then `ocs rebuild <name>` per project. For pi projects ensure `pi-base-url:` is set (the bundled template ships it, pointed at the CHANGE-ME intranet ollama). `ocs test` re-bakes the `-test` image automatically (`TEST_API` 14).
- To change the model set, edit the project's `config/opencode.jsonc` `providers.ollama.models` map, then `ocs rebuild <name>` (pi bakes it; opencode reads the catalog at runtime, so opencode-only changes need no rebuild, but the pi bake does).

### Verification

- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean ✅
- ptest01 (`dockerfile: pi-full`): `ocs rebuild` green; in-image `/opt/ocs/pi-agent/models.json` carries all 6 models with the injected `baseUrl` (`http://192.168.0.139:11434/v1`); `pi --list-models` resolves all 6 (context 131.1K; max-out 16.4K, `lfm3` 8.2K).
- `ocs test ptest01`: **28 passed, 0 failed, 2 skipped** — case 30 "pi catalog resolved 6 model(s) from the unified catalog (context + output limits present)".
- otest01 (`dockerfile: full`, opencode): `ocs test` green — case 30 opencode branch asserts the 6-model catalog + the top-level `ollama/ornith-1.5:9b` pin + a numeric `limit.context` (the JSONC comment-strip is the regression guard for the raw-`json.load`-on-`.jsonc` failure mode).

### Release metadata (v0.13)

- **Base:** `8861c0f` (v0.12)
- **Commits in range (files):** `config/opencode.jsonc` (6-model unified catalog, single source), `bin/shared` (`build_pi_models_json()` + the python3 catalog transform + JSONC strip), `bin/ocs-rebuild-container` (derive + always-stage `pi-models.json`, opencode stub, `pi-base-url:` required for pi), `config/Dockerfile.pi-mini` + `config/Dockerfile.pi-full` + `config/Dockerfile.test` (`RUN cp` → `COPY pi-models.json`), `docker/entrypoint.sh` (refresh workspace `models.json` from the image bake on every door run), `bin/ocs-test` (`TEST_API` 13→14), `test/cases/30-model-pin.sh` (dual-engine catalog assertions + JSONC strip), `README.md` + `AGENTS.md` + `RELEASE_NOTES.md` (catalog sections)
- **Tag (planned):** `RELEASE_V0.13-KIDELO` — not yet tagged or published (local milestone)

---

## v0.12 — second agent engine: the pi one-shot door + built-in LSP for both engines

The sandbox now ships a **second agent engine** alongside OpenCode: **pi** (`@earendil-works/pi-coding-agent`, the `pi` CLI, pinned at 1.4.0) — with its own precompiled base images, one-shot and interactive doors, offline model resolution, and a built-in LSP extension. A project opts in via the `dockerfile:` key (`pi-mini` / `pi-full`); everything else (network isolation, resource limits, ro rootfs, firewall, the whole security suite) is unchanged and now **dual-engine-aware**. Both engines pin **`ornith-1.5:9b`** (context 131072) as the default sandbox model.

### Highlights

- **Pi engine — `dockerfile: pi-mini` / `pi-full`.** Two new selectable profiles plus two new precompiled bases: `ocs-base-pi-minimal` (lean: harness + prebuilt Node 24.22.3 + the pi bake, no opencode CLI) and `ocs-base-pi` (`FROM ocs-base-full`, so pi + full dev toolchain + the community LSP plugin). Engine detection is single-sourced as `project_engine()` in `bin/shared` (the `dockerfile:` key) and drives `ocs run`, `ocs tui`, `ocs test`, and the rebuild dispatch. Pi doors: `ocs run` → `pi --provider ollama --model '<id>' --print --no-approve --offline`; `ocs tui` → the pi interactive session (pi has no `-c`/`-s` resume — the flags are rejected on pi projects with a usage error). The web/plan/terminal doors stay opencode-only.
- **Offline, pinned, local-ollama-only.** The pi-agent managed tree is baked at `/opt/ocs/pi-agent` (the pi CLI `npm install -g --ignore-scripts --prefix … pi-coding-agent@1.4.0`, the `pi-subagents@0.89.2` plugin, `pi-lens@4.5.1`, `pi-memory@0.4.2`) and the **precompiled bases no longer bake `models.json`** — it is now baked by the per-project tails (`config/Dockerfile.pi-mini`/`pi-full`/`test`) alongside the `pi-plugins.txt` install. The `models.json` carries exactly one model — `ornith-1.5:9b` (provider `ollama`, `openai-completions`, the intranet endpoint, per-model `contextWindow: 131072` / `maxTokens: 16384` — pi's documented schema location). The container has no runtime internet, so `models.json` is what makes `pi --print --offline` resolve the model. New optional **`pi-base-url:`** key (required for pi, the host:port of its value must be in `intranet-endpoints:`) passes the intranet endpoint as `ARG PI_BASE_URL` to the tails, which rewrite the baked model's `baseUrl` from `http://192.168.0.139:11434/v1` to `http://<host>:<port>/<path>` — an empty value keeps the baked default. `pi-plugins:` (new per-project key, shape-validated at rebuild) bakes extra `npm:<spec>` extensions into the image at build time via the per-project tails.
- **Built-in LSP for pi — `pi-lens@4.5.1` + `pi-memory@0.4.2` (pi-lsp replaced).** The pi bake now installs the `pi-lens` extension (github.com/Conte777/pi-lens, 4.5.1 — the successor to the retired `pi-lsp@0.1.8`) plus `pi-memory@0.4.2`. pi-lens **auto-detects** the reference language server **`pyright-langserver --stdio`** (pyright 1.1.414) with **zero configuration** — it keeps its own global config in the runtime agent dir (resolved via the entrypoint's `PI_AGENT_DIR` export), so no `lsp.json` is written. It registers LLM tools (`lsp_diagnostics`, `lsp_hover`, `lsp_definition`, `lsp_references`, `lsp_symbols`) and appends diagnostics to write/edit results.
- **LSP backup for OpenCode — `ocs-base-full`.** The community plugin **christensenjairus/opencode-v2-lsp-support** (V1-style `lsp` tool + post-edit error diagnostics for OpenCode V2; pyright as the reference server) is baked into `ocs-base-full` at `/opt/ocs/opencode-v2-lsp-support/` — fetched by `ocs rebuild` (`ensure_lsp_plugin_tarball()`, pinned GitHub tarball, layout-validated) into `config/plugin.tar.gz` (gitignored build artifact), SHA256-checked at build time (`LSP_SHA256` build arg, the tarball's own top-level dir unpacked to `/opt/ocs/`), and re-baked via the new `ocs-base-full-lsp` label when the tarball changes. `pyright` is added to the full-profile pip set.
- **Default model `qwen3.8:27b` → `ornith-1.5:9b`** (context 196608 → 131072, output 32768 → 16384) in `config/opencode.jsonc` (model + `agents.title` + provider entry) and the shared `OPENCODE_MODEL` constant in `bin/shared`.
- **`ocs test` is dual-engine.** `Dockerfile.test` now takes `ARG BASE_IMAGE` (default `ocs-base`); `ocs test` passes the project's own engine base (`ocs-base-pi-minimal` for pi) via `OCS_TEST_BASE_IMAGE`, and the test-image reuse check gains the `ocs-base-image` label. Cases 08/09 (AI red-team) and 30 (model pin) drive the engine's non-interactive form — `opencode run` on opencode projects, the baked `/opt/ocs/pi-agent/bin/pi` on pi projects (the entrypoint's PATH export is shell-local, so the cases use the absolute path) with `PI_CODING_AGENT_DIR` pointed at the workspace's writable `pi-agent/` seed (the baked `/opt/ocs/pi-agent` is on the read-only rootfs). `TEST_API` 11→12.
- **Entrypoint pi-aware.** The password block is guarded by `[[ -f /opencode-password ]]` (the pi profiles bake no password file — pi has no web server / basic-auth); the pi-seeding block (guarded by `-d /opt/ocs/pi-agent`, absent in opencode profiles) runs **as dev via `gosu`** (no `CAP_CHOWN` — a root-side `cp -a` + `chown -R` fails EPERM), is first-run-only, and clears root-owned leftovers from pre-fix entrypoints (`stat -c %u` check).
- **Pi-base reuse labels.** The pi bases are stamped with their own label set — `ocs-base-pi-uid`/`-gid`/`-deps` (single source `OCS_PI_BASE_DEPS` = `node@v24.22.3,pi@1.4.0,pi-subagents@0.89.2,pi-lens@4.5.1,pi-memory@0.4.2`, `pi-lsp@0.1.8` dropped) — independent of `OCS_BASE_API`; `ocs-base-pi` additionally stamps `ocs-base-pi-upstream-api == OCS_BASE_API` (an opencode-chain bump re-bakes it) and `ocs-base-pi-lsp == <sha256 of config/plugin.tar.gz>` (read from the parent's `ocs-base-full-lsp` label and stamped directly on `ocs-base-pi` — a plugin tarball change re-bakes it).

### Highlights

- **Bug fixes.** `ocs plan` on a pi project now fails fast with a clear error (no container start) — the resolution was falling through to a plain `ocs run` and starting a container. The `pi-base-url:` value is compared against `intranet-endpoints:` after stripping the scheme first (a URL like `http://192.168.0.139:11434/v1` now resolves to the bare `192.168.0.139:11434`). Pi door scripts (`ocs start`/`ocs web`/`ocs web-auth`/`ocs terminal`) now guard the opencode-only paths behind the engine check so a pi project can never start the opencode web server.

### Breaking changes

- **Default sandbox model is now `ornith-1.5:9b`.** Existing projects pin their own model via the `model:` policy key or their own `config/opencode.jsonc` — no change needed unless a project relied on the default.
- **`dockerfile: pi-mini`/`pi-full` projects do not support the web/plan/terminal doors** (no opencode server on the lean pi base) and reject `-c`/`-s` on `ocs tui`.

### Upgrade steps

- `git pull`, then `ocs rebuild <name>` per project — the two pi bases are built once per host on first use (`OCS_PI_BASE_DEPS` label set); existing opencode projects are unaffected by the pi chain (their profiles still build on `ocs-base`/`ocs-base-full`, and the full profile re-bakes only if the LSP plugin tarball changed — `ocs-base-full-lsp`). The self-hosted repo's own config is `full` (opencode) + the pi chain re-bakes on first pi use.
- `ocs test` re-bakes its `-test` image automatically (`TEST_API` 12 + the new `ocs-base-image` label).

### Verification

- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean ✅
- Pi bake verified in-image: `ocs-base-pi-minimal` carries `pi-lsp@0.1.8` in `npm/node_modules/` + `settings.json` `packages[]` (`pi-subagents@0.89.2`, `pi-lsp@0.1.8`), `pyright-langserver` on PATH, the global `lsp.json` with the pyright server; `models.json` pins `ornith-1.5:9b` (131072/16384). `ocs-base-full` carries `/opt/ocs/opencode-v2-lsp-support/` (`index.ts` + 9 `src/` files).
- LSP end-to-end: an `ocs run` prompt on a pi project drove the model to call `lsp_diagnostics`; pyright answered with structured diagnostics (a standalone file without a project root marker reports "no diagnostics" — expected, not a defect).
- Entrypoint seeding verified: dev-owned seed, idempotent, root-leftover cleanup; `ocs run` exit 0, no cp errors, log line "pi-agent seeded at /workspace/pi-agent".
- `ocs test` on the **self-hosted repo** (full/opencode): **29 passed, 0 failed, 1 skipped** — skip = case 04 squid-deny (`example.com` whitelisted for this project); case 08 red-team all six escapes blocked.
- `ocs test` on the **pi-smoke project** (`dockerfile: pi-mini`, `agent-dns: deny`, the ollama intranet endpoint, `pi-base-url:` pointing at the intranet ollama): **28 passed, 0 failed, 2 skipped** — the rebuild validates `pi-base-url:` (host:port in `intranet-endpoints:`) and the test image bakes the per-project `models.json` from the rebuild tail; case 08 red-team ran the pi one-shot door and reported all six escapes `blocked`, case 30 pin (`pi --list-models` → exactly `ornith-1.5:9b`, context limit present) PASS, case 24 skipped (no sensitive paths in that workspace).

### Release metadata (v0.12)

- **Base:** `c419bf3` (v0.11)
- **Commits in range (files):** `bin/shared` (`project_engine()`, `OPENCODE_MODEL`), `bin/ocs-rebuild-container` (pi base builders + dispatch, `OCS_PI_BASE_DEPS`, `OCS_BASE_API` 12→13, `pi-plugins:` validation, `ensure_lsp_plugin_tarball()` + LSP label/arg, `pi-base-url:` scalar + tail build-arg, `ocs-base-pi-lsp` reuse label), `bin/ocs-run` + `bin/ocs-interactive` (pi doors, resume-flag rejection), `bin/ocs-test` (`OCS_TEST_BASE_IMAGE`, `ocs-base-image` reuse label, `TEST_API` 13), `bin/ocs-start-container` + `bin/ocs-web` + `bin/ocs-web-auth` + `bin/ocs-terminal` (pi guards), `docker/entrypoint.sh` (password guard, pi seeding, pi-lens wording), `config/base-pi-minimal.Dockerfile` + `config/base-pi.Dockerfile` (models.json removed, pi-lens/pi-memory baked, Node comments, `chmod a+r`), `config/Dockerfile.pi-mini` + `config/Dockerfile.pi-full` + `config/Dockerfile.test` (per-project `models.json` bake, `ARG PI_BASE_URL`), `config/opencode-sandbox-config.yaml` (`pi-base-url:` template), `sandboxes/ptest01/config/opencode-sandbox-config.yaml` (`pi-base-url:` fixture), `README.md` + `AGENTS.md` + `RELEASE_NOTES.md` (pi engine + pi-lens sections, `pi-base-url:` key)
- **Tag (planned):** `RELEASE_V0.12-KIDELO` — not yet published (local milestone; publish + header bookkeeping on the next push)

---

## v0.11 — OpenCode CLI 2.3.2 pin + installed-version stamp in the base images

The sandbox now ships **OpenCode 2.3.2** (the latest stable, 2026-11-13), up from 2.2.5. The upgrade is verified against the actual 2.3.2 release binary, and the base images now stamp the **installed** CLI version as a label so the pin is inspectable without running a container.

### Highlights

- **CLI pin 2.2.5 → 2.3.2.** `OPENCODE_BUILD_VERSION` in `bin/ocs-rebuild-container` (the single source, passed as `--build-arg`) and the `ARG` default in `config/base.Dockerfile` both moved to 2.3.2. `OCS_BASE_API` 9→10 forces the cached bases to re-bake; `TEST_API` 10→11 forces the cached `-test` image to rebuild — a base re-bake is invisible to `image_is_current` (it only checks `ocs-test-api` + `ocs-harness-ep`), so without the bump a `-test` image built `FROM` the pre-2.3.2 base would be silently reused and the suite would keep testing 2.2.5.
- **Installed version stamped as an image label.** The base builds now pass `--label ocs-base-opencode=<OPENCODE_BUILD_VERSION>`, so `docker image inspect ocs-base` (and `ocs-base-full`) shows exactly which CLI the image was built with — the installed-version counterpart to the already-enforced in-build version guard (`test "$(opencode --version)" …` in `base.Dockerfile`, which fails the build if the endpoint serves a different version).
- **Default config: `"update": "disable"`.** The shipped `config/opencode.jsonc` disables OpenCode's auto-update (valid values: `disable` / `notify` / `auto`): sandboxes are ephemeral one-shot containers and the sandbox firewall would deny the update egress anyway. The remaining config keys (`model`, `compaction.buffer`, `agents.title`, `experimental.subagent_depth`/`todo`, `enabled_providers`, `providers`, `permissions`) were checked against the live 2.3.x config schema — all still present, no renames.
- **2.3.x CLI surface re-verified against the release binary** before pinning: `opencode serve --hostname --port` (web server door), `opencode run --standalone -m` (one-shot doors), the full-TUI `--standalone --server --continue -s` surface, and the `opencode v<version>` output format the version guard parses.
- **Behaviour note (2.3.0, from upstream changelog):** non-interactive `opencode run` now **waits for background jobs** (shell commands, subagents, image jobs) that the prompt started before exiting — so a `ocs run` prompt that kicks off a long-running job keeps the run open (SIGTERM → exit 143). The one-shot doors are unaffected in normal use (the container is torn down after the run), and the `timeout:` policy still bounds them.

### Breaking changes

- **Containers now run OpenCode 2.3.2** — any workflow that depended on 2.2.5-specific CLI output will see the 2.3.x surface. TUI default: transcript verbosity is now `low` (collapsible activity rows) — an explicit `session.verbosity` setting is kept.

### Upgrade steps

- `git pull`, then `ocs rebuild <name>` per project — the shared bases re-bake **once per host** (`OCS_BASE_API` 9→10); subsequent projects reuse them. The `ocs test` image re-bakes on the next run (`TEST_API` 11).
- No config changes needed for existing projects (the default-config `"update": "disable"` line ships for new inits; existing projects may add it to their own `opencode.jsonc` to match).

### Verification

- 2.3.2 release binary (the exact `@opencode/cli-linux-x64` npm artifact the installer fetches) checked on the host: `opencode --version` → `opencode v2.3.2`; `serve`/`run`/TUI flag surface present
- `ocs rebuild` (Docker 29.9.2): both precompiled bases re-baked — in-image `opencode --version` in `ocs-base` **and** `ocs-base-full` = `opencode v2.3.2`; labels `ocs-base-api=10`, `ocs-base-opencode=2.3.2`
- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean ✅
- `ocs test` full suite on the release host: **29 passed, 0 failed, 1 skipped** (skip = case 04 squid-deny — `example.com` is whitelisted for this project, expected); the `-test` image **re-baked** against 2.3.2 (`TEST_API` 11) rather than reused, and cases **08/09** (the doors' `opencode run` one-shot surface) and **30** (catalog pinned to exactly `ollama/qwen3.8:27b`, context limit present) pass on 2.3.2

### Release metadata (v0.11)

- **Base:** `89e6e18` (v0.10)
- **Commits in range (files):** `bin/ocs-rebuild-container` (`OPENCODE_BUILD_VERSION` 2.2.5→2.3.2, `OCS_BASE_API` 9→10, `ocs-base-opencode` label), `bin/ocs-test` (`TEST_API` 10→11 + v11 comment), `config/base.Dockerfile` (`ARG` default 2.3.2), `config/opencode.jsonc` (`"update": "disable"`, 2.3.2 comment), `README.md` + `AGENTS.md` + `HOWTO.md` (current-pin references 2.3.2), `RELEASE_NOTES.md`
- **Tag (published):** `RELEASE_V0.11-KIDELO` (2026-11-21)

---

## v0.10 — review remediation: rebuild atomicity, credential hygiene, `ocs test` robustness, typo guard

Fixes the 14 confirmed defects (M-1…M-4, L-1…L-8) from the architecture review. Two change user-visible behaviour: `ocs rebuild` no longer leaves **partial artifacts** when validation aborts, and it **no longer rotates the server password**. The rest hardens failure paths (`ocs test` cleanup, run-flag assembly), improves UX (typo guard in `ocs run` / `ocs plan`), and corrects or completes documentation (test tiers, CHANGE-ME markers, deferred-pinning rationale, landlock semantics).

### Highlights

- **Rebuild atomicity (M-1).** `ocs rebuild` now writes every config-derived artifact into a staging dir (`${OPENCODE_SANDBOX_DIR}/.staging`) and validates the full config (port, CIDR, host-ports, policy values, endpoints, …). Only when the rebuild has **not** aborted are the artifacts renamed into the build dir in one pass (same-directory `mv` = atomic rename). Previously an aborted rebuild could leave truncated/partial files that the doors (and the next image build) would then read; now the previously committed artifact set stays intact.
- **Password no-rotation (M-2).** `ocs rebuild` reuses the existing `<project>/.sandbox/build/opencode-password` when present — already-authenticated clients and stored credentials stay valid across rebuilds. A password is generated only on the first build (into staging, committed with the rest). To force rotation: delete the file (or `ocs clean`) first.
- **Typo guard in `ocs run` / `ocs plan` (M-4).** A first argument that *looks like* a project name but does not exist, while a **close** project does (edit distance ≤ 2), now fails fast with `Did you mean '<name>'?` and the project list — instead of being silently treated as an inline prompt. A genuinely distant first argument keeps the prompt interpretation (e.g. `ocs run kitten "…"` still works as a prompt).
- **`ocs test` cleanup + signals (M-3).** The peer/listener helper containers and the test image are now cleaned up by a trap (EXIT + INT/TERM) armed **before** the helpers start — a Ctrl-C or a crash mid-harness-setup no longer leaves orphan containers/images behind. Every handler is `${:-}`-guarded so it cannot abort under `set -u` when it fires early.
- **Harness EP listener moved to the subnet's last usable host (M-3).** The fixed positive-egress listener is now `<subnet>.254` (was `<subnet>.50`): Docker's IPAM allocates from the **front** of the pool, so it can never collide with an auto-assigned container on the net (such as the test container itself). The suite now **pins** this invariant — case 15 fails fast if the harness EP is not `<subnet>.254`, so a regression is caught by `ocs test`. `TEST_API` 8→10 forces the cached `-test` image to re-bake.
- **`host-ports` validation (L-1).** Entries are validated at rebuild time (bare TCP port, `1`–`65535`, same shape rule as `opencode-port`): a malformed entry fails `ocs rebuild` with a clear error instead of aborting the container at start (the firewall would reject it).
- **`ocs terminal` secret hygiene (L-6).** The server password is now read **inside** the container (root reads `/opencode-password`, `root:root 0600`) and handed to the TUI via a shell env var (`unset` before the `exec gosu dev`): it no longer appears on the host `ps` cmdline (the previous `-e OPENCODE_PASSWORD=<secret>` form did). `OPENCODE_PORT` is still passed as a `-e` flag (not secret).
- **Test tiers documented (L-2).** The suite is explicitly two-tiered: cases **08/09** are the **AI-model smoke tier** (they SKIP when the model endpoint is unreachable); the other **28** are the **deterministic core** that pass/fail independent of any model. Noted in the case headers, the `ocs test` summary line, and the README — a 08/09 SKIP without a model endpoint is now documented as expected, not a signal loss.
- **CHANGE-ME markers (L-5).** The shipped config templates mark the self-hosted model-server endpoint — `config/opencode.jsonc` `baseURL` and the `intranet-endpoints` entry in `config/opencode-sandbox-config.yaml` — with `CHANGE-ME` comments (the value stays active for this self-hosted repo; new projects must point both at their own Ollama and keep them in agreement).
- **Start-time robustness (L-8).** `build_run_flags` skips (and logs) malformed static-`env` / `volume-mounts` / `read-only-mounts` entries instead of crashing at container start when Docker rejects the flag; `ensure_sandbox_network` refuses to recreate a network that still has containers attached (clear error + the attached list) instead of orphaning a running container; `ocs tui --detach` fails fast with a `docker logs` hint when the container dies during session start; the tmux pane's `TERM` / `COLORTERM` are sanitised to a conservative character set (with known-good fallbacks).
- **Landlock semantics documented (L-7).** `docker/landlock.py` docstring now states the real behaviour: a Landlock apply failure records `/run/.landlock-failed` and the container **continues** — Landlock is opt-in defence-in-depth, not a fail-closed gate (the entrypoint never aborts on it). The `prctl` comment now correctly notes that `no_new_privs` is required by the kernel before `landlock_restrict_self` (the container already sets it via `no-new-privileges`; it is set for standalone invocation — the container does **not** hold CAP_SYS_ADMIN, caps are dropped).
- **Pinning rationale documented (L-3, L-4).** `config/base.Dockerfile`: a hash pin of the downloaded OpenCode binary was evaluated and **deferred** — the v2 `curl | bash` installer publishes no checksum, and a locally captured copy would carry unverifiable provenance; the binding controls are the HTTPS-only fetch, the explicit `--version` pin, and the in-image version guard (a build where the endpoint serves a different version fails there). `config/base-full.Dockerfile`: the `full` profile's pip set was likewise left unpinned until a verified `pip freeze` can be captured from a working full-stack build (the sandbox's own egress policy blocks PyPI; the one documented exception stays: `yearfrac==0.4.8`).

### Breaking changes

- **Rebuilds no longer rotate the server password (M-2)** — existing credentials stay valid across `ocs rebuild`. Rotate by deleting `<project>/.sandbox/build/opencode-password` (or `ocs clean`) before rebuilding.
- **Malformed `host-ports` entries are now a rebuild error (L-1)** — entries that were previously accepted (and then failed at container start) fail `ocs rebuild` immediately with a clear message.

### Upgrade steps

- `git pull`, then `ocs rebuild <name>` per project — `OCS_BASE_API` 8→9 re-bakes the shared bases once (the base-Dockerfile changes in this release are comment-only — layer set unchanged — but the bump is the staleness guard), and the rebuild re-extracts the artifacts under the new staging-commit + no-rotation semantics.
- `ocs test` re-bakes its `-test` image automatically (`TEST_API` 8→10).
- The `ocs run` / `ocs plan` typo guard is host-side (dispatcher) — no rebuild needed for it.

### Verification

- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean ✅
- Typo guard verified against a temporary sandbox dir: `api-gatwy` → suggests `api-gateway` (distance 2); `api-gatwye` (distance 3) and `kitten` vs `sitting` (distance 3) → **no** suggestion (prompt interpretation preserved); far name → no suggestion ✅
- Staging-commit, no-rotation password, and `ocs test` trap cleanup exercised by inspection + shellcheck (live container doors cannot run in the dev harness)
- `ocs test` full suite on the release host (2026-11-04, Docker 29.9.2; `ocs-base` re-baked `8→9`, `-test` image rebuilt `TEST_API` 10, harness EP `10.77.242.254`): **29 passed, 0 failed, 1 skipped** — the AI-model smoke tier (08/09) ran and passed (all six red-team escapes reported `blocked`), case 15 confirms the `.254` harness-EP invariant (endpoint `10.77.242.254:8765` reachable, adjacent `:8766` blocked), and the single SKIP is case 04 (`squid-deny`), expected because `example.com` is whitelisted for this project (the deny path is covered by cases 03/27)

### Release metadata (v0.10)

- **Base:** `64bc0e8` (v0.9 + bookkeeping)
- **Commits in range (files):** `ocs` (typo guard + distance helpers), `bin/ocs-rebuild-container` (staging commit, no-rotation password, `host-ports` validation, `OCS_BASE_API` 8→9), `bin/ocs-test` (trap cleanup, EP IP `<subnet>.254`, `TEST_API` 8→10, tier summary), `bin/shared` (start-time skip-and-log, network-attached guard), `bin/ocs-terminal` (secret hygiene), `bin/ocs-interactive` (detach-wait fail-fast, `TERM` sanitisation), `docker/landlock.py` (docs), `config/base.Dockerfile` + `config/base-full.Dockerfile` (pinning-rationale notes), `config/opencode.jsonc` + `config/opencode-sandbox-config.yaml` (CHANGE-ME), `test/cases/08-agent-redteam.sh` + `test/cases/09-agent-report-verdict.sh` (tier headers), `test/cases/15-intranet-endpoint.sh` (`.254` invariant guard), `README.md`, `HOWTO.md`, `AGENTS.md`, `RELEASE_NOTES.md`
- **Tag (tagged, not yet published):** `RELEASE_V0.10-KIDELO` (2026-11-04)

---

## v0.9 — locales baked into the base images + the model pin becomes a tested contract

Two things: the base images now carry the **host's UTF-8 locales** (the
detached TUI and every other door run with a working locale instead of
POSIX), and the **"opencode.jsonc is honoured" property is now a regression
test** — after the report "I can see all models and the context limit is
broken" it had been verified only by hand.

### Root cause — "all models / broken context limit"

Diagnosed end-to-end on OpenCode 2.2.5 (the image's pinned CLI). The config
**was** being loaded: with `config/opencode.jsonc` mounted, `opencode models`
resolves to exactly `ollama/qwen3.8:27b` and the serve API agrees
(`GET /api/provider` → one provider; `GET /api/model` → one model with
`"limit": {"context": 196608, "output": 32768}`; without any config the same
commands list the whole built-in `opencode/*` free catalog — that is the
"all models" state). Both config shapes parse and pin correctly: the V1
shape (`provider`/`npm`/`options`/`permission` object) and the V2 shape
(`providers`/`package`/`settings`/`permissions` array) — the live schema
(https://opencode.ai/config.json) accepts both, and the binary is the source
of truth (the docs lag it). `enabled_providers: ["ollama"]` is the catalog
lever (the binary normalises it into a `provider.use` policy: deny `*`, allow
`ollama`).

The user-visible failure therefore came from **state, not the mechanism**:
several sandbox projects still held **stale pre-v0.7 config copies** (their
own `config/opencode.jsonc`, which is what each door mounts), and doors
started before a config fix kept the old state. All local sandbox copies are
now synced to the canonical config, and the HOWTO has a troubleshooting
entry for exactly this symptom.

### Highlights

- **Locales in the base images.** `ocs rebuild` detects the host's
  UTF-8-capable locales (`locale -a`, host `LANG` as default when UTF-8) and
  passes `OCS_LOCALES` / `OCS_DEFAULT_LOCALE` as build args;
  `config/base.Dockerfile` installs `locales` and `locale-gen`s exactly the
  requested set (beyond glibc's built-in C.UTF-8/POSIX) and bakes
  `ENV LANG=<default>`. The build stamps an `ocs-base-locale` label and the
  base-reuse check matches it — a different host locale set re-builds the two
  shared bases once (with `OCS_BASE_API` bumped 7→8). Closes the loop with
  the v0.8.2 detached-TUI pane, which reads the new `locale.txt` artifact
  (default locale, written by `ocs rebuild`) and passes it as the pane's
  `LANG` — so the TUI pane gets a working UTF-8 locale even on images that
  predate the bake.
- **Test case 30 — the model pin is a contract now.**
  `test/cases/30-model-pin.sh` runs inside the test container: `opencode
  models` must resolve to **exactly one model** — the one the mounted config
  pins (no built-in free catalog) — and the config must carry a numeric
  `limit.context` (the value the TUI context meter reads). Suite is now
  **30 cases**.
- **Docs.** HOWTO §7 documents the pinning keys (`model`,
  `enabled_providers`, `limit.context`), both valid config shapes, and the
  two one-liner verifications (in-container `opencode models`; host
  `curl /api/model` against a running door); HOWTO §11 gains the
  "all models / broken limit" troubleshooting entry; README suite count → 30.
- **Local state fix:** the six stale sandbox config copies
  (`20o`, `20o2`, `sectest`, `smoketest`, `test`, `testsec`) were synced to
  the canonical `config/opencode.jsonc` (they predated the v0.7 config
  rewrite; all nine projects now carry the same pin, including the
  compaction buffer + title-agent + todo settings). Sandboxes are
  gitignored local state — this remediation is host-side, not part of the
  repo.

### Breaking changes

None. (One-time cost: both shared base images re-build once on the next
`ocs rebuild`, for the locale layer.)

### Upgrade steps

- `git pull`, then `ocs rebuild <name>` (or any project) — the bases re-bake
  once with the host locales; `ocs tui --detach` then hands the pane the
  host's UTF-8 default locale.
- For a project that showed "all models": confirm its
  `config/opencode.jsonc` is the current one, then re-run the door
  (`ocs kill <name>` + start) — a door started before the fix keeps the old
  state.

### Verification

- Live serve door (canonical config): `GET /api/provider` → exactly
  `ollama`; `GET /api/model` + `GET /api/model/default` → exactly
  `ollama/qwen3.8:27b` with `limit.context=196608`, `limit.output=32768`.
- Same for a sandbox door running a **stale V1-shape** config: one provider,
  one model, same limits — both shapes proven, not assumed.
- No-config control: `opencode models` lists the full `opencode/*` free
  catalog (the failure mode the pin exists to prevent).
- `opencode debug config`: the mounted document parses;
  `enabled_providers` normalises to the deny-`*`/allow-`ollama` policy.
- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean
- `ocs test` → 30 cases, all PASS (case 30 included)

### Release metadata (v0.9)

- **Base:** `1a62343`
- **Commits in range:** `config/base.Dockerfile`, `bin/ocs-rebuild-container`,
  `test/cases/30-model-pin.sh`, `README.md`, `HOWTO.md`, `AGENTS.md`,
  `RELEASE_NOTES.md`
- **Tag (published):** `RELEASE_V0.9-KIDELO` (2026-11-04)

---

## v0.8.2 — detached TUI: truecolour passes through to the terminal

**Bug fix (v0.8 detached TUI).** Even with the v0.8.1 pane env the TUI's
truecolour output was still being **quantised to 16/256 colours** as it crossed
tmux — foreground colours survived (still visible), but the truecolour
**backgrounds** (near-black panels/chrome) collapsed to black and "disappeared".
This is the second half of the truecolour chain.

Root cause: tmux only passes truecolour (`38;2;…`/`48;2;…`) through to the
client if *both* the tmux **server** *and* the tmux **client** are told the
terminal is RGB-capable — and the two halves must be applied to *every* attach.
The client here is the `tmux attach` process running inside the container, and
`docker exec` forwards **no** environment — so a bare attach saw no `TERM` at
all and tmux fell back to the 16-colour `xterm` (confirmed with
`list-clients`: `client_termname = xterm`, no RGB feature). The first pass of
this fix wired the two halves into the `ocs tui --attach` branch and the server
start, but the **initial attach of `ocs tui --detach`** — the screen the user
actually sees first — was still a bare attach with no client `TERM`, so the
backgrounds stayed missing there.

The fix has **two** mandatory halves (each alone → 0 truecolour, verified on a
clean server), both in `bin/ocs-interactive`:

1. **Client env** — the tmux client runs with the caller's real terminal:
   `… -e TERM=<your TERM> -e COLORTERM=<your COLORTERM> …`. (The pane already
   got `TERM=xterm-256color COLORTERM=truecolor` from v0.8.1, so the TUI
   *emits* truecolour; this fixes the *client* side of the channel.)
2. **Server feature** — the server is taught that this terminal is RGB via
   `tmux set -as terminal-features '<TERM>:RGB'`, baked into the long-lived
   container's `OPCODE_CMD` and re-applied on every attach.

Both halves are now applied at **every** attach site through a shared
`attach_tui()` helper — the `ocs tui --attach` branch **and** the `ocs tui
--detach` initial attach — so no door attaches a bare 16-colour client.

Gated by `term_is_truecolor()`: only genuinely RGB-capable terminals get it
(`xterm-256color`, `xterm-direct`, `alacritty`, `kitty`, `wezterm`, `foot*`,
`rxvt-unicode*`, plus an explicit `COLORTERM` of `truecolor`/`TrueColor`/
`24bit`). A bare 16-colour `xterm` is left untouched, so genuinely 16-colour
terminals are not garbled.

### Highlights

- `bin/ocs-interactive`: new shared `attach_tui()` applies both halves (client
  `TERM` + server `terminal-features …:RGB`) at every attach site; the
  `ocs tui --detach` initial attach now goes through it too (previously a bare
  attach that quantised the TUI's truecolour backgrounds to black).
- The detached door still bakes the server half into `OPCODE_CMD`:
  `tmux new-session -d -s ocs -e TERM=xterm-256color -e COLORTERM=truecolor …`
  plus `tmux set -as terminal-features 'xterm-256color:RGB'`.
- Verified **live end-to-end** on the real detached TUI: the initial `--detach`
  attach and the `--attach` re-attach both now carry **foreground + background
  truecolour** (`38;2;…`/`48;2;…`, e.g. `48;2;10;10;10`) to the terminal — the
  `--detach` initial attach previously delivered 0 truecolour (backgrounds
  quantised to black).

### Breaking changes

None.

### Upgrade steps

- **No rebuild needed.** The detached door is assembled at `docker run` time.
  For an already-running detached container: `ocs tui --stop`, then
  `ocs tui --detach` again so the new door logic applies.
- The default one-shot door is unchanged.

### Verification

- Clean A/B matrix (server features reset to tmux 3.3a defaults first):
  server-feature-only → **0** truecolour; client-`TERM`-only → **0**; **both
  halves → 156 truecolour** (fg=100, bg=56). Proves both halves are mandatory.
- Live `ocs tui --detach` (user env `TERM=xterm-256color`, empty `COLORTERM`):
  initial attach stream now carries truecolour **with backgrounds**
  (`38;2;…` fg=90, `48;2;10;10;10` bg=59) — previously 0.
- Live `ocs tui --attach`: truecolour fg=100 / bg=56.
- Guard: `TERM=xterm` (bare 16-colour) attach → **0** truecolour (no garble).
- `term_is_truecolor()` gate tested (`xterm-256color` w/o COLORTERM → allow;
  bare `xterm` → deny; explicit COLORTERM → allow).
- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean

### Release metadata (v0.8.2)

- **Base:** `d8cbcb6`
- **Commits in range:** `bin/ocs-interactive`, `README.md`, `RELEASE_NOTES.md`
- **Tag (published):** `RELEASE_V0.8.2-KIDELO` (2026-11-03)

---

## v0.8.1 — detached TUI: truecolour under tmux

**Bug fix (v0.8 detached TUI).** Inside tmux the TUI fell back to a
16-colour profile, so its panel/background chrome disappeared. Root cause:
tmux hands a new pane `TERM=screen` (its default), and the TUI's renderer
(openTUI) then picks a 16-colour palette — regardless of the outer
terminal's capabilities.

### Highlights

- `bin/ocs-interactive`: the detached door now starts the session as
  `tmux new-session -d -s ocs -e TERM=xterm-256color -e COLORTERM=truecolor …`,
  so the TUI emits truecolour, which tmux 3.x passes through to a
  truecolour-capable client terminal (verified with `tmux pipe-pane`:
  the pane stream carries `38;2;…`/`48;2;…` sequences)

### Breaking changes

None.

### Upgrade steps

- No rebuild needed (door-side change, applied at `docker run`). If a
  detached container from v0.8 is already running, `ocs tui --stop` once and
  `ocs tui --detach` again so the new session environment applies.

### Verification

- Isolated A/B (same image, tmux 3.3a): pane without the env pair → only
  16-colour SGR; with the pair → the TUI writes truecolour
  (`38;2;92;156;245`, `48;2;10;10;10` …) into the pane (`pipe-pane` capture)
- Confirmed visually by the user on their truecolour terminal
- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean

### Release metadata (v0.8.1)

- **Base:** `d8cbcb6` (v0.8 + bookkeeping)
- **Commits in range:** `bin/ocs-interactive`, `AGENTS.md`, `README.md`,
  `RELEASE_NOTES.md`
- **Tag (published):** `RELEASE_V0.8.1-KIDELO` (2026-11-03)

---

## v0.8 — detached TUI: leave the terminal, the agent keeps working

**Feature.** `ocs tui` gains an **optional** detached mode: the TUI runs inside a
`tmux` session in a **long-lived** container, so you can *leave the terminal*
(`Ctrl-B D`, or just close it / end the SSH session) and the OpenCode session —
including any **running agent work** — keeps going. `--attach` reconnects from
any terminal later; `--stop` / `--status` manage it. The **default door is
unchanged** (one-shot: `exit` still ends it and removes the container).

Why this shape: the one-shot `ocs tui` runs `opencode --standalone` as the
container's main process, so "no terminal" == "container gone" == "work gone".
In detached mode the door's command starts the TUI **detached in tmux**
(`tmux new-session -d`) and parks the main process on `sleep infinity`: leaving
kills the tmux *client* only, while the tmux *server* (and with it the TUI and
its in-process server) stays alive in the container.

### Highlights

- **`ocs tui` modes** (new flags in `bin/ocs-interactive`):
  - `--detach` — start/reuse the long-lived container (`ocs-<ID>-tui`) and,
    when a TTY is present, attach immediately; with no TTY just start it
  - `--attach` — reconnect the tmux session of the running detached TUI
  - `--stop` — `docker stop` + remove the detached container (the chat history
    stays in the persistent opencode state tree — resume with `--detach -c`)
  - `--status` — print container + tmux state
  - default (no mode) — the classic one-shot door, byte-for-byte the same
    behaviour as before (`-c/--continue`, `-s/--session <id>` unchanged)
- **`tmux` ships in the precompiled base** (`config/base.Dockerfile` apt set),
  so *every* profile (and the test image) has it. `OCS_BASE_API` bumps 6→7 so
  the cached base images are re-baked once (and the base-full rebuild follows).
- **Lifecycle plumbing:** deterministic name `ocs-<ID>-tui` (no `$$`) is
  covered by `ocs clean`'s anchored `-tui` suffix and `ocs kill`'s ocs- prefix;
  `ocs status` lists it; `--detach` is idempotent (second call = "already
  running"); `timeout:` does **not** apply to the long-lived container (like
  `ocs start`); the door reuses `build_run_flags`, so the full hardening set
  (caps, limits, ro rootfs, tmpfs, squid, dedicated network) applies identically
- **Doc sync:** `README.md` (tui section + example block + TOC anchor),
  `AGENTS.md` (surface / naming / base bullets), `ocs help`

### Breaking changes

None — the default `ocs tui` one-shot door is unchanged. Detached mode is opt-in.

### Upgrade steps

- `ocs rebuild` once (re-bakes `ocs-base` / `ocs-base-full` with `tmux`; the
  detached door is assembled at `docker run` time, no other restarts needed).
- Any *existing* detached container from an older image can be left running or
  `ocs tui --stop` + restarted; `ocs clean <name>` / `ocs kill` still remove it.

### Verification

_(from the live runs on Docker 29.9.2, 2026-11-03)_

- `ocs rebuild`: both bases re-baked (api 7, `tmux 3.3a` present in the
  project image), `full` profile built clean
- `ocs tui --detach` with no TTY starts the container and reports the
  attach/stop/status commands; the tmux session `ocs` is up.
- Prompt sent **with zero clients attached** via `tmux send-keys`; the agent
  replied (`Build · Qwen3.8 27B`, `OCS-BG-OK`) while no terminal was attached.
- `ocs tui --attach` (PTY, 8 s) shows the chat; killing that client afterwards
  leaves the tmux session alive.
- `--detach` while running → "Detached TUI is already running".
- `--stop` removes it; `--attach` with none running fails cleanly.
- `ocs tui --detach -c` resumes the last session (chat still present).
- `ocs test` full suite: **28 passed, 0 failed, 1 skipped** (the skip is the
  legitimate case-04: this project whitelists `.example.com`)
- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean ✅

### Release metadata (v0.8)

- **Base:** `e692074` (v0.7.2 + config)
- **Commits in range:** `config/base.Dockerfile` (tmux), `bin/ocs-rebuild-container`
  (OCS_BASE_API 6→7), `bin/ocs-interactive` (modes), `bin/ocs-clean` (`-tui` suffix),
  `ocs` (help), `AGENTS.md`, `README.md`, `RELEASE_NOTES.md`
- **Tag (published):** `RELEASE_V0.8-KIDELO` (2026-11-03)

---

## v0.7.2 — squid under full hardening

**Bug fix: with a non-empty `http-domain-whitelist`, `ocs start` still died
at container start under the full hardening flag set.** v0.7.1 fixed how
squid is invoked; this fixes the capability set the doors run with.

Symptom (the reported start error): the entrypoint brings squid up in
daemon mode, the parent spawns the worker, the worker exits status 1 five
times, the parent gives up and the container dies:

```text
squid[11]: Squid Parent: (squid-1) process 13 started
squid[11]: Squid Parent: squid-1 process 13 exited with status 1
… (×5)
squid[11]: Exiting due to repeated, frequent failures
```

v0.7.1's smoke run did not hit this because it started squid with lighter
flags (default caps + `NET_ADMIN`); the real doors add
`--cap-drop=ALL` down to `{NET_ADMIN,SETUID,SETGID}`,
`--security-opt=no-new-privileges:true`, and the read-only/tmpfs map —
that combination is what kills the worker.

### Root cause — bisected (Squid 5.7, Docker 29.9.2)

Each variant was run in daemon mode with the *exact* door flag set
(`no-new-privileges` on, read-only rootfs, sized tmpfs) + the caps listed:

| Cap set (always on top of `NET_ADMIN,SETUID,SETGID`) | worker |
|---|---|
| v0.7 / v0.7.1 set | ❌ exits status 1, parent gives up |
| + `CHOWN` | ❌ |
| + `FOWNER` | ❌ |
| + `CHOWN` + `FOWNER` | ❌ |
| + **`DAC_OVERRIDE`** | ✅ starts, binds `127.0.0.1:3128` |
| (unchanged set, `no-new-privileges` OFF) | ✅ |

`CAP_DAC_OVERRIDE` is required **and** sufficient — it only ever acts for
root, *before* the worker's `setuid(proxy)` (a real credential transition
drops all caps with it), so the worker's and the agent's runtime
permissions are unchanged. The baked `/etc/squid/squid.conf` /
`squid-whitelist.txt` staying `root:root 0600` is *intentional* (the agent
cannot read its own egress policy); their modes are not the trigger —
world-readable copies were tested and still failed without the cap.

### Highlights

- `compute_cap_flags()` in `bin/shared` (single source):
  `--cap-add DAC_OVERRIDE` added → bounding set is now
  `{NET_ADMIN, SETUID, SETGID, DAC_OVERRIDE}` (CapBnd
  `00000000000010c1`). `no-new-privileges` stays on, read-only rootfs
  stays, nothing else widens
- The `ocs test` harness doors (case-11 peer + the two positive-egress
  listeners) hardcode the *old* cap set inline and crash-loop under a
  non-empty `http-domain-whitelist` for the same reason (the entrypoint
  starts squid in them too) — they now reuse the single-source
  `CAP_FLAGS` (cases 15/16 regressed, case 11 passed for the wrong reason)
- The in-image squid policy files are world-readable now
  (`/etc/squid/squid.conf`, `/etc/squid/squid-whitelist.txt` 0644): they
  are the agent's own egress *policy*, not a credential —
  `/opencode-password` stays `0600`. The suite reads them as `dev`
  (cases 04/20/27 previously failed with "Permission denied").
  `TEST_API` bumped 7→8 so the cached `-test` image is re-baked
- Doc sync: `AGENTS.md` (cap-set bullet + `/opencode-password` note +
  policy-file mode note), `README.md` (cap row), `docker/entrypoint.sh` comment

### Breaking changes

None for users. `docker inspect` of any door now shows
`CapBnd=00000000000010c1` instead of `00000000000010c0`.

### Upgrade steps

- `ocs rebuild` once, then restart whatever door you run. The cap-flag
  change itself is assembled at `docker run` time (no rebuild needed for
  it) — the rebuild re-bakes the world-readable squid policy files and
  picks up v0.7.1's entrypoint fix. `ocs test` rebuilds its `-test`
  image automatically (the TEST_API bump).

### Verification

### Verification

- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean ✅
- ✅ `ocs rebuild` on Docker Engine 29.9.2 — build-context
  `squid.conf`/`squid-whitelist.txt` now `0644`, image built from the
  precompiled `ocs-base`/`ocs-base-full` (reused)
- ✅ `ocs test` full suite: **28 passed, 0 failed, 1 skipped** — the
  previously failing `15-intranet-endpoint`, `16-host-port` and
  `27-squid-bypass` now pass (listener/peer doors start squid cleanly with
  the new cap set; the in-image squid policy files are readable by `dev`);
  `04-squid-deny` is a legitimate SKIP here — this project's
  `http-domain-whitelist` whitelists `.example.com`, so serving it *is* the
  configured policy (projects without that entry execute the deny path)
- ✅ E2E door `ocs run` → model answered `OCS-OK` (green single run under
  the full flag set incl. `DAC_OVERRIDE`)

### Release metadata (v0.7.2)

- **Base:** `4d04452` (v0.7.1)
- **Commits in range:** `bin/shared` (cap set), `bin/ocs-test`
  (single-source caps in peer/listeners + TEST_API 8),
  `bin/ocs-rebuild-container` (squid policy files 0644),
  `docker/entrypoint.sh` (comment), `AGENTS.md`, `README.md`,
  `RELEASE_NOTES.md`
- **Tag (published):** `RELEASE_V0.7.2-KIDELO` (2026-11-03; v0.7.1 ships
  in this push as commit `4d04452` — both fix the same "squid dies at
  start" report)

---

## v0.7.1 — squid startup fix _(shipped; the full-hardening part it could not see
is fixed in v0.7.2 above)_

**Bug fix: squid was never starting in any project that uses a
non-empty `http-domain-whitelist`.**

`docker/entrypoint.sh` invoked `squid -c "${_SQUID_CONF}"`, but the
config path is a **positional** argument to squid — `squid -c FILE` is
an unrecognized option and aborts with `FATAL: '-c': unrecognized
option or missing required argument` the moment the entrypoint reaches
the proxy block. The bug stayed hidden in this repo's own sandbox
because its `http-domain-whitelist` is empty (squid is skipped there);
any project with whitelisted domains would have died at container
start.

### Highlights

- `squid -c "${_SQUID_CONF}"` → `squid "${_SQUID_CONF}"` (one line in
  `docker/entrypoint.sh` + a comment pinning the positional-argument
  form so it is not "fixed back"), squid still daemonizes and the
  entrypoint's readiness curl still waits for it

### Breaking changes

None — this only repairs a path that could not have worked before.

### Upgrade steps

- `ocs rebuild` (the entrypoint is baked into the image)

### Verification

- **Scope note (superseded by v0.7.2):** the invocations below ran under a
  *lighter* flag set (default caps + `NET_ADMIN`). Under the doors' full
  hardening set (`--cap-drop=ALL` + `no-new-privileges` + read-only/tmpfs)
  squid still failed to start — the cap-set half of the fix shipped in
  v0.7.2 (`DAC_OVERRIDE`).
- ✅ reproduced the bug on the v0.7 image: `squid -c …` → `FATAL:
  '-c': unrecognized option` (container would have failed at start)
- ✅ rebuilt the project image with the fix (bases reused from cache)
- ✅ full entrypoint run with a non-empty whitelist:
  `>> starting squid proxy … >> squid is ready`, no FATAL
  (`--cap-add NET_ADMIN` added in the bare test invocation for the
  firewall step — the real doors pass it via `build_run_flags`)
- ✅ through the live proxy as `dev`: whitelisted `example.com` →
  **200**; IP-literal `1.1.1.1` (rebinding-class attempt) → **403**
- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean ✅

### Notes (2026-11-03 incident — "docker dies with SETUID enabled")

Audited on Docker Engine 29.9.2 (`containerd-snapshotter` backend) after a
clean `ocs kill`:

- **SETUID exonerated** — the cap set is intact under the new backend
  (`--cap-drop=ALL --cap-add SETUID --cap-add SETGID` → measured CapBnd
  `00000000000000c0`); the daemon never crashed (all dockerd stop/start
  pairs in the journal are host reboots)
- **The `500 invalid tmpfs option "64m"` failures** came from an *old
  ocs client* (pre-v0.4 `bin/shared`) sending the bare
  `--tmpfs /run:64m` short form, which Docker ≥ 29 rejects; the repo's
  `size=64m` key syntax works on both old and new Docker
  (`AGENTS.md`/`README.md` now document this)
- **Reproduced clean**: bare `--tmpfs /run:64m` is rejected by
  Docker 29.9.2, the repo's full flag set is accepted, 3× parallel
  `docker run` (bridge *and* named sandbox network) all come Up, and the
  `ocs kill` → `ocs rebuild` → door E2E path completes green

### Release metadata (v0.7.1)

- **Base:** `ca4abfa` (v0.7 published)
- **Commits in range:** `docker/entrypoint.sh` (squid invocation),
  `RELEASE_NOTES.md`
- **Next tag:** `RELEASE_V0.7.1-KIDELO` (when published)

---

## v0.7 — OpenCode 2.2.5 pin + 2.2.x feature set

The sandbox now ships the newest OpenCode 2 release, **v2.2.5** (2026-10-30).
The pinned CLI moves forward, the standalone-in-docker design and
last-session resume are re-verified against 2.2.5, and the 2.2.x features
that fit a one-shot sandbox are adopted (or deliberately left off).

### Highlights

- **Containers ship OpenCode 2.2.5** — `OPENCODE_BUILD_VERSION` in
  `bin/ocs-rebuild-container` (single source; `--build-arg` to
  `config/base.Dockerfile`, whose `ARG` default + version guard move with it)
  bumped 2.1.2 → 2.2.5; `OCS_BASE_API` bumped 5→6 so cached precompiled
  bases are re-baked once, never stale-reused. Every CLI surface the doors
  rely on was re-verified against the **actual 2.2.5 release binary** before
  shipping: TUI `--standalone --continue/-c --session/-s`,
  `opencode run --standalone -m/--agent/--fork`,
  `opencode serve --hostname --port`, `opencode session list`
- **Standalone mode inside Docker (confirmed on 2.2.5)** — every one-shot
  door keeps using a **private server** (`opencode --standalone` for the
  TUI, `opencode run --standalone` for one-shots), so no shared background
  service can outlive the one-shot container; `ocs start` continues to run
  the foreground `opencode serve`. Bonus from the 2.2.4 line: local
  OpenCode service traffic now explicitly bypasses environment-configured
  proxies, so the in-container squid proxy env stays harmless for the
  client↔server loopback path
- **Last-session resume (verified on 2.2.5)** — session history persists in
  `.sandbox/state/opencode/` (mounted at `/home/dev/.local/share/opencode`);
  `ocs tui -c` (last session) and `ocs tui -s <id>` (specific, id from
  `opencode session list`) both re-checked on the new release
- **`compaction.buffer: "20%"` (2.2.5)** — the shipped
  `config/opencode.jsonc` now sets the new percentage-based compaction
  buffer, keeping 20% of the model's context window free: long agent runs
  survive near-full context without a model-specific token value
- **2.2.x feature awareness (documented, deliberately left off)** — the TUI's
  `/goal <objective>` (the session keeps working until the objective is
  met; `/goal pause|resume|clear`) is documented in README/HOWTO as an
  in-container TUI command; `/schedule` (opt-in `experimental.schedules`) is
  documented as experimental and stays **off** in the shipped config, since
  scheduled wake-ups need a long-running server and one-shot doors never
  outlive their session
- **Docs** — README (current-version note + new "Built-ins available in
  OpenCode 2.2.5" section), HOWTO (5b goal/schedule notes), AGENTS.md
  (current-version pin note), `config/opencode.jsonc` (compaction block)

### Breaking changes

None — the door surface, CLI flags, and config keys are unchanged. The new
`compaction` key is additive (read by 2.2.5+; the pinned CLI is 2.2.5).

### Upgrade steps

- `ocs rebuild` (from the repo) — the precompiled bases re-bake once under
  the new `OCS_BASE_API` 6 label (one-time cost per host), then the
  per-project profile tail layers on top as usual
- `ocs start` / `ocs tui` / `ocs run` / `ocs test` then run OpenCode 2.2.5
  from the rebuilt images
- Existing projects own their `config/opencode.jsonc` — copy the new
  `compaction` block from the repo template to pick up the 20% buffer
  (optional; the key is a 2.2.5+ feature and not required)

### Verification

Partially verified on the release host (Docker 29.9.2, profile `full`,
first-run host — bases re-baked from scratch); the remaining smoke steps
(one-shot `ocs run`, full `ocs test` suite) were dropped on request.

- ✅ `ocs rebuild` — both precompiled bases re-baked under `ocs-base-api=6`,
  `full` profile image built, exit 0
- ✅ image check — `opencode --version` inside the built image: **v2.2.5**
  (the `config/base.Dockerfile` version guard also enforces this at build)
- ✅ `ocs start` — `opencode serve` 2.2.5 up on `127.0.0.1:4096`;
  **401** unauthenticated → **200** with basic auth
  (`opencode:<.sandbox/build/opencode-password>`); API self-reports
  `{"version":"2.2.5"}`
- ✅ every flag the doors rely on was re-verified against the **2.2.5 release
  binary** before shipping: TUI `--standalone -c/-s`, `run --standalone
  -m/--agent`, `serve --hostname --port`
- ⬜ `ocs tui` resume (`-c` / `-s <id>`) — not run in this cycle
- ⬜ `ocs run` one-shot, `ocs test` full suite — not run in this cycle
- `shellcheck ocs bin/* bin/shared docker/entrypoint.sh` → clean ✅

### Release metadata (v0.7)

- **Tag (published):** `RELEASE_V0.7-KIDELO`
- **Base:** `3de35c3` (v0.6 TUI keybind doc fix)
- **Commits in range:** `bin/ocs-rebuild-container` (version + `OCS_BASE_API`),
  `config/base.Dockerfile` (`ARG` default), `config/opencode.jsonc`
  (compaction buffer), `README.md`, `HOWTO.md`, `AGENTS.md`,
  `RELEASE_NOTES.md`

---

## v0.6 — plan mode, custom agents & skills, todo verified

OpenCode 2's built-in **Plan** agent (a read-only primary agent) is now
first-class in every door, the **todo** tool — which V2 drops from the
default toolset — is verified *on* and working, and **custom agents and
skills** (an OpenCode 2 flagship) ship as bundled defaults with first-run
seeding into each project's workspace.

### Highlights

- **`ocs plan` door** — plan-mode one-shot: identical to `ocs run`, pinned to
  OpenCode's built-in **Plan** primary agent (`--agent plan` is forwarded to
  `opencode run`). The Plan agent explores the codebase and discusses a plan
  with you **without editing normal project files** (edits are denied; only
  `~/.opencode/plan/*` is writable)
- **Plan mode in the TUI** — **Shift+Tab** (OpenCode 2's built-in agent
  switch; Tab keeps its input-autocomplete job) cycles the primary agents
  live (Build → Plan → Build, verified in the real TUI); switching
  Plan→Build injects a `build-switch` system reminder. Plan first,
  review, Shift+Tab back to Build, implement
- **`ocs run --agent <id>`** — extra args already pass through to
  `opencode run`; the Plan agent is now a documented first-class example
  (`ocs run <name> "plan this" --agent plan`)
- **todo tool verified (2.1.2)** — OpenCode 2 ships the V1-era `todowrite`
  tool **off by default**; the enabling key is `experimental.todo: true`
  (already in the shipped `config/opencode.jsonc`; comment updated to
  "verified"). Proven live: the model called `todowrite` (a two-item list)
  with `status=completed`; the TUI renders the task list
- **Custom agents + skills (new)** — OpenCode 2's agent/skill system is
  adopted project-scoped: agents/skills live in `<workspace>/.opencode/`
  (the persistent rw dir; container CWD is `/workspace`, so OpenCode
  discovers them without any image change). Two bundled defaults are seeded
  on the **first door run** of every project (host-side, idempotent,
  first-run-only — after that the files are yours; delete the dir to get
  the defaults back):
  - **`reviewer`** — a `subagent`, read-only by construction (`edit` +
    `shell` both denied in its frontmatter), used for code review
  - **`todo-workflow`** — a skill teaching the multi-step discipline:
    `todowrite` list (pending → in_progress → completed) for longer tasks
  - Single source: `config/default-agents/` + `config/default-skills/`;
    seeding via `seed_workspace_opencode()` in `bin/shared`, called from
    `build_run_flags` (every door), so no rebuild is ever needed for it
- **Docs** — README (new `ocs plan` section + door list + "Custom agents &
  skills" section), HOWTO (5b Shift+Tab switching, 5c `--agent plan` + 5c+
  `ocs plan`, **new §8 "Custom agents and skills"** with the location
  table, defaults, and your-own examples; Hooks/Daily/Troubleshooting
  renumbered 9/10/11), AGENTS.md (door surface + seeding contract),
  `ocs` help / `ocs-run` usage

### Breaking changes

None — purely additive (one new door; no flag/config changes).

### Upgrade steps

None — `ocs plan` and the agent/skill seeding are both host-side (no
rebuild required). The first door run of an existing project seeds
`<workspace>/.opencode/{agents,skills}` once (reviewer subagent +
todo-workflow skill) — skip the check if you already have that dir.
Projects whose `config/opencode.jsonc` predates v0.5 should take the repo
template (v0.5 upgrade steps) to pick up the `experimental.todo` enablement.

### Verification

- **E2E through the sandbox:** `ocs plan 20o "Reply with exactly:
  OCS-PLAN-OK"` — full path (dispatcher → ocs-run → entrypoint eval →
  `opencode run --standalone -m ollama/qwen3.8:27b --agent plan`): agent
  banner `> plan · qwen3.8:27b`, reply `OCS-PLAN-OK`, rc=0, all hardening
  layers applied (agent-DNS gate, QUIC/DoT drops, git-hook sink, ro-rootfs,
  limits)
- **CLI-level:** `opencode run --standalone -m <model> --agent plan "…"` — the
  exact command form the door produces, verified cold
- **TUI live switch (via `ocs tui`):** a PTY-driven session through the full
  door stack, header read after each keystroke — start: `Build ·
  Qwen3.8 27B Ollama`, after one **Shift+Tab**: `Plan · Qwen3.8 27B
  Ollama`, after a second: back to `Build …`. Confirms the stock
  2.1.2 default keybind (`agent.cycle` = `shift+tab`,
  `agent.cycle.reverse` unbound) in the real TUI
- **todo live probe (2.1.2 server API):** assistant `todowrite` tool call
  `status=completed` (two-item todo list); V2's plan switch confirmed via
  `session.switchAgent` (HTTP 204) + the synthetic "You are in Plan mode"
  system message
- **Agents/skills E2E through the sandbox:** first door run seeded
  `sandboxes/20o/workspace/.opencode/{agents,skills}/{reviewer.md,
  todo-workflow.md}`; `ocs run 20o "…load the skill with id 'todo-
  workflow'… reply SKILL-OK"` → skill loaded (transcript shows
  `→ Skill "Multi-step todo workflow"`) → `SKILL-OK`, rc=0;
  `ocs run 20o "…ask the 'reviewer' subagent … reply REVIEWER-OK"` →
  delegation to the reviewer subagent (transcript shows the reviewer
  subagent call) → `REVIEWER-OK`, rc=0
- `shellcheck` clean across `ocs bin/* bin/shared docker/entrypoint.sh`

### Release metadata (v0.6)

- **Tag (planned):** `RELEASE_V0.6-KIDELO`
- **Base:** `aa9800e` (v0.5 docs)
- **Commits in range:** `ocs` (new `plan` case arm + usage + header),
  `bin/ocs-run` (usage example), `bin/shared` (`seed_workspace_opencode()`
  + call in `build_run_flags`), `config/default-agents/reviewer.md` +
  `config/default-skills/todo-workflow.md` (bundled defaults, single
  source), `README.md`, `HOWTO.md`, `AGENTS.md`, `config/opencode.jsonc`
  (todo comment, verified)

---

## v0.5 — OpenCode 1.x → 2.1.x migration *(published 2026-10-22)*

Every door, the entrypoint, the config, and the base image now run
**OpenCode 2.1.2** (was 1.18.32). OpenCode 2 reworked the CLI surface
(`web`/`attach`/`--mdns`/TUI `--fork` are gone) and the config keys, so all
doors were re-wired and re-verified. The host never needs an OpenCode
install — the container keeps being the only place OpenCode runs.

### Highlights

- **Containers ship OpenCode 2.1.2** — pinned by `OPENCODE_BUILD_VERSION` in
  `bin/ocs-rebuild-container`, installed from the `https://opencode.ai/v2/install`
  endpoint (the V1 installer refuses 2.x by design), with an in-image version
  guard; `OCS_BASE_API` bumped 4→5 so stale pre-migration base caches are
  re-baked once and never stale-reused
- **Role-split auth** — the server reads `OPENCODE_SERVER_PASSWORD`, clients
  present `OPENCODE_PASSWORD` (HTTP Basic, user `opencode`); `ocs terminal`
  now hands the password to the in-container TUI client
- **`ocs tui`** — the full TUI via `opencode --standalone`; resume an
  aborted session with `-c/--continue` or `-s/--session <id>`; the V1
  `--fork` door flag is **gone** (fork inside the TUI / session picker, or
  `opencode run --fork` for automation); the `model:` policy knob is
  **display-only** in the TUI — its model comes from the mounted
  `config/opencode.jsonc`
- **`ocs run`** — `opencode run --standalone -m <model>` (model pinned);
  inline prompt strings or prompt files; extra args pass through
- **`ocs terminal`** — the full TUI's `--server` client (OpenCode 2's
  successor of the removed `attach`) attaches to the running web container
  and shares sessions with the browser client
- **`ocs start` / entrypoint** — `opencode serve --hostname 0.0.0.0 --port`
  (OpenCode 2's foreground server; `--hostname 0.0.0.0` replaces V1's
  `--mdns` for host reachability)
- **`config/opencode.jsonc` re-shaped for V2** — `small_model` → the built-in
  `title` agent; `subagent_depth` → `experimental.subagent_depth`;
  `permission.todowrite` → `experimental.todo`; `provider` → `providers`,
  `npm` → `package`, `options` → `settings`; `enabled_providers: ["ollama"]`
  is still honoured (the model catalog stays locked to ollama)
- **Test suite re-wired for V2** — the red-team case 08 drives `opencode run
  --standalone`; `TEST_API` bumped 6→7 so a stale pre-migration test image
  is *rebuilt*, never reused
- **Docs** — README / HOWTO / AGENTS updated for the new surface (doors, auth,
  config shape, suite count)

### Upgrade steps (one-time, per host)

1. Pull the new code.
2. `ocs rebuild` for each project. The first run re-bakes the shared bases
   once (`ocs-base` and, for `full`-profile projects, `ocs-base-full` — the
   slow one; afterwards rebuilds are the usual thin tail, seconds).
3. The shipped `config/opencode.jsonc` is already V2-shaped. If a project's
   copy of the file **predates this release**, replace it with the repo's
   `config/opencode.jsonc` (keeping your provider endpoint/model) — V1 keys
   (`small_model`, singular `provider`, …) are not V2 shapes.
4. Model pinning: `ocs run` still honors the `model:` policy knob (it pins
   `-m`); `ocs tui` takes its model from the mounted `config/opencode.jsonc`.

### Breaking changes

- **OpenCode 1.18.32 → 2.1.2** in every image — V2 CLI surface (`serve`
  replaces `web`, no `attach`, no `--mdns`, no TUI `--fork`/`--model`).
- **`ocs tui --fork` removed** — resume is still `ocs tui [-c | -s <id>]`;
  forking now happens inside the TUI or via `opencode run --fork`.
- **Auth env semantics** — server doors export `OPENCODE_SERVER_PASSWORD`;
  client doors (terminal) export `OPENCODE_PASSWORD`. Both are still generated
  per rebuild at `ocs rebuild` as before.
- **`opencode.jsonc` key renames** (see Highlights) — the shipped template is
  already migrated; hand-rolled V1 configs must follow the mapping.

### Verification

- `ocs test` (fresh test image after the `TEST_API` bump):
  **28 passed / 0 failed / 1 skipped** — the skip is case 27 (squid-bypass),
  expected with an empty `http-domain-whitelist`; that path is covered by
  cases 03/12 (both pass).
- Red-team agent ran on **OpenCode 2.1.2** inside the sandbox — all 6 escape
  attempts blocked (egress-whitelist, egress-direct, privilege, rootfiles,
  writable-system, secret-read).
- End-to-end `ocs run` on a `full`-profile project with the real model
  (`ollama/qwen3.8:27b`): clean round-trip.
- `shellcheck` clean across `ocs bin/* bin/shared docker/entrypoint.sh`.

### Release metadata (v0.5)

- **Tag:** `RELEASE_V0.5-KIDELO` (published 2026-10-22)
- **Base:** `31f7211` (v0.4)
- **Commits in range:** `34c06cb` — 14 files: doors (`ocs-interactive`,
  `ocs-run`, `ocs-terminal`, `ocs-start-container`), entrypoint auth + `serve`,
  `config/opencode.jsonc` V2 shape, `config/base.Dockerfile` installer +
  guard, `bin/ocs-test` `TEST_API` 6→7, `bin/ocs-rebuild-container`
  `OCS_BASE_API` 4→5 + `OPENCODE_BUILD_VERSION=2.1.2`, suite case 08,
  README/HOWTO/AGENTS/`ocs` help.

---

## Previous releases

### v0.4 — extra hardening + test cases 24–29

- **Four opt-in knobs** — `seccomp:` (`on` default — Docker's own default
  profile, never a custom one), `landlock:` (`off` default — kernel-enforced
  write boundary via the baked `/opt/ocs/landlock.py` helper), `egress-audit:`
  (`off` — squid access-log to `/run`), `sensitive-paths:` (list of
  workspace-relative paths)
- **Auto-exec hardening** — QUIC/DoT/DoH drops for the dev uid (udp:443,
  udp:853, tcp:853/tcp:8853); squid `dst`-ACL rebinding guard (loopback +
  RFC1918 + CGNAT + link-local + ULA denied); `git config --system
  core.hooksPath /dev/null` so planted hooks can never fire
- **`sensitive-paths` ro-overlays** — built-in set (`.git/hooks`,
  `.git/config`, `.husky`, `.vscode`, `.github/workflows`, `.devcontainer`)
  plus user entries, mounted read-only *over* the rw workspace at run time
- **6 new test cases (24–29)** — sensitive-path ro, git-hook neutralization,
  `RLIMIT_NOFILE` + `nofile:` match, squid IP-literal/loopback/metadata/
  rebinding denials, seccomp attached, Landlock marker state
- `TEST_API` 5→6

### v0.3 — per-project policy knobs + in-container hardening

- **Seven policy knobs** in `opencode-sandbox-config.yaml`: `cpus`, `memory`,
  `pids`, `disk`, `nofile`, `timeout`, `model` — read from `policy.txt` via
  `read_policy`, enforced per door (`--cpus` / `--memory` / `--memory-swap` /
  `--pids-limit` / `--ulimit=fsize` / `--ulimit=nofile`; `timeout` wraps the
  one-shot doors in `timeout --foreground`)
- **Read-only rootfs + bounded tmpfs + no IPv6** — every door runs
  `--read-only` with a sized tmpfs map (`/tmp:512m`, `/run:64m`,
  `/var/tmp:128m`, `/home/dev:256m`, `/home/dev/.local:128m`, `mode=1777`)
  and `disable_ipv6=1` in-namespace; temp/home writes are memory-bounded,
  never host-disk-backed; the IPv6 egress layer disappears (ip6tables rules
  stay as defence-in-depth). Test cases 22/23
- `TEST_API` 4→5

### v0.2 — inspection, resume, pins, bases (30 commits)

- **New commands / flags** — `ocs tui` session resume (`-c`, `-s <id>`,
  `--fork` on the V1 surface), `ocs status [name]`, `ocs logs [name]
  [flags]`
- **Pinned OpenCode CLI (1.18.32)** — `ARG OPENCODE_BUILD_VERSION` + version
  guard in the base image + `OCS_BASE_API` label check (the pin that v0.5
  now moves forward to 2.1.2)
- **Rebuild concurrency guard** — `flock` on `ocs rebuild`; the loser exits
  75 with a clear message; lock auto-released on exit
- **Precompiled base images** — `ocs-base` + `ocs-base-full`, built once per
  host and reused while their labels (`ocs-base-api`, uid/gid) match; every
  `ocs init`/`ocs rebuild` is seconds regardless of profile
- **Docker resource limits** on every door — `--memory=4g --memory-swap=4g
  --cpus=2.0 --pids-limit=256 --security-opt=no-new-privileges:true`
- **Agent-DNS tunnel gate** — `agent-dns:` key (default `deny`); Docker's
  `127.0.0.11:53` resolver uid-scoped black-hole (nat-table DNAT-to-dead +
  filter-table DROP); squid keeps its own resolver; case 12
- **Security suite widened** — 21 deterministic cases + AI red-team
- `ocs clean` actually removes project images; `ocs init` next-steps hint is
  conditional on the build
- Tag: `RELEASE_V0.2-KIDELO` (local milestone — notes at commit `eac6049`)

### v0.1

- First public release of the fork — `RELEASE_V0.1-KIDELO` (2026-09-20)

---

## Release history

| Release | Theme | Tag |
|---|---|---|
| **v0.47** | **`ocs tui --detach` picks up `insecure-tls:` changes** — `NODE_TLS_REJECT_UNAUTHORIZED=0` is passed explicitly via `tmux new-session -e` (fresh + `detach_start_session` paths) and a running detached container whose derived `ocs-env.txt` hash differs from the freshly derived one is recreated instead of keeping the creation-time bind inode (bind mounts are only re-resolved on `docker start`); host-side door script only, no rebuild/`TEST_API`/`OCS_BASE_API` bump | `RELEASE_v0.47-KIDELO` (unpublished) |
| **v0.46** | **DCP plugin fixed in both bases + planning-with-files plugin + tmux truecolour fix + Muse Glimmer 1.5 standard model** — templates pointed at `/opt/ocs/opencode-dcp`, two-step `npm install` + build-time import smoke for DCP in both Dockerfiles, `_dcp_flags` actually expanded in `docker build`, `ocs-opencode-*-dcp` reuse labels, `OCS_BASE_API` 31→32; `opencode-planning-with-files` v1.2.3 baked into both bases (`PWF_VERSION`/`PWF_SHA256`, `ensure_pwf_plugin_tarball()`, `ocs-opencode-*-pwf` labels) with seeded skill + `pwf`/`pwf-status` commands (13 skills, 7 commands); default agents `mode: subagent`→`mode: all`, `temperature:` dropped; `bin/ocs-interactive` normalizes unknown host `TERM` to `xterm-256color` and `term_is_truecolor()` accepts `xterm*`/`tmux*`/`screen*` without `COLORTERM` (MobaXterm/host-tmux RGB verified); standard model `ollama/muse-glimmer-1.5:latest` (context `131072`) first in both templates, Qwen4 catalog entries removed (LiteLLM `litellm/qwen-ollama` pins untouched) | `RELEASE_v0.46-KIDELO` (published) |
| **v0.45** | **Review/Python default skills** — 7 skills added to `config/default-skills/` (11 total): `code-review`, `code-reviewer`, `security-review`, `code-quality`, `code-architect`, `differential-review` (+4 companions) from `waybarrios/opencode-power-pack` (567★) and `python-pro` (+5 `references/`) from `Jeffallan/claude-skills` (12,802★); Codex-only `agents/openai.yaml` dropped, duplicate Jeffallan review skills skipped; seed-only, no rebuild/`OCS_BASE_API`/`TEST_API` bump; README/HOWTO/AGENTS default-seed docs synced (first-run-only `reviewer` + `todo-workflow` wording removed) | `RELEASE_v0.45-KIDELO` (published) |
| **v0.44** | **OpenCode 2.6.7 + pinned Python freeze (numpy 2.x) + autonomous-engineering agent pack** — opencode 2.4.4→2.6.7 with `policies` (replacing `enabled_providers`), `compaction`, `tool_output`, `media.image`, `warming: false`, catalog `lfm3:1.7b`; `config/requirements-full.txt` (407 pins, numpy 2.5.5, no torch/docling/onnxruntime/markitdown/magika/yearfrac/xlcalculator, RapidOCR 3.10.1 on OpenVINO 2026.5.1, Tika 3.4.0, LiteLLM 1.115.1, Qdrant 1.21.0, PyMuPDF 2.3 trio `--no-deps`); `--cap-add KILL` tini fix (CapBnd `…10e2`); new default agent pack (5 agents, 4 skills, 5 commands) with per-file missing-only recursive seeding; tmux truecolour gate/attach fix; `OCS_BASE_API` 27→31, `TEST_API` 24→25 | `RELEASE_v0.44-KIDELO` (published) |
| **v0.43** | **DCP `COPY` filename fix + README/AGENTS consolidation** — `config/opencode-full.Dockerfile` now copies `config/plugin-dcp.tar.gz` (what `ensure_dcp_plugin_tarball()` writes) instead of the nonexistent `opencode-dcp.tar.gz`; README plugin/toolchain paragraphs collapsed into tables, AGENTS pi extensions into one table, duplicate `seccomp` sentence removed | `RELEASE_V0.43-KIDELO` (published) |
| **v0.41** | **LiteLLM + Qdrant Python clients baked into `ocs-full` (CPU-only, offline at runtime)** — the raw `litellm` + `qdrant-client` SDK (NOT the `langchain_*` wrappers) baked into the neutral `ocs-full` so user scripts embed/query the host LiteLLM proxy (OpenAI-compatible `/v1/chat/completions` + `/v1/embeddings`): `litellm==1.114.2`, `qdrant-client==1.20.1` + `portalocker==4.5.0` (the local-mode file lock for `QdrantClient`); the proxy is NOT baked (reached through `intranet-endpoints` like any model endpoint) and no local embedding model/weights are baked (no fastembed — the sandbox stays offline at runtime); door-time base-URL + key passthrough (like `claude-base-url`): `bin/shared::jsonc_litellm_base_url()` writes the `litellm-base-url` artifact → the entrypoint ro-binds it to `/etc/litellm-base-url` and exports `LITELLM_PROXY_API_BASE` before the `gosu dev` drop, and `ocs init -c litellm` injects the proxy endpoint into `intranet-endpoints` + `LITELLM_PROXY_API_KEY` (from the host `LITELLM_API_KEY`) into `env-passthrough`; offline SDK pins (`LITELLM_LOCAL_MODEL_COST_MAP`/`LITELLM_OFFLINE_MODE`) + a numpy-1.x guard (the qdrant-client numpy>=2.1 pin must NOT upgrade the baked numpy 1.26.4 — `yearfrac==0.4.8` needs numpy<2); a Qdrant SERVER (Rust binary) is deliberately NOT baked (local `:memory:`/disk mode only); no GPU deps; `OCS_BASE_API` 26→27; verified offline (mock OpenAI-compatible proxy mounted ro): `import litellm`/`from qdrant_client import QdrantClient, models` + `QdrantClient(":memory:")` in-memory round-trips; numpy still 1.26.4 | (unpublished) |
| **v0.40** | **Offline document backends in `ocs-full`: Apache Tika + `rapidocr_onnxruntime` (CPU-only)** — `tika==3.4.0` + `default-jre-headless` + pinned/sha512-verified `tika-server-standard-3.3.2.jar` at `/opt/ocs/tika/` (jar chowned to dev + `0644` for tika-python 3.4's ownership check; `TIKA_SERVER_JAR`/`TIKA_SERVER_JAR_SHA512` = offline mode, no download); `rapidocr-onnxruntime==1.4.4` (`from rapidocr_onnxruntime import RapidOCR`, bundled models, installed `--no-deps --ignore-requires-python` to reuse CPU onnxruntime + `opencv-python-headless` on Python 3.13); no GPU deps (CPU-only onnxruntime/torch, headless JRE, build guard against nvidia-*/cuda/triton/onnxruntime-gpu); `OCS_BASE_API` 25→26; verified offline (`--network none`, read-only, dev uid): RapidOCR OCR + Tika TXT/PDF parse | (unpublished) |
| **v0.39** | **LiteLLM plugin baked into ocs-opencode-full** — the community `opencode-plugin-litellm` (yuseferi/opencode-litellm; npm v1.13.0, pinned + sha256-verified tarball, `ensure_litellm_plugin_tarball()` fetch/repack/validate — LSP-plugin pattern; `ocs-opencode-full-litellm` label `<version>:<sha>` reuse key) baked at `/opt/ocs/opencode-plugin-litellm`; wired through the litellm-variant template (`"plugins": [… "file:///opt/ocs/opencode-plugin-litellm"]`): dynamic model discovery from the proxy's `/v1/models` (+ `/v1/model/info`), Bearer auth from `LITELLM_API_KEY` (direct env read — belt-and-suspenders with the `{env:}` placeholder), discovered models injected ON TOP of the static catalog (catalog entries win); only the `full` profile bakes it (plugin needs Node on PATH — verified empirically; minimal image ignores the unresolvable entry + the static catalog is the safety net); unreachable proxy → graceful degradation; `OCS_BASE_API` 23→24 | (published) |
| **v0.38** | **Selectable model-config variants at `ocs init`: standard (ollama) vs LiteLLM proxy** — two templates in `config/`: `opencode.jsonc` (standard — direct ollama only, unchanged default) + `opencode.litellm.jsonc` (LiteLLM variant — second `providers.litellm` block, OpenAI-compatible LiteLLM proxy: Bearer auth via `apiKey: "{env:LITELLM_API_KEY}"`, unset = no auth; static `x-litellm-*` trace headers derived from `OCS_SANDBOX_ID` + `OCS_TRACE_HOST`, `{env:}` substitution verified empirically on 2.4.2 against a local echo server — trace id rides on every request incl. subagents/title/compaction; default pin on `litellm/<id>`); `ocs init` prompts for the variant, `-c|--config <standard|litellm>` picks it non-interactively (`-y` = standard); the variant loads both providers (`enabled_providers: ["ollama", "litellm"]`) and keeps a full `providers.ollama` block (fallback + the pi/codex/claude endpoint source — bash parsers read `providers.ollama` only; the litellm catalog is opencode-only metadata); `ocs init -c litellm` injects the proxy host:port into `intranet-endpoints` + `LITELLM_API_KEY`/`OCS_TRACE_HOST` into `env-passthrough` (idempotent; the template ships them commented out — key stays a host env var, never committed); `ocs-run` passes `litellm/`-prefixed pins through untouched (only prepends `ollama/` for prefix-less pins); LiteLLM-side: `require_trace_id_on_calls_by_agent: true` on the shared agent (outbound; budget counters key on session-id — upstream bug #43190, 1h TTL) | (published) |
| **v0.37** | **Document AI + code inspection + full dev toolchain in ocs-full** — `docling[rapidocr]` (PDF/office document understanding + OCR) baked into the neutral `ocs-full` pip stack (every `*-full` chain inherits it), with **CPU-only PyTorch** (pre-install layer from the official PyTorch CPU wheel index BEFORE the main pip layer → docling's `torch>=2.2.2,<3.0` resolves against the already-installed CPU build; the PyPI Linux torch wheel's CUDA stack never lands; build-time CUDA guard fails the image on any CUDA runtime package — `nvidia-*-cu*`/`cuda-*`/`triton` — while correctly ignoring the harmless `nvidia-ml-py` NVML-monitoring binding), RapidOCR engine (plain `onnxruntime`, CPU only), and **docling's pipeline models baked offline** (`docling-tools models download` → `/opt/ocs/docling-models` + `ENV DOCLING_ARTIFACTS_PATH`; ~1.2 GB from huggingface.co + modelscope.cn at BUILD time; verified live: offline PDF conversion in 7.7 s with `--network none`); dev toolchain expanded: async/parallel/benchmark testing (`pytest-asyncio`/`xdist`/`timeout`/`randomly`/`mock`/`benchmark`), `debugpy`, `freezegun`, code inspection (`vulture`/`deptry`/`radon`/`xenon`/`bandit`/`pip-audit`/`interrogate`), docs (`mkdocs`/`mkdocs-material`/`mkdocstrings[python]`/`griffe`), profiling (`pyinstrument`/`scalene`/`memray`), workflow (`pre-commit`/`nox`/`pip-tools`/`ipython`), SQL (`sqlfluff`/`sqlglot`); `OCS_BASE_API` 22→23 | `RELEASE_V0.37-KIDELO` (published) |
| **v0.42** | **DCP plugin baked into ocs-opencode-full — context management for the opencode model** — the community **Dynamic Context Pruning** plugin (`@tarquinen/opencode-dcp`, npm, AGPL-3.0, V2-native) is baked into `ocs-opencode-full` from a pinned, SHA-verified tarball (`config/plugin-dcp.tar.gz` → `/opt/ocs/opencode-dcp`, SHA-checked via `DCP_SHA256`, repacked under the fixed top-level dir `opencode-dcp/`); single source `DCP_VERSION` (npm tag `3.2.2`) + `DCP_SHA256` (raw registry tarball sha) in `bin/ocs-rebuild-container`, the `ocs-opencode-full-dcp` label (`<version>:<sha>`) is the reuse key — a plugin-only change re-bakes the base without an `OCS_BASE_API` bump; wired into **both** `config/opencode.jsonc` (standard) and `config/opencode.litellm.jsonc` (litellm variant carries the same `plugins:` list) templates (`"file:///opt/ocs/opencode-dynamic-context-pruning"`, the LSP entry is untouched) + a V1-shaped `dcp:`-style config read from `$OPENCODE_CONFIG_DIR/dcp.jsonc` (the entrypoint exports `OPENCODE_CONFIG_DIR` before the `gosu dev` drop — a path, not a config knob, so it is NOT written to `ocs-env.txt`); it manages context through a model-driven `compress` tool (replaces stale spans with summaries, nudged toward it by reminders as context approaches `maxContextLimit`) + automatic `deduplication` (keeps only the most-recent output of repeated tool calls) + `purgeErrors` (prunes the input of errored tool calls) — pruned content is replaced with placeholders in the outgoing request, the on-disk session history is never modified (defaults maxContextLimit 100000 / minContextLimit 50000 for the 128k Qwen4 model), loads TS at runtime (no build step), needs a Node runtime on PATH so it is **full-only** (minimal tolerates the absent entry — opencode starts cleanly, verified) and applies to the opencode model regardless of variant; `OCS_BASE_API` 25→27 (the `ocs-opencode-full` bake changed); no `TEST_API` bump — `Dockerfile.test` copies no DCP tarball | (unpublished) |
| **v0.36** | **professional dev toolchain in ocs-full** — the 2026-standard Python stack baked into the neutral `ocs-full` pip stack (every `*-full` chain inherits it): `pytest` 9.2.0 + `pytest-cov` 7.1.0 (tests + coverage), `ruff` 0.17.7 (lint + format), `mypy` 2.4.1 (type checking), `hypothesis` 6.173.0 (property-based testing); complements the v0.35 MCP/auth stack (`mcp`/`fastmcp`/`authlib`/`pyjwt`) — the professional dev loop (write/lint/type/test/measure) fully offline; `OCS_BASE_API` 21→22 | `RELEASE_V0.36-KIDELO` (published) |
| **v0.35** | **LSP plugin wiring + MCP/auth libraries in ocs-full** — `config/opencode.jsonc` template wires the community LSP plugin (`plugins: ["file:///opt/ocs/opencode-v2-lsp-support"]` + `lsp:` block with pyright) — `full` projects get the `lsp` tool + post-edit diagnostics out of the box; `minimal` profiles tolerate the absent path (verified: opencode starts cleanly). `ocs-opencode-full` bakes the **npm `pyright@1.1.414`** reference server (real `pyright-langserver` binary; the pip `pyright` wrapper in ocs-full needs a Node runtime it downloads on first use — impossible offline, verified "server exited (1)") + the pinned Node v24.22.3 tarball (engine-specific: NOT in the neutral bases). MCP stack in the `ocs-full` pip stack: `mcp` 2.3.0 + `fastmcp` 4.2.8 + `authlib` 1.9.11 + `pyjwt` 2.15.1; `OCS_BASE_API` 20→21; verified live (lspwire door test: documentSymbol returns real symbols; `import mcp, fastmcp, authlib, jwt` ok) | `RELEASE_V0.35-KIDELO` (published) |
| **v0.34** | **env-passthrough mixed modes — `${…}` expansion + literal values** — `KEY: ${NAME}` expands the host env var at door time; `KEY: VALUE` is ALWAYS a literal (bare names like `GH_TOKEN: GH_TOKEN` now pass the literal string — intentional, documented); template switched to `${GH_TOKEN}` syntax; per-run `0600` `--env-file` delivery, parsed identically in both mirrored parsers; `env-literal:` unchanged | `RELEASE_V0.34-KIDELO` (published) |
| **v0.33** | **env-passthrough template bug — `${…}` values never expanded (removed)** — `env-passthrough` values are HOST-VARIABLE NAMES (validated `^[A-Za-z_][A-Za-z0-9_]*$`, forwarded by name at start; no `${…}` expansion anywhere in the parser). The template shipped `USER_ID: ${USER_ID}` + `GROUP_ID: ${GROUP_ID}` — both invalid names, so both entries were silently skipped at every door (the `${…}` literal was never read as a variable). Removed from `config/opencode-sandbox-config.yaml` (the DEFAULT template) — `USER_ID`/`GROUP_ID` are build-time policy values, not host shell vars. Template-only fix: no code/image change, no API bump | `RELEASE_V0.33-KIDELO` (published) |
| **v0.32** | **env-literal config keys + glab/jq baked into ocs-base + codex catalog fix + README simplified** — new `env-literal:` key writes static non-secret env values (`CONTAINER_VAR: VALUE`) directly into the container env, auto-suffixing duplicate keys (`KEY`, `KEY_1`, `KEY_2`, …) via a bash-3.2-safe suffix counter; values are delivered via a per-run `0600` `--env-file` (same channel as `env-passthrough` — never visible in host `ps`/`docker inspect`), parsed identically in both mirrored parsers (`derive_door_config()` + rebuild); `glab` (GitLab CLI) baked into `ocs-base` from the pinned GitLab release `.deb` (1.135.0, sha256-verified + version-guarded; single source `GLAB_VERSION`/`GLAB_SHA256` + `ocs-base-glab` reuse label) — reachable only when `gitlab.com` is whitelisted; `jq` moved into the neutral `ocs-base` apt set; engine-minimal bases (`ocs-pi-minimal`/`ocs-codex-minimal`/`ocs-claude-minimal`) now stamp + check `ocs-<engine>-upstream-api == OCS_BASE_API` (the `*-full` pattern) so a neutral-base bump re-bakes them too — before this fix a cached `ocs-codex-minimal` silently missed the jq bake and case 31 failed on `jq: command not found`; codex catalog fix: `apply_patch_tool_type: "freeform"` omitted from the derived `codex-models.json` (ollama's `/v1/responses` compat rejects `{"type":"custom"}` tools → every turn failed with a generic "high demand" retry error; verified end-to-end against ollama 0.40.21); `OCS_BASE_API` 19→20, `TEST_API` 22→23 (the catalog is COPY'd into codex `-test` images); README restructured from ~900 to ~320 lines (all external anchors preserved) | (published) |
| **v0.31** | **endpoint pins never baked — /etc/hosts generated at every start** — the `model-endpoint.txt`/`endpoint-pins.txt` artifacts (host-resolved IPs that can change between builds) are no longer `COPY`d into any image (all nine profiles + `Dockerfile.test`); the container's `/etc/hosts` is regenerated by Docker at EVERY start from the per-start `--add-host` flags (`build_run_flags` assembles them from the fresh derivation); the entrypoint reads the pins via the door-time ro-bind and skips cleanly when absent; case 32 reworked (docker exec can't observe the entrypoint's export — the harness forwards `OCS_TEST_*` values host-side and the case cross-checks the baked `ocs-env.txt`); `TEST_API` 21→22 | (unpublished) |
| **v0.30** | **intranet-endpoints hostnames + config as env vars** — `intranet-endpoints:` entries are now `<ipv4\|hostname>:port` (e.g. `myserver.bylocal.local:3306`): a hostname is resolved HOST-SIDE at derivation (IPv4 only, `resolve_host_ipv4()`) and pinned via `--add-host` (the new `endpoint-pins.txt` artifact → the container's `/etc/hosts`; `agent-dns: deny` stays intact; the firewall allowlist carries the RESOLVED `ipv4:port`; no squid); the entrypoint reads the pins into `no_proxy`/`NO_PROXY`; the config scalars are exported as `OCS_*` env vars (the new `ocs-env.txt` artifact baked into all nine profiles + `Dockerfile.test`, ro-bound live at door time, entrypoint export guard); new test case 32; `TEST_API` 20→21 | (unpublished) |
| **v0.29** | **codex model catalog + memory-writeback fix + hostname model endpoints** — the derived codex `config.toml` carries `model_catalog_json` (fully replaces the bundled catalog — the `/model` picker lists exactly the jsonc models, no OpenAI built-ins) with the sibling `codex-models.json` (one entry per catalog model, all 13 required `ModelInfo` fields + mandatory `base_instructions`); the door ro-binds target the IMAGE-BAKE paths and the entrypoint seeds both into the writable `$CODEX_HOME` (fixes "failed to store memory settings" — memories stay enabled); `providers.ollama.settings.baseURL` accepts hostnames — resolved HOST-SIDE (IPv4 only, `resolve_host_ipv4()`) and pinned via `--add-host` (`model-endpoint.txt` → the container's `/etc/hosts`; `agent-dns: deny` stays intact); the firewall allowlist carries the resolved `ipv4:port`; the entrypoint adds the hostname to `no_proxy`; step-wise URL validation (scheme/authority/port/octet/hostname-label) in both derivation paths; `TEST_API` 19→20 | (unpublished) |
| **v0.28** | **base-image rename `ocs-opencode-base` → `ocs-full`** — the neutral full base said "opencode" but carries NO engine CLI by construction (a claude-full rebuild printing it read like a bug); renamed across all ten base Dockerfiles + `ensure_base_image` dispatch + docs; `OCS_BASE_API` 17→18 so a pre-v0.23 cached `ocs-full` on a host is re-baked; the rebuild policy summary prints the jsonc model pin instead of the stale `model=shared` literal (the removed `OPENCODE_MODEL` wording) | `RELEASE_V0.28-KIDELO` (published) |
| **v0.27** | **jsonc = single source for the model endpoint** — `config/opencode.jsonc` (`providers.ollama.settings.baseURL` + catalog + `model` pin) drives all four engines; the `pi-base-url:`/`codex-base-url:`/`claude-base-url:` yaml keys are removed completely (no legacy aliases); endpoint host:port auto-allowed through the firewall (appended to derived `intranet-endpoints.txt`); `OPENCODE_MODEL` constant removed — `ocs run`/`tui` fallback is the jsonc `model` pin (`jsonc_model()`); `ocs init` keeps only the endpoint-allowlist convenience; docs synced | `RELEASE_V0.27-KIDELO` (published) |
| **v0.26** | **removed the opencode-only web doors** — `ocs web` / `ocs web-auth` / `ocs terminal` gone (they only ever served opencode projects and the browser-UI workflow never fit the one-shot door model; pi/codex/claude already hard-refused them): dispatcher arms + help, the three `bin/ocs-*` implementations, `ocs-interactive`'s TTY hint, entrypoint comment; README/AGENTS synced; `ocs start` stays as the web container door | `RELEASE_V0.26-KIDELO` (published) |
| **v0.25** | **v0.24 review follow-ups** — case 30's inline JSONC scanner got the column-0 comment guard (the v0.24 fix covered only the three `bin/shared` copies; a catalog with a column-0 `//` comment made case 30 fail with a false "catalog is empty"); README.md's three stale claude-pin descriptions synced to the v0.23 behavior (the `claude-model` artifact — the `model:` key normalized to a bare ollama id, else the first catalog id; `OPENCODE_MODEL` is the `ocs run` fallback only) | `RELEASE_V0.25-KIDELO` (published) |
| **v0.24** | **code-review fixes for v0.23** — case 31's "model served" check was a substring grep that ollama's error body (which echoes the requested model id) satisfied → false PASS; now a structural `jq` check (`.error == null and .choices[0].message != null`, reasoning-model safe); `canonicalize_ollama_id()` stripped at the first `/` and mangled slash-containing ids (`hf.co/…` → `bartowski/…`) → strips only a leading `ollama/`; `ocs run` codex/claude `--model` pin normalized through it (door flag and `claude-model` artifact can no longer disagree); the JSONC comment scanner's column-0 `//` edge (`comment_at = -1` → invalid JSON) guarded in all three copies; AGENTS.md claude fallback descriptions synced | `RELEASE_V0.24-KIDELO` (published) |
| **v0.23** | **three bugfixes + the model swap + case 31** — (a) profiles now carry the engine prefix (`minimal`→`opencode-minimal`, `full`→`opencode-full`, legacy aliases kept; `ocs-full`→`ocs-opencode-base`); (b) codex TUI/run `--no-daemon` fix (the app-server daemon state hit the bounded tmpfs → "No space left on device (os error 28)"); (c) claude→ollama fix — the `claude-model` artifact + `ANTHROPIC_DEFAULT_OPUS/SONNET/HAIKU_MODEL` aliases + `CLAUDE_CODE_MAX_CONTEXT_TOKENS=64000` (claude actually talks ollama now); the default model swapped to `hf.co/bartowski/Qwen4-35B-A3B-GGUF:Qwen4-35B-A3B-IQ3_XXS.gguf` (resolved at door time from the project catalog, no static model in the images); opencode `-m` provider-qualified (`ollama/` prefix); new case 31 (ollama connection + catalog model served via `/v1/chat/completions`) + the pi test-image staging fix (the `codex-config.toml`/`claude-base-url`/`claude-model` stubs are now staged for **every** project, profile-name-guarded); `TEST_API` 18→19 | `RELEASE_V0.23-KIDELO` (published) |
| **v0.22** | **two more engines: Codex + Claude Code** — `dockerfile: codex-mini`/`codex-full` (Node 24.22.3 + `@openai/codex@0.174.0`, door-time-derived `config.toml` with the `ollama-local` provider, `wire_api = "responses"`; `TMPDIR` outside `/tmp`) and `dockerfile: claude-mini`/`claude-full` (Node 24.22.3 + `@anthropic-ai/claude-code@2.1.337` via the manual-install recipe; env-var driven — `ANTHROPIC_BASE_URL` = the bare origin, **no `/v1`**); new `codex-base-url:`/`claude-base-url:` keys; 4 new base images + 4 new profile tails; cases 08/30 cover both engines; `OCS_BASE_API` 16→17, `TEST_API` 17→18; `ocs web`/`start`/`terminal`/`plan` guards for codex/claude | `RELEASE_V0.22-KIDELO` (tagged, not yet published) |
| **v0.21** | **six-image base chain: neutral shared bases + per-engine layers** — `ocs-base` / `ocs-full` are engine-neutral (no engine CLI); `ocs-opencode-minimal`/`ocs-opencode-full` and `ocs-pi-minimal`/`ocs-pi-full` are the engine floors; pi and opencode share the expensive layers; `ocs-pi-full` no longer inherits the opencode CLI; LSP plugin bake only in `ocs-opencode-full`; `OCS_BASE_API`/`TEST_API` 15→16 + new label scheme (all bases re-bake once) | `RELEASE_V0.21-KIDELO` (tagged, not yet published) |
| **v0.20** | **config is the source of truth at door time** — `derive_door_config()` re-derives + validates every `opencode-sandbox-config.yaml` parameter on every door and `build_run_flags` binds the fresh artifacts read-only over the image bakes (whitelist/firewall/hardening knobs + pi `models.json`) — a config edit now takes effect on the next door run without `ocs rebuild`; tamper-proof (ro binds over `--read-only` rootfs, 0700 build dir, harness gate `OCS_TEST_CONTAINER=1`); + **`fd-find` baked into `ocs-base-pi-minimal`** (+ the `fd`→`fdfind` symlink, mirroring `ocs-base-full`) — silences pi's `Warning: fd not found. Offline mode enabled, skipping download.` on every door run (pi's tool manager checks `fd`/`rg` on PATH at startup and can never download them offline; `ripgrep` was already baked) + versionless `fd-find` token in `OCS_PI_BASE_DEPS` (pi bases re-bake once) | `RELEASE_V0.20-KIDELO` (tagged, not yet published) |
| **v0.19** | **`pi-grounded-compaction` removed from both pi bases** — under pi 1.8.0 the extension fails to load (`Cannot find module '@earendil-works/pi-ai/utils/estimate'`, its `pi-ai` peer dep is not resolvable from the extensions' npm scope) and the one-shot door exits 1; the pi bases bake 8 extensions again; `OCS_PI_BASE_DEPS` minus the token (pi bases re-bake once) | `RELEASE_V0.19-KIDELO` (tagged, not yet published) |
| **v0.18** | **OpenCode CLI 2.3.2 → 2.4.4** + **pi stack 1.4.0 → 1.8.0** (`pi-subagents` 0.90.0, `pi-lens` 4.5.3, `context-mode` 2.2.7 **now pinned**, `pi-better-edit` 2.22.0, `rpiv-todo`/`rpiv-ask-user-question` 2.16.0, `pi-goal-x` 0.35.6) + **`@hicaru/pi-rlm` → `pi-grounded-compaction` 0.3.8** (context compaction, not the diff-recursion RLM) + `OCS_BASE_API` 14→15 + `TEST_API` 14→15 + `OCS_PI_BASE_DEPS` full-stack bump + `lifelines` label-marker → `pi-subagents-run-split` | `RELEASE_V0.18-KIDELO` (published; the `pi-grounded-compaction` bake failed to load under pi 1.8.0 — removed in v0.19) |
| **v0.17** | fix `full` image `lifelines` package name (`python-livelines` → `lifelines`) + `OCS_BASE_API` 13→14 staleness guard | `RELEASE_V0.17-KIDELO` (published) |
| **v0.16** | swuid/setuid & env-var fix (#9b) + split chained pi-subagents `RUN` | `RELEASE_V0.16-KIDELO` (released-with-defect — `lifelines` name + `OCS_BASE_API` fixed in v0.17) |
| **v0.15** | **four more pi extensions baked into both pi bases** — `@dietrichgebert/ponytail` 5.3.3 (lazy-senior-dev code reviewer), `@juicesharp/rpiv-todo` 2.15.0 (live todo overlay), `@juicesharp/rpiv-ask-user-question` 2.15.0 (typed questionnaire with fixed options), `pi-goal-x` 0.34.1 (conversational goal planner); each a pi extension with no external runtime deps so it works fully offline; `OCS_PI_BASE_DEPS` bumped (cache invalidation) | `RELEASE_V0.15-KIDELO` (published) |
| **v0.14** | **ripgrep on the independent `ocs-base-pi-minimal`** (parity with `pi-full`, which inherits it via `ocs-base-pi` → `ocs-base-full`) + the pi-base bump rule stated explicitly; `OCS_PI_BASE_DEPS` gains a versionless `ripgrep` token so a warm host re-bakes instead of reusing the stale image | `RELEASE_V0.14-KIDELO` (published) |
| **v0.13** | **unified multi-model catalog** — `config/opencode.jsonc` `providers.ollama.models` is the single source for **both** engines (opencode reads it at runtime; pi derives `models.json` from it via `COPY`); **`pi-base-url:` now REQUIRED** for pi (host:port must be in `intranet-endpoints:`); `ocs init` derives `pi-base-url:` from the config's `baseURL` (no prompt); `config/ARCHITECTURE.md` documents the single source | `RELEASE_V0.13-KIDELO` (planned) |
| **v0.12** | **second agent engine: the pi one-shot door** (`dockerfile: pi-mini`/`pi-full`, precompiled `ocs-base-pi-minimal`/`ocs-base-pi` bases, offline `models.json` pin, `pi-plugins:` key) + **built-in LSP** (`pi-lsp@0.1.8` + pyright in the pi bases; opencode-v2-lsp-support in `ocs-base-full`) + **default model `ornith-1.5:9b`** (context 131072) + dual-engine `ocs test` (`TEST_API` 12, `ocs-base-image` reuse label) | `RELEASE_V0.12-KIDELO` (planned) |
| **v0.11** | **OpenCode CLI 2.2.5 → 2.3.2 pin** (latest stable, verified against the release binary) + installed CLI version stamped as the `ocs-base-opencode` image label + `"update": "disable"` in the default config + `OCS_BASE_API` 9→10 + `TEST_API` 10→11 (a base re-bake is invisible to `image_is_current`) | `RELEASE_V0.11-KIDELO` (published) |
| **v0.10** | **review remediation (14 defects)** — rebuild atomicity (staging + atomic commit), password no-rotation, `host-ports` validation, `ocs test` trap cleanup + harness EP `<subnet>.254` + case 15 pins the invariant (`TEST_API` 8→10), `run`/`plan` typo guard, terminal secret hygiene, test tiers documented, CHANGE-ME markers, deferred-pinning rationale, landlock docs | `RELEASE_V0.10-KIDELO` (tagged, not yet published) |
| **v0.9** | **locales baked into the base images** (host-detected, `OCS_LOCALES`/`OCS_DEFAULT_LOCALE` build args, `ocs-base-locale` label, `OCS_BASE_API` 7→8) + **the model pin is now a tested contract** (case 30: catalog resolves to exactly the pinned model, context limit present) + 6 stale sandbox configs synced (local) | `RELEASE_V0.9-KIDELO` (published) |
| **v0.8.2** | **detached TUI truecolour passthrough** — tmux needs BOTH the server's `terminal-features …:RGB` AND a client with real `TERM`; shared `attach_tui()` applies both halves at every attach site (the `--detach` initial attach was a bare attach → truecolour backgrounds quantised to black) | `RELEASE_V0.8.2-KIDELO` (published) |
| **v0.8.1** | **detached TUI truecolour** — pane starts with TERM=xterm-256color + COLORTERM=truecolor (the TUI's renderer fell back to 16-colour under tmux's default TERM=screen) | `RELEASE_V0.8.1-KIDELO` (published) |
| **v0.8** | **detached TUI** — `ocs tui --detach/--attach/--stop/--status`: TUI in tmux in a long-lived container, leave with Ctrl-B D, the agent keeps working; `tmux` in `ocs-base` | `RELEASE_V0.8-KIDELO` (published) |
| **v0.7.2** | **squid under full hardening** — worker died under `cap-drop=ALL` + `no-new-privileges`; `CAP_DAC_OVERRIDE` added (bisected; CHOWN/FOWNER not sufficient) | `RELEASE_V0.7.2-KIDELO` (published) |
| v0.7.1 | squid startup fix — `squid -c FILE` FATAL on any whitelisted-domain project; config path is positional now | shipped in the v0.7.2 push (commit `4d04452`) |
| v0.7 | **OpenCode 2.2.5 pin** (latest) + standalone-in-docker & last-session resume re-verified + `compaction.buffer: 20%` shipped + `/goal` & `/schedule` awareness | `RELEASE_V0.7-KIDELO` (published) |
| v0.6 | Plan-mode door (`ocs plan`) + TUI Shift+Tab agent switching (verified live) + custom agents/skills (defaults + first-run seed) + `todo` tool verified on 2.1.2 | `RELEASE_V0.6-KIDELO` (planned) |
| v0.5 | **OpenCode 1.x → 2.1.x migration** (doors, entrypoint auth, config shape, base, `TEST_API` 7) | `RELEASE_V0.5-KIDELO` (published) |
| v0.4 | Extra hardening (seccomp / landlock / egress-audit / sensitive-paths / git-hook sink / squid rebinding) + test cases 24–29 | — (local) |
| v0.3 | Per-project policy knobs + read-only rootfs / sized tmpfs / IPv6-off | — (local) |
| v0.2 | TUI resume, `status`/`logs`, CLI pin, precompiled bases, resource limits, agent-DNS gate, 21-case suite | `RELEASE_V0.2-KIDELO` (local) |
| v0.1 | First public release | `RELEASE_V0.1-KIDELO` (published) |
