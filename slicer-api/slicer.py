"""Headless OrcaSlicer CLI wrapper and sliced .gcode.3mf parser."""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import xml.etree.ElementTree as ET
import zipfile
from dataclasses import dataclass
from pathlib import Path

import trimesh

from profiles import BED_TYPES, DEFAULT_BED_TYPE, build_slice_profiles

SUPPORTED_EXTENSIONS = frozenset({".stl", ".3mf", ".step", ".stp"})
DEFAULT_ORCA_BIN = "/opt/orcaslicer/squashfs-root/AppRun"
DEFAULT_PROFILE_ROOT = "/opt/orcaslicer/profiles/BBL"


@dataclass
class SliceResult:
    output_path: Path
    print_time_seconds: int | None
    filament_grams: float | None
    material: str
    bed_type: str
    layer_height: str
    thumbnail_png: bytes | None


def get_orca_binary() -> str:
    return os.getenv("ORCA_SLICER_BIN", DEFAULT_ORCA_BIN)


def get_profile_root() -> Path:
    return Path(os.getenv("ORCA_PROFILE_ROOT", DEFAULT_PROFILE_ROOT))


def prepare_input_mesh(input_path: Path, work_dir: Path) -> Path:
    """Prepare input model for OrcaSlicer CLI.

    Plain mesh `.3mf` files without `Metadata/project_settings.config` can crash
    OrcaSlicer CLI; convert them to `.stl` with trimesh first.
    """
    suffix = input_path.suffix.lower()
    if suffix not in SUPPORTED_EXTENSIONS:
        raise ValueError(
            f"Unsupported file type '{suffix}'. Allowed: {', '.join(sorted(SUPPORTED_EXTENSIONS))}"
        )

    if suffix == ".3mf":
        has_project_settings = False
        try:
            with zipfile.ZipFile(input_path, "r") as zf:
                names = set(zf.namelist())
                has_project_settings = "Metadata/project_settings.config" in names
        except zipfile.BadZipFile as exc:
            raise ValueError("Invalid .3mf archive") from exc

        if not has_project_settings:
            work_dir.mkdir(parents=True, exist_ok=True)
            stl_path = (work_dir / f"{input_path.stem}.stl").resolve()
            mesh = trimesh.load(str(input_path), force="mesh")
            if mesh is None or len(getattr(mesh, "vertices", [])) == 0:
                raise ValueError("No mesh geometry found in .3mf file")
            mesh.export(str(stl_path), file_type="stl")
            return stl_path

    return input_path.resolve()


def _parse_duration_to_seconds(text: str) -> int | None:
    """Parse duration strings like '1h 23m 45s', '42m 10s', or '58s' into seconds."""
    hours = re.search(r"(\d+)\s*h", text)
    minutes = re.search(r"(\d+)\s*m", text)
    seconds = re.search(r"(\d+)\s*s", text)
    if not (hours or minutes or seconds):
        return None
    total = 0
    if hours:
        total += int(hours.group(1)) * 3600
    if minutes:
        total += int(minutes.group(1)) * 60
    if seconds:
        total += int(seconds.group(1))
    return total


def parse_sliced_3mf(path: Path) -> tuple[int | None, float | None, bytes | None]:
    """Validate a sliced `.gcode.3mf` and extract print time, filament weight, and thumbnail."""
    if not path.is_file():
        raise RuntimeError(f"Expected sliced output not found: {path}")

    with zipfile.ZipFile(path, "r") as zf:
        names = set(zf.namelist())
        if "Metadata/plate_1.gcode" not in names:
            raise RuntimeError("Sliced 3MF is missing Metadata/plate_1.gcode")

        gcode_info = zf.getinfo("Metadata/plate_1.gcode")
        if gcode_info.file_size <= 0:
            raise RuntimeError("Metadata/plate_1.gcode is empty")

        print_time_seconds: int | None = None
        filament_grams: float | None = None

        if "Metadata/slice_info.config" in names:
            raw_xml = zf.read("Metadata/slice_info.config").decode("utf-8", errors="ignore")
            try:
                root = ET.fromstring(raw_xml)
                for meta in root.iter("metadata"):
                    key = meta.attrib.get("key")
                    val = meta.attrib.get("value")
                    if key == "prediction" and val:
                        print_time_seconds = int(float(val))
                    elif key == "weight" and val:
                        filament_grams = float(val)
            except (ET.ParseError, ValueError):
                pass

        if print_time_seconds is None or filament_grams is None:
            with zf.open("Metadata/plate_1.gcode", "r") as gf:
                header = gf.read(16384).decode("utf-8", errors="ignore")
            if print_time_seconds is None:
                m_time = re.search(
                    r";\s*total estimated time:\s*([^\r\n;]+)",
                    header,
                    flags=re.IGNORECASE,
                )
                if m_time:
                    print_time_seconds = _parse_duration_to_seconds(m_time.group(1))
            if filament_grams is None:
                m_weight = re.search(
                    r";\s*total filament weight\s*\[g\]\s*:\s*([0-9]+(?:\.[0-9]+)?)",
                    header,
                    flags=re.IGNORECASE,
                )
                if m_weight:
                    filament_grams = float(m_weight.group(1))

        thumbnail_png: bytes | None = None
        if "Metadata/plate_1.png" in names:
            data = zf.read("Metadata/plate_1.png")
            if data:
                thumbnail_png = data

        return print_time_seconds, filament_grams, thumbnail_png


def slice_model(
    input_path: Path,
    work_dir: Path,
    material: str = "PLA",
    layer_height: str = "0.20",
    infill_percent: int = 15,
    supports: str = "none",
    bed_type: str = DEFAULT_BED_TYPE,
    auto_orient: bool = False,
) -> SliceResult:
    """Slice an STL/3MF/STEP model using headless OrcaSlicer CLI."""
    work_dir = work_dir.resolve()
    work_dir.mkdir(parents=True, exist_ok=True)
    output_dir = (work_dir / "out").resolve()
    output_dir.mkdir(parents=True, exist_ok=True)

    prepared_model = prepare_input_mesh(input_path, work_dir)
    profile_root = get_profile_root()
    machine_json, process_json, filament_json = build_slice_profiles(
        profile_root=profile_root,
        work_dir=work_dir / "profiles",
        material=material,
        layer_height=layer_height,
        infill_percent=infill_percent,
        supports=supports,
        bed_type=bed_type,
    )

    output_name = f"{input_path.stem}.gcode.3mf"
    output_path = output_dir / output_name
    bed_label = BED_TYPES[bed_type.strip().lower()]

    orca_bin = get_orca_binary()
    if not Path(orca_bin).is_file():
        raise RuntimeError(f"OrcaSlicer binary not found at: {orca_bin}")

    cmd: list[str] = []
    if not os.getenv("DISPLAY") and shutil.which("xvfb-run"):
        cmd.extend(["xvfb-run", "-a"])

    cmd.extend(
        [
            orca_bin,
            "--load-settings",
            f"{machine_json};{process_json}",
            "--load-filaments",
            str(filament_json),
            "--curr-bed-type",
            bed_label,
            "--arrange",
            "1",
        ]
    )
    if auto_orient:
        cmd.extend(["--orient", "1"])

    cmd.extend(
        [
            "--slice",
            "0",
            "--outputdir",
            str(output_dir),
            "--export-3mf",
            output_name,
            str(prepared_model),
        ]
    )

    proc = subprocess.run(
        cmd,
        cwd=str(work_dir),
        capture_output=True,
        text=True,
        timeout=300,
    )

    result_json_path = work_dir / "result.json"
    result_data = None
    if result_json_path.is_file():
        try:
            result_data = json.loads(result_json_path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            result_data = None

    if proc.returncode != 0:
        detail = (proc.stderr or proc.stdout or "").strip()[-1500:]
        raise RuntimeError(f"OrcaSlicer failed (exit {proc.returncode}): {detail}")

    if isinstance(result_data, dict) and result_data.get("return_code", 0) != 0:
        raise RuntimeError(
            f"OrcaSlicer returned error in result.json: {result_data.get('error_string') or result_data}"
        )

    if not output_path.is_file():
        # Fallback if OrcaSlicer placed the exported file in work_dir
        alt = work_dir / output_name
        if alt.is_file():
            output_path = alt

    print_time_seconds, filament_grams, thumbnail_png = parse_sliced_3mf(output_path)

    return SliceResult(
        output_path=output_path,
        print_time_seconds=print_time_seconds,
        filament_grams=filament_grams,
        material=material.strip().upper(),
        bed_type=bed_type.strip().lower(),
        layer_height=layer_height.strip(),
        thumbnail_png=thumbnail_png,
    )
