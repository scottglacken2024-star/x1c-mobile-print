# X1C Mobile Print

Slice 3D models and print straight to a **Bambu Lab X1 Carbon (X1C)** from an **Android phone** — no desktop computer, no always-on local server at home, and **\$0 hosting cost** (no credit card required).

## How it works

```
Phone App ──(upload STL/3MF)──► GitHub Actions (OrcaSlicer v2.5.5, 7 GB RAM, FREE)
Phone App ◄──(.gcode.3mf)──── GitHub Actions artifact
Phone App ──(FTPS 990 + MQTT 8883 over home Wi-Fi)──► Bambu Lab X1C (LAN Only + Dev Mode)
```

## Repository layout

- `.github/workflows/slice.yml` — Free on-demand **headless OrcaSlicer v2.5.5** slicer running on GitHub Actions (`ubuntu-24.04`, cached binary & `BBL` profiles, **Engineering Plate** default).
- `.github/workflows/build-apk.yml` — Builds the installable Android release APK (`app-release.apk`).
- `slicer-api/` — Core Python profile flattener, plain-3MF converter, headless OrcaSlicer CLI runner, and optional FastAPI Docker server (if you ever want to self-host on a Pi/NAS/Cloud Run).
- `android-app/` — **Flutter Android app** with GitHub Actions slicer integration, live X1C MQTT status/AMS tray display (port `8883`), native Kotlin implicit-FTPS uploader with TLS 1.2 session reuse (port `990`), local `.gcode.3mf` library, and **Engineering Plate** default.
- `docs/superpowers/specs/2026-12-30-x1c-mobile-slicer-design.md` — Design specification.

## Quick start

### 1. Enable LAN-Only + Developer Mode on your X1C
1. On the X1C touchscreen: **Settings → Network → LAN Only Mode → ON**.
2. Scroll down and enable **Developer Mode → ON**.
3. **Reboot the printer**, then note its **IP Address**, **Serial Number**, and **LAN Access Code**.

### 2. Create a GitHub token for the Android app
Create a **Personal Access Token** at https://github.com/settings/tokens:
- **Fine-grained token** scoped to `x1c-mobile-print` with **Actions: Read and write** and **Contents: Read and write**, *or*
- **Classic token** with `repo` and `workflow` scopes.

### 3. Install & configure the Android app
1. Download `x1c-mobile-print-apk` from the latest **Build Android APK** run under the **Actions** tab on GitHub and install `app-release.apk`.
2. Open **Settings**, enter your X1C IP, Serial Number, Access Code, and your GitHub token (`GitHub (Free)` mode and repo are pre-filled), then tap **Save Settings** → **Test Slicer** & **Reconnect X1C**.
3. In **Slice**, pick an `.stl` / `.3mf` / `.step`, tap an AMS slot (auto-matches material), and tap **Slice & Save**.
   - *Note:* Default plate is **Engineering Plate** (works with PETG, ABS, ASA, TPU). Bambu's official PLA Basic profile requires **Textured PEI**, **Cool Plate**, or **High Temp Plate**.
4. In **Files**, tap **Print**, confirm your AMS slot & calibration toggles, and tap **Upload & Print**.
