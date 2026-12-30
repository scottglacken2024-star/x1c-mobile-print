"""OrcaSlicer profile discovery, inheritance flattening, and override generation."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

DEFAULT_BED_TYPE = "engineering_plate"

BED_TYPES: dict[str, str] = {
    "engineering_plate": "Engineering Plate",
    "textured_plate": "Textured PEI Plate",
    "cool_plate": "Cool Plate",
    "hot_plate": "High Temp Plate",
}

LAYER_HEIGHT_PROFILES: dict[str, str] = {
    "0.16": "0.16mm Optimal @BBL X1C",
    "0.20": "0.20mm Standard @BBL X1C",
    "0.24": "0.24mm Draft @BBL X1C",
}

MATERIAL_PROFILES: dict[str, list[str]] = {
    "PLA": ["Bambu PLA Basic @BBL X1C", "Generic PLA @BBL X1C"],
    "PETG": [
        "Bambu PETG HF @BBL X1C",
        "Bambu PETG Basic @BBL X1C",
        "Generic PETG @BBL X1C",
    ],
    "ABS": ["Bambu ABS @BBL X1C", "Generic ABS @BBL X1C"],
    "ASA": ["Bambu ASA @BBL X1C", "Generic ASA @BBL X1C"],
    "TPU": ["Bambu TPU 95A HF @BBL X1C", "Generic TPU @BBL X1C"],
}

SUPPORTED_SUPPORTS: tuple[str, ...] = ("none", "tree", "normal")
INFILL_PRESETS: tuple[int, ...] = (15, 25, 40)

MACHINE_PROFILE = "Bambu Lab X1 Carbon 0.4 nozzle"
CATEGORIES: tuple[str, ...] = ("machine", "process", "filament")

# Metadata-only keys that should not leak into flattened CLI profile JSONs.
_STRIP_KEYS = frozenset({"inherits", "include", "instantiation"})


def _index_root(root: Path, index: dict[str, dict[str, Path]]) -> None:
    """Populate index from a single profile directory root without overwriting higher-priority entries."""
    for category in CATEGORIES:
        cat_dir = root / category
        if not cat_dir.is_dir():
            continue
        bucket = index[category]
        for json_path in sorted(cat_dir.rglob("*.json")):
            stem = json_path.stem
            bucket.setdefault(stem, json_path)
            try:
                data = json.loads(json_path.read_text(encoding="utf-8"))
            except (OSError, json.JSONDecodeError):
                continue
            name = data.get("name")
            if isinstance(name, str) and name.strip():
                bucket.setdefault(name.strip(), json_path)


def load_profile_index(profile_root: Path) -> dict[str, dict[str, Path]]:
    """Index machine, process, and filament JSON files by name and filename stem.

    Scans `profile_root` first (e.g. `.../resources/profiles/BBL`), then sibling
    profile roots under `profile_root.parent` if present so cross-folder
    inheritance chains resolve cleanly.
    """
    index: dict[str, dict[str, Path]] = {cat: {} for cat in CATEGORIES}
    _index_root(profile_root, index)

    parent = profile_root.parent
    if parent.is_dir() and parent != profile_root:
        for child in sorted(parent.iterdir()):
            if child.is_dir() and child != profile_root:
                _index_root(child, index)

    return index


def _merge_profile_dict(base: dict[str, Any], override: dict[str, Any]) -> dict[str, Any]:
    merged = dict(base)
    for key, value in override.items():
        if key in _STRIP_KEYS:
            continue
        merged[key] = value
    return merged


def _resolve_profile(
    category: str,
    name: str,
    index: dict[str, dict[str, Path]],
    stack: set[tuple[str, str]],
) -> dict[str, Any]:
    bucket = index.get(category)
    if bucket is None:
        raise KeyError(f"Unknown profile category: {category}")

    profile_path = bucket.get(name)
    if profile_path is None:
        raise KeyError(f"Profile '{name}' not found in category '{category}'")

    marker = (category, str(profile_path.resolve()))
    if marker in stack:
        raise ValueError(f"Circular profile inheritance detected for {category}:{name}")
    stack.add(marker)

    try:
        data: dict[str, Any] = json.loads(profile_path.read_text(encoding="utf-8"))
        merged: dict[str, Any] = {}

        # Resolve `inherits` parent chain first so parent defaults apply as the base.
        inherits = data.get("inherits")
        if isinstance(inherits, str) and inherits.strip():
            parent_data = _resolve_profile(category, inherits.strip(), index, stack)
            merged = _merge_profile_dict(merged, parent_data)
        elif isinstance(inherits, list):
            for parent_name in inherits:
                if isinstance(parent_name, str) and parent_name.strip():
                    parent_data = _resolve_profile(category, parent_name.strip(), index, stack)
                    merged = _merge_profile_dict(merged, parent_data)

        # Resolve `include` entries after `inherits` so printer-specific templates
        # (such as X1C machine_start_gcode) override generic parent stubs.
        includes = data.get("include")
        if isinstance(includes, list):
            for inc_name in includes:
                if isinstance(inc_name, str) and inc_name.strip():
                    inc_data = _resolve_profile(category, inc_name.strip(), index, stack)
                    merged = _merge_profile_dict(merged, inc_data)
        elif isinstance(includes, str) and includes.strip():
            inc_data = _resolve_profile(category, includes.strip(), index, stack)
            merged = _merge_profile_dict(merged, inc_data)

        merged = _merge_profile_dict(merged, data)
        # Ensure `name` reflects the resolved child profile.
        merged.setdefault("name", name)
        return merged
    finally:
        stack.discard(marker)


def flatten_profile(
    category: str,
    name: str,
    index: dict[str, dict[str, Path]],
) -> dict[str, Any]:
    """Flatten a profile's full `inherits` and `include` chain into a standalone dict."""
    result = _resolve_profile(category, name, index, set())
    result.pop("inherits", None)
    result.pop("include", None)
    return result


def resolve_material_profile_name(
    material: str,
    index: dict[str, dict[str, Path]],
) -> str:
    """Return the first available OrcaSlicer filament profile name for a material key."""
    key = material.strip().upper()
    candidates = MATERIAL_PROFILES.get(key)
    if not candidates:
        raise ValueError(
            f"Unsupported material '{material}'. Supported: {', '.join(MATERIAL_PROFILES)}"
        )
    filament_bucket = index.get("filament", {})
    for candidate in candidates:
        if candidate in filament_bucket:
            return candidate
    raise KeyError(
        f"No filament profile found for '{key}' (tried: {', '.join(candidates)})"
    )


def build_slice_profiles(
    profile_root: Path,
    work_dir: Path,
    material: str,
    layer_height: str,
    infill_percent: int,
    supports: str,
    bed_type: str = DEFAULT_BED_TYPE,
) -> tuple[Path, Path, Path]:
    """Flatten machine, process, and filament profiles and apply slice overrides."""
    mat_key = material.strip().upper()
    lh_key = layer_height.strip()
    sup_key = supports.strip().lower()
    bed_key = bed_type.strip().lower()

    if mat_key not in MATERIAL_PROFILES:
        raise ValueError(
            f"Unsupported material '{material}'. Supported: {', '.join(MATERIAL_PROFILES)}"
        )
    if lh_key not in LAYER_HEIGHT_PROFILES:
        raise ValueError(
            f"Unsupported layer_height '{layer_height}'. Supported: {', '.join(LAYER_HEIGHT_PROFILES)}"
        )
    if not (0 <= infill_percent <= 100):
        raise ValueError("infill_percent must be between 0 and 100")
    if sup_key not in SUPPORTED_SUPPORTS:
        raise ValueError(
            f"Unsupported supports mode '{supports}'. Supported: {', '.join(SUPPORTED_SUPPORTS)}"
        )
    if bed_key not in BED_TYPES:
        raise ValueError(
            f"Unsupported bed_type '{bed_type}'. Supported: {', '.join(BED_TYPES)}"
        )

    index = load_profile_index(profile_root)

    machine_data = flatten_profile("machine", MACHINE_PROFILE, index)
    process_data = flatten_profile("process", LAYER_HEIGHT_PROFILES[lh_key], index)
    filament_name = resolve_material_profile_name(mat_key, index)
    filament_data = flatten_profile("filament", filament_name, index)

    # Apply requested slicing overrides onto process JSON.
    bed_label = BED_TYPES[bed_key]
    process_data["sparse_infill_density"] = f"{infill_percent}%"
    process_data["curr_bed_type"] = bed_label
    if sup_key == "none":
        process_data["enable_support"] = "0"
    elif sup_key == "tree":
        process_data["enable_support"] = "1"
        process_data["support_type"] = "tree(auto)"
    else:
        process_data["enable_support"] = "1"
        process_data["support_type"] = "normal(auto)"

    # Also keep machine curr_bed_type consistent if present or set explicitly.
    machine_data["curr_bed_type"] = bed_label

    # Ensure key metadata expected by OrcaSlicer CLI.
    machine_data["type"] = machine_data.get("type", "machine")
    process_data["type"] = process_data.get("type", "process")
    filament_data["type"] = filament_data.get("type", "filament")
    for cfg in (machine_data, process_data, filament_data):
        cfg.setdefault("from", "system")

    # Guarantee neither inherits nor include remain anywhere.
    for cfg in (machine_data, process_data, filament_data):
        cfg.pop("inherits", None)
        cfg.pop("include", None)

    work_dir.mkdir(parents=True, exist_ok=True)
    machine_path = (work_dir / "machine.json").resolve()
    process_path = (work_dir / "process.json").resolve()
    filament_path = (work_dir / "filament.json").resolve()

    machine_path.write_text(json.dumps(machine_data, indent=2), encoding="utf-8")
    process_path.write_text(json.dumps(process_data, indent=2), encoding="utf-8")
    filament_path.write_text(json.dumps(filament_data, indent=2), encoding="utf-8")

    return machine_path, process_path, filament_path
