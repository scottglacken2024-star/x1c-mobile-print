---
title: X1C Mobile Slicer
emoji: 🖨️
colorFrom: gray
colorTo: green
sdk: docker
app_port: 7860
pinned: false
---

# X1C Mobile Slicer API

Headless **OrcaSlicer v2.5.5** CLI wrapped in FastAPI for the **X1C Mobile Print** Android app.

- Target printer: **Bambu Lab X1 Carbon (0.4 mm nozzle)**
- Default build plate: **Engineering Plate** (`engineering_plate`)
- Flattens official `BBL` JSON profile inheritance chains automatically so real X1C start/end G-code is always preserved.

## Deploy free on Hugging Face Spaces (3 steps)

1. Go to [huggingface.co/new-space](https://huggingface.co/new-space), pick a name, choose **Docker** as the SDK, and select the free **CPU basic (2 vCPU · 16 GB RAM)** hardware.
2. Upload the contents of this `slicer-api/` folder (`Dockerfile`, `requirements.txt`, `profiles.py`, `slicer.py`, `app.py`, `README.md`) to the Space repository (via the web UI or `git push`).
3. Wait for the build to finish, then copy your Space URL (`https://<user>-<space>.hf.space`) into the Android app's **Settings** tab.

*(Optional)* Set a `SLICER_API_KEY` secret in your Space settings and enter the same value as **Slicer Token** in the app if you want to restrict `POST /slice`.

## API Endpoints

- `GET /health` — Check slicer availability and version.
- `GET /presets` — List materials, layer heights, bed types (`engineering_plate` default), and support options.
- `POST /slice` — Multipart upload (`file`, `material`, `layer_height`, `infill_percent`, `supports`, `bed_type`, `auto_orient`). Returns a sliced `.gcode.3mf` with `X-Print-Time-Seconds` and `X-Filament-Grams` headers.
