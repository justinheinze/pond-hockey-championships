"""Re-exports art/blender/skater.blend to art/models/skater.glb.

    blender --background art/blender/skater.blend --python art/blender/export_skater.py

Use this after editing the model by hand in Blender. It changes nothing in the
.blend; it only writes the .glb the game loads. Godot re-imports the model the
next time the editor or the game starts.
"""

import os

import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
GLB_PATH = os.path.normpath(os.path.join(HERE, "..", "models", "skater.glb"))

REQUIRED = [
    "torso", "head", "stick",
    "thigh_L", "thigh_R", "shin_L", "shin_R", "skate_L", "skate_R",
    "upper_arm_L", "upper_arm_R", "forearm_L", "forearm_R", "glove_L", "glove_R", "glove_top",
    # Gear the game shows or hides per skater.
    "hat_toque", "hat_beanie", "hat_helmet", "hat_cap", "hat_trapper", "hat_band",
    "hair_top", "hair_short", "hair_flow", "beard", "mustache", "shades", "hood",
]

missing = [name for name in REQUIRED if name not in bpy.data.objects]
if missing:
    raise SystemExit("Not exported. The game needs these parts, by exactly these names: " + ", ".join(missing))

bpy.ops.object.select_all(action="DESELECT")
for obj in bpy.context.scene.objects:
    obj.select_set(obj.type == "MESH")
bpy.ops.export_scene.gltf(
    filepath=GLB_PATH,
    export_format="GLB",
    use_selection=True,
    export_apply=True,
    export_vertex_color="ACTIVE",
    export_yup=True,
    export_animations=False,
)
print("EXPORTED " + GLB_PATH)
