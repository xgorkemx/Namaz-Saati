"""Builds one car from designs.py, then optionally renders and exports it.

Usage (Blender 5.2+):
  blender -b --factory-startup --python-exit-code 1 -P build_car.py -- --car aurora_gt \
      [--subdiv 1] [--out cars/aurora_gt.glb] [--blend x.blend] \
      [--render out_prefix] [--views front3q rear3q side interior] [--res 1280 720] [--samples 48]

Objects produced (names are the contract with Godot's VehicleSpec):
  Body                     body shell + glass + lights + trim + interior + mirrors
  Wheel_FL/FR/RL/RR        origin at the wheel centre, spin axis X
  Caliper_FL/FR/RL/RR      brake calipers (do not spin)
  Root                     empty parent at the ground origin
"""
import argparse
import importlib
import json
import math
import os
import sys
import time

import bpy
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import car_lib as cl  # noqa: E402
import designs  # noqa: E402

importlib.reload(cl)
importlib.reload(designs)


def clear_scene():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob)
    for coll in (bpy.data.meshes, bpy.data.materials, bpy.data.images, bpy.data.cameras, bpy.data.lights,
                 bpy.data.worlds):
        for d in list(coll):
            if d.users == 0:
                coll.remove(d)


class Ctx:
    """What a design's detail function gets."""

    def __init__(self, D, body, proj, mats):
        self.D, self.B, self.P, self.M = D, body, proj, mats


def build(car_id, subdiv=1):
    D = designs.CARS[car_id]
    clear_scene()
    t0 = time.time()
    mats = cl.build_materials(D)
    body = cl.Body(D)
    body_ob = body.build(mats)
    body_ob = cl.subdivide(body_ob, subdiv)
    proj = cl.Projector(body_ob, body)
    ctx = Ctx(D, body, proj, mats)
    extras = D["details"](ctx)
    cl.cut_wheel_wells(body_ob, body, D, mats)
    M_ = D["markers"]
    cl.add_inner_shell(body_ob, mats, D.get("shell", 0.02),
                       keep_y=(body.y(M_["cowl"] + 0.3), body.y(M_["deck"] - 0.3)))
    extras += D["interior"](ctx)
    body_ob = cl.join([body_ob] + extras, "Body")
    cl.merge_material_slots(body_ob)
    for p in body_ob.data.polygons:
        p.use_smooth = True
    # Wheels + calipers
    W = D["wheel"]
    wheels, calipers = [], []
    for (tag, s_ax, front) in (("F", body.axle_f, True), ("R", body.axle_r, False)):
        track = D["track_f"] if front else D["track_r"]
        proto = cl.build_wheel("Wheel_proto", D, mats, front=front)
        cal_proto = cl.build_caliper("Caliper_proto", D, mats, front=front)
        for side, sx in (("L", -1), ("R", 1)):
            # Left-hand drive: driver (left) side is +X in this file.
            # Godot's convention here: FL = +X side.
            name_side = "L" if sx > 0 else "R"
            w = proto.copy()
            w.data = proto.data.copy()
            w.name = f"Wheel_{tag}{name_side}"
            w.data.name = w.name
            c = cal_proto.copy()
            c.data = cal_proto.data.copy()
            c.name = f"Caliper_{tag}{name_side}"
            c.data.name = c.name
            pos = Vector((sx * track, body.y(s_ax), W["radius"]))
            rot = Matrix.Identity(4) if sx > 0 else Matrix.Rotation(math.pi, 4, "Z")
            w.matrix_world = Matrix.Translation(pos) @ rot
            c.matrix_world = Matrix.Translation(pos) @ rot
            bpy.context.scene.collection.objects.link(w)
            bpy.context.scene.collection.objects.link(c)
            wheels.append(w)
            calipers.append(c)
        for p in (proto, cal_proto):
            me = p.data
            bpy.data.objects.remove(p)
            bpy.data.meshes.remove(me)
    for ob in wheels + calipers:
        cl.merge_material_slots(ob)
    for ob in [body_ob] + wheels + calipers:
        cl.box_uv(ob)
    root = bpy.data.objects.new("Root", None)
    bpy.context.scene.collection.objects.link(root)
    for ob in [body_ob] + wheels + calipers:
        mw = ob.matrix_world.copy()
        ob.parent = root
        ob.matrix_world = mw
    stats = {}
    tot = 0
    for ob in [body_ob] + wheels + calipers:
        ob.data.calc_loop_triangles()
        n = len(ob.data.loop_triangles)
        stats[ob.name] = n
        tot += n
    stats["total_tris"] = tot
    stats["materials"] = sorted({m.name for ob in [body_ob] + wheels + calipers for m in ob.data.materials})
    stats["build_s"] = round(time.time() - t0, 1)
    dims = body_ob.dimensions
    stats["dims"] = [round(dims.x, 3), round(dims.y, 3), round(dims.z, 3)]
    return stats


# ----------------------------------------------------------------------------
# Studio render (Cycles, bundled CC0 HDRI)
# ----------------------------------------------------------------------------

VIEWS = {
    # name: (camera location, look-at, lens)
    "front3q": ((4.6, -5.6, 1.45), (0.0, -0.15, 0.55), 50),
    "rear3q": ((-4.4, 5.4, 1.7), (0.0, 0.2, 0.6), 50),
    "side": ((9.0, 0.0, 0.85), (0.0, 0.0, 0.66), 50),
    "front": ((0.0, -7.2, 0.95), (0.0, 0.0, 0.6), 55),
    "rear": ((0.0, 7.2, 1.05), (0.0, 0.0, 0.62), 55),
    "top3q": ((3.2, -3.8, 3.4), (0.0, -0.2, 0.6), 45),
    "wheel": ((2.3, -3.2, 0.55), (0.8, -1.35, 0.36), 70),
    "interior": ((1.35, -0.3, 1.32), (-0.25, -0.9, 0.82), 24),
}


def setup_render(res=(1280, 720), samples=48):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = samples
    sc.cycles.use_denoising = True
    try:
        sc.cycles.denoiser = "OPENIMAGEDENOISE"
    except TypeError:
        pass
    sc.cycles.max_bounces = 8
    sc.cycles.transmission_bounces = 8
    sc.cycles.glossy_bounces = 4
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.film_transparent = False
    sc.view_settings.view_transform = "AgX"
    sc.view_settings.look = "AgX - Punchy"
    sc.render.image_settings.file_format = "PNG"
    # World: HDRI for lighting/reflections, white backdrop for camera rays.
    world = bpy.data.worlds.new("Studio")
    sc.world = world
    nt = world.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputWorld")
    env = nt.nodes.new("ShaderNodeTexEnvironment")
    hdr = os.path.join(os.path.dirname(bpy.app.binary_path), f"{bpy.app.version[0]}.{bpy.app.version[1]}",
                       "datafiles", "studiolights", "world", "city.exr")
    if not os.path.exists(hdr):
        import glob
        cands = glob.glob(os.path.join(os.path.dirname(bpy.app.binary_path), "*", "datafiles", "studiolights",
                                       "world", "city.exr"))
        hdr = cands[0] if cands else None
    bg_light = nt.nodes.new("ShaderNodeBackground")
    bg_light.inputs["Strength"].default_value = 0.7
    if hdr:
        env.image = bpy.data.images.load(hdr)
        nt.links.new(env.outputs["Color"], bg_light.inputs["Color"])
    mapping = nt.nodes.new("ShaderNodeMapping")
    coord = nt.nodes.new("ShaderNodeTexCoord")
    mapping.inputs["Rotation"].default_value = (0, 0, math.radians(110))
    nt.links.new(coord.outputs["Generated"], mapping.inputs["Vector"])
    nt.links.new(mapping.outputs["Vector"], env.inputs["Vector"])
    bg_cam = nt.nodes.new("ShaderNodeBackground")
    bg_cam.inputs["Color"].default_value = (0.92, 0.93, 0.95, 1.0)
    bg_cam.inputs["Strength"].default_value = 1.0
    lp = nt.nodes.new("ShaderNodeLightPath")
    mix = nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(lp.outputs["Is Camera Ray"], mix.inputs["Fac"])
    nt.links.new(bg_light.outputs["Background"], mix.inputs[1])
    nt.links.new(bg_cam.outputs["Background"], mix.inputs[2])
    nt.links.new(mix.outputs["Shader"], out.inputs["Surface"])
    # Floor
    me = bpy.data.meshes.new("Floor")
    s = 40.0
    me.from_pydata([(-s, -s, 0), (s, -s, 0), (s, s, 0), (-s, s, 0)], [], [(0, 1, 2, 3)])
    floor = bpy.data.objects.new("Floor", me)
    sc.collection.objects.link(floor)
    fm = cl.make_material("StudioFloor", (0.42, 0.43, 0.45), 0.0, 0.32)
    me.materials.append(fm)
    # Soft key + rim area lights
    for name, loc, rot, size, energy in (
            ("Key", (3.5, -3.0, 5.0), (math.radians(40), 0, math.radians(50)), 5.0, 520),
            ("Fill", (-5.0, -2.0, 3.0), (math.radians(60), 0, math.radians(-70)), 6.0, 160),
            ("Top", (0.0, 0.0, 6.0), (0, 0, 0), 7.0, 320),
            ("Rim", (-2.0, 6.0, 3.0), (math.radians(-60), 0, math.radians(200)), 5.0, 300)):
        ld = bpy.data.lights.new(name, "AREA")
        ld.energy = energy
        ld.size = size
        lo = bpy.data.objects.new(name, ld)
        lo.location = loc
        lo.rotation_euler = rot
        sc.collection.objects.link(lo)
    cam_d = bpy.data.cameras.new("Cam")
    cam = bpy.data.objects.new("Cam", cam_d)
    sc.collection.objects.link(cam)
    sc.camera = cam
    return cam


def look_at(cam, loc, target, lens):
    cam.location = loc
    d = Vector(target) - Vector(loc)
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens
    cam.data.clip_start = 0.05


def render_views(prefix, views, res, samples):
    cam = setup_render(res, samples)
    out = []
    for v in views:
        loc, tgt, lens = VIEWS[v]
        look_at(cam, loc, tgt, lens)
        path = f"{prefix}_{v}.png"
        bpy.context.scene.render.filepath = path
        t0 = time.time()
        bpy.ops.render.render(write_still=True)
        out.append((path, round(time.time() - t0, 1)))
    return out


def export_glb(path):
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    names = [o.name for o in bpy.data.objects if o.name.startswith(("Body", "Wheel_", "Caliper_", "Root"))]
    for o in bpy.data.objects:
        o.select_set(o.name in names)
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_yup=True,
                              export_apply=True, export_texcoords=True, export_normals=True,
                              export_materials="EXPORT", export_extras=True, export_cameras=False,
                              export_lights=False, export_animations=False)
    return path


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("--car", required=True)
    ap.add_argument("--subdiv", type=int, default=1)
    ap.add_argument("--out")
    ap.add_argument("--blend")
    ap.add_argument("--render")
    ap.add_argument("--views", nargs="*", default=["front3q"])
    ap.add_argument("--res", nargs=2, type=int, default=[1280, 720])
    ap.add_argument("--samples", type=int, default=48)
    a = ap.parse_args(argv)
    stats = build(a.car, a.subdiv)
    print("STATS " + json.dumps(stats))
    if a.blend:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(a.blend))
    if a.out:
        export_glb(a.out)
        print("EXPORTED " + a.out)
    if a.render:
        for p, t in render_views(a.render, a.views, tuple(a.res), a.samples):
            print(f"RENDER {p} {t}s")


if __name__ == "__main__":
    main()
