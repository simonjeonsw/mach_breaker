"""
Reusable Stylized Neo-Arcade PBR Material & Spec Loader for Blender + Roblox.

Reads project bounding boxes, studToMeterRatio, budgets, pivots, and forwardAxis
strictly from docs/10_project_blueprints/06_ASSET_HANDOFF.json and PROJECT_MANIFEST.json,
and builds Principled BSDF materials from tools/blender_generators/asset_style_palette.json.
"""
from __future__ import annotations

import json
from pathlib import Path
from typing import Any, Dict, Tuple

try:
    import bpy
except ImportError:
    bpy = None

DEFAULT_PALETTE_PATH = Path(__file__).resolve().parent / "asset_style_palette.json"


def hex_to_linear_rgba(hex_str: str, alpha: float = 1.0) -> Tuple[float, float, float, float]:
    """Convert sRGB hex string (#RRGGBB) to Blender linear RGBA tuple."""
    cleaned = hex_str.strip().lstrip("#")
    if len(cleaned) != 6:
        raise ValueError(f"Expected 6-digit hex color, got: {hex_str}")
    r_srgb = int(cleaned[0:2], 16) / 255.0
    g_srgb = int(cleaned[2:4], 16) / 255.0
    b_srgb = int(cleaned[4:6], 16) / 255.0

    def _to_linear(c: float) -> float:
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

    return (_to_linear(r_srgb), _to_linear(g_srgb), _to_linear(b_srgb), alpha)


def load_json_file(path: Path) -> Dict[str, Any]:
    return json.loads(Path(path).read_text(encoding="utf-8"))


def load_project_specs(
    handoff_path: Path,
    manifest_path: Path | None = None,
    palette_path: Path = DEFAULT_PALETTE_PATH,
) -> Dict[str, Any]:
    """Load single-source-of-truth handoff, manifest, and palette JSON configs."""
    handoff = load_json_file(handoff_path)
    manifest = load_json_file(manifest_path) if manifest_path and Path(manifest_path).exists() else {}
    palette = load_json_file(palette_path)

    handoff_ratio = float(handoff.get("studToMeterRatio", 0.28))
    manifest_ratio = float(manifest.get("scaleAndBudgets", {}).get("studToMeterRatio", handoff_ratio))
    if abs(handoff_ratio - manifest_ratio) > 1e-6:
        raise ValueError(
            f"studToMeterRatio mismatch: handoff={handoff_ratio} vs manifest={manifest_ratio}"
        )

    models_by_key = {m["logicalKey"]: m for m in handoff.get("models", [])}
    return {
        "handoff": handoff,
        "manifest": manifest,
        "palette": palette,
        "studToMeterRatio": handoff_ratio,
        "modelsByKey": models_by_key,
    }


def get_asset_target_meters(specs: Dict[str, Any], asset_key: str) -> Tuple[float, float, float]:
    """Return Blender (X, Y, Z) target size in meters for logicalKey.

    Roblox (X_width, Y_height, Z_depth) maps to Blender (X_width, Y_depth, Z_height).
    """
    model = specs["modelsByKey"][asset_key]
    bbox = model["boundingBoxStuds"]
    ratio = float(specs["studToMeterRatio"])
    return (
        float(bbox["x"]) * ratio,
        float(bbox["z"]) * ratio,
        float(bbox["y"]) * ratio,
    )


def _find_node_by_type(node_tree: Any, node_type: str) -> Any:
    return next((n for n in node_tree.nodes if n.type == node_type), None)


def _ensure_node_tree(mat: Any) -> Any:
    if getattr(mat, "node_tree", None) is None and hasattr(mat, "use_nodes"):
        mat.use_nodes = True
    return mat.node_tree


def create_stylized_material(
    name: str,
    preset: Dict[str, Any],
    palette_hex: Dict[str, str],
    vertex_color_layer: str = "Col",
    enable_viewport_ao: bool = False,
) -> Any:
    """Create or update a clean Stylized Neo-Arcade Principled BSDF material.

    Uses Vertex Color ('Col') multiplied with Base Color so subtle stylized
    top-down gradient & crevice AO shading survives glTF 2.0 export/import cleanly.
    """
    if bpy is None:
        raise RuntimeError("create_stylized_material requires Blender bpy runtime")

    mat = bpy.data.materials.get(name)
    if mat is None:
        mat = bpy.data.materials.new(name=name)

    nt = _ensure_node_tree(mat)
    nt.nodes.clear()

    out_node = nt.nodes.new("ShaderNodeOutputMaterial")
    out_node.location = (520, 0)

    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (180, 0)
    nt.links.new(bsdf.outputs["BSDF"], out_node.inputs["Surface"])

    rgba = hex_to_linear_rgba(palette_hex[preset["colorKey"]])
    mat.diffuse_color = rgba

    bsdf.inputs["Metallic"].default_value = float(preset.get("metallic", 0.0))
    bsdf.inputs["Roughness"].default_value = float(preset.get("roughness", 0.5))
    if "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = float(preset.get("coatWeight", 0.0))
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.52

    emission_strength = float(preset.get("emissionStrength", 0.0))
    if emission_strength > 0.0:
        bsdf.inputs["Base Color"].default_value = rgba
        if "Emission Color" in bsdf.inputs:
            bsdf.inputs["Emission Color"].default_value = rgba
        if "Emission Strength" in bsdf.inputs:
            bsdf.inputs["Emission Strength"].default_value = emission_strength
    elif preset.get("useVertexShading", True):
        vc_node = nt.nodes.new("ShaderNodeVertexColor")
        vc_node.layer_name = vertex_color_layer
        vc_node.location = (-360, 120)

        mix_node = nt.nodes.new("ShaderNodeMix")
        mix_node.data_type = "RGBA"
        mix_node.blend_type = "MULTIPLY"
        mix_node.location = (-80, 140)
        mix_node.inputs["Factor"].default_value = 1.0
        mix_node.inputs["A"].default_value = rgba
        nt.links.new(vc_node.outputs["Color"], mix_node.inputs["B"])

        if enable_viewport_ao:
            ao_node = nt.nodes.new("ShaderNodeAmbientOcclusion")
            ao_node.samples = 8
            ao_node.inputs["Distance"].default_value = 0.25
            ao_node.location = (-360, -100)
            ao_mix = nt.nodes.new("ShaderNodeMix")
            ao_mix.data_type = "RGBA"
            ao_mix.blend_type = "MULTIPLY"
            ao_mix.location = (40, 140)
            ao_mix.inputs["Factor"].default_value = 0.16
            nt.links.new(mix_node.outputs["Result"], ao_mix.inputs["A"])
            nt.links.new(ao_node.outputs["AO"], ao_mix.inputs["B"])
            nt.links.new(ao_mix.outputs["Result"], bsdf.inputs["Base Color"])
        else:
            nt.links.new(mix_node.outputs["Result"], bsdf.inputs["Base Color"])
    else:
        bsdf.inputs["Base Color"].default_value = rgba

    return mat


def build_palette_library(
    specs: Dict[str, Any],
    enable_viewport_ao: bool = False,
) -> Dict[str, Any]:
    """Instantiate all shared Stylized Neo-Arcade materials in the active Blender scene."""
    palette = specs["palette"]
    palette_hex = palette["paletteHex"]
    presets = palette["materialPresets"]
    mats: Dict[str, Any] = {}
    for mat_name, preset in presets.items():
        mats[mat_name] = create_stylized_material(
            name=mat_name,
            preset=preset,
            palette_hex=palette_hex,
            enable_viewport_ao=enable_viewport_ao,
        )
    return mats


def create_kinetic_core_material(
    specs: Dict[str, Any],
    preset_name: str,
) -> Any:
    """Create the dedicated 'KineticCore' emissive material for dynamic runtime tinting."""
    palette = specs["palette"]
    preset = palette["materialPresets"][preset_name]
    return create_stylized_material(
        name="KineticCore",
        preset=preset,
        palette_hex=palette["paletteHex"],
        enable_viewport_ao=False,
    )
