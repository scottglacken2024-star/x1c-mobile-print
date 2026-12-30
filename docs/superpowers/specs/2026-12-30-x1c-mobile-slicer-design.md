# Design: X1C Mobile Slicer & LAN Print App

**Date:** 2026-12-30  
**Status:** Approved

## 1. Goal & Why
Let the user slice 3D models and start/monitor prints on a **Bambu Lab X1 Carbon (X1C)** straight from an **Android phone**, with **no desktop computer**, **no always-on local server at home**, and **\$0 hosting cost**.

## 2. Scope
- **In scope (v1):**
  - Pick `.stl`, `.3mf`, or `.step` files on Android.
  - Slice single-color prints via a free cloud headless slicer (**OrcaSlicer CLI** on **Hugging Face Spaces**).
  - Default build plate: **Engineering Plate** (`engineering_plate`), selectable per slice.
  - Save sliced `.gcode.3mf` files locally on the phone (with thumbnail, estimated print time, and filament weight).
  - Connect directly from Android over home Wi-Fi to the X1C (**LAN Only + Developer Mode**) via **MQTT (8883)** and **FTPS (990)**.
  - Read live **AMS tray contents** (color + material for slots 1–4 + external spool), auto-match filament material when slicing, and choose which AMS slot to print from.
  - Live print status (progress %, temps, ETA) with **Pause / Resume / Stop**.
- **Non-goals (v1):**
  - Interactive 3D mesh editing, multi-color painting, or manual support painting on the phone.
  - Bambu Cloud / remote printing away from home Wi-Fi.
  - Camera RTSP live video streaming (can be added in v2).
- **Anti-goals:**
  - Never silently slice with generic/broken G-code (backend must flatten official X1C profiles and verify `Metadata/plate_1.gcode` exists before returning).
  - Never start a print without a clear confirmation screen showing file, material, AMS slot, and calibration toggles.

## 3. Chosen Approach
**Approach 1: Flutter Android App (+ Kotlin FTPS helper) + FastAPI / OrcaSlicer Docker Space on Hugging Face**
- *Rejected alternatives:*
  - **Render / Koyeb free tier:** 512 MB RAM limit causes slicer OOM crashes on medium models; Hugging Face Spaces gives 2 vCPU / 16 GB RAM free with no credit card.
  - **Bambu Studio Linux AppImage + Pure Kotlin:** Larger container (~220 MB vs ~110 MB) and more Linux CLI preset quirks while producing the same `.gcode.3mf`.
  - **Browser-only PWA:** Browsers cannot open raw FTPS (990) or TLS MQTT (8883) sockets to a local printer IP.

## 4. Architecture & Components

### A. Cloud Slicer Backend (`slicer-api/` — Hugging Face Docker Space)
- **Container:** Ubuntu 24.04 + headless **OrcaSlicer v2.5.5 Linux CLI** (`xvfb-run` when `DISPLAY` is unset) + Python **FastAPI** on port `7860` (UID 1000 non-root for HF Spaces).
- **Profile Flattening:** Resolves `"inherits"` chains (and `"include"` lists if present) from OrcaSlicer's bundled official `BBL` JSON profiles for **Bambu Lab X1 Carbon (0.4 mm nozzle)** into self-contained JSON files without `"inherits"` so the CLI always uses real X1C start/end G-code, purge lines, and kinematics.
- **Mesh Safety:** If a user uploads a plain mesh `.3mf` (no `Metadata/project_settings.config`), converts the mesh to `.stl` with `trimesh` before slicing.
- **API Endpoints:**
  - `GET /health` — wakes Space / confirms slicer version, default bed type (`engineering_plate`), and slicer availability.
  - `GET /presets` — returns supported materials, layer heights, bed types (default `engineering_plate`), support modes, and infill presets.
  - `POST /slice` — accepts model file + form options (`material`, `layer_height`, `infill_percent`, `supports`, `bed_type="engineering_plate"`, `auto_orient`), runs OrcaSlicer CLI (`--arrange 1 --slice 0 --export-3mf`), verifies `result.json` (if present) and non-empty `Metadata/plate_1.gcode`, extracts metadata (estimated time, grams, plate thumbnail), and returns the `.gcode.3mf` with metadata headers.
  - Optional `SLICER_API_KEY` env var enforced via `Authorization: Bearer <key>` or `X-API-Key: <key>` on `POST /slice`.

### B. Android App (`android-app/` — Flutter + Kotlin MethodChannel)
- **Local LAN Layer:**
  - **MQTT over TLS (port 8883):** Connects directly to `tls://<x1c_ip>:8883` (`bblp` / `<access_code>`, accepting self-signed cert). Subscribes to `device/<serial>/report` for live state, temps, ETA, and `ams.ams[0].tray[]` (color hex + material type). Sends `project_file`, `pause`, `resume`, `stop` to `device/<serial>/request`.
  - **FTPS Upload (port 990, Kotlin helper):** Implicit TLS FTPS using Apache Commons Net with **TLS 1.2 session reuse** between control and passive data sockets, uploading to `/cache/<filename>.gcode.3mf` with progress callbacks.
- **Screens:**
  1. **Top Printer & AMS Bar:** Live X1C connection status + 4 AMS slot pills (live color dot + material) + External Spool.
  2. **Slice Tab:** File picker → tap target AMS slot (auto-picks matching material) → Layer Height (`0.16` / `0.20` / `0.24 mm`), Infill (`15%` / `25%` / `40%`), Supports (`Off` / `Tree` / `Normal`), Build Plate (default **Engineering Plate**; also Textured PEI, Cool Plate, High Temp Plate) → **Slice & Save** (handles Space cold-start wake-up cleanly).
  3. **Files Tab:** Local library of sliced `.gcode.3mf` files with thumbnail, time, grams, material → tap to open **Print Confirm** sheet (AMS slot picker, Bed Leveling, Flow Calibration, Timelapse toggles) → **Upload & Print** → live progress + Pause/Resume/Stop.
  4. **Settings Tab:** X1C IP, Serial Number, LAN Access Code, Hugging Face Space URL (+ optional HF token), and test/reconnect actions.

## 5. Defaults
- **Nozzle:** 0.4 mm hardened steel (standard X1C factory nozzle).
- **Default Build Plate:** **Engineering Plate** (`engineering_plate`, selectable per slice).
- **Starter Materials:** PLA, PETG, ABS, ASA, TPU 95A (mapped to official Bambu/Generic X1C profiles).
- **Workspace Location:** `/home/antigravity/x1c-mobile-print/` (containing `slicer-api/` and `android-app/`).
