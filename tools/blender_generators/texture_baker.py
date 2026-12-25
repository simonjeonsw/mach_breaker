"""
Reusable Roblox-Safe Diffuse Albedo Texture Baker for Blender 4.x/5.x.

Bakes stylized Principled BSDF Base Color (including vertex-color top-down
gradient shading and subtle Cycles geometric Ambient Occlusion) into a packed
PNG image texture sized strictly from ASSET_HANDOFF.json (`maxTexturePx`),
then wires the Image Texture directly into `Principled BSDF -> Base Color`
before GLB export so Roblox Studio preserves 100% of stylized shading without
relying on glTF COLOR_0 vertex colors.

Emissive materials (e.g., `KineticCore`, visors, glowing ribs) remain crisp
and isolated so runtime color tinting (`EntityVisualAdapter.SetVisualColor`)
continues to work untouched.
"""
from __future__ import annotations

from pathlib import Path
from typing import Dict, List, Sequence, Tuple

try:
    import bpy
except ImportError:
    bpy = None


def _is_emissive_material(mat: object) -> bool:
    """Return True if material is KineticCore or uses Emission Strength > 0."""
    if mat is None:
        return True
    if mat.name == "KineticCore":
        return True
    nt = getattr(mat, "node_tree", None)
    if nt is None:
        return False
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None:
        return False
    em_input = bsdf.inputs.get("Emission Strength")
    return bool(em_input is not None and float(em_input.default_value) > 0.01)


def _find_principled(mat: object) -> object | None:
    nt = getattr(mat, "node_tree", None)
    if nt is None:
        return None
    return next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)


def _ensure_cycles_engine(scene: object) -> str:
    prev_engine = scene.render.engine
    scene.render.engine = "CYCLES"
    if hasattr(scene, "cycles"):
        scene.cycles.device = "CPU"
        scene.cycles.samples = 8
        if hasattr(scene.cycles, "use_denoising"):
            scene.cycles.use_denoising = False
    return prev_engine


def bake_asset_albedo_texture(
    objs: Sequence[object],
    asset_key: str,
    texture_size: int,
    texture_out_dir: Path,
    ao_strength: float = 0.14,
    ao_distance: float = 0.25,
    bake_margin: int = 8,
    skip_object_names: Sequence[str] = ("KineticCore",),
) -> Path:
    """Bake diffuse albedo + top-down gradient + subtle crevice AO into a packed PNG.

    Saves `<texture_out_dir>/<asset_key>_albedo.png`, packs the image into Blender
    for GLB embedding, and rewires all non-emissive materials on baked objects
    to sample the baked `ShaderNodeTexImage` directly into `Principled BSDF -> Base Color`.
    """
    if bpy is None:
        raise RuntimeError("bake_asset_albedo_texture requires Blender bpy runtime")

    scene = bpy.context.scene
    target_objs = [
        o for o in objs
        if o.type == "MESH" and o.name not in skip_object_names and len(o.data.polygons) > 0
    ]
    if not target_objs:
        raise ValueError(f"No bakeable mesh objects found for {asset_key}")

    texture_out_dir.mkdir(parents=True, exist_ok=True)
    png_path = (texture_out_dir / f"{asset_key}_albedo.png").resolve()

    img_name = f"{asset_key}_albedo"
    old_img = bpy.data.images.get(img_name)
    if old_img is not None:
        bpy.data.images.remove(old_img)
    img = bpy.data.images.new(name=img_name, width=int(texture_size), height=int(texture_size), alpha=False)
    img.colorspace_settings.name = "sRGB"

    # Collect unique materials assigned to target objects
    unique_mats: List[object] = []
    seen = set()
    for obj in target_objs:
        for slot in obj.material_slots:
            mat = slot.material
            if mat is not None and mat.name not in seen:
                seen.add(mat.name)
                unique_mats.append(mat)

    # Temporarily zero Metallic (so Cycles DIFFUSE color-only captures full metallic albedo!)
    # and splice subtle geometric AO into non-emissive materials during bake.
    saved_metallic: Dict[str, float] = {}
    temp_bake_nodes: List[Tuple[object, List[object]]] = []
    bake_tex_nodes: Dict[str, object] = {}

    for mat in unique_mats:
        nt = getattr(mat, "node_tree", None)
        bsdf = _find_principled(mat)
        if nt is None or bsdf is None:
            continue

        created_nodes: List[object] = []

        # Create target image texture node and make it active for Cycles bake
        tex_node = nt.nodes.new("ShaderNodeTexImage")
        tex_node.image = img
        tex_node.location = (-520, -240)
        nt.nodes.active = tex_node
        bake_tex_nodes[mat.name] = tex_node

        if not _is_emissive_material(mat):
            met_in = bsdf.inputs.get("Metallic")
            if met_in is not None:
                saved_metallic[mat.name] = float(met_in.default_value)
                met_in.default_value = 0.0

            # Splice subtle Cycles Ambient Occlusion for crisp hard-surface crevice definition
            if ao_strength > 0.0:
                ao_node = nt.nodes.new("ShaderNodeAmbientOcclusion")
                ao_node.samples = 8
                ao_node.inputs["Distance"].default_value = ao_distance
                ao_node.location = (-260, -140)

                ao_mix = nt.nodes.new("ShaderNodeMix")
                ao_mix.data_type = "RGBA"
                ao_mix.blend_type = "MULTIPLY"
                ao_mix.inputs["Factor"].default_value = ao_strength
                ao_mix.location = (20, 120)

                base_in = bsdf.inputs["Base Color"]
                if base_in.is_linked:
                    orig_socket = base_in.links[0].from_socket
                    nt.links.remove(base_in.links[0])
                    nt.links.new(orig_socket, ao_mix.inputs["A"])
                else:
                    ao_mix.inputs["A"].default_value = tuple(base_in.default_value)

                nt.links.new(ao_node.outputs["AO"], ao_mix.inputs["B"])
                nt.links.new(ao_mix.outputs["Result"], base_in)
                created_nodes.extend([ao_node, ao_mix])

        temp_bake_nodes.append((mat, created_nodes))

    prev_engine = _ensure_cycles_engine(scene)
    try:
        scene.render.bake.use_pass_direct = False
        scene.render.bake.use_pass_indirect = False
        scene.render.bake.use_pass_color = True
        scene.render.bake.use_clear = True

        bpy.ops.object.select_all(action="DESELECT")
        for obj in target_objs:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = target_objs[0]

        bpy.ops.object.bake(type="DIFFUSE", margin=bake_margin)
    finally:
        scene.render.engine = prev_engine

    # Save PNG to disk and pack into Blender data block for self-contained GLB export
    img.filepath_raw = str(png_path)
    img.file_format = "PNG"
    img.save()
    img.pack()

    # Rewire non-emissive materials to use ONLY the baked PNG texture directly -> Principled BSDF Base Color
    # and restore exact original Metallic values; leave emissive materials (Visor / KineticCore / glows) clean!
    for mat, created_nodes in temp_bake_nodes:
        nt = mat.node_tree
        bsdf = _find_principled(mat)
        tex_node = bake_tex_nodes.get(mat.name)
        if nt is None or bsdf is None:
            continue

        if _is_emissive_material(mat):
            if tex_node is not None and tex_node.name in nt.nodes:
                nt.nodes.remove(tex_node)
            continue

        if mat.name in saved_metallic and "Metallic" in bsdf.inputs:
            bsdf.inputs["Metallic"].default_value = saved_metallic[mat.name]

        # Remove old procedural VertexColor / Mix / temporary AO nodes so GLB exports pure Image Texture!
        keep_names = {bsdf.name}
        out_node = next((n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"), None)
        if out_node is not None:
            keep_names.add(out_node.name)
        if tex_node is not None:
            keep_names.add(tex_node.name)

        for node in list(nt.nodes):
            if node.name not in keep_names:
                nt.nodes.remove(node)

        if tex_node is not None:
            tex_node.location = (-260, 120)
            nt.links.new(tex_node.outputs["Color"], bsdf.inputs["Base Color"])

    return png_path
