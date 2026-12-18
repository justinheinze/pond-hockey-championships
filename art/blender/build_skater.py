"""Builds the pond hockey skater model from scratch.

    blender --background --python art/blender/build_skater.py

Writes art/blender/skater.blend and art/models/skater.glb.

WARNING: this rebuilds skater.blend from nothing. If you have edited the model
by hand in Blender, do not run this; run export_skater.py instead, which only
re-exports the .blend you already have.

How the model is put together
-----------------------------
The skater is a set of separate rigid parts, the way N64-era characters were
built, not one skinned mesh. The game moves each part itself (see
src/skater/skater_visual.gd), so there is no armature and no animation here.

Each body part is its own object whose origin sits at the joint it pivots on:

    torso        origin: middle of the hips        extends up
    head         origin: base of the neck          extends up
    thigh_L/R    origin: hip joint                 extends down 0.44 m to the knee
    shin_L/R     origin: knee                      extends down 0.44 m to the ankle
    skate_L/R    origin: on the ice under the ankle
    upper_arm_L/R  origin: shoulder                extends down 0.34 m to the elbow
    forearm_L/R  origin: elbow                     extends down 0.25 m to the wrist
    glove_L/R    origin: centre of the grip        +up runs through the fingers toward the index
    stick        origin: centre of blade heel      shaft up 1.393 m, blade at a 53 degree lie

Keep those names, origins and lengths if you remodel a part and the game will
pick it up unchanged. The character faces Blender's -Y (front view), +Z is up.

Gear is extra objects that share the origin of the part they are worn on. The
game shows the ones a skater has chosen and hides the rest (src/skater/skater_look.gd):

    on the head   hat_toque, hat_beanie, hat_helmet, hat_cap, hat_trapper, hat_band,
                  hair_top (bare-headed only), hair_short (back and sides),
                  hair_flow (out the back), beard, mustache, shades
    on the torso  hood

Materials are matched by name in the game. Everything a team or a player can
recolour has its own material, even where two start out the same colour: the
jersey is split into jersey, yoke, band, hem, armband, cuff and collar so one
mesh can carry several stripe designs.
"""

import math
import os

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
BLEND_PATH = os.path.join(HERE, "skater.blend")
GLB_PATH = os.path.normpath(os.path.join(HERE, "..", "models", "skater.glb"))

# Joint layout of the rest pose (metres). Must match skater_visual.gd.
HIP_HEIGHT = 0.94
HIP_HALF_WIDTH = 0.15
THIGH = 0.44
SHIN = 0.44
ANKLE = 0.15
SHOULDER_UP = 0.50      # above the hips
SHOULDER_HALF_WIDTH = 0.33
NECK_UP = 0.60
UPPER_ARM = 0.34
FOREARM = 0.25
WRIST_TO_GRIP = 0.09

RED = (0.60, 0.05, 0.07)
CREAM = (0.90, 0.87, 0.76)
NAVY = (0.06, 0.12, 0.33)

MATERIALS = {
    # name: (colour, roughness, metallic)
    # The jersey, in the pieces a stripe design can recolour.
    "jersey": (RED, 0.85, 0.0),
    "yoke": (RED, 0.85, 0.0),
    "band": (CREAM, 0.85, 0.0),
    "hem": (CREAM, 0.85, 0.0),
    "armband": (CREAM, 0.85, 0.0),
    "cuff": (CREAM, 0.85, 0.0),
    "collar": (CREAM, 0.85, 0.0),
    "hood": ((0.42, 0.44, 0.47), 0.95, 0.0),
    "pants": ((0.035, 0.04, 0.06), 0.8, 0.0),
    "pants_stripe": ((0.035, 0.04, 0.06), 0.8, 0.0),
    "sock": (RED, 0.9, 0.0),
    "sock_stripe": (CREAM, 0.9, 0.0),
    # The person.
    "skin": ((0.80, 0.52, 0.38), 0.7, 0.0),
    "hair": ((0.16, 0.10, 0.06), 0.9, 0.0),
    "eye": ((0.93, 0.93, 0.90), 0.5, 0.0),
    "dark": ((0.02, 0.02, 0.02), 0.6, 0.0),
    # Gear.
    "toque": (NAVY, 0.95, 0.0),
    "hat_trim": (CREAM, 0.95, 0.0),
    "lens": ((0.02, 0.03, 0.05), 0.15, 0.4),
    "palm": ((0.40, 0.30, 0.19), 0.92, 0.0),
    "glove": ((0.30, 0.17, 0.07), 0.57, 0.0),
    "glove_trim": ((0.20, 0.11, 0.05), 0.75, 0.0),
    "skate": ((0.02, 0.02, 0.025), 0.5, 0.0),
    "lace": ((0.88, 0.88, 0.84), 0.8, 0.0),
    "holder": ((0.85, 0.85, 0.85), 0.5, 0.0),
    "steel": ((0.75, 0.78, 0.82), 0.25, 1.0),
    "shaft": ((0.62, 0.42, 0.20), 0.6, 0.0),
    "shaft_accent": ((0.62, 0.42, 0.20), 0.6, 0.0),
    "blade": ((0.62, 0.42, 0.20), 0.6, 0.0),
    "tape": ((0.03, 0.03, 0.03), 0.9, 0.0),
    "grip": ((0.90, 0.90, 0.86), 0.9, 0.0),
}
MATERIAL_ORDER = list(MATERIALS)

SHARP_ANGLE = math.radians(42.0)


def P(left, forward, up):
    """Character space (left, forward, up) to Blender space. The model faces -Y."""
    return Vector((left, -forward, up))


class Part:
    """One rigid part being assembled out of simple shapes."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()

    def _finish_faces(self, faces, material, smooth):
        index = MATERIAL_ORDER.index(material)
        for face in faces:
            face.material_index = index
            face.smooth = smooth

    def loft(self, rings, material, axis="up", sides=24, smooth=True,
             cap_start=True, cap_end=True, keep=None, ribs=0):
        """Skin a tube through a list of rings.

        With axis "up" each ring is (up, half_width, half_depth) and then
        optionally (..., forward_offset, left_offset, corner): the rings are
        stacked vertically. An extra angle in radians tips the front edge
        upward to take a bend. With axis "fwd" each ring is (forward, half_width,
        half_height, up_offset, left_offset, corner) and the tube runs front to
        back, which suits boots and brims.

        material can also be one name per span between rings. This keeps
        fabric stripes on a continuous surface, with shared vertex normals.
        ribs adds a fine knitted relief around the tube.

        corner is how round the cross-section is: 0 is close to a box, 0.5 is
        an ellipse. keep, if given, is called with the direction each strip of
        faces points (degrees: 0 left, 90 front or top, 180 right, 270 back or
        bottom) and returns False to leave that strip out. Use it for shells
        that are open on one side, like a helmet around a face.
        """
        loops = []
        for ring in rings:
            t, hw, hd = ring[0], ring[1], ring[2]
            off = ring[3] if len(ring) > 3 else 0.0
            left = ring[4] if len(ring) > 4 else 0.0
            corner = ring[5] if len(ring) > 5 else 0.44
            power = 2.0 / (2.0 + (0.5 - corner) * 10.0)
            tilt = ring[6] if len(ring) > 6 else 0.0
            loop = []
            for k in range(sides):
                angle = 2.0 * math.pi * k / sides
                c, s = math.cos(angle), math.sin(angle)
                relief = ribs if k % 2 == 0 else 0.0
                x = (hw + relief) * math.copysign(abs(c) ** power, c)
                y = (hd + relief) * math.copysign(abs(s) ** power, s)
                if axis == "up":
                    loop.append(self.bm.verts.new(P(left + x, off + y * math.cos(tilt), t + y * math.sin(tilt))))
                else:
                    loop.append(self.bm.verts.new(P(left + x, t, off + y)))
            loops.append(loop)
        bands = [material] * (len(loops) - 1) if isinstance(material, str) else material
        assert len(bands) == len(loops) - 1
        for a, b, band in zip(loops, loops[1:], bands):
            faces = []
            for i in range(sides):
                j = (i + 1) % sides
                if keep is not None and not keep(360.0 * (i + 0.5) / sides):
                    continue
                faces.append(self.bm.faces.new((a[i], a[j], b[j], b[i])))
            self._finish_faces(faces, band, smooth)
        if keep is None:
            if cap_start:
                self._finish_faces([self.bm.faces.new(list(reversed(loops[0])))], bands[0], False)
            if cap_end:
                self._finish_faces([self.bm.faces.new(loops[-1])], bands[-1], False)

    def box(self, left, forward, up, material):
        """Axis-aligned box. Each argument is a (min, max) pair in character space."""
        corners = [
            self.bm.verts.new(P(x, y, z))
            for z in up for y in forward for x in left
        ]
        quads = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
        faces = [self.bm.faces.new([corners[i] for i in quad]) for quad in quads]
        self._finish_faces(faces, material, False)

    def prism(self, profile, left, material):
        """A flat shape drawn side-on as (forward, up) points, given thickness left to right."""
        near = [self.bm.verts.new(P(left[0], f, u)) for f, u in profile]
        far = [self.bm.verts.new(P(left[1], f, u)) for f, u in profile]
        faces = [self.bm.faces.new(near), self.bm.faces.new(list(reversed(far)))]
        n = len(profile)
        for i in range(n):
            j = (i + 1) % n
            faces.append(self.bm.faces.new((near[i], far[i], far[j], near[j])))
        self._finish_faces(faces, material, False)

    def ball(self, center, radius, material, squash=(1.0, 1.0, 1.0), subdivisions=2, smooth=True, yaw=0.0):
        """A sphere. squash scales it (left, forward, up)."""
        made = bmesh.ops.create_icosphere(self.bm, subdivisions=subdivisions, radius=radius)
        verts = made["verts"]
        c, s = math.cos(yaw), math.sin(yaw)
        for v in verts:
            x, y, z = (v.co[i] * squash[i] for i in range(3))
            v.co = Vector((c * x - s * y, s * x + c * y, z)) + P(*center)
        faces = {f for v in verts for f in v.link_faces}
        self._finish_faces(faces, material, smooth)

    def build(self, origin):
        """Turn the shapes into a Blender object whose origin is at `origin` (character space)."""
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces[:])
        # Painted stripes follow the cloth. Break the normals only at real creases.
        for edge in self.bm.edges:
            if len(edge.link_faces) == 2 and edge.calc_face_angle(0.0) > SHARP_ANGLE:
                edge.smooth = False
        mesh = bpy.data.meshes.new(self.name)
        for name in MATERIAL_ORDER:
            mesh.materials.append(bpy.data.materials[name])
        self.bm.to_mesh(mesh)
        self.bm.free()
        obj = bpy.data.objects.new(self.name, mesh)
        obj.location = P(*origin)
        bpy.context.scene.collection.objects.link(obj)
        _drop_unused_materials(obj)
        _bake_shading(mesh)
        return obj


def _bake_shading(mesh):
    """Bake soft creases into a neutral tint that multiplies the locker colours.

    Sample each part alone so an arm moving or a hat coming off never leaves
    a shadow behind. A fixed spiral on the hemisphere keeps exports repeatable.
    """
    tree = BVHTree.FromPolygons([v.co for v in mesh.vertices], [p.vertices[:] for p in mesh.polygons])
    tint = mesh.color_attributes.new(name="Shading", type="BYTE_COLOR", domain="POINT")
    samples = []
    for i in range(48):
        angle = i * 2.399963
        t = (i + 0.5) / 48
        samples.append(Vector((math.sqrt(t) * math.cos(angle), math.sqrt(t) * math.sin(angle), math.sqrt(1 - t))))
    for v in mesh.vertices:
        origin = v.co + v.normal * 0.001
        basis = v.normal.to_track_quat("Z", "Y")
        blocked = 0.0
        for sample in samples:
            distance = tree.ray_cast(origin, basis @ sample, 0.085)[3]
            if distance is not None:
                blocked += 1.0 - distance / 0.085
        shade = 1.0 - 0.7 * blocked / len(samples)
        tint.data[v.index].color = (shade, shade, shade, 1.0)


def _drop_unused_materials(obj):
    mesh = obj.data
    old_indices = [poly.material_index for poly in mesh.polygons]
    used = sorted(set(old_indices))
    remap = {old: new for new, old in enumerate(used)}
    keep = [mesh.materials[i] for i in used]
    # Clearing the slots resets every face to slot 0, so reassign afterwards.
    mesh.materials.clear()
    for mat in keep:
        mesh.materials.append(mat)
    for poly, old in zip(mesh.polygons, old_indices):
        poly.material_index = remap[old]


def make_materials():
    for name, (color, roughness, metallic) in MATERIALS.items():
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        bsdf = mat.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Base Color"].default_value = (*color, 1.0)
        bsdf.inputs["Roughness"].default_value = roughness
        bsdf.inputs["Metallic"].default_value = metallic
        mat.diffuse_color = (*color, 1.0)


# ---------------------------------------------------------------- the body --

def build_torso():
    p = Part("torso")
    # Round the seat and let the hem hang over the waist. Leave the chest
    # and back flat enough for the crest and number placed by SkaterVisual.
    p.loft([(-0.155, 0.145, 0.118), (-0.128, 0.208, 0.15),
            (-0.058, 0.233, 0.17), (0.10, 0.218, 0.156)], "pants")
    p.loft([
        (0.049, 0.241, 0.172),
        (0.058, 0.254, 0.181),
        (0.082, 0.257, 0.184),
        (0.115, 0.250, 0.178),
        (0.145, 0.247, 0.174),
        (0.172, 0.256, 0.182, 0.002),
        (0.200, 0.254, 0.179, 0.003),
        (0.270, 0.263, 0.184, 0.006),
        (0.355, 0.279, 0.187, 0.007, 0.0, 0.38),
        (0.440, 0.298, 0.186, 0.008, 0.0, 0.39),
        (0.488, 0.322, 0.18, 0.004),
        (0.525, 0.318, 0.169, 0.002),
        (0.555, 0.287, 0.151),
        (0.580, 0.213, 0.127),
        (0.605, 0.121, 0.098, 0.008, 0.0, 0.48),
        (0.612, 0.089, 0.084, 0.009, 0.0, 0.5),
    ], ["hem"] * 3 + ["jersey"] * 3 + ["band"] + ["jersey"] * 2 + ["yoke"] * 6, sides=32)
    p.loft([(0.588, 0.113, 0.107, 0.008), (0.605, 0.115, 0.106, 0.008),
            (0.628, 0.094, 0.091, 0.012), (0.631, 0.079, 0.082, 0.012)], "collar")
    return p.build((0.0, 0.0, HIP_HEIGHT))


def build_hood():
    """A hoodie worn under the jersey: the hood bunched behind the neck and its collar."""
    p = Part("hood")
    p.ball((0.0, -0.118, 0.585), 0.115, "hood", squash=(1.25, 0.72, 0.78), subdivisions=3)
    p.loft([(0.59, 0.105, 0.100, -0.005, 0.0, 0.5), (0.665, 0.092, 0.092, 0.0, 0.0, 0.5)], "hood")
    return p.build((0.0, 0.0, HIP_HEIGHT))


# The skull, bottom to top: (up, half_width, half_depth, forward_offset).
SKULL = [
    (0.035, 0.048, 0.057, 0.046),
    (0.047, 0.071, 0.084, 0.038),
    (0.068, 0.094, 0.101, 0.03),
    (0.112, 0.118, 0.122, 0.014),
    (0.143, 0.128, 0.131, 0.008),
    (0.165, 0.132, 0.136, 0.004),
    (0.225, 0.132, 0.138, 0.000),
    (0.275, 0.118, 0.126, -0.004),
    (0.312, 0.085, 0.092, -0.006),
    (0.330, 0.040, 0.045, -0.006),
    (0.334, 0.014, 0.015, -0.006),
]


def skull_at(up):
    """Half-width, half-depth and forward offset of the skull at a height."""
    for a, b in zip(SKULL, SKULL[1:]):
        if a[0] <= up <= b[0]:
            t = (up - a[0]) / (b[0] - a[0])
            return tuple(a[i] + (b[i] - a[i]) * t for i in (1, 2, 3))
    edge = SKULL[0] if up < SKULL[0][0] else SKULL[-1]
    return edge[1], edge[2], edge[3]


def face_at(left, up):
    """How far forward the front of the face is at a point."""
    hw, hd, fwd = skull_at(up)
    return fwd + hd * math.sqrt(max(0.0, 1.0 - (left / hw) ** 2))


def shell(up_from, up_to, grow, steps=4, shift=0.0):
    """Rings that follow the skull, `grow` bigger, for hats and hair."""
    rings = []
    for i in range(steps + 1):
        up = up_from + (up_to - up_from) * i / steps
        hw, hd, fwd = skull_at(up)
        rings.append((up, hw + grow, hd + grow, fwd + shift, 0.0, 0.5))
    return rings


def build_head():
    p = Part("head")
    p.loft([(-0.05, 0.058, 0.060, 0.0, 0.0, 0.5), (0.06, 0.060, 0.062, 0.0, 0.0, 0.5)], "skin")
    p.loft([(*ring, 0.0, 0.5) for ring in SKULL], "skin", sides=32)
    # A tapered bridge blends into the cheeks. Turn the eyes and brows to
    # follow the curve of the face, especially in a three-quarter view.
    p.loft([(0.122, 0.016, 0.011, 0.136), (0.132, 0.022, 0.018, 0.145),
            (0.143, 0.021, 0.022, 0.145), (0.158, 0.017, 0.019, 0.141),
            (0.195, 0.012, 0.009, 0.132)], "skin", sides=16)
    for side in (-1.0, 1.0):
        x = side * 0.051
        front = face_at(x, 0.176)
        turn = side * 0.40
        p.ball((x, front - 0.003, 0.176), 0.020, "eye", squash=(1.0, 0.42, 0.57), yaw=turn)
        p.ball((x * 0.99, front + 0.004, 0.177), 0.0105, "dark", squash=(1.0, 0.40, 1.0), yaw=turn)
        p.ball((x - 0.003, front + 0.008, 0.18), 0.0028, "eye")
        p.ball((x, face_at(x, 0.203), 0.203), 0.031, "hair", squash=(1.0, 0.19, 0.18), yaw=turn)
        p.ball((side * 0.13, 0.0, 0.157), 0.030, "skin", squash=(0.55, 0.78, 1.14))
        p.ball((side * 0.014, face_at(0.014, 0.094), 0.094), 0.017, "dark",
               squash=(1.0, 0.14, 0.145), yaw=side * 0.12)
    return p.build((0.0, 0.02, HIP_HEIGHT + NECK_UP))


def head_part(name):
    return Part(name)


def finish_head_part(p):
    return p.build((0.0, 0.02, HIP_HEIGHT + NECK_UP))


def build_hair():
    # Bare head: the top of the hair, with a little height at the front.
    p = head_part("hair_top")
    p.loft(shell(0.217, 0.330, 0.011, steps=5) + [(0.345, 0.026, 0.031)], "hair")
    p.ball((-0.026, 0.077, 0.285), 0.064, "hair", squash=(1.45, 0.72, 0.69), yaw=-0.27)
    p.ball((0.054, 0.073, 0.273), 0.055, "hair", squash=(1.15, 0.74, 0.65), yaw=0.45)
    finish_head_part(p)

    # Short back and sides. It sits back from the face, so only shows behind the ears.
    p = head_part("hair_short")
    p.loft([(0.076, 0.054, 0.041, -0.06), (0.098, 0.097, 0.064, -0.059),
            (0.140, 0.126, 0.096, -0.047), (0.185, 0.138, 0.118, -0.028),
            (0.223, 0.136, 0.127, -0.014)], "hair")
    for side in (-1, 1):
        p.loft([(0.149, 0.007, 0.012, 0.042, side * 0.122),
                (0.176, 0.013, 0.025, 0.047, side * 0.120),
                (0.222, 0.019, 0.046, 0.048, side * 0.110)], "hair", sides=12)
    finish_head_part(p)

    # Hockey hair: the flow out the back of the hat, worn on top of hair_short.
    p = head_part("hair_flow")
    p.loft([
        (-0.046, 0.090, 0.024, -0.125),
        (-0.014, 0.135, 0.046, -0.122),
        (0.029, 0.142, 0.055, -0.115),
        (0.081, 0.104, 0.046, -0.089, 0.0, 0.5),
        (0.130, 0.087, 0.041, -0.089, 0.0, 0.5),
        (0.215, 0.077, 0.040, -0.089, 0.0, 0.5),
    ], "hair")
    for side in (-1.0, 1.0):
        p.loft([(-0.018, 0.014, 0.025, -0.119, side * 0.130),
                (0.018, 0.032, 0.06, -0.091, side * 0.121),
                (0.064, 0.027, 0.046, -0.064, side * 0.089),
                (0.106, 0.021, 0.031, -0.052, side * 0.079)], "hair", sides=16)
    finish_head_part(p)

    # A full beard, mustache included. It hides the mouth.
    p = head_part("beard")
    p.loft([
        (0.018, 0.037, 0.046, 0.059, 0.0, 0.47),
        (0.032, 0.076, 0.081, 0.044, 0.0, 0.47),
        (0.058, 0.106, 0.108, 0.024, 0.0, 0.47),
        (0.100, 0.129, 0.130, 0.012, 0.0, 0.47),
        (0.133, 0.132, 0.116, -0.002, 0.0, 0.47),
    ], "hair")
    p.ball((0.0, face_at(0.0, 0.118) + 0.004, 0.118), 0.046, "hair", squash=(1.0, 0.42, 0.30))
    finish_head_part(p)

    p = head_part("mustache")
    for side in (-1.0, 1.0):
        p.loft([(0.087, 0.005, 0.004, 0.127, side * 0.047),
                (0.101, 0.013, 0.010, 0.129, side * 0.041),
                (0.111, 0.027, 0.013, 0.135, side * 0.023),
                (0.122, 0.020, 0.011, 0.137, side * 0.018),
                (0.126, 0.010, 0.006, 0.137, side * 0.014)], "hair", sides=16)
    finish_head_part(p)


def build_headwear():
    # Toque: knit cuff, crown and a pom.
    p = head_part("hat_toque")
    p.loft([(0.218, 0.143, 0.149, 0.0, 0.0, 0.5),
            (0.225, 0.151, 0.157, 0.0, 0.0, 0.5),
            (0.246, 0.152, 0.158, -0.002, 0.0, 0.5),
            (0.284, 0.145, 0.150, -0.004, 0.0, 0.5),
            (0.295, 0.136, 0.142, -0.004, 0.0, 0.5)],
           "hat_trim", sides=112, ribs=0.0016)
    p.loft([
        (0.286, 0.136, 0.142, -0.004, 0.0, 0.5),
        (0.319, 0.134, 0.140, -0.008, 0.0, 0.5),
        (0.355, 0.119, 0.125, -0.010, 0.0, 0.5),
        (0.395, 0.085, 0.090, -0.014, 0.0, 0.5),
        (0.422, 0.040, 0.045, -0.018, 0.0, 0.5),
    ], "toque", cap_start=False)
    p.ball((0.0, -0.02, 0.458), 0.059, "hat_trim", subdivisions=3)
    finish_head_part(p)

    # Beanie: a snug watch cap that slouches off the back of the head.
    p = head_part("hat_beanie")
    p.loft(shell(0.222, 0.238, 0.016, steps=1), "hat_trim", sides=88, ribs=0.0014)
    p.loft(shell(0.236, 0.258, 0.013, steps=1) + [
        (0.280, 0.130, 0.138, -0.006, 0.0, 0.5),
        (0.330, 0.112, 0.122, -0.022, 0.0, 0.5),
        (0.362, 0.078, 0.090, -0.046, 0.0, 0.5),
        (0.374, 0.034, 0.042, -0.064, 0.0, 0.5),
    ], "toque", cap_start=False)
    finish_head_part(p)

    # Helmet: a shell over the top, sides and back, open at the face.
    p = head_part("hat_helmet")
    open_face = lambda angle: not (38.0 < angle < 142.0)
    p.loft(shell(0.120, 0.232, 0.018, steps=3), "toque", keep=open_face)
    p.loft(shell(0.228, 0.300, 0.018, steps=3) + [
        (0.325, 0.098, 0.106, -0.006, 0.0, 0.5),
        (0.343, 0.050, 0.056, -0.006, 0.0, 0.5),
    ], "toque", cap_start=False)
    # Brow ridge, crown, ear guards and a chin strap.
    p.loft(shell(0.221, 0.245, 0.024, steps=2), "hat_trim")
    p.loft([(-0.12, 0.030, 0.008, 0.337), (0.0, 0.034, 0.010, 0.345), (0.10, 0.030, 0.008, 0.318)],
           "hat_trim", axis="fwd")
    for side in (-1.0, 1.0):
        p.ball((side * (skull_at(0.172)[0] + 0.016), 0.0, 0.172), 0.040, "dark", squash=(0.35, 1.0, 1.0))
        p.box((side * 0.128 - 0.004, side * 0.128 + 0.004), (0.035, 0.050), (0.060, 0.135), "dark")
    p.box((-0.128, 0.128), (0.040, 0.052), (0.050, 0.062), "dark")
    finish_head_part(p)

    # Ball cap, brim forward.
    p = head_part("hat_cap")
    p.loft(shell(0.222, 0.290, 0.012, steps=2) + [
        (0.322, 0.100, 0.108, -0.006, 0.0, 0.5),
        (0.342, 0.046, 0.052, -0.006, 0.0, 0.5),
    ], "toque")
    p.loft([
        (0.085, 0.118, 0.007, 0.236),
        (0.185, 0.112, 0.007, 0.228),
        (0.250, 0.086, 0.006, 0.222),
        (0.268, 0.050, 0.005, 0.220),
    ], "hat_trim", axis="fwd")
    p.ball((0.0, -0.006, 0.347), 0.014, "hat_trim")
    finish_head_part(p)

    # Trapper: a fur-lined bomber hat, front flap turned up and ear flaps down.
    p = head_part("hat_trapper")
    p.loft(shell(0.222, 0.300, 0.016, steps=2) + [
        (0.334, 0.108, 0.116, -0.006, 0.0, 0.42),
        (0.350, 0.060, 0.066, -0.006, 0.0, 0.42),
    ], "toque")
    front = lambda angle: 30.0 < angle < 150.0
    p.loft(shell(0.226, 0.312, 0.034, steps=2), "hat_trim", keep=front)
    flaps = lambda angle: not (38.0 < angle < 142.0)
    p.loft(shell(0.050, 0.232, 0.022, steps=4), "toque", keep=flaps)
    p.loft(shell(0.028, 0.078, 0.032, steps=1), "hat_trim", keep=flaps)
    finish_head_part(p)

    # Ear band: a fleece band with a warmer over each ear. Hair shows above it.
    p = head_part("hat_band")
    p.loft(shell(0.216, 0.266, 0.018, steps=2), "toque", sides=88, ribs=0.0012)
    for side in (-1.0, 1.0):
        p.ball((side * (skull_at(0.180)[0] + 0.012), 0.0, 0.182), 0.046, "hat_trim", squash=(0.42, 1.0, 1.0))
    finish_head_part(p)

    # Sunglasses.
    p = head_part("shades")
    for side in (-1.0, 1.0):
        x = side * 0.054
        p.ball((x, face_at(x, 0.180) + 0.007, 0.180), 0.036, "lens",
               squash=(1.26, 0.37, 0.79), subdivisions=3, yaw=side * 0.37)
        p.loft([(0.0, 0.005, 0.006, 0.182, side * 0.138),
                (0.081, 0.005, 0.007, 0.186, side * 0.119),
                (0.121, 0.006, 0.007, 0.188, side * 0.090)], "dark", axis="fwd", sides=8)
    p.box((-0.024, 0.024), (0.145, 0.157), (0.184, 0.194), "dark")
    finish_head_part(p)


def build_thigh(side, suffix):
    p = Part("thigh_" + suffix)
    # Breezers leg, flaring slightly, ending just above the knee.
    p.loft([
        (0.065, 0.070, 0.092),
        (0.015, 0.107, 0.127),
        (-0.10, 0.120, 0.141),
        (-0.23, 0.122, 0.134),
        (-0.29, 0.124, 0.136),
        (-0.32, 0.121, 0.134),
        (-0.333, 0.110, 0.122),
    ], "pants")
    # Follow the curve of the leg with the piping down the outside seam.
    p.loft([(0.0, 0.005, 0.019, 0, side * 0.109),
            (-0.10, 0.005, 0.019, 0, side * 0.120),
            (-0.23, 0.005, 0.019, 0, side * 0.122),
            (-0.29, 0.005, 0.019, 0, side * 0.124),
            (-0.32, 0.005, 0.019, 0, side * 0.121)], "pants_stripe", sides=8)
    p.loft([(-0.30, 0.091, 0.099, 0.004), (-0.392, 0.083, 0.094, 0.006),
            (-THIGH, 0.082, 0.088, 0.006), (-THIGH - 0.055, 0.060, 0.064, 0.008),
            (-THIGH - 0.080, 0.029, 0.032, 0.008)], "sock")
    return p.build((side * HIP_HALF_WIDTH, 0.0, HIP_HEIGHT))


def build_shin(side, suffix):
    p = Part("shin_" + suffix)
    # Knee cap of the shin pad, pushing forward under the sock.
    p.loft([
        (0.072, 0.046, 0.051, 0.014),
        (0.045, 0.075, 0.082, 0.020),
        (0.006, 0.089, 0.099, 0.024),
        (-0.037, 0.091, 0.103, 0.023),
        (-0.091, 0.083, 0.093, 0.016),
        (-0.122, 0.086, 0.093, 0.012),
        (-0.17, 0.083, 0.092, 0.012),
        (-0.205, 0.082, 0.091, 0.011),
        (-0.235, 0.081, 0.090, 0.010),
        (-0.27, 0.078, 0.087, 0.009),
        (-0.33, 0.071, 0.079, 0.006),
        (-0.37, 0.064, 0.072, 0.004),
        (-0.41, 0.054, 0.059),
        (-SHIN - 0.015, 0.045, 0.050),
    ], ["sock"] * 6 + ["sock_stripe", "sock", "sock_stripe"] + ["sock"] * 4)
    return p.build((side * HIP_HALF_WIDTH, 0.0, HIP_HEIGHT - THIGH))


def build_skate(side, suffix):
    p = Part("skate_" + suffix)
    # Boot: the ankle cuff, then the foot running forward to a low toe.
    p.loft([
        (0.066, 0.051, 0.063, -0.018),
        (0.121, 0.059, 0.082, -0.013),
        (0.176, 0.065, 0.083, -0.008),
        (0.221, 0.070, 0.085, 0.001),
        (0.238, 0.066, 0.082, 0.005),
    ], "skate")
    p.loft([
        (-0.095, 0.035, 0.035, 0.092),
        (-0.075, 0.053, 0.047, 0.098),
        (0.018, 0.057, 0.067, 0.117),
        (0.068, 0.059, 0.051, 0.101),
        (0.119, 0.057, 0.037, 0.087),
        (0.161, 0.055, 0.033, 0.083),
        (0.186, 0.045, 0.029, 0.08),
        (0.199, 0.022, 0.018, 0.079),
    ], "skate", axis="fwd")
    # Tongue, laces and tendon guard. Keep the tongue clear of the shin
    # even with the knees bent in the skating stance.
    p.loft([(0.127, 0.04, 0.017, 0.087), (0.162, 0.044, 0.019, 0.077),
            (0.245, 0.048, 0.020, 0.091), (0.264, 0.04, 0.014, 0.094)], "skate")
    for height, front in [(0.128, 0.115), (0.149, 0.100), (0.17, 0.096),
                          (0.191, 0.10), (0.212, 0.104), (0.233, 0.108)]:
        for direction in (-1, 1):
            p.loft([(height - 0.01, 0.005, 0.005, front - 0.009, -direction * 0.038),
                    (height, 0.005, 0.005, front + 0.003),
                    (height + 0.01, 0.005, 0.005, front - 0.009, direction * 0.038)], "lace", sides=6)
    p.loft([(0.12, 0.038, 0.014, -0.081), (0.23, 0.043, 0.015, -0.082),
            (0.270, 0.037, 0.011, -0.09), (0.283, 0.026, 0.008, -0.095)], "skate")
    # Blade holder and steel.
    p.prism([(-0.084, 0.061), (-0.008, 0.055), (0.005, 0.04), (0.075, 0.04),
             (0.092, 0.055), (0.165, 0.057), (0.186, 0.032), (0.130, 0.022), (-0.070, 0.022), (-0.116, 0.032)],
            (-0.016, 0.016), "holder")
    p.prism([(-0.136, 0.023), (0.200, 0.023), (0.211, 0.012), (0.186, 0.0), (-0.112, 0.0), (-0.142, 0.010)],
            (-0.005, 0.005), "steel")
    return p.build((side * 0.17, 0.0, 0.0))


def build_upper_arm(side, suffix):
    p = Part("upper_arm_" + suffix)
    # The sleeve rounds over the shoulder pads, gathers slightly at the
    # elbow, then rolls under so the joint stays covered as the arm bends.
    p.loft([
        (0.061, 0.030, 0.043, 0.0, -side * 0.038),
        (0.052, 0.067, 0.075, 0.0, -side * 0.032),
        (0.028, 0.092, 0.098, 0.0, -side * 0.019),
        (-0.014, 0.104, 0.109, 0.0, -side * 0.010),
        (-0.060, 0.097, 0.105),
        (-0.131, 0.090, 0.098),
        (-0.161, 0.093, 0.099),
        (-0.200, 0.087, 0.095),
        (-0.260, 0.082, 0.089),
        (-0.288, 0.081, 0.087),
        (-0.305, 0.085, 0.091),
        (-UPPER_ARM, 0.079, 0.085),
        (-UPPER_ARM - 0.040, 0.063, 0.069),
        (-UPPER_ARM - 0.071, 0.029, 0.032),
    ], ["yoke"] * 4 + ["jersey"] * 3 + ["armband"] + ["jersey"] * 5)
    return p.build((side * SHOULDER_HALF_WIDTH, 0.0, HIP_HEIGHT + SHOULDER_UP))


def build_forearm(side, suffix):
    p = Part("forearm_" + suffix)
    p.loft([(0.065, 0.035, 0.039), (0.030, 0.069, 0.075), (-0.020, 0.077, 0.082),
            (-0.083, 0.072, 0.076), (-0.120, 0.071, 0.075), (-0.160, 0.070, 0.075)],
           ["jersey"] * 4 + ["cuff"])
    # The split cuff follows the sleeve while the hand rolls inside it.
    p.loft([
        (-0.144, 0.080, 0.086),
        (-0.149, 0.093, 0.099),
        (-0.159, 0.094, 0.100),
        (-0.165, 0.091, 0.097),
        (-0.197, 0.084, 0.090),
        (-0.203, 0.074, 0.079),
        (-0.209, 0.081, 0.085),
        (-0.228, 0.077, 0.080),
        (-0.239, 0.068, 0.071),
        (-FOREARM, 0.058, 0.060),
        (-0.266, 0.044, 0.046),
    ], ["glove_trim"] * 2 + ["glove"] * 3 + ["glove_trim"] * 3 + ["glove"] * 2)
    return p.build((side * SHOULDER_HALF_WIDTH, 0.0, HIP_HEIGHT + SHOULDER_UP - UPPER_ARM))


def build_glove(side, suffix):
    """Closed grip with a clear bore along local up. The knuckles point
    forward, the index finger is highest and the backhand faces outwards.
    """
    p = Part("glove_" + suffix)

    def pad(x, y, z, width, height, depth, material="glove"):
        # Rolled edges on the individual foam blocks leave a narrow channel
        # of the underlying shell visible as the glove turns.
        p.loft([(z + depth * t, width * scale, height * scale, y, side * x, 0.27)
                for t, scale in [(-1, 0.73), (-0.68, 0.97), (0, 1), (0.68, 0.97), (1, 0.73)]],
               material, axis="fwd", sides=12)

    # Leather palm narrows toward the shaft, backed by four padded rolls.
    p.loft([
        (-0.133, 0.034, 0.041, 0, side * 0.012),
        (-0.095, 0.052, 0.059, 0, side * 0.012),
        (-0.067, 0.049, 0.065, 0, side * 0.014),
        (-0.040, 0.040, 0.065, 0, side * 0.023),
        (-0.018, 0.023, 0.063, 0, side * 0.040),
        (0.016, 0.022, 0.060, 0, side * 0.041),
        (0.032, 0.016, 0.056, 0, side * 0.041),
    ], ["glove_trim", "palm", "palm", "palm", "glove_trim", "glove_trim"], axis="fwd")
    # A dark gusset joins the rolls and individual finger stalls.
    pad(0.049, 0, -0.028, 0.015, 0.063, 0.073, "dark")
    pad(0.001, 0, 0.037, 0.046, 0.060, 0.012, "dark")
    pad(-0.031, 0, 0.006, 0.012, 0.059, 0.033, "dark")
    for i in range(4):
        pad(0.060, 0, -0.087 + 0.029 * i, 0.019, 0.069 - 0.001 * i, 0.014)
    pad(0.021, -0.061, -0.045, 0.031, 0.013, 0.044, "glove_trim")

    # Four hooked fingers, each with separate proximal and fingertip pads.
    # In side view the knuckles wrap over the far edge of the handle, then
    # fold back towards the palm. The little finger is shorter.
    for i, y in enumerate((-0.048, -0.016, 0.016, 0.048)):
        reach = (0.049, 0.056, 0.058, 0.055)[i]
        pad(0.043, y, 0.018, 0.024, 0.015, reach * 0.48)
        pad(0.005, y, reach - 0.012, 0.032, 0.0155, 0.016, "glove_trim")
        pad(0.005, y, reach + 0.001, 0.030, 0.0145, 0.012)
        pad(-0.033, y, 0.016, 0.016, 0.015, reach * 0.54)
        pad(-0.032, y, -0.019, 0.014, 0.014, 0.014, "glove_trim")

    # Two-piece thumb guard crosses the index finger from the palm side.
    p.loft([(-0.095, 0.025, 0.028, 0.036, -side * 0.015),
            (-0.062, 0.027, 0.029, 0.048, -side * 0.031),
            (-0.042, 0.024, 0.025, 0.053, -side * 0.043),
            (-0.029, 0.019, 0.020, 0.052, -side * 0.048)], "glove", axis="fwd")
    pad(-0.050, 0.044, -0.010, 0.018, 0.021, 0.029, "glove_trim")
    pad(-0.059, 0.044, -0.010, 0.013, 0.018, 0.025)
    elbow = HIP_HEIGHT + SHOULDER_UP - UPPER_ARM
    obj = p.build((side * SHOULDER_HALF_WIDTH, 0, elbow - FOREARM - WRIST_TO_GRIP))
    obj.rotation_euler.x = math.pi / 2  # Point down in Blender's rest pose.


def build_stick():
    # One continuous surface from toe to knob. The shaft is on local up so
    # the hands can slide along it. Describe the blade as it sits on the ice,
    # then rotate each cross section into shaft space at the same fixed lie.
    stick = Part("stick")
    lie = math.radians(53)
    c, s = math.cos(lie), math.sin(lie)
    rings = []
    bands = []

    def section(sole_z, sole_y, top_z, top_y, width, curve=0):
        z = (sole_z + top_z) / 2
        y = (sole_y + top_y) / 2 - 0.04
        dz, dy = top_z - sole_z, top_y - sole_y
        tilt = math.atan2(dy, dz) + lie - math.pi / 2
        rings.append((s * y - c * z, width, math.hypot(dz, dy) / 2, s * z + c * y, curve, 0.29, tilt))

    # A right-shot mid-toe curve with a rounded toe and a gently rockered sole.
    # Mirror the whole stick for left shots in SkaterVisual.
    for z, sole, top, width, curve in [
        (0.296, 0.039, 0.051, 0.0040, 0.033),
        (0.292, 0.027, 0.062, 0.0053, 0.031),
        (0.283, 0.016, 0.070, 0.0057, 0.027),
        (0.268, 0.008, 0.075, 0.0060, 0.021),
        (0.246, 0.004, 0.076, 0.0063, 0.014),
        (0.206, 0.001, 0.073, 0.0066, 0.006),
        (0.160, 0.000, 0.069, 0.0069, 0.002),
        (0.112, 0.000, 0.066, 0.0071, 0.0005),
        (0.058, 0.000, 0.065, 0.0075, 0),
    ]:
        section(z, sole, z, top, width, curve)
    bands.extend(["tape"] * (len(rings) - 1))

    # Fan the sections around the outside of the heel. The inner edge rounds
    # more tightly, blending the tall blade back into the rectangular shaft.
    section(0.036, 0.001, 0.036, 0.068, 0.0078)
    section(0.008, 0.002, 0.020, 0.072, 0.0081)
    section(-0.010, 0.005, 0.009, 0.078, 0.0083)
    section(-0.021, 0.012, 0.000, 0.085, 0.0085)
    section(-0.030, 0.026, -0.008, 0.093, 0.0087)
    section(-0.037, 0.044, -0.016, 0.103, 0.0090)
    section(-0.047, 0.065, -0.026, 0.115, 0.0093)
    rings.extend([(0.095, 0.0096, 0.021, 0, 0, 0.27), (0.135, 0.010, 0.018, 0, 0, 0.24)])
    bands.extend(["blade"] * (len(rings) - 1 - len(bands)))

    for height, material in [(0.32, "shaft"), (0.36, "shaft_accent"), (0.376, "shaft"),
                             (0.391, "shaft_accent"), (0.92, "shaft"), (1.02, "shaft_accent"),
                             (1.034, "shaft"), (1.048, "shaft_accent"), (1.217, "shaft")]:
        rings.append((height, 0.012, 0.016, 0, 0, 0.16))
        bands.append(material)
    # Raised overlapping wraps, then a wider stop just beyond the pinky.
    for i in range(8):
        z = 1.218 + 0.018 * i
        rings.extend([(z, 0.0138, 0.0178, 0, 0, 0.25), (z + 0.017, 0.013, 0.017, 0, 0, 0.25)])
        bands.extend(["grip", "grip"])
    rings.extend([(1.366, 0.019, 0.023), (1.387, 0.019, 0.023), (1.393, 0.016, 0.020)])
    stick.loft(rings, bands + ["grip"] * 3, sides=16)
    obj = stick.build((-0.45, 0.55, 0.04))
    obj.rotation_euler.x = lie - math.pi / 2  # Rest the blade flat in Blender.


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    return scene


def export_glb(path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in bpy.context.scene.objects:
        obj.select_set(obj.type == "MESH")
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_apply=True,
        export_vertex_color="ACTIVE",
        export_yup=True,
        export_animations=False,
    )


def main():
    reset_scene()
    make_materials()
    build_torso()
    build_hood()
    build_head()
    build_hair()
    build_headwear()
    for side, suffix in ((1.0, "L"), (-1.0, "R")):
        build_thigh(side, suffix)
        build_shin(side, suffix)
        build_skate(side, suffix)
        build_upper_arm(side, suffix)
        build_forearm(side, suffix)
        build_glove(side, suffix)
    build_stick()
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)
    export_glb(GLB_PATH)
    tris = sum(len(p.vertices) - 2 for o in bpy.context.scene.objects if o.type == "MESH" for p in o.data.polygons)
    print("SKATER BUILT: %d parts, %d triangles" % (len(bpy.context.scene.objects), tris))
    print("  " + BLEND_PATH)
    print("  " + GLB_PATH)


if __name__ == "__main__":
    main()
