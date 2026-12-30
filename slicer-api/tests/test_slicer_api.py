"""Unit tests for slicer-api profile flattening, 3MF handling, and FastAPI routes."""

from __future__ import annotations

import json
import sys
import zipfile
from pathlib import Path

import numpy as np
import pytest
import trimesh
from fastapi.testclient import TestClient

SLICER_API_DIR = Path(__file__).resolve().parent.parent
if str(SLICER_API_DIR) not in sys.path:
    sys.path.insert(0, str(SLICER_API_DIR))

import app as api_app  # noqa: E402
from profiles import (  # noqa: E402
    DEFAULT_BED_TYPE,
    build_slice_profiles,
    flatten_profile,
    load_profile_index,
)
from slicer import parse_sliced_3mf, prepare_input_mesh  # noqa: E402


def _write_json(path: Path, payload: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload), encoding="utf-8")


@pytest.fixture
def mock_profile_root(tmp_path: Path) -> Path:
    root = tmp_path / "profiles" / "BBL"
    _write_json(
        root / "machine" / "fdm_bbl_3dp_001_common.json",
        {
            "name": "fdm_bbl_3dp_001_common",
            "machine_start_gcode": "; GENERIC STUB\n",
            "machine_end_gcode": "; FULL X1C END\nM104 S0\n",
            "nozzle_diameter": ["0.4"],
        },
    )
    _write_json(
        root / "machine" / "X1C template machine_start_gcode.json",
        {
            "name": "X1C template machine_start_gcode",
            "machine_start_gcode": "; FULL X1C START\nG28\nM104 S220\n",
        },
    )
    _write_json(
        root / "machine" / "Bambu Lab X1 Carbon 0.4 nozzle.json",
        {
            "name": "Bambu Lab X1 Carbon 0.4 nozzle",
            "inherits": "fdm_bbl_3dp_001_common",
            "include": ["X1C template machine_start_gcode"],
            "printer_model": "Bambu Lab X1 Carbon",
        },
    )
    _write_json(
        root / "process" / "fdm_process_bbl_020.json",
        {
            "name": "fdm_process_bbl_020",
            "layer_height": "0.2",
            "sparse_infill_density": "15%",
            "enable_support": "0",
            "wall_loops": "2",
        },
    )
    _write_json(
        root / "process" / "0.20mm Standard @BBL X1C.json",
        {
            "name": "0.20mm Standard @BBL X1C",
            "inherits": "fdm_process_bbl_020",
            "print_speed": "200",
        },
    )
    _write_json(
        root / "filament" / "fdm_filament_pla.json",
        {
            "name": "fdm_filament_pla",
            "filament_type": ["PLA"],
            "nozzle_temperature": ["220"],
        },
    )
    _write_json(
        root / "filament" / "Bambu PLA Basic @BBL X1C.json",
        {
            "name": "Bambu PLA Basic @BBL X1C",
            "inherits": "fdm_filament_pla",
            "filament_vendor": ["Bambu Lab"],
        },
    )
    return root


def test_flatten_profile_resolves_inherits_and_strips_metadata(mock_profile_root: Path) -> None:
    index = load_profile_index(mock_profile_root)
    flat = flatten_profile("machine", "Bambu Lab X1 Carbon 0.4 nozzle", index)

    assert "inherits" not in flat
    assert "include" not in flat
    assert flat["machine_start_gcode"] == "; FULL X1C START\nG28\nM104 S220\n"
    assert flat["printer_model"] == "Bambu Lab X1 Carbon"


def test_build_slice_profiles_defaults_to_engineering_plate(
    mock_profile_root: Path, tmp_path: Path
) -> None:
    machine_path, process_path, filament_path = build_slice_profiles(
        profile_root=mock_profile_root,
        work_dir=tmp_path / "out",
        material="PLA",
        layer_height="0.20",
        infill_percent=25,
        supports="tree",
    )

    machine = json.loads(machine_path.read_text(encoding="utf-8"))
    process = json.loads(process_path.read_text(encoding="utf-8"))
    filament = json.loads(filament_path.read_text(encoding="utf-8"))

    for cfg in (machine, process, filament):
        assert "inherits" not in cfg
        assert "include" not in cfg

    assert DEFAULT_BED_TYPE == "engineering_plate"
    assert process["curr_bed_type"] == "Engineering Plate"
    assert machine["curr_bed_type"] == "Engineering Plate"
    assert process["sparse_infill_density"] == "25%"
    assert process["enable_support"] == "1"
    assert process["support_type"] == "tree(auto)"
    assert machine["machine_start_gcode"].startswith("; FULL X1C START")
    assert filament["filament_type"] == ["PLA"]


def test_prepare_input_mesh_converts_plain_3mf_to_stl(tmp_path: Path) -> None:
    box = trimesh.creation.box(extents=[20, 20, 10])
    plain_3mf = tmp_path / "cube.3mf"
    box.export(str(plain_3mf), file_type="3mf")

    prepared = prepare_input_mesh(plain_3mf, tmp_path / "work")
    assert prepared.suffix.lower() == ".stl"
    assert prepared.is_file()
    reloaded = trimesh.load(str(prepared), force="mesh")
    assert len(reloaded.vertices) > 0


def test_prepare_input_mesh_keeps_project_3mf(tmp_path: Path) -> None:
    project_3mf = tmp_path / "project.3mf"
    with zipfile.ZipFile(project_3mf, "w") as zf:
        zf.writestr("Metadata/project_settings.config", "{}")
    prepared = prepare_input_mesh(project_3mf, tmp_path / "work")
    assert prepared == project_3mf.resolve()


def test_parse_sliced_3mf_extracts_metadata_and_thumbnail(tmp_path: Path) -> None:
    sliced = tmp_path / "out.gcode.3mf"
    slice_info = """<?xml version="1.0" encoding="UTF-8"?>
<config>
  <plate>
    <metadata key="prediction" value="1845"/>
    <metadata key="weight" value="14.25"/>
  </plate>
</config>"""
    with zipfile.ZipFile(sliced, "w") as zf:
        zf.writestr("Metadata/plate_1.gcode", "G28\nG1 X10 Y10\n")
        zf.writestr("Metadata/slice_info.config", slice_info)
        zf.writestr("Metadata/plate_1.png", b"\x89PNG\r\n\x1a\nfake")

    seconds, grams, thumb = parse_sliced_3mf(sliced)
    assert seconds == 1845
    assert grams == pytest.approx(14.25)
    assert thumb == b"\x89PNG\r\n\x1a\nfake"


def test_parse_sliced_3mf_falls_back_to_gcode_comments(tmp_path: Path) -> None:
    sliced = tmp_path / "out_comments.gcode.3mf"
    gcode = (
        "; total estimated time: 1h 2m 3s\n"
        "; total filament weight [g] : 9.81\n"
        "G28\n"
    )
    with zipfile.ZipFile(sliced, "w") as zf:
        zf.writestr("Metadata/plate_1.gcode", gcode)

    seconds, grams, thumb = parse_sliced_3mf(sliced)
    assert seconds == 3723
    assert grams == pytest.approx(9.81)
    assert thumb is None


def test_health_and_presets_endpoints() -> None:
    client = TestClient(api_app.app)

    health_res = client.get("/health")
    assert health_res.status_code == 200
    body = health_res.json()
    assert body["status"] == "ok"
    assert body["default_bed_type"] == "engineering_plate"

    presets_res = client.get("/presets")
    assert presets_res.status_code == 200
    presets = presets_res.json()
    assert presets["bed_types"]["default"] == "engineering_plate"
    assert any(opt["id"] == "engineering_plate" for opt in presets["bed_types"]["options"])
    assert "PLA" in presets["materials"]
    assert "PETG" in presets["materials"]


def test_slice_rejects_invalid_extension_and_enforces_api_key(monkeypatch: pytest.MonkeyPatch) -> None:
    client = TestClient(api_app.app)

    bad_res = client.post(
        "/slice",
        files={"file": ("notes.txt", b"hello", "text/plain")},
    )
    assert bad_res.status_code == 400

    monkeypatch.setenv("SLICER_API_KEY", "secret-token")
    unauth_res = client.post(
        "/slice",
        files={"file": ("cube.stl", b"solid c\nendsolid c\n", "application/octet-stream")},
    )
    assert unauth_res.status_code == 401

    bad_key_res = client.post(
        "/slice",
        headers={"X-API-Key": "wrong"},
        files={"file": ("cube.stl", b"solid c\nendsolid c\n", "application/octet-stream")},
    )
    assert bad_key_res.status_code == 401

    # With valid key, validation passes auth and hits extension/slicer logic
    ok_auth_bad_ext = client.post(
        "/slice",
        headers={"Authorization": "Bearer secret-token"},
        files={"file": ("notes.txt", b"hello", "text/plain")},
    )
    assert ok_auth_bad_ext.status_code == 400
