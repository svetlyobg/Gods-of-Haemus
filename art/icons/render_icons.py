"""Render 128x128 transparent PNG HUD icons for Gods of Haemus from existing .blend models."""
import math
import os
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

REPO = "C:/Users/Svet/Documents/GitHub/Gods-of-Haemus"
ICON_OUT_DIR = f"{REPO}/game/assets/icons"
ICON_ART_DIR = f"{REPO}/art/icons"
ICON_RENDER_DIR = f"{ICON_ART_DIR}/renders"

# Neutral warm gold #c9a24a (sRGB 201,162,74 -> linear) for Thr_Team in icons ONLY
ICON_TEAM_GOLD = (0.5841, 0.3613, 0.0685, 1.0)


def setup_icon_render_settings():
    scene = bpy.context.scene
    scene.render.engine = 'BLENDER_EEVEE'
    scene.render.resolution_x = 128
    scene.render.resolution_y = 128
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = 'PNG'
    scene.render.image_settings.color_mode = 'RGBA'
    if scene.world is None:
        scene.world = bpy.data.worlds.new("World")
    scene.world.use_nodes = True
    bg = next((n for n in scene.world.node_tree.nodes if n.type == 'BACKGROUND'), None)
    if bg:
        bg.inputs[0].default_value = (0.65, 0.70, 0.78, 1.0)
        bg.inputs[1].default_value = 0.85


def clear_studio_lights_and_ground(keep_root):
    """Hide/remove ground plinths and existing lights so icon lighting is 100% uniform."""
    keep_set = {keep_root}
    for o in bpy.data.objects:
        p = o.parent
        while p is not None:
            if p == keep_root:
                keep_set.add(o)
                break
            p = p.parent

    for o in list(bpy.data.objects):
        if o not in keep_set:
            if o.type in ('MESH', 'LIGHT', 'CAMERA'):
                o.hide_render = True
                o.hide_viewport = True

    # Add uniform 3-point flat sun lighting matching existing renders
    def add_sun(name, energy, color, rot_deg):
        ld = bpy.data.lights.new(name, type='SUN')
        ld.energy = energy
        ld.color = color
        ld.angle = math.radians(4.0)
        lo = bpy.data.objects.new(name, ld)
        lo.rotation_euler = tuple(math.radians(a) for a in rot_deg)
        bpy.context.scene.collection.objects.link(lo)
        return lo

    add_sun("Icon_Key",  3.2, (1.0, 0.96, 0.88), (46, 0, -34))
    add_sun("Icon_Fill", 1.1, (0.82, 0.88, 1.0), (58, 0, 128))
    add_sun("Icon_Rim",  0.8, (1.0, 0.94, 0.84), (52, 0, 180))


def override_team_material():
    if "Thr_Team" in bpy.data.materials:
        m = bpy.data.materials["Thr_Team"]
        if m.use_nodes:
            bsdf = next((n for n in m.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'), None)
            if bsdf:
                bsdf.inputs["Base Color"].default_value = ICON_TEAM_GOLD
                bsdf.inputs["Roughness"].default_value = 0.72
                bsdf.inputs["Metallic"].default_value = 0.10


def frame_ortho_camera(root, azim_deg, elev_deg, fill_ratio=0.82, hide_names=()):
    """Compute exact orthographic camera framing so visible meshes fill ~82% of the 128x128 icon."""
    for hname in hide_names:
        if hname in bpy.data.objects:
            bpy.data.objects[hname].hide_render = True
            bpy.data.objects[hname].hide_viewport = True

    bpy.context.view_layer.update()
    pts = []
    for o in bpy.data.objects:
        if o.type == 'MESH' and not o.hide_render:
            p = o.parent
            is_child = False
            while p is not None:
                if p == root:
                    is_child = True
                    break
                p = p.parent
            if is_child:
                for v in o.data.vertices:
                    pts.append(o.matrix_world @ v.co)

    az = math.radians(azim_deg)
    el = math.radians(elev_deg)
    # Camera looks from view_dir toward origin
    view_dir = Vector((
        math.sin(az) * math.cos(el),
        -math.cos(az) * math.cos(el),
        math.sin(el),
    )).normalized()

    # Build camera basis (right, up, forward=-view_dir)
    cam_rot = (-view_dir).to_track_quat('-Z', 'Y').to_matrix()
    cam_right = cam_rot @ Vector((1, 0, 0))
    cam_up = cam_rot @ Vector((0, 1, 0))

    # Project all vertices onto camera right & up axes for exact tight framing
    us = [p.dot(cam_right) for p in pts]
    vs = [p.dot(cam_up) for p in pts]
    u_mid = 0.5 * (min(us) + max(us))
    v_mid = 0.5 * (min(vs) + max(vs))
    span = max(max(us) - min(us), max(vs) - min(vs))

    # World-space center of projected bounding box
    w_mean_depth = sum(p.dot(view_dir) for p in pts) / len(pts)
    center = cam_right * u_mid + cam_up * v_mid + view_dir * w_mean_depth

    cam_data = bpy.data.cameras.new("Icon_Camera")
    cam_data.type = 'ORTHO'
    cam_data.ortho_scale = span / fill_ratio
    cam_data.clip_start = 0.1
    cam_data.clip_end = 100.0
    cam_obj = bpy.data.objects.new("Icon_Camera", cam_data)
    cam_obj.location = center + view_dir * 20.0
    cam_obj.rotation_euler = (-view_dir).to_track_quat('-Z', 'Y').to_euler()
    bpy.context.scene.collection.objects.link(cam_obj)
    bpy.context.scene.camera = cam_obj


def add_barracks_icon_emblem(root):
    """Add prominent crossed spears and a Thracian shield in front of the barracks for the 128x128 icon only."""
    m_team = bpy.data.materials.get("Thr_Team") or make_mat("Thr_Team", ICON_TEAM_GOLD, rough=0.72, metal=0.10)
    m_red  = make_mat("Thr_IconCrimson", (0.52, 0.035, 0.025, 1.0), rough=0.78, metal=0.0)
    m_wood = bpy.data.materials.get("Thr_Wood") or make_mat("Thr_Wood", (0.1946, 0.0908, 0.0319, 1.0), rough=0.85, metal=0.0)
    m_iron = bpy.data.materials.get("Thr_Iron") or make_mat("Thr_Iron", (0.34, 0.36, 0.39, 1.0), rough=0.35, metal=0.88)

    bm = bmesh.new()

    # Local coordinates centered at (0, 0, 0), will be placed in front-left of barracks facing camera
    # Two long crossed spears (X-shape, bold thickness so they read at 128x128)
    for sx in (-1.0, 1.0):
        # Wooden shaft from bottom to near tip
        p0 = (sx * -1.35, 0.14, 0.05)
        p1 = (sx *  1.15, 0.14, 2.55)
        add_seg(bm, p0, p1, 0.075, segs=6, mat_idx=2)
        # Iron spearhead (faceted diamond/cone at tip)
        d = (Vector(p1) - Vector(p0)).normalized()
        tip_base = Vector(p1)
        tip_mid = tip_base + d * 0.22
        tip_end = tip_base + d * 0.72
        quat = d.to_track_quat('Z', 'Y')
        # Lower flare of spearhead
        before = set(bm.faces)
        bmesh.ops.create_cone(
            bm, cap_ends=True, cap_tris=False, segments=4,
            radius1=0.075, radius2=0.18, depth=0.22,
            matrix=Matrix.Translation(0.5 * (tip_base + tip_mid)) @ quat.to_matrix().to_4x4(),
        )
        # Upper blade to sharp point
        bmesh.ops.create_cone(
            bm, cap_ends=True, cap_tris=False, segments=4,
            radius1=0.18, radius2=0.008, depth=0.50,
            matrix=Matrix.Translation(0.5 * (tip_mid + tip_end)) @ quat.to_matrix().to_4x4(),
        )
        for f in bm.faces:
            if f not in before:
                f.material_index = 3

    # Prominent round/faceted Thracian war shield centered over the spear crossing
    cz = 1.22
    cy = -0.02
    # Outer crimson rim (12-sided thick disc)
    before = set(bm.faces)
    mat_rim = Matrix.Translation((0.0, cy, cz)) @ Euler((math.radians(90), 0, 0), 'XYZ').to_matrix().to_4x4()
    bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=12,
        radius1=0.98, radius2=0.98, depth=0.18, matrix=mat_rim,
    )
    for f in bm.faces:
        if f not in before:
            f.material_index = 1

    # Golden Thr_Team shield face (slightly forward -Y)
    before = set(bm.faces)
    mat_face = Matrix.Translation((0.0, cy - 0.05, cz)) @ Euler((math.radians(90), 0, 0), 'XYZ').to_matrix().to_4x4()
    bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=12,
        radius1=0.80, radius2=0.80, depth=0.14, matrix=mat_face,
    )
    for f in bm.faces:
        if f not in before:
            f.material_index = 0

    # Raised iron shield boss (umbo) in center
    before = set(bm.faces)
    mat_boss = Matrix.Translation((0.0, cy - 0.16, cz)) @ Euler((math.radians(90), 0, 0), 'XYZ').to_matrix().to_4x4()
    bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=8,
        radius1=0.26, radius2=0.10, depth=0.16, matrix=mat_boss,
    )
    for f in bm.faces:
        if f not in before:
            f.material_index = 3

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new("Barracks_IconEmblem")
    bm.to_mesh(mesh)
    bm.free()
    for p in mesh.polygons:
        p.use_smooth = False

    obj = bpy.data.objects.new("Barracks_IconEmblem", mesh)
    for m in (m_team, m_red, m_wood, m_iron):
        obj.data.materials.append(m)
    # Place cleanly in front of the barracks (zero clipping with roof eave or dummy), angled toward 3/4 camera
    obj.location = (-0.45, -3.35, 0.0)
    obj.rotation_euler = (math.radians(-10), 0.0, math.radians(-18))
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = root
    return obj


def render_from_blend(blend_path, root_name, out_name, azim_deg, elev_deg, fill_ratio=0.82, hide_names=(), post_hook=None):
    bpy.ops.wm.open_mainfile(filepath=blend_path)
    setup_icon_render_settings()
    override_team_material()
    root = bpy.data.objects[root_name]
    if post_hook is not None:
        post_hook(root)
    clear_studio_lights_and_ground(root)
    frame_ortho_camera(root, azim_deg, elev_deg, fill_ratio=fill_ratio, hide_names=hide_names)
    bpy.context.scene.render.filepath = f"{ICON_OUT_DIR}/{out_name}.png"
    bpy.ops.render.render(write_still=True)
    print(f"Rendered icon: {out_name}.png")


# =========================================================================
# Action Icons 3D Models (saved in art/icons/actions.blend)
# =========================================================================
def reset_empty_scene():
    scene = bpy.context.scene
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for col in list(scene.collection.children):
        scene.collection.children.unlink(col)
    for col in list(bpy.data.collections):
        if col.users == 0:
            bpy.data.collections.remove(col)
    for coll in (bpy.data.meshes, bpy.data.lights, bpy.data.cameras, bpy.data.materials):
        for b in list(coll):
            if b.users == 0:
                coll.remove(b)
    setup_icon_render_settings()


def make_mat(name, col, rough=0.80, metal=0.0):
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    m = bpy.data.materials.new(name=name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = col
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    return m


def add_box(bm, cx, cy, cz, sx, sy, sz, rx=0.0, ry=0.0, rz=0.0, mat_idx=0):
    before = set(bm.faces)
    mat = (
        Matrix.Translation((cx, cy, cz))
        @ Euler((rx, ry, rz), 'XYZ').to_matrix().to_4x4()
        @ Matrix.Diagonal((sx, sy, sz, 1.0))
    )
    bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    for f in bm.faces:
        if f not in before:
            f.material_index = mat_idx


def add_seg(bm, p0, p1, r, segs=6, mat_idx=0):
    before = set(bm.faces)
    v0, v1 = Vector(p0), Vector(p1)
    d = v1 - v0
    mid = 0.5 * (v0 + v1)
    quat = d.normalized().to_track_quat('Z', 'Y')
    mat = Matrix.Translation(mid) @ quat.to_matrix().to_4x4()
    bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=segs,
        radius1=r, radius2=r, depth=d.length, matrix=mat,
    )
    for f in bm.faces:
        if f not in before:
            f.material_index = mat_idx


def build_and_render_actions():
    reset_empty_scene()
    m_red   = make_mat("Thr_CancelRed", (0.58, 0.035, 0.025, 1.0), rough=0.70, metal=0.0)
    m_red_d = make_mat("Thr_CancelDark",(0.24, 0.015, 0.012, 1.0), rough=0.80, metal=0.0)
    m_gold  = make_mat("Thr_LockGold",  ICON_TEAM_GOLD, rough=0.38, metal=0.85)
    m_iron  = make_mat("Thr_Iron",      (0.28, 0.29, 0.31, 1.0), rough=0.40, metal=0.85)
    m_dark  = make_mat("Thr_DarkHole",  (0.03, 0.025, 0.02, 1.0), rough=0.95, metal=0.0)

    def build_padlock(root_name, unlocked=False):
        root = bpy.data.objects.new(root_name, None)
        bpy.context.scene.collection.objects.link(root)
        bm = bmesh.new()
        # Padlock body (bronze/gold body + dark keyhole)
        add_box(bm, 0.0, 0.0, 0.36, 0.78, 0.26, 0.68, mat_idx=0)
        # Iron reinforcing bands top & bottom
        add_box(bm, 0.0, 0.0, 0.66, 0.82, 0.28, 0.09, mat_idx=1)
        add_box(bm, 0.0, 0.0, 0.06, 0.82, 0.28, 0.09, mat_idx=1)
        # Keyhole on front (-Y)
        add_box(bm, 0.0, -0.14, 0.42, 0.14, 0.04, 0.14, mat_idx=2)
        add_box(bm, 0.0, -0.14, 0.28, 0.08, 0.04, 0.18, mat_idx=2)

        # Iron U-shackle (closed vs lifted & rotated open!)
        pts = []
        r_arc = 0.24
        z_lift = 0.22 if unlocked else 0.0
        # Left leg (anchored)
        pts.append((-r_arc, 0.0, 0.62 + z_lift * 0.5))
        pts.append((-r_arc, 0.0, 0.90 + z_lift))
        # Semicircle arch
        for k in range(1, 6):
            a = math.pi * (1.0 - k / 6.0)
            pts.append((math.cos(a) * r_arc, 0.0, 0.90 + z_lift + math.sin(a) * r_arc))
        # Right leg
        pts.append((r_arc, 0.0, 0.90 + z_lift))
        pts.append((r_arc, 0.0, (0.78 if unlocked else 0.62) + z_lift))

        if unlocked:
            # Swing shackle open around left leg (-r_arc, 0) by 32 deg so gap is unmistakable!
            piv = Vector((-r_arc, 0.0, 0.0))
            rot = Matrix.Rotation(math.radians(-32), 4, 'Z')
            pts = [tuple((rot @ (Vector(p) - piv)) + piv) for p in pts]

        for i in range(len(pts) - 1):
            add_seg(bm, pts[i], pts[i + 1], 0.068, segs=6, mat_idx=1)

        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        mesh = bpy.data.meshes.new(f"{root_name}_Mesh")
        bm.to_mesh(mesh)
        bm.free()
        for p in mesh.polygons:
            p.use_smooth = False
        obj = bpy.data.objects.new(f"{root_name}_Mesh", mesh)
        for m in (m_gold, m_iron, m_dark):
            obj.data.materials.append(m)
        bpy.context.scene.collection.objects.link(obj)
        obj.parent = root
        return root

    def build_cancel():
        root = bpy.data.objects.new("Icon_Cancel", None)
        bpy.context.scene.collection.objects.link(root)
        bm = bmesh.new()
        # Bold faceted red X with dark rim backing
        add_box(bm, 0.0,  0.03, 0.55, 0.96, 0.14, 0.24, ry=math.radians( 45), mat_idx=1)
        add_box(bm, 0.0,  0.03, 0.55, 0.96, 0.14, 0.24, ry=math.radians(-45), mat_idx=1)
        add_box(bm, 0.0, -0.02, 0.55, 0.90, 0.12, 0.18, ry=math.radians( 45), mat_idx=0)
        add_box(bm, 0.0, -0.02, 0.55, 0.90, 0.12, 0.18, ry=math.radians(-45), mat_idx=0)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        mesh = bpy.data.meshes.new("Icon_Cancel_Mesh")
        bm.to_mesh(mesh)
        bm.free()
        for p in mesh.polygons:
            p.use_smooth = False
        obj = bpy.data.objects.new("Icon_Cancel_Mesh", mesh)
        obj.data.materials.append(m_red)
        obj.data.materials.append(m_red_d)
        bpy.context.scene.collection.objects.link(obj)
        obj.parent = root
        return root

    # Build all 3 action icons in one actions.blend, render each isolated
    r_cancel = build_cancel()
    r_lock   = build_padlock("Icon_GateLock", unlocked=False)
    r_unlock = build_padlock("Icon_GateUnlock", unlocked=True)

    # Add uniform lights
    for name, en, col, rot in [
        ("Icon_Key",  3.2, (1.0, 0.96, 0.88), (38, 0, -24)),
        ("Icon_Fill", 1.2, (0.84, 0.90, 1.0), (50, 0, 130)),
        ("Icon_Rim",  0.8, (1.0, 0.94, 0.84), (45, 0, 180)),
    ]:
        ld = bpy.data.lights.new(name, type='SUN')
        ld.energy = en
        ld.color = col
        lo = bpy.data.objects.new(name, ld)
        lo.rotation_euler = tuple(math.radians(a) for a in rot)
        bpy.context.scene.collection.objects.link(lo)

    all_roots = [(r_cancel, "cancel", -16.0, 14.0), (r_lock, "gate_lock", -22.0, 18.0), (r_unlock, "gate_unlock", -22.0, 18.0)]
    for target_root, out_name, az, el in all_roots:
        for r, _, _, _ in all_roots:
            vis = (r == target_root)
            for o in bpy.data.objects:
                if o.parent == r:
                    o.hide_render = not vis
                    o.hide_viewport = not vis
        # Remove previous temp camera
        if "Icon_Camera" in bpy.data.objects:
            c = bpy.data.objects["Icon_Camera"]
            cd = c.data
            bpy.data.objects.remove(c, do_unlink=True)
            bpy.data.cameras.remove(cd)
        frame_ortho_camera(target_root, az, el, fill_ratio=0.80)
        bpy.context.scene.render.filepath = f"{ICON_OUT_DIR}/{out_name}.png"
        bpy.ops.render.render(write_still=True)
        print(f"Rendered action icon: {out_name}.png")

    # Unhide all 3 side-by-side and save art/icons/actions.blend
    r_cancel.location = (-1.5, 0.0, 0.0)
    r_lock.location   = ( 0.0, 0.0, 0.0)
    r_unlock.location = ( 1.5, 0.0, 0.0)
    for o in bpy.data.objects:
        if o.type == 'MESH':
            o.hide_render = False
            o.hide_viewport = False
    bpy.ops.wm.save_as_mainfile(filepath=f"{ICON_ART_DIR}/actions.blend")


def render_barracks_only():
    os.makedirs(ICON_OUT_DIR, exist_ok=True)
    render_from_blend(
        f"{REPO}/art/buildings/barracks.blend",
        "Barracks", "barracks",
        azim_deg=-35.0, elev_deg=38.0, fill_ratio=0.82,
        post_hook=add_barracks_icon_emblem,
    )


def main():
    os.makedirs(ICON_OUT_DIR, exist_ok=True)
    os.makedirs(ICON_ART_DIR, exist_ok=True)
    os.makedirs(ICON_RENDER_DIR, exist_ok=True)

    # 1. Buildings — consistent 3/4 top-down RTS angle (-35 deg azim, 38 deg elev)
    buildings = [
        ("storehouse", "Storehouse", "storehouse", None),
        ("barracks",   "Barracks",   "barracks",   add_barracks_icon_emblem),
        ("shrine",     "Shrine",     "shrine",     None),
        ("palisade",   "Palisade",   "wall",       None),
        ("gate",       "Gate",       "gate",       None),
        ("tower",      "Tower",      "tower",      None),
    ]
    for blend_slug, root_name, out_name, hook in buildings:
        render_from_blend(
            f"{REPO}/art/buildings/{blend_slug}.blend",
            root_name, out_name,
            azim_deg=-35.0, elev_deg=38.0, fill_ratio=0.82,
            post_hook=hook,
        )

    # 2. Units — consistent 3/4 top-down angle (-32 deg azim, 28 deg elev)
    units = [
        ("worker",   "Worker",   "worker",   ("Worker_Load_Wood", "Worker_Load_Gold")),
        ("peltast",  "Peltast",  "peltast",  ()),
        ("horseman", "Horseman", "horseman", ()),
        ("singer",   "Singer",   "singer",   ()),
    ]
    for blend_slug, root_name, out_name, hide in units:
        render_from_blend(
            f"{REPO}/art/units/thracians/{blend_slug}.blend",
            root_name, out_name,
            azim_deg=-32.0, elev_deg=28.0, fill_ratio=0.82, hide_names=hide,
        )

    # 3. Action icons
    build_and_render_actions()
    print("ALL 13 ICONS RENDERED!")


if __name__ == "__main__":
    main()
