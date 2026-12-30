# X1C Mobile Print

Slice 3D models and print straight to a **Bambu Lab X1 Carbon (X1C)** from an **Android phone** — no desktop computer, no always-on local server at home, and \$0 hosting cost.

## Repository layout

- `slicer-api/` — Free **Hugging Face Docker Space** running headless **OrcaSlicer v2.5.5 CLI** wrapped in FastAPI (port `7860`). Automatically flattens official `BBL` X1C profiles and defaults to **Engineering Plate** (`engineering_plate`).
- `android-app/` — **Flutter Android app** with live X1C MQTT status/AMS tray display (port `8883`), native Kotlin implicit-FTPS uploader with TLS 1.2 session reuse (port `990`), local `.gcode.3mf` library, and **Engineering Plate** default.
- `docs/superpowers/specs/2026-12-30-x1c-mobile-slicer-design.md` — Approved design specification.

## Quick start

### 1. Deploy the free cloud slicer (Hugging Face Spaces)
1. Create a new **Docker** Space on [huggingface.co/new-space](https://huggingface.co/new-space) using the free **CPU basic (2 vCPU · 16 GB RAM)** tier.
2. Upload the contents of `slicer-api/` (`Dockerfile`, `requirements.txt`, `profiles.py`, `slicer.py`, `app.py`, `README.md`).
3. Copy your Space URL (`https://<user>-<space>.hf.space`).

### 2. Enable LAN-Only + Developer Mode on your X1C
1. On the X1C touchscreen: **Settings → Network → LAN Only Mode → ON**.
2. Scroll down and enable **Developer Mode → ON**.
3. **Reboot the printer**, then note its **IP Address**, **Serial Number**, and **LAN Access Code**.

### 3. Install & configure the Android app
1. Install the built APK (`android-app/build/app/outputs/flutter-apk/app-release.apk`).
2. Open the **Settings** tab, enter your X1C IP, Serial Number, Access Code, and Hugging Face Space URL, then tap **Save Settings** → **Reconnect X1C** and **Test Slicer**.
3. In the **Slice** tab, pick an `.stl` / `.3mf` / `.step`, tap an AMS slot to auto-select its material, and tap **Slice & Save** (default build plate: **Engineering Plate**).
4. In the **Files** tab, tap **Print** on your saved `.gcode.3mf`, confirm your AMS slot & calibration toggles, and tap **Upload & Print**.
