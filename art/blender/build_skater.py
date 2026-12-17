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
    forearm_L/R  origin: elbow                     extends down 0.34 m to the grip (glove included)
    stick_shaft  origin: heel of the blade         extends up 1.5 m
    stick_blade  origin: heel of the blade         extends forward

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
FOREARM = 0.34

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
    "glove": ((0.30, 0.17, 0.07), 0.75, 0.0),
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

    def loft(self, rings, material, axis="up", sides=12, smooth=True,
             cap_start=True, cap_end=True, keep=None):
        """Skin a tube through a list of rings.

        With axis "up" each ring is (up, half_width, half_depth) and then
        optionally (..., forward_offset, left_offset, corner): the rings are
        stacked vertically. With axis "fwd" each ring is (forward, half_width,
        half_height, up_offset, left_offset, corner) and the tube runs front to
        back, which suits boots and brims.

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
            corner = ring[5] if len(ring) > 5 else 0.36
            power = 2.0 / (2.0 + (0.5 - corner) * 10.0)
            loop = []
            for k in range(sides):
                angle = 2.0 * math.pi * k / sides
                c, s = math.cos(angle), math.sin(angle)
                x = hw * math.copysign(abs(c) ** power, c)
                y = hd * math.copysign(abs(s) ** power, s)
                if axis == "up":
                    loop.append(self.bm.verts.new(P(left + x, off + y, t)))
                else:
                    loop.append(self.bm.verts.new(P(left + x, t, off + y)))
            loops.append(loop)
        faces = []
        for a, b in zip(loops, loops[1:]):
            for i in range(sides):
                j = (i + 1) % sides
                if keep is not None and not keep(360.0 * (i + 0.5) / sides):
                    continue
                faces.append(self.bm.faces.new((a[i], a[j], b[j], b[i])))
        if keep is None:
            if cap_start:
                faces.append(self.bm.faces.new(list(reversed(loops[0]))))
            if cap_end:
                faces.append(self.bm.faces.new(loops[-1]))
        self._finish_faces(faces, material, smooth)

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

    def ball(self, center, radius, material, squash=(1.0, 1.0, 1.0), subdivisions=2, smooth=True):
        """A sphere. squash scales it (left, forward, up)."""
        made = bmesh.ops.create_icosphere(self.bm, subdivisions=subdivisions, radius=radius)
        verts = made["verts"]
        for v in verts:
            v.co = Vector((v.co.x * squash[0], v.co.y * squash[1], v.co.z * squash[2])) + P(*center)
        faces = {f for v in verts for f in v.link_faces}
        self._finish_faces(faces, material, smooth)

    def build(self, origin):
        """Turn the shapes into a Blender object whose origin is at `origin` (character space)."""
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces[:])
        # Smooth shading everywhere except across real creases and colour changes.
        for edge in self.bm.edges:
            if len(edge.link_faces) == 2:
                a, b = edge.link_faces
                if a.material_index != b.material_index or edge.calc_face_angle(0.0) > SHARP_ANGLE:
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
        return obj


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
    # Breezers (hockey pants) around the hips.
    p.loft([(-0.15, 0.205, 0.150), (-0.04, 0.232, 0.165), (0.09, 0.228, 0.162)], "pants")
    # A baggy jersey over shoulder pads, in bands so designs can recolour them.
    p.loft([(0.055, 0.246, 0.172), (0.115, 0.250, 0.176)], "hem", cap_end=False)
    p.loft([(0.115, 0.250, 0.176), (0.200, 0.257, 0.181, 0.003)], "jersey", cap_start=False, cap_end=False)
    p.loft([(0.200, 0.259, 0.183, 0.003), (0.270, 0.265, 0.187, 0.006)], "band")
    # Kept clear for the crest on the chest and the number on the back.
    p.loft([(0.270, 0.265, 0.187, 0.006), (0.44, 0.292, 0.186, 0.008)], "jersey", cap_start=False, cap_end=False)
    # Square shoulders, the shape shoulder pads give.
    p.loft([
        (0.44, 0.292, 0.186, 0.008),
        (0.505, 0.322, 0.172, 0.004, 0.0, 0.42),
        (0.548, 0.296, 0.150, 0.002, 0.0, 0.45),
        (0.585, 0.190, 0.124, 0.0, 0.0, 0.45),
        (0.615, 0.095, 0.090, 0.008, 0.0, 0.45),
    ], "yoke", cap_start=False)
    p.loft([(0.595, 0.084, 0.084, 0.010, 0.0, 0.5), (0.640, 0.077, 0.079, 0.012, 0.0, 0.5)], "collar")
    return p.build((0.0, 0.0, HIP_HEIGHT))


def build_hood():
    """A hoodie worn under the jersey: the hood bunched behind the neck and its collar."""
    p = Part("hood")
    p.ball((0.0, -0.118, 0.585), 0.115, "hood", squash=(1.25, 0.72, 0.78))
    p.loft([(0.59, 0.105, 0.100, -0.005, 0.0, 0.5), (0.665, 0.092, 0.092, 0.0, 0.0, 0.5)], "hood")
    return p.build((0.0, 0.0, HIP_HEIGHT))


# The skull, bottom to top: (up, half_width, half_depth, forward_offset).
SKULL = [
    (0.035, 0.060, 0.062, 0.030),
    (0.065, 0.098, 0.100, 0.018),
    (0.110, 0.122, 0.124, 0.008),
    (0.165, 0.132, 0.136, 0.004),
    (0.225, 0.132, 0.138, 0.000),
    (0.275, 0.118, 0.126, -0.004),
    (0.312, 0.085, 0.092, -0.006),
    (0.330, 0.040, 0.045, -0.006),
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
    p.loft([(r[0], r[1], r[2], r[3], 0.0, 0.47) for r in SKULL], "skin")
    p.ball((0.0, face_at(0.0, 0.148) + 0.006, 0.148), 0.031, "skin", squash=(0.82, 1.0, 1.2), subdivisions=1)
    for side in (-1.0, 1.0):
        x = side * 0.052
        front = face_at(x, 0.178)
        p.ball((x, front - 0.010, 0.178), 0.024, "eye", squash=(1.0, 0.7, 0.95))
        p.ball((x * 0.96, front + 0.004, 0.176), 0.0125, "dark", squash=(1.0, 0.6, 1.0), subdivisions=1)
        p.ball((x, face_at(x, 0.208) - 0.003, 0.208), 0.030, "hair", squash=(1.0, 0.35, 0.20), subdivisions=1)
        hw = skull_at(0.172)[0]
        p.ball((side * hw, 0.0, 0.172), 0.030, "skin", squash=(0.5, 0.8, 1.1), subdivisions=1)
    p.ball((0.0, face_at(0.0, 0.092) - 0.005, 0.092), 0.030, "dark", squash=(1.0, 0.3, 0.16), subdivisions=1)
    return p.build((0.0, 0.02, HIP_HEIGHT + NECK_UP))


def head_part(name):
    return Part(name)


def finish_head_part(p):
    return p.build((0.0, 0.02, HIP_HEIGHT + NECK_UP))


def build_hair():
    # Bare head: the top of the hair, with a little height at the front.
    p = head_part("hair_top")
    p.loft(shell(0.212, 0.330, 0.011, steps=5), "hair")
    p.ball((0.0, 0.085, 0.262), 0.060, "hair", squash=(1.5, 0.8, 0.55), subdivisions=1)
    finish_head_part(p)

    # Short back and sides. It sits back from the face, so only shows behind the ears.
    p = head_part("hair_short")
    p.loft(shell(0.118, 0.228, 0.008, steps=3, shift=-0.034), "hair")
    finish_head_part(p)

    # Hockey hair: the flow out the back of the hat, worn on top of hair_short.
    p = head_part("hair_flow")
    p.loft([
        (-0.045, 0.118, 0.034, -0.128, 0.0, 0.45),
        (0.020, 0.146, 0.052, -0.120, 0.0, 0.45),
        (0.120, 0.138, 0.056, -0.118, 0.0, 0.45),
        (0.230, 0.122, 0.048, -0.112, 0.0, 0.45),
    ], "hair")
    for side in (-1.0, 1.0):
        p.ball((side * 0.128, -0.070, 0.050), 0.048, "hair", squash=(0.8, 1.1, 1.3), subdivisions=1)
    finish_head_part(p)

    # A full beard, mustache included. It hides the mouth.
    p = head_part("beard")
    p.loft([
        (0.016, 0.066, 0.068, 0.036, 0.0, 0.47),
        (0.058, 0.106, 0.108, 0.024, 0.0, 0.47),
        (0.100, 0.129, 0.130, 0.012, 0.0, 0.47),
        (0.128, 0.134, 0.126, 0.002, 0.0, 0.47),
    ], "hair")
    p.ball((0.0, face_at(0.0, 0.118) + 0.004, 0.118), 0.046, "hair", squash=(1.0, 0.42, 0.30), subdivisions=1)
    finish_head_part(p)

    p = head_part("mustache")
    p.ball((0.0, face_at(0.0, 0.116) + 0.002, 0.116), 0.046, "hair", squash=(1.0, 0.42, 0.26), subdivisions=1)
    for side in (-1.0, 1.0):
        p.ball((side * 0.040, face_at(0.04, 0.100) - 0.002, 0.100), 0.020, "hair", squash=(0.8, 0.5, 1.0), subdivisions=1)
    finish_head_part(p)


def build_headwear():
    # Toque: knit cuff, crown and a pom.
    p = head_part("hat_toque")
    p.loft(shell(0.222, 0.292, 0.013, steps=2), "hat_trim")
    p.loft([
        (0.286, 0.136, 0.142, -0.004, 0.0, 0.5),
        (0.345, 0.122, 0.128, -0.008, 0.0, 0.5),
        (0.395, 0.085, 0.090, -0.014, 0.0, 0.5),
        (0.422, 0.040, 0.045, -0.018, 0.0, 0.5),
    ], "toque", cap_start=False)
    p.ball((0.0, -0.02, 0.458), 0.058, "hat_trim", subdivisions=1)
    finish_head_part(p)

    # Beanie: a snug watch cap that slouches off the back of the head.
    p = head_part("hat_beanie")
    p.loft(shell(0.222, 0.238, 0.016, steps=1), "hat_trim")
    p.loft(shell(0.236, 0.280, 0.013, steps=2), "toque", cap_start=False, cap_end=False)
    p.loft([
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
    # Brow ridge, a centre ridge with vents, ear guards and a chin strap.
    p.loft([(0.222, 0.118, 0.016, face_at(0.0, 0.232) + 0.012, 0.0, 0.3),
            (0.250, 0.112, 0.012, face_at(0.0, 0.250) + 0.014, 0.0, 0.3)], "hat_trim")
    p.loft([(-0.12, 0.030, 0.008, 0.337), (0.0, 0.034, 0.010, 0.345), (0.10, 0.030, 0.008, 0.318)],
           "hat_trim", axis="fwd")
    for side in (-1.0, 1.0):
        p.ball((side * (skull_at(0.172)[0] + 0.016), 0.0, 0.172), 0.040, "dark", squash=(0.35, 1.0, 1.0), subdivisions=1)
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
    p.ball((0.0, -0.006, 0.347), 0.014, "hat_trim", subdivisions=1)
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
    p.loft(shell(0.205, 0.262, 0.013, steps=2), "toque", cap_start=False, cap_end=False)
    for side in (-1.0, 1.0):
        p.ball((side * (skull_at(0.180)[0] + 0.012), 0.0, 0.182), 0.046, "hat_trim", squash=(0.42, 1.0, 1.0), subdivisions=1)
    finish_head_part(p)

    # Sunglasses.
    p = head_part("shades")
    for side in (-1.0, 1.0):
        x = side * 0.054
        p.ball((x, face_at(x, 0.180) - 0.002, 0.180), 0.036, "lens", squash=(1.15, 0.42, 0.78), subdivisions=1)
        p.box((side * 0.118 - 0.004, side * 0.118 + 0.004), (0.0, face_at(0.118, 0.186) + 0.03), (0.182, 0.192), "dark")
    p.box((-0.022, 0.022), (face_at(0.0, 0.186) + 0.002, face_at(0.0, 0.186) + 0.010), (0.184, 0.194), "dark")
    finish_head_part(p)


def build_thigh(side, suffix):
    p = Part("thigh_" + suffix)
    # Breezers leg, flaring slightly, ending just above the knee.
    p.loft([
        (0.03, 0.110, 0.132, 0.0, 0.0, 0.4),
        (-0.10, 0.120, 0.140, 0.0, 0.0, 0.4),
        (-0.30, 0.124, 0.137, 0.0, 0.0, 0.4),
        (-0.34, 0.108, 0.122, 0.0, 0.0, 0.4),
    ], "pants")
    # A stripe down the outside seam.
    p.box((side * 0.119, side * 0.1275), (-0.022, 0.022), (-0.305, 0.0), "pants_stripe")
    # Sock showing between the pants and the knee.
    p.loft([(-0.30, 0.084, 0.094, 0.004), (-THIGH - 0.01, 0.082, 0.094, 0.006)], "sock")
    return p.build((side * HIP_HALF_WIDTH, 0.0, HIP_HEIGHT))


def build_shin(side, suffix):
    p = Part("shin_" + suffix)
    # Knee cap of the shin pad, pushing forward under the sock.
    p.loft([(0.05, 0.078, 0.086, 0.012), (-0.02, 0.090, 0.102, 0.024), (-0.10, 0.084, 0.094, 0.016),
            (-0.17, 0.080, 0.089, 0.012)], "sock", cap_end=False)
    # Two stripes.
    p.loft([(-0.17, 0.084, 0.093, 0.012), (-0.205, 0.083, 0.092, 0.011)], "sock_stripe")
    p.loft([(-0.205, 0.079, 0.088, 0.011), (-0.235, 0.078, 0.087, 0.010)], "sock", cap_start=False, cap_end=False)
    p.loft([(-0.235, 0.082, 0.091, 0.010), (-0.27, 0.080, 0.089, 0.009)], "sock_stripe")
    p.loft([(-0.27, 0.076, 0.085, 0.009), (-0.40, 0.064, 0.072, 0.004), (-SHIN - 0.02, 0.058, 0.066, 0.0)],
           "sock", cap_start=False)
    return p.build((side * HIP_HALF_WIDTH, 0.0, HIP_HEIGHT - THIGH))


def build_skate(side, suffix):
    p = Part("skate_" + suffix)
    # Boot: the ankle cuff, then the foot running forward to a low toe.
    p.loft([
        (0.085, 0.050, 0.070, -0.018, 0.0, 0.4),
        (0.150, 0.054, 0.074, -0.016, 0.0, 0.4),
        (0.228, 0.058, 0.070, -0.010, 0.0, 0.4),
    ], "skate")
    p.loft([
        (-0.088, 0.044, 0.038, 0.092, 0.0, 0.34),
        (-0.020, 0.052, 0.048, 0.098, 0.0, 0.34),
        (0.070, 0.053, 0.040, 0.090, 0.0, 0.34),
        (0.140, 0.051, 0.032, 0.082, 0.0, 0.34),
        (0.192, 0.042, 0.026, 0.076, 0.0, 0.40),
    ], "skate", axis="fwd")
    # Laces up the front, and the tendon guard behind.
    p.loft([(0.045, 0.024, 0.006, 0.138), (0.125, 0.022, 0.006, 0.116)], "lace", axis="fwd", sides=6)
    p.box((-0.024, 0.024), (0.052, 0.064), (0.128, 0.222), "lace")
    p.box((-0.030, 0.030), (-0.098, -0.074), (0.105, 0.245), "skate")
    # Blade holder and steel.
    p.prism([(-0.105, 0.052), (0.165, 0.052), (0.186, 0.032), (0.130, 0.022), (-0.070, 0.022), (-0.116, 0.032)],
            (-0.016, 0.016), "holder")
    p.prism([(-0.136, 0.023), (0.200, 0.023), (0.211, 0.012), (0.186, 0.0), (-0.112, 0.0), (-0.142, 0.010)],
            (-0.005, 0.005), "steel")
    return p.build((side * 0.17, 0.0, 0.0))


def build_upper_arm(side, suffix):
    p = Part("upper_arm_" + suffix)
    # Shoulder cap, part of the yoke.
    p.loft([
        (0.046, 0.050, 0.070, 0.0, -side * 0.022, 0.5),
        (0.024, 0.078, 0.092, 0.0, -side * 0.010, 0.46),
        (-0.020, 0.092, 0.102, 0.0, 0.0, 0.42),
        (-0.060, 0.092, 0.100, 0.0, 0.0, 0.4),
    ], "yoke", cap_end=False)
    p.loft([(-0.060, 0.092, 0.100, 0.0, 0.0, 0.4), (-0.200, 0.084, 0.092)], "jersey", cap_start=False, cap_end=False)
    p.loft([(-0.200, 0.086, 0.094), (-0.260, 0.082, 0.089)], "armband")
    p.loft([(-0.260, 0.080, 0.087), (-UPPER_ARM - 0.012, 0.072, 0.078)], "jersey", cap_start=False)
    return p.build((side * SHOULDER_HALF_WIDTH, 0.0, HIP_HEIGHT + SHOULDER_UP))


def build_forearm(side, suffix):
    p = Part("forearm_" + suffix)
    p.loft([(0.035, 0.070, 0.076), (-0.020, 0.074, 0.080), (-0.120, 0.068, 0.072)], "jersey", cap_end=False)
    p.loft([(-0.120, 0.071, 0.075), (-0.160, 0.071, 0.075)], "cuff")
    # Glove: a flared cuff with a rolled edge, then the hand. The grip point is
    # 0.34 m down, inside the fist.
    p.loft([(-0.140, 0.081, 0.087), (-0.166, 0.086, 0.092)], "glove_trim")
    p.loft([
        (-0.164, 0.084, 0.090),
        (-0.205, 0.091, 0.097),
        (-0.248, 0.086, 0.092),
    ], "glove")
    p.loft([
        (-0.240, 0.074, 0.090, 0.012, 0.0, 0.4),
        (-0.300, 0.082, 0.106, 0.020, 0.0, 0.4),
        (-0.385, 0.078, 0.102, 0.022, 0.0, 0.4),
        (-0.415, 0.060, 0.080, 0.020, 0.0, 0.42),
    ], "glove")
    # Padded rolls across the back of the hand.
    for up in (-0.305, -0.348):
        p.loft([(up, 0.085, 0.109, 0.021, 0.0, 0.4), (up - 0.022, 0.085, 0.109, 0.022, 0.0, 0.4)], "glove_trim")
    # Thumb, on the inner side of each hand.
    p.ball((-side * 0.090, 0.030, -0.318), 0.042, "glove", squash=(0.72, 1.0, 1.3), subdivisions=1)
    return p.build((side * SHOULDER_HALF_WIDTH, 0.0, HIP_HEIGHT + SHOULDER_UP - UPPER_ARM))


def build_stick():
    shaft = Part("stick_shaft")
    shaft.loft([(0.02, 0.0100, 0.0140, 0.0, 0.0, 0.2), (0.30, 0.0110, 0.0150, 0.0, 0.0, 0.2),
                (1.40, 0.0110, 0.0150, 0.0, 0.0, 0.2)], "shaft", sides=8)
    # Where a composite stick carries its graphics.
    shaft.loft([(0.40, 0.0118, 0.0158, 0.0, 0.0, 0.2), (0.62, 0.0118, 0.0158, 0.0, 0.0, 0.2)], "shaft_accent", sides=8)
    shaft.loft([(1.04, 0.0118, 0.0158, 0.0, 0.0, 0.2), (1.12, 0.0118, 0.0158, 0.0, 0.0, 0.2)], "shaft_accent", sides=8)
    # Grip tape and the knob.
    shaft.loft([(1.36, 0.0135, 0.0175, 0.0, 0.0, 0.3), (1.50, 0.0135, 0.0175, 0.0, 0.0, 0.3)], "grip", sides=8)
    shaft.loft([(1.472, 0.0175, 0.0215, 0.0, 0.0, 0.4), (1.506, 0.0175, 0.0215, 0.0, 0.0, 0.4)], "grip", sides=8)
    shaft_obj = shaft.build((-0.45, 0.55, 0.0))

    blade = Part("stick_blade")
    blade.prism([(-0.032, 0.0), (0.045, 0.0), (0.045, 0.078), (-0.010, 0.080), (-0.032, 0.062)],
                (-0.0100, 0.0100), "blade")
    blade.prism([(0.030, 0.0), (0.250, 0.0), (0.284, 0.012), (0.295, 0.040), (0.280, 0.066), (0.240, 0.077), (0.030, 0.075)],
                (-0.0065, 0.0065), "tape")
    blade_obj = blade.build((-0.45, 0.55, 0.0))
    return shaft_obj, blade_obj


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
    build_stick()
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)
    export_glb(GLB_PATH)
    tris = sum(len(p.vertices) - 2 for o in bpy.context.scene.objects if o.type == "MESH" for p in o.data.polygons)
    print("SKATER BUILT: %d parts, %d triangles" % (len(bpy.context.scene.objects), tris))
    print("  " + BLEND_PATH)
    print("  " + GLB_PATH)


if __name__ == "__main__":
    main()
