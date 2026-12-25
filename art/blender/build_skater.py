"""Builds the pond hockey skater model from scratch.

    blender --background --python art/blender/build_skater.py

Writes art/blender/skater.blend and the skater and spectator GLBs in art/models.

WARNING: this rebuilds skater.blend from nothing. If you have edited the model
by hand in Blender, do not run this; run export_skater.py instead, which only
re-exports the .blend you already have.

How the model is put together
-----------------------------
The Blender source has individual parts and no animation clips. Godot binds
the meshes to a full-body skeleton at runtime and drives the joints
procedurally in src/skater/skater_visual.gd.

Each body part is its own object whose origin sits at the joint it pivots on:

    torso        origin: middle of the hips        extends up
    head         origin: base of the neck          extends up
    thigh_L/R    origin: hip joint                 extends down 0.44 m to the knee
    shin_L/R     origin: knee                      extends down 0.44 m to the ankle
    skate_L/R    origin: on the ice under the ankle
    upper_arm_L/R  origin: shoulder                elbow at 0.34 m, sleeve to cuff
    forearm_L/R  origin: elbow                     extends down 0.25 m to the wrist
    glove_L/R    origin: centre of the grip        +up runs down the shaft along the thumb
    glove_top    origin: on the tape below knob    +up runs down the shaft, wrist a ball over the knob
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

import json
import math
import os
import sys

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import face_textures

BLEND_PATH = os.path.join(HERE, "skater.blend")
GLB_PATH = os.path.normpath(os.path.join(HERE, "..", "models", "skater.glb"))

# Joint layout of the rest pose (metres). Must match skater_visual.gd.
HIP_HEIGHT = 0.94
HIP_HALF_WIDTH = 0.118
THIGH = 0.44
SHIN = 0.44
ANKLE = 0.15
SHOULDER_UP = 0.50      # above the hips
SHOULDER_HALF_WIDTH = 0.268
NECK_UP = 0.60
UPPER_ARM = 0.34
FOREARM = 0.25
WRIST_TO_GRIP = 0.09
# Where the top hand's wrist sits in the glove_top frame (Godot's hand frame:
# x across, y down the shaft, z out through the back of the glove), and the
# size of the ball it turns in. Must match TOP_WRIST in skater_visual.gd.
TOP_WRIST = (0.012, -0.090, 0.020)
TOP_WRIST_BALL = 0.048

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
    "flannel": ((0.65, 0.14, 0.14), 0.92, 0.0),
    "pants": ((0.035, 0.04, 0.06), 0.8, 0.0),
    "pants_stripe": ((0.035, 0.04, 0.06), 0.8, 0.0),
    "sock": (RED, 0.9, 0.0),
    "sock_stripe": (CREAM, 0.9, 0.0),
    # The person.
    "quarter": ((0.045, 0.052, 0.065), 0.38, 0.3),
    "skin": ((0.80, 0.52, 0.38), 0.7, 0.0),
    "hair": ((0.16, 0.10, 0.06), 0.9, 0.0),
    "iris": ((0.10, 0.17, 0.15), 0.24, 0.0),
    "eye": ((0.46, 0.42, 0.38), 0.5, 0.0),
    "dark": ((0.02, 0.02, 0.02), 0.6, 0.0),
    # Gear.
    "toque": (NAVY, 0.95, 0.0),
    "hat_trim": (CREAM, 0.95, 0.0),
    "lens": ((0.02, 0.03, 0.05), 0.15, 0.4),
    "visor": ((0.82, 0.92, 0.98), 0.05, 0.0),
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
        cloth = self.name.startswith(("upper_arm", "thigh", "shin")) or self.name == "torso"
        if cloth and sides >= 24:
            sides = 48
        # Add sections only to long cloth spans. Keep stripe breaks fixed and
        # carry the original span material and the rounded profile through.
        if cloth and sides >= 24 and isinstance(material, list):
            sections, panels = [rings[0]], []
            for a, b, panel in zip(rings, rings[1:], material):
                n = max(1, math.ceil(abs(a[0] - b[0]) / 0.021))
                def full(row):
                    return tuple(row) + (0, 0, 0, 0, 0, 0.44, 0)[len(row):]
                for j in range(1, n + 1):
                    sections.append(tuple(u + (v-u)*j/n for u, v in zip(full(a), full(b))))
                    panels.append(panel)
            rings, material = sections, panels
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
                if cloth and sides >= 24:
                    # Diagonal compression ridges gather at joints. Leave
                    # the front and back of the sweater clear for the badges.
                    phase = 0.9 if self.name.endswith("_R") else 0
                    pull = math.sin(9*angle + 6*t + phase) + 0.4*math.sin(17*angle - 13*t)
                    seam = math.sin(78*t + 2.6*math.sin(3*angle+phase) + 1.4*math.sin(5*angle+6*t))
                    if self.name == "torso":
                        gather = math.exp(-((t-0.165)/0.125)**2)
                        amp = 0.0048*(0.25 + 0.75*abs(c)**2 + gather)
                        if t > 0.26:
                            amp *= min(1, 4*c*c)
                    else:
                        joint = -0.327 if self.name.startswith("upper_arm") else -0.14
                        gather = math.exp(-((t-joint)/0.115)**2)
                        amp = 0.0028 + 0.0015*gather
                    relief = amp * (pull + (0.42 + 0.84*gather)*seam)
                    x += c*relief
                    y += s*relief
                    z = t + amp*(1.5*math.sin(3*angle+7*t) + 0.6*math.sin(angle-9*t))
                else:
                    z = t
                if axis == "up":
                    loop.append(self.bm.verts.new(P(left + x, off + y * math.cos(tilt), z + y * math.sin(tilt))))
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
        # Reduce the head, pads and torso to adult proportions about their
        # joint origins. Accessories share exactly the same local transform.
        width, depth, height = 1.0, 1.0, 1.0
        if self.name.startswith(("head", "hair", "hat_", "beard", "mustache", "shades", "visor")):
            width, depth, height = 0.71, 0.78, 0.82
        elif self.name in ("torso", "hood", "flannel"):
            width, depth = 0.83, 0.85
        elif self.name.startswith(("upper_arm", "forearm", "thigh", "shin")):
            width, depth = 0.88, 0.89
        for v in self.bm.verts:
            v.co.x *= width
            v.co.y *= depth
            v.co.z *= height
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces[:])
        _turn_shells_outward(self.bm, self.name)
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


def _turn_shells_outward(bm, name):
    """Turn back any closed shell that Blender has left inside out.

    recalc_face_normals guesses which side of each shell is the outside, and
    it can guess wrong: it turned the whole left sleeve inside out, so the game
    drew the inside of its far wall and lit it backwards. A closed shell faces
    outward when the volume its faces enclose comes out positive.
    """
    bm.faces.ensure_lookup_table()
    bm.faces.index_update()
    seen = set()
    for start in bm.faces:
        if start.index in seen:
            continue
        shell, stack, closed = [], [start], True
        seen.add(start.index)
        while stack:
            face = stack.pop()
            shell.append(face)
            for edge in face.edges:
                closed = closed and len(edge.link_faces) == 2
                for other in edge.link_faces:
                    if other.index not in seen:
                        seen.add(other.index)
                        stack.append(other)
        if not closed:
            continue
        volume = 0.0
        for face in shell:
            corners = [v.co for v in face.verts]
            for b, c in zip(corners[1:], corners[2:]):
                volume += corners[0].dot(b.cross(c)) / 6.0
        if volume < 0.0:
            bmesh.ops.reverse_faces(bm, faces=shell)
            print("TURNED OUTWARD: %s, a shell of %d faces" % (name, len(shell)))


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
        shade = 1.0 - 0.82 * blocked / len(samples)
        # Crease depth and panel seams travel with the cloth through skinning.
        if mesh.name.startswith(("torso", "thigh", "shin", "upper_arm", "hat_")):
            x, y, z = v.co
            shade *= 0.95 + 0.05*math.sin(122*z + 3*math.sin(x*23 + y*16))
            if mesh.name == "torso":
                shade *= 1 - 0.30*math.exp(-((z-0.575)/0.042)**2 - (x/0.13)**2)
                shade *= 1 - 0.19*math.exp(-((abs(x)-0.183)/0.022)**2 - ((z-0.43)/0.13)**2)
            if mesh.name.startswith("shin"):
                shade *= 1 - 0.36*math.exp(-((z-0.105)/0.068)**2)
            shade *= 0.78 + 0.22*max(0, v.normal.z*0.7 + 0.65)
        if mesh.name in ("hat_toque", "hat_beanie"):
            # Ribbed wool. Recesses on the folded band receive less light.
            angle = math.atan2(v.co.y/0.78, v.co.x/0.71)
            if v.co.z < 0.236:
                shade *= 0.82 + 0.17 * math.cos(angle*56)
        pin = _cloth_pin(mesh, v)
        tint.data[v.index].color = (shade, shade, shade, pin)


def _clamp01(x):
    return 0.0 if x < 0.0 else (1.0 if x > 1.0 else x)


def _sstep(a, b, x):
    t = _clamp01((x - a) / (b - a))
    return t * t * (3.0 - 2.0 * t)


def _cloth_pin(mesh, v):
    """Per-vertex dynamic cloth looseness packed into vertex colour alpha.

    0.0 = pinned to pads/body/head, 1.0 = free-hanging hem, pom, flap or flow.
    """
    name = mesh.name
    x, y, z = v.co
    if name == "torso":
        # Keep the inner pants pelvis pinned so it never clips through the hem.
        if z < 0.020:
            return 0.0
        # Sweater skirt & lower waist flare freely; shoulders/collar stay pinned.
        hem = 1.0 - _sstep(0.032, 0.275, z)
        waist = (1.0 - _sstep(0.16, 0.42, z)) * 0.38
        pin = max(hem, waist)
        # Keep front chest crest and back numeral plaques stable so badges stay flush.
        plaque = (1.0 - _sstep(0.105, 0.155, abs(x))) * _sstep(0.20, 0.255, z) * (1.0 - _sstep(0.45, 0.50, z))
        pin *= 1.0 - 0.88 * plaque
        # Keep the pelvic pants cylinder strictly pinned (inside radius < 0.195).
        if z < 0.11 and math.hypot(x / 0.83, y / 0.85) < 0.228:
            return 0.0
        return _clamp01(pin)
    if name.startswith("upper_arm"):
        # Baggy hockey jersey sleeve drape, pinned at shoulder cap and glove cuff.
        span = _sstep(-0.44, -0.34, z) * (1.0 - _sstep(-0.09, -0.01, z))
        # Stronger looseness on the back/underside of the baggy sleeve (+y in Blender = back).
        baggy = 0.42 + 0.58 * _sstep(-0.04, 0.055, y)
        # Keep outer sleeve number patch calm.
        num_zone = _sstep(0.045, 0.070, abs(x)) * (1.0 - _sstep(0.035, 0.070, abs(z + 0.086)))
        return _clamp01(span * baggy * 0.58 * (1.0 - 0.85 * num_zone))
    if name.startswith("thigh"):
        # Flared breezers cuff above the knee.
        return _clamp01(_sstep(-0.14, -0.31, z) * 0.42)
    if name.startswith("shin"):
        # Subtle knit hockey sock ripple over the shin guard.
        return _clamp01(_sstep(-0.40, -0.28, z) * (1.0 - _sstep(-0.10, 0.02, z)) * 0.16)
    if name == "hood":
        # Bunched hoodie fabric hanging behind the neck (Blender +Y = character back).
        back = _sstep(0.025, 0.125, y)
        return _clamp01(0.06 + 0.86 * back)
    if name == "flannel":
        # Open flannel shirt collar stays neatly pinned; peeking shirttail billows with the jersey hem!
        if z > 0.45:
            return 0.06
        return _clamp01((1.0 - _sstep(-0.02, 0.08, z)) * 0.90)
    if name == "hat_toque":
        # Scaled head coords (height=0.82): cuff <= 0.24, crown 0.24..0.34, pom > 0.34.
        pom = _sstep(0.325, 0.355, z)
        crown = _sstep(0.245, 0.335, z) * 0.32
        return _clamp01(max(pom, crown))
    if name == "hat_beanie":
        # Slouched back tip of the watch cap.
        return _clamp01(_sstep(0.23, 0.30, z) * 0.78)
    if name == "hat_trapper":
        # Hanging fur ear flaps below the crown.
        return _clamp01((1.0 - _sstep(0.04, 0.185, z)) * 0.85)
    if name == "hair_flow":
        # Hockey flow trailing out the back of the helmet/toque!
        return _clamp01((1.0 - _sstep(-0.02, 0.145, z)) * 0.95)
    return 0.0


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
        (0.133, 0.248, 0.176),
        (0.151, 0.247, 0.174),
        (0.172, 0.256, 0.182, 0.002),
        (0.200, 0.254, 0.179, 0.003),
        (0.229, 0.268, 0.187, 0.002),
        (0.242, 0.258, 0.177, 0.002),
        (0.270, 0.263, 0.184, 0.006),
        (0.355, 0.279, 0.187, 0.007, 0.0, 0.38),
        (0.440, 0.298, 0.186, 0.008, 0.0, 0.39),
        (0.488, 0.322, 0.180, 0.004),
        (0.525, 0.316, 0.169, 0.002),
        (0.555, 0.282, 0.150),
        (0.580, 0.208, 0.126),
        (0.602, 0.116, 0.096, 0.008, 0.0, 0.48),
        (0.610, 0.088, 0.083, 0.009, 0.0, 0.5),
    ], ["hem"] * 3 + ["jersey", "hem", "jersey", "jersey"] + ["band"] * 3 + ["jersey"] * 2 + ["yoke"] * 6, sides=32)
    p.loft([(0.588, 0.108, 0.101, 0.008), (0.603, 0.110, 0.101, 0.008),
            (0.619, 0.092, 0.089, 0.011), (0.623, 0.080, 0.081, 0.011)], "collar")
    # Loose hem and a rounded shoulder seam over the pads.
    p.loft([(0.024,0.245,0.173), (0.04,0.255,0.184),
            (0.072,0.254,0.181)], "jersey", sides=48, cap_end=False)
    # Sleek modern athletic V-collar welt and inset tucked under the laces.
    p.loft([(0.587,0.112,0.104,0.008), (0.594,0.114,0.105,0.008),
            (0.599,0.111,0.102,0.008)], "yoke", sides=20, cap_end=False)
    p.loft([(0.491,0.010,0.007,0.183), (0.515,0.045,0.008,0.177),
            (0.556,0.052,0.008,0.154), (0.594,0.057,0.005,0.113)], "jersey", sides=16)
    for side in (-1, 1):
        p.loft([(0.494,0.005,0.006,0.187,0.008*side), (0.516,0.006,0.006,0.182,0.049*side),
                (0.558,0.006,0.006,0.155,0.055*side), (0.594,0.006,0.006,0.112,0.06*side)],
               "collar", sides=8)
    # Lace-up throat with bound eyelets.
    for side in (-1, 1):
        for i in range(3):
            z = 0.518 + i * 0.022
            p.ball((side*0.041, 0.185-0.012*i, z), 0.009, "dark")
            p.loft([(z, 0.005, 0.006, 0.193-0.012*i, side*0.041),
                    (z+0.022, 0.005, 0.006, 0.181-0.012*i, -side*0.041)], "collar", sides=8)
    return p.build((0.0, 0.0, HIP_HEIGHT))


def build_hood():
    """A hoodie worn under the jersey: the hood bunched behind the neck and its collar."""
    p = Part("hood")
    p.ball((0.0, -0.118, 0.585), 0.115, "hood", squash=(1.25, 0.72, 0.78), subdivisions=3)
    p.loft([(0.59, 0.105, 0.100, -0.005, 0.0, 0.5), (0.665, 0.092, 0.092, 0.0, 0.0, 0.5)], "hood")
    return p.build((0.0, 0.0, HIP_HEIGHT))


def build_flannel():
    """A Minnesota buffalo-plaid flannel worn under the pond-hockey jersey:
    a neat folded shirt collar resting just above the V-neck plus a curved
    shirttail hem peeking cleanly below the jersey skirt.
    """
    p = Part("flannel")
    # Neat turned-down flannel shirt collar hugging the jersey neckline.
    open_v = lambda angle: not (64.0 < angle < 116.0)
    p.loft([
        (0.592, 0.101, 0.096, 0.006, 0.0, 0.5),
        (0.624, 0.104, 0.099, 0.004, 0.0, 0.5),
        (0.634, 0.115, 0.109, 0.001, 0.0, 0.5),
        (0.614, 0.126, 0.117, -0.002, 0.0, 0.5),
        (0.594, 0.120, 0.111, 0.001, 0.0, 0.5),
    ], "flannel", sides=32, cap_start=False, cap_end=False, keep=open_v)
    # Soft folded front collar tips resting low over the upper chest V-seam.
    for side in (-1.0, 1.0):
        p.loft([
            (0.624, 0.014, 0.007, 0.094, side * 0.068),
            (0.606, 0.022, 0.007, 0.118, side * 0.070),
            (0.584, 0.010, 0.005, 0.138, side * 0.056),
        ], "flannel", sides=10)
    # Curved buffalo-plaid shirttail hem peeking neatly below the jersey skirt (z=0.024).
    p.loft([
        (-0.022, 0.244, 0.176, 0.002, 0.0, 0.44),
        (0.004, 0.253, 0.182, 0.001, 0.0, 0.44),
        (0.032, 0.246, 0.175, 0.000, 0.0, 0.44),
        (0.062, 0.236, 0.168, 0.000, 0.0, 0.44),
    ], "flannel", sides=48, cap_start=False, cap_end=False)
    # Classic curved shirt-tail side vent scoop (higher on the flanks, lower front & back).
    for v in p.bm.verts:
        if v.co.z < 0.08:
            side_ratio = abs(v.co.x) / max(0.05, math.hypot(v.co.x, v.co.y))
            v.co.z += 0.022 * (side_ratio ** 2.2) * (1.0 - _sstep(-0.02, 0.06, v.co.z))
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
    """Fit the CC0 adult head (HEAD-CREDITS.md) to the interchangeable gear."""
    with open(os.path.join(HERE, "head.json")) as stream:
        data = json.load(stream)
    p = Part("head")
    verts = []
    for x, y, z in data["vertices"]:
        up = (y - 7.0) * 0.125 + 0.035
        left = x * 0.165
        forward = (z - 0.49) * 0.131
        # Sink the neck rim into the collar and keep the crown under the hats.
        if y < 7.01 and z < 1.05:
            up -= 0.05 * min(1, (7.01 - y) / 0.1)
        if up > 0.205:
            hw, hd, mid = skull_at(up)
            radius = math.hypot(left / hw, (forward - mid) / hd)
            fit = min(1.0, 0.99 / max(0.01, radius))
            left *= fit
            forward = mid + (forward - mid) * fit
        verts.append(p.bm.verts.new(P(left, forward, up)))
    for indices in data["faces"]:
        face = p.bm.faces.new([verts[i] for i in indices])
        p._finish_faces([face], "skin", True)
    eye_indices = set()
    # The eyelids and sockets belong to the mesh. Seat eyeballs behind them.
    for side in (-1, 1):
        eye = 0.0483 * side
        eye_start = len(p.bm.verts)
        p.ball((eye, 0.107, 0.1867), 0.021, "eye", squash=(1.11, 1, 1), subdivisions=3)
        p.ball((eye, 0.127, 0.1867), 0.0115, "iris", squash=(1.05, 0.30, 1), subdivisions=3)
        p.ball((eye, 0.1292, 0.1867), 0.0049, "dark", squash=(1, 0.30, 1), subdivisions=2)
        eye_indices.update(range(eye_start, len(p.bm.verts)))
        # Subtle curved upper eyelash strip framing the top eyelid margin.
        for j in range(11):
            t = j / 10.0
            lx = side * (0.030 + 0.036 * t)
            arch = math.sin(t * math.pi)
            p.ball((lx, 0.1305 - 0.008 * (t - 0.45) ** 2, 0.1932 + 0.0036 * arch),
                   0.0022, "hair", squash=(1.4, 0.55, 0.42), subdivisions=1)
        # Brows curve with the supraorbital ridge.
        for j in range(21):
            t = j / 20.0
            p.ball((side * (0.021 + 0.060 * t), 0.140 - 0.016 * t * t,
                    0.200 + 0.007 * math.sin(t * math.pi) + 0.003 * t),
                   0.0056, "hair", squash=(1.15, 0.44, 0.48 - 0.28 * t), yaw=side * t * 0.52)
    obj = p.build((0.0, 0.02, HIP_HEIGHT + NECK_UP))
    # Assign front-weighted cylindrical UVs to the skin mesh (matching face_textures.py)
    # and clean centered planar UVs to the eyeballs and irises.
    mesh = obj.data
    uv_layer = mesh.uv_layers.new(name="UVMap")
    raw_uv = [face_textures.head_uv_scalar(*v) for v in data["vertices"]]
    n_skin = len(verts)
    for poly in mesh.polygons:
        mat_name = mesh.materials[poly.material_index].name
        if all(vi < n_skin for vi in poly.vertices):
            us = [raw_uv[vi][0] for vi in poly.vertices]
            vs_ = [raw_uv[vi][1] for vi in poly.vertices]
            wrap = (max(us) - min(us)) > 0.5
            for li, u, v_ in zip(poly.loop_indices, us, vs_):
                uv_layer.data[li].uv = (u + 1.0 if (wrap and u < 0.5) else u, v_)
        elif mat_name in ("eye", "iris", "dark"):
            cx = sum(mesh.vertices[vi].co.x for vi in poly.vertices) / len(poly.vertices)
            side = 1.0 if cx >= 0.0 else -1.0
            eye_x = 0.0483 * side * 0.71
            eye_z = 0.1867 * 0.82
            rad = (0.0115 if mat_name == "iris" else 0.021) * 0.78
            for li, vi in zip(poly.loop_indices, poly.vertices):
                co = mesh.vertices[vi].co
                u = 0.5 + ((co.x - eye_x) * side) / (2.0 * rad)
                v_ = 0.5 + (co.z - eye_z) / (2.0 * rad)
                uv_layer.data[li].uv = (u, v_)
        else:
            for li, vi in zip(poly.loop_indices, poly.vertices):
                co = mesh.vertices[vi].co
                uv_layer.data[li].uv = (0.5 + co.x * 4.0, 0.5 + co.z * 4.0)
    # Keep neutral vertex AO shading on head (facial colour detail now comes from
    # high-res UV maps in shaders/skater_skin.gdshader); keep gentle eye-socket & nostril AO.
    colors = mesh.color_attributes["Shading"].data
    for i, (x, y, z) in enumerate(data["vertices"]):
        def tint(cx, cy, rx, ry):
            return math.exp(-((abs(x)-cx)/rx)**2 - ((y-cy)/ry)**2)
        if z < 0.65:
            continue
        shadow = tint(0.31, 8.21, 0.24, 0.10)
        nostril = tint(0.083, 7.708, 0.052, 0.043)
        crease = tint(0.0, 7.506, 0.226, 0.022)
        shade = colors[i].color[0] * (1.0 - 0.34 * shadow - 0.34 * nostril - 0.32 * crease)
        colors[i].color = (shade, shade, shade, 1.0)
    sculpt_profiles(obj, eye_indices)
    # Roll the upper lid (and upper eyelashes) down over the iris. Retract only
    # the eyes below the skin, leaving brows and facial hair fixed to brow and jaw.
    blink = obj.shape_key_add(name="Blink", from_mix=False)
    for i, v in enumerate(blink.data):
        x, y, z = abs(v.co.x)/0.71, -v.co.y/0.78, v.co.z/0.82
        if i < len(verts):
            span = max(0, min(1, (0.027 - abs(x-0.048))/0.012))
            lid = span * max(0, min(1, (y-0.113)/0.008))
            lid *= max(0, 1 - abs(z - 0.190)/0.013)
            v.co += P(0, 0.0038*lid, -0.0115*lid)
        elif i in eye_indices:
            v.co.y += 0.009
        elif z < 0.198 and z > 0.188 and y > 0.115 and abs(x - 0.048) < 0.026:
            # Upper eyelashes move smoothly down with the eyelid!
            v.co += P(0, 0.0032, -0.0102)
    return obj


def sculpt_profiles(obj, eye_indices=None):
    """Sculpt in the unscaled head coordinates. The same deformations carry
    through the whiskers. Leave the crown and eye sockets fitted to the gear.
    """
    basis = obj.shape_key_add(name="Basis")
    eyes = eye_indices or set()
    # Jaw width, cheek volume, chin length, nose projection, nose width, brow.
    for name, jaw, cheek, chin, nose, bridge, brow in [
        ("Square", 0.21, 0.04, 0.003, -0.004, 0.25, 0.008),
        ("Angular", -0.10, 0.09, 0.009, 0.011, -0.11, 0.005),
        ("Round", 0.12, 0.15, -0.010, -0.006, 0.34, -0.002),
        ("Long", -0.09, -0.06, 0.015, 0.006, 0.09, 0.002),
        ("Tapered", -0.18, 0.07, -0.003, -0.009, -0.07, -0.004),
    ]:
        key = obj.shape_key_add(name=name, from_mix=False)
        for i, v in enumerate(basis.data):
            x, y, z = v.co.x / 0.71, -v.co.y / 0.78, v.co.z / 0.82
            def region(cx, cz, rx, rz):
                return math.exp(-((abs(x)-cx)/rx)**2 - ((z-cz)/rz)**2)
            front = min(1.0, max(0.0, (y+0.006)/0.07))
            chin_area = region(0, 0.056, 0.085, 0.052) * front
            nose_area = region(0, 0.139, 0.029, 0.028) * front
            jaw_area = region(0.076, 0.069, 0.06, 0.05)
            cheeks = region(0.085, 0.123, 0.041, 0.036) * front
            ridge = region(0.043, 0.209, 0.046, 0.013) * front
            dx = x * (jaw*jaw_area + cheek*cheeks + bridge*nose_area)
            dy = nose*nose_area + brow*ridge + 0.052*cheek*cheeks + 0.023*jaw*chin_area
            dz = -chin*chin_area - 0.47*brow*ridge
            key.data[i].co += P(dx*0.71, dy*0.78, dz*0.82)

    # Jaw relaxes for an exhale, inner brows lower a little with effort.
    effort = obj.shape_key_add(name="Exhale", from_mix=False)
    for i, v in enumerate(effort.data):
        if i in eyes:
            continue
        x, y, z = v.co.x / 0.71, -v.co.y / 0.78, v.co.z / 0.82
        jaw = min(1, max(0, (0.100-z)/0.011)) * math.exp(-(x/0.074)**2 - ((z-0.076)/0.049)**2)
        brow = math.exp(-((z-0.204)/0.009)**2 - (x/0.054)**2)
        move = min(1, max(0, (y-0.02)/0.055))
        v.co += P(0, -0.002*jaw*move, -(0.006*jaw + 0.003*brow)*move)

    # Goal celebration triumph roar/grin: happy Duchenne cheek lift + smiling squint,
    # wide lifted mouth corners, natural open shout jaw, and lifted outer brows.
    cheer = obj.shape_key_add(name="Cheer", from_mix=False)
    for i, v in enumerate(cheer.data):
        if i in eyes:
            continue
        x, y, z = v.co.x / 0.71, -v.co.y / 0.78, v.co.z / 0.82
        front = min(1.0, max(0.0, (y - 0.015) / 0.055))
        if front <= 0.0:
            continue
        ax = abs(x)
        sx = 1.0 if x >= 0.0 else -1.0
        jaw_open = min(1.0, max(0.0, (0.0975 - z) / 0.008)) * math.exp(-(ax / 0.072)**2 - ((z - 0.068) / 0.054)**2)
        upper_lip = min(1.0, max(0.0, (z - 0.100) / 0.008)) * math.exp(-(ax / 0.036)**2 - ((z - 0.110) / 0.014)**2)
        corner = math.exp(-((ax - 0.036) / 0.022)**2 - ((z - 0.100) / 0.018)**2)
        cheek = math.exp(-((ax - 0.058) / 0.036)**2 - ((z - 0.132) / 0.028)**2)
        lower_lid = math.exp(-((ax - 0.048) / 0.026)**2 - ((z - 0.171) / 0.011)**2)
        brow = math.exp(-((ax - 0.048) / 0.040)**2 - ((z - 0.205) / 0.017)**2)
        dx = sx * (0.0105 * corner + 0.0042 * cheek) * front
        dy = (-0.0052 * jaw_open - 0.0048 * corner + 0.0062 * cheek + 0.0038 * lower_lid) * front
        dz = (-0.0125 * jaw_open + 0.0038 * upper_lip + 0.0108 * corner + 0.0065 * cheek + 0.0026 * lower_lid + 0.0065 * brow) * front
        v.co += P(dx * 0.71, dy * 0.78, dz * 0.82)

    # Impact / body-check grimace: deeply pinched brows, tight eye squint, clenched wince.
    grimace = obj.shape_key_add(name="Grimace", from_mix=False)
    for i, v in enumerate(grimace.data):
        if i in eyes:
            continue
        x, y, z = v.co.x / 0.71, -v.co.y / 0.78, v.co.z / 0.82
        front = min(1.0, max(0.0, (y - 0.015) / 0.055))
        if front <= 0.0:
            continue
        ax = abs(x)
        sx = 1.0 if x >= 0.0 else -1.0
        inner_brow = math.exp(-((ax - 0.028) / 0.034)**2 - ((z - 0.204) / 0.018)**2)
        upper_lid = math.exp(-((ax - 0.048) / 0.024)**2 - ((z - 0.194) / 0.010)**2)
        lower_lid = math.exp(-((ax - 0.048) / 0.028)**2 - ((z - 0.174) / 0.014)**2)
        nose_crinkle = math.exp(-(ax / 0.030)**2 - ((z - 0.156) / 0.020)**2)
        corner = math.exp(-((ax - 0.036) / 0.022)**2 - ((z - 0.098) / 0.018)**2)
        lower_lip = min(1.0, max(0.0, (0.0985 - z) / 0.008)) * math.exp(-(ax / 0.040)**2 - ((z - 0.090) / 0.016)**2)
        dx = sx * (-0.0068 * inner_brow + 0.0095 * corner) * front
        dy = (0.0038 * upper_lid + 0.0035 * lower_lid - 0.0035 * corner - 0.0025 * lower_lip) * front
        dz = (-0.0115 * inner_brow - 0.0068 * upper_lid + 0.0072 * lower_lid + 0.0052 * nose_crinkle - 0.0088 * corner - 0.0060 * lower_lip) * front
        v.co += P(dx * 0.71, dy * 0.78, dz * 0.82)

    # Focused game-face strain for slapshots, checks and hustle strides.
    strain = obj.shape_key_add(name="Strain", from_mix=False)
    for i, v in enumerate(strain.data):
        if i in eyes:
            continue
        x, y, z = v.co.x / 0.71, -v.co.y / 0.78, v.co.z / 0.82
        front = min(1.0, max(0.0, (y - 0.015) / 0.055))
        if front <= 0.0:
            continue
        ax = abs(x)
        sx = 1.0 if x >= 0.0 else -1.0
        brow = math.exp(-((ax - 0.036) / 0.040)**2 - ((z - 0.203) / 0.017)**2)
        upper_lid = math.exp(-((ax - 0.048) / 0.024)**2 - ((z - 0.194) / 0.009)**2)
        lower_lid = math.exp(-((ax - 0.048) / 0.026)**2 - ((z - 0.175) / 0.012)**2)
        lips = math.exp(-(ax / 0.038)**2 - ((z - 0.099) / 0.016)**2)
        jaw = min(1.0, max(0.0, (0.0985 - z) / 0.010)) * math.exp(-(ax / 0.068)**2 - ((z - 0.074) / 0.048)**2)
        dx = -sx * 0.0042 * brow * front
        dy = (0.0040 * lips + 0.0022 * brow) * front
        dz = (-0.0088 * brow - 0.0032 * upper_lid + 0.0042 * lower_lid - 0.0045 * jaw) * front
        v.co += P(dx * 0.71, dy * 0.78, dz * 0.82)

    # Confident pond-hockey smirk for dekes and locker-room idle presence.
    smirk = obj.shape_key_add(name="Smirk", from_mix=False)
    for i, v in enumerate(smirk.data):
        if i in eyes:
            continue
        x, y, z = v.co.x / 0.71, -v.co.y / 0.78, v.co.z / 0.82
        front = min(1.0, max(0.0, (y - 0.015) / 0.055))
        if front <= 0.0:
            continue
        r_corner = math.exp(-((x - 0.034) / 0.024)**2 - ((z - 0.100) / 0.018)**2)
        r_cheek = math.exp(-((x - 0.056) / 0.036)**2 - ((z - 0.140) / 0.030)**2)
        l_brow = math.exp(-((x + 0.045) / 0.036)**2 - ((z - 0.206) / 0.017)**2)
        dx = (0.0062 * r_corner + 0.0024 * r_cheek) * front
        dy = (-0.0036 * r_corner + 0.0038 * r_cheek) * front
        dz = (0.0096 * r_corner + 0.0052 * r_cheek + 0.0056 * l_brow) * front
        v.co += P(dx * 0.71, dy * 0.78, dz * 0.82)


def head_part(name):
    return Part(name)


def finish_head_part(p):
    return p.build((0.0, 0.02, HIP_HEIGHT + NECK_UP))


def build_hair():
    # Bare head: the top of the hair, with a little height at the front.
    p = head_part("hair_top")
    p.loft(shell(0.217, 0.330, 0.011, steps=5) + [(0.345, 0.026, 0.031)], "hair")
    # Overlapping locks combed back from a slightly off-centre part.
    for j in range(45):
        t = j/22 - 1
        h = math.sqrt(1.0 - t*t)
        wave = 0.006 * math.sin(11*j)
        p.loft([(0.214 + 0.018*h + wave, 0.003, 0.004, 0.130*h, 0.133*t),
                (0.257 + wave, 0.009, 0.014, 0.128*h, 0.129*t),
                (0.267 + 0.044*h + wave, 0.012, 0.017, 0.100*h, 0.131*t-0.012),
                (0.290 + 0.055*h + wave, 0.015, 0.039, 0.054*h, 0.12*t-0.022),
                (0.302 + 0.054*h + wave, 0.009, 0.033, -0.002, 0.10*t-0.026)], "hair", sides=8)
    finish_head_part(p)

    # Short back and sides. It sits back from the face, so only shows behind the ears.
    p = head_part("hair_short")
    for i in range(30):
        angle = math.pi * (0.135 + 0.730 * i / 29)
        c, d = math.cos(angle), math.sin(angle)
        p.loft([(0.07 + 0.018*math.sin(i*3.3), 0.004, 0.006, -0.084*d, 0.09*c),
                (0.119, 0.018, 0.016, -0.131*d, 0.122*c),
                (0.192, 0.014, 0.016, -0.137*d, 0.130*c),
                (0.232, 0.006, 0.006, -0.120*d, 0.124*c)], "hair", sides=8)
    p.loft([(0.076, 0.054, 0.041, -0.06), (0.098, 0.097, 0.064, -0.059),
            (0.140, 0.112, 0.088, -0.059), (0.185, 0.117, 0.105, -0.042),
            (0.223, 0.136, 0.127, -0.014)], "hair")
    for side in (-1, 1):
        p.loft([(0.151, 0.005, 0.009, 0.035, side * 0.105),
                (0.176, 0.012, 0.021, 0.036, side * 0.109),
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

    # Nested locks follow the jaw and leave the lips visible.
    for name in ("beard", "mustache"):
        p = head_part(name)
        if name == "beard":
            for i in range(75):
                angle = -1.42 + 2.84*i/74
                sn, cs = math.sin(angle), math.cos(angle)
                edge = abs(sn)
                tip = 0.016 + edge**2*0.047 + 0.004*math.sin(7.5*i)
                top = 0.080 + 0.063*edge**3 - 0.011*math.cos(5*angle) + 0.003*math.sin(9*i)
                p.loft([(tip, 0.004, 0.008, 0.105*cs, 0.093*sn),
                        (tip + 0.019, 0.014, 0.019, 0.124*cs, 0.105*sn),
                        (top-0.016, 0.013, 0.025, 0.128*cs, 0.112*sn),
                        (top, 0.008, 0.013, 0.125*cs, 0.108*sn)], "hair", sides=8)
        for side in (-1, 1):
            for j in range(18):
                t = j / 17.0
                fwd = 0.150 - 0.025 * t * t
                tap = 1.0 - 0.32 * t
                p.loft([(0.101 - 0.022 * t * t + 0.002 * math.sin(j * 4.5), 0.0022 * tap, 0.0035, fwd + 0.005, side * (0.005 + t * 0.055)),
                        (0.108 - 0.016 * t * t, 0.0052 * tap, 0.0072, fwd, side * (0.004 + t * 0.048)),
                        (0.117 - 0.012 * t * t, 0.0030 * tap, 0.0058, fwd - 0.006, side * (0.003 + t * 0.043))],
                       "hair", sides=8)
        sculpt_profiles(p.build((0.0, 0.02, HIP_HEIGHT + NECK_UP)))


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
    p.loft([(0.302,0.138,0.145,-0.006), (0.312,0.137,0.144,-0.007)], "hat_trim", sides=72, ribs=0.001)
    p.loft([(0.319,0.135,0.142,-0.008), (0.326,0.134,0.140,-0.008)], "hat_trim", sides=72, ribs=0.001)
    for i in range(128):
        h = 2*(i+0.5)/128 - 1
        r = 0.04 * math.sqrt(1 - h*h)
        p.ball((r*math.cos(i*2.4), -0.02+r*math.sin(i*2.4), 0.442+0.04*h),
               0.009 + 0.004*math.sin(i*8), "hat_trim", subdivisions=1)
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
    p.loft(shell(0.228, 0.300, 0.026, steps=5) + [
        (0.323, 0.109, 0.117, -0.006, 0.0, 0.5),
        (0.353, 0.065, 0.071, -0.006, 0.0, 0.5),
    ], "toque", cap_start=False)
    # Recessed vents on the helmet shell.
    for side in (-1, 1):
        for i in range(4):
            p.ball((side*0.143, 0.05-i*0.035, 0.263), 0.016, "dark",
                   squash=(0.47,0.42,1.12))
    # Brow ridge, crown, ear guards and a chin strap.
    p.loft(shell(0.221, 0.245, 0.024, steps=2), "hat_trim")
    for side in (-1, 1):
        p.loft([(-0.12, 0.016, 0.007, 0.314, side*0.044),
                (-0.07, 0.021, 0.009, 0.349, side*0.043),
                (0.0, 0.020, 0.009, 0.352, side*0.045),
                (0.086, 0.018, 0.009, 0.333, side*0.046),
                (0.120, 0.012, 0.007, 0.301, side*0.050)], "hat_trim", axis="fwd")
        for j in range(3):
            p.ball((side*(0.093-0.017*j), 0.124+0.008*j, 0.280),
                   0.012, "dark", squash=(0.42, 0.56, 1.44), yaw=side*0.55)
    for side in (-1.0, 1.0):
        p.ball((side * (skull_at(0.172)[0] + 0.016), 0.0, 0.172), 0.040, "dark", squash=(0.35, 1.0, 1.0))
        p.box((side * 0.128 - 0.004, side * 0.128 + 0.004), (0.035, 0.050), (0.060, 0.135), "dark")
        p.loft([(0.036, 0.009, 0.006, 0.109, 0.042*side),
                (0.048, 0.012, 0.008, 0.076, 0.099*side),
                (0.072, 0.006, 0.012, 0.046, 0.128*side)], "dark")
    p.box((-0.048, 0.048), (0.103, 0.116), (0.029, 0.042), "dark")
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

    # Pro half-visor: curved polycarbonate shield wrapping from temple to temple
    # with dark helmet mount brackets and steel mounting screws.
    p = head_part("visor")
    cols = 28
    rows = 5
    grid = []
    for r in range(rows + 1):
        vt = r / float(rows)
        row_verts = []
        for c in range(cols + 1):
            ut = c / float(cols)
            ang = math.radians(18.0 + 144.0 * ut)
            ca, sa = math.cos(ang), math.sin(ang)
            # Swept pro straight-cut bottom profile: slightly deeper over cheekbones,
            # tapering cleanly up toward the temple mounts.
            side_lift = (1.0 - sa) ** 1.35
            z_bot = 0.140 + 0.030 * side_lift
            z_top = 0.234 - 0.004 * side_lift
            z = z_bot + (z_top - z_bot) * vt
            # Subtle vertical barrel curvature so specular winter sky reflections sweep smoothly.
            bulge = 0.007 * math.sin(vt * math.pi)
            rx = 0.168 + bulge
            ry = 0.185 + bulge
            row_verts.append(p.bm.verts.new(P(ca * rx, 0.002 + sa * ry, z)))
        grid.append(row_verts)
    visor_faces = []
    for r in range(rows):
        for c in range(cols):
            visor_faces.append(p.bm.faces.new((grid[r][c], grid[r][c + 1], grid[r + 1][c + 1], grid[r + 1][c])))
    p._finish_faces(visor_faces, "visor", True)
    # Side temple mounting brackets and steel screws clamping to the helmet shell.
    for side in (-1.0, 1.0):
        p.loft([
            (0.015, 0.011, 0.017, 0.205, side * 0.161),
            (0.056, 0.010, 0.016, 0.205, side * 0.157),
            (0.072, 0.008, 0.013, 0.205, side * 0.151),
        ], "dark", axis="fwd", sides=10)
        p.ball((side * 0.166, 0.036, 0.205), 0.0065, "steel", squash=(0.55, 1.0, 1.0), subdivisions=1)
    finish_head_part(p)


def build_thigh(side, suffix):
    p = Part("thigh_" + suffix)
    # Breezers leg, flaring slightly, ending just above the knee.
    p.loft([
        (0.065, 0.070, 0.092),
        (0.015, 0.107, 0.127),
        (-0.074, 0.121, 0.142),
        (-0.10, 0.125, 0.144),
        (-0.139, 0.12, 0.138),
        (-0.18, 0.128, 0.145),
        (-0.23, 0.122, 0.134),
        (-0.29, 0.124, 0.136),
        (-0.308, 0.127, 0.136),
        (-0.32, 0.127, 0.137),
        (-0.333, 0.110, 0.122),
    ], ["pants"] * 8 + ["pants_stripe", "pants"])
    # Colour the two panels along the outside seam so every fold carries
    # the piping without a second shell clipping through the cloth.
    for face in p.bm.faces:
        center = face.calc_center_median()
        if len(face.verts) == 4 and center.x * side > 0.08 and abs(center.y) < 0.024:
            face.material_index = MATERIAL_ORDER.index("pants_stripe")
    return p.build((side * HIP_HALF_WIDTH, 0.0, HIP_HEIGHT))


def build_shin(side, suffix):
    p = Part("shin_" + suffix)
    # Knee cap of the shin pad, pushing forward under the sock.
    p.loft([
        (0.155, 0.086, 0.095, 0.003),
        (0.116, 0.092, 0.099, 0.006),
        (0.077, 0.087, 0.096, 0.008),
        (0.042, 0.089, 0.101, 0.016),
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
    ], ["sock"] * 8 + ["sock_stripe", "sock", "sock_stripe"] + ["sock"] * 4)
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
    # Raised quarter panels, binding, eyelets and a contrasting heel insert.
    for edge in (-1, 1):
        for i in range(6):
            p.ball((edge*0.046, 0.083 + 0.003*abs(i-2), 0.128+i*0.021),
                   0.006, "steel", squash=(1, 0.75, 1))
        p.prism([(-0.068,0.147), (0.043,0.108), (0.081,0.115),
                 (0.030,0.128), (-0.065,0.168)], (edge*0.054, edge*0.062), "quarter")
        p.prism([(-0.058,0.141), (0.041,0.113), (-0.015,0.120)],
                (edge*0.062, edge*0.063), "holder")
    p.loft([(0.05,0.051,0.140,0.048), (0.060,0.055,0.143,0.048)], "quarter")
    # Outsole rivets and stitched rear tendon guard.
    for edge in (-1, 1):
        for j in range(5):
            p.ball((edge*0.045, -0.035 + 0.036*j, 0.058), 0.0038, "steel", subdivisions=1)
        p.prism([(-0.088,0.231), (-0.080,0.224), (-0.081,0.186), (-0.09,0.182)],
                (edge*0.037, edge*0.041), "quarter")
    # Blade holder and steel.
    # Two hollow towers bridge the open arch above the runner.
    p.prism([(-0.117,0.033), (0.184,0.033), (0.174,0.019), (-0.101,0.019)],
            (-0.013,0.013), "holder")
    for x0, x1, rake in [(-0.09,-0.013,-0.019), (0.087,0.164,0.018)]:
        p.loft([(0.032,0.016,0.033,(x0+x1)/2+rake),
                (0.045,0.019,0.030,(x0+x1)/2+rake*0.5),
                (0.061,0.031,0.043,(x0+x1)/2)], "holder", sides=12)
        for edge in (-1, 1):
            p.ball((edge*0.019, (x0+x1+rake)/2, 0.044), 0.005, "quarter", subdivisions=1)
    p.prism([(-0.136, 0.023), (0.200, 0.023), (0.211, 0.012), (0.186, 0.0), (-0.112, 0.0), (-0.142, 0.010)],
            (-0.005, 0.005), "steel")
    return p.build((side * 0.17, 0.0, 0.0))


def build_upper_arm(side, suffix):
    p = Part("upper_arm_" + suffix)
    # The sleeve rounds over the shoulder pads, gathers slightly at the
    # elbow, then continues under the glove. Godot bends it at the elbow.
    p.loft([
        (0.061, 0.030, 0.043, 0.0, -side * 0.038),
        (0.052, 0.067, 0.075, 0.0, -side * 0.032),
        (0.028, 0.092, 0.098, 0.0, -side * 0.019),
        (-0.014, 0.104, 0.109, 0.0, -side * 0.010),
        (-0.060, 0.097, 0.105),
        (-0.131, 0.090, 0.098),
        (-0.145, 0.094, 0.101),
        (-0.161, 0.093, 0.099),
        (-0.200, 0.087, 0.095),
        (-0.260, 0.082, 0.089),
        (-0.288, 0.081, 0.087),
        (-0.305, 0.085, 0.091),
        (-UPPER_ARM, 0.079, 0.085),
        (-UPPER_ARM - 0.020, 0.080, 0.085),
        (-UPPER_ARM - 0.047, 0.082, 0.086),
        (-UPPER_ARM - 0.083, 0.072, 0.076),
        (-UPPER_ARM - 0.101, 0.075, 0.079),
        (-UPPER_ARM - 0.120, 0.071, 0.075),
        (-UPPER_ARM - 0.165, 0.070, 0.075),
    ], ["yoke"] * 4 + ["jersey", "armband", "jersey", "jersey", "armband"] + ["jersey"] * 8 + ["cuff"])
    return p.build((side * SHOULDER_HALF_WIDTH, 0.0, HIP_HEIGHT + SHOULDER_UP))


def build_forearm(side, suffix):
    p = Part("forearm_" + suffix)
    # The split cuff follows the sleeve while the hand rolls inside it. It is
    # open at the top: the first two rings are a floor set down inside it and
    # the wall up to the rim, so the sleeve runs into a cuff and not onto a lid.
    # The inside is the glove's own leather, left in shadow by the baked
    # shading: another material here would be one more thing to draw per arm.
    p.loft([
        (-0.180, 0.064, 0.069),
        (-0.147, 0.074, 0.080),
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
    ], ["glove", "glove_trim"] + ["glove_trim"] * 2 + ["glove"] * 3 + ["glove_trim"] * 3 + ["glove"] * 2)
    return p.build((side * SHOULDER_HALF_WIDTH, 0.0, HIP_HEIGHT + SHOULDER_UP - UPPER_ARM))


def build_glove(side, suffix):
    """Both palms support the stick, with the wrist and thumb on the outside
    of each hand and the four fingers curling up from underneath.

    Work in a cross section of the handle. Positive left is down towards
    the ice, forward runs from wrist to fingers, up runs towards the blade.
    """
    p = Part("glove_" + suffix)
    # Flat leather bed below the tape, rising into the heel of the hand.
    p.loft([
        (-0.125, 0.032, 0.042, -0.005, 0.030),
        (-0.090, 0.044, 0.054, -0.005, 0.030),
        (-0.058, 0.038, 0.060, -0.004, 0.031),
        (-0.038, 0.027, 0.061, -0.003, 0.035),
        (-0.016, 0.020, 0.058, -0.003, 0.037),
        (0.009, 0.019, 0.055, -0.002, 0.037),
        (0.031, 0.014, 0.050, -0.002, 0.033),
    ], ["glove_trim", "palm", "palm", "palm", "palm", "glove_trim"], axis="fwd")
    # Three backhand rolls run underneath the palm from cuff to knuckles.
    for i in range(3):
        fwd = -0.082 + 0.028 * i
        p.loft([(fwd + t * 0.013, 0.016 * scale, (0.056 + i * 0.002) * scale,
                 -0.004, 0.060 - 0.002 * i, 0.27)
                for t, scale in [(-1, 0.81), (-0.74, 0.98), (0, 1), (0.74, 0.98), (1, 0.81)]],
               "glove", axis="fwd", sides=12)

    def curl(up, half_width, sections, material):
        # Sections give angle, inner radius and outer radius. Start under
        # the shaft (0 degrees), turn up the far face (90) and over it (180).
        start = len(p.bm.verts)
        p.loft([(math.radians(angle), (outer - inner) / 2, half_width, up,
                 (outer + inner) / 2, 0.29) for angle, inner, outer in sections],
               material, sides=12)
        for v in p.bm.verts[start:]:
            radius, across, angle = v.co
            v.co = P(radius * math.cos(angle), radius * math.sin(angle), -across)

    # A continuous gusset joins the four fingers. The index and middle
    # fingertips reach farther around the tape than the little finger.
    curl(0.001, 0.053, [(a, 0.021, 0.038) for a in range(10, 171, 20)], "dark")
    for i, up in enumerate((-0.038, -0.010, 0.019, 0.048)):
        finger = 3 - i
        reach = (0.061, 0.065, 0.063, 0.056)[finger]
        curl(up, 0.0135, [(-10, 0.029, reach - 0.005), (-3, 0.020, reach),
                          (20, 0.020, reach + 0.002), (45, 0.023, reach),
                          (54, 0.029, reach - 0.008)], "glove")
        curl(up, 0.0135, [(55, 0.028, reach - 0.009), (64, 0.023, reach),
                          (88, 0.021, reach), (108, 0.021, reach - 0.004),
                          (117, 0.026, reach - 0.013)], "glove")
        curl(up, 0.013, [(118, 0.027, 0.042), (130, 0.021, 0.051),
                         (153, 0.020, 0.047), (172 - 4 * finger, 0.020, 0.043),
                         (191 - 5 * finger, 0.025, 0.036)], "glove_trim")

    # Hinged thumb guard lies lengthwise along the tape towards the blade.
    thumb = [(0.000, 0.018, 0.023, -0.065, 0.014),
             (0.017, 0.027, 0.027, -0.053, 0.002),
             (0.032, 0.028, 0.025, -0.046, -0.012),
             (0.044, 0.025, 0.021, -0.036, -0.024),
             (0.053, 0.022, 0.022, -0.028, -0.030),
             (0.057, 0.018, 0.019, -0.023, -0.032),
             (0.061, 0.021, 0.020, -0.018, -0.034),
             (0.070, 0.021, 0.021, -0.008, -0.035),
             (0.078, 0.020, 0.021, -0.004, -0.035),
             (0.092, 0.016, 0.017, -0.002, -0.031),
             (0.098, 0.010, 0.012, -0.002, -0.027)]
    p.loft(thumb, ["glove"] * 4 + ["glove_trim"] * 2 + ["glove"] * 4, sides=16)

    # Godot hand frame: +Y along the shaft towards the blade, +Z down through
    # the back of the hand (palm faces -Z), wrist at +side * X.
    shot = -side
    for v in p.bm.verts:
        v.co.x, v.co.y = -shot * v.co.y, -v.co.x
    elbow = HIP_HEIGHT + SHOULDER_UP - UPPER_ARM
    obj = p.build((side * SHOULDER_HALF_WIDTH, 0, elbow - FOREARM - WRIST_TO_GRIP))
    obj.rotation_euler.y = side * math.pi / 2


def build_glove_top():
    """True left-hand top glove, closed over the knob with the wrist on top.

    In Godot's hand frame: +Y runs down the shaft toward the blade (pinky at
    the knob -Y, index and thumb at +Y), +Z faces out through the padded back
    of the glove (palm faces -Z against the knob), -X is the finger wrap side,
    and the wrist is a ball centred at TOP_WRIST, above the butt end. Godot
    mirrors this mesh in X for a left-handed shot to produce an exact
    right-hand top glove.
    """
    p = Part("glove_top")

    def curved_loft(rings, material, sides=24, smooth=True):
        """Loft along a curved palm/wrist centerline in the (fwd, up) plane.
        Each ring is (fwd, up, left, hw_left, hd_width, tilt_deg, corner).
        """
        loops = []
        for fwd_c, up_c, left_c, hw, hd, tilt_deg, corner in rings:
            th = math.radians(tilt_deg)
            ct, st = math.cos(th), math.sin(th)
            power = 2.0 / (2.0 + (0.5 - corner) * 10.0)
            loop = []
            for k in range(sides):
                ang = 2.0 * math.pi * k / sides
                ca, sa = math.cos(ang), math.sin(ang)
                x = hw * math.copysign(abs(ca) ** power, ca)
                y = hd * math.copysign(abs(sa) ** power, sa)
                loop.append(p.bm.verts.new(P(left_c + x, fwd_c - y * st, up_c + y * ct)))
            loops.append(loop)
        bands = [material] * (len(loops) - 1) if isinstance(material, str) else material
        for a, b, band in zip(loops, loops[1:], bands):
            faces = [p.bm.faces.new((a[i], a[(i + 1) % sides], b[(i + 1) % sides], b[i]))
                     for i in range(sides)]
            p._finish_faces(faces, band, smooth)
        p._finish_faces([p.bm.faces.new(list(reversed(loops[0])))], bands[0], False)
        p._finish_faces([p.bm.faces.new(loops[-1])], bands[-1], False)

    # Palm bed stays flat under all four fingers, then rises over the knob
    # into the heel of the hand.
    curved_loft([
        (-0.026, -0.074, 0.024, 0.036, 0.046, 58.0, 0.46),
        (-0.030, -0.054, 0.028, 0.038, 0.056, 36.0, 0.42),
        (-0.024, -0.026, 0.034, 0.027, 0.059, 16.0, 0.44),
        (-0.016, -0.003, 0.037, 0.020, 0.058,  0.0, 0.44),
        ( 0.009, -0.002, 0.037, 0.019, 0.055,  0.0, 0.44),
        ( 0.031, -0.002, 0.033, 0.014, 0.050,  0.0, 0.44),
    ], ["palm", "palm", "palm", "palm", "glove_trim"])
    # The wrist is a ball on top of the fist, over the butt end of the stick.
    # The forearm carries the glove's cuff and turns about the middle of this
    # ball, so the cuff meets the hand cleanly from wherever the elbow is. It
    # is just big enough to fill the cuff's open end at any angle.
    p.ball((TOP_WRIST[2], -TOP_WRIST[0], TOP_WRIST[1]), TOP_WRIST_BALL, "glove")

    # Three articulated backhand rolls following the ulnar tilt from wrist to knuckles.
    for i, (fc, uc, lc, tilt_deg, width) in enumerate([
        (-0.040, -0.068, 0.054, 44.0, 0.054),
        (-0.029, -0.040, 0.058, 26.0, 0.057),
        (-0.021, -0.008, 0.059,  6.0, 0.059),
    ]):
        th = math.radians(tilt_deg)
        ct, st = math.cos(th), math.sin(th)
        rings = []
        for t, scale in [(-1, 0.81), (-0.74, 0.98), (0, 1), (0.74, 0.98), (1, 0.81)]:
            ds = t * 0.013
            rings.append((fc + ds * ct, uc + ds * st, lc,
                          0.016 * scale, width * scale, tilt_deg, 0.27))
        curved_loft(rings, "glove", sides=12)

    def curl(up, half_width, sections, material):
        start = len(p.bm.verts)
        p.loft([(math.radians(angle), (outer - inner) / 2, half_width, up,
                 (outer + inner) / 2, 0.29) for angle, inner, outer in sections],
               material, sides=12)
        for v in p.bm.verts[start:]:
            radius, across, angle = v.co
            v.co = P(radius * math.cos(angle), radius * math.sin(angle), -across)

    # Four true left-hand fingers: pinky at knob (-0.038), index toward blade (+0.048).
    curl(0.001, 0.053, [(a, 0.021, 0.038) for a in range(10, 171, 20)], "dark")
    for i, up in enumerate((-0.038, -0.010, 0.019, 0.048)):
        finger = 3 - i
        reach = (0.061, 0.065, 0.063, 0.056)[finger]
        curl(up, 0.0135, [(-10, 0.029, reach - 0.005), (-3, 0.020, reach),
                          (20, 0.020, reach + 0.002), (45, 0.023, reach),
                          (54, 0.029, reach - 0.008)], "glove")
        curl(up, 0.0135, [(55, 0.028, reach - 0.009), (64, 0.023, reach),
                          (88, 0.021, reach), (108, 0.021, reach - 0.004),
                          (117, 0.026, reach - 0.013)], "glove")
        curl(up, 0.013, [(118, 0.027, 0.042), (130, 0.021, 0.051),
                         (153, 0.020, 0.047), (172 - 4 * finger, 0.020, 0.043),
                         (191 - 5 * finger, 0.025, 0.036)], "glove_trim")

    # Hinged left-hand thumb guard starting from the tilted heel and lying
    # lengthwise down the shaft toward the blade.
    thumb = [(-0.020, 0.019, 0.023, -0.052, 0.015),
             ( 0.002, 0.027, 0.027, -0.047, 0.002),
             ( 0.022, 0.027, 0.025, -0.042, -0.012),
             ( 0.040, 0.025, 0.022, -0.033, -0.024),
             ( 0.053, 0.022, 0.022, -0.026, -0.030),
             ( 0.058, 0.018, 0.019, -0.022, -0.032),
             ( 0.063, 0.021, 0.020, -0.017, -0.034),
             ( 0.072, 0.021, 0.021, -0.008, -0.035),
             ( 0.080, 0.020, 0.021, -0.004, -0.035),
             ( 0.092, 0.016, 0.017, -0.002, -0.031),
             ( 0.098, 0.010, 0.012, -0.002, -0.027)]
    p.loft(thumb, ["glove"] * 4 + ["glove_trim"] * 2 + ["glove"] * 4, sides=16)

    # True left-hand mapping (shot = -1.0): gx = -fwd, gy = +up, gz = +left.
    for v in p.bm.verts:
        v.co.x, v.co.y = v.co.y, -v.co.x
    stick = bpy.data.objects["stick"]
    obj = p.build((0, 0, 0))
    obj.location = stick.location + stick.rotation_euler.to_matrix() @ P(0, 0, 1.315)
    obj.rotation_euler.x = stick.rotation_euler.x + math.pi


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
    # Raised overlapping wraps, then a wider stop at the end of the grip.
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
        export_tangents=True,
        export_yup=True,
        export_animations=False,
    )


def export_spectator():
    """Low resolution, single-material version of the face for the stands."""
    source = bpy.data.objects["head"]
    obj = source.copy()
    obj.data = source.data.copy()
    bpy.context.scene.collection.objects.link(obj)
    obj.name = "winter_face"
    obj.location = (0, 0, 0)
    obj.shape_key_clear()
    mesh = obj.data
    # Colour the eyes and brows before combining all surfaces for instancing.
    colors = mesh.color_attributes["Shading"].data
    for face in mesh.polygons:
        name = mesh.materials[face.material_index].name
        if name != "skin":
            tint = 0.65 if name == "eye" else 0.045
            for i in face.vertices:
                colors[i].color = (tint, tint, tint, 1.0)
        face.material_index = 0
    mesh.materials.clear()
    mesh.materials.append(bpy.data.materials["skin"])
    while mesh.uv_layers:
        mesh.uv_layers.remove(mesh.uv_layers[0])
    bpy.context.view_layer.objects.active = obj
    simplify = obj.modifiers.new("Crowd", "DECIMATE")
    simplify.ratio = 0.092
    bpy.ops.object.modifier_apply(modifier=simplify.name)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(os.path.dirname(GLB_PATH), "spectator.glb"),
                              export_format="GLB", use_selection=True, export_apply=True,
                              export_vertex_color="ACTIVE", export_yup=True, export_animations=False)
    bpy.data.objects.remove(obj, do_unlink=True)


def main():
    reset_scene()
    face_textures.generate_all()
    make_materials()
    build_torso()
    build_hood()
    build_flannel()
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
    build_glove_top()
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)
    export_glb(GLB_PATH)
    export_spectator()
    tris = sum(len(p.vertices) - 2 for o in bpy.context.scene.objects if o.type == "MESH" for p in o.data.polygons)
    print("SKATER BUILT: %d parts, %d triangles" % (len(bpy.context.scene.objects), tris))
    print("  " + BLEND_PATH)
    print("  " + GLB_PATH)


if __name__ == "__main__":
    main()
