"""
Manifold-Safe Hard-Surface Primitive & Stylized Geometry Kit for Blender 4.x/5.x.

Every primitive helper appends strictly closed, outward-oriented, watertight
bmesh geometry with clean material slot tagging so nonManifoldEdges == 0 is
preserved before and after normalization/export.
"""
from __future__ import annotations

import math
from typing import Iterable, List, Sequence, Tuple

try:
    import bpy
    import bmesh
    from mathutils import Euler, Matrix, Vector
except ImportError:
    bpy = None
    bmesh = None
    Euler = None
    Matrix = None
    Vector = None


class StylizedMeshBuilder:
    """Builds a single clean, watertight hard-surface Blender mesh object."""

    def __init__(self, name: str, materials: Sequence[object] | None = None):
        if bpy is None or bmesh is None:
            raise RuntimeError("StylizedMeshBuilder requires Blender bpy/bmesh runtime")
        self.name = name
        self.bm = bmesh.new()
        self.materials: List[object] = list(materials) if materials else []
        self._mat_index_map = {m.name: idx for idx, m in enumerate(self.materials)}

    def mat_index(self, mat: object) -> int:
        if mat.name not in self._mat_index_map:
            self._mat_index_map[mat.name] = len(self.materials)
            self.materials.append(mat)
        return self._mat_index_map[mat.name]

    def _tag_faces(self, faces: Iterable[object], mat_idx: int, smooth: bool = True) -> None:
        for f in faces:
            f.material_index = mat_idx
            f.smooth = smooth

    def add_beveled_box(
        self,
        size: Tuple[float, float, float],
        center: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        rot_deg: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        bevel: float = 0.02,
        bevel_segments: int = 1,
        mat: object | None = None,
        smooth: bool = False,
        mirror_x: bool = False,
    ) -> None:
        """Add a closed, beveled rectangular solid (optionally mirrored across X=0)."""
        sx, sy, sz = size
        cx, cy, cz = center
        rx, ry, rz = rot_deg
        placements = [(cx, cy, cz, rx, ry, rz)]
        if mirror_x and abs(cx) > 1e-5:
            placements.append((-cx, cy, cz, rx, -ry, -rz))

        m_idx = self.mat_index(mat) if mat is not None else 0
        min_dim = min(abs(sx), abs(sy), abs(sz))
        safe_bevel = min(bevel, min_dim * 0.34) if bevel > 0.0 else 0.0

        for px, py, pz, arx, ary, arz in placements:
            tmp = bmesh.new()
            bmesh.ops.create_cube(tmp, size=1.0)
            bmesh.ops.scale(tmp, vec=(sx, sy, sz), verts=tmp.verts)
            if safe_bevel > 1e-5:
                bmesh.ops.bevel(
                    tmp,
                    geom=list(tmp.edges),
                    offset=safe_bevel,
                    offset_type="OFFSET",
                    segments=bevel_segments,
                    profile=0.5,
                    affect="EDGES",
                    clamp_overlap=True,
                )
            rot_m = Euler((math.radians(arx), math.radians(ary), math.radians(arz)), "XYZ").to_matrix().to_4x4()
            xform = Matrix.Translation((px, py, pz)) @ rot_m
            bmesh.ops.transform(tmp, matrix=xform, verts=tmp.verts)
            bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
            self._append_bmesh(tmp, m_idx, smooth=smooth)
            tmp.free()

    def add_loft_solid(
        self,
        rings: Sequence[Sequence[Tuple[float, float, float]]],
        mat: object | None = None,
        smooth: bool = True,
        mirror_x: bool = False,
    ) -> None:
        """Create a closed watertight lofted solid from ordered 3D cross-section rings."""
        if len(rings) < 2:
            raise ValueError("add_loft_solid requires at least 2 rings")
        n_pts = len(rings[0])
        if n_pts < 3:
            raise ValueError("Each loft ring requires at least 3 vertices")
        m_idx = self.mat_index(mat) if mat is not None else 0

        variants = [False, True] if mirror_x else [False]
        for do_mirror in variants:
            tmp = bmesh.new()
            ring_verts = []
            for ring in rings:
                if len(ring) != n_pts:
                    raise ValueError("All loft rings must have identical point count")
                pts = [(-p[0], p[1], p[2]) for p in ring] if do_mirror else list(ring)
                if do_mirror:
                    pts.reverse()
                ring_verts.append([tmp.verts.new(p) for p in pts])

            for r_i in range(len(ring_verts) - 1):
                r0 = ring_verts[r_i]
                r1 = ring_verts[r_i + 1]
                for i in range(n_pts):
                    j = (i + 1) % n_pts
                    tmp.faces.new((r0[i], r0[j], r1[j], r1[i]))

            # Cap bottom and top rings cleanly using fan to centroid for convex/star-shaped cross-sections
            for is_top, ring_v in ((False, ring_verts[0]), (True, ring_verts[-1])):
                centroid = sum((v.co for v in ring_v), Vector((0.0, 0.0, 0.0))) / float(n_pts)
                c_vert = tmp.verts.new(centroid)
                for i in range(n_pts):
                    j = (i + 1) % n_pts
                    if is_top:
                        tmp.faces.new((ring_v[i], ring_v[j], c_vert))
                    else:
                        tmp.faces.new((ring_v[j], ring_v[i], c_vert))

            bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
            self._append_bmesh(tmp, m_idx, smooth=smooth)
            tmp.free()

    def add_profile_loft(
        self,
        stations: Sequence[Tuple[float, float, float, float, float]],
        segments: int = 12,
        axis: str = "Z",
        squash_y_front: float = 1.0,
        mat: object | None = None,
        smooth: bool = True,
        mirror_x: bool = False,
    ) -> None:
        """Loft a smooth superellipse/oval solid along Z or Y axis.

        stations: list of (axis_pos, center_u, center_v, rad_u, rad_v)
          - When axis == 'Z': axis_pos=z, u=x, v=y
          - When axis == 'Y': axis_pos=y, u=x, v=z
        """
        rings = []
        for pos, cu, cv, ru, rv in stations:
            ring = []
            for k in range(segments):
                ang = (2.0 * math.pi * k) / segments
                ca = math.cos(ang)
                sa = math.sin(ang)
                # Subtle squaring for stylized athletic hard-surface feel
                u = cu + ru * (math.copysign(abs(ca) ** 0.88, ca))
                v_scale = squash_y_front if (axis == "Z" and sa < 0.0) else 1.0
                v = cv + rv * v_scale * (math.copysign(abs(sa) ** 0.88, sa))
                if axis == "Z":
                    ring.append((u, v, pos))
                else:
                    ring.append((u, pos, v))
            rings.append(ring)
        self.add_loft_solid(rings, mat=mat, smooth=smooth, mirror_x=mirror_x)

    def add_cylinder_between(
        self,
        p0: Tuple[float, float, float],
        p1: Tuple[float, float, float],
        r0: float,
        r1: float,
        segments: int = 12,
        bevel_caps: bool = True,
        mat: object | None = None,
        smooth: bool = True,
        mirror_x: bool = False,
    ) -> None:
        """Create a closed watertight tapered cylinder/capsule segment between p0 and p1."""
        v0 = Vector(p0)
        v1 = Vector(p1)
        vec = v1 - v0
        length = vec.length
        if length < 1e-5:
            return
        z_dir = vec.normalized()
        ref = Vector((0.0, 1.0, 0.0)) if abs(z_dir.y) < 0.9 else Vector((1.0, 0.0, 0.0))
        x_dir = ref.cross(z_dir).normalized()
        y_dir = z_dir.cross(x_dir).normalized()

        if bevel_caps and length > (r0 + r1) * 0.45:
            t_vals = [0.0, 0.07, 0.93, 1.0]
            r_vals = [r0 * 0.78, r0, r1, r1 * 0.78]
        else:
            t_vals = [0.0, 1.0]
            r_vals = [r0, r1]

        rings = []
        for t, rad in zip(t_vals, r_vals):
            c = v0.lerp(v1, t)
            ring = []
            for k in range(segments):
                ang = (2.0 * math.pi * k) / segments
                pt = c + (x_dir * math.cos(ang) + y_dir * math.sin(ang)) * rad
                ring.append((pt.x, pt.y, pt.z))
            rings.append(ring)

        self.add_loft_solid(rings, mat=mat, smooth=smooth, mirror_x=mirror_x)

    def add_sphere_joint(
        self,
        center: Tuple[float, float, float],
        radius: float | Tuple[float, float, float],
        u_segments: int = 10,
        v_rings: int = 6,
        mat: object | None = None,
        smooth: bool = True,
        mirror_x: bool = False,
    ) -> None:
        """Create a closed watertight ellipsoid joint ball."""
        if isinstance(radius, (int, float)):
            rx = ry = rz = float(radius)
        else:
            rx, ry, rz = float(radius[0]), float(radius[1]), float(radius[2])
        cx, cy, cz = center
        centers = [(cx, cy, cz)]
        if mirror_x and abs(cx) > 1e-5:
            centers.append((-cx, cy, cz))

        m_idx = self.mat_index(mat) if mat is not None else 0
        for px, py, pz in centers:
            tmp = bmesh.new()
            bmesh.ops.create_uvsphere(tmp, u_segments=u_segments, v_segments=v_rings, radius=1.0)
            bmesh.ops.scale(tmp, vec=(rx, ry, rz), verts=tmp.verts)
            bmesh.ops.translate(tmp, vec=(px, py, pz), verts=tmp.verts)
            bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
            self._append_bmesh(tmp, m_idx, smooth=smooth)
            tmp.free()

    def add_swept_fin(
        self,
        root_center: Tuple[float, float, float],
        root_chord: float,
        root_thickness: float,
        tip_offset: Tuple[float, float, float],
        tip_chord: float,
        tip_thickness: float,
        mat: object | None = None,
        smooth: bool = False,
        mirror_x: bool = False,
    ) -> None:
        """Create a solid watertight aerodynamic fin (zero thin open planes)."""
        rc = Vector(root_center)
        tc = rc + Vector(tip_offset)

        def _airfoil_ring(center_v: Vector, chord: float, thick: float) -> List[Tuple[float, float, float]]:
            # Elongated hexagonal airfoil cross-section oriented along Y (-Y leading edge, +Y trailing edge)
            hy = chord * 0.5
            ht = thick * 0.5
            pts = [
                (0.0, -hy, 0.0),
                (ht, -hy * 0.35, 0.0),
                (ht * 0.72, hy * 0.45, 0.0),
                (0.0, hy, 0.0),
                (-ht * 0.72, hy * 0.45, 0.0),
                (-ht, -hy * 0.35, 0.0),
            ]
            # Tilt thickness slightly perpendicular to span when fin extends mainly in X
            if abs(tip_offset[0]) > abs(tip_offset[2]):
                return [(center_v.x, center_v.y + py, center_v.z + px) for px, py, _ in pts]
            return [(center_v.x + px, center_v.y + py, center_v.z) for px, py, _ in pts]

        rings = [
            _airfoil_ring(rc, root_chord, root_thickness),
            _airfoil_ring(tc, tip_chord, tip_thickness),
        ]
        self.add_loft_solid(rings, mat=mat, smooth=smooth, mirror_x=mirror_x)

    def add_hydraulic_piston(
        self,
        p0: Tuple[float, float, float],
        p1: Tuple[float, float, float],
        outer_radius: float,
        housing_mat: object,
        rod_mat: object,
        collar_mat: object,
        mirror_x: bool = False,
    ) -> None:
        """Add a 3-part watertight stylized hydraulic shock piston assembly."""
        v0 = Vector(p0)
        v1 = Vector(p1)
        mid = v0.lerp(v1, 0.56)
        collar_a = v0.lerp(v1, 0.50)
        collar_b = v0.lerp(v1, 0.60)
        self.add_cylinder_between(tuple(v0), tuple(mid), outer_radius, outer_radius, segments=10, mat=housing_mat, mirror_x=mirror_x)
        self.add_cylinder_between(tuple(collar_a), tuple(collar_b), outer_radius * 1.18, outer_radius * 1.18, segments=10, mat=collar_mat, mirror_x=mirror_x)
        self.add_cylinder_between(tuple(mid), tuple(v1), outer_radius * 0.58, outer_radius * 0.58, segments=10, mat=rod_mat, mirror_x=mirror_x)

    def add_concentric_shock_ring(
        self,
        center_y: float,
        radius_inner: float,
        radius_outer: float,
        depth_y: float,
        flare_y: float = 0.0,
        segments: int = 12,
        mat: object | None = None,
        smooth: bool = False,
    ) -> None:
        """Add a closed, watertight hollow aerodynamic shockwave ring facing -Y.

        Builds a closed toroidal loop of 4-point beveled/chamfered cross-section profiles
        around the Y axis with zero open boundaries and zero non-manifold edges.
        """
        m_idx = self.mat_index(mat) if mat is not None else 0
        tmp = bmesh.new()
        hy = depth_y * 0.5
        # 4-point swept diamond/chamfered ring cross-section in (r, y_offset)
        r_mid = (radius_inner + radius_outer) * 0.5
        profile = [
            (radius_inner, -hy),
            (r_mid, -hy - flare_y * 0.35),
            (radius_outer, hy + flare_y),
            (r_mid, hy),
        ]
        n_prof = len(profile)
        rings_v = []
        for s_i in range(segments):
            ang = (2.0 * math.pi * s_i) / float(segments)
            ca = math.cos(ang)
            sa = math.sin(ang)
            ring = []
            for r_val, y_off in profile:
                ring.append(tmp.verts.new((ca * r_val, center_y + y_off, sa * r_val)))
            rings_v.append(ring)

        for s_i in range(segments):
            r0 = rings_v[s_i]
            r1 = rings_v[(s_i + 1) % segments]
            for p_i in range(n_prof):
                p_j = (p_i + 1) % n_prof
                tmp.faces.new((r0[p_i], r0[p_j], r1[p_j], r1[p_i]))

        bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
        self._append_bmesh(tmp, m_idx, smooth=smooth)
        tmp.free()

    def _append_bmesh(self, src: object, mat_idx: int, smooth: bool = True) -> None:
        vert_map = {}
        for v in src.verts:
            vert_map[v.index] = self.bm.verts.new(v.co)
        for f in src.faces:
            try:
                nf = self.bm.faces.new([vert_map[v.index] for v in f.verts])
                nf.material_index = mat_idx
                nf.smooth = smooth
            except ValueError:
                pass

    def build_object(
        self,
        collection: object | None = None,
        auto_smooth_deg: float = 38.0,
        grad_bottom: float = 0.84,
        grad_top: float = 1.04,
        crevice_strength: float = 0.14,
        add_uvs: bool = True,
    ) -> object:
        """Finalize bmesh into a clean Blender object with origin at (0,0,0), UVs, and vertex shading."""
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        mesh = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(mesh)
        self.bm.free()

        for mat in self.materials:
            mesh.materials.append(mat)

        obj = bpy.data.objects.new(self.name, mesh)
        target_col = collection or bpy.context.scene.collection
        target_col.objects.link(obj)
        obj.location = (0.0, 0.0, 0.0)
        obj.rotation_euler = (0.0, 0.0, 0.0)
        obj.scale = (1.0, 1.0, 1.0)

        apply_stylized_vertex_shading(
            obj,
            grad_bottom=grad_bottom,
            grad_top=grad_top,
            crevice_strength=crevice_strength,
        )
        apply_auto_smooth(obj, angle_deg=auto_smooth_deg)
        if add_uvs:
            smart_uv_project(obj)
        return obj


def apply_auto_smooth(obj: object, angle_deg: float = 38.0) -> None:
    """Apply clean Auto-Smooth normals compatible with Blender 4.x and 5.x."""
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    angle_rad = math.radians(angle_deg)
    if hasattr(bpy.ops.object, "shade_smooth_by_angle"):
        bpy.ops.object.shade_smooth_by_angle(angle=angle_rad, keep_sharp_edges=True)
    elif hasattr(bpy.ops.object, "shade_auto_smooth"):
        bpy.ops.object.shade_auto_smooth(angle=angle_rad)
    else:
        bpy.ops.object.shade_smooth()


def apply_stylized_vertex_shading(
    obj: object,
    grad_bottom: float = 0.84,
    grad_top: float = 1.04,
    crevice_strength: float = 0.14,
) -> None:
    """Bake subtle stylized top-down gradient + downward-normal AO into 'Col' vertex colors.

    Survives glTF 2.0 export/import cleanly for bright Neo-Arcade readability without noisy textures.
    """
    mesh = obj.data
    if len(mesh.vertices) == 0:
        return

    zs = [v.co.z for v in mesh.vertices]
    z_min = min(zs)
    z_span = max(max(zs) - z_min, 1e-5)

    col_attr = mesh.color_attributes.get("Col")
    if col_attr is None:
        col_attr = mesh.color_attributes.new(name="Col", type="BYTE_COLOR", domain="CORNER")

    for poly in mesh.polygons:
        # Subtle stylized AO: slightly darken downward-facing underside faces
        nz = poly.normal.z
        underside_shade = 1.0 - crevice_strength * max(0.0, -nz)
        top_lift = 1.0 + 0.04 * max(0.0, nz)
        for loop_idx in poly.loop_indices:
            v_idx = mesh.loops[loop_idx].vertex_index
            v = mesh.vertices[v_idx]
            t = (v.co.z - z_min) / z_span
            grad = grad_bottom + (grad_top - grad_bottom) * (t ** 0.85)
            val = max(0.55, min(1.0, grad * underside_shade * top_lift))
            col_attr.data[loop_idx].color = (val, val, val, 1.0)


def smart_uv_project(obj: object, angle_limit_deg: float = 66.0) -> None:
    """Run clean non-overlapping Smart UV Project on a mesh object."""
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(angle_limit_deg), island_margin=0.02)
    bpy.ops.object.mode_set(mode="OBJECT")


def compute_world_bounds(objs: Sequence[object]) -> Tuple[Vector, Vector]:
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


def fit_objects_to_target_bounds(
    objs: Sequence[object],
    target_meters: Tuple[float, float, float],
    pivot_rule: str = "bottom_center",
    per_axis_exact: bool = True,
) -> None:
    """Scale and align generated mesh objects to exact target Blender (X, Y, Z) meters.

    Applies all transforms directly into vertex coordinates with object origins strictly at (0,0,0)
    so downstream multi-object normalization in blender_normalize_roblox.py has zero drift.
    """
    min_v, max_v = compute_world_bounds(objs)
    cur = max_v - min_v
    tx, ty, tz = target_meters

    if per_axis_exact:
        sx = tx / max(cur.x, 1e-6)
        sy = ty / max(cur.y, 1e-6)
        sz = tz / max(cur.z, 1e-6)
    else:
        u = max(tx, ty, tz) / max(cur.x, cur.y, cur.z, 1e-6)
        sx = sy = sz = u

    center = (min_v + max_v) * 0.5
    base_z = center.z if pivot_rule == "center_of_mass" else min_v.z

    for obj in objs:
        for v in obj.data.vertices:
            v.co.x = (v.co.x - center.x) * sx
            v.co.y = (v.co.y - center.y) * sy
            v.co.z = (v.co.z - base_z) * sz
        obj.data.update()
        obj.location = (0.0, 0.0, 0.0)
        obj.rotation_euler = (0.0, 0.0, 0.0)
        obj.scale = (1.0, 1.0, 1.0)


def verify_manifold_clean(objs: Sequence[object]) -> int:
    """Return total non-manifold edges across objects after remove_doubles(0.0001)."""
    non_manifold = 0
    for obj in objs:
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.mesh.remove_doubles(threshold=0.0001)
        bpy.ops.mesh.normals_make_consistent(inside=False)
        bm = bmesh.from_edit_mesh(obj.data)
        non_manifold += sum(1 for e in bm.edges if not e.is_manifold)
        bpy.ops.object.mode_set(mode="OBJECT")
    return non_manifold
