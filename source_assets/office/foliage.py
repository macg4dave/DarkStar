"""Street plants for the office window, cut down from Poly Haven models.

blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P source_assets/office/foliage.py -- KIND SOURCE.gltf OUT.glb
KIND is tree or hedge. The hedge is only leaves. They cover the plain Hedge blocks in models.py,
2.7 m wide and 0.7 m deep, with the origin at the centre of the base and one metre tall.
"""
from pathlib import Path
import random
import sys

import bpy
import bmesh
from mathutils import Matrix, Vector

# Share of triangles kept. From the window a leaf covers only a few pixels.
TREE = {"leaves": 0.06, "branches": 0.25, "trunk": 0.3}
# Fewer triangles make thinner leaves, so each one grows to cover the same area again.
TREE_LEAF = 1.8
HEDGE_LEAF = 1.7
SPRIG_TRIANGLES = 160
SPRIGS_PER_METRE = 115


def reduce(obj, ratio):
    bpy.context.view_layer.objects.active = obj
    modifier = obj.modifiers.new("Reduce", "DECIMATE")
    modifier.ratio = min(1.0, ratio)
    bpy.ops.object.modifier_apply(modifier=modifier.name)


def grow_leaves(mesh, factor, longest):
    """Enlarge every loose piece shorter than longest about its own middle. Stems stay as they are."""
    root = list(range(len(mesh.vertices)))

    def find(i):
        while root[i] != i:
            root[i] = root[root[i]]
            i = root[i]
        return i

    for edge in mesh.edges:
        a, b = edge.vertices
        root[find(a)] = find(b)
    pieces = {}
    for vertex in mesh.vertices:
        pieces.setdefault(find(vertex.index), []).append(vertex)
    for piece in pieces.values():
        low = Vector([min(v.co[k] for v in piece) for k in range(3)])
        high = Vector([max(v.co[k] for v in piece) for k in range(3)])
        if (high - low).length < longest:
            middle = (low + high) / 2
            for vertex in piece:
                vertex.co = middle + (vertex.co - middle) * factor


def select(objects):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]


def triangles(mesh):
    return sum(len(face.vertices) - 2 for face in mesh.polygons)


def tree(obj):
    select([obj])
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.separate(type="MATERIAL")
    bpy.ops.object.mode_set(mode="OBJECT")
    parts = list(bpy.context.selected_objects)
    for part in parts:
        reduce(part, next(r for key, r in TREE.items() if key in part.data.materials[0].name))
        if "leaves" in part.data.materials[0].name:
            grow_leaves(part.data, TREE_LEAF, 1.0)
    select(parts)
    bpy.ops.object.join()


def sprigs(obj):
    """The source holds several sprigs side by side. Return each as its own mesh, base at the origin."""
    select([obj])
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.separate(type="LOOSE")
    bpy.ops.object.mode_set(mode="OBJECT")
    parts = []
    for part in bpy.context.selected_objects:
        across = [v.co.x for v in part.data.vertices]
        parts.append((min(across), max(across), part))
    parts.sort(key=lambda p: p[0])
    groups = []
    for low, high, part in parts:
        if groups and low < groups[-1][0]:
            groups[-1][0] = max(groups[-1][0], high)
            groups[-1][1].append(part)
        else:
            groups.append([high, [part]])
    meshes = []
    for _, members in groups:
        select(members)
        if len(members) > 1:
            bpy.ops.object.join()
        sprig = bpy.context.view_layer.objects.active
        reduce(sprig, SPRIG_TRIANGLES / triangles(sprig.data))
        grow_leaves(sprig.data, HEDGE_LEAF, 0.08)
        low = min(sprig.data.vertices, key=lambda v: v.co.z).co.copy()
        sprig.data.transform(Matrix.Translation(-low))
        print("SPRIG", triangles(sprig.data), "triangles", [round(x, 2) for x in sprig.dimensions])
        meshes.append(sprig.data)
    return meshes


def hedge(obj):
    random.seed(2002)
    kinds = sprigs(obj)
    sides = [  # Centre, the two half edges, how the face looks, density.
        (Vector((0, -0.35, 0.5)), Vector((1.35, 0, 0)), Vector((0, 0, 0.5)), Vector((0, -1, 0)), 1.0),
        (Vector((0, 0.35, 0.5)), Vector((1.35, 0, 0)), Vector((0, 0, 0.5)), Vector((0, 1, 0)), 0.4),
        (Vector((0, 0, 1.0)), Vector((1.35, 0, 0)), Vector((0, 0.35, 0)), Vector((0, 0, 1)), 1.2),
        (Vector((-1.35, 0, 0.5)), Vector((0, 0.35, 0)), Vector((0, 0, 0.5)), Vector((-1, 0, 0)), 1.0),
        (Vector((1.35, 0, 0.5)), Vector((0, 0.35, 0)), Vector((0, 0, 0.5)), Vector((1, 0, 0)), 1.0),
    ]
    bm = bmesh.new()
    for centre, u, v, out, density in sides:
        for _ in range(round(4 * u.length * v.length * SPRIGS_PER_METRE * density)):
            at = centre + u * random.uniform(-1, 1) + v * random.uniform(-1, 1)
            lean = Vector([random.gauss(0, 0.35) for _ in range(3)])
            grow = (out + Vector((0, 0, 0.3)) + lean).normalized()
            size = random.uniform(0.55, 0.9)
            place = (Matrix.Translation(at - out * random.uniform(-0.01, 0.05))
                     @ grow.to_track_quat("Z", "Y").to_matrix().to_4x4()
                     @ Matrix.Rotation(random.uniform(0, 6.283), 4, "Z") @ Matrix.Scale(size, 4))
            copy = random.choice(kinds).copy()
            copy.transform(place)
            bm.from_mesh(copy)
            bpy.data.meshes.remove(copy)
    mesh = bpy.data.meshes.new("Hedge")
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(kinds[0].materials[0])
    for other in list(bpy.context.scene.objects):
        bpy.data.objects.remove(other)
    bpy.context.collection.objects.link(bpy.data.objects.new("Hedge", mesh))


kind, source, target = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(Path(source).resolve()))
meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
for obj in meshes:
    obj.data.transform(obj.matrix_world)
    obj.parent = None
    obj.matrix_world = Matrix.Identity(4)
select(meshes)
if len(meshes) > 1:
    bpy.ops.object.join()
{"tree": tree, "hedge": hedge}[kind](bpy.context.view_layer.objects.active)
for surface in bpy.data.materials:
    # The leaves are cut out as mesh, so blending would only cost time and break sorting.
    if surface.node_tree:
        for node in surface.node_tree.nodes:
            if node.type == "BSDF_PRINCIPLED":
                for link in list(node.inputs["Alpha"].links):
                    surface.node_tree.links.remove(link)
                node.inputs["Alpha"].default_value = 1.0
for obj in bpy.context.scene.objects:
    print("PLANT", kind, triangles(obj.data), "triangles", [round(x, 2) for x in obj.dimensions])
bpy.ops.object.select_all(action="SELECT")
if "FINISHED" not in bpy.ops.export_scene.gltf(filepath=str(Path(target).resolve()), export_format="GLB",
        export_animations=False, export_apply=True, export_image_format="JPEG"):
    raise RuntimeError("export failed")
