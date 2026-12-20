"""Original models for the office room. Writes one GLB each to rooms/office/models.

blender -b --factory-startup --python-exit-code 1 -P source_assets/office/models.py -- [NAME ...]
Metres, Z up, front towards -Y, origin at the centre of the base. Materials are only
names here. rooms/office/finish.gd gives each name its real material.
"""
import math
from pathlib import Path
import random
import sys

import bpy
import bmesh
from mathutils import Euler, Matrix, Vector, noise

OUT = Path("rooms/office/models").resolve()
TAU = math.tau
FRONT = (90, 0, 0)  # Turns flat shapes and text to stand up and face -Y.


def material(name):
    return bpy.data.materials.get(name) or bpy.data.materials.new(name)


def finish(name, bm, mat, at=(0, 0, 0), turn=(0, 0, 0), smooth=40):
    """Turn a bmesh into an object, shaded smooth below the given angle."""
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(material(mat))
    mesh.shade_smooth()
    mesh.set_sharp_from_angle(angle=math.radians(smooth))
    obj = bpy.data.objects.new(name, mesh)
    obj.location = at
    obj.rotation_euler = [math.radians(a) for a in turn]
    bpy.context.collection.objects.link(obj)
    return obj


def project(bm, offset=0.0):
    """Box-map in metres with U along the longest side, so wood grain follows it."""
    layer = bm.loops.layers.uv.verify()
    span = [max(v.co[i] for v in bm.verts) - min(v.co[i] for v in bm.verts) for i in range(3)]
    bm.normal_update()
    for face in bm.faces:
        skip = max(range(3), key=lambda i: abs(face.normal[i]))
        u, v = sorted((i for i in range(3) if i != skip), key=lambda i: -span[i])
        for loop in face.loops:
            loop[layer].uv = (loop.vert.co[u] + offset, loop.vert.co[v] + offset * 0.37)


def box(name, size, at, mat, bevel=0.002, turn=(0, 0, 0), segments=2):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1, matrix=Matrix.Diagonal((*size, 1)))
    if bevel:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=min(bevel, min(size) * 0.45),
                        segments=segments, profile=0.5, affect="EDGES")
    project(bm, sum(at) * 1.7)
    return finish(name, bm, mat, at, turn, 50)


def ring(width, height, radius, corner=5):
    """Rounded rectangle as 2D points, always 4 * (corner + 1) of them."""
    radius = min(radius, width / 2 - 1e-5, height / 2 - 1e-5)
    points = []
    for i, (sx, sy) in enumerate([(1, 1), (-1, 1), (-1, -1), (1, -1)]):
        for j in range(corner + 1):
            angle = TAU / 4 * (i + j / corner)
            points.append((sx * (width / 2 - radius) + radius * math.cos(angle),
                           sy * (height / 2 - radius) + radius * math.sin(angle)))
    return points


def loft(name, rings, mat, caps=(True, True), at=(0, 0, 0), turn=(0, 0, 0), smooth=40):
    """Skin a list of equal-length 3D point loops."""
    bm = bmesh.new()
    loops = [[bm.verts.new(p) for p in points] for points in rings]
    count = len(loops[0])
    for a, b in zip(loops, loops[1:]):
        for i in range(count):
            bm.faces.new((a[i], a[(i + 1) % count], b[(i + 1) % count], b[i]))
    if caps[0]:
        bm.faces.new(loops[0])
    if caps[1]:
        bm.faces.new(loops[-1])
    return finish(name, bm, mat, at, turn, smooth)


def facing(width, height, radius, y, z=0.0, x=0.0, corner=5):
    """A rounded rectangle standing up, seen from the front."""
    return [(x + a, y, z + b) for a, b in ring(width, height, radius, corner)]


def lying(width, depth, radius, z, y=0.0, x=0.0, corner=5):
    """A rounded rectangle lying flat."""
    return [(x + a, y + b, z) for a, b in ring(width, depth, radius, corner)]


def pad(name, width, depth, height, radius, mat, at, soft=0.003, turn=(0, 0, 0), corner=5):
    """A flat rounded block with softened top and bottom edges."""
    r = min(soft, height * 0.45)
    levels = [(0, r), (r * 0.3, r * 0.3), (r, 0), (height - r, 0), (height - r * 0.3, r * 0.3), (height, r)]
    return loft(name, [lying(width - 2 * i, depth - 2 * i, max(radius - i, 0.0004), z, corner=corner)
                       for z, i in levels], mat, at=at, turn=turn)


def lathe(name, profile, mat, at=(0, 0, 0), turn=(0, 0, 0), steps=40, caps=(True, True), smooth=35):
    rings = [[(r * math.cos(TAU * i / steps), r * math.sin(TAU * i / steps), z) for i in range(steps)]
             for r, z in profile]
    return loft(name, rings, mat, caps, at, turn, smooth)


def tube(name, points, radius, mat, sides=8, curved=True):
    """Sweep a circle along a path, rounding the path with Catmull-Rom."""
    path = [Vector(p) for p in points]
    if curved:
        ends = [path[0] * 2 - path[1], *path, path[-1] * 2 - path[-2]]
        path = []
        for a, b, c, d in zip(ends, ends[1:], ends[2:], ends[3:]):
            for i in range(8):
                t = i / 8
                path.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t
                                   + (3 * b - a - 3 * c + d) * t ** 3))
        path.append(Vector(points[-1]))
    rings = []
    side = None
    for i, point in enumerate(path):
        ahead = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
        if side is None:
            side = ahead.orthogonal().normalized()
        side = (side - ahead * side.dot(ahead)).normalized()
        up = ahead.cross(side)
        rings.append([point + radius * (side * math.cos(TAU * j / sides) + up * math.sin(TAU * j / sides))
                      for j in range(sides)])
    return loft(name, rings, mat, smooth=60)


def sheet(name, grid, mat, uvs, smooth=180):
    """A surface through a grid of points. uvs(i, j) maps column and row."""
    bm = bmesh.new()
    layer = bm.loops.layers.uv.verify()
    rows = [[bm.verts.new(p) for p in row] for row in grid]
    for j in range(len(rows) - 1):
        for i in range(len(rows[0]) - 1):
            corners = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
            face = bm.faces.new([rows[b][a] for a, b in corners])
            for loop, (a, b) in zip(face.loops, corners):
                loop[layer].uv = uvs(a, b)
    return finish(name, bm, mat, smooth=smooth)


def text(name, words, size, at, turn, mat, align="CENTER", steps=2, weight=0.0):
    curve = bpy.data.curves.new(name, "FONT")
    curve.body = words
    curve.size = size
    curve.align_x = align
    curve.align_y = "CENTER"
    curve.resolution_u = steps
    curve.offset = weight
    source = bpy.data.objects.new(name, curve)
    bpy.context.collection.objects.link(source)
    bpy.context.view_layer.update()
    mesh = bpy.data.meshes.new_from_object(source)
    bpy.data.objects.remove(source)
    mesh.materials.clear()
    mesh.materials.append(material(mat))
    obj = bpy.data.objects.new(name, mesh)
    obj.location = at
    obj.rotation_euler = [math.radians(a) for a in turn]
    bpy.context.collection.objects.link(obj)
    return obj


def monitor():
    mid = 0.262
    pad("Foot", 0.25, 0.25, 0.016, 0.05, "beige", (0, 0.17, 0), 0.005)
    lathe("Swivel", [(0.105, 0), (0.1, 0.012), (0.075, 0.03), (0.06, 0.06)], "beige_dark", (0, 0.17, 0.015))
    shell = [(0.2, 0.18, 0.02, 0.42, 0.012), (0.215, 0.195, 0.026, 0.414, 0.012),
             (0.25, 0.225, 0.03, 0.33, 0.008), (0.3, 0.27, 0.03, 0.22, 0.004),
             (0.362, 0.334, 0.026, 0.1, 0), (0.374, 0.348, 0.024, 0.074, 0), (0.376, 0.35, 0.024, 0.07, 0)]
    loft("Case", [facing(w, h, r, y, mid + z) for w, h, r, y, z in shell], "beige")
    face = [(0.392, 0.366, 0.022, 0.072, 0), (0.402, 0.376, 0.022, 0.066, 0), (0.406, 0.38, 0.022, 0.05, 0),
            (0.404, 0.378, 0.021, 0.01, 0), (0.4, 0.374, 0.02, 0.003, 0), (0.392, 0.366, 0.018, 0, 0),
            (0.352, 0.272, 0.02, 0, 0.022), (0.346, 0.266, 0.018, 0.003, 0.022), (0.33, 0.25, 0.014, 0.024, 0.022)]
    loft("Bezel", [facing(w, h, r, y, mid + z) for w, h, r, y, z in face], "beige", (True, False))
    # The tube bulges towards the viewer.
    n = 24
    grid = [[((i / n - 0.5) * 0.334, 0.013 + 0.0125 * ((2 * i / n - 1) ** 2 + (2 * j / n - 1) ** 2),
              mid + 0.022 + (j / n - 0.5) * 0.254) for i in range(n + 1)] for j in range(n + 1)]
    sheet("Screen", grid, "screen", lambda i, j: (i / n, j / n))
    for i in range(5):
        pad(f"Button{i}", 0.017, 0.007, 0.004, 0.003, "beige_dark", (-0.052 + i * 0.023, 0.001, mid - 0.155), 0.001, FRONT)
    lathe("Power", [(0.0085, 0), (0.0085, 0.004), (0.0075, 0.005)], "beige_dark", (0.155, 0.001, mid - 0.155), FRONT)
    pad("Light", 0.007, 0.003, 0.0015, 0.0012, "led_green", (0.133, 0.0005, mid - 0.155), 0.0004, FRONT)
    text("Badge", "C1704", 0.011, (-0.15, -0.0004, mid - 0.155), FRONT, "ink_grey")
    text("Marks", "MENU      –       +      INPUT   AUTO", 0.0035, (-0.006, -0.0004, mid - 0.166), FRONT, "ink_grey")
    for i in range(17):
        for j, (y, z, slope) in enumerate([(0.185, 0.1472, -13.1), (0.275, 0.1298, -9.5)]):
            box(f"Vent{i}_{j}", (0.0045, 0.062, 0.002), ((i - 8) * 0.0135, y, mid + z), "void", 0, (slope, 0, 0))
    for side in (-1, 1):
        for i in range(9):
            box(f"Side{side}_{i}", (0.002, 0.07, 0.004), (side * 0.1663, 0.16, mid - 0.06 + i * 0.013), "void", 0, (0, 0, side * 14.5))
    tube("Lead", [(0.03, 0.4, 0.2), (0.03, 0.45, 0.17), (0.02, 0.455, 0.06), (0.04, 0.44, 0.004), (0.16, 0.42, 0.004), (0.3, 0.41, 0.004)], 0.0035, "cable")


def tower():
    w, d, h = 0.19, 0.43, 0.42
    box("Body", (w, d - 0.03, h - 0.012), (0, 0.015, h / 2 + 0.006), "steel_beige", 0.002)
    for x in (-0.07, 0.07):
        for y in (-0.16, 0.17):
            lathe(f"Foot{x}{y}", [(0.012, 0), (0.014, 0.006), (0.014, 0.013)], "rubber", (x, y, 0), steps=16)
    front = [(w, h - 0.01, 0.006, -d / 2 + 0.033), (w + 0.002, h - 0.008, 0.008, -d / 2 + 0.028),
             (w + 0.002, h - 0.008, 0.01, -d / 2 + 0.01), (w - 0.004, h - 0.014, 0.011, -d / 2 + 0.002), (w - 0.016, h - 0.026, 0.01, -d / 2)]
    loft("Front", [facing(a, b, r, y, h / 2 + 0.006) for a, b, r, y in front], "beige")
    y = -d / 2
    for i, z in enumerate((0.372, 0.327)):
        pad(f"Gap{i}", 0.151, 0.0435, 0.002, 0.002, "void", (0, y + 0.0012, z), 0.0003, FRONT)
        pad(f"Bay{i}", 0.148, 0.0405, 0.006, 0.0025, "beige", (0, y + 0.003, z), 0.0012, FRONT)
    z = 0.372
    pad("TrayGap", 0.133, 0.0145, 0.001, 0.001, "void", (0, y - 0.0025, z + 0.008), 0.0002, FRONT)
    pad("Tray", 0.1315, 0.013, 0.002, 0.001, "beige", (0, y - 0.0025, z + 0.008), 0.0006, FRONT)
    pad("Eject", 0.013, 0.006, 0.0025, 0.0015, "beige_dark", (0.056, y - 0.003, z - 0.0105), 0.0006, FRONT)
    pad("DiscLight", 0.005, 0.002, 0.001, 0.0008, "led_off", (0.036, y - 0.003, z - 0.0105), 0.0002, FRONT)
    lathe("Jack", [(0.0035, 0), (0.0035, 0.0008), (0.002, 0.0008), (0.002, 0)], "void", (-0.056, y - 0.003, z - 0.0105), FRONT, 16)
    lathe("Volume", [(0.0045, 0), (0.0045, 0.003), (0.0035, 0.0035)], "beige_dark", (-0.042, y - 0.003, z - 0.0105), FRONT, 24)
    text("DiscMark", "CD-ROM  52x", 0.0042, (0, y - 0.0033, z - 0.0105), FRONT, "ink_grey")
    pad("FloppyGap", 0.1035, 0.0285, 0.002, 0.002, "void", (0, y + 0.0012, 0.278), 0.0003, FRONT)
    pad("Floppy", 0.101, 0.026, 0.005, 0.002, "beige", (0, y + 0.003, 0.278), 0.001, FRONT)
    pad("Slot", 0.092, 0.0042, 0.0012, 0.0008, "void", (0, y - 0.0015, 0.2815), 0.0002, FRONT)
    pad("FloppyEject", 0.011, 0.006, 0.0035, 0.001, "beige_dark", (0.037, y - 0.0015, 0.2715), 0.0006, FRONT)
    pad("FloppyLight", 0.005, 0.0022, 0.001, 0.0008, "led_off", (-0.037, y - 0.0015, 0.2715), 0.0002, FRONT)
    pad("Panel", 0.128, 0.052, 0.002, 0.012, "beige_dark", (0, y + 0.0005, 0.214), 0.001, FRONT)
    lathe("PowerRim", [(0.0175, 0), (0.0175, 0.002), (0.0165, 0.003), (0.0145, 0.003), (0.0145, 0.0005)], "beige", (0.034, y - 0.001, 0.214), FRONT)
    lathe("Power", [(0.0138, 0), (0.0138, 0.003), (0.0125, 0.0042), (0.006, 0.0036), (0.001, 0.0034)], "beige", (0.034, y - 0.001, 0.214), FRONT)
    lathe("Reset", [(0.0045, 0), (0.0045, 0.002), (0.0035, 0.0026)], "beige", (0.0, y - 0.001, 0.214), FRONT, 20)
    for x, mat, label in ((-0.046, "led_green", "POWER"), (-0.026, "led_amber", "HDD")):
        lathe("Light" + label, [(0.0026, 0), (0.0026, 0.001), (0.0015, 0.002), (0.0002, 0.0024)], mat, (x, y - 0.001, 0.218), FRONT, 16)
        text("Label" + label, label, 0.0036, (x, y - 0.0018, 0.207), FRONT, "ink_grey")
    for i in range(9):
        pad(f"Grille{i}", 0.12 - abs(i - 4) * 0.004, 0.0035, 0.0012, 0.0016, "void", (0, y - 0.0004, 0.072 + i * 0.0105), 0.0002, FRONT)
    pad("Sticker", 0.022, 0.022, 0.0005, 0.002, "sticker", (-0.066, y - 0.0003, 0.038), 0.0001, FRONT)
    text("StickerText", "1.6\nGHz", 0.0075, (-0.066, y - 0.001, 0.038), FRONT, "paper")
    for side in (-1, 1):
        box(f"Seam{side}", (0.0006, d - 0.07, 0.0012), (side * w / 2, 0.02, h - 0.013), "void", 0)
        for i in range(12):
            box(f"Air{side}{i}", (0.0008, 0.05, 0.0035), (side * w / 2, 0.12, 0.09 + i * 0.009), "void", 0)


# Level above the space bar, then labels with optional :width in key units. A leading space marks a gap.
ROWS = [
    (5.35, "Esc| 1|F1|F2|F3|F4| .5|F5|F6|F7|F8| .5|F9|F10|F11|F12| .25|Print\nScreen|Scroll\nLock|Pause\nBreak"),
    (4, "¬\n`|!\n1|\"\n2|£\n3|$\n4|%\n5|^\n6|&\n7|*\n8|(\n9|)\n0|_\n-|+\n=|Backspace:2| .25|Insert|Home|Page\nUp| .25|Num\nLock|/|*|-"),
    (3, "Tab:1.5|Q|W|E|R|T|Y|U|I|O|P|{\n[|}\n]|Enter:1.5| .25|Delete|End|Page\nDown| .25|7\nHome|8\n↑|9\nPg Up|+"),
    (2, "Caps Lock:1.75|A|S|D|F|G|H|J|K|L|: \n;|@\n'|~\n#|ENTER:1.25| 3.5|4\n←|5|6\n→"),
    (1, "Shift:1.25|¦\n\\|Z|X|C|V|B|N|M|<\n,|>\n.|?\n/|Shift:2.75| 1.25|↑| 1.25|1\nEnd|2\n↓|3\nPg Dn|Enter"),
    (0, "Ctrl:1.5|Alt:1.5|SPACE:7|Alt Gr:1.5|Menu:1.5|Ctrl:2| .25|←|↓|→| .25|0\nIns:2|.\nDel"),
]


def keyboard():
    unit, width, depth = 0.019, 0.452, 0.165
    tilt = math.degrees(math.atan2(0.012, depth))
    edge = [(0, 0, 0.004), (0.002, 0, 0), (0.014, 1, 0), (0.0165, 1, 0.0015), (0.017, 1, 0.004)]
    loft("Case", [[(x, y, z + sloped * 0.012 * (y / depth + 0.5)) for x, y in ring(width - 2 * inset, depth - 2 * inset, 0.012)]
                  for z, sloped, inset in edge], "beige")
    base = bpy.data.objects.new("Keys", None)
    base.rotation_euler.x = math.radians(tilt)
    base.location = (0, 0, 0.0232)
    bpy.context.collection.objects.link(base)
    left, low = -11.25 * unit, -0.0705
    made = []
    for name, x, y, wide, high in (("Well", -3.75, 2.5, 15, 5), ("WellEsc", -10.75, 5.85, 1, 1), ("WellF1", -7.25, 5.85, 4, 1), ("WellF5", -2.75, 5.85, 4, 1), ("WellF9", 1.75, 5.85, 4, 1),
                                   ("WellNav", 5.5, 4, 3, 2),
                                   ("WellTop", 5.5, 5.85, 3, 1), ("WellArrow", 5.5, 0.5, 3, 1), ("WellUp", 5.5, 1.5, 1, 1), ("WellPad", 9.25, 2.5, 4, 5)):
        made.append(pad(name, wide * unit + 0.003, high * unit + 0.003, 0.0012, 0.002, "void", (x * unit, low + y * unit, -0.0008), 0.0002))
    for row, (level, line) in enumerate(ROWS):
        x = 0.0
        for index, part in enumerate(line.split("|")):
            if part.startswith(" "):
                x += float(part)
                continue
            label, _, span = part.rpartition(":")
            if label and span.replace(".", "").isdigit():
                span = float(span)
            else:
                label, span = part, 1
            w, h = span * unit, unit
            cx, cy = left + (x + span / 2) * unit, low + (level + 0.5) * unit
            if (row, label) in ((2, "+"), (4, "Enter")):
                h, cy = 2 * unit, cy - unit / 2
            if label == "ENTER":  # The lower part of the L-shaped key, run up into the upper part.
                h, cy = 1.5 * unit, cy + unit / 4
            dark = label[0] not in "F0123456789" and any(len(p) > 2 for p in label.split("\n")) and label != "SPACE" or label in ("↑", "↓", "←", "→")
            high = 0.0085
            used = label in ("E", "A", "S", "T", "N", "R", "SPACE", "O")
            finish_id = "worn_key" if used else ("key_dark" if dark else "key")
            made.append(loft(f"Key{row}_{index}", [
                lying(w - 0.001, h - 0.001, 0.0012, 0, corner=2), lying(w - 0.0062, h - 0.0062, 0.0018, high - 0.0008, 0.0008, corner=2),
                lying(w - 0.0075, h - 0.0075, 0.0016, high, 0.0008, corner=2)], finish_id, (False, True), (cx, cy, 0)))
            if label not in ("ENTER", "SPACE"):
                word = any(len(p) > 2 for p in label.split("\n"))
                size = 0.0029 if word else (0.0036 if "\n" in label else 0.0056)
                made.append(text(f"Legend{row}_{index}", label.replace(" \n", "\n"), size,
                                 (cx - w / 2 + 0.0046, cy + 0.0015, high + 0.0001), (0, 0, 0), "ink_grey" if used else "ink", "LEFT"))
            x += span
    for i, label in enumerate(("Num", "Caps", "Scroll")):
        made.append(pad(f"Led{i}", 0.004, 0.0018, 0.0006, 0.0006, "led_green" if i == 0 else "led_off", (0.152 + i * 0.021, low + 6.05 * unit, 0.0002), 0.0002))
        made.append(text(f"LedText{i}", label, 0.0034, (0.152 + i * 0.021, low + 5.75 * unit, 0.0004), (0, 0, 0), "ink_grey"))
    for obj in made:
        obj.parent = base
    for x in (-0.19, 0.19):
        box(f"Riser{x}", (0.03, 0.012, 0.01), (x, 0.07, 0.004), "beige_dark", 0.001)
    tube("Lead", [(0.05, 0.08, 0.012), (0.05, 0.11, 0.006), (0.07, 0.15, 0.0025), (0.16, 0.19, 0.0025), (0.24, 0.25, 0.0025), (0.26, 0.36, 0.0025)], 0.0022, "cable_beige")


def mouse():
    # Cross-sections from the palm to the buttons: y, width, height. The buttons face away from the user.
    spine = [(0.0595, 0.018, 0.010), (0.058, 0.034, 0.018), (0.05, 0.05, 0.028), (0.034, 0.059, 0.0355), (0.012, 0.062, 0.038),
             (-0.012, 0.061, 0.0355), (-0.034, 0.059, 0.029), (-0.05, 0.056, 0.0215), (-0.057, 0.05, 0.016), (-0.0595, 0.04, 0.011)]
    rings = []
    for y, w, h in ((-y, w, h) for y, w, h in spine):
        loop = []
        for i in range(32):
            c, s = math.cos(TAU * i / 32), math.sin(TAU * i / 32)
            rise = h * 0.65 if s > 0 else h * 0.35
            loop.append((math.copysign(abs(c) ** 0.75, c) * w / 2, y, h * 0.35 + math.copysign(abs(s) ** 0.8, s) * rise))
        rings.append(loop)
    loft("Body", rings, "beige", smooth=70)
    box("Split", (0.0009, 0.044, 0.002), (0, 0.032, 0.0297), "void", 0, (-16, 0, 0))
    lathe("Wheel", [(0.0085, -0.0035), (0.0105, -0.0025), (0.0105, 0.0025), (0.0085, 0.0035)], "rubber", (0, 0.034, 0.0222), (0, 90, 0), 24)
    tube("Lead", [(0, 0.058, 0.008), (0, 0.08, 0.005), (0.01, 0.12, 0.0022), (-0.02, 0.17, 0.0022), (-0.09, 0.21, 0.0022), (-0.12, 0.28, 0.0022)], 0.0019, "cable_beige")


def mat():
    pad("Mat", 0.23, 0.195, 0.004, 0.012, "mat_cloth", (0, 0, 0), 0.0008)


def speaker():
    front = -0.05
    shape = [(0.082, 0.188, 0.008, 0.055), (0.088, 0.194, 0.01, 0.05), (0.09, 0.196, 0.011, 0.0), (0.09, 0.196, 0.012, front + 0.005), (0.084, 0.19, 0.01, front)]
    loft("Case", [facing(w, h, r, y, 0.098) for w, h, r, y in shape], "beige")
    pad("Cloth", 0.07, 0.128, 0.004, 0.012, "grille", (0, front + 0.0015, 0.119), 0.002, FRONT)
    lathe("Knob", [(0.0095, 0), (0.0095, 0.007), (0.0082, 0.0085)], "beige_dark", (0.016, front, 0.03), FRONT, 28)
    box("Pointer", (0.0012, 0.001, 0.006), (0.016, front - 0.0087, 0.0335), "ink_grey", 0)
    lathe("Light", [(0.002, 0), (0.002, 0.001), (0.0004, 0.0018)], "led_green", (-0.018, front, 0.03), FRONT, 14)


def phone():
    w, d = 0.175, 0.215

    def top(y):
        return 0.03 + 0.032 * (y / d + 0.5)

    rings = [[(x, y, part * top(y)) for x, y in ring(w - 2 * inset, d - 2 * inset, 0.016)]
             for part, inset in ((0, 0.004), (0.12, 0), (0.8, 0.0005), (0.94, 0.003), (1, 0.009))]
    loft("Case", rings, "phone")
    tilt = math.degrees(math.atan2(0.032, d))
    for y in (-0.072, 0.072):
        pad(f"Cradle{y}", 0.05, 0.048, 0.004, 0.012, "phone_dark", (-0.052, y, top(y) - 0.003), 0.0012, (tilt, 0, 0))
    box("Hook", (0.012, 0.01, 0.012), (-0.052, 0.072, top(0.072) + 0.002), "phone", 0.002, (tilt, 0, 0))
    for i, label in enumerate("123456789*0#"):
        x, y = 0.013 + (i % 3) * 0.0225, 0.028 - (i // 3) * 0.019
        pad(f"Key{i}", 0.0165, 0.0115, 0.0045, 0.003, "key", (x, y, top(y) - 0.0005), 0.0012, (tilt, 0, 0), 3)
        text(f"Digit{i}", label, 0.0075, (x, y, top(y) + 0.0042), (tilt, 0, 0), "ink")
    for i, label in enumerate(("R", "MUTE", "REDIAL")):
        x, y = 0.013 + i * 0.0225, -0.058
        pad(f"Extra{i}", 0.0165, 0.007, 0.0035, 0.002, "key_dark", (x, y, top(y) - 0.0005), 0.001, (tilt, 0, 0), 3)
        text(f"ExtraText{i}", label, 0.0033, (x, y - 0.0068, top(y - 0.0068) + 0.0003), (tilt, 0, 0), "ink_grey")
    pad("Card", 0.072, 0.034, 0.0012, 0.003, "paper", (0.036, 0.07, top(0.07) - 0.0004), 0.0003, (tilt, 0, 0))
    for i in range(4):
        box(f"Line{i}", (0.064, 0.0003, 0.0002), (0.036, 0.06 + i * 0.0065, top(0.06 + i * 0.0065) + 0.0009), "ink_grey", 0, (tilt, 0, 0))
    # Handset: one skin that swells at the ear and mouth. Kept as its own node so it can be lifted.
    rings = []
    for i in range(33):
        t = i / 32 * 2 - 1
        swell = max(0.0, (abs(t) - 0.5) / 0.5)
        swell = swell * swell * (3 - 2 * swell)
        end = math.sqrt(max(0.0, 1 - max(0.0, (abs(t) - 0.86) / 0.14) ** 2)) * 0.985 + 0.015
        wide, high = (0.034 + 0.02 * swell) * (0.55 + 0.45 * end), (0.019 + 0.004 * swell) * (0.3 + 0.7 * end)
        z = 0.03 - 0.016 * swell + 0.004 * (1 - t * t)
        rings.append([(a, t * 0.108, z + b) for a, b in ring(wide, high, 0.0088 * (0.4 + 0.6 * end), 4)])
    handset = loft("Handset", rings, "phone", at=(-0.052, 0, top(0) + 0.0015), turn=(tilt, 0, 0), smooth=70)
    handset["part"] = True
    coil = []
    turns = 34
    for i in range(turns * 10 + 1):
        t = i / (turns * 10)
        x = -0.052 - 0.075 * math.sin(math.pi * min(1, t * 1.05)) ** 0.8 - 0.02 * t
        y = -0.112 + 0.197 * t - 0.03 * math.sin(math.pi * t * 1.5) * (1 - t)
        z = max(0.0075, 0.037 * (1 - t * 5) + 0.0075)
        coil.append((x + 0.0052 * math.cos(TAU * i / 10), y, z + 0.0052 * math.sin(TAU * i / 10)))
    tube("Coil", coil, 0.0013, "phone", 5, curved=False)["part"] = True
    raised = []
    for i, (x, y, z) in enumerate(coil):
        t = i / (len(coil) - 1)
        raised.append((x - .046*(1-t), y, z + .158*(1-t)**2))
    tube("Extended", raised, .0013, "phone", 5, curved=False)["part"] = True
    tube("Lead", [(0.03, 0.105, 0.01), (0.03, 0.14, 0.003), (0.0, 0.2, 0.0022), (-0.05, 0.3, 0.0022)], 0.002, "cable_beige")


def mug():
    cup = [(0.036, 0.0), (0.039, 0.002), (0.0405, 0.006), (0.041, 0.05), (0.041, 0.091), (0.0403, 0.0942), (0.039, 0.095),
           (0.0378, 0.0942), (0.0372, 0.091), (0.037, 0.05), (0.036, 0.01), (0.03, 0.006)]
    lathe("Cup", cup, "glaze", steps=56, smooth=60)
    tube("Handle", [(0.0385, 0, 0.078), (0.055, 0, 0.081), (0.069, 0, 0.066), (0.068, 0, 0.044), (0.055, 0, 0.026), (0.0385, 0, 0.022)], 0.0052, "glaze", 14)
    lathe("Tea", [(0.0368, 0.047), (0.034, 0.0467), (0.001, 0.0467)], "tea", steps=48, caps=(False, True))
    for start, span in [(0, 2.5), (2.7, .8), (3.8, 2.2)]:
        tube("Tide", [(.0369*math.cos(a), .0369*math.sin(a), .064+.0005*math.sin(a*8))
                      for a in [start+span*i/24 for i in range(25)]], .00042, "tea", 5, False)
    lathe("Band", [(0.04112, 0.07), (0.04112, 0.079)], "glaze_band", steps=56, caps=(False, False))


def desk():
    top, w, d = 0.73, 1.4, 0.8
    box("Top", (w, d, 0.025), (0, 0, top - 0.0125), "desktop", 0.003, segments=3)
    for name, x in (("Left", -w / 2 + 0.0125), ("Right", w / 2 - 0.0125)):
        box("Side" + name, (0.022, d - 0.05, top - 0.026), (x, 0.005, (top - 0.026) / 2), "desk_wood", 0.0015)
    box("Back", (w - 0.05, 0.016, 0.36), (0, d / 2 - 0.07, top - 0.21), "desk_wood", 0.0015)
    lathe("Grommet", [(0.032, 0), (0.032, 0.0015), (0.03, 0.0022), (0.024, 0.0015), (0.022, 0.0006)], "rubber", (0.05, d / 2 - 0.045, top))


    box("Divider", (.018, .66, .605), (-.256, .02, .4025), "desk_wood")
    box("Plinth", (.41, .66, .02), (-.47, .02, .09), "desk_wood")
    for s in (-1,1):
        for y in (-.31,.31):
            for z in (.135,.663):
                lathe("Fastener", [(.005,0),(.004,.001)], "metal", (s*.7,y,z), (0,s*90,0), 12)
                box("Slot",(.0004,.006,.0008),(s*.7011,y,z),"ink",0)


def drawer():
    box("Front", (.401, .019, .193), (0, 0, 0), "desk_wood", .003)
    box("Floor", (.362, .6, .012), (0, .31, -.082), "desk_wood")
    box("Rear", (.338, .012, .153), (0, .604, .0005), "desk_wood")
    for s in (-1, 1):
        box("Side", (.012, .6, .153), (.175*s, .31, .0005), "desk_wood")
        box("Rail", (.007, .55, .018), (.184*s, .32, -.055), "metal")
        lathe("Mount", [(.009, 0), (.008, .004)], "metal", (.048*s, -.009, .04), FRONT)
    tube("Pull", [(-.048, -.009, .04), (-.048, -.035, .04), (.048, -.035, .04),
                  (.048, -.009, .04)], .004, "metal", 16)


def filing():
    for s in (-1, 1):
        box("Side", (.016, .44, .6), (.242*s, .01, .3), "desk_wood")
    box("Rear", (.468, .016, .568), (0, .222, .3), "desk_wood")
    for z in (.008, .592):
        box("Shelf", (.468, .44, .016), (0, .01, z), "desk_wood")


def swivel():
    for k in range(5):
        a = 72*k
        x, y = math.cos(math.radians(a)), math.sin(math.radians(a))
        box("Spoke", (.246, .039, .031), (.125*x, .125*y, .073), "rubber", .012, (0, 7, a), 4)
        lathe("Fork", [(.014, .025), (.014, .06)], "ink", (.24*x, .24*y, 0))
        for s in (-1, 1):
            lathe("Caster", [(.02, -.008), (.026, -.006), (.026, .006), (.02, .008)],
                  "rubber", (.24*x-s*.013*y, .24*y+s*.013*x, .026), (90, 0, a))
    lathe("Lift", [(.056, .06), (.052, .115), (.033, .125), (.032, .3)], "ink")
    lathe("Piston", [(.022, .29), (.022, .42)], "metal")
    pad("Tray", .44, .42, .042, .07, "rubber", (0, 0, .39), .014)
    pad("Seat", .47, .46, .085, .072, "chair_cloth", (0, 0, .43), .033)
    tube("Spine", [(0, 0, .41), (0, .23, .39), (0, .265, .45), (0, .27, .89)], .021, "ink")
    pad("Shell", .438, .48, .034, .085, "rubber", (0, .27, .82), .014, (84, 0, 0))
    pad("Lumbar", .43, .47, .071, .08, "chair_cloth", (0, .24, .818), .029, (84, 0, 0))
    tube("Lever", [(0, 0, .4), (.22, -.06, .36)], .006, "metal")
    box("Grip", (.08, .034, .02), (.221, -.06, .36), "rubber", .009)
    for side in (-1,1):
        for i in range(34):
            y = -.158+i*.0095
            box("Stitch",(.0014,.006,.0008),(.193*side,y,.5151),"gloss_dark",.0002)
            box("BackStitch",(.0014,.001,.006),(.182*side,.1685+y*.105,.825+y),"gloss_dark",.0002)
    for obj in bpy.context.scene.objects:
        if obj.name.startswith(("Seat","Lumbar","Shell","Stitch","BackStitch","Tray","Lever","Spine","Grip")):
            obj["group"] = "Swivel"


def inkjet():
    pad("Base", .43, .32, .058, .022, "casing_dark", (0, 0, .002), .005)
    pad("Groove", .416, .28, .006, .018, "void", (0, .014, .058), .0005)
    pad("Housing", .424, .288, .116, .024, "casing", (0, .014, .063), .008)
    for x in (-.17, .17):
        for y in (-.12, .12):
            lathe("Foot", [(.012, 0), (.012, .004)], "rubber", (x, y, 0), steps=20)
    lid = [pad("Lid", .31, .22, .026, .012, "casing", (0, -.016, .17), .004),
           box("LidWindow", (.23, .062, .0016), (0, -.066, .1962), "smoke", .0006),
           box("LidSeam", (.262, .0012, .0008), (0, -.012, .1961), "void", 0),
           text("Badge", "COLOUR INKJET", .0115, (-.128, .052, .1964), (0, 0, 0), "ink_grey", "LEFT")]
    for i in range(5):
        lid.append(box("Grip", (.06, .0014, .0012), (0, -.102 + i * .003, .1962), "casing_dark", .0004))
    for obj in lid:
        if obj:
            obj["group"] = "Lid"
    box("Bay", (.28, .134, .004), (0, -.016, .178), "rubber")
    tube("Rail", [(-.135, .02, .185), (.135, .02, .185)], .003, "metal", 12, False)
    for i in range(2):
        box("Cartridge", (.052, .073, .012), (-.083+i*.056, -.025, .184), "ink")
        box("Seal", (.04, .042, .002), (-.083+i*.056, -.025, .191), "sticker" if i else "gloss_dark")
    # The mouth, with the rollers that push the sheet out.
    box("Opening", (.267, .009, .054), (0, -.1285, .099), "void")
    for x, z, w, h in ((0, .1275, .275, .003), (0, .0705, .275, .003), (-.136, .099, .003, .06), (.136, .099, .003, .06)):
        box("Lip", (w, .006, h), (x, -.131, z), "casing_dark", .001)
    for x in (-.09, -.03, .03, .09):
        lathe("Roller", [(.0075, -.011), (.0075, .011)], "rubber", (x, -.133, .094), (0, 90, 0), 20)
    tube("Axle", [(-.132, -.133, .094), (.132, -.133, .094)], .002, "metal", 8, False)
    box("Tray", (.261, .103, .009), (0, -.173, .073), "casing_dark", .002)
    for i in range(7):
        box("Rib", (.0025, .094, .002), (-.105 + i * .035, -.174, .0782), "casing_dark", .0006)
    for x in (-.127, .127):
        box("Guide", (.005, .1, .007), (x, -.173, .0795), "casing_dark", .0015)
    box("Pull", (.06, .006, .005), (0, -.2235, .0735), "casing", .0015)
    # Paper support at the back, with a sliding edge guide.
    box("Feed", (.25, .012, .18), (0, .138, .235), "casing_dark", .004, (-6, 0, 0))
    box("Extension", (.15, .006, .07), (0, .124, .345), "casing_dark", .002, (-6, 0, 0))
    box("Paper", (.21, .01, .232), (0, .1235, .26), "paper", .0006, (-6, 0, 0))
    box("EdgeGuide", (.008, .022, .075), (.1105, .124, .222), "casing", .002, (-6, 0, 0))
    pad("Panel", .036, .112, .0016, .006, "casing_dark", (.176, -.045, .1785), .0005)
    for i in range(3):
        lathe("Key", [(.0082, 0), (.0082, .0035), (.0074, .0045)], "key_dark" if i == 0 else "casing", (.175, -.08+i*.031, .179))
    for i, name in enumerate(("POWER", "FEED", "INK")):
        text("Label", name, .0046, (.175, -.0925+i*.031, .1803), (0, 0, 0), "paper")
    for side in (-1, 1):
        for i in range(14):
            box("Vent", (.0012, .05, .0018), (side*.2118, .05, .09+i*.0048), "ink_grey", 0)
    box("SideSeam", (.4248, .0008, .1), (0, -.06, .118), "ink_grey", 0)


def waste():
    """A moulded plastic basket with raised ribs, a rolled rim and a recessed foot."""
    steps, ribs = 240, 40
    rings = []
    for r, z, rib in ((.086, .004, 0), (.088, 0, 0), (.092, 0, 0), (.0945, .003, 0), (.0953, .018, 0), (.0957, .024, 1),
                      (.104, .12, 1), (.1135, .23, 1), (.1168, .266, 1), (.1173, .272, 0), (.1185, .286, 0), (.1215, .289, 0),
                      (.1242, .2915, 0), (.125, .295, 0), (.1242, .2985, 0), (.1215, .3, 0), (.1188, .299, 0), (.1172, .296, 0),
                      (.1162, .285, 0), (.1, .1, 0), (.0935, .022, 0), (.0915, .0125, 0), (.087, .009, 0), (.06, .008, 0)):
        rings.append([])
        for i in range(steps):
            a = TAU * i / steps
            out = r + rib * .0017 * max(0, math.cos(a * ribs)) ** .5
            rings[-1].append((out * math.cos(a), out * math.sin(a), z))
    loft("Bin", rings, "bin_plastic", smooth=50)


def pendant():
    lathe("Shade", [(.166, 0), (.17, .004), (.101, .2), (.097, .2), (.162, .004), (.166, 0)],
          "curtain", steps=80, caps=(False, False))
    for low, r in ((-.002, .1675), (.192, .1025)):
        lathe("Trim", [(r, low), (r+.0035, low+.001), (r+.002, low+.01), (r-.001, low+.01)], "paper", steps=80, caps=(False, False))
    lathe("Socket", [(.016, .13), (.02, .19), (.014, .21)], "gloss")
    lathe("Bulb", [(.004, .045), (.028, .062), (.031, .087), (.014, .132)], "glaze")
    lathe("Cord", [(.003, .21), (.003, .38), (.042, .39), (.043, .4)], "gloss")


def panel_door():
    box("Leaf", (.76, .04, 1.98), (0, 0, .99), "gloss")
    for x in (-.176, .176):
        for z,h in ((.5,.72),(1.31,.7),(1.79,.17)):
            box("Bead", (.28, .014, h), (x, .024, z), "gloss", .006)
            box("Centre", (.248, .012, h-.032), (x, .032, z), "gloss", .005)
    for z in (.2,1.0,1.78):
        lathe("Hinge",[(.007,0),(.007,.09)],"metal",(.378,.023,z),steps=16)
        box("Plate",(.029,.003,.09),(.361,.022,z+.045),"metal")
        for k in (.014,.075):
            lathe("Bolt",[(.003,0),(.002,.001)],"ink_grey",(.36,.023,z+k),(-90,0,0),12)
    box("LockPlate",(.035,.004,.055),(-.31,.023,.935),"metal")
    lathe("Key",[(.006,0),(.006,.002)],"void",(-.31,.026,.946),(-90,0,0),16)
    box("Slot",(.005,.002,.019),(-.31,.027,.935),"void")


def lever():
    lathe("Plate", [(.032, 0), (.032, .005), (.028, .009), (.013, .01), (.012, .045)], "metal", (0, .04, .01), FRONT)
    tube("Lever", [(0, 0, .01), (-.005, -.02, .01), (-.105, -.02, .01), (-.109, -.008, .01)], .009, "metal", 16)


def outlet():
    box("Plate", (.146, .012, .086), (0, .006, 0), "gloss", .004, segments=4)
    for side in (-1, 1):
        x = side*.035
        lathe("Screw", [(.003, 0), (.0025, .001)], "metal", (.062*side, 0, 0), FRONT, 16)
        box("Slot", (.004, .0005, .0007), (.062*side, -.001, 0), "ink", 0)
        box("Earth", (.0045, .001, .008), (x, 0, -.004), "void")
        for dx in (-.011, .011):
            box("Hole", (.007, .001, .004), (x+dx, 0, -.022), "void")
        box("Surround", (.022, .003, .029), (x, 0, .021), "gloss_dark")


def rocker():
    box("Switch", (.017, .01, .024), (0, 0, 0), "gloss", .002, segments=4)
    box("Mark", (.01, .001, .002), (0, -.005, .009), "led_off", .0003)


def plug():
    pad("Body", .046, .045, .024, .009, "gloss", (0, 0, 0), .004, FRONT)
    box("Grip", (.024, .012, .021), (0, -.025, -.002), "gloss", .005)
    for i in range(4):
        box("Ridge", (.017, .002, .001), (0, -.031, -.008+i*.004), "gloss_dark", .0004)
    box("Earth", (.004, .02, .007), (0, .01, .009), "metal", .0005)
    for x in (-.011, .011):
        box("Pin", (.006, .018, .004), (x, .009, -.009), "metal", .0005)
    lathe("Boot", [(.004, -.036), (.006, -.022)], "cable", (0, -.012, 0))


def moulding(name, width, height, profile, mat, base=0.0):
    """Four mitred lengths round a rectangle. The profile gives distance inwards and depth."""
    corners = [(-1, 0), (1, 0), (1, 1), (-1, 1)]
    for a, b in zip(corners, corners[1:] + corners[:1]):
        bm = bmesh.new()
        rings = [[bm.verts.new((sx * (width / 2 - inward), y, base + (height - inward if top else inward)))
                  for inward, y in profile] for sx, top in (a, b)]
        count = len(profile)
        for i in range(count):
            bm.faces.new((rings[0][i], rings[0][(i + 1) % count], rings[1][(i + 1) % count], rings[1][i]))
        for ring_ in rings:
            bm.faces.new(ring_)
        project(bm, a[0] * .31 + a[1] * .17)
        finish(name, bm, mat, smooth=25)


def hung(width, height, print_name, rail, border):
    """A print under glass. Origin at the centre of the base, back against the wall."""
    moulding("Rail", width, height, [(0, .006), (0, -.009), (.003, -.0125), (rail * .55, -.013), (rail * .8, -.0095),
                                     (rail, -.008), (rail, .006)], "desk_wood")
    box("Back", (width - .004, .003, height - .004), (0, .0045, height / 2), "desk_wood", 0)
    inner = rail - .002
    w, h = width - 2 * inner, height - 2 * inner
    if border:
        moulding("Mat", w, h, [(0, .001), (0, -.004), (border - .0016, -.004), (border, -.0022), (border, .001)], "paper", inner)
    half, low = w / 2 - max(0, border - .001), inner + max(0, border - .001)
    sheet("Print", [[(x, -.002, z) for x in (-half, half)] for z in (low, height - low)], print_name, lambda i, j: (i, j))
    box("Pane", (w, .0012, h), (0, -.0062, height / 2), "glass", 0)


def frame():
    hung(.5, .4, "print_landscape", .022, .03)


def photo_frame():
    hung(.15, .2, "print_flowers", .013, 0)


DISCS = [
    ("ENCYCLOPEDIA 2001", "cover_navy", "print_gold"), ("CLIP ART", "cover_yellow", "ink"), ("WORD PROCESSOR", "cover_white", "ink_red"),
    ("STREET MAPS", "cover_green", "print_white"), ("TYPING TUTOR", "cover_orange", "print_white"), ("CHESS", "cover_black", "print_white"),
    ("CARD GAMES", "cover_red", "print_white"), ("PINBALL", "cover_black", "cover_yellow"), ("RALLY DRIVING", "cover_teal", "print_white"),
    ("FLIGHT SIMULATOR", "cover_navy", "print_white"), ("PHOTOS 2000", "paper", "ink"), ("PHOTOS 2001", "paper", "ink"),
    ("PRINTER SETUP", "cover_white", "cover_navy"), ("MODEM SETUP", "cover_white", "cover_green"), ("BACKUP 1", "paper", "cover_red"),
    ("BACKUP 2", "paper", "cover_red"), ("FONTS", "cover_cream", "ink"), ("DRIVERS", "paper", "cover_navy"),
]


def width_of(words):
    bpy.context.view_layer.update()
    return max(v.co.x for v in words.data.vertices) - min(v.co.x for v in words.data.vertices)


def media():
    """Disc cases lying flat in a pile, hinge and spine towards -Y. Clear shell, printed paper inside."""
    for i, (title, cover, ink) in enumerate(DISCS):
        z = .005 + i * .0102
        parts = [box("Shell", (.125, .142, .0099), (0, 0, z), "glass", .0007),
                 box("Inlay", (.1205, .1385, .0068), (0, 0, z - .0002), cover, 0),
                 box("Hinge", (.12, .0105, .0078), (0, -.0635, z - .0002), "rubber", .0004),
                 box("Spine", (.1205, .0004, .0068), (0, -.0692, z - .0002), cover, 0),
                 box("Booklet", (.1195, .119, .0004), (0, .0085, z + .0036), cover, 0),
                 box("Stripe", (.1195, .016, .0003), (0, .036, z + .0038), ink, 0)]
        if cover != "paper":
            parts.append(box("End", (.009, .0003, .0068), (.0555, -.0695, z - .0002), ink, 0))
        words = text("Title", title, .0062, (-.051, -.0699, z - .0002), FRONT, ink, "LEFT", 4)
        words.scale = (min(1, .096 / width_of(words)), 1, 1)
        front = text("Front", title, .013, (0, -.012, z + .0041), (0, 0, 0), ink, steps=3)
        front.scale = (min(1, .1 / width_of(front)),) * 3
        back = text("Back", title, .008, (.051, -.04, z - .0039), (180, 0, 180), ink, "LEFT", 3)
        back.scale = (min(1, .1 / width_of(back)),) * 3
        parts.append(box("Line", (.102, .0008, .0003), (0, -.032, z - .0037), ink, 0))
        parts += [box("Line", (.05 + .045 * ((i * 5 + k * 3) % 7) / 7, .0011, .0003), (.0255 - .0225 * ((i * 5 + k * 3) % 7) / 7, -.022 + k * .0075, z - .0037),
                      "ink_grey", 0) for k in range(8)]
        for obj in parts + [words, front, back]:
            obj["group"] = f"Case{i}"


PACKS = [
    ("HOME OFFICE", "LETTERS, ACCOUNTS AND LABELS", "cover_navy", "cover_yellow", "print_white"),
    ("PHOTO STUDIO", "SCAN, REPAIR AND PRINT", "cover_white", "cover_red", "ink"),
    ("LEARN FRENCH", "40 SPOKEN LESSONS", "cover_orange", "cover_navy", "print_white"),
]


def angles(*rows):
    """Turn for flat text, given where its x, y and facing directions go."""
    return [math.degrees(a) for a in Matrix(rows).transposed().to_euler()]


def software():
    """Boxed programs. The spine is towards -Y, the front of the box towards -X and the back +X."""
    w, d, h = .057, .19, .244
    down = angles((0, 0, -1), (1, 0, 0), (0, -1, 0))
    for i, (title, about, cover, accent, ink) in enumerate(PACKS):
        x = (i - 1) * .059
        parts = [box("Box", (w, d, h), (x, 0, h / 2), cover, .0011),
                 box("Band", (w - .002, .0006, .034), (x, -d / 2, .213), accent, 0),
                 box("Foot", (w - .002, .0006, .003), (x, -d / 2, .052), accent, 0),
                 box("Flap", (w - .003, .0005, .0006), (x, -d / 2 + .004, h), "ink_grey", 0),
                 box("FlapSide", (.0005, d - .009, .0006), (x - w / 2 + .003, 0, h), "ink_grey", 0)]
        words = text("Spine", title, .025, (x, -d / 2 - .0005, .126), down, ink, steps=5)
        words.scale = (min(1, .128 / width_of(words)), 1, 1)
        parts += [words, text("Year", "2002", .0125, (x, -d / 2 - .0006, .213), FRONT, "ink" if accent == "cover_yellow" else "print_white", steps=4),
                  lathe("Badge", [(.0165, 0), (.0165, .0003)], "cover_yellow" if cover == "cover_white" else "print_white", (x, -d / 2, .027), FRONT, 48),
                  lathe("Hole", [(.0035, 0), (.0035, .0005)], cover, (x, -d / 2, .027), FRONT, 24),
                  text("Kind", "CD-ROM", .0052, (x, -d / 2 - .0006, .0345), FRONT, "ink", steps=3)]
        for side in (-1, 1):
            turn = angles((0, side, 0), (0, 0, 1), (side, 0, 0))
            face = x + side * w / 2

            def put(name, wide, high, across, z, mat, lift=.0003):
                return box(name, (.0004, wide, high), (face + side * lift, side * across, z), mat, 0)

            def say(words, size, across, z, mat, align="CENTER", limit=.165):
                made = text("Words", words, size, (face + side * .0009, side * across, z), turn, mat, align, 4)
                made.scale = (min(1, limit / width_of(made)), 1, 1)
                return made

            parts += [put("Top", d - .003, .034, 0, .213, accent),
                      say("2002 EDITION", .0115, -.085, .213, "ink" if accent == "cover_yellow" else "print_white", "LEFT", .09),
                      say(title, .031 if side < 0 else .018, 0, .176, ink), say(about, .0085, 0, .154, ink)]
            if side < 0:
                parts.append(put("Frame", .15, .098, 0, .088, "print_white"))
                parts.append(put("Scene", .144, .092, 0, .088, "glaze_band", .0004))
                if i == 0:
                    for k, high in enumerate((.026, .041, .034, .058, .07)):
                        parts.append(put("Bar", .017, high, -.05 + k * .025, .046 + high / 2, "cover_yellow" if k == 4 else "print_white", .0006))
                elif i == 1:
                    parts += [put("Sky", .1, .066, 0, .088, "cover_teal", .0005), put("Land", .1, .022, 0, .066, "cover_green", .0006),
                              put("House", .026, .02, .012, .084, "cover_red", .0007), put("Sun", .013, .013, -.033, .107, "cover_yellow", .0007)]
                else:
                    parts += [put("Blue", .03, .06, -.03, .088, "cover_navy", .0005), put("White", .03, .06, 0, .088, "print_white", .0005),
                              put("Red", .03, .06, .03, .088, "cover_red", .0005)]
                parts.append(say("FOR HOME COMPUTERS", .007, 0, .022, ink))
            else:
                parts.append(put("Panel", .15, .098, 0, .084, "print_white"))
                for k, line in enumerate(("YOU WILL NEED", "32 MB OF MEMORY", "200 MB OF FREE DISK SPACE", "CD-ROM DRIVE", "SOUND CARD AND SPEAKERS")):
                    parts.append(say(line, .0085 if k == 0 else .0068, -.067, .12 - k * .0165, "ink_red" if k == 0 else "ink", "LEFT", .13))
                for k in range(24):
                    parts.append(put("Bar", (.0006, .0012, .0009)[k * 7 % 3], .016, .04 + k * .0016, .022, "ink"))
        for obj in parts:
            obj["group"] = f"Pack{i}"


def carton(w, d, h, bulge=.0016):
    """Four corrugated sides. They belly out a little where the load presses on them."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1, matrix=Matrix.Translation((0, 0, h / 2)) @ Matrix.Diagonal((w, d, h, 1)))
    bmesh.ops.bevel(bm, geom=bm.edges[:], offset=.0032, segments=2, profile=.5, affect="EDGES")
    bmesh.ops.subdivide_edges(bm, edges=[e for e in bm.edges if e.calc_length() > .05], cuts=9, use_grid_fill=True)
    for v in bm.verts:
        up = math.sin(math.pi * min(1, max(0, v.co.z / h)))
        across = v.co.y / d if abs(v.co.x) > w / 2 - .0001 else v.co.x / w
        if abs(v.co.x) > w / 2 - .0001:
            v.co.x += math.copysign(bulge * up * math.cos(math.pi * across), v.co.x)
        elif abs(v.co.y) > d / 2 - .0001:
            v.co.y += math.copysign(bulge * up * math.cos(math.pi * across), v.co.y)
    project(bm)
    return finish("Sides", bm, "cardboard", smooth=50)


def flaps(w, d, h, gap, lift, seed):
    """The two long flaps on top, not quite meeting, each with a slight warp."""
    random.seed(seed)
    made = []
    for side in (-1, 1):
        reach = w / 2 - gap / 2
        rise = [random.uniform(0, lift) for _ in range(4)]

        def height(i, j):
            t, along = i / 8, j / 10
            return h + .0005 + t ** 2 * (rise[0] * (1 - along) + rise[1] * along) + .0004 * math.sin(along * 9 + rise[2] * 900) * t

        grid = [[(side * (w / 2 - .0005 - reach * i / 8), (j / 10 - .5) * (d - .002), height(i, j)) for i in range(9)] for j in range(11)]
        if side > 0:
            grid = [row[::-1] for row in grid]
        obj = sheet("Flap", grid, "cardboard", lambda i, j: (i / 8, j / 10), 60)
        thick = obj.modifiers.new("Board", "SOLIDIFY")
        thick.thickness = .0035
        thick.offset = 1
        made.append(obj)
    return made


def scrawl(words, size, at, turn, mat="ink", seed=1):
    """Marker pen capitals, each letter a little off the line."""
    random.seed(seed)
    frame_ = Matrix.Translation(at) @ Euler([math.radians(a) for a in turn]).to_matrix().to_4x4()
    made, x = [], 0.0
    for letter in words:
        if letter == " ":
            x += size * .42
            continue
        obj = text("Pen", letter, size * random.uniform(.93, 1.08), (0, 0, 0), (0, 0, 0), mat, "LEFT", 4, size * .016)
        bpy.context.view_layer.update()
        wide = max(v.co.x for v in obj.data.vertices)
        made.append((obj, x, random.uniform(-.05, .05) * size, random.uniform(-.09, .09)))
        x += wide + size * .13
    result = []
    for obj, start, rise, lean in made:
        place = frame_ @ Matrix.Translation((start - x / 2, rise, 0)) @ Matrix.Rotation(lean, 4, "Z")
        obj.matrix_world = place
        result.append(obj)
    return result


def cartons():
    """Three different boxes, each at the size of its place in layout.tscn. Written sides face the room."""
    east = angles((0, 1, 0), (0, 0, 1), (1, 0, 0))
    west = angles((0, -1, 0), (0, 0, 1), (-1, 0, 0))
    north = angles((-1, 0, 0), (0, 0, 1), (0, 1, 0))
    groups = {}

    # The printer came in this one.
    w, d, h = .42, .5, .296
    parts = [carton(w, d, h), *flaps(w, d, h, .003, .0008, 3), box("Tape", (.05, d + .0012, .0003), (.002, 0, h + .0048), "tape", 0)]
    for side in (-1, 1):
        parts.append(box("TapeEnd", (.05, .0004, .062), (.002, side * (d / 2 + .0006), h - .028), "tape", 0))
    for turn, face, wide in ((east, lambda a, z, out=.0021: (w / 2 + out, a, z), d), (north, lambda a, z, out=.0021: (-a, d / 2 + out, z), w)):
        across = turn is east

        def panel(a, z, u, v, mat, out=.0019):
            size = (.0004, u, v) if across else (u, .0004, v)
            return box("Ink", size, face(a, z, out), mat, 0)

        left = -wide / 2 + .035
        parts += [panel(0, .045, wide - .02, .05, "cover_navy"),
                  text("Name", "COLOUR INKJET PRINTER", .026, face(0, .045, .0026), turn, "cardboard_print", steps=5),
                  text("Big", "INKJET", .062, face(left, .215), turn, "cover_navy", "LEFT", 6),
                  text("Small", "PRINTS PHOTOS AND LETTERS", .0135, face(left, .172), turn, "cover_navy", "LEFT", 4),
                  text("Small", "CONTENTS: 1 PRINTER, 1 MAINS LEAD, 2 CARTRIDGES", .0082, face(left, .152), turn, "cover_navy", "LEFT", 3)]
        for k in range(2):
            a = wide / 2 - .085 + k * .042
            parts.append(panel(a, .105, .008, .04, "cover_navy"))
            head = loft("Arrow", [[face(a + u, .123 + v, out) for u, v in ((-.014, 0), (.014, 0), (0, .022))] for out in (.0017, .0021)], "cover_navy")
            parts.append(head)
        parts.append(text("Up", "THIS WAY UP", .0105, face(wide / 2 - .064, .155), turn, "cover_navy", steps=4))
    groups["Printer"] = parts

    # A plain one from the move, labelled by hand.
    w, d, h = .38, .4, .246
    parts = [carton(w, d, h, .003), *flaps(w, d, h, .006, .002, 8), box("Tape", (.05, d + .0012, .0003), (-.003, 0, h + .006), "tape", 0, (0, 0, .7))]
    for side in (-1, 1):
        parts.append(box("TapeEnd", (.05, .0004, .05 + side * .012), (-.003 + side * .002, side * (d / 2 + .0006), h - .02), "tape", 0))
    parts += scrawl("OLD BOOKS", .052, (w / 2 + .0034, .01, .135), east, "ink", 4)
    parts += scrawl("KEEP", .034, (w / 2 + .0032, -.07, .075), east, "ink", 5)
    parts += scrawl("BOOKS", .056, (.01, d / 2 + .0034, .125), north, "ink", 6)
    parts += [box("Label", (.0004, .075, .05), (w / 2 + .0025, .125, .055), "paper", 0, (4, 0, 0)), box("Torn", (.0004, .05, .012), (w / 2 + .0028, .118, .064), "cover_red", 0, (4, 0, 0))]
    groups["Books"] = parts

    # An archive box with a lift-off lid and hand holes.
    w, d, h = .25, .36, .22
    body = carton(w - .012, d - .012, h - .004, .001)
    body.data.materials[0] = material("board_white")
    parts = [body]
    lid = carton(w, d, .05, .0006)
    lid.data.materials[0] = material("board_white")
    lid.location.z = h - .05
    parts.append(lid)
    for side in (-1, 1):
        hole = [[(x_, side * (d / 2 - .006 + out), .118 + z_) for x_, z_ in ring(.085, .026, .013, 6)] for out in (0, .0012)]
        parts.append(loft("Hold", hole, "void"))
    out = -(w / 2 - .006) - .0014
    parts += [box("Panel", (.0004, .2, .088), (out, 0, .088), "cover_navy", 0), box("Sheet", (.0004, .196, .084), (out - .0003, 0, .088), "board_white", 0),
              text("Head", "STORAGE BOX", .0135, (out - .0007, .092, .119), west, "cover_navy", "LEFT", 4),
              text("Field", "CONTENTS", .0062, (out - .0007, .092, .1), west, "cover_navy", "LEFT", 3),
              text("Field", "YEAR", .0062, (out - .0007, .092, .071), west, "cover_navy", "LEFT", 3)]
    for z in (.079, .054):
        parts.append(box("Rule", (.0003, .184, .0006), (out - .0006, 0, z), "cover_navy", 0))
    parts += scrawl("LETTERS", .021, (out - .0008, -.02, .091), west, "ink", 11)
    parts += scrawl("1996 - 2001", .018, (out - .0008, -.02, .0645), west, "ink", 12)
    groups["Archive"] = parts
    for group, members in groups.items():
        for obj in members:
            obj["group"] = group


def window():
    """The north wall fittings. Origin on the floor under the window centre, at the wall face."""
    y, low, high = 0.17, 0.95, 2.05
    for name, size, x, z in (("Left", (0.055, 0.07, 1.1), -0.5725, 1.5), ("Right", (0.055, 0.07, 1.1), 0.5725, 1.5),
                             ("Bottom", (1.2, 0.07, 0.055), 0, low + 0.0275), ("Top", (1.2, 0.07, 0.055), 0, high - 0.0275),
                             ("Mullion", (0.06, 0.07, 1.0), 0, 1.5)):
        box("Frame" + name, size, (x, y, z), "gloss", 0.004, segments=3)
    for side in (-1, 1):
        cx = side * 0.2875
        for name, size, dx, dz in (("A", (0.042, 0.045, 0.98), -0.234, 0), ("B", (0.042, 0.045, 0.98), 0.234, 0),
                                   ("C", (0.43, 0.045, 0.042), 0, -0.469), ("D", (0.43, 0.045, 0.042), 0, 0.469)):
            box(f"Sash{name}{side}", size, (cx + dx, y - 0.018, 1.5 + dz), "gloss", 0.005, segments=3)
        box(f"Glass{side}", (0.43, 0.004, 0.9), (cx, y - 0.01, 1.5), "glass", 0)
        box(f"Stay{side}", (0.2, 0.008, 0.012), (cx, y - 0.05, low + 0.072), "metal", 0.003)
        box(f"Catch{side}", (0.018, 0.016, 0.09), (cx + side * 0.234, y - 0.049, 1.45), "metal", 0.005, segments=3)
    box("Sill", (1.28, 0.2, 0.03), (0, 0.082, low + 0.003), "gloss", 0.01, segments=4)
    tube("Rail", [(-0.98, -0.07, 2.17), (0, -0.07, 2.17), (0.98, -0.07, 2.17)], 0.011, "metal", 16)
    for side in (-1, 1):
        lathe(f"Finial{side}", [(0.006, 0), (0.014, 0.006), (0.019, 0.02), (0.014, 0.034), (0.003, 0.04)], "metal", (side * 0.975, -0.07, 2.17), (0, side * 90, 0), 24)
        box(f"Bracket{side}", (0.018, 0.075, 0.03), (side * 0.95, -0.035, 2.17), "metal", 0.004)
        random.seed(side + 5)
        across, down = 110, 44
        shift = [random.uniform(-0.5, 0.5) for _ in range(5)]
        grid = []
        for j in range(down + 1):
            t = j / down
            row = []
            for i in range(across + 1):
                s = i / across
                fold = 0.034 * (0.55 + 0.45 * t) * math.sin(TAU * 6.5 * s + shift[0] + 0.5 * math.sin(3 * t + shift[1]) + 0.8 * math.sin(TAU * s * 1.3 + shift[2]))
                fold += 0.009 * math.sin(TAU * 15 * s + shift[3] + 2 * t) * t
                hem = 0.006 * math.sin(TAU * 2.2 * s + shift[4]) * t
                row.append((side * (0.93 - s * (0.36 + 0.035 * t * t)), -0.08 + fold * 0.75, 2.165 - t * 1.43 + hem))
            grid.append(row)
        curtain = sheet(f"Curtain{side}", grid, "curtain", lambda i, j: (i / across * 0.85, -j / down * 1.43))
        curtain.modifiers.new("Thick", "SOLIDIFY").thickness = 0.002
        curtain["part"] = True
    # Panel radiator with pressed flutes.
    count, steps = 30, 12
    def press(i):
        """Flat ridges with a rounded channel between them, as rolled from sheet steel."""
        t = min(1, max(0, (abs((i % steps) / steps - 0.5) * 2 - 0.45) / 0.4))
        return 0.009 * (1 - t * t * (3 - 2 * t))
    grid = [[((i / (count * steps) - 0.5), -0.098 + flute * press(i), z) for i in range(count * steps + 1)]
            for z, flute in ((0.13, 0), (0.158, 0), (0.164, 0.15), (0.172, 0.6), (0.184, 1), (0.6, 1), (0.612, 0.6), (0.62, 0.15), (0.626, 0), (0.655, 0))]
    sheet("RadiatorFace", grid, "gloss", lambda i, j: (i, j), 70)
    box("RadiatorBody", (1.0, 0.055, 0.525), (0, -0.0605, 0.3925), "gloss", 0.006, segments=3)
    for i in range(48):
        box(f"RadiatorSlot{i}", (0.011, 0.036, 0.002), ((i - 23.5) * 0.02, -0.06, 0.655), "void", 0)
    for side in (-1, 1):
        tube(f"Pipe{side}", [(side * 0.5, -0.06, 0.16), (side * 0.545, -0.06, 0.16), (side * 0.552, -0.06, 0.14), (side * 0.552, -0.06, 0.0)], 0.0075, "gloss", 12)
    lathe("Valve", [(0.012, 0), (0.017, 0.006), (0.018, 0.04), (0.015, 0.05), (0.012, 0.052)], "gloss", (0.552, -0.06, 0.13), steps=24)
    lathe("Thermostat", [(0.013, 0.05), (0.021, 0.054), (0.021, 0.09), (0.018, 0.098), (0.004, 0.1)], "gloss", (0.552, -0.06, 0.13), steps=32)
    for i in range(16):
        a = TAU * i / 16
        box("Rib", (0.003, 0.0025, 0.03), (0.552 + 0.021 * math.cos(a), -0.06 + 0.021 * math.sin(a), 0.202), "gloss", 0.0008, (0, 0, math.degrees(a) + 90))
    lathe("Collar", [(0.0105, 0.04), (0.0115, 0.042), (0.0115, 0.05), (0.0105, 0.052)], "metal", (0.552, -0.06, 0.08), steps=24)


def trim():
    """Skirting for the whole room. Origin at the floor centre."""
    profile = [(0, 0), (0.016, 0), (0.016, 0.09), (0.013, 0.1), (0.008, 0.106), (0.007, 0.114), (0.003, 0.119), (0, 0.12)]
    runs = [((-1.5, 2), (1.5, 2)), ((1.5, 2), (1.5, -2)), ((0.41, -2), (-1.5, -2)), ((-1.5, -2), (-1.5, 2)), ((1.5, -2), (1.29, -2))]
    for index, (a, b) in enumerate(runs):
        a, b = Vector((*a, 0)), Vector((*b, 0))
        inward = (b - a).cross(Vector((0, 0, 1))).normalized()
        loft(f"Skirting{index}", [[p + inward * out + Vector((0, 0, z)) for out, z in profile] for p in (a, b)], "gloss", smooth=30)


def street():
    """Semi-detached houses opposite. Origin at the far pavement, ground level, front towards -Y."""
    random.seed(2002)
    box("Pavement", (70, 2.0, 0.12), (0, -1.6, 0.0), "paving", 0)
    box("Kerb", (70, 0.15, 0.14), (0, -2.65, 0.0), "concrete", 0.02)
    box("Road", (70, 5.6, 0.05), (0, -5.5, -0.02), "asphalt", 0)
    box("Near", (70, 9, 0.06), (0, -12.8, 0.0), "lawn", 0)
    box("Gardens", (70, 30, 0.06), (0, 14.4, 0.0), "lawn", 0)
    lit = [1, 0, 1, 1, 0, 1, 0, 0, 1, 1, 0, 1, 0, 1, 0, 0, 1, 0, 1, 0, 1, 1, 0, 0]
    for n in range(6):
        cx = (n - 2.5) * 11.5 + random.uniform(-0.3, 0.3)
        box(f"House{n}", (9.4, 7, 5.1), (cx, 8.5, 2.55), "brick", 0)
        corners = ((-1, -1), (1, -1), (1, 1), (-1, 1))
        loft(f"Roof{n}", [[(cx + x * 4.95, 8.5 + y * 3.95, 5.05) for x, y in corners],
                          [(cx + x * 3.0, 8.5 + y * 0.05, 7.6) for x, y in corners]], "roof", smooth=10)
        box(f"Gutter{n}", (9.9, 0.12, 0.12), (cx, 4.52, 5.02), "gloss_dark", 0.02)
        box(f"Chimney{n}", (0.9, 0.6, 1.5), (cx, 8.5, 7.9), "brick", 0)
        for k in (-0.2, 0.2):
            lathe(f"Pot{n}{k}", [(0.1, 0), (0.12, 0.35)], "brick", (cx + k, 8.5, 8.64), steps=12)
        for side in (-1, 1):
            door = cx + side * 1.0
            box(f"Door{n}{side}", (0.9, 0.08, 2.05), (door, 4.98, 1.1), "door_paint", 0.01)
            box(f"Porch{n}{side}", (1.4, 0.8, 0.12), (door, 4.62, 2.4), "gloss_dark", 0.02)
            for k, (x, z, w, h) in enumerate(((3.0, 1.45, 2.0, 1.45), (3.0, 3.85, 1.8, 1.25), (1.0, 3.95, 0.9, 1.0))):
                on = lit[(n * 5 + k * 3 + (side > 0) * 7) % len(lit)]
                px = cx + side * x
                glass = "window_lit" if on and k < 2 else ("window_dim" if on else "window_dark")
                box(f"Pane{n}{side}{k}", (w, 0.04, h), (px, 5.0, z), glass, 0)
                if on:
                    for edge in (-1, 1):
                        box(f"Drape{n}{side}{k}{edge}", (w * 0.2, 0.05, h), (px + edge * w * 0.4, 4.99, z), "window_dim", 0)
                for name, size, dx, dz in (("l", (0.08, 0.1, h + 0.08), -w / 2, 0), ("r", (0.08, 0.1, h + 0.08), w / 2, 0), ("t", (w, 0.1, 0.08), 0, h / 2),
                                           ("b", (w + 0.2, 0.18, 0.08), 0, -h / 2), ("m", (0.06, 0.09, h), w / 6, 0), ("h", (w / 3, 0.09, 0.06), w / 3, h * 0.2)):
                    box(f"Bar{n}{side}{k}{name}", size, (px + dx, 4.95, z + dz), "gloss_dark", 0)
        for side in (-1, 1):
            x = cx + side * 3.0
            height = random.uniform(0.75, 1.15)
            # The dark inside of a hedge. foliage.py makes the leaves and corner.tscn places them.
            loft(f"Hedge{n}{side}", [lying(2.7, 0.7, 0.2, z * height, 0.15, x) for z in (0, 0.5, 0.95, 1.05)], "hedge")
            box(f"Wall{n}{side}", (2.9, 0.2, 0.55), (x, -0.45, 0.27), "brick", 0)
            box(f"Coping{n}{side}", (3.0, 0.28, 0.06), (x, -0.45, 0.57), "concrete", 0.01)
            box(f"Path{n}{side}", (0.95, 5.4, 0.03), (cx + side, 2.1, 0.035), "paving", 0)
            if random.random() < 0.6:
                bx = cx + side * 1.85
                box(f"Bin{n}{side}", (0.55, 0.6, 0.95), (bx, 4.4, 0.52), "door_paint", 0.04)
                box(f"Lid{n}{side}", (0.6, 0.68, 0.07), (bx, 4.38, 1.03), "rubber", 0.03)
        if n % 2 == 0:
            tube(f"Mast{n}", [(cx - 0.3, 8.5, 8.6), (cx - 0.3, 8.5, 10.1)], 0.025, "gloss_dark", 6, False)
            tube(f"Boom{n}", [(cx - 0.95, 8.2, 10.0), (cx + 0.35, 8.8, 10.0)], 0.02, "gloss_dark", 6, False)
            for k in range(6):
                ax, ay = cx - 0.85 + k * 0.2, 8.25 + k * 0.092
                tube(f"Rod{n}{k}", [(ax - 0.1, ay + 0.22, 10.0), (ax + 0.1, ay - 0.22, 10.0)], 0.014, "gloss_dark", 5, False)
    for x in (-9.5, 1.92, 20):
        lathe(f"Post{x}", [(0.09, 0), (0.09, 1.1), (0.05, 1.2), (0.045, 5.2)], "gloss_dark", (x, -2.3, 0), steps=14)
        tube(f"Arm{x}", [(x, -2.3, 5.15), (x, -2.4, 5.5), (x, -2.8, 5.65), (x, -3.2, 5.66)], 0.035, "gloss_dark", 8)
        box(f"Head{x}", (0.22, 0.6, 0.12), (x, -3.4, 5.68), "gloss_dark", 0.04)
        box(f"Bulb{x}", (0.16, 0.45, 0.05), (x, -3.42, 5.6), "sodium", 0.02)
    poles = (-24, 6.6, 37)
    for x in poles:
        lathe(f"Pole{x}", [(0.14, 0), (0.1, 7.4)], "bark", (x, -0.9, 0), steps=12)
        box(f"Crossbar{x}", (0.1, 1.2, 0.1), (x, -0.9, 7.1), "bark", 0)
    for a, b in zip(poles, poles[1:]):
        for y in (-1.4, -0.4):
            wire = [(a + (b - a) * i / 20, y, 7.2 - 2.4 * (i / 20) * (1 - i / 20)) for i in range(21)]
            tube("Wire", wire, 0.016, "cable", 5, False)


def calendar():
    import calendar as dates
    box("Board", (.32, .006, .448), (0, 0, .224), "paper")
    box("Band", (.32, .001, .071), (0, -.0035, .409), "cover_navy")
    text("Year", "2002", .057, (-.143, -.0045, .409), FRONT, "paper", "LEFT")
    text("YearTitle", "YEAR PLANNER", .014, (.074, -.0045, .394), FRONT, "paper")
    for m in range(12):
        x, z = -.103 + .103*(m%3), .35 - .088*(m//3)
        text("Month", dates.month_name[m+1].upper(), .011, (x, -.0036, z), FRONT, "ink_red")
        text("Week", "M   T   W   T   F   S   S", .008, (x, -.0036, z-.012), FRONT, "ink")
        for i, row in enumerate(dates.monthcalendar(2002, m+1)):
            line = "  ".join("%2d" % d if d else "   " for d in row)
            text("Dates", line, .008, (x, -.0036, z-.023-i*.010), FRONT, "ink")
    for i in range(27):
        x = (i-13)*.011
        tube("Bind", [(x, .004, .44), (x, 0, .452), (x, -.006, .44)], .0008, "metal", 5)


def floppy():
    box("Shell", (.09,.094,.0035), (0,0,.00175), "rubber", .001)
    box("Shutter", (.047,.026,.004), (.005,.034,.002), "metal", .0007)
    box("Slit", (.012,.021,.0004), (.018,.034,.0042), "void", 0)
    box("Label", (.071,.043,.0004), (0,-.018,.0037), "paper", .0002)
    box("Stripe", (.071,.007,.0004), (0,-.001,.004), "ink_red", 0)
    for i in range(3):
        box("Rule", (.063,.0004,.0003), (0,-.014-i*.009,.004), "ink_grey", 0)
    text("Caption", "BACKUP   02", .007, (0,-.011,.0044), (0,0,3), "sticker")
    text("HD", "HD", .006, (-.033,.033,.0037), (0,0,0), "gloss_dark")


def disc():
    lathe("Disc", [(.0075,.0002),(.06,.0002),(.06,.0015),(.0075,.0015),(.0075,.0002)],
          "metal", steps=72, caps=(False,False))
    lathe("Label", [(.057,.00165),(.019,.00165)], "paper", steps=72, caps=(False,False))
    lathe("Band", [(.055,.0018),(.053,.0018)], "glaze_band", steps=72, caps=(False,False))
    text("Caption", "CD-R", .013, (0,.033,.0019), (0,0,0), "glaze_band")
    text("Speed", "700 MB    80 MIN", .005, (0,-.032,.0019), (0,0,0), "ink_grey")


def manual():
    box("Pages", (.174, .24, .011), (0,0,.006), "paper", .0015)
    for z in (.0005,.012):
        box("Cover", (.177,.242,.001), (0,0,z), "glaze_band", .00045)
    box("Spine", (.006,.242,.012), (-.087,0,.006), "glaze_band")
    box("Ribbon", (.157,.028,.0005), (0,.093,.0126), "ink_red", 0)
    text("Title", "PC GUIDE", .03, (0,.093,.013), (0,0,0), "paper")
    text("Subtitle", "HOME COMPUTING   /   2002", .008, (0,.065,.013), (0,0,0), "paper")
    for i in range(9):
        box("Graphic", (.054,.04,.0002), (math.sin(i*.45)*.026,-.045+i*.008,.0127+i*.00024),
            "glaze" if i%2 else "sticker", 0, (0,0,i*7))
    text("Feature", "HARDWARE   +   SOFTWARE", .009, (0,-.096,.013), (0,0,0), "paper")


def directory():
    box("Book", (.13,.184,.026), (0,0,.014), "paper")
    for z in (.001,.028):
        box("Cover", (.135,.19,.002), (0,0,z), "ochre", .001)
    box("Spine", (.008,.19,.029), (-.065,0,.0145), "ochre")
    text("Title", "TELEPHONE", .014, (0,.053,.0292), (0,0,0), "ink")
    text("Subtitle", "DIRECTORY", .014, (0,.034,.0292), (0,0,0), "ink")
    text("Year", "2002", .026, (0,-.056,.0292), (0,0,0), "ink")
    for i in range(8):
        box("Tab", (.008,.018,.002), (.067,.074-i*.021,.026-i*.003), "ink_grey", .0005)


def modem():
    pad("Shell",.178,.118,.037,.011,"beige",(0,0,.002),.005)
    box("Panel",(.159,.006,.021),(0,-.058,.019),"ink")
    for i, label in enumerate(("PWR","CD","RX","TX","OH","AA")):
        x = -.023+i*.017
        lathe("LED",[(.002,0),(.002,.001)],"led_off",(x,-.061,.017),FRONT,12)["part"] = True
        text("Lamp", label,.004,(x,-.0615,.024),FRONT,"paper")
    text("Speed", "56K", .011, (-.057,-.062,.019), FRONT, "paper")
    for i in range(24):
        box("Vent",(.002,.032,.0006),(-.058+.005*i,.024,.039),"ink_grey",.0002)
    for i in (-1,1):
        tube("Cord",[(i*.035,.056,.016),(i*.035,.09,.01),(i*.043,.105,.003)],.002,"cable")


def calculator():
    pad("Case",.092,.148,.013,.008,"ink_grey",(0,0,0),.004)
    box("Bezel",(.082,.029,.004),(0,.051,.014),"rubber")
    box("LCD",(.075,.022,.002),(0,.051,.016),"lcd")
    for i, label in enumerate("789/456*123-0C=+"):
        x,y = -.03+(i%4)*.02, .016-(i//4)*.022
        mat = "ink_red" if label == "C" else ("gloss_dark" if i%4 == 3 else "key")
        pad("Button",.017,.017,.005,.003,mat,(x,y,.013),.001)
        text("Digit",label,.011,(x,y,.0183),(0,0,0),"ink")


def scrap():
    """Three sheets screwed up into balls. Creases follow the borders of random cells, at two sizes."""
    for n in range(3):
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=5, radius=1)
        for v in bm.verts:
            way = v.co.normalized()
            reach = 1.0
            for size, depth in ((1.5, .34), (3.4, .16)):
                near = noise.voronoi(way * size + Vector((n * 9.1, 4.2, 1.7)), distance_metric="DISTANCE", exponent=2.5)[0]
                reach -= depth * min(1, (near[1] - near[0]) * 1.7)
            reach += .1 * noise.noise(way * 1.3 + Vector((3.3, n * 5.7, 0)))
            v.co = way * .0365 * reach
        low = min(v.co.z for v in bm.verts)
        for v in bm.verts:
            v.co.z -= low
        project(bm)
        finish("Paper", bm, "paper", smooth=24)["group"] = f"Ball{n}"


def strip():
    pad("Body", .293,.069,.03,.008,"gloss",(0,0,0))
    for i in range(4):
        x = -.099+i*.066
        box("Socket",(.058,.054,.002),(x,-.002,.03),"gloss_dark")
        box("Face",(.056,.052,.002),(x,-.002,.031),"gloss")
        box("Earth",(.004,.008,.001),(x,.007,.032),"void",0)
        for s in (-1,1):
            box("Live",(.007,.004,.001),(x+s*.011,-.011,.032),"void",0)


def folded_note():
    # A turned corner and a few handwritten sums.
    grid = []
    for j in range(9):
        row = []
        for i in range(9):
            row.append(((i-4)*.013, (j-4)*.018, .0004+max(0,i+j-13)**2*.001))
        grid.append(row)
    sheet("Sheet", grid, "paper",lambda i,j:(i/8,j/8)).modifiers.new("Paper","SOLIDIFY").thickness = .0003
    for i in range(9):
        box("Rule",(.093,.0003,.0001),(0,.044-i*.012,.0006),"gloss_dark",0)
    for i,line in enumerate(["   12.50", "+   6.75", "   19.25"]):
        text("Sums",line,.011,(-.012,.046-i*.012,.0008),(0,0,3),"sticker")
    tube("Underline",[(-.034,.027,.001),(.005,.03,.001),(.015,.029,.001)],.0004,"sticker",5)


def band():
    path = [(.025*math.cos(a), .013*math.sin(a)+.003*math.sin(2*a), .0009)
            for a in [TAU*i/48 for i in range(49)]]
    tube("Elastic",path,.00085,"ochre",7,False)


def address_book():
    pad("Pages", .086,.128,.012,.004,"paper",(0,0,.002))
    for z in (0,.014):
        pad("Cover", .092,.132,.002,.005,"door_paint",(0,0,z))
    text("Title","ADDRESSES",.011,(0,.018,.0162),(0,0,0),"ochre")
    box("Elastic",(.006,.133,.017),(.033,0,.0086),"rubber",.0004)
    for i in range(12):
        y = -.055+.01*i
        tube("Ring",[(-.041,y,.001),(-.051,y,.008),(-.041,y,.017)],.0008,"metal",6)


def paperwork():
    for i in range(3):
        box("Sheet",(.21,.297,.00045),(.001*i,0,.0003+.00051*i),"paper",.0002,(0,0,2-i))
    text("Title","WEEKLY PLANNER",.014,(-.088,.125,.00165),(0,0,0),"glaze_band","LEFT")
    for i, day in enumerate(("MON","TUE","WED","THU","FRI","SAT","SUN")):
        y = .101-i*.033
        box("Rule",(.18,.0007,.0001),(0,y,.00165),"ink_grey",0)
        text("Day",day,.007,(-.086,y-.009,.0018),(0,0,0),"ink","LEFT")
        for j in range(3):
            box("Rule",(.139,.00028,.0001),(.02,y-.009-j*.009,.00167),"gloss_dark",0)


def pinned():
    """Notes for the cork board. Origin at the centre of the board's base, on its face."""
    notes = [(-.27, .33, .105, .148, -4, "paper", ["TO DO", "PHONE BILL", "PRINTER INK", "BACK UP FILES"]),
             (-.09, .36, .076, .076, 5, "ochre", ["RETURN", "LIBRARY", "BOOKS"]),
             (.08, .30, .148, .105, 2, "paper", ["DIAL-UP", "OFF-PEAK AFTER 6 PM", "WEEKENDS ALL DAY"]),
             (.28, .35, .076, .076, -7, "ochre", ["BUY", "BLANK", "DISCS"]),
             (-.2, .147, .15, .18, -2, "paper", ["SPARE KEYS", "TOP DRAWER", "", "FUSES", "UNDER THE STAIRS"]),
             (.17, .135, .165, .17, 3, "paper", ["RECYCLING", "EVERY OTHER TUESDAY", "", "PAPER AND GLASS", "OUT BY 7 AM"])]
    for n, (x, z, w, h, tilt, mat, lines) in enumerate(notes):
        turn = Matrix.Rotation(math.radians(tilt), 3, "Y")
        centre = Vector((x, -.002 - n * .0002, z))
        # The pin holds the top. The lower corners lift away from the cork.
        grid = []
        for j in range(9):
            row = []
            for i in range(9):
                u, v = i / 8 - .5, j / 8 - .5
                lift = max(0, -v) ** 2 * (.03 + .035 * abs(u)) * (1 if (i > 4) == (n % 2 == 0) else .5)
                row.append(tuple(centre + turn @ Vector((u * w, -lift, v * h))))
            grid.append(row)
        sheet("Note", grid, mat, lambda i, j: (i / 8, j / 8)).modifiers.new("Paper", "SOLIDIFY").thickness = .0002
        for i, line in enumerate(lines):
            if not line:
                continue
            at = centre + turn @ Vector((0, -.0011, h * .27 - i * .0125))
            text("Writing", line, .0085 if i else .0105, at, (90, tilt, 0), "ink")
        pin = centre + turn @ Vector((0, -.0003, h * .43))
        lathe("Pin", [(.0048, 0), (.0046, .0016), (.0026, .0024), (.0024, .006), (.0042, .0072), (.004, .0084)],
              ("ink_red", "glaze_band", "door_paint")[n % 3], pin, FRONT, 20)


def noticeboard():
    """Cork in a wooden frame. Origin at the centre of the base, back against the wall."""
    moulding("Rail", .82, .52, [(0, 0), (0, -.018), (.003, -.021), (.023, -.021), (.027, -.018), (.027, 0)], "desk_wood")
    box("Cork", (.775, .008, .475), (0, -.008, .26), "cork", 0)


# Title, depth, height, thickness, cover, lettering, design. The sizes match the places in layout.tscn,
# first the upper row from the left, then the lower.
VOLUMES = [
    ("CROSSWORDS", .175, .218, .0217, "cover_cream", "ink", 0), ("FIRST AID", .202, .215, .0313, "cover_white", "ink_red", 1),
    ("WORLD ATLAS", .162, .268, .0395, "cover_navy", "print_gold", 2), ("HOME WIRING", .178, .237, .0275, "cover_yellow", "ink", 1),
    ("DICTIONARY", .155, .193, .0462, "cover_red", "print_gold", 2), ("GARDENING", .164, .248, .0436, "cover_green", "print_white", 3),
    ("BIRDS", .150, .269, .0383, "cover_teal", "print_white", 1), ("COOKERY", .163, .260, .0346, "cover_orange", "print_white", 3),
    ("PHOTOGRAPHY", .155, .278, .0391, "cover_black", "print_white", 0), ("CHESS", .165, .234, .0260, "cover_cream", "ink", 2),
    ("SPREADSHEETS", .189, .218, .0399, "cover_green", "print_white", 1), ("DATABASES", .208, .218, .0473, "cover_red", "print_white", 1),
    ("ROAD ATLAS", .140, .257, .0442, "cover_yellow", "ink", 3), ("TYPING", .189, .222, .0202, "cover_white", "ink", 0),
    ("NETWORKING", .190, .212, .0420, "cover_teal", "print_white", 1), ("ELECTRONICS", .196, .241, .0387, "cover_black", "cover_yellow", 3),
    ("PROGRAMMING", .182, .224, .0427, "cover_navy", "print_white", 1), ("THESAURUS", .183, .209, .0336, "cover_red", "print_gold", 2),
    ("DECORATING", .175, .204, .0500, "cover_orange", "ink", 3), ("ASTRONOMY", .181, .258, .0493, "cover_navy", "print_white", 0),
    ("HOME REPAIRS", .214, .221, .0489, "cover_cream", "ink_red", 1),
]


def volumes():
    """Titled books, each standing with its spine towards -X. Title reads downwards, as in Britain."""
    down = [math.degrees(a) for a in Matrix(((0, 0, -1), (0, -1, 0), (-1, 0, 0))).to_euler()]
    for n, (title, d, h, t, cover, ink, design) in enumerate(VOLUMES):
        hard = design in (2, 3)
        round_ = .0035 if hard else .0008
        board = .0024 if hard else .0007
        reach = .0025 if hard else 0
        front = -d / 2 + round_

        def spine(name, low, high, mat, out=0.0):
            """A strip of the spine, standing out from the cover by a hair where it is printed."""
            arc = [(front - (round_ + out) * (1 - (2 * k / 10 - 1) ** 2) - (out if out else 0), (k / 10 - .5) * t) for k in range(11)]
            back = [(front + .0016, t / 2), (front + .0016, -t / 2)]
            return loft(name, [[(x, y, z) for x, y in arc + back] for z in (low, high)], mat, smooth=50)

        parts = [spine("Spine", 0, h, cover),
                 box("Pages", (d - round_ - reach - .001, t - 2 * board, h - 2 * reach), ((round_ - reach) / 2, 0, h / 2), "pages", 0)]
        for side in (-1, 1):
            parts.append(box("Board", (d - round_, board, h), (round_ / 2, side * (t / 2 - board / 2), h / 2), cover, min(.0006, board / 3)))
        reading = h * .56
        middle = h * .56
        if design == 0:
            parts.append(spine("Foot", h * .06, h * .065, ink, .00015))
            parts.append(spine("Head", h * .935, h * .94, ink, .00015))
        elif design == 1:
            parts.append(spine("Block", h * .02, h * .16, "cover_black" if cover != "cover_black" else "cover_red", .00015))
        elif design == 2:
            for z in (.07, .085, .19, .84, .915, .93):
                parts.append(spine("Rule", h * z, h * z + .0012, ink, .00015))
            reading, middle = h * .54, h * .515
        else:
            parts.append(spine("Panel", h * .86, h * .97, "cover_cream" if cover != "cover_cream" else "cover_navy", .00015))
            reading, middle = h * .58, h * .52
        words = text("Title", title, t * (.5 if hard else .58), (-d / 2 - .0006, 0, middle), down, ink, steps=6)
        bpy.context.view_layer.update()
        long = max(v.co.x for v in words.data.vertices) - min(v.co.x for v in words.data.vertices)
        shrink = min(1, reading / long)
        words.scale = (shrink, min(1, shrink * 1.15), 1)
        parts.append(words)
        for obj in parts:
            obj["group"] = f"Volume{n:02d}"


def magazine():
    """A well-thumbed magazine. The free corner of the cover has curled."""
    w, d = .21, .285
    box("Pages", (w - .003, d - .003, .0042), (0, 0, .0024), "paper", .0006)
    grid = [[((i / 12 - .5) * w, (j / 12 - .5) * d, .0048 + max(0, i + (12 - j) - 15) ** 2 * .00022)
             for i in range(13)] for j in range(13)]
    sheet("Cover", grid, "ink_red", lambda i, j: (i / 12, j / 12)).modifiers.new("Paper", "SOLIDIFY").thickness = .0002
    box("Under", (w, d, .0003), (0, 0, .00015), "ink_red", 0)
    for y in (-.07, .07):
        box("Staple", (.0006, .012, .0005), (-w / 2 + .0004, y, .0049), "metal", 0)
    box("Photo", (.15, .118, .0002), (-.012, .005, .0051), "glaze_band", 0)
    box("Case", (.044, .07, .0002), (.028, .006, .0053), "beige", 0)
    box("Tube", (.062, .052, .0002), (-.038, .012, .0053), "beige", 0)
    box("Glass", (.048, .037, .0002), (-.038, .014, .0055), "ink", 0)
    text("Title", "COMPUTING", .034, (0, .098, .0052), (0, 0, 0), "paper")
    text("Issue", "MONTHLY   2002", .009, (0, .08, .0052), (0, 0, 0), "paper")
    for i, line in enumerate(("CHOOSING A FASTER MODEM", "BURN YOUR OWN DISCS", "20 PRINTER TIPS")):
        text("Line", line, .0085, (-.09, -.072 - i * .015, .0052), (0, 0, 0), "paper", "LEFT")


SAG = .007


def board():
    """One shelf, bowed by years of books. furnishings.gd uses the same SAG."""
    w, d, t = .86, .28, .02
    rings = []
    for i in range(25):
        x = (i / 24 - .5) * w
        drop = -SAG * (1 - (2 * x / w) ** 2)
        e = .0012
        rings.append([(x, y, z + drop) for y, z in ((-d/2, e), (-d/2 + e, 0), (d/2 - e, 0), (d/2, e),
                                                  (d/2, t - e), (d/2 - e, t), (-d/2 + e, t), (-d/2, t - e))])
    loft("Board", rings, "desk_wood", smooth=50)


def strike():
    """Keep on the door frame and paint chipped back to wood near the lock. Door space."""
    random.seed(7)
    box("Keep", (.022, .003, .075), (-.394, .0505, .945), "metal", .0008)
    box("Mouth", (.011, .001, .026), (-.392, .0523, .945), "void", 0)
    for z in (.916, .974):
        lathe("Screw", [(.0032, 0), (.002, .0008)], "ink_grey", (-.394, .052, z), (-90, 0, 0), 12)
    for x, z, size in ((-.374, .87, .006), (-.376, 1.03, .004), (-.373, .31, .005), (-.372, .12, .008), (.371, .06, .006)):
        edge = [(size * random.uniform(.45, 1) * math.cos(a), 1.7 * size * random.uniform(.5, 1) * math.sin(a))
                for a in [TAU * k / 11 for k in range(11)]]
        loft("Chip", [[(x + u, y, z + v) for u, v in edge] for y in (.0195, .0203)], "desk_wood")


def save(name):
    """Join parts into one mesh with a surface per material. Moving parts stay separate."""
    parts = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    groups = {}
    for obj in parts:
        group = obj.name if obj.get("part") else obj.get("group", "Body")
        groups.setdefault(group, []).append(obj)
    graph = bpy.context.evaluated_depsgraph_get()
    results = {}
    for group, members in groups.items():
        results[group] = []
        for obj in members:
            mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(graph))
            mesh.transform(obj.matrix_world)
            results[group].append(bpy.data.objects.new(obj.name + "_out", mesh))
    for obj in list(bpy.context.scene.objects):
        bpy.data.objects.remove(obj)
    triangles = 0
    for group, members in results.items():
        bpy.ops.object.select_all(action="DESELECT")
        for obj in members:
            bpy.context.collection.objects.link(obj)
            obj.select_set(True)
        bpy.context.view_layer.objects.active = members[0]
        if len(members) > 1:
            bpy.ops.object.join()
        members[0].name = group
        members[0].data.calc_loop_triangles()
        triangles += len(members[0].data.loop_triangles)
    target = OUT / f"{name}.glb"
    done = bpy.ops.export_scene.gltf(filepath=str(target), export_format="GLB", export_animations=False, export_apply=True)
    if "FINISHED" not in done:
        raise RuntimeError(done)
    print("MODEL", name, triangles, "triangles", target.stat().st_size // 1024, "KiB")


MODELS = {f.__name__: f for f in (monitor, tower, keyboard, mouse, mat, speaker, phone, mug, desk, drawer, filing, swivel, inkjet, waste, pendant, panel_door, lever, outlet, rocker, plug, frame, media, software, cartons, window, trim, street,
          calendar, floppy, disc, manual, directory, modem, calculator, scrap, strip, folded_note,
          band, address_book, paperwork, pinned, noticeboard, photo_frame, volumes, magazine, board, strike)}
OUT.mkdir(parents=True, exist_ok=True)
for wanted in (sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []) or MODELS:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    MODELS[wanted]()
    bpy.context.view_layer.update()
    save(wanted)
