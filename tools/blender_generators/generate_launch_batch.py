#!/usr/bin/env python3
"""
Launch Production 3D Asset Batch Generator & Normalizer Orchestrator.

Reads docs/10_project_blueprints/06_ASSET_HANDOFF.json and PROJECT_MANIFEST.json
as Single Source of Truth, generates all 8 launch raw .glb models into
assets_raw/raw_3d/, and runs tools/blender_normalize_roblox.py on every asset
to produce normalized Roblox-ready exports in assets_raw/3d_exports/ +
32 EEVEE turntable preview PNGs in assets_raw/previews/.

Usage:
  1) Generate + Normalize full launch batch (run from standard Python or Blender):
     python tools/blender_generators/generate_launch_batch.py \
       --blender "C:\\Program Files\\Blender Foundation\\Blender 5.3\\blender.exe"

  2) Inside Blender directly (generates a single raw .glb asset):
     blender --background --python tools/blender_generators/generate_launch_batch.py -- \
       --generate-only --asset-key char_vanguard_r15
"""
from __future__ import annotations

import argparse
import json
import math
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any, Dict, List

# Allow direct script execution (`blender --background --python tools/blender_generators/generate_launch_batch.py`)
REPO_ROOT = Path(__file__).resolve().parents[2]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

try:
    import bpy
except ImportError:
    bpy = None

from tools.blender_generators.mesh_kit_primitives import (
    StylizedMeshBuilder,
    fit_objects_to_target_bounds,
    verify_manifold_clean,
)
from tools.blender_generators.r15_modular_builder import build_r15_archetype
from tools.blender_generators.style_palette_lib import (
    build_palette_library,
    get_asset_target_meters,
    load_project_specs,
)
from tools.blender_generators.texture_baker import bake_asset_albedo_texture

LAUNCH_ASSET_KEYS: List[str] = [
    "char_vanguard_r15",
    "char_zephyr_r15",
    "char_colossus_r15",
    "prop_maglev_express_head",
    "prop_starting_block",
    "prop_finish_gate_arch",
    "arena_sprint_track_segment",
    "prop_stadium_bleacher_kit",
    "prop_overdrive_sonic_cone_vfx",
]


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def build_maglev_express_head(specs: Dict[str, Any], asset_key: str) -> List[object]:
    """Sleek streamlined orbital bullet-train nose car facing -Y."""
    tx, ty, tz = get_asset_target_meters(specs, asset_key)
    mats = build_palette_library(specs)
    shade = specs["palette"]["shadingDefaults"]
    ps = specs["palette"]["propSpecs"][asset_key]

    b = StylizedMeshBuilder(asset_key)

    hw = tx * 0.50
    hy = ty * 0.50
    skirt_h = tz * ps["skirtHeightRatio"]

    # 1. Streamlined aerodynamic fuselage loft from sharp tapered nose (-Y) to full body (+Y)
    # Stations: (y_frac in [-1, 1], width_scale, bottom_z, top_z, roof_taper)
    stations_def = [
        (-1.00, 0.14, skirt_h * 0.42, skirt_h * 0.84, 0.65),
        (-0.92, 0.46, skirt_h * 0.34, tz * 0.40, 0.72),
        (-0.78, 0.76, skirt_h * 0.30, tz * 0.64, 0.76),
        (-0.60, 0.94, skirt_h * 0.28, tz * 0.84, 0.78),
        (-0.36, 1.00, skirt_h * 0.28, tz * 0.95, 0.80),
        (0.00, 1.00, skirt_h * 0.28, tz * 0.96, 0.80),
        (0.55, 1.00, skirt_h * 0.28, tz * 0.96, 0.80),
        (0.96, 1.00, skirt_h * 0.28, tz * 0.95, 0.80),
        (1.00, 0.94, skirt_h * 0.34, tz * 0.91, 0.78),
    ]

    hull_rings = []
    for y_f, ws, zb, zt, rt in stations_def:
        y = y_f * hy
        w = hw * ws
        zh = zt - zb
        # 10-point sleek octagonal/aerodynamic bullet-train cross section
        ring = [
            (-w * 0.82, y, zb),
            (w * 0.82, y, zb),
            (w * 1.00, y, zb + zh * 0.24),
            (w * 0.98, y, zb + zh * 0.64),
            (w * rt * 0.82, y, zb + zh * 0.92),
            (w * rt * 0.38, y, zt),
            (-w * rt * 0.38, y, zt),
            (-w * rt * 0.82, y, zb + zh * 0.92),
            (-w * 0.98, y, zb + zh * 0.64),
            (-w * 1.00, y, zb + zh * 0.24),
        ]
        hull_rings.append(ring)
    b.add_loft_solid(hull_rings, mat=mats["OrbitalWhite"], smooth=True)

    # 2. Dark Slate lower magnetic levitation bogie skirt planted cleanly on Z = 0
    skirt_rings = [
        (-0.88, 0.42, 0.0, skirt_h * 0.75),
        (-0.72, 0.78, 0.0, skirt_h * 0.95),
        (-0.40, 0.92, 0.0, skirt_h * 1.05),
        (0.94, 0.92, 0.0, skirt_h * 1.05),
        (0.98, 0.84, 0.04, skirt_h * 0.92),
    ]
    s_rings = []
    for y_f, ws, zb, zt in skirt_rings:
        y = y_f * hy
        w = hw * ws
        s_rings.append([
            (-w * 0.80, y, zb),
            (w * 0.80, y, zb),
            (w * 0.96, y, zb + (zt - zb) * 0.55),
            (w * 0.88, y, zt),
            (-w * 0.88, y, zt),
            (-w * 0.96, y, zb + (zt - zb) * 0.55),
        ])
    b.add_loft_solid(s_rings, mat=mats["DarkSlate"], smooth=False)

    # 3. Wraparound dark glossy Cockpit Canopy Glass sloped seamlessly on nose (-Y)
    cockpit_rings = []
    cockpit_stations = [
        (-0.84, 0.62, tz * 0.44, tz * 0.56),
        (-0.74, 0.80, tz * 0.53, tz * 0.70),
        (-0.60, 0.94, tz * 0.60, tz * 0.82),
        (-0.44, 0.99, tz * 0.64, tz * 0.88),
        (-0.30, 1.00, tz * 0.64, tz * 0.89),
    ]
    for y_f, ws, zb, zt in cockpit_stations:
        y = y_f * hy
        w = hw * ws * 1.01
        cockpit_rings.append([
            (-w * 0.98, y, zb),
            (w * 0.98, y, zb),
            (w * 0.80, y, zt),
            (-w * 0.80, y, zt),
        ])
    b.add_loft_solid(cockpit_rings, mat=mats["CockpitGlass"], smooth=True)

    # Passenger side panoramic dark window strip (mirrored L/R)
    b.add_beveled_box(
        size=(0.14, ty * 0.58, tz * 0.19),
        center=(hw * 0.96, hy * 0.34, tz * 0.68),
        bevel=0.03,
        mat=mats["CockpitGlass"],
        mirror_x=True,
    )

    # 4. Glowing Cobalt & Cyan dual side magnetic rail stripes (mirrored L/R)
    stripe_z = tz * ps["railStripeHeightRatio"]
    b.add_beveled_box(
        size=(0.14, ty * 0.82, tz * 0.085),
        center=(hw * 0.98, hy * 0.08, stripe_z + tz * 0.06),
        bevel=0.02,
        mat=mats["PrimaryCobalt"],
        mirror_x=True,
    )
    b.add_beveled_box(
        size=(0.15, ty * 0.78, tz * 0.048),
        center=(hw * 0.99, hy * 0.06, stripe_z - tz * 0.025),
        bevel=0.015,
        mat=mats["EmissiveCyan"],
        mirror_x=True,
    )
    # Sleek wrapped Nose Headlight Bar + dark aero chin intake (-Y)
    b.add_beveled_box(
        size=(tx * 0.44, 0.44, tz * 0.075),
        center=(0.0, -hy * 0.91, tz * 0.25),
        rot_deg=(-18.0, 0.0, 0.0),
        bevel=0.02,
        mat=mats["DarkSlate"],
    )
    b.add_beveled_box(
        size=(tx * 0.36, 0.46, tz * 0.045),
        center=(0.0, -hy * 0.92, tz * 0.26),
        rot_deg=(-18.0, 0.0, 0.0),
        bevel=0.012,
        mat=mats["EmissiveCyan"],
    )

    # 5. Roof aerodynamic fin & Solar Gold / Cobalt kinetic crest
    b.add_beveled_box(
        size=(tx * 0.24, ty * 0.64, tz * 0.065),
        center=(0.0, hy * 0.24, tz * 0.968),
        bevel=0.025,
        mat=mats["PrimaryCobalt"],
    )
    b.add_beveled_box(
        size=(tx * 0.09, ty * 0.56, tz * 0.045),
        center=(0.0, hy * 0.26, tz * 0.995),
        bevel=0.015,
        mat=mats["SolarGold"],
    )

    # Rear inter-car coupler bulkhead (+Y)
    b.add_beveled_box(
        size=(tx * 0.62, 0.26, tz * 0.56),
        center=(0.0, hy * 0.98, tz * 0.54),
        bevel=0.03,
        mat=mats["CharcoalAlloy"],
    )

    obj = b.build_object(
        auto_smooth_deg=shade["autoSmoothAngleDeg"],
        grad_bottom=shade["vertexGradientBottom"],
        grad_top=shade["vertexGradientTop"],
        crevice_strength=shade["creviceAoStrength"],
    )
    pivot_rule = specs["modelsByKey"][asset_key].get("pivotRule", "bottom_center")
    fit_objects_to_target_bounds([obj], (tx, ty, tz), pivot_rule=pivot_rule, per_axis_exact=True)
    nm = verify_manifold_clean([obj])
    if nm != 0:
        raise RuntimeError(f"{asset_key} has {nm} non-manifold edges")
    return [obj]


def build_starting_block(specs: Dict[str, Any], asset_key: str) -> List[object]:
    """Futuristic twin angled sprint footplates + central Dark Slate track spine + Cyan grip trim."""
    tx, ty, tz = get_asset_target_meters(specs, asset_key)
    mats = build_palette_library(specs)
    shade = specs["palette"]["shadingDefaults"]
    ps = specs["palette"]["propSpecs"][asset_key]

    b = StylizedMeshBuilder(asset_key)

    spine_w = tx * ps["spineWidthRatio"]
    spine_h = tz * ps["spineHeightRatio"]
    pedal_ang = ps["pedalAngleDeg"]
    pedal_w = tx * ps["pedalWidthRatio"]

    # 1. Central Dark Slate chamfered adjustment track spine planted on Z=0
    b.add_beveled_box(
        size=(spine_w, ty * 0.96, spine_h),
        center=(0.0, 0.0, spine_h * 0.5),
        bevel=0.014,
        mat=mats["DarkSlate"],
    )
    # Front (-Y) and rear (+Y) low-profile anchor plates
    b.add_beveled_box(
        size=(tx * 0.54, ty * 0.14, spine_h * 0.46),
        center=(0.0, -ty * 0.43, spine_h * 0.23),
        bevel=0.010,
        mat=mats["CharcoalAlloy"],
    )
    b.add_beveled_box(
        size=(tx * 0.46, ty * 0.14, spine_h * 0.46),
        center=(0.0, ty * 0.43, spine_h * 0.23),
        bevel=0.010,
        mat=mats["CharcoalAlloy"],
    )
    # Machined top rail ribs along spine
    for i in range(6):
        ry = -ty * 0.34 + i * (ty * 0.68 / 5.0)
        b.add_beveled_box(
            size=(spine_w * 0.72, 0.028, 0.018),
            center=(0.0, ry, spine_h + 0.008),
            bevel=0.004,
            mat=mats["TitaniumAlloy"],
        )

    # 2. Twin staggered athletic sprint footplates (left slightly forward, right slightly aft — classic sprint stance!)
    # Both angled so runner pushes off toward -Y (pedals face -Y upward)
    pedal_configs = [
        (-tx * 0.33, -ty * 0.14),  # Front-left pedal
        (tx * 0.33, ty * 0.16),    # Rear-right pedal
    ]
    for px, py in pedal_configs:
        # Lateral mounting carriage bracket connecting pedal to central spine
        b.add_beveled_box(
            size=(abs(px) * 1.15, ty * 0.22, spine_h * 0.65),
            center=(px * 0.55, py + 0.03, spine_h * 0.36),
            bevel=0.008,
            mat=mats["CharcoalAlloy"],
        )
        # Rear support strut behind angled footplate
        b.add_beveled_box(
            size=(pedal_w * 0.62, 0.055, tz * 0.62),
            center=(px, py + 0.075, tz * 0.36),
            rot_deg=(24.0, 0.0, 0.0),
            bevel=0.008,
            mat=mats["DarkSlate"],
        )
        # Main Orbital White angled sprint footplate facing -Y
        b.add_beveled_box(
            size=(pedal_w, 0.052, tz * 0.88),
            center=(px, py, tz * 0.54),
            rot_deg=(-pedal_ang, 0.0, 0.0),
            bevel=0.012,
            mat=mats["OrbitalWhite"],
        )
        # High-contrast Primary Cobalt frame collar
        b.add_beveled_box(
            size=(pedal_w * 0.86, 0.026, tz * 0.74),
            center=(px, py - 0.024, tz * 0.56),
            rot_deg=(-pedal_ang, 0.0, 0.0),
            bevel=0.006,
            mat=mats["PrimaryCobalt"],
        )
        # Glowing Electric Cyan high-grip traction strips on pedal face (-Y)
        for strip_i in (-1, 0, 1):
            b.add_beveled_box(
                size=(pedal_w * 0.72, 0.022, tz * 0.11),
                center=(px, py - 0.036 + strip_i * 0.046, tz * 0.55 + strip_i * 0.052),
                rot_deg=(-pedal_ang, 0.0, 0.0),
                bevel=0.004,
                mat=mats["EmissiveCyan"],
            )

    # Rear ready-status Cyan LED bar (+Y) & front launch cue (-Y)
    b.add_beveled_box(
        size=(spine_w * 0.78, 0.028, spine_h * 0.34),
        center=(0.0, -ty * 0.49, spine_h * 0.58),
        bevel=0.004,
        mat=mats["EmissiveCyan"],
    )

    obj = b.build_object(
        auto_smooth_deg=shade["autoSmoothAngleDeg"],
        grad_bottom=shade["vertexGradientBottom"],
        grad_top=shade["vertexGradientTop"],
        crevice_strength=shade["creviceAoStrength"],
    )
    pivot_rule = specs["modelsByKey"][asset_key].get("pivotRule", "bottom_center")
    fit_objects_to_target_bounds([obj], (tx, ty, tz), pivot_rule=pivot_rule, per_axis_exact=True)
    nm = verify_manifold_clean([obj])
    if nm != 0:
        raise RuntimeError(f"{asset_key} has {nm} non-manifold edges")
    return [obj]


def build_finish_gate_arch(specs: Dict[str, Any], asset_key: str) -> List[object]:
    """Monumental HOLLOW Solar Gold & Dark Slate chamfered orbital arch with unobstructed 8-lane opening."""
    tx, ty, tz = get_asset_target_meters(specs, asset_key)
    mats = build_palette_library(specs)
    shade = specs["palette"]["shadingDefaults"]
    ps = specs["palette"]["propSpecs"][asset_key]

    b = StylizedMeshBuilder(asset_key)

    hw = tx * 0.50
    pw_base = tx * ps["pillarBaseWidthRatio"]
    pw_top = tx * ps["pillarTopWidthRatio"]
    clear_h = tz * ps["openingClearanceHeightRatio"]
    header_h = tz * ps["headerHeightRatio"]

    # 1. Left & Right Flared Orbital Support Pylons (true hollow opening between them!)
    # Loft each pylon along Z for crisp tapered chamfered silhouette
    pylon_rings = [
        (0.00, hw - pw_base * 0.50, pw_base * 0.50, ty * 0.48),
        (tz * 0.14, hw - pw_base * 0.48, pw_base * 0.46, ty * 0.44),
        (clear_h * 0.92, hw - pw_top * 0.56, pw_top * 0.44, ty * 0.38),
        (tz * 0.96, hw - pw_top * 0.62, pw_top * 0.46, ty * 0.40),
    ]
    rings_3d = []
    for z_val, cx, rx, ry in pylon_rings:
        rings_3d.append([
            (cx - rx, -ry * 0.82, z_val),
            (cx + rx, -ry * 0.82, z_val),
            (cx + rx * 1.05, 0.0, z_val),
            (cx + rx, ry * 0.82, z_val),
            (cx - rx, ry * 0.82, z_val),
            (cx - rx * 1.05, 0.0, z_val),
        ])
    b.add_loft_solid(rings_3d, mat=mats["DarkSlate"], smooth=False, mirror_x=True)

    # Heavy beveled Orbital White anchor plinths at pylon bases
    b.add_beveled_box(
        size=(pw_base * 1.12, ty * 0.98, tz * 0.13),
        center=(hw - pw_base * 0.52, 0.0, tz * 0.065),
        bevel=0.08,
        mat=mats["OrbitalWhite"],
        mirror_x=True,
    )
    # Outer Solar Gold structural buttress fin plates along pylons
    b.add_beveled_box(
        size=(pw_top * 0.34, ty * 0.64, clear_h * 0.80),
        center=(hw - pw_top * 0.24, 0.0, tz * 0.52),
        rot_deg=(0.0, -2.0, 0.0),
        bevel=0.06,
        mat=mats["SolarGold"],
        mirror_x=True,
    )
    # Diagonal haunch gussets cleanly bracing upper arch inner corners (keeps 8-lane opening wide open!)
    b.add_beveled_box(
        size=(pw_top * 1.15, ty * 0.68, header_h * 0.42),
        center=(hw - pw_top * 1.12, 0.0, clear_h - header_h * 0.14),
        rot_deg=(0.0, 42.0, 0.0),
        bevel=0.05,
        mat=mats["SolarGold"],
        mirror_x=True,
    )

    # 2. Monumental Chamfered Solar Gold & Dark Slate Overhead Span Header
    inner_span = tx - pw_top * 1.4
    b.add_beveled_box(
        size=(inner_span, ty * 0.82, header_h * 0.84),
        center=(0.0, 0.0, clear_h + header_h * 0.42),
        bevel=0.10,
        mat=mats["DarkSlate"],
    )
    # Signature Solar Gold orbital crown shell wrapping front (-Y), top, and back (+Y)
    b.add_beveled_box(
        size=(tx * 0.96, ty * 0.92, header_h * 0.58),
        center=(0.0, 0.0, clear_h + header_h * 0.66),
        bevel=0.10,
        mat=mats["SolarGold"],
    )
    # Central raised finish-line trophy crest / scoreboard visor facing -Y
    b.add_beveled_box(
        size=(tx * 0.36, ty * 0.98, header_h * 0.98),
        center=(0.0, -ty * 0.04, clear_h + header_h * 0.56),
        bevel=0.09,
        mat=mats["OrbitalWhite"],
    )
    b.add_beveled_box(
        size=(tx * 0.30, 0.16, header_h * 0.54),
        center=(0.0, -ty * 0.50, clear_h + header_h * 0.54),
        bevel=0.03,
        mat=mats["DarkSlate"],
    )
    b.add_beveled_box(
        size=(tx * 0.24, 0.10, header_h * 0.22),
        center=(0.0, -ty * 0.56, clear_h + header_h * 0.54),
        bevel=0.02,
        mat=mats["EmissiveGold"],
    )

    # 3. Continuous Glowing Inner Speed Rib lining the inside of the hollow archway
    # Top horizontal inner speed rib
    b.add_beveled_box(
        size=(tx - pw_base * 1.88, ty * 0.30, 0.24),
        center=(0.0, 0.0, clear_h - 0.04),
        bevel=0.04,
        mat=mats["EmissiveCyan"],
    )
    # Vertical inner pylon speed ribs (mirrored L/R)
    b.add_beveled_box(
        size=(0.24, ty * 0.30, clear_h * 0.86),
        center=(hw - pw_base * 0.96, 0.0, clear_h * 0.48),
        bevel=0.04,
        mat=mats["EmissiveGold"],
        mirror_x=True,
    )
    # Overhead 8-lane beacon pods facing -Y along the front fascia
    lane_span = tx - pw_base * 2.2
    for lane_i in range(8):
        lx = -lane_span * 0.5 + (lane_i + 0.5) * (lane_span / 8.0)
        b.add_beveled_box(
            size=(0.52, 0.22, 0.26),
            center=(lx, -ty * 0.47, clear_h + header_h * 0.18),
            bevel=0.03,
            mat=mats["EmissiveCyan"] if lane_i % 2 == 0 else mats["EmissiveGold"],
        )

    obj = b.build_object(
        auto_smooth_deg=shade["autoSmoothAngleDeg"],
        grad_bottom=shade["vertexGradientBottom"],
        grad_top=shade["vertexGradientTop"],
        crevice_strength=shade["creviceAoStrength"],
    )
    pivot_rule = specs["modelsByKey"][asset_key].get("pivotRule", "bottom_center")
    fit_objects_to_target_bounds([obj], (tx, ty, tz), pivot_rule=pivot_rule, per_axis_exact=True)
    nm = verify_manifold_clean([obj])
    if nm != 0:
        raise RuntimeError(f"{asset_key} has {nm} non-manifold edges")
    return [obj]


def build_sprint_track_segment(specs: Dict[str, Any], asset_key: str) -> List[object]:
    """Modular tileable 8-lane Terracotta track deck with inlaid white lane dividers & sleek curbing."""
    tx, ty, tz = get_asset_target_meters(specs, asset_key)
    mats = build_palette_library(specs)
    shade = specs["palette"]["shadingDefaults"]
    ps = specs["palette"]["propSpecs"][asset_key]

    b = StylizedMeshBuilder(asset_key)

    lane_count = int(ps["laneCount"])
    curb_w = tx * ps["curbWidthRatio"]
    deck_base_h = tz * ps["deckBaseHeightRatio"]
    lane_line_w = ps["laneLineWidthMeters"]

    track_surface_w = tx - curb_w * 2.0
    surface_top_z = tz * 0.86

    # 1. Solid Dark Slate orbital structural sub-deck (seamless -Y to +Y tiling)
    b.add_beveled_box(
        size=(tx, ty, deck_base_h),
        center=(0.0, 0.0, deck_base_h * 0.5),
        bevel=0.0,
        mat=mats["DarkSlate"],
    )
    # 2. Raised Terracotta athletic elastomer running surface
    elastomer_h = surface_top_z - deck_base_h + 0.04
    b.add_beveled_box(
        size=(track_surface_w, ty, elastomer_h),
        center=(0.0, 0.0, surface_top_z - elastomer_h * 0.5),
        bevel=0.0,
        mat=mats["TrackTerracotta"],
    )
    # Subtle alternating darker terracotta center lane accent strips (zero Z-fighting — flush raised 0.008m)
    lane_w = track_surface_w / float(lane_count)
    for lane_i in range(lane_count):
        if lane_i % 2 == 1:
            lx = -track_surface_w * 0.5 + (lane_i + 0.5) * lane_w
            b.add_beveled_box(
                size=(lane_w - lane_line_w * 1.4, ty, 0.014),
                center=(lx, 0.0, surface_top_z + 0.005),
                bevel=0.0,
                mat=mats["TrackTerracottaTrim"],
            )

    # 3. 9 crisp inlaid Orbital White lane divider strips (8 equal sprint lanes)
    for div_i in range(lane_count + 1):
        dx = -track_surface_w * 0.5 + div_i * lane_w
        b.add_beveled_box(
            size=(lane_line_w, ty, 0.022),
            center=(dx, 0.0, surface_top_z + 0.009),
            bevel=0.004,
            mat=mats["OrbitalWhite"],
        )

    # Rhythmic white transverse meter tick bars near outer edges (helps speed sensation)
    for seg_i in range(4):
        sy = -ty * 0.375 + seg_i * (ty * 0.25)
        b.add_beveled_box(
            size=(0.32, 0.14, 0.024),
            center=(track_surface_w * 0.5 - 0.24, sy, surface_top_z + 0.010),
            bevel=0.004,
            mat=mats["OrbitalWhite"],
            mirror_x=True,
        )

    # 4. Sleek metallic side curbing rails + Cobalt/Cyan kinetic guide strips (mirrored L/R)
    curb_cx = tx * 0.5 - curb_w * 0.5
    b.add_beveled_box(
        size=(curb_w * 0.96, ty, tz * 0.44),
        center=(curb_cx, 0.0, tz * 0.78),
        bevel=0.035,
        mat=mats["OrbitalWhite"],
        mirror_x=True,
    )
    b.add_beveled_box(
        size=(curb_w * 0.42, ty, tz * 0.22),
        center=(curb_cx - curb_w * 0.26, 0.0, tz * 0.89),
        bevel=0.018,
        mat=mats["PrimaryCobalt"],
        mirror_x=True,
    )
    # Recessed glowing Cyan magnetic curb runner strip facing inward toward runners
    b.add_beveled_box(
        size=(0.14, ty, tz * 0.16),
        center=(curb_cx - curb_w * 0.46, 0.0, surface_top_z + tz * 0.09),
        bevel=0.015,
        mat=mats["EmissiveCyan"],
        mirror_x=True,
    )
    # Metallic clamping brackets spaced rhythmically along outer curbs
    for post_i in range(4):
        py = -ty * 0.375 + post_i * (ty * 0.25)
        b.add_beveled_box(
            size=(curb_w * 0.98, 0.42, tz * 0.50),
            center=(curb_cx, py, tz * 0.75),
            bevel=0.025,
            mat=mats["TitaniumAlloy"],
            mirror_x=True,
        )

    obj = b.build_object(
        auto_smooth_deg=shade["autoSmoothAngleDeg"],
        grad_bottom=shade["vertexGradientBottom"],
        grad_top=shade["vertexGradientTop"],
        crevice_strength=shade["creviceAoStrength"],
    )
    pivot_rule = specs["modelsByKey"][asset_key].get("pivotRule", "bottom_center")
    fit_objects_to_target_bounds([obj], (tx, ty, tz), pivot_rule=pivot_rule, per_axis_exact=True)
    nm = verify_manifold_clean([obj])
    if nm != 0:
        raise RuntimeError(f"{asset_key} has {nm} non-manifold edges")
    return [obj]


def build_stadium_bleacher_kit(specs: Dict[str, Any], asset_key: str) -> List[object]:
    """Modular tiered Orbital White stadium seating section facing -Y with Cobalt trim, railings & angled canopy ribs."""
    tx, ty, tz = get_asset_target_meters(specs, asset_key)
    mats = build_palette_library(specs)
    shade = specs["palette"]["shadingDefaults"]
    ps = specs["palette"]["propSpecs"][asset_key]

    b = StylizedMeshBuilder(asset_key)

    tier_count = int(ps["tierCount"])
    rib_count = int(ps["canopyRibCount"])
    aisle_w = tx * ps["aisleWidthRatio"]

    hy = ty * 0.50
    front_wall_h = tz * 0.18
    seating_top_z = tz * 0.62
    tier_depth = (ty * 0.76) / float(tier_count)
    tier_rise = (seating_top_z - front_wall_h) / float(tier_count)

    # 1. Structural Dark Slate base plinth & front stadium fascia wall facing -Y
    b.add_beveled_box(
        size=(tx, ty * 0.92, front_wall_h),
        center=(0.0, hy * 0.04, front_wall_h * 0.5),
        bevel=0.05,
        mat=mats["DarkSlate"],
    )
    # Front Orbital White sponsor/banner fascia trim + glowing Cobalt speed stripe facing -Y
    b.add_beveled_box(
        size=(tx * 0.99, 0.24, front_wall_h * 0.72),
        center=(0.0, -hy * 0.88, front_wall_h * 0.56),
        bevel=0.04,
        mat=mats["OrbitalWhite"],
    )
    b.add_beveled_box(
        size=(tx * 0.96, 0.12, front_wall_h * 0.24),
        center=(0.0, -hy * 0.94, front_wall_h * 0.56),
        bevel=0.02,
        mat=mats["EmissiveCobalt"],
    )

    # 2. Ascending 6-Tier Orbital White Seating Decks with Cobalt Bench Strips & Central Aisle Stairs
    side_sec_w = (tx - aisle_w) * 0.5
    for t_i in range(tier_count):
        y_center = -hy * 0.74 + (t_i + 0.5) * tier_depth
        z_top = front_wall_h + (t_i + 1) * tier_rise
        deck_h = z_top - front_wall_h * 0.45

        # Solid stepped concrete/ceramic Orbital White seating tier (full width)
        b.add_beveled_box(
            size=(tx, tier_depth * 1.04, deck_h),
            center=(0.0, y_center, front_wall_h * 0.45 + deck_h * 0.5),
            bevel=0.04,
            mat=mats["OrbitalWhite"],
        )
        # Cobalt stylized bench seating strips (left & right of central aisle)
        b.add_beveled_box(
            size=(side_sec_w * 0.92, tier_depth * 0.54, 0.18),
            center=(aisle_w * 0.5 + side_sec_w * 0.5, y_center + tier_depth * 0.08, z_top + 0.09),
            bevel=0.03,
            mat=mats["PrimaryCobalt"],
            mirror_x=True,
        )
        # Central dark slate non-slip aisle tread
        b.add_beveled_box(
            size=(aisle_w * 0.88, tier_depth * 0.86, 0.08),
            center=(0.0, y_center, z_top + 0.04),
            bevel=0.015,
            mat=mats["DarkSlate"],
        )

    # Rear enclosing back-wall behind top tier (+Y)
    b.add_beveled_box(
        size=(tx, 0.48, seating_top_z + 0.55),
        center=(0.0, hy * 0.86, (seating_top_z + 0.55) * 0.5),
        bevel=0.05,
        mat=mats["DarkSlate"],
    )

    # 3. Front Spectator Safety Railings along -Y edge
    rail_h = tz * ps["railingHeightRatio"]
    rail_y = -hy * 0.88
    rail_base_z = front_wall_h
    # Top glowing/titanium safety rail bar
    b.add_beveled_box(
        size=(tx * 0.98, 0.10, 0.10),
        center=(0.0, rail_y, rail_base_z + rail_h),
        bevel=0.02,
        mat=mats["TitaniumAlloy"],
    )
    b.add_beveled_box(
        size=(tx * 0.98, 0.07, 0.07),
        center=(0.0, rail_y, rail_base_z + rail_h * 0.52),
        bevel=0.015,
        mat=mats["PrimaryCobalt"],
    )
    for post_i in range(9):
        px = -tx * 0.47 + post_i * (tx * 0.94 / 8.0)
        b.add_beveled_box(
            size=(0.10, 0.10, rail_h),
            center=(px, rail_y, rail_base_z + rail_h * 0.5),
            bevel=0.02,
            mat=mats["DarkSlate"],
        )

    # 4. Sweeping Cantilevered Overhead Angled Canopy Ribs + Orbital White Roof Deck
    for r_i in range(rib_count):
        rx = -tx * 0.44 + r_i * (tx * 0.88 / float(max(rib_count - 1, 1)))
        # Rear vertical structural support column (+Y)
        b.add_beveled_box(
            size=(0.44, 0.62, tz * 0.88),
            center=(rx, hy * 0.84, tz * 0.44),
            bevel=0.05,
            mat=mats["DarkSlate"],
        )
        # Forward-angled cantilevered aerodynamic canopy rib arching toward -Y
        b.add_beveled_box(
            size=(0.36, ty * 0.86, 0.46),
            center=(rx, hy * 0.02, tz * 0.90),
            rot_deg=(-11.5, 0.0, 0.0),
            bevel=0.05,
            mat=mats["PrimaryCobalt"],
        )
        # Diagonal rear truss strut bracing rib to column
        b.add_beveled_box(
            size=(0.24, 1.85, 0.24),
            center=(rx, hy * 0.58, tz * 0.72),
            rot_deg=(36.0, 0.0, 0.0),
            bevel=0.03,
            mat=mats["TitaniumAlloy"],
        )

    # Solid sloped Orbital White overhead canopy roof deck (cantilevered upward toward -Y!)
    canopy_angle_deg = -11.5
    canopy_len = ty * 0.84
    canopy_center_y = hy * 0.02
    canopy_center_z = tz * 0.925
    b.add_beveled_box(
        size=(tx, canopy_len, 0.28),
        center=(0.0, canopy_center_y, canopy_center_z),
        rot_deg=(canopy_angle_deg, 0.0, 0.0),
        bevel=0.05,
        mat=mats["OrbitalWhite"],
    )
    # Front canopy eaves glowing Cyan accent strip attached flush to the leading -Y canopy edge!
    half_c = canopy_len * 0.49
    ang_r = math.radians(canopy_angle_deg)
    front_eave_y = canopy_center_y - half_c * math.cos(ang_r)
    front_eave_z = canopy_center_z - half_c * math.sin(ang_r) - 0.10
    b.add_beveled_box(
        size=(tx * 0.98, 0.22, 0.18),
        center=(0.0, front_eave_y, front_eave_z),
        rot_deg=(canopy_angle_deg, 0.0, 0.0),
        bevel=0.03,
        mat=mats["EmissiveCyan"],
    )

    obj = b.build_object(
        auto_smooth_deg=shade["autoSmoothAngleDeg"],
        grad_bottom=shade["vertexGradientBottom"],
        grad_top=shade["vertexGradientTop"],
        crevice_strength=shade["creviceAoStrength"],
    )
    pivot_rule = specs["modelsByKey"][asset_key].get("pivotRule", "bottom_center")
    fit_objects_to_target_bounds([obj], (tx, ty, tz), pivot_rule=pivot_rule, per_axis_exact=True)
    nm = verify_manifold_clean([obj])
    if nm != 0:
        raise RuntimeError(f"{asset_key} has {nm} non-manifold edges")
    return [obj]


def build_overdrive_sonic_cone_vfx(specs: Dict[str, Any], asset_key: str) -> List[object]:
    """Nested beveled concentric Solar Gold & Electric Cyan sonic shockwave cone facing -Y."""
    tx, ty, tz = get_asset_target_meters(specs, asset_key)
    mats = build_palette_library(specs)
    shade = specs["palette"]["shadingDefaults"]
    ps = specs["palette"]["propSpecs"][asset_key]

    b = StylizedMeshBuilder(asset_key)

    max_r = min(tx, tz) * 0.50
    segs = int(ps["ringSegments"])
    radii_ratios = ps["ringRadiiRatios"]
    y_positions = ps["ringYPositions"]
    fin_count = int(ps["finCount"])

    # 1. Nested beveled concentric aerodynamic shockwave rings expanding from -Y nose to +Y wake
    ring_mats = [
        mats["OrbitalWhite"],
        mats["ElectricCyan"],
        mats["EmissiveCyan"],
        mats["EmissiveGold"],
    ]
    for idx, (r_rat, y_rat) in enumerate(zip(radii_ratios, y_positions)):
        r_out = max_r * float(r_rat) * 2.0
        # Keep true hollow center passthrough for runner while stepping thickness cleanly
        r_in = r_out * (0.72 if idx < 2 else 0.80)
        depth_y = ty * (0.10 if idx == 0 else 0.13)
        flare_y = ty * (0.04 + idx * 0.025)
        b.add_concentric_shock_ring(
            center_y=ty * float(y_rat),
            radius_inner=r_in,
            radius_outer=r_out,
            depth_y=depth_y,
            flare_y=flare_y,
            segments=segs,
            mat=ring_mats[idx % len(ring_mats)],
            smooth=False,
        )

    # 2. Inner bright Electric Cyan Mach-lip accent ring at forward leading edge (-Y)
    b.add_concentric_shock_ring(
        center_y=ty * float(y_positions[0]) - ty * 0.04,
        radius_inner=max_r * float(radii_ratios[0]) * 1.45,
        radius_outer=max_r * float(radii_ratios[0]) * 1.85,
        depth_y=ty * 0.08,
        flare_y=ty * 0.02,
        segments=segs,
        mat=mats["EmissiveCyan"],
        smooth=False,
    )

    # 3. Four swept aerodynamic plasma speed-fin vanes at 45/135/225/315 degrees bridging the shock cone
    for f_i in range(fin_count):
        ang = math.radians(45.0 + f_i * (360.0 / float(fin_count)))
        ca = math.cos(ang)
        sa = math.sin(ang)
        tx_dir = -sa
        tz_dir = ca

        # Closed 4-ring tapered aerodynamic blade swept from -Y inner ring to +Y outer ring
        stations = [
            (ty * -0.34, max_r * 0.34, max_r * 0.44, 0.030),
            (ty * -0.05, max_r * 0.62, max_r * 0.78, 0.042),
            (ty * 0.24, max_r * 0.80, max_r * 0.98, 0.036),
            (ty * 0.48, max_r * 0.88, max_r * 1.00, 0.018),
        ]
        blade_rings = []
        for y_p, r_in_f, r_out_f, half_t in stations:
            blade_rings.append([
                (ca * r_in_f - tx_dir * half_t, y_p, sa * r_in_f - tz_dir * half_t),
                (ca * r_out_f - tx_dir * half_t * 0.65, y_p, sa * r_out_f - tz_dir * half_t * 0.65),
                (ca * r_out_f + tx_dir * half_t * 0.65, y_p, sa * r_out_f + tz_dir * half_t * 0.65),
                (ca * r_in_f + tx_dir * half_t, y_p, sa * r_in_f + tz_dir * half_t),
            ])
        b.add_loft_solid(
            blade_rings,
            mat=mats["SolarGold"] if f_i % 2 == 0 else mats["ElectricCyan"],
            smooth=False,
        )

    obj = b.build_object(
        auto_smooth_deg=shade["autoSmoothAngleDeg"],
        grad_bottom=shade["vertexGradientBottom"],
        grad_top=shade["vertexGradientTop"],
        crevice_strength=shade["creviceAoStrength"],
    )
    pivot_rule = specs["modelsByKey"][asset_key].get("pivotRule", "center_of_mass")
    fit_objects_to_target_bounds([obj], (tx, ty, tz), pivot_rule=pivot_rule, per_axis_exact=True)
    nm = verify_manifold_clean([obj])
    if nm != 0:
        raise RuntimeError(f"{asset_key} has {nm} non-manifold edges")
    return [obj]


BUILDERS = {
    "char_vanguard_r15": build_r15_archetype,
    "char_zephyr_r15": build_r15_archetype,
    "char_colossus_r15": build_r15_archetype,
    "prop_maglev_express_head": build_maglev_express_head,
    "prop_starting_block": build_starting_block,
    "prop_finish_gate_arch": build_finish_gate_arch,
    "arena_sprint_track_segment": build_sprint_track_segment,
    "prop_stadium_bleacher_kit": build_stadium_bleacher_kit,
    "prop_overdrive_sonic_cone_vfx": build_overdrive_sonic_cone_vfx,
}


def generate_single_raw_asset(
    asset_key: str,
    handoff_path: Path,
    manifest_path: Path,
    raw_dir: Path,
    texture_dir: Path,
) -> Path:
    """Inside Blender: build asset_key, bake Roblox-safe diffuse PNG, and export raw .glb."""
    if bpy is None:
        raise RuntimeError("generate_single_raw_asset must run inside Blender")
    if asset_key not in BUILDERS:
        raise ValueError(f"Unknown asset key: {asset_key}")

    clear_scene()
    specs = load_project_specs(handoff_path, manifest_path)
    objs = BUILDERS[asset_key](specs, asset_key)

    model_spec = specs["modelsByKey"][asset_key]
    tex_px = int(model_spec.get("maxTexturePx", 512))
    shade = specs["palette"]["shadingDefaults"]
    bake_asset_albedo_texture(
        objs=objs,
        asset_key=asset_key,
        texture_size=tex_px,
        texture_out_dir=texture_dir,
        ao_strength=float(shade.get("creviceAoStrength", 0.14)),
    )

    raw_dir.mkdir(parents=True, exist_ok=True)
    raw_path = raw_dir / f"{asset_key}.glb"
    bpy.ops.export_scene.gltf(filepath=str(raw_path), export_format="GLB")
    return raw_path


def find_blender_exe(explicit: str | None = None) -> str:
    if explicit and Path(explicit).exists():
        return explicit
    on_path = shutil.which("blender")
    if on_path:
        return on_path
    candidates = sorted(
        Path("C:/Program Files/Blender Foundation").glob("Blender */blender.exe"),
        reverse=True,
    )
    if candidates:
        return str(candidates[0])
    raise FileNotFoundError("Could not locate blender.exe; pass --blender <path>")


def extract_json_report(stdout_text: str) -> Dict[str, Any]:
    """Extract the trailing JSON object printed by tools/blender_normalize_roblox.py."""
    idx = stdout_text.rfind('{\n  "gate":')
    if idx == -1:
        idx = stdout_text.rfind("{")
    if idx == -1:
        raise ValueError(f"No JSON QA report found in normalizer output:\n{stdout_text[-1000:]}")
    decoder = json.JSONDecoder()
    obj, _ = decoder.raw_decode(stdout_text, idx)
    return obj


def run_batch_orchestrator(args: argparse.Namespace) -> int:
    blender_exe = find_blender_exe(args.blender)
    handoff_path = Path(args.handoff).resolve()
    manifest_path = Path(args.manifest).resolve()
    raw_dir = Path(args.raw_dir).resolve()
    texture_dir = Path(args.texture_dir).resolve()
    export_dir = Path(args.export_dir).resolve()
    preview_dir = Path(args.preview_dir).resolve()
    normalizer_script = (REPO_ROOT / "tools" / "blender_normalize_roblox.py").resolve()
    this_script = Path(__file__).resolve()

    keys = [args.asset_key] if args.asset_key else list(LAUNCH_ASSET_KEYS)
    reports: List[Dict[str, Any]] = []
    all_passed = True

    for key in keys:
        # Step 1: Generate raw .glb + baked PNG albedo texture in Blender headless
        gen_cmd = [
            blender_exe,
            "--background",
            "--python",
            str(this_script),
            "--",
            "--generate-only",
            "--asset-key",
            key,
            "--handoff",
            str(handoff_path),
            "--manifest",
            str(manifest_path),
            "--raw-dir",
            str(raw_dir),
            "--texture-dir",
            str(texture_dir),
        ]
        gen_res = subprocess.run(gen_cmd, capture_output=True, text=True, check=False)
        if gen_res.returncode != 0:
            print(f"[ERROR] Raw generation failed for {key} (exit {gen_res.returncode})", file=sys.stderr)
            print(gen_res.stdout[-2000:], file=sys.stderr)
            print(gen_res.stderr[-2000:], file=sys.stderr)
            all_passed = False
            continue

        raw_glb = raw_dir / f"{key}.glb"

        # Step 2: Normalize + QA + 4-angle EEVEE turntable render
        norm_cmd = [
            blender_exe,
            "--background",
            "--python",
            str(normalizer_script),
            "--",
            "--handoff",
            str(handoff_path),
            "--asset-key",
            key,
            "--input",
            str(raw_glb),
            "--export-dir",
            str(export_dir),
            "--preview-dir",
            str(preview_dir),
        ]
        if args.skip_render:
            norm_cmd.append("--skip-render")

        norm_res = subprocess.run(norm_cmd, capture_output=True, text=True, check=False)
        if norm_res.returncode != 0:
            print(f"[ERROR] Normalizer failed for {key} (exit {norm_res.returncode})", file=sys.stderr)
            print(norm_res.stdout[-2000:], file=sys.stderr)
            print(norm_res.stderr[-2000:], file=sys.stderr)
            all_passed = False
            continue

        report = extract_json_report(norm_res.stdout)
        reports.append(report)
        if report.get("status") != "PASS":
            all_passed = False

    summary = {
        "batchStatus": "PASS" if (all_passed and len(reports) == len(keys)) else "FAIL",
        "assetCount": len(reports),
        "reports": reports,
    }
    if args.report_out:
        out_p = Path(args.report_out)
        out_p.parent.mkdir(parents=True, exist_ok=True)
        out_p.write_text(json.dumps(summary, indent=2), encoding="utf-8")

    print(json.dumps(summary, indent=2))
    return 0 if summary["batchStatus"] == "PASS" else 1


def parse_args() -> argparse.Namespace:
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1:]
    else:
        argv = argv[1:]
    parser = argparse.ArgumentParser(description="Generate & normalize launch 3D Roblox assets")
    parser.add_argument("--blender", default=None, help="Path to blender.exe")
    parser.add_argument("--handoff", default=str(REPO_ROOT / "docs/10_project_blueprints/06_ASSET_HANDOFF.json"))
    parser.add_argument("--manifest", default=str(REPO_ROOT / "PROJECT_MANIFEST.json"))
    parser.add_argument("--raw-dir", default=str(REPO_ROOT / "assets_raw/raw_3d"))
    parser.add_argument("--texture-dir", default=str(REPO_ROOT / "assets_raw/textures"))
    parser.add_argument("--export-dir", default=str(REPO_ROOT / "assets_raw/3d_exports"))
    parser.add_argument("--preview-dir", default=str(REPO_ROOT / "assets_raw/previews"))
    parser.add_argument("--report-out", default=str(REPO_ROOT / "assets_raw/previews/g_asset3d_launch_report.json"))
    parser.add_argument("--asset-key", default=None, help="Optional single logicalKey to process")
    parser.add_argument("--generate-only", action="store_true", help="Internal flag when invoked inside Blender")
    parser.add_argument("--skip-render", action="store_true", help="Skip 4-angle EEVEE preview rendering")
    return parser.parse_args(argv)


def main() -> None:
    args = parse_args()
    if args.generate_only:
        if bpy is None:
            raise RuntimeError("--generate-only must run inside Blender")
        if not args.asset_key:
            raise ValueError("--asset-key is required with --generate-only")
        raw_path = generate_single_raw_asset(
            asset_key=args.asset_key,
            handoff_path=Path(args.handoff),
            manifest_path=Path(args.manifest),
            raw_dir=Path(args.raw_dir),
            texture_dir=Path(args.texture_dir),
        )
        print(json.dumps({"generatedRaw": str(raw_path), "assetKey": args.asset_key}))
        return

    sys.exit(run_batch_orchestrator(args))


if __name__ == "__main__":
    main()
