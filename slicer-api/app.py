"""FastAPI service exposing headless OrcaSlicer CLI for the X1C Mobile Print app."""

from __future__ import annotations

import hmac
import os
import re
import shutil
import tempfile
from pathlib import Path

from fastapi import Depends, FastAPI, File, Form, Header, HTTPException, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import Response

from profiles import (
    BED_TYPES,
    DEFAULT_BED_TYPE,
    INFILL_PRESETS,
    LAYER_HEIGHT_PROFILES,
    MATERIAL_PROFILES,
    SUPPORTED_SUPPORTS,
)
from slicer import SUPPORTED_EXTENSIONS, get_orca_binary, slice_model

app = FastAPI(title="X1C Mobile Slicer API", version="1.0.0")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
    expose_headers=[
        "Content-Disposition",
        "X-Print-Time-Seconds",
        "X-Filament-Grams",
        "X-Material",
        "X-Bed-Type",
        "X-Layer-Height",
    ],
)

_SAFE_STEM_RE = re.compile(r"[^A-Za-z0-9._-]+")
MAX_UPLOAD_BYTES = int(os.getenv("MAX_UPLOAD_BYTES", str(100 * 1024 * 1024)))


def _safe_stem(filename: str) -> str:
    stem = Path(filename or "model").stem
    cleaned = _SAFE_STEM_RE.sub("_", stem).strip("._-")
    return cleaned or "model"


def _verify_api_key(
    authorization: str | None = Header(default=None),
    x_api_key: str | None = Header(default=None),
) -> None:
    expected = os.getenv("SLICER_API_KEY", "").strip()
    if not expected:
        return

    token: str | None = None
    if x_api_key:
        token = x_api_key.strip()
    elif authorization and authorization.lower().startswith("bearer "):
        token = authorization[7:].strip()

    if not token or not hmac.compare_digest(token, expected):
        raise HTTPException(status_code=401, detail="Invalid or missing API key")


@app.get("/health")
def health() -> dict[str, object]:
    orca_bin = get_orca_binary()
    return {
        "status": "ok",
        "slicer": "OrcaSlicer",
        "version": os.getenv("ORCA_VERSION", "2.5.5"),
        "default_bed_type": DEFAULT_BED_TYPE,
        "slicer_available": Path(orca_bin).is_file(),
    }


@app.get("/presets")
def presets() -> dict[str, object]:
    return {
        "materials": list(MATERIAL_PROFILES.keys()),
        "layer_heights": list(LAYER_HEIGHT_PROFILES.keys()),
        "bed_types": {
            "default": DEFAULT_BED_TYPE,
            "options": [
                {"id": key, "label": label} for key, label in BED_TYPES.items()
            ],
        },
        "supports": list(SUPPORTED_SUPPORTS),
        "infill_presets": list(INFILL_PRESETS),
        "supported_extensions": sorted(SUPPORTED_EXTENSIONS),
    }


@app.post("/slice", dependencies=[Depends(_verify_api_key)])
async def slice_endpoint(
    file: UploadFile = File(...),
    material: str = Form("PLA"),
    layer_height: str = Form("0.20"),
    infill_percent: int = Form(15),
    supports: str = Form("none"),
    bed_type: str = Form(DEFAULT_BED_TYPE),
    auto_orient: bool = Form(False),
) -> Response:
    original_name = file.filename or "model.stl"
    suffix = Path(original_name).suffix.lower()
    if suffix not in SUPPORTED_EXTENSIONS:
        raise HTTPException(
            status_code=400,
            detail=f"Unsupported file type '{suffix}'. Allowed: {', '.join(sorted(SUPPORTED_EXTENSIONS))}",
        )

    payload = await file.read()
    if not payload:
        raise HTTPException(status_code=400, detail="Uploaded file is empty")
    if len(payload) > MAX_UPLOAD_BYTES:
        raise HTTPException(status_code=413, detail="Uploaded file exceeds size limit")

    safe_stem = _safe_stem(original_name)
    work_dir = Path(tempfile.mkdtemp(prefix="x1c_slice_"))
    input_path = work_dir / f"{safe_stem}{suffix}"

    try:
        input_path.write_bytes(payload)
        result = slice_model(
            input_path=input_path,
            work_dir=work_dir,
            material=material,
            layer_height=layer_height,
            infill_percent=infill_percent,
            supports=supports,
            bed_type=bed_type,
            auto_orient=auto_orient,
        )
        output_bytes = result.output_path.read_bytes()
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except KeyError as exc:
        raise HTTPException(status_code=500, detail=f"Profile error: {exc}") from exc
    except RuntimeError as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc
    finally:
        shutil.rmtree(work_dir, ignore_errors=True)

    headers = {
        "Content-Disposition": f'attachment; filename="{safe_stem}.gcode.3mf"',
        "X-Material": result.material,
        "X-Bed-Type": result.bed_type,
        "X-Layer-Height": result.layer_height,
    }
    if result.print_time_seconds is not None:
        headers["X-Print-Time-Seconds"] = str(result.print_time_seconds)
    if result.filament_grams is not None:
        headers["X-Filament-Grams"] = f"{result.filament_grams:.2f}"

    return Response(
        content=output_bytes,
        media_type="application/vnd.ms-package.3dmanufacturing-3dmodel+xml",
        headers=headers,
    )
