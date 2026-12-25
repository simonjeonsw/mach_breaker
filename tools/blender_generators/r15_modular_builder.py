"""
Parameterized Modular Stylized R15 Exosuit Character Builder for Blender.

Generates clean, symmetrical A-Pose, Auto-Setup-safe R15 athletic characters
driven strictly by:
  - docs/10_project_blueprints/06_ASSET_HANDOFF.json (exact boundingBoxStuds, budgets, pivot, forward -Y)
  - tools/blender_generators/asset_style_palette.json (palette, master rig ratios, archetype build profiles)

Guarantees:
  - Symmetrical upright A-Pose (NEVER I-Pose), clear neck & inner-thigh separation
  - Helmet + Emissive Visor strategy (bold recessed Dark Slate bezel + proud emissive visor facing -Y)
  - Hard-surface 15-part segmented armor over Dark Slate under-suit joints
  - Dedicated separated 'KineticCore' mesh & material for dynamic runtime tinting
  - Solid watertight footwear (including closed solid heel arches for blade cleats)
  - Target 6,000-9,500 tris (safely below 10,742 Auto-Setup & 12,000 project caps)
  - nonManifoldEdges == 0, Forward == -Y, Pivot == bottom_center, undistorted heroic proportions
"""
from __future__ import annotations

import math
from typing import Any, Dict, List

from .mesh_kit_primitives import (
    StylizedMeshBuilder,
    fit_objects_to_target_bounds,
    verify_manifold_clean,
)
from .style_palette_lib import (
    build_palette_library,
    create_kinetic_core_material,
    get_asset_target_meters,
)


def _add_curved_visor_band(
    builder: StylizedMeshBuilder,
    center_z: float,
    band_h: float,
    rad_x: float,
    rad_y: float,
    thickness: float,
    half_angle_deg: float,
    sweep_up: float,
    mat: Any,
    arc_steps: int = 9,
) -> None:
    """Build a solid watertight curved wraparound visor shell facing -Y."""
    half_ang = math.radians(half_angle_deg)
    rings = []
    for z_off, r_mult in (
        (-band_h * 0.5, 0.96),
        (0.0, 1.02),
        (band_h * 0.5, 0.95),
    ):
        outer_pts = []
        inner_pts = []
        rx = rad_x * r_mult
        ry = rad_y * r_mult
        for i in range(arc_steps):
            t = i / float(arc_steps - 1)
            ang = -half_ang + (2.0 * half_ang * t)
            sx = math.sin(ang)
            cy = -math.cos(ang)
            x_out = sx * rx
            y_out = cy * ry
            z_pt = center_z + z_off + abs(sx) * sweep_up
            x_in = sx * max(rx - thickness, rx * 0.65)
            y_in = cy * max(ry - thickness, ry * 0.65)
            outer_pts.append((x_out, y_out, z_pt))
            inner_pts.append((x_in, y_in, z_pt))
        rings.append(outer_pts + list(reversed(inner_pts)))
    builder.add_loft_solid(rings, mat=mat, smooth=True)


def _add_helmet_and_visor(
    body: StylizedMeshBuilder,
    core: StylizedMeshBuilder,
    h: float,
    head_z: float,
    head_scale: float,
    visor_style: str,
    mats: Dict[str, Any],
    core_mat: Any,
) -> None:
    """Build sleek stylized aero-helmet + proud Dark Slate bezel & glowing Emissive Visor facing -Y."""
    rx = 0.080 * h * head_scale
    ry = 0.086 * h * head_scale
    rz = 0.080 * h * head_scale

    # Main aerodynamic helmet shell (heroic balanced dome)
    helmet_stations = [
        (head_z - rz * 0.90, 0.0, -ry * 0.06, rx * 0.58, ry * 0.62),
        (head_z - rz * 0.48, 0.0, -ry * 0.02, rx * 0.88, ry * 0.90),
        (head_z + rz * 0.06, 0.0, 0.0, rx * 0.98, ry * 0.96),
        (head_z + rz * 0.58, 0.0, ry * 0.08, rx * 0.90, ry * 0.94),
        (head_z + rz * 0.94, 0.0, ry * 0.14, rx * 0.58, ry * 0.68),
        (head_z + rz * 1.12, 0.0, ry * 0.16, rx * 0.24, ry * 0.34),
    ]
    body.add_profile_loft(
        helmet_stations,
        segments=16,
        axis="Z",
        squash_y_front=0.98,
        mat=mats["armorBase"],
        smooth=True,
    )

    # Jaw / chin guard framing lower face (-Y)
    body.add_beveled_box(
        size=(rx * 1.38, ry * 0.70, rz * 0.42),
        center=(0.0, -ry * 0.64, head_z - rz * 0.56),
        rot_deg=(-12.0, 0.0, 0.0),
        bevel=0.011 * h,
        mat=mats["underSuit"],
        smooth=False,
    )
    body.add_beveled_box(
        size=(rx * 0.96, ry * 0.34, rz * 0.24),
        center=(0.0, -ry * 0.88, head_z - rz * 0.56),
        rot_deg=(-16.0, 0.0, 0.0),
        bevel=0.008 * h,
        mat=mats["primary"],
        smooth=False,
    )

    # Crown aero crest stripe (-Y brow -> swept back to +Y)
    body.add_beveled_box(
        size=(rx * 0.40, ry * 1.54, rz * 0.30),
        center=(0.0, ry * 0.16, head_z + rz * 0.96),
        rot_deg=(12.0, 0.0, 0.0),
        bevel=0.009 * h,
        mat=mats["primary"],
        smooth=False,
    )

    # Ear comms pods (mirrored L/R)
    body.add_cylinder_between(
        (rx * 0.86, ry * 0.04, head_z - rz * 0.02),
        (rx * 1.16, ry * 0.06, head_z),
        rx * 0.32,
        rx * 0.25,
        segments=12,
        mat=mats["underSuit"],
        mirror_x=True,
    )
    body.add_cylinder_between(
        (rx * 1.12, ry * 0.06, head_z),
        (rx * 1.24, ry * 0.07, head_z + rz * 0.01),
        rx * 0.22,
        rx * 0.18,
        segments=12,
        mat=mats["accent"],
        mirror_x=True,
    )

    # Rear helmet vent + tiny core beacon (+Y)
    body.add_beveled_box(
        size=(rx * 0.72, ry * 0.44, rz * 0.54),
        center=(0.0, ry * 0.88, head_z + rz * 0.18),
        rot_deg=(-14.0, 0.0, 0.0),
        bevel=0.009 * h,
        mat=mats["underSuit"],
        smooth=False,
    )
    core.add_beveled_box(
        size=(rx * 0.42, ry * 0.20, rz * 0.30),
        center=(0.0, ry * 1.08, head_z + rz * 0.18),
        rot_deg=(-14.0, 0.0, 0.0),
        bevel=0.005 * h,
        mat=core_mat,
        smooth=False,
    )

    # BOLD WRAPAROUND DARK SLATE BEZEL + PROUD GLOWING EMISSIVE VISOR (facing -Y!)
    if visor_style == "heavy_slit":
        # Heavy armored crimson brow ridge + intense focused glowing visor slit
        body.add_beveled_box(
            size=(rx * 1.84, ry * 0.68, rz * 0.38),
            center=(0.0, -ry * 0.82, head_z + rz * 0.40),
            rot_deg=(10.0, 0.0, 0.0),
            bevel=0.010 * h,
            mat=mats["primary"],
            smooth=False,
        )
        _add_curved_visor_band(
            builder=body,
            center_z=head_z + rz * 0.02,
            band_h=rz * 0.52,
            rad_x=rx * 1.03,
            rad_y=ry * 1.07,
            thickness=ry * 0.22,
            half_angle_deg=68.0,
            sweep_up=0.0,
            mat=mats["underSuit"],
        )
        _add_curved_visor_band(
            builder=body,
            center_z=head_z + rz * 0.02,
            band_h=rz * 0.28,
            rad_x=rx * 1.07,
            rad_y=ry * 1.13,
            thickness=ry * 0.16,
            half_angle_deg=62.0,
            sweep_up=0.0,
            mat=mats["visor"],
        )
    elif visor_style == "aero_sweep":
        # Sleek swept wraparound speed visor + sculpted brow aero-wings
        _add_curved_visor_band(
            builder=body,
            center_z=head_z + rz * 0.06,
            band_h=rz * 0.66,
            rad_x=rx * 1.04,
            rad_y=ry * 1.08,
            thickness=ry * 0.22,
            half_angle_deg=76.0,
            sweep_up=rz * 0.26,
            mat=mats["underSuit"],
        )
        _add_curved_visor_band(
            builder=body,
            center_z=head_z + rz * 0.06,
            band_h=rz * 0.44,
            rad_x=rx * 1.08,
            rad_y=ry * 1.14,
            thickness=ry * 0.16,
            half_angle_deg=72.0,
            sweep_up=rz * 0.26,
            mat=mats["visor"],
        )
        body.add_swept_fin(
            root_center=(rx * 0.84, ry * 0.12, head_z + rz * 0.34),
            root_chord=ry * 0.92,
            root_thickness=rx * 0.22,
            tip_offset=(rx * 0.34, ry * 1.10, rz * 0.54),
            tip_chord=ry * 0.36,
            tip_thickness=rx * 0.09,
            mat=mats["primary"],
            mirror_x=True,
        )
    else:
        # Balanced Vanguard athletic sports visor + Cobalt brow headband
        _add_curved_visor_band(
            builder=body,
            center_z=head_z + rz * 0.38,
            band_h=rz * 0.22,
            rad_x=rx * 1.04,
            rad_y=ry * 1.08,
            thickness=ry * 0.20,
            half_angle_deg=74.0,
            sweep_up=rz * 0.08,
            mat=mats["primary"],
        )
        _add_curved_visor_band(
            builder=body,
            center_z=head_z + rz * 0.05,
            band_h=rz * 0.58,
            rad_x=rx * 1.03,
            rad_y=ry * 1.07,
            thickness=ry * 0.22,
            half_angle_deg=72.0,
            sweep_up=rz * 0.12,
            mat=mats["underSuit"],
        )
        _add_curved_visor_band(
            builder=body,
            center_z=head_z + rz * 0.05,
            band_h=rz * 0.38,
            rad_x=rx * 1.07,
            rad_y=ry * 1.14,
            thickness=ry * 0.16,
            half_angle_deg=66.0,
            sweep_up=rz * 0.12,
            mat=mats["visor"],
        )


def build_r15_archetype(
    specs: Dict[str, Any],
    asset_key: str,
) -> List[object]:
    """Generate a parameterized stylized R15 character for asset_key in the active scene.

    Returns [body_obj, kinetic_core_obj] positioned cleanly at origin with undistorted
    heroic proportions and exact target height.
    """
    palette = specs["palette"]
    rig = palette["r15MasterRigRatios"]
    archetype = palette["characterArchetypes"][asset_key]
    props = archetype["proportions"]
    mods = archetype["modules"]
    mat_keys = archetype["materials"]
    shade = palette["shadingDefaults"]

    target_m = get_asset_target_meters(specs, asset_key)
    tx, ty, tz = target_m
    h = tz  # Master vertical height in meters

    mat_lib = build_palette_library(specs, enable_viewport_ao=False)
    mats = {
        "armorBase": mat_lib[mat_keys["armorBase"]],
        "underSuit": mat_lib[mat_keys["underSuit"]],
        "primary": mat_lib[mat_keys["primary"]],
        "accent": mat_lib[mat_keys["accent"]],
        "visor": mat_lib[mat_keys["visor"]],
    }
    core_mat = create_kinetic_core_material(specs, mat_keys["kineticCore"])

    body = StylizedMeshBuilder(f"{asset_key}_Body")
    core = StylizedMeshBuilder("KineticCore")

    # Master height stations
    ankle_z = rig["ankleZ"] * h
    knee_z = rig["kneeZ"] * h
    hip_z = rig["hipZ"] * h
    waist_z = rig["waistZ"] * h
    chest_z = rig["chestMidZ"] * h
    shoulder_z = rig["shoulderZ"] * h
    neck_base_z = rig["neckBaseZ"] * h
    head_z = rig["headCenterZ"] * h

    tw = props["torsoWidth"] * h
    td = props["torsoDepth"] * h
    wt = props["waistTaper"]
    sh_span = props["shoulderSpan"] * h
    limb_t = props["limbThickness"]
    head_s = props["headScale"]
    pauldron_s = props["pauldronScale"]
    gauntlet_s = props["gauntletScale"]
    boot_s = props["bootScale"]

    # 1. HEAD + VISOR + CLEAR DISTINCT NECK
    _add_helmet_and_visor(
        body=body,
        core=core,
        h=h,
        head_z=head_z,
        head_scale=head_s,
        visor_style=mods.get("visor_style", "sport_wrap"),
        mats=mats,
        core_mat=core_mat,
    )
    # Distinct Dark Slate Neck cylinder (Auto-Setup neck detection landmark)
    neck_r = 0.036 * h * (limb_t ** 0.4)
    body.add_cylinder_between(
        (0.0, 0.004 * h, neck_base_z - 0.012 * h),
        (0.0, 0.0, head_z - 0.056 * h * head_s),
        neck_r * 1.12,
        neck_r * 0.92,
        segments=12,
        mat=mats["underSuit"],
    )
    # Armored collar ring framing the neck base
    body.add_cylinder_between(
        (0.0, 0.004 * h, neck_base_z - 0.022 * h),
        (0.0, 0.004 * h, neck_base_z + 0.008 * h),
        neck_r * 1.66,
        neck_r * 1.46,
        segments=12,
        mat=mats["primary"],
    )

    # 2. UPPER TORSO + LOWER TORSO + PELVIS
    # Inner Dark Slate compression core torso
    torso_under = [
        (hip_z - 0.035 * h, 0.0, 0.0, tw * 0.44 * wt, td * 0.44),
        (waist_z, 0.0, 0.0, tw * 0.45 * wt, td * 0.45),
        (chest_z, 0.0, -0.004 * h, tw * 0.56, td * 0.54),
        (shoulder_z + 0.024 * h, 0.0, 0.0, tw * 0.52, td * 0.46),
    ]
    body.add_profile_loft(torso_under, segments=14, axis="Z", mat=mats["underSuit"], smooth=True)

    # Sculpted athletic V-taper front chest cuirass (Orbital White shell)
    chest_armor = [
        (waist_z + 0.022 * h, 0.0, -0.006 * h, tw * 0.49 * wt, td * 0.48),
        (chest_z - 0.014 * h, 0.0, -0.010 * h, tw * 0.63, td * 0.60),
        (shoulder_z - 0.004 * h, 0.0, -0.008 * h, tw * 0.67, td * 0.57),
        (neck_base_z - 0.006 * h, 0.0, 0.0, tw * 0.43, td * 0.43),
    ]
    body.add_profile_loft(chest_armor, segments=14, axis="Z", squash_y_front=1.02, mat=mats["armorBase"], smooth=True)

    # Bold sculpted pectoral armor plates flanking the central KineticCore (-Y)
    body.add_beveled_box(
        size=(tw * 0.56, td * 0.34, 0.098 * h),
        center=(tw * 0.34, -td * 0.52, chest_z + 0.034 * h),
        rot_deg=(-12.0, -10.0, -14.0),
        bevel=0.013 * h,
        mat=mats["primary"],
        mirror_x=True,
    )
    # Dark Slate central chest reactor bezel housing (-Y, proud of cuirass)
    body.add_beveled_box(
        size=(tw * 0.46, td * 0.24, 0.096 * h),
        center=(0.0, -td * 0.60, chest_z + 0.022 * h),
        rot_deg=(-8.0, 0.0, 0.0),
        bevel=0.010 * h,
        mat=mats["underSuit"],
    )
    # Abdominal armored tech ribs (3 crisp plates proud on front abdomen)
    for rib_i in range(3):
        rz_pos = waist_z + (0.018 + rib_i * 0.026) * h
        rib_w = tw * (0.56 + rib_i * 0.06) * wt
        body.add_beveled_box(
            size=(rib_w, td * 0.24, 0.018 * h),
            center=(0.0, -td * 0.50, rz_pos),
            bevel=0.005 * h,
            mat=mats["primary"] if rib_i == 1 else mats["armorBase"],
        )

    # Pelvis / athletic hip belt & hip armor plates
    pelvis_stations = [
        (hip_z - 0.052 * h, 0.0, 0.0, tw * 0.26, td * 0.34),
        (hip_z - 0.010 * h, 0.0, 0.0, tw * 0.55 * wt, td * 0.50),
        (waist_z - 0.006 * h, 0.0, 0.0, tw * 0.51 * wt, td * 0.48),
    ]
    body.add_profile_loft(pelvis_stations, segments=14, axis="Z", mat=mats["armorBase"], smooth=True)
    # Waist belt & front buckle (-Y)
    body.add_beveled_box(
        size=(tw * 1.08 * wt, td * 1.04, 0.034 * h),
        center=(0.0, 0.0, waist_z - 0.012 * h),
        bevel=0.008 * h,
        mat=mats["underSuit"],
    )
    body.add_beveled_box(
        size=(tw * 0.34, td * 0.28, 0.044 * h),
        center=(0.0, -td * 0.52, waist_z - 0.012 * h),
        bevel=0.008 * h,
        mat=mats["accent"],
    )

    # Dorsal Kinetic Pack housing (+Y back)
    pack_depth = td * (0.76 if mods.get("calf_pistons") else 0.58)
    body.add_beveled_box(
        size=(tw * 0.72, pack_depth, 0.165 * h),
        center=(0.0, td * 0.56 + pack_depth * 0.30, chest_z + 0.025 * h),
        rot_deg=(10.0, 0.0, 0.0),
        bevel=0.014 * h,
        mat=mats["underSuit"],
    )
    body.add_beveled_box(
        size=(tw * 0.58, pack_depth * 0.74, 0.138 * h),
        center=(0.0, td * 0.66 + pack_depth * 0.36, chest_z + 0.032 * h),
        rot_deg=(10.0, 0.0, 0.0),
        bevel=0.012 * h,
        mat=mats["primary"],
    )

    # MANDATORY SEPARATED 'KineticCore' MESH (Bold Chest Reactor + Dorsal Spine Vents)
    # Front chest glowing KineticCore chevron/reactor inset (-Y, cleanly proud of bezel!)
    core.add_beveled_box(
        size=(tw * 0.34, td * 0.18, 0.068 * h),
        center=(0.0, -td * 0.70, chest_z + 0.026 * h),
        rot_deg=(-8.0, 0.0, 0.0),
        bevel=0.008 * h,
        mat=core_mat,
    )
    core.add_beveled_box(
        size=(tw * 0.20, td * 0.16, 0.028 * h),
        center=(0.0, -td * 0.68, chest_z - 0.024 * h),
        rot_deg=(-6.0, 0.0, 0.0),
        bevel=0.005 * h,
        mat=core_mat,
    )
    # Dorsal spine overdrive energy vents (+Y)
    for vent_i in range(3):
        vz = chest_z + (0.072 - vent_i * 0.044) * h
        core.add_beveled_box(
            size=(tw * (0.36 - vent_i * 0.04), td * 0.20, 0.024 * h),
            center=(0.0, td * 0.90 + pack_depth * 0.42, vz),
            rot_deg=(10.0, 0.0, 0.0),
            bevel=0.005 * h,
            mat=core_mat,
        )

    # Optional Zephyr Swept Dorsal Aero-Fins
    if mods.get("aero_fins", False):
        body.add_swept_fin(
            root_center=(tw * 0.32, td * 0.68, chest_z + 0.065 * h),
            root_chord=0.11 * h,
            root_thickness=0.024 * h,
            tip_offset=(tw * 0.48, 0.17 * h, 0.095 * h),
            tip_chord=0.042 * h,
            tip_thickness=0.010 * h,
            mat=mats["primary"],
            mirror_x=True,
        )

    # 3. ARMS — STRICT SYMMETRICAL A-POSE (natural athletic downward angle)
    arm_ang = math.radians(rig["aPoseArmAngleDeg"])
    sh_x = sh_span * 0.58
    sh_pt = (sh_x, 0.0, shoulder_z)
    upper_arm_len = 0.168 * h
    lower_arm_len = 0.158 * h
    hand_len = 0.072 * h

    dx_u = math.cos(arm_ang) * upper_arm_len
    dz_u = -math.sin(arm_ang) * upper_arm_len
    elbow_pt = (sh_pt[0] + dx_u, -0.006 * h, sh_pt[2] + dz_u)

    dx_l = math.cos(arm_ang + 0.10) * lower_arm_len
    dz_l = -math.sin(arm_ang + 0.10) * lower_arm_len
    wrist_pt = (elbow_pt[0] + dx_l, -0.026 * h, elbow_pt[2] + dz_l)
    hand_tip = (
        wrist_pt[0] + math.cos(arm_ang + 0.14) * hand_len,
        -0.036 * h,
        wrist_pt[2] - math.sin(arm_ang + 0.14) * hand_len,
    )

    arm_r = 0.038 * h * limb_t
    # Dark Slate shoulder ball joint
    body.add_sphere_joint(sh_pt, arm_r * 1.12, u_segments=12, v_rings=8, mat=mats["underSuit"], mirror_x=True)

    # Sculpted Shoulder Pauldron — angled sleekly OUTWARD & DOWNWARD over deltoid!
    # Positive +Y rotation tilts +Z toward +X (outward & downward over the right arm!)
    # Wait: let's verify: rotating a flat cap (wide X, thin Z) by +26 deg around Y tilts +X DOWN (-Z)!
    # Earlier our box had taller X/Z aspect so it looked vertical; make it a wide low-profile dome cap!
    body.add_beveled_box(
        size=(0.115 * h * pauldron_s, 0.122 * h * pauldron_s, 0.056 * h * pauldron_s),
        center=(sh_pt[0] + 0.020 * h * pauldron_s, 0.0, sh_pt[2] + 0.028 * h),
        rot_deg=(0.0, 26.0, 0.0),
        bevel=0.015 * h,
        mat=mats["primary"],
        mirror_x=True,
    )
    body.add_beveled_box(
        size=(0.078 * h * pauldron_s, 0.088 * h * pauldron_s, 0.024 * h * pauldron_s),
        center=(sh_pt[0] + 0.014 * h * pauldron_s, 0.0, sh_pt[2] + 0.054 * h * pauldron_s),
        rot_deg=(0.0, 22.0, 0.0),
        bevel=0.008 * h,
        mat=mats["armorBase"],
        mirror_x=True,
    )
    if mods.get("aero_fins", False):
        body.add_swept_fin(
            root_center=(sh_pt[0] + 0.028 * h, 0.02 * h, sh_pt[2] + 0.044 * h),
            root_chord=0.078 * h,
            root_thickness=0.018 * h,
            tip_offset=(0.048 * h, 0.105 * h, 0.052 * h),
            tip_chord=0.028 * h,
            tip_thickness=0.008 * h,
            mat=mats["armorBase"],
            mirror_x=True,
        )
    if mods.get("calf_pistons", False):
        # Colossus heavy shoulder shock pistons with clean mechanical clearances
        body.add_hydraulic_piston(
            p0=(sh_pt[0] - 0.012 * h, td * 0.42, sh_pt[2] - 0.048 * h),
            p1=(sh_pt[0] + 0.036 * h, td * 0.22, sh_pt[2] + 0.074 * h),
            outer_radius=0.016 * h,
            housing_mat=mats["underSuit"],
            rod_mat=mats["accent"],
            collar_mat=mats["accent"],
            mirror_x=True,
        )

    # UpperArm inner suit + contoured bicep armor cuff
    body.add_cylinder_between(sh_pt, elbow_pt, arm_r * 0.92, arm_r * 0.78, segments=12, mat=mats["underSuit"], mirror_x=True)
    bicep_a = (sh_pt[0] * 0.78 + elbow_pt[0] * 0.22, sh_pt[1] * 0.78 + elbow_pt[1] * 0.22, sh_pt[2] * 0.78 + elbow_pt[2] * 0.22)
    bicep_b = (sh_pt[0] * 0.20 + elbow_pt[0] * 0.80, sh_pt[1] * 0.20 + elbow_pt[1] * 0.80, sh_pt[2] * 0.20 + elbow_pt[2] * 0.80)
    body.add_cylinder_between(bicep_a, bicep_b, arm_r * 1.12, arm_r * 0.96, segments=12, mat=mats["armorBase"], mirror_x=True)

    # Dark Slate elbow joint
    body.add_sphere_joint(elbow_pt, arm_r * 0.84, u_segments=10, v_rings=6, mat=mats["underSuit"], mirror_x=True)

    # Forearm + Kinetic Gauntlets
    body.add_cylinder_between(elbow_pt, wrist_pt, arm_r * 0.82, arm_r * 0.68, segments=12, mat=mats["underSuit"], mirror_x=True)
    bracer_a = (elbow_pt[0] * 0.84 + wrist_pt[0] * 0.16, elbow_pt[1] * 0.84 + wrist_pt[1] * 0.16, elbow_pt[2] * 0.84 + wrist_pt[2] * 0.16)
    bracer_b = (elbow_pt[0] * 0.08 + wrist_pt[0] * 0.92, elbow_pt[1] * 0.08 + wrist_pt[1] * 0.92, elbow_pt[2] * 0.08 + wrist_pt[2] * 0.92)
    body.add_cylinder_between(
        bracer_a,
        bracer_b,
        arm_r * 1.06 * gauntlet_s,
        arm_r * 0.96 * gauntlet_s,
        segments=12,
        mat=mats["primary"] if mods.get("kinetic_gauntlets") else mats["armorBase"],
        mirror_x=True,
    )
    # Sleek forearm trim cuff for non-gauntlet sprinters (adds vibrant color rhythm)
    if not mods.get("kinetic_gauntlets", False):
        cuff_a = (elbow_pt[0] * 0.35 + wrist_pt[0] * 0.65, elbow_pt[1] * 0.35 + wrist_pt[1] * 0.65, elbow_pt[2] * 0.35 + wrist_pt[2] * 0.65)
        body.add_cylinder_between(cuff_a, bracer_b, arm_r * 1.10, arm_r * 1.04, segments=12, mat=mats["primary"], mirror_x=True)

    if mods.get("kinetic_gauntlets", False):
        # Colossus oversized chamfered forearm kinetic gauntlets + Solar Gold power vents
        g_mid = ((elbow_pt[0] + wrist_pt[0]) * 0.5, (elbow_pt[1] + wrist_pt[1]) * 0.5, (elbow_pt[2] + wrist_pt[2]) * 0.5)
        body.add_beveled_box(
            size=(arm_r * 2.25 * gauntlet_s, arm_r * 2.25 * gauntlet_s, lower_arm_len * 0.82),
            center=(g_mid[0] + 0.008 * h, g_mid[1], g_mid[2]),
            rot_deg=(6.0, 42.0, 0.0),
            bevel=0.018 * h,
            mat=mats["primary"],
            mirror_x=True,
        )
        body.add_beveled_box(
            size=(arm_r * 1.35 * gauntlet_s, arm_r * 1.35 * gauntlet_s, lower_arm_len * 0.42),
            center=(g_mid[0] + 0.036 * h, g_mid[1] - 0.012 * h, g_mid[2] + 0.006 * h),
            rot_deg=(6.0, 42.0, 0.0),
            bevel=0.010 * h,
            mat=mats["accent"],
            mirror_x=True,
        )

    # Sculpted closed athletic hand / fist
    body.add_cylinder_between(wrist_pt, hand_tip, arm_r * 0.78 * gauntlet_s, arm_r * 0.62 * gauntlet_s, segments=10, mat=mats["underSuit"], mirror_x=True)
    body.add_sphere_joint(hand_tip, arm_r * 0.66 * gauntlet_s, u_segments=10, v_rings=6, mat=mats["primary"], mirror_x=True)

    # 4. LEGS — STRAIGHT ATHLETIC STANCE WITH CLEAN INNER-THIGH SEPARATION
    stance_x = max(tw * 0.36, rig["stanceHalfWidthRatio"] * tx)
    hip_pt = (stance_x, 0.0, hip_z)
    knee_pt = (stance_x * 1.04, -0.008 * h, knee_z)
    ankle_pt = (stance_x * 1.08, 0.005 * h, ankle_z)

    thigh_r = 0.058 * h * limb_t
    shin_r = 0.045 * h * limb_t

    # Hip ball joint (Dark Slate)
    body.add_sphere_joint(hip_pt, thigh_r * 0.92, u_segments=12, v_rings=8, mat=mats["underSuit"], mirror_x=True)

    # UpperLeg inner suit + sculpted thigh armor greave
    body.add_cylinder_between(hip_pt, knee_pt, thigh_r * 0.94, thigh_r * 0.76, segments=12, mat=mats["underSuit"], mirror_x=True)
    thigh_a = (hip_pt[0], hip_pt[1], hip_z - 0.025 * h)
    thigh_b = (knee_pt[0], knee_pt[1], knee_z + 0.035 * h)
    body.add_cylinder_between(thigh_a, thigh_b, thigh_r * 1.14, thigh_r * 0.94, segments=12, mat=mats["armorBase"], mirror_x=True)
    # Outer thigh primary armor fin-plate
    body.add_beveled_box(
        size=(thigh_r * 0.44, thigh_r * 1.12, (hip_z - knee_z) * 0.68),
        center=(stance_x + thigh_r * 0.94, 0.0, (hip_z + knee_z) * 0.5),
        bevel=0.008 * h,
        mat=mats["primary"],
        mirror_x=True,
    )

    # Knee joint + angled armored kneecap facing -Y
    body.add_sphere_joint(knee_pt, shin_r * 0.98, u_segments=10, v_rings=6, mat=mats["underSuit"], mirror_x=True)
    body.add_beveled_box(
        size=(shin_r * 1.78, shin_r * 1.15, 0.068 * h),
        center=(knee_pt[0], knee_pt[1] - shin_r * 0.76, knee_z + 0.004 * h),
        rot_deg=(-10.0, 0.0, 0.0),
        bevel=0.010 * h,
        mat=mats["primary"],
        mirror_x=True,
    )

    # LowerLeg inner suit + sculpted shin greave
    body.add_cylinder_between(knee_pt, ankle_pt, shin_r * 0.92, shin_r * 0.72, segments=12, mat=mats["underSuit"], mirror_x=True)
    shin_a = (knee_pt[0], knee_pt[1], knee_z - 0.028 * h)
    shin_b = (ankle_pt[0], ankle_pt[1], ankle_z + 0.025 * h)
    body.add_cylinder_between(shin_a, shin_b, shin_r * 1.16, shin_r * 0.96, segments=12, mat=mats["armorBase"], mirror_x=True)

    # Optional Zephyr Calf Aero-Fins
    if mods.get("aero_fins", False):
        body.add_swept_fin(
            root_center=(ankle_pt[0] + shin_r * 0.52, ankle_pt[1] + shin_r * 0.62, (knee_z + ankle_z) * 0.52),
            root_chord=0.072 * h,
            root_thickness=0.016 * h,
            tip_offset=(0.032 * h, 0.095 * h, 0.062 * h),
            tip_chord=0.028 * h,
            tip_thickness=0.008 * h,
            mat=mats["primary"],
            mirror_x=True,
        )

    # Optional Colossus Dual Calf Hydraulic Shock Pistons
    if mods.get("calf_pistons", False):
        body.add_hydraulic_piston(
            p0=(ankle_pt[0] + shin_r * 0.95, ankle_pt[1] + shin_r * 0.75, ankle_z + 0.018 * h),
            p1=(knee_pt[0] + shin_r * 0.88, knee_pt[1] + shin_r * 0.65, knee_z - 0.018 * h),
            outer_radius=0.016 * h,
            housing_mat=mats["underSuit"],
            rod_mat=mats["accent"],
            collar_mat=mats["accent"],
            mirror_x=True,
        )

    # Ankle joint
    body.add_sphere_joint(ankle_pt, shin_r * 0.78, u_segments=10, v_rings=6, mat=mats["underSuit"], mirror_x=True)

    # 5. SOLID WATERTIGHT ATHLETIC RUNNING CLEATS / BOOTS (planted flat at Z = 0.0)
    foot_w = 0.066 * h * boot_s
    foot_len = 0.165 * h * boot_s
    foot_h = ankle_z * 0.95
    fx = ankle_pt[0]

    toe_y = -foot_len * 0.68
    mid_y = -foot_len * 0.12
    heel_y = foot_len * 0.36

    boot_rings = [
        # Toe tip (-Y)
        [
            (fx - foot_w * 0.34, toe_y, 0.006 * h),
            (fx + foot_w * 0.34, toe_y, 0.006 * h),
            (fx + foot_w * 0.30, toe_y + 0.010 * h, foot_h * 0.36),
            (fx - foot_w * 0.30, toe_y + 0.010 * h, foot_h * 0.36),
        ],
        # Forefoot ball
        [
            (fx - foot_w * 0.56, mid_y - foot_len * 0.24, 0.0),
            (fx + foot_w * 0.56, mid_y - foot_len * 0.24, 0.0),
            (fx + foot_w * 0.52, mid_y - foot_len * 0.20, foot_h * 0.68),
            (fx - foot_w * 0.52, mid_y - foot_len * 0.20, foot_h * 0.68),
        ],
        # Midfoot instep
        [
            (fx - foot_w * 0.48, mid_y + foot_len * 0.12, 0.008 * h if mods.get("blade_cleats") else 0.0),
            (fx + foot_w * 0.48, mid_y + foot_len * 0.12, 0.008 * h if mods.get("blade_cleats") else 0.0),
            (fx + foot_w * 0.48, mid_y + foot_len * 0.12, foot_h * 1.02),
            (fx - foot_w * 0.48, mid_y + foot_len * 0.12, foot_h * 1.02),
        ],
        # Heel counter (+Y)
        [
            (fx - foot_w * 0.50, heel_y, 0.0),
            (fx + foot_w * 0.50, heel_y, 0.0),
            (fx + foot_w * 0.46, heel_y, foot_h * 0.96),
            (fx - foot_w * 0.46, heel_y, foot_h * 0.96),
        ],
    ]
    body.add_loft_solid(boot_rings, mat=mats["armorBase"], smooth=False, mirror_x=True)

    # Solid watertight tread / heel sole pad planted flat on Z=0
    body.add_beveled_box(
        size=(foot_w * 1.04, foot_len * 0.44, 0.018 * h),
        center=(fx, mid_y - foot_len * 0.22, 0.009 * h),
        bevel=0.004 * h,
        mat=mats["underSuit"],
        mirror_x=True,
    )
    if mods.get("blade_cleats", False):
        # Zephyr solid watertight arched blade-inspired heel bridge (closed solid volume, zero open strips!)
        body.add_beveled_box(
            size=(foot_w * 0.92, foot_len * 0.34, 0.022 * h),
            center=(fx, heel_y + foot_len * 0.06, 0.011 * h),
            bevel=0.005 * h,
            mat=mats["primary"],
            mirror_x=True,
        )
        body.add_beveled_box(
            size=(foot_w * 0.72, foot_len * 0.26, 0.026 * h),
            center=(fx, heel_y + foot_len * 0.14, 0.032 * h),
            rot_deg=(28.0, 0.0, 0.0),
            bevel=0.005 * h,
            mat=mats["underSuit"],
            mirror_x=True,
        )
    else:
        body.add_beveled_box(
            size=(foot_w * 1.02, foot_len * 0.42, 0.020 * h),
            center=(fx, heel_y - foot_len * 0.04, 0.010 * h),
            bevel=0.004 * h,
            mat=mats["primary"],
            mirror_x=True,
        )

    # Rear heel KineticCore thruster emitter (+Y)
    core.add_beveled_box(
        size=(foot_w * 0.58, 0.018 * h, 0.026 * h),
        center=(fx, heel_y + 0.010 * h, 0.036 * h),
        bevel=0.004 * h,
        mat=core_mat,
        mirror_x=True,
    )

    body_obj = body.build_object(
        auto_smooth_deg=shade["autoSmoothAngleDeg"],
        grad_bottom=shade["vertexGradientBottom"],
        grad_top=shade["vertexGradientTop"],
        crevice_strength=shade["creviceAoStrength"],
    )
    core_obj = core.build_object(
        auto_smooth_deg=shade["autoSmoothAngleDeg"],
        grad_bottom=1.0,
        grad_top=1.0,
        crevice_strength=0.0,
    )

    objs = [body_obj, core_obj]
    pivot_rule = specs["modelsByKey"][asset_key].get("pivotRule", "bottom_center")
    # Uniform scaling preserves 100% undistorted heroic proportions while hitting exact target height (Z)
    fit_objects_to_target_bounds(objs, target_m, pivot_rule=pivot_rule, per_axis_exact=False)
    nm = verify_manifold_clean(objs)
    if nm != 0:
        raise RuntimeError(f"Generated character {asset_key} has {nm} non-manifold edges")
    return objs
