#!/usr/bin/env python3
"""
Parameterized Blender 3D Asset Normalization & QA Gate Script for Roblox Studio.
Phase 4A Ready:
  - Normalizes scale to ASSET_HANDOFF.json boundingBoxStuds * studToMeterRatio
  - Verifies dimensionsWithin1Pct & originCheck (bottom_center / center_of_mass within 0.01m)
  - Records forwardAxisExpected (default -Y)
  - Renders 4-angle turntable PNGs (_front.png, _side.png, _back.png, _three_quarter.png)
  - Hard-fails status if triangles > cap, nonManifoldEdges > 0, or originCheck != PASS.

Usage (headless):
  blender --background --python tools/blender_normalize_roblox.py -- \
    --handoff docs/10_project_blueprints/06_ASSET_HANDOFF.json \
    --asset-key char_vanguard_r15 \
    --input assets_raw/raw_3d/char_vanguard_r15.glb \
    --export-dir assets_raw/3d_exports \
    --preview-dir assets_raw/previews
"""
import argparse
import json
import sys
from pathlib import Path

try:
    import bpy
    import bmesh
    from mathutils import Vector
except ImportError:
    bpy = None


def parse_args():
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1:]
    else:
        argv = []
    parser = argparse.ArgumentParser(description="Normalize 3D mesh for Roblox per ASSET_HANDOFF.json")
    parser.add_argument("--handoff", required=True, help="Path to ASSET_HANDOFF.json")
    parser.add_argument("--asset-key", required=True, help="logicalKey inside ASSET_HANDOFF.json")
    parser.add_argument("--input", required=True, help="Input .glb/.fbx/.obj file")
    parser.add_argument("--export-dir", default="assets_raw/3d_exports")
    parser.add_argument("--preview-dir", default="assets_raw/previews")
    parser.add_argument("--skip-render", action="store_true")
    return parser.parse_args(argv)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def import_mesh(filepath: Path):
    ext = filepath.suffix.lower()
    if ext in (".glb", ".gltf"):
        bpy.ops.import_scene.gltf(filepath=str(filepath))
    elif ext == ".fbx":
        bpy.ops.import_scene.fbx(filepath=str(filepath))
    elif ext == ".obj":
        bpy.ops.wm.obj_import(filepath=str(filepath))
    else:
        raise ValueError(f"Unsupported input format: {ext}")


def get_mesh_objects():
    return [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]


def world_bounds(objs):
    min_v = Vector((float("inf"), float("inf"), float("inf")))
    max_v = Vector((float("-inf"), float("-inf"), float("-inf")))
    for obj in objs:
        for corner in obj.bound_box:
            wc = obj.matrix_world @ Vector(corner)
            min_v.x = min(min_v.x, wc.x)
            min_v.y = min(min_v.y, wc.y)
            min_v.z = min(min_v.z, wc.z)
            max_v.x = max(max_v.x, wc.x)
            max_v.y = max(max_v.y, wc.y)
            max_v.z = max(max_v.z, wc.z)
    return min_v, max_v


def count_triangles(objs) -> int:
    total = 0
    depsgraph = bpy.context.evaluated_depsgraph_get()
    for obj in objs:
        eval_obj = obj.evaluated_get(depsgraph)
        mesh = eval_obj.to_mesh()
        mesh.calc_loop_triangles()
        total += len(mesh.loop_triangles)
        eval_obj.to_mesh_clear()
    return total


def check_and_clean_topology(objs):
    non_manifold_edges = 0
    for obj in objs:
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.mesh.remove_doubles(threshold=0.0001)
        bpy.ops.mesh.normals_make_consistent(inside=False)
        bm = bmesh.from_edit_mesh(obj.data)
        non_manifold_edges += sum(1 for e in bm.edges if not e.is_manifold)
        bpy.ops.object.mode_set(mode="OBJECT")
    return non_manifold_edges


def normalize_scale_and_pivot(objs, target_meters: Vector, pivot_rule: str):
    min_v, max_v = world_bounds(objs)
    current_size = max_v - min_v
    max_cur = max(current_size.x, current_size.y, current_size.z, 1e-6)
    max_tgt = max(target_meters.x, target_meters.y, target_meters.z)
    uniform_scale = max_tgt / max_cur

    for obj in objs:
        obj.scale = (obj.scale.x * uniform_scale, obj.scale.y * uniform_scale, obj.scale.z * uniform_scale)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objs:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)

    min_v, max_v = world_bounds(objs)
    center = (min_v + max_v) * 0.5
    if pivot_rule == "center_of_mass":
        shift = -center
    else:
        shift = Vector((-center.x, -center.y, -min_v.z))

    for obj in objs:
        obj.location += shift
    bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)


def evaluate_origin_check(min_v: Vector, max_v: Vector, pivot_rule: str, tol_m: float = 0.01) -> str:
    center = (min_v + max_v) * 0.5
    if pivot_rule == "center_of_mass":
        ok = (abs(center.x) <= tol_m and abs(center.y) <= tol_m and abs(center.z) <= tol_m)
    else:
        ok = (abs(center.x) <= tol_m and abs(center.y) <= tol_m and abs(min_v.z) <= tol_m)
    return "PASS" if ok else "FAIL"


def evaluate_dimensions_within_1pct(final_size_m: Vector, target_meters: Vector) -> bool:
    max_final = max(final_size_m.x, final_size_m.y, final_size_m.z)
    max_target = max(target_meters.x, target_meters.y, target_meters.z, 1e-6)
    rel_err = abs(max_final - max_target) / max_target
    return rel_err <= 0.01


def evaluate_per_axis_error_pct(final_size_m: Vector, target_meters: Vector) -> dict:
    def _axis_err(final_val: float, target_val: float) -> float:
        denom = max(abs(target_val), 1e-6)
        return round((abs(final_val - target_val) / denom) * 100.0, 3)

    return {
        "x": _axis_err(final_size_m.x, target_meters.x),
        "y": _axis_err(final_size_m.y, target_meters.y),
        "z": _axis_err(final_size_m.z, target_meters.z),
    }


def enforce_triangle_budget(objs, max_tris: int):
    tris = count_triangles(objs)
    if tris <= max_tris or tris == 0:
        return tris
    ratio = max(0.05, (max_tris * 0.95) / float(tris))
    for obj in objs:
        mod = obj.modifiers.new(name="RobloxDecimate", type="DECIMATE")
        mod.ratio = ratio
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=mod.name)
    return count_triangles(objs)


def export_asset(export_path: Path, fmt: str, is_rigged: bool):
    export_path.parent.mkdir(parents=True, exist_ok=True)
    if fmt == "glb":
        bpy.ops.export_scene.gltf(filepath=str(export_path), export_format="GLB")
    elif fmt == "fbx":
        bpy.ops.export_scene.fbx(
            filepath=str(export_path),
            path_mode="COPY",
            embed_textures=True,
            apply_scale_options="FBX_SCALE_UNITS",
            add_leaf_bones=False if is_rigged else True,
        )
    else:
        raise ValueError(f"Unsupported export format: {fmt}")


def render_turntable_4_angles(objs, preview_dir: Path, asset_key: str):
    preview_dir.mkdir(parents=True, exist_ok=True)
    min_v, max_v = world_bounds(objs)
    center = (min_v + max_v) * 0.5
    extent = max_v - min_v
    radius = max(extent.length * 0.5, 0.5)

    scene = bpy.context.scene
    # Clean neutral studio world backdrop so Orbital White & Dark Slate both pop cleanly
    world = bpy.data.worlds.new("TurntableStudioWorld")
    scene.world = world
    if getattr(world, "node_tree", None) is None and hasattr(world, "use_nodes"):
        world.use_nodes = True
    bg_node = next((n for n in world.node_tree.nodes if n.type == "BACKGROUND"), None)
    if bg_node is not None:
        bg_node.inputs["Color"].default_value = (0.16, 0.19, 0.24, 1.0)
        bg_node.inputs["Strength"].default_value = 1.15

    cam_data = bpy.data.cameras.new("TurntableCam")
    cam_data.lens = 50.0
    cam_data.clip_start = 0.05
    cam_data.clip_end = max(500.0, radius * 25.0)
    cam_obj = bpy.data.objects.new("TurntableCam", cam_data)
    scene.collection.objects.link(cam_obj)
    scene.camera = cam_obj

    def _add_aimed_sun(name: str, energy: float, pos: Vector, color=(1.0, 1.0, 1.0)):
        ld = bpy.data.lights.new(name=name, type="SUN")
        ld.energy = energy
        ld.color = color
        lo = bpy.data.objects.new(name=name, object_data=ld)
        lo.location = center + pos
        lo.rotation_euler = (center - lo.location).to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(lo)

    _add_aimed_sun("KeyLight", 2.8, Vector((radius * 2.2, -radius * 2.4, radius * 2.8)), (1.0, 0.98, 0.95))
    _add_aimed_sun("FillLight", 1.4, Vector((-radius * 2.4, -radius * 1.4, radius * 1.6)), (0.88, 0.94, 1.0))
    _add_aimed_sun("RimLight", 1.8, Vector((-radius * 1.2, radius * 2.6, radius * 2.0)), (0.92, 0.96, 1.0))

    engines = [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items]
    preferred_engines = ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE", "CYCLES")
    scene.render.engine = next((eng for eng in preferred_engines if eng in engines), "CYCLES")
    scene.render.resolution_x = 1024
    scene.render.resolution_y = 1024
    if hasattr(scene.view_settings, "view_transform"):
        try:
            scene.view_settings.view_transform = "AgX"
        except TypeError:
            pass

    # Compute clean framing distance for 50mm lens (~39.6 deg vertical FOV)
    dist = max(radius * 3.15, max(extent.x, extent.y, extent.z) * 1.65)
    # Blender forward is -Y -> front camera sits on -Y looking toward +Y
    angles = [
        ("front", Vector((0.0, -dist, extent.z * 0.12))),
        ("side", Vector((dist, 0.0, extent.z * 0.12))),
        ("back", Vector((0.0, dist, extent.z * 0.12))),
        ("three_quarter", Vector((dist * 0.72, -dist * 0.72, dist * 0.34))),
    ]

    rendered_files = []
    for suffix, offset in angles:
        out_file = preview_dir / f"{asset_key}_{suffix}.png"
        cam_obj.location = center + offset
        direction = center - cam_obj.location
        cam_obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = str(out_file)
        bpy.ops.render.render(write_still=True)
        rendered_files.append(str(out_file))

    return rendered_files


def main():
    if bpy is None:
        print(json.dumps({"status": "ERROR", "reason": "Must run inside Blender (`blender --background --python ...`)"}))
        sys.exit(1)

    args = parse_args()
    handoff = json.loads(Path(args.handoff).read_text(encoding="utf-8"))
    ratio = float(handoff.get("studToMeterRatio", 0.28))
    spec = next((m for m in handoff.get("models", []) if m["logicalKey"] == args.asset_key), None)
    if not spec:
        print(json.dumps({"status": "ERROR", "reason": f"Asset key not found in handoff: {args.asset_key}"}))
        sys.exit(2)

    clear_scene()
    import_mesh(Path(args.input))
    objs = get_mesh_objects()
    if not objs:
        print(json.dumps({"status": "ERROR", "reason": "No mesh objects found in input file"}))
        sys.exit(3)

    bbox = spec["boundingBoxStuds"]
    target_meters = Vector((bbox["x"] * ratio, bbox["z"] * ratio, bbox["y"] * ratio))
    pivot_rule = spec.get("pivotRule", "bottom_center")
    forward_axis = spec.get("forwardAxisBlender", "-Y")

    normalize_scale_and_pivot(objs, target_meters, pivot_rule)
    check_and_clean_topology(objs)
    hard_cap = min(int(spec["maxTriangles"]), 20000)
    final_tris = enforce_triangle_budget(objs, hard_cap)
    # TASK-041 [P2-2]: Re-run topology check AFTER Decimate so post-decimation non-manifold edges fail G-ASSET3D
    non_manifold = check_and_clean_topology(objs)

    min_v, max_v = world_bounds(objs)
    final_size_m = max_v - min_v
    origin_check = evaluate_origin_check(min_v, max_v, pivot_rule, tol_m=0.01)
    dims_within_1pct = evaluate_dimensions_within_1pct(final_size_m, target_meters)
    per_axis_error_pct = evaluate_per_axis_error_pct(final_size_m, target_meters)

    fmt = spec.get("exportFormat", "glb")
    export_path = Path(args.export_dir) / f"{args.asset_key}.{fmt}"
    is_rigged = spec.get("rigType", "none") != "none"

    # Reconcile A-Pose wingspan vs standing height for rigged characters (TASK-042B [ART-FIX-3])
    final_studs_x = round(final_size_m.x / ratio, 3)
    final_studs_y = round(final_size_m.z / ratio, 3)
    final_studs_z = round(final_size_m.y / ratio, 3)
    rig_metrics = {}
    rig_checks_ok = True
    if is_rigged:
        height_err_pct = round((abs(final_studs_y - float(bbox["y"])) / max(float(bbox["y"]), 1e-6)) * 100.0, 3)
        max_wingspan = spec.get("aPoseMaxWingspanStuds")
        wingspan_ok = True if max_wingspan is None else (final_studs_x <= float(max_wingspan) + 1e-3)
        rig_metrics = {
            "heightErrorPct": height_err_pct,
            "aPoseWingspanStuds": final_studs_x,
            "aPoseMaxWingspanStuds": max_wingspan,
            "aPoseWingspanWithinSpec": wingspan_ok,
        }
        rig_checks_ok = (height_err_pct <= 1.0) and wingspan_ok

    embedded_textures = [
        {"name": img.name, "width": int(img.size[0]), "height": int(img.size[1])}
        for img in bpy.data.images
        if img.size[0] > 0 and img.size[1] > 0
    ]

    export_asset(export_path, fmt, is_rigged)

    preview_files = []
    if not args.skip_render:
        preview_files = render_turntable_4_angles(objs, Path(args.preview_dir), args.asset_key)

    passed = (
        (final_tris <= hard_cap)
        and (non_manifold == 0)
        and (origin_check == "PASS")
        and dims_within_1pct
        and rig_checks_ok
    )
    report = {
        "gate": "G-ASSET3D",
        "assetKey": args.asset_key,
        "status": "PASS" if passed else "FAIL",
        "triangles": final_tris,
        "triangleBudget": hard_cap,
        "nonManifoldEdges": non_manifold,
        "watertightStatus": "PASS" if non_manifold == 0 else "FAIL_NON_MANIFOLD",
        "originCheck": origin_check,
        "dimensionsWithin1Pct": dims_within_1pct,
        "perAxisErrorPct": per_axis_error_pct,
        **rig_metrics,
        "forwardAxisExpected": forward_axis,
        "finalDimensionsMeters": {"x": round(final_size_m.x, 4), "y": round(final_size_m.y, 4), "z": round(final_size_m.z, 4)},
        "finalDimensionsStuds": {"x": final_studs_x, "y": final_studs_y, "z": final_studs_z},
        "pivotRule": pivot_rule,
        "embeddedTextures": embedded_textures,
        "exportedFile": str(export_path),
        "previewFiles": preview_files,
    }
    print(json.dumps(report, indent=2))
    if not passed:
        sys.exit(4)


if __name__ == "__main__":
    main()
