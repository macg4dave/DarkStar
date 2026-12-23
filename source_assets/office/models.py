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
FONTS = Path("assets/office").resolve()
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


def text(name, words, size, at, turn, mat, align="CENTER", steps=2, weight=0.0, face="sans"):
    """Flat lettering. face names a font in assets/office."""
    curve = bpy.data.curves.new(name, "FONT")
    curve.font = bpy.data.fonts.load(str(next(FONTS.glob(f"font_{face}.?tf"))), check_existing=True)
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
             (0.362, 0.334, 0.018, 0.1, 0), (0.384, 0.358, 0.014, 0.076, 0), (0.386, 0.36, 0.014, 0.07, 0)]
    loft("Case", [facing(w, h, r, y, mid + z) for w, h, r, y, z in shell], "beige")
    face = [(0.392, 0.366, 0.013, 0.072, 0), (0.404, 0.378, 0.013, 0.07, 0), (0.406, 0.38, 0.013, 0.05, 0),
            (0.405, 0.379, 0.0125, 0.004, 0), (0.4035, 0.3775, 0.012, 0.0012, 0), (0.4005, 0.3745, 0.011, 0, 0),
            (0.349, 0.269, 0.016, 0, 0.022), (0.346, 0.266, 0.015, 0.002, 0.022), (0.33, 0.25, 0.014, 0.024, 0.022)]
    loft("Bezel", [facing(w, h, r, y, mid + z) for w, h, r, y, z in face], "beige", (True, False))
    # Black rubber fills the gap between the bezel and the curved glass.
    loft("Gasket", [facing(w, h, r, y, mid + 0.022) for w, h, r, y in
                    [(0.3302, 0.2502, 0.014, 0.0232), (0.327, 0.247, 0.016, 0.0245), (0.324, 0.244, 0.02, 0.046)]],
         "void", (False, False))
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
    # Rear cable bay shroud, strain-relief collar and rubber foot pads under swivel base.
    box("RearBay", (0.11, 0.014, 0.075), (0, 0.415, mid - 0.03), "beige_dark", 0.003)
    lathe("PowerBoot", [(0.007, 0), (0.0055, 0.012)], "rubber", (0.03, 0.416, 0.2), (-90, 0, 0), 14)
    for sx in (-0.085, 0.085):
        for sy in (0.085, 0.255):
            lathe("BasePad", [(0.012, 0), (0.011, 0.0025)], "rubber", (sx, sy, 0.0), (0, 0, 0), 14)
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
    text("StickerText", "1.6\nGHz", 0.0068, (-0.066, y - 0.001, 0.038), FRONT, "paper")
    for side in (-1, 1):
        box(f"Seam{side}", (0.0006, d - 0.07, 0.0012), (side * w / 2, 0.02, h - 0.013), "void", 0)
        for i in range(12):
            box(f"Air{side}{i}", (0.0008, 0.05, 0.0035), (side * w / 2, 0.12, 0.09 + i * 0.009), "void", 0)
    # Rear ATX I/O detail: PSU fan grille, IEC mains socket, expansion slot brackets and thumbscrews.
    ry = d / 2 - 0.015
    box("PsuPlate", (0.15, 0.004, 0.086), (0, ry, h - 0.055), "metal", 0.001)
    for r_ring in (0.016, 0.024, 0.032):
        lathe("FanRing", [(r_ring, 0), (r_ring, 0.002), (r_ring - 0.0016, 0.002), (r_ring - 0.0016, 0)], "metal", (-0.026, ry + 0.001, h - 0.055), (-90, 0, 0), 24)
    box("IecSocket", (0.028, 0.006, 0.02), (0.046, ry + 0.002, h - 0.068), "rubber", 0.001)
    box("IecWell", (0.022, 0.003, 0.014), (0.046, ry + 0.004, h - 0.068), "void", 0)
    box("IoShield", (0.044, 0.004, 0.158), (-0.052, ry + 0.001, 0.215), "metal", 0.001)
    for i in range(6):
        box(f"SlotBracket{i}", (0.092, 0.004, 0.014), (0.025, ry + 0.001, 0.048 + i * 0.02), "metal", 0.0006)
    for sx in (-0.086, 0.086):
        for sz in (0.05, 0.37):
            lathe("ThumbScrew", [(0.0045, 0), (0.0045, 0.005)], "metal", (sx, ry + 0.001, sz), (-90, 0, 0), 12)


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
        box(f"RiserTip{x}", (0.026, 0.008, 0.002), (x, 0.07, 0.0), "rubber", 0.0005)
        pad(f"FrontFoot{x}", 0.024, 0.012, 0.0015, 0.003, "rubber", (x, -0.068, 0.0), 0.0003)
    for i in range(3):
        lathe("CordBoot", [(0.0048 - i * 0.0004, 0), (0.0048 - i * 0.0004, 0.003)], "cable_beige", (0.05, 0.078 + i * 0.0045, 0.0125), (-90, 0, 0), 14)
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
    # Recessed left/right button seam and transverse palm-shell break line.
    box("Split", (0.001, 0.046, 0.002), (0, 0.032, 0.0297), "void", 0, (-16, 0, 0))
    box("HingeSeam", (0.056, 0.0009, 0.0018), (0, 0.008, 0.0368), "void", 0)
    # Scroll wheel well, wheel and tactile rubber tread ribs.
    box("WheelWell", (0.0088, 0.023, 0.003), (0, 0.034, 0.0278), "void", 0.0006, (-16, 0, 0))
    lathe("Wheel", [(0.0085, -0.0035), (0.0105, -0.0025), (0.0105, 0.0025), (0.0085, 0.0035)], "rubber", (0, 0.034, 0.0222), (0, 90, 0), 28)
    for i in range(12):
        a = TAU * i / 12
        box("Tread", (0.0052, 0.0011, 0.0009), (0, 0.034 + math.cos(a) * 0.0105, 0.0222 + math.sin(a) * 0.0105), "rubber", 0.0002, (math.degrees(a), 0, 0))
    # Underside ball-retainer ring and four PTFE glide skates (visible when inspected).
    lathe("BallRing", [(0.014, 0), (0.014, 0.0008), (0.0105, 0.0008), (0.0105, 0)], "beige_dark", (0, 0.006, 0.0002), (0, 0, 0), 28)
    lathe("TrackBall", [(0.009, 0), (0.0095, 0.0012), (0.001, 0.0012)], "rubber", (0, 0.006, 0.0001), (0, 0, 0), 20)
    for sx in (-0.019, 0.019):
        for sy in (-0.044, 0.044):
            pad("Skate", 0.011, 0.007, 0.0008, 0.003, "gloss_dark", (sx, sy, 0.0), 0.0002)
    # Ribbed front cord strain-relief boot.
    for i in range(4):
        lathe("Boot", [(0.0044 - i * 0.0004, 0), (0.0044 - i * 0.0004, 0.0024)], "cable_beige", (0, 0.056 + i * 0.0036, 0.0085 - i * 0.0005), (-90, 0, 0), 16)
    tube("Lead", [(0, 0.058, 0.008), (0, 0.08, 0.005), (0.01, 0.12, 0.0022), (-0.02, 0.17, 0.0022), (-0.09, 0.21, 0.0022), (-0.12, 0.28, 0.0022)], 0.0019, "cable_beige")


def mat():
    pad("Mat", 0.23, 0.195, 0.004, 0.012, "mat_cloth", (0, 0, 0), 0.0008)


def speaker():
    front = -0.05
    shape = [(0.086, 0.192, 0.004, 0.055), (0.089, 0.195, 0.005, 0.053), (0.09, 0.196, 0.005, front + 0.0165), (0.0884, 0.1944, 0.0045, front + 0.016), (0.0884, 0.1944, 0.0045, front + 0.0148),
             (0.09, 0.196, 0.005, front + 0.0143), (0.09, 0.196, 0.006, front + 0.002), (0.0874, 0.1934, 0.0055, front)]
    loft("Case", [facing(w, h, r, y, 0.098) for w, h, r, y in shape], "beige")
    # Recessed grille bezel frame and acoustic cloth (proud of bezel to avoid z-fighting).
    pad("Bezel", 0.075, 0.133, 0.003, 0.013, "beige_dark", (0, front + 0.0005, 0.119), 0.0015, FRONT)
    pad("Cloth", 0.07, 0.128, 0.004, 0.012, "grille", (0, front + 0.0008, 0.119), 0.002, FRONT)
    # Volume knob with knurled ridges, tone knob, 3.5 mm headphone jack and power LED.
    lathe("Knob", [(0.0095, 0), (0.0095, 0.007), (0.0082, 0.0085)], "beige_dark", (0.016, front, 0.03), FRONT, 28)
    for i in range(14):
        a = TAU * i / 14
        box("Knurl", (0.0009, 0.0062, 0.0009), (0.016 + math.cos(a) * 0.0096, front - 0.0036, 0.03 + math.sin(a) * 0.0096), "beige_dark", 0.0002)
    box("Pointer", (0.0012, 0.001, 0.006), (0.016, front - 0.0087, 0.0335), "ink_grey", 0)
    lathe("JackRing", [(0.0036, 0), (0.0036, 0.0012), (0.0022, 0.0012), (0.0022, 0)], "metal", (-0.004, front, 0.03), FRONT, 18)
    lathe("JackHole", [(0.002, 0), (0.002, 0.0006)], "void", (-0.004, front + 0.0002, 0.03), FRONT, 14)
    lathe("LightBezel", [(0.0032, 0), (0.0032, 0.0008), (0.002, 0.0008)], "beige_dark", (-0.022, front, 0.03), FRONT, 16)
    lathe("Light", [(0.002, 0), (0.002, 0.001), (0.0004, 0.0018)], "led_green", (-0.022, front, 0.03), FRONT, 14)
    # Four rubber isolation feet and rear cable strain-relief collar.
    for sx in (-0.031, 0.031):
        for sy in (-0.036, 0.04):
            lathe("Foot", [(0.0065, 0), (0.006, 0.0025)], "rubber", (sx, sy, 0.0), (0, 0, 0), 16)
    lathe("RearGrommet", [(0.0055, 0), (0.0048, 0.007)], "rubber", (0, 0.055, 0.025), (-90, 0, 0), 16)


def phone():
    w, d = 0.175, 0.215

    def top(y):
        return 0.03 + 0.032 * (y / d + 0.5)

    rings = [[(x, y, part * top(y)) for x, y in ring(w - 2 * inset, d - 2 * inset, 0.009)]
             for part, inset in ((0, 0.003), (0.07, 0), (0.3, 0.0004), (0.31, 0.0013), (0.325, 0.0013), (0.335, 0.0004), (0.93, 0.0016), (0.975, 0.0026), (1, 0.0052))]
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
        text(f"ExtraText{i}", label, 0.0033, (x, y - 0.0068, top(y - 0.0068) + 0.0003), (tilt, 0, 0), "paper")
    pad("Card", 0.072, 0.034, 0.0012, 0.003, "paper", (0.036, 0.07, top(0.07) - 0.0004), 0.0003, (tilt, 0, 0))
    for i in range(4):
        box(f"Line{i}", (0.064, 0.0003, 0.0002), (0.036, 0.06 + i * 0.0065, top(0.06 + i * 0.0065) + 0.0009), "ink_grey", 0, (tilt, 0, 0))
    for i in range(4):
        write(("home", "work", "doctor", "")[i], 0.0062, (0.006, 0.0785 - i * 0.0065, top(0.0785 - i * 0.0065) + 0.0011), (tilt, 0, 0), "sticker", i)
    for i in range(7):
        box("Ringer", (0.0016, 0.016, 0.0012), (0.0215 + i * 0.0048, -0.084, top(-0.084) + 0.0001), "void", 0, (tilt, 0, 0))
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
    # Footed stoneware profile with recessed unglazed-style base ring and rolled lip.
    cup = [(0.028, 0.0022), (0.0345, 0.0022), (0.0355, 0.0), (0.0378, 0.0), (0.0392, 0.0024), (0.0406, 0.007), (0.041, 0.05),
           (0.041, 0.091), (0.0404, 0.0942), (0.039, 0.095), (0.0377, 0.0942), (0.0372, 0.091), (0.037, 0.05), (0.0358, 0.011), (0.029, 0.0065)]
    lathe("Cup", cup, "glaze", steps=64, smooth=60)
    tube("Handle", [(0.0382, 0, 0.078), (0.055, 0, 0.081), (0.069, 0, 0.066), (0.068, 0, 0.044), (0.055, 0, 0.026), (0.0382, 0, 0.022)], 0.0052, "glaze", 18)
    # Flared ceramic handle-to-body fillets.
    for hz in (0.078, 0.022):
        lathe("Fillet", [(0.0074, 0), (0.0058, 0.0045)], "glaze", (0.0395, 0, hz), (0, 90, 0), 18)
    lathe("Tea", [(0.0368, 0.047), (0.034, 0.0467), (0.001, 0.0467)], "tea", steps=56, caps=(False, True))
    for start, span in [(0, 2.5), (2.7, .8), (3.8, 2.2)]:
        tube("Tide", [(.0369*math.cos(a), .0369*math.sin(a), .064+.0005*math.sin(a*8))
                      for a in [start+span*i/24 for i in range(25)]], .00042, "tea", 5, False)
    lathe("Band", [(0.04112, 0.07), (0.04112, 0.079)], "glaze_band", steps=64, caps=(False, False))


def desk():
    top, w, d = 0.73, 1.4, 0.8
    box("Top", (w, d, 0.025), (0, 0, top - 0.0125), "desktop", 0.003, segments=3)
    for name, x in (("Left", -w / 2 + 0.0125), ("Right", w / 2 - 0.0125)):
        box("Side" + name, (0.022, d - 0.05, top - 0.026), (x, 0.005, (top - 0.026) / 2), "desk_wood", 0.0015)
        # Leveling glides under each side panel.
        for gy in (-0.31, 0.32):
            lathe("Glide", [(0.011, 0), (0.010, 0.005)], "rubber", (x, gy, 0.0), (0, 0, 0), 16)
    box("Back", (w - 0.05, 0.016, 0.36), (0, d / 2 - 0.07, top - 0.21), "desk_wood", 0.0015)
    # Slotted cable grommet ring and inner brush-flap cap.
    gx, gy = 0.05, d / 2 - 0.045
    lathe("Grommet", [(0.032, 0), (0.032, 0.0015), (0.03, 0.0022), (0.024, 0.0015), (0.022, 0.0006)], "rubber", (gx, gy, top), steps=36)
    lathe("GrommetWell", [(0.022, -0.002), (0.022, 0.0005), (0.001, -0.002)], "void", (gx, gy, top), steps=24)
    box("GrommetCap", (0.041, 0.022, 0.0018), (gx, gy - 0.009, top + 0.001), "rubber", 0.0006)
    # Underside steel L-brackets connecting desktop to side panels.
    for sx in (-1, 1):
        for by in (-0.22, 0.22):
            box("BracketV", (0.003, 0.028, 0.032), (sx * (w / 2 - 0.025), by, top - 0.042), "metal", 0.0005)
            box("BracketH", (0.028, 0.028, 0.003), (sx * (w / 2 - 0.038), by, top - 0.027), "metal", 0.0005)

    box("Divider", (.018, .66, .605), (-.256, .02, .4025), "desk_wood", 0.0015)
    box("Plinth", (.41, .66, .02), (-.47, .02, .09), "desk_wood", 0.0015)
    for s in (-1,1):
        for y in (-.31,.31):
            for z in (.135,.663):
                lathe("Fastener", [(.005,0),(.004,.001)], "metal", (s*.7,y,z), (0,s*90,0), 12)
                box("Slot",(.0004,.006,.0008),(s*.7011,y,z),"ink",0)


def drawer():
    box("Front", (.401, .019, .193), (0, 0, 0), "desk_wood", .0035, segments=3)
    box("Floor", (.362, .6, .012), (0, .31, -.082), "desk_wood", .001)
    box("Rear", (.338, .012, .153), (0, .604, .0005), "desk_wood", .001)
    for s in (-1, 1):
        box("Side", (.012, .6, .153), (.175*s, .31, .0005), "desk_wood", .001)
        box("Rail", (.007, .55, .018), (.184*s, .32, -.055), "metal", .0008)
        for ry in (.11, .32, .53):
            lathe("RailScrew", [(.0026, 0), (.0022, .0012)], "metal", (.1875*s, ry, -.055), (0, s*90, 0), 10)
        lathe("Mount", [(.009, 0), (.0085, .0035), (.0065, .0055)], "metal", (.048*s, -.009, .04), FRONT, 20)
    tube("Pull", [(-.048, -.009, .04), (-.048, -.035, .04), (.048, -.035, .04),
                  (.048, -.009, .04)], .0042, "metal", 18)


def filing():
    for s in (-1, 1):
        box("Side", (.016, .44, .6), (.242*s, .01, .3), "desk_wood", .002, segments=2)
        for fy in (-.16, .18):
            lathe("Foot", [(.01, 0), (.009, .005)], "rubber", (.242*s, fy, 0.0), (0, 0, 0), 14)
            for fz in (.07, .53):
                lathe("Cam", [(.0045, 0), (.0038, .001)], "metal", (.2505*s, fy, fz), (0, s*90, 0), 12)
    box("Rear", (.468, .016, .568), (0, .222, .3), "desk_wood", .0015)
    for z in (.008, .592):
        box("Shelf", (.468, .44, .016), (0, .01, z), "desk_wood", .002, segments=2)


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
            # Dark matte thread. The pale gloss paint shone as white lines on the cloth.
            box("Stitch",(.0014,.006,.0008),(.193*side,y,.5151),"ink",.0002)
            box("BackStitch",(.0014,.001,.006),(.182*side,.1685+y*.105,.825+y),"ink",.0002)
    for obj in bpy.context.scene.objects:
        if obj.name.startswith(("Seat","Lumbar","Shell","Stitch","BackStitch","Tray","Lever","Spine","Grip")):
            obj["group"] = "Swivel"


def inkjet():
    """A 2002 desktop colour inkjet with a recessed print bay, moving carriage and exit rollers."""
    # Lower dark plinth, rubber feet and waist parting groove.
    pad("Base", .43, .32, .058, .022, "casing_dark", (0, 0, .003), .005)
    pad("Groove", .416, .282, .006, .018, "void", (0, .014, .059), .0005)
    for x in (-.17, .17):
        for y in (-.12, .12):
            lathe("Foot", [(.013, 0), (.013, .005)], "rubber", (x, y, 0), steps=20)

    # Hollow upper housing framing the open print bay (X -0.145..0.145, Y -0.118..0.088).
    box("LeftCheek", (.067, .288, .116), (-.1785, .014, .121), "casing", .007)
    box("RightCheek", (.067, .288, .116), (.1785, .014, .121), "casing", .007)
    box("BackShell", (.424, .070, .116), (0, .123, .121), "casing", .007)
    box("FrontLower", (.31, .022, .014), (0, -.122, .068), "casing", .003)
    box("FrontBrow", (.306, .024, .048), (0, -.121, .151), "casing", .005)
    # Recessed dark rim around the bay opening so the closed lid seats cleanly.
    box("BayRimLeft", (.006, .212, .008), (-.146, -.015, .175), "casing_dark", .001)
    box("BayRimRight", (.006, .212, .008), (.146, -.015, .175), "casing_dark", .001)
    box("BayRimBack", (.296, .008, .008), (0, .090, .175), "casing_dark", .001)
    box("BayRimFront", (.296, .008, .008), (0, -.114, .172), "casing_dark", .001)

    # Interior chassis deck, platen ribs, ink absorber pad and paper-feed mechanics.
    box("ChassisDeck", (.292, .208, .006), (0, -.015, .079), "lamp_metal", .001)
    box("LeftBulkhead", (.005, .206, .094), (-.144, -.015, .126), "lamp_metal", .0005)
    box("RightBulkhead", (.005, .206, .094), (.144, -.015, .126), "lamp_metal", .0005)
    box("BackBulkhead", (.290, .005, .094), (0, .086, .126), "lamp_metal", .0005)
    box("PlatenTrough", (.230, .026, .003), (0, -.018, .0825), "grille", .0005)
    for i in range(11):
        box("PlatenRib", (.004, .148, .003), (-.105 + i * .021, -.018, .083), "rubber", .0008)
    # Rear paper-entry shaft and pinch rollers.
    tube("RearShaft", [(-.142, .054, .096), (.142, .054, .096)], .0032, "metal", 12, False)
    for x in (-.092, -.032, .032, .092):
        lathe("PinchRoller", [(.0085, -.010), (.0085, .010)], "rubber", (x, .054, .096), (0, 90, 0), 20)
        box("PinchArm", (.018, .026, .009), (x, .062, .106), "casing_dark", .0015)
    # Front star-wheel exit bar inside the bay.
    tube("StarBar", [(-.138, -.088, .097), (.138, -.088, .097)], .0018, "metal", 10, False)
    for i in range(7):
        lathe("StarWheel", [(.0055, -.0012), (.0055, .0012)], "metal", (-.096 + i * .032, -.088, .097), (0, 90, 0), 16)
    # Main polished steel carriage rail, secondary guide bar, timing belt and optical encoder strip.
    tube("Rail", [(-.143, .020, .124), (.143, .020, .124)], .0045, "metal", 16, False)
    tube("UpperBar", [(-.143, .044, .148), (.143, .044, .148)], .0024, "metal", 12, False)
    for sx in (-1, 1):
        box("RailBracket", (.008, .036, .048), (sx * .140, .030, .134), "metal", .001)
    # Left idler pulley, right stepper motor & drive pulley, and toothed timing belt.
    lathe("IdlerPulley", [(.008, -.004), (.008, .004)], "metal", (-.133, .036, .134), steps=20)
    lathe("DrivePulley", [(.009, -.005), (.009, .005)], "metal", (.132, .036, .134), steps=20)
    lathe("StepperMotor", [(.016, 0), (.016, .034)], "lamp_metal", (.130, .056, .102), steps=24)
    for y in (.030, .041):
        box("TimingBelt", (.265, .0016, .005), (0, y, .134), "rubber", .0002)
    box("EncoderStrip", (.268, .0005, .0055), (0, .030, .145), "glass", 0)
    # Left-side nylon gear train and right-side capping/parking station.
    for y, z, r in ((.054, .096, .014), (.030, .102, .011), (.010, .094, .013)):
        lathe("FeedGear", [(r, -.003), (r, .003)], "paper", (-.139, y, z), (0, 90, 0), 20)
    box("CapStation", (.034, .062, .013), (.124, -.016, .088), "casing_dark", .002)
    for dx in (-.008, .008):
        box("CapPad", (.011, .022, .004), (.124 + dx, -.016, .0955), "rubber", .0006)
    box("WiperBlade", (.002, .018, .009), (.106, -.016, .093), "rubber", .0003)
    box("InterlockSwitch", (.007, .007, .008), (.137, -.106, .169), "ink_red", .001)

    # Moving printhead carriage assembly (centred at X=0 so X moves it along the rail).
    carriage = [
        box("CarriageBody", (.084, .062, .052), (0, -.012, .124), "casing_dark", .003),
        box("CarriageBack", (.076, .022, .038), (0, .022, .132), "casing_dark", .002),
        lathe("RailBushingL", [(.008, -.010), (.008, .010)], "metal", (-.026, .020, .124), (0, 90, 0), 18),
        lathe("RailBushingR", [(.008, -.010), (.008, .010)], "metal", (.026, .020, .124), (0, 90, 0), 18),
        box("UpperShoe", (.044, .012, .010), (0, .044, .148), "lamp_metal", .0015),
        box("BeltClamp", (.014, .010, .012), (0, .033, .134), "metal", .001),
        box("NozzleShroud", (.064, .038, .010), (0, -.016, .096), "rubber", .0015),
        box("NozzlePlate", (.052, .026, .002), (0, -.016, .0905), "print_gold", .0004),
        # Black cartridge (left) and tri-colour cartridge (right).
        box("CartBlack", (.034, .048, .044), (-.019, -.014, .134), "ink", .002),
        box("CartBlackCap", (.031, .042, .004), (-.019, -.014, .157), "gloss_dark", .0008),
        box("CartColour", (.034, .048, .044), (.019, -.014, .134), "ink", .002),
        box("StripeCyan", (.009, .036, .0035), (.009, -.014, .157), "cover_teal", .0005),
        box("StripeMagenta", (.009, .036, .0035), (.019, -.014, .157), "ink_red", .0005),
        box("StripeYellow", (.009, .036, .0035), (.029, -.014, .157), "cover_yellow", .0005),
        # Pivoting cartridge retaining latches.
        box("LatchL", (.032, .046, .005), (-.019, -.016, .161), "sticker", .0012),
        box("LatchR", (.032, .046, .005), (.019, -.016, .161), "sticker", .0012),
        box("LatchTabL", (.016, .009, .007), (-.019, -.040, .159), "casing", .001),
        box("LatchTabR", (.016, .009, .007), (.019, -.040, .159), "casing", .001),
    ]
    for obj in carriage:
        obj["group"] = "Carriage"

    # Hinged top access lid with real window opening, tinted acrylic pane, side skirts and hinge arms.
    # Window cutout spans X -0.114..0.114, Y -0.092..-0.024.
    lid = [
        box("LidBack", (.312, .118, .022), (0, .035, .186), "casing", .004),
        box("LidFront", (.312, .034, .022), (0, -.109, .186), "casing", .004),
        box("LidSideL", (.042, .072, .022), (-.135, -.058, .186), "casing", .003),
        box("LidSideR", (.042, .072, .022), (.135, -.058, .186), "casing", .003),
        box("LidSkirtL", (.006, .196, .012), (-.149, -.016, .174), "casing", .001),
        box("LidSkirtR", (.006, .196, .012), (.149, -.016, .174), "casing", .001),
        box("WindowBezelT", (.236, .006, .006), (0, -.023, .195), "casing_dark", .001),
        box("WindowBezelB", (.236, .006, .006), (0, -.093, .195), "casing_dark", .001),
        box("WindowBezelL", (.006, .076, .006), (-.115, -.058, .195), "casing_dark", .001),
        box("WindowBezelR", (.006, .076, .006), (.115, -.058, .195), "casing_dark", .001),
        box("LidWindow", (.226, .068, .002), (0, -.058, .194), "glass", .0004),
        box("LidSeam", (.268, .0012, .0008), (0, -.004, .1971), "void", 0),
        text("Badge", "COLOUR INKJET", .0115, (-.130, .054, .1975), (0, 0, 0), "ink_grey", "LEFT"),
    ]
    for sx in (-1, 1):
        lid.append(box("HingeArm", (.012, .024, .014), (sx * .128, .090, .178), "casing_dark", .002))
    for i in range(5):
        lid.append(box("Grip", (.064, .0014, .0012), (0, -.116 + i * .003, .1972), "casing_dark", .0004))
    for obj in lid:
        if obj:
            obj["group"] = "Lid"

    # Front output mouth, spinning exit rollers and extendable output tray.
    box("Opening", (.267, .014, .054), (0, -.126, .099), "void")
    for x, z, w, h in ((0, .1275, .276, .004), (0, .0705, .276, .004), (-.137, .099, .004, .061), (.137, .099, .004, .061)):
        box("Lip", (w, .008, h), (x, -.131, z), "casing_dark", .0012)
    rollers = [tube("Axle", [(-.132, -.133, .094), (.132, -.133, .094)], .0022, "metal", 10, False)]
    for x in (-.09, -.03, .03, .09):
        rollers.append(lathe("Roller", [(.0078, -.011), (.0078, .011)], "rubber", (x, -.133, .094), (0, 90, 0), 20))
    for obj in rollers:
        obj["group"] = "Rollers"
    box("Tray", (.262, .112, .009), (0, -.177, .073), "casing_dark", .002)
    box("TrayExt", (.180, .054, .005), (0, -.249, .0735), "casing", .0015)
    box("PaperStop", (.072, .008, .005), (0, -.274, .076), "casing_dark", .0012)
    for i in range(7):
        box("Rib", (.0025, .100, .002), (-.105 + i * .035, -.178, .0782), "casing_dark", .0006)
    for x in (-.127, .127):
        box("Guide", (.005, .108, .008), (x, -.177, .080), "casing_dark", .0015)

    # Rear angled paper feeder with extension wing and sliding width guide (paper is loaded at runtime).
    box("Feed", (.254, .013, .185), (0, .138, .235), "casing_dark", .004, (-6, 0, 0))
    for i in range(5):
        box("FeedRib", (.003, .004, .155), (-.088 + i * .044, .131, .236), "casing_dark", .0008, (-6, 0, 0))
    box("Extension", (.156, .006, .074), (0, .124, .346), "casing_dark", .002, (-6, 0, 0))
    box("EdgeGuide", (.009, .024, .078), (.1105, .124, .222), "casing", .002, (-6, 0, 0))
    box("EdgeGuideTab", (.012, .010, .022), (.115, .115, .248), "sticker", .0015, (-6, 0, 0))

    # Right-side control panel with tactile keys, labels and LED bezels.
    pad("Panel", .038, .116, .0022, .006, "casing_dark", (.176, -.045, .1785), .0006)
    for i in range(3):
        lathe("Key", [(.0084, 0), (.0084, .0036), (.0074, .0048)], "key_dark" if i == 0 else "casing", (.175, -.08 + i * .031, .1792))
    for i, name in enumerate(("POWER", "FEED", "INK")):
        text("Label", name, .0046, (.175, -.0925 + i * .031, .1808), (0, 0, 0), "paper")

    # Side cooling louvers, parting seam and rear connectors / rating plate.
    for side in (-1, 1):
        for i in range(14):
            box("Vent", (.0014, .054, .0018), (side * .212, .05, .09 + i * .0048), "ink_grey", 0)
    box("SideSeam", (.425, .0008, .102), (0, -.06, .118), "ink_grey", 0)
    box("PowerRecess", (.034, .006, .024), (-.138, .157, .042), "void", .001)
    box("ParallelRecess", (.064, .006, .020), (.072, .157, .042), "metal", .001)
    box("RatingPlate", (.086, .0012, .042), (-.02, .1585, .102), "paper", .0004)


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
    # A 60 mm pearl bulb: a round glass end that narrows into the neck, under a screw cap.
    glass = [(.03 * math.cos(math.radians(a)), .055 + .03 * math.sin(math.radians(a)))
             for a in range(-90, 46, 5)]
    glass += [(.0135 + (.0212 - .0135) * (1 - t) ** 2, .0762 + (.105 - .0762) * t)
              for t in (i / 10 for i in range(1, 11))]
    glass[0] = (.0005, glass[0][1])
    lathe("Bulb", glass, "glaze", steps=48, smooth=60)
    thread = [(.0136 if i % 2 else .0128, .105 + i * .0021) for i in range(12)]
    lathe("Cap", [(.0128, .1045), *thread, (.0128, .1305)], "metal", steps=36, smooth=60)
    lathe("Cord", [(.003, .21), (.003, .386)], "gloss")
    # Everything below the ceiling rose swings from the top of the cord. See rooms/office/pendant.gd.
    # The glass is apart so that the light inside it can shine through: the rest casts shadows.
    for obj in bpy.context.scene.objects:
        obj["group"] = "Glass" if obj.name.startswith("Bulb") else "Hanging"
    lathe("Rose", [(.003, .384), (.042, .39), (.043, .4)], "gloss")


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
    # Recessed back cover screw and red 13A fuse carrier on the pin face (BS 1363 detail).
    lathe("CoverScrew", [(.0028, 0), (.0024, .0008)], "metal", (0, -.0245, .012), FRONT, 12)
    box("FusePlate", (.012, .0012, .006), (0, .0005, -.009), "ink_red", .0003)
    box("Earth", (.004, .02, .007), (0, .01, .009), "metal", .0005)
    for x in (-.011, .011):
        box("PinSleeve", (.0063, .009, .0043), (x, .0045, -.009), "rubber", .0003)
        box("Pin", (.006, .018, .004), (x, .009, -.009), "metal", .0005)
    for i in range(3):
        lathe("BootRib", [(.0055 - i*.0006, 0), (.0055 - i*.0006, .003)], "cable", (0, -.012, -.023 - i*.0045), (0, 0, 0), 14)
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


def seascape():
    hung(.72, .575, "print_seascape", .018, .055)


def ironing():
    """A folded ironing board standing on its feet, nose up, covered side to the front."""
    foot, length, half = .03, 1.24, .165

    def reach(z):
        """Half the width at a height above the square end."""
        if z < .03:
            return half - .03 + math.sqrt(max(0, .03 ** 2 - (.03 - z) ** 2))
        t = max(0, (z / length - .58) / .42)
        return half * (1 - t ** 1.9) ** .75

    def outline(inset, y):
        rows = [.03 * i / 5 for i in range(5)] + [.03 + (length * .995 - .03) * i / 48 for i in range(49)]
        right = [(max(.002, reach(z) - inset), y, foot + inset + z * (1 - 2 * inset / length)) for z in rows]
        return right + [(-x, y, z) for x, y, z in reversed(right)]

    loft("Cover", [outline(i, y) for i, y in
                   [(.02, .0145), (.004, .014), (0, .009), (0, -.009), (.002, -.014), (.006, -.0165), (.014, -.0175)]],
         "ironing_cloth")
    for x in (-.126, -.084, -.042, 0, .042, .084, .126):
        top = max(z for z in (length * i / 200 for i in range(200)) if reach(z) > abs(x) + .016)
        box("Stripe", (.007, .0006, top - .03), (x, -.0176, foot + .03 + (top - .03) / 2), "ironing_stripe", 0)
    loft("Pan", [outline(.022, .013), outline(.024, .019)], "gloss_dark")
    for x, low, high in ((.1, .014, 1.0), (.072, .2, 1.1)):
        for side in (-x, x):
            tube("Leg", [(side, .034, low), (side, .034, high)], .0095, "gloss", 12, False)
    for z, wide in ((.014, .13), (1.1, .075)):
        tube("Bar", [(-wide, .034, z), (wide, .034, z)], .0095, "gloss", 12, False)
        for side in (-1, 1):
            tube("Cap", [(side * (wide - .012), .034, z), (side * (wide + .014), .034, z)], .0135, "rubber", 12, False)
    tube("Pivot", [(-.105, .034, .62), (.105, .034, .62)], .004, "metal", 8, False)


DISCS = [
    ("Encyclopedia 2001", "cover_navy", "print_gold"), ("10,000 Clip Art", "cover_yellow", "ink"), ("Word Processor 5", "cover_white", "ink_red"),
    ("Street Maps", "cover_green", "print_white"), ("Typing Tutor", "cover_orange", "print_white"), ("Grand Chess", "cover_black", "print_white"),
    ("Card Games", "cover_red", "print_white"), ("PINBALL", "cover_black", "cover_yellow"), ("Rally Driving", "cover_teal", "print_white"),
    ("Flight Simulator", "cover_navy", "print_white"), ("photos 2000", "paper", "ink"), ("photos 2001 (some)", "paper", "ink"),
    ("Printer setup", "cover_white", "cover_navy"), ("Modem setup", "cover_white", "cover_green"), ("backup 1", "paper", "cover_red"),
    ("backup 2 - newer", "paper", "cover_red"), ("1500 Fonts", "cover_cream", "ink"), ("drivers", "paper", "cover_navy"),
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
        # Bought discs are printed, home-made ones written on.
        face = "hand" if cover == "paper" else ("sans_bold", "condensed", "humanist", "sans_heavy", "serif")[i % 5]
        words = text("Title", title, .0078 if cover == "paper" else .0064, (-.051 + i % 4 * .0012, -.0699, z - .0002), FRONT, ink, "LEFT", 4, face=face)
        words.scale = (min(1, .096 / width_of(words)), 1, 1)
        front = text("Front", title, .016, (0, -.012, z + .0041), (0, 0, 0), ink, steps=3, face=face)
        front.scale = (min(1, .1 / width_of(front)),) * 3
        back = text("Back", title, .008, (.051, -.04, z - .0039), (180, 0, 180), ink, "LEFT", 3, face=face)
        back.scale = (min(1, .1 / width_of(back)),) * 3
        parts.append(box("Line", (.102, .0008, .0003), (0, -.032, z - .0037), ink, 0))
        parts += [box("Line", (.05 + .045 * ((i * 5 + k * 3) % 7) / 7, .0011, .0003), (.0255 - .0225 * ((i * 5 + k * 3) % 7) / 7, -.022 + k * .0075, z - .0037),
                      "ink_grey", 0) for k in range(8)]
        for obj in parts + [words, front, back]:
            obj["group"] = f"Case{i}"


PACKS = [
    ("Home Office", "Letters, accounts and labels", "cover_navy", "cover_yellow", "print_white"),
    ("Photo Studio", "Scan, repair and print", "cover_white", "cover_red", "ink"),
    ("Learn French", "40 spoken lessons", "cover_orange", "cover_navy", "print_white"),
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
        font = ("sans_heavy", "humanist", "serif")[i]
        words = text("Spine", title, .027, (x, -d / 2 - .0005, .126), down, ink, steps=5, face=font)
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

            def say(words, size, across, z, mat, align="CENTER", limit=.165, font="sans"):
                made = text("Words", words, size, (face + side * .0009, side * across, z), turn, mat, align, 4, face=font)
                made.scale = (min(1, limit / width_of(made)), 1, 1)
                return made

            parts += [put("Top", d - .003, .034, 0, .213, accent),
                      say("2002 EDITION", .0115, -.085, .213, "ink" if accent == "cover_yellow" else "print_white", "LEFT", .09),
                      say(title, .031 if side < 0 else .018, 0, .176, ink, font=font), say(about, .0085, 0, .154, ink)]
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
                for k, line in enumerate(("You will need", "32 MB of memory", "200 MB of free disk space", "CD-ROM drive", "Sound card and speakers")):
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


def write(words, size, at, turn, mat="ink", seed=1, face="hand", align="LEFT", loose=1.0):
    """Words by hand. Every letter differs in size, slant, height and shape, and the line drifts."""
    rng = random.Random(f"{words}{seed}")
    place = Matrix.Translation(at) @ Euler([math.radians(a) for a in turn]).to_matrix().to_4x4()
    made, x, drift = [], 0.0, rng.uniform(-.025, .025) * loose
    for letter in words:
        if letter == " ":
            x += size * rng.uniform(.26, .42)
            continue
        obj = text("Pen", letter, size * (1 + rng.uniform(-.07, .07) * loose), (0, 0, 0), (0, 0, 0), mat, "LEFT", 3, size * (.004 if face == "marker" else .009), face)
        shift = Vector((rng.uniform(0, 90), rng.uniform(0, 90), 0))
        for v in obj.data.vertices:
            bend = noise.noise_vector(v.co / size * 1.6 + shift)
            v.co.x += bend.x * size * .055 * loose
            v.co.y += bend.y * size * .055 * loose
        low = min(v.co.x for v in obj.data.vertices)
        wide = max(v.co.x for v in obj.data.vertices) - low
        made.append((obj, x - low, x * drift + rng.uniform(-.035, .035) * size * loose, rng.uniform(-.06, .06) * loose))
        x += wide + size * rng.uniform(.05, .11)
    start = {"LEFT": 0, "CENTER": -x / 2, "RIGHT": -x}[align]
    for obj, left, rise, lean in made:
        obj.matrix_world = place @ Matrix.Translation((start + left, rise, 0)) @ Matrix.Rotation(lean, 4, "Z")
    return [obj for obj, *_ in made]


def scrawl(words, size, at, turn, mat="ink", seed=1):
    """Marker pen, centred."""
    return write(words, size, at, turn, mat, seed, "marker", "CENTER", 1.2)


def stroke(points, width, mat="ink"):
    """One flat pen line through points that face up."""
    rows = []
    for k, (x, y, z) in enumerate(points):
        ahead, behind = Vector(points[min(k + 1, len(points) - 1)]), Vector(points[max(k - 1, 0)])
        way = (ahead - behind).normalized()
        side = Vector((way.y, -way.x, 0)) * width / 2 * (.7 + .5 * math.sin(k * 1.9) ** 2)
        rows.append([tuple(Vector((x, y, z)) - side), tuple(Vector((x, y, z)) + side)])
    return sheet("Stroke", rows, mat, lambda i, j: (i, j))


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
                  text("Name", "Colour inkjet printer", .027, face(0, .045, .0026), turn, "cardboard_print", steps=5, face="sans_bold"),
                  text("Big", "inkjet", .07, face(left, .215), turn, "cover_navy", "LEFT", 6, face="sans_heavy"),
                  text("Small", "Prints photos and letters", .0145, face(left, .172), turn, "cover_navy", "LEFT", 4),
                  text("Small", "Contents: 1 printer, 1 mains lead, 2 cartridges", .0085, face(left, .152), turn, "cover_navy", "LEFT", 3)]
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
    parts += scrawl("Old books", .062, (w / 2 + .0034, .01, .135), east, "ink", 4)
    parts += scrawl("keep", .038, (w / 2 + .0032, -.07, .075), east, "ink", 5)
    parts += scrawl("books", .066, (.01, d / 2 + .0034, .125), north, "ink", 6)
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
              text("Head", "Storage box", .0135, (out - .0007, .092, .119), west, "cover_navy", "LEFT", 4, face="sans_bold"),
              text("Field", "CONTENTS", .0062, (out - .0007, .092, .1), west, "cover_navy", "LEFT", 3),
              text("Field", "YEAR", .0062, (out - .0007, .092, .071), west, "cover_navy", "LEFT", 3)]
    for z in (.079, .054):
        parts.append(box("Rule", (.0003, .184, .0006), (out - .0006, 0, z), "cover_navy", 0))
    parts += scrawl("Letters etc", .022, (out - .0008, -.02, .091), west, "ink", 11)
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
                             ("Mullion", (0.06, 0.07, 1.0), 0, 1.5), ("Transom", (0.53, 0.07, 0.055), -0.2875, 1.6875)):
        box("Frame" + name, size, (x, y, z), "gloss", 0.004, segments=3)

    def light(name, left, right, bottom, top, at, rail, depth=0.04):
        """A glazed sash of four rails, its glass held by beads on the room side."""
        middle, centre = (left + right) / 2, (bottom + top) / 2
        wide, tall = right - left, top - bottom
        made = [box(name + "Glass", (wide - rail, 0.004, tall - rail), (middle, at, centre), "glass", 0)]
        for side in (-1, 1):
            made.append(box(f"{name}Stile{side}", (rail, depth, tall), (middle + side * (wide - rail) / 2, at, centre), "gloss", 0.005, segments=3))
            made.append(box(f"{name}Rail{side}", (wide - 2 * rail, depth, rail), (middle, at, centre + side * (tall - rail) / 2), "gloss", 0.005, segments=3))
            made.append(box(f"{name}BeadV{side}", (0.008, 0.01, tall - 2 * rail), (middle + side * (wide / 2 - rail - 0.003), at - 0.007, centre), "gloss", 0.003))
            made.append(box(f"{name}BeadH{side}", (wide - 2 * rail, 0.01, 0.008), (middle, at - 0.007, centre + side * (tall / 2 - rail - 0.003)), "gloss", 0.003))
        return made

    # The left half never opens: one large light with a small one above, neither with a handle.
    light("Fixed", -0.545, -0.03, low + 0.055, 1.66, y - 0.01, 0.03)
    light("Top", -0.545, -0.03, 1.715, high - 0.055, y - 0.01, 0.034)
    # The right half laps the outside of the frame and turns on hinges at its outer corner.
    casement = light("Casement", 0.022, 0.553, low + 0.047, high - 0.047, 0.227, 0.046)
    casement += [box("HandlePlate", (0.018, 0.004, 0.07), (0.046, 0.205, 1.47), "metal", 0.0015),
                 lathe("HandlePost", [(0.008, 0), (0.007, 0.004), (0.006, 0.02)], "metal", (0.046, 0.204, 1.47), FRONT, 20),
                 tube("Handle", [(0.046, 0.182, 1.472), (0.047, 0.18, 1.45), (0.05, 0.177, 1.41), (0.052, 0.172, 1.375)], 0.0055, "metal", 12),
                 box("StayFoot", (0.03, 0.008, 0.02), (0.383, 0.204, 1.02), "metal", 0.002)]
    for z in (1.15, 1.85):
        casement.append(lathe(f"HingeSash{z}", [(0.006, 0), (0.006, 0.034)], "metal", (0.553, 0.247, z), steps=16))
        lathe(f"HingeFrame{z}", [(0.006, 0), (0.006, 0.034)], "metal", (0.553, 0.247, z + 0.035), steps=16)
        box(f"HingeLeaf{z}", (0.04, 0.003, 0.034), (0.574, 0.2455, z + 0.052), "metal", 0.001)
    for obj in casement:
        obj["group"] = "Casement"
    # The stay lies from the sash to a pin on the frame, and slides over the pin.
    stay = [box("StayArm", (0.3, 0.012, 0.003), (0.383 - 0.14, 0.2, 1.016), "metal", 0.001),
            lathe("StayKnob", [(0.004, 0), (0.0075, 0.004), (0.0075, 0.009), (0.003, 0.013)], "metal", (0.383 - 0.285, 0.2, 1.017), steps=20)]
    for obj in stay:
        obj["group"] = "Stay"
    lathe("StayPin", [(0.009, 0), (0.009, 0.004), (0.0035, 0.005), (0.0035, 0.018), (0.005, 0.02), (0.002, 0.022)], "metal", (0.3, 0.165, 1.004), steps=20)
    box("Sill", (1.28, 0.2, 0.03), (0, 0.082, low + 0.003), "gloss", 0.01, segments=4)
    # Outside: a deep painted concrete sill with a drip lip, and boards that line the opening.
    box("Ledge", (1.3, 0.36, 0.05), (0, 0.38, low + 0.01), "gloss_dark", 0.008, segments=3)
    box("LedgeLip", (1.3, 0.03, 0.03), (0, 0.545, low - 0.025), "gloss_dark", 0.006, segments=3)
    for side in (-1, 1):
        box(f"Reveal{side}", (0.012, 0.05, 1.1), (side * 0.606, 0.23, 1.5), "gloss", 0.002)
    box("RevealTop", (1.2, 0.05, 0.012), (0, 0.23, high + 0.002), "gloss", 0.002)
    # The curtains are cloth, made and hung on this rail by curtains.gd.
    tube("Rail", [(-0.98, -0.09, 2.17), (0, -0.09, 2.17), (0.98, -0.09, 2.17)], 0.011, "metal", 16)
    for side in (-1, 1):
        lathe(f"Finial{side}", [(0.006, 0), (0.014, 0.006), (0.019, 0.02), (0.014, 0.034), (0.003, 0.04)], "metal", (side * 0.975, -0.09, 2.17), (0, side * 90, 0), 24)
        box(f"Bracket{side}", (0.018, 0.095, 0.03), (side * 0.95, -0.045, 2.17), "metal", 0.004)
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
    stand = Matrix.Rotation(math.pi / 2, 4, "X")
    box("Board", (.32, .006, .448), (0, 0, .224), "paper")
    box("Band", (.32, .001, .071), (0, -.0035, .409), "cover_navy")
    text("Year", "2002", .05, (-.143, -.0045, .409), FRONT, "paper", "LEFT", 4, face="sans_heavy")
    text("YearTitle", "Year planner", .016, (.143, -.0045, .4), FRONT, "paper", "RIGHT", 3)

    def spot(month, day):
        first, _ = dates.monthrange(2002, month)
        column, row = (first + day - 1) % 7, (first + day - 1) // 7
        return -.145 + .103 * ((month - 1) % 3) + column * .0128, .35 - .088 * ((month - 1) // 3) - .0225 - row * .0098

    for m in range(1, 13):
        left, z = -.149 + .103 * ((m - 1) % 3), .35 - .088 * ((m - 1) // 3)
        text("Month", dates.month_name[m], .0095, (left, -.0036, z), FRONT, "cover_navy", "LEFT", face="sans_bold")
        for c, day in enumerate("MTWTFSS"):
            text("Week", day, .0052, (left + .004 + c * .0128, -.0036, z - .0115), FRONT, "ink_grey")
        for day in range(1, dates.monthrange(2002, m)[1] + 1):
            x, y = spot(m, day)
            text("Date", str(day), .0064, (x, -.0036, y), FRONT, "ink_red" if dates.weekday(2002, m, day) > 4 else "ink")
    # Days somebody has marked.
    for n, (month, day, mat) in enumerate(((2, 14, "ink_red"), (5, 3, "sticker"), (9, 14, "ink_red"), (11, 22, "ink"), (12, 25, "ink_red"))):
        x, y = spot(month, day)
        loop = [(x + (.0058 + .0007 * math.sin(a * 1.3 + n)) * math.cos(a), y + (.0049 + .0006 * math.cos(a * .9 + n)) * math.sin(a), 0)
                for a in [.4 + n + 6.9 * k / 22 for k in range(23)]]
        stroke(loop, .0008, mat).matrix_world = Matrix.Translation((0, -.0041, 0)) @ stand
    for first, last in ((10, 11), (12, 18), (19, 24)):
        (x0, y0), (x1, _) = spot(8, first), spot(8, last)
        line = [(x0 - .003 + (x1 - x0 + .006) * k / 8, y0 - .0038 + .0004 * math.sin(k * 1.7), 0) for k in range(9)]
        stroke(line, .0009, "sticker").matrix_world = Matrix.Translation((0, -.0041, 0)) @ stand
    write("away!", .0115, (.025, -.0042, .174), FRONT, "sticker", 1)
    write("MOT", .0105, (.012, -.0042, .013), FRONT, "ink", 1)
    for i in range(27):
        x = (i-13)*.011
        tube("Bind", [(x, .004, .44), (x, 0, .452), (x, -.006, .44)], .0008, "metal", 5)


def floppy():
    box("Shell", (.09,.094,.0035), (0,0,.00175), "rubber", .001)
    # Recessed sliding metal shutter, read window and write-protect / HD notches.
    box("Shutter", (.047,.026,.004), (.005,.034,.002), "metal", .0007)
    box("Slit", (.012,.021,.0004), (.018,.034,.0042), "void", 0)
    for nx in (-.037, .037):
        box("SensorHole", (.0032,.0032,.0038), (nx,-.039,.0018), "void", 0)
    box("WriteTab", (.0028,.0032,.0032), (-.037,-.037,.0018), "gloss_dark", .0002)
    # Subtle side grip ridges and underside metallic spindle hub (visible when examined).
    for sx in (-.0448, .0448):
        for i in range(4):
            box("Grip", (.0006,.0014,.0024), (sx,-.022-i*.004,.0018), "gloss_dark", .0001)
    lathe("Spindle", [(.0125,0),(.0125,.0006),(.0045,.0006)], "metal", (0,-.002,.0001), (0,0,0), 28)
    box("DrivePin", (.0036,.0036,.0005), (0,-.002,.0), "void", 0)
    box("Label", (.071,.043,.0004), (0,-.018,.0037), "paper", .0002)
    box("Stripe", (.071,.007,.0004), (0,-.001,.004), "ink_red", 0)
    for i in range(3):
        box("Rule", (.063,.0004,.0003), (0,-.014-i*.009,.004), "ink_grey", 0)
    text("Side", "DS HD  1.44 MB", .0042, (-.031,-.0005,.0043), (0,0,0), "paper", "LEFT", face="sans_bold")
    text("HD", "HD", .006, (-.033,.033,.0037), (0,0,0), "gloss_dark")


def disc():
    lathe("Disc", [(.0075,.0002),(.06,.0002),(.06,.0015),(.0075,.0015),(.0075,.0002)],
          "metal", steps=72, caps=(False,False))
    lathe("Label", [(.057,.00165),(.019,.00165)], "paper", steps=72, caps=(False,False))
    lathe("Band", [(.055,.0018),(.053,.0018)], "glaze_band", steps=72, caps=(False,False))
    text("Caption", "CD-R", .0105, (0,.043,.0019), (0,0,0), "glaze_band", steps=4, face="sans_heavy")
    text("Speed", "700 MB  80 min", .0036, (0,-.047,.0019), (0,0,0), "ink_grey")


def picture(w, h, at, left=0.0, right=1.0):
    """A printed photograph lying face up, showing the part between left and right."""
    grid = [[(at[0] + (i - .5) * w, at[1] + (j - .5) * h, at[2]) for i in (0, 1)] for j in (0, 1)]
    return sheet("Photo", grid, "print_computer", lambda i, j: (left + (right - left) * i, j))


def manual():
    box("Pages", (.174, .24, .011), (0,0,.006), "paper", .0015)
    for z in (.0005,.012):
        box("Cover", (.177,.242,.001), (0,0,z), "glaze_band", .00045)
    box("Spine", (.006,.242,.012), (-.087,0,.006), "glaze_band")
    box("Ribbon", (.157,.028,.0005), (0,.093,.0126), "ink_red", 0)
    text("Title", "PC Guide", .03, (-.074,.093,.013), (0,0,0), "paper", "LEFT", 5, face="humanist")
    text("Subtitle", "Setting up and looking after your computer", .0072, (-.076,.067,.013), (0,0,0), "paper", "LEFT")
    picture(.157, .13, (0, -.012, .0127), .28, .78)
    text("Feature", "Second edition", .008, (-.076,-.096,.013), (0,0,0), "paper", "LEFT")


def directory():
    box("Book", (.13,.184,.026), (0,0,.014), "paper")
    for z in (.001,.028):
        box("Cover", (.135,.19,.002), (0,0,z), "ochre", .001)
    box("Spine", (.008,.19,.029), (-.065,0,.0145), "ochre", .0015)
    for z in (.007, .014, .021):
        box("PageGroove", (.0008,.182,.0005), (.0652,0,z), "ink_grey", 0)
    text("Title", "Telephone\nDirectory", .0195, (-.056,.058,.0292), (0,0,0), "ink", "LEFT", 4, face="sans_bold")
    text("Area", "Local numbers A to Z", .007, (-.055,.026,.0292), (0,0,0), "ink", "LEFT", 3)
    text("Year", "2002", .03, (.056,-.07,.0292), (0,0,0), "ink", "RIGHT", 4, face="condensed")
    write("plumber 4471", .014, (-.052,-.02,.0294), (0,0,12), "sticker", 2)
    for i in range(8):
        box("Tab", (.008,.018,.002), (.067,.074-i*.021,.026-i*.003), "ink_grey", .0005)


def modem():
    pad("Shell",.178,.118,.037,.011,"beige",(0,0,.002),.005)
    box("PanelRim",(.164,.005,.025),(0,-.0575,.019),"beige_dark",.0015)
    box("Panel",(.159,.006,.021),(0,-.058,.019),"ink")
    for i, label in enumerate(("PWR","CD","RX","TX","OH","AA")):
        x = -.023+i*.017
        lathe("LED",[(.002,0),(.002,.001)],"led_off",(x,-.061,.017),FRONT,12)["part"] = True
        text("Lamp", label,.004,(x,-.0615,.024),FRONT,"paper")
    text("Speed", "56K", .011, (-.057,-.062,.019), FRONT, "paper")
    for i in range(24):
        box("Vent",(.002,.032,.0006),(-.058+.005*i,.024,.039),"ink_grey",.0002)
    # Four rubber feet and rear RS-232 serial port, RJ-11 jacks and power barrel.
    for sx in (-.068, .068):
        for sy in (-.04, .04):
            lathe("Foot", [(.007,0),(.0065,.0025)], "rubber", (sx, sy, 0.0), (0,0,0), 14)
    box("SerialPort", (.048,.006,.012), (-.024,.059,.018), "metal", .001)
    box("SerialPins", (.042,.003,.007), (-.024,.0615,.018), "void", 0)
    for jx in (.024, .042):
        box("Rj11", (.012,.005,.011), (jx,.059,.017), "rubber", .0006)
        box("Rj11Hole", (.008,.003,.008), (jx,.061,.017), "void", 0)
    lathe("DcJack", [(.0045,0),(.0045,.003),(.0025,.003)], "rubber", (.062,.059,.017), (-90,0,0), 14)
    for i in (-1,1):
        tube("Cord",[(i*.035,.056,.016),(i*.035,.09,.01),(i*.043,.105,.003)],.002,"cable")


def calculator():
    pad("Case",.092,.148,.013,.008,"ink_grey",(0,0,0),.004)
    box("Bezel",(.082,.029,.004),(0,.051,.014),"rubber",.001)
    box("LCD",(.075,.022,.002),(0,.051,.016),"lcd")
    # Solar cell strip with photovoltaic divider bars and underside battery cover + feet.
    box("Solar",(.028,.009,.0015),(.025,.031,.0135),"gloss_dark",.0003)
    for i in range(3):
        box("SolarBar",(.0006,.0085,.0005),(.018+i*.007,.031,.0144),"metal",0)
    box("BattDoor",(.046,.034,.0006),(0,-.038,.0002),"rubber",.0003)
    lathe("BattScrew",[(.002,0),(.0018,.0008)],"metal",(0,-.018,.0001),(0,0,0),10)
    for sx in (-.034, .034):
        for sy in (-.058, .058):
            lathe("Foot",[(.0045,0),(.004,.0012)],"rubber",(sx,sy,0.0),(0,0,0),12)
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
    # Moulded cord strain-relief collar, neon master indicator and rubber anti-slip pads.
    for i in range(3):
        lathe("CordCollar", [(.0062 - i*.0006, 0), (.0062 - i*.0006, .004)], "rubber", (-.148 - i*.005, 0, .014), (0, -90, 0), 16)
    pad("Neon", .008, .004, .0015, .0008, "led_amber", (-.134, .022, .0298), .0003)
    for sx in (-.125, .125):
        for sy in (-.022, .022):
            lathe("Pad", [(.007, 0), (.0065, .0015)], "rubber", (sx, sy, 0.0), (0, 0, 0), 14)
    for i in range(4):
        x = -.099+i*.066
        box("Socket",(.058,.054,.002),(x,-.002,.03),"gloss_dark",.0008)
        box("Face",(.056,.052,.002),(x,-.002,.031),"gloss",.0006)
        box("Earth",(.004,.008,.001),(x,.007,.032),"void",0)
        for s in (-1,1):
            box("Live",(.007,.004,.001),(x+s*.011,-.011,.032),"void",0)
        # Individual red power switch rocker flush within the 0.032 m face height.
        box("SwitchWell",(.010,.014,.0012),(x+.02,.015,.0312),"gloss_dark",.0003)
        box("SwitchRocker",(.008,.012,.0014),(x+.02,.015,.0314),"ink_red",.0003,(4,0,0))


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
        write(" ".join(line.split()), .0135, (.012,.046-i*.0125,.0011), (0,0,3), "sticker", i, "hand", "RIGHT")
    tube("Underline",[(-.034,.027,.001),(.005,.03,.001),(.015,.029,.001)],.0004,"sticker",5)


def band():
    path = [(.025*math.cos(a), .013*math.sin(a)+.003*math.sin(2*a), .0009)
            for a in [TAU*i/48 for i in range(49)]]
    tube("Elastic",path,.00085,"ochre",7,False)


def address_book():
    pad("Pages", .086,.128,.012,.004,"paper",(0,0,.002))
    for z in (0,.014):
        pad("Cover", .092,.132,.002,.005,"door_paint",(0,0,z))
    box("Spine", (.005,.132,.0155), (-.044,0,.008), "door_paint", .0015)
    # Stepped A-Z index tabs along the fore-edge and subtle gold foil border.
    for i in range(6):
        box("IndexTab", (.004,.016,.0015), (.0445,.046-i*.0185,.013-i*.0018), "paper", .0003)
    box("BorderTop", (.072,.001,.0004), (0,.052,.0161), "ochre", 0)
    box("BorderBot", (.072,.001,.0004), (0,-.052,.0161), "ochre", 0)
    text("Title","Addresses",.013,(0,.018,.0162),(0,0,0),"ochre",steps=4,face="serif")
    box("Elastic",(.006,.133,.017),(.033,0,.0086),"rubber",.0004)
    for i in range(12):
        y = -.055+.01*i
        tube("Ring",[(-.041,y,.001),(-.051,y,.008),(-.041,y,.017)],.0008,"metal",6)


def paperwork():
    for i in range(3):
        box("Sheet",(.21,.297,.00045),(.001*i,0,.0003+.00051*i),"paper",.0002,(0,0,2-i))
    text("Title","Weekly planner",.0135,(-.088,.125,.00165),(0,0,0),"glaze_band","LEFT",3,face="serif")
    plans = {"MON": "boiler 8 to 12", "TUE": "bins out", "THU": "dentist 2.15", "SAT": "tip, then paint shed door"}
    for i, day in enumerate(("MON","TUE","WED","THU","FRI","SAT","SUN")):
        y = .101-i*.033
        box("Rule",(.18,.0007,.0001),(0,y,.00165),"ink_grey",0)
        text("Day",day.title(),.007,(-.086,y-.009,.0018),(0,0,0),"ink","LEFT",face="sans_bold")
        if day in plans:
            write(plans[day], .0125, (-.046,y-.0065,.0019), (0,0,0), "sticker", i, "hand" if i % 2 else "cursive")
        for j in range(3):
            box("Rule",(.139,.00028,.0001),(.02,y-.009-j*.009,.00167),"gloss_dark",0)


def leaf(name, w, h, centre, tilt, mat, flip, curl=1.0):
    """A sheet hanging from its top edge. The lower corners lift away from the cork."""
    turn = Matrix.Rotation(math.radians(tilt), 3, "Y")

    def lift(u, v):
        """How far the paper stands out at a place given as shares of its width and height."""
        return max(0, -v) ** 2 * (.03 + .035 * abs(u)) * curl * (1 if (u > 0) == flip else .5)

    grid = [[tuple(centre + turn @ Vector(((i / 8 - .5) * w, -lift(i / 8 - .5, j / 8 - .5), (j / 8 - .5) * h))) for i in range(9)] for j in range(9)]
    sheet(name, grid, mat, lambda i, j: (i / 8, j / 8)).modifiers.new("Paper", "SOLIDIFY").thickness = .0002

    def follow(parts):
        """Press flat lettering onto the bent sheet."""
        bpy.context.view_layer.update()
        back = turn.transposed()
        for obj in parts:
            into = obj.matrix_world.inverted().to_3x3()
            for v in obj.data.vertices:
                at = back @ (obj.matrix_world @ v.co - centre)
                v.co += into @ (turn @ Vector((0, -lift(at.x / w, at.z / h), 0)))
    return turn, follow


def pinned():
    """Notes for the cork board, some over others. Origin at the centre of the board's base, on its face."""
    hand, other = "hand", "cursive"
    # x, z, width, height, tilt, paper, writer, letter size, ink, lines. A leading - means crossed out.
    notes = [
        (-.285, .345, .105, .148, -5, "paper", hand, .0125, "sticker", ["To do", "-phone bill", "printer ink", "-back up files", "dentist Thurs", "new fuse"]),
        (-.165, .375, .076, .076, 7, "sticky", other, .0145, "ink", ["return", "library", "books!"]),
        (.28, .362, .076, .076, -9, "sticky", hand, .014, "ink", ["buy blank", "discs (10)"]),
        (.262, .29, .076, .076, 4, "sticky", other, .0135, "ink_red", ["birthday", "card by", "the 14th"]),
        (-.215, .15, .148, .105, 3, "paper", hand, .0115, "ink", ["spare keys in top drawer", "fuses under the stairs", "stopcock behind washer"]),
        (-.31, .105, .076, .076, -14, "sticky", hand, .0125, "sticker", ["boiler man", "8 - 12 Mon"]),
        (.232, .13, .105, .148, -3, "paper", other, .0128, "sticker", ["Bins", "Tues - black", "Fri wk 1", "   paper", "Fri wk 2", "   glass"]),
    ]

    def pin(at, colour):
        lathe("Pin", [(.0048, 0), (.0046, .0016), (.0026, .0024), (.0024, .006), (.0042, .0072), (.004, .0084)], colour, at, (90 + at.x * 30, 0, at.z * 20), 20)

    # A printed sheet with bus times, under everything else.
    centre = Vector((.055, -.0012, .262))
    turn, follow = leaf("Timetable", .19, .27, centre, 1.5, "paper", True, .6)
    printed = []

    def put(words, size, u, v, mat="ink", face="sans"):
        printed.append(text("Print", words, size, centre + turn @ Vector((u, -.0005, v)), (90, 1.5, 0), mat, "LEFT", 2, face=face))

    put("Evening and Sunday buses", .0105, -.082, .104, "cover_navy", "sans_bold")
    put("From 1 September until further notice", .0052, -.082, .093)
    for c, stop in enumerate(("Station", "Market", "School", "Hospital")):
        put(stop, .0054, -.04 + c * .032, .078, "cover_navy", "sans_bold")
    for r in range(13):
        first = 18 * 60 + 5 + r * 25
        put(("Mon-Sat", "Sunday")[r % 2], .0048, -.082, .068 - r * .0125, "ink_grey")
        for c in range(4):
            minute = first + (0, 7, 13, 21)[c]
            put("%02d%02d" % (minute // 60 % 24, minute % 60), .0056, -.04 + c * .032, .068 - r * .0125)
    follow(printed)
    pin(centre + turn @ Vector((-.004, -.0004, .127)), "ink_red")
    pin(centre + turn @ Vector((.086, -.0004, .122)), "metal")
    for n, (x, z, w, h, tilt, mat, face, size, ink, lines) in enumerate(notes):
        centre = Vector((x, -.003 - n * .0006, z))
        turn, follow = leaf("Note", w, h, centre, tilt, mat, n % 2 == 0)
        pen = []
        for i, line in enumerate(lines):
            struck = line.startswith("-")
            indent = .012 if line.startswith(" ") else 0
            line = line.lstrip("- ")
            at = centre + turn @ Vector((-w * .41 + indent, -.0006, h * .27 - i * size * 1.45))
            made = write(line, size, at, (90, tilt, 0), ink, n, face)
            bpy.context.view_layer.update()
            long = max(((o.matrix_world @ v.co - at) @ (turn @ Vector((1, 0, 0)))) for o in made for v in o.data.vertices)
            fit = min(1, (w * .86 - indent) / long)
            for o in made:
                o.matrix_world = Matrix.Translation(at) @ Matrix.Scale(fit, 4) @ Matrix.Translation(-at) @ o.matrix_world
            if struck:
                slope = random.Random(line).uniform(-.0012, .002)
                run = [((long * fit + .006) * k / 6 - .002, slope * k / 3 + .0005 * math.sin(k * 2.1), 0) for k in range(7)]
                mark = stroke(run, .0008, ink)
                mark.matrix_world = Matrix.Translation(at + Vector((0, -.0003, 0))) @ Euler([math.radians(a) for a in (90, tilt, 0)]).to_matrix().to_4x4()
                made.append(mark)
            pen += made
        follow(pen)
        pin(centre + turn @ Vector((.003 * (n % 3 - 1), -.0003, h * .42)), ("ink_red", "glaze_band", "cover_yellow", "cover_green")[n % 4])


LETTER_LINES = (
    "Thank you for your recent enquiry about your account. We have now", "looked into the points you raised and are writing to explain what",
    "will happen next.", "", "Your monthly payment will stay the same until the end of March. After", "that date it will be worked out again from the readings we hold. If",
    "you would like to send us your own reading, please use the tear-off", "slip below or telephone between 8 am and 6 pm, Monday to Friday.", "",
    "There is no need to reply to this letter if the details shown above", "are correct. Please keep it with your records.")


def letters():
    """Post and printed pages for the desk. Each group is one item, lying flat, top towards +Y."""
    parts = []

    def page(w, h, wave=.0006, folds=(), seed=0, curl=0.0):
        """Paper with creases where it was folded. Starts a new list of parts and gives a way to print on it."""
        def height(x, y):
            bend = wave * (1 + noise.noise(Vector((x * 9, y * 9, seed)))) * .5
            for at, rise in folds:
                bend += rise * max(0, 1 - abs(y - at) / (h * .17)) ** 1.6
            return .0004 + bend + curl * max(0, abs(y) / h * 2 - .55) ** 2

        grid = [[((i / 10 - .5) * w, (j / 24 - .5) * h, height((i / 10 - .5) * w, (j / 24 - .5) * h)) for i in range(11)] for j in range(25)]
        made = sheet("Page", grid, "paper", lambda i, j: (i / 10, j / 24))
        made.modifiers.new("Paper", "SOLIDIFY").thickness = .00015
        parts[:] = [made]

        def follow(objs, out=.0003):
            bpy.context.view_layer.update()
            for obj in objs:
                for v in obj.data.vertices:
                    at = obj.matrix_world @ v.co
                    v.co.z += height(at.x, at.y) + out
            parts.extend(objs)

        def put(words, size, x, y, mat="ink", align="LEFT", face="sans"):
            follow([text("Print", words, size, (x, y, 0), (0, 0, 0), mat, align, 2, face=face)])

        def bar(x, y, wide, high, mat):
            rows = [[(x + wide * i / 6, y + high * j / 8, 0) for i in range(7)] for j in range(9)]
            follow([sheet("Bar", rows, mat, lambda i, j: (i / 6, j / 8))], .0002)

        return follow, put, bar

    def keep(group):
        for obj in parts:
            obj["group"] = group

    # A telephone bill that came folded in three.
    follow, put, bar = page(.21, .297, .0006, ((.05, .0017), (-.05, .0013)), 1)
    bar(-.105, .118, .21, .0305, "cover_teal")
    put("Your telephone bill", .0125, -.09, .133, "print_white", face="sans_bold")
    put("Page 1 of 2", .0045, .09, .133, "print_white", "RIGHT")
    put("Bill date  4 November 2002", .0052, -.09, .103)
    put("Please pay by  22 November", .0052, -.09, .094, face="sans_bold")
    for k, (what, cost) in enumerate((("Line rental", "31.50"), ("Evening and weekend calls", "8.42"), ("Daytime calls", "5.17"), ("Internet calls, off-peak", "22.36"),
                                      ("Calls to mobiles", "3.08"), ("Caller display", "4.50"), ("VAT at 17.5%", "13.13"))):
        put(what, .0052, -.09, .072 - k * .0105)
        put(cost, .0052, .09, .072 - k * .0105, align="RIGHT")
        bar(-.09, .0665 - k * .0105, .18, .00025, "gloss_dark")
    put("Total to pay", .0085, -.09, -.012, face="sans_bold")
    put("\u00a388.16", .0085, .09, -.012, align="RIGHT", face="sans_bold")
    bar(-.105, -.067, .21, .0003, "ink_grey")
    put("Payment slip", .0062, -.09, -.077, "cover_teal", face="sans_bold")
    put("Do not fold, pin or staple this slip", .0042, -.09, -.087, "ink_grey")
    put("Write your telephone number on the back of your cheque", .0042, -.09, -.094, "ink_grey")
    follow(write("paid 19th", .02, (.0, -.04, 0), (0, 0, 9), "sticker", 3, "cursive"), .0006)
    keep("Bill")

    # A typed letter.
    follow, put, bar = page(.21, .297, .0008, ((.048, .0014), (-.052, .0018)), 5)
    put("Customer Services", .0085, .088, .13, "cover_maroon", "RIGHT", "serif")
    put("Our ref  4471 / 02", .0045, .088, .12, "ink_grey", "RIGHT")
    put("12 November 2002", .0052, -.085, .104, face="serif")
    put("Dear Customer", .0052, -.085, .088, face="serif")
    for k, line in enumerate(LETTER_LINES):
        if line:
            put(line, .0052, -.085, .076 - k * .0078, face="serif")
    put("Yours faithfully", .0052, -.085, -.02, face="serif")
    # A signature nobody can read.
    follow([stroke([(-.083 + k * .00085, -.036 + .0046 * math.sin(k * 1.13) * math.exp(-k * .022) + .0016 * math.sin(k * .41), 0) for k in range(52)], .0007, "sticker")], .0006)
    put("for Customer Services", .0048, -.085, -.049, face="serif")
    keep("Letter")

    # A page off the inkjet, its tail curling.
    follow, put, bar = page(.21, .297, .0005, (), 9, .012)
    put("Fixing a slow computer", .0095, -.085, .126, face="sans_bold")
    put("Printed 09/11/2002  21:47", .0042, .088, .14, "ink_grey", "RIGHT")
    for k, line in enumerate(("Close any programs you are not using.", "Empty the recycle bin.", "Check how much disk space is left. Aim for at least 200 MB.", "Remove programs you no longer need.",
                              "Run the disk checker and let it finish.", "Defragment the disk. This can take several hours.", "Restart the computer and time how long it takes.")):
        put(f"{k + 1}.", .0055, -.085, .106 - k * .0145)
        put(line, .0055, -.075, .106 - k * .0145)
    put("If it is still slow, more memory may help.", .0055, -.085, -.004)
    for k in (0, 1, 2, 4):
        y = .106 - k * .0145
        follow([stroke([(-.0975, y + .001, 0), (-.0955, y - .002, 0), (-.0935, y + .002, 0), (-.0905, y + .006, 0)], .0008, "ink_red")], .0006)
    follow(write("overnight?", .0135, (.05, .0335, 0), (0, 0, 6), "ink_red", 2), .0006)
    keep("Printout")

    # A till receipt, still curled from the roll.
    follow, put, bar = page(.058, .165, .0004, (), 4, .016)
    put("THANK YOU", .0052, 0, .069, "ink_grey", "CENTER", "sans_bold")
    for k, (what, cost) in enumerate((("BLANK DISCS X10", "7.99"), ("INK CART BLACK", "14.99"), ("AA BATTERIES 4PK", "3.49"), ("A4 PAPER 500", "3.29"), ("STICKY NOTES", "1.79"))):
        put(what, .0034, -.024, .054 - k * .0075, "ink_grey")
        put(cost, .0034, .024, .054 - k * .0075, "ink_grey", "RIGHT")
    put("TOTAL", .0052, -.024, .01, "ink_grey", face="sans_bold")
    put("31.55", .0052, .024, .01, "ink_grey", "RIGHT", "sans_bold")
    for k, (what, cost) in enumerate((("CASH", "40.00"), ("CHANGE", "8.45"))):
        put(what, .0034, -.024, -.002 - k * .0065, "ink_grey")
        put(cost, .0034, .024, -.002 - k * .0065, "ink_grey", "RIGHT")
    put("09/11/02  14:22  TILL 3", .0032, 0, -.025, "ink_grey", "CENTER")
    keep("Receipt")

    # Two envelopes with windows, the brown one torn open along the top.
    for n, (w, h, mat) in enumerate(((.22, .11, "paper"), (.229, .114, "manila"))):
        rng = random.Random(n)
        top = [h / 2 - (rng.uniform(0, .004) if n else 0) for _ in range(31)]

        def swell(y, h=h):
            return .0008 + .0014 * max(0, 1 - (2 * y / h) ** 2)

        rows = [[((k / 30 - .5) * w, -h / 2 + (top[k] + h / 2) * j / 10, 0) for k in range(31)] for j in range(11)]
        parts[:] = [sheet("Envelope", rows, mat, lambda i, j: (i / 30, j / 10))]
        for v in parts[0].data.vertices:
            v.co.z = swell(v.co.y)
        parts[0].modifiers.new("Paper", "SOLIDIFY").thickness = .0007

        def lay(x, y, wide, high, colour, out):
            made = sheet("Patch", [[(x + wide * i, y + high * j / 6, swell(y + high * j / 6) + out) for i in (0, 1)] for j in range(7)], colour, lambda i, j: (i, j / 6))
            parts.append(made)

        lay(-.09, -.035, .09, .033, "gloss", .0005)
        for k, wide in enumerate((.05, .041, .034)):
            lay(-.084, -.0115 - k * .007, wide, .0016, "ink_grey", .0007)
        lay(.062, .018, .033, .016, "ink_grey" if n else "cover_red", .0005)
        parts.append(text("Paid", "POSTAGE PAID", .0038, (.0785, .026, swell(.026) + .0009), (0, 0, 0), "paper", face="sans_bold"))
        keep(f"Post{n}")


def noticeboard():
    """Cork in a wooden frame. Origin at the centre of the base, back against the wall."""
    moulding("Rail", .82, .52, [(0, 0), (0, -.018), (.003, -.021), (.023, -.021), (.027, -.018), (.027, 0)], "desk_wood")
    box("Cork", (.775, .008, .475), (0, -.008, .26), "cork", 0)


# Title, smaller words, depth, height, thickness, cover, lettering, design, font. The sizes match the places
# in layout.tscn, first the upper row from the left, then the lower. The last four lie in a pile on the floor.
VOLUMES = [
    ("The Bedside Crossword Book", "", .175, .218, .0217, "cover_sand", "ink", 0, "serif"),
    ("First Aid at Home", "REVISED EDITION", .202, .215, .0313, "cover_white", "cover_red", 1, "sans_bold"),
    ("Atlas of the World", "", .162, .268, .0395, "cover_navy", "print_gold", 2, "serif"),
    ("WIRING A HOUSE", "", .178, .237, .0275, "cover_yellow", "ink", 0, "humanist"),
    ("English Dictionary", "FIFTH EDITION", .155, .193, .0462, "cover_maroon", "print_gold", 4, "serif"),
    ("The Small Garden", "Planning and planting", .164, .248, .0436, "cover_olive", "print_white", 3, "serif"),
    ("Birds of Field and Hedgerow", "", .150, .269, .0383, "cover_slate", "print_white", 3, "condensed"),
    ("Everyday Cooking", "300 plain recipes", .163, .260, .0346, "cover_white", "cover_brown", 3, "serif"),
    ("PHOTOGRAPHY", "A complete course", .155, .278, .0391, "cover_black", "print_white", 0, "sans"),
    ("Chess for Beginners", "", .165, .234, .0260, "cover_cream", "cover_maroon", 2, "condensed"),
    ("Spreadsheets Explained", "SECOND EDITION", .189, .218, .0399, "cover_white", "cover_green", 1, "humanist"),
    ("Working with Databases", "", .208, .218, .0473, "cover_red", "print_white", 1, "sans_bold"),
    ("ROAD ATLAS 2001", "3 MILES TO 1 INCH", .140, .257, .0442, "cover_yellow", "cover_navy", 0, "sans_heavy"),
    ("Touch Typing in Ten Hours", "", .189, .222, .0202, "cover_sand", "ink", 0, "humanist"),
    ("Home Networking", "Step by step", .190, .212, .0420, "cover_white", "cover_teal", 1, "sans_bold"),
    ("Practical Electronics", "THIRD EDITION", .196, .241, .0387, "cover_black", "cover_yellow", 1, "humanist"),
    ("Learning to Program", "With 200 worked examples", .182, .224, .0427, "cover_slate", "print_white", 1, "sans"),
    ("Thesaurus", "", .183, .209, .0336, "cover_brown", "print_gold", 4, "serif"),
    ("Painting and Decorating", "The complete manual", .175, .204, .0500, "cover_orange", "print_white", 0, "humanist"),
    ("The Night Sky", "Month by month", .181, .258, .0493, "cover_navy", "print_white", 3, "condensed"),
    ("HOUSEHOLD REPAIRS", "", .214, .221, .0489, "cover_cream", "cover_red", 1, "sans_heavy"),
    ("Upholstery", "A practical guide", .205, .276, .0210, "cover_olive", "print_white", 0, "serif"),
    ("Looking after Your Car", "PETROL MODELS 1990 TO 1998", .212, .272, .0240, "cover_white", "cover_navy", 1, "sans_bold"),
    ("Inland Waterways", "", .152, .226, .0330, "cover_teal", "print_gold", 2, "serif"),
    ("Short Walks", "", .128, .196, .0190, "cover_sand", "cover_green", 0, "condensed"),
]


def volumes():
    """Books, each standing with its spine towards -X. Titles read downwards, as in Britain."""
    down = angles((0, 0, -1), (0, -1, 0), (-1, 0, 0))
    level = angles((0, -1, 0), (0, 0, 1), (-1, 0, 0))
    for n, (title, about, d, h, t, cover, ink, design, face) in enumerate(VOLUMES):
        rng = random.Random(n * 7 + 3)
        hard = design in (2, 3, 4)
        round_ = .0035 if hard else .0008
        board = .0024 if hard else .0007
        reach = .0025 if hard else 0
        front = -d / 2 + round_

        def spine(name, low, high, mat, out=0.0):
            """A strip of the spine, standing out from the cover by a hair where it is printed."""
            arc = [(front - (round_ + out) * (1 - (2 * k / 10 - 1) ** 2) - out, (k / 10 - .5) * t) for k in range(11)]
            back = [(front + .0016, t / 2), (front + .0016, -t / 2)]
            return loft(name, [[(x, y, z) for x, y in arc + back] for z in (low, high)], mat, smooth=50)

        def say(words, size, z, room, font=face, mat=ink, turn=down, off=0.0):
            made = text("Title", words, size, (-d / 2 - .0012, off, z), turn, mat, steps=4, face=font)
            # Squeeze long titles only a little. Beyond that, set them smaller.
            fit = min(1, room / width_of(made))
            made.scale = (fit, min(1, fit * 1.12), 1)
            return made

        parts = [spine("Spine", 0, h, cover),
                 box("Pages", (d - round_ - reach - .001, t - 2 * board, h - 2 * reach), ((round_ - reach) / 2, 0, h / 2), "pages", 0)]
        for side in (-1, 1):
            parts.append(box("Board", (d - round_, board, h), (round_ / 2, side * (t / 2 - board / 2), h / 2), cover, min(.0006, board / 3)))
        low, high = .13, .93
        if design == 1:
            other = "cover_black" if cover in ("cover_yellow", "cover_red", "cover_slate") else ink
            parts.append(spine("Block", 0, h * .15, other, .0003))
            low = .18
        elif design == 2:
            for z in (.07, .085, .19, .84, .915, .93):
                parts.append(spine("Rule", h * z, h * z + .0011, ink, .0003))
            low, high = .22, .82
        elif design == 3:
            parts.append(spine("Panel", h * (.8 - .03 * (n % 3)), h * .965, "cover_sand" if cover != "cover_sand" else "cover_slate", .0003))
            high = .72
        elif design == 4:
            for z in (.05, .06, .3, .62, .9, .91):
                parts.append(spine("Rule", h * z, h * z + .001, ink, .0003))
        if design == 4:
            for k, word in enumerate(title.split()):
                parts.append(say(word, .0105, h * .8 - k * .014, t * .8, turn=level))
            if about:
                parts.append(say(about, .0036, h * .57, t * .75, "sans", turn=level))
        else:
            size = min(t * (.44 if about and t > .03 else .58), .021)
            middle = (low + high) / 2 * h + rng.uniform(-.02, .02) * h
            room = (high - low) * h * .88
            if about and t > .03:
                parts += [say(title, size, middle, room, off=-t * .13), say(about, size * .5, middle, room, "sans", off=t * .2)]
            elif about:
                parts += [say(title, size, h * .64, h * .5), say(about, size * .5, h * .27, h * .17, "sans")]
            else:
                parts.append(say(title, size, middle, room))
        # A small device where a publisher's mark goes.
        mark = cover if design == 1 and ink == other else ink
        spot = (-d / 2 - .0011, 0, h * (.075 if design in (0, 1, 3) else .13))
        across = min(.0042, t * .16)
        sides = (24, 3, 4)[n % 3]
        rim = [(math.sin(TAU * k / sides) * across, math.cos(TAU * k / sides) * across) for k in range(sides)]
        parts.append(loft("Mark", [[(x, spot[1] + u, spot[2] + v) for u, v in rim] for x in (spot[0], spot[0] + .0002)], mark))
        if not hard and n not in (1, 14):
            # Reading has cracked the spine.
            for _ in range(rng.choice((1, 2, 2, 3))):
                y = rng.uniform(-.33, .33) * t
                start, end = rng.uniform(0, .25), rng.uniform(.7, 1)
                line = []
                for k in range(15):
                    z = h * (start + (end - start) * k / 14)
                    wide = .0001 + .0002 * abs(noise.noise(Vector((n, y * 900, k * .8))))
                    mid = y + .0007 * noise.noise(Vector((n * 3, k * .5, y * 500)))
                    line.append([(-d / 2 - .0013, mid + wide, z), (-d / 2 - .0013, mid - wide, z)])
                parts.append(sheet("Crease", line, "pages", lambda i, j: (i, j)))
        for obj in parts:
            obj["group"] = f"Volume{n:02d}"


def magazine():
    """A well-thumbed magazine. The free corner of the cover has curled."""
    w, d = .21, .285
    box("Pages", (w - .003, d - .003, .0042), (0, 0, .0024), "paper", .0006)

    def lift(x, y):
        i, j = (x / w + .5) * 12, (y / d + .5) * 12
        return .0048 + max(0, i + (12 - j) - 15) ** 2 * .00022

    grid = [[((i / 12 - .5) * w, (j / 12 - .5) * d, lift((i / 12 - .5) * w, (j / 12 - .5) * d)) for i in range(13)] for j in range(13)]
    sheet("Cover", grid, "print_computer", lambda i, j: (.1 + .8 * i / 12, j / 12)).modifiers.new("Paper", "SOLIDIFY").thickness = .0002
    box("Under", (w, d, .0003), (0, 0, .00015), "ink_red", 0)
    for y in (-.07, .07):
        box("Staple", (.0006, .012, .0005), (-w / 2 + .0004, y, .0049), "metal", 0)

    def put(words, size, x, y, mat="print_white", face="sans", steps=3):
        made = text("Words", words, size, (x, y, 0), (0, 0, 0), mat, "LEFT", steps, face=face)
        bpy.context.view_layer.update()
        for v in made.data.vertices:
            at = made.matrix_world @ v.co
            v.co.z += lift(at.x, at.y) + .0004
        return made

    banner = [[((i / 24 - .5) * w, .0905 + .052 * j / 6, lift((i / 24 - .5) * w, .0905 + .052 * j / 6) + .0002) for i in range(25)] for j in range(7)]
    sheet("Head", banner, "ink_red", lambda i, j: (i / 24, j / 6))
    put("computing", .0425, -.099, .117, "print_white", "sans_heavy", 5)
    put("The magazine for home users   November 2002   \u00a33.25", .0052, -.097, .0955)
    put("Faster!", .03, -.095, -.045, "cover_yellow", "sans_heavy", 4)
    put("12 ways to speed up an old PC", .0092, -.095, -.066, "print_white", "sans_bold")
    for i, (head, rest) in enumerate((("Modems", "Is broadband worth it yet?"), ("Your own discs", "Nine writers tested"))):
        put(head, .0082, -.095, -.092 - i * .022, "cover_yellow", "sans_bold")
        put(rest, .0056, -.095, -.101 - i * .022)


SAG = .007


def board():
    """One shelf, bowed by years of books. bookshelf.gd uses the same SAG."""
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


def floor_lamp():
    """A standing lamp with a fabric shade. The push switch sits on the pole, facing the room."""
    lathe("Foot", [(.138, 0), (.14, .004), (.139, .014), (.128, .021), (.03, .026), (.016, .034)], "lamp_metal", steps=72)
    lathe("Pole", [(.0105, .03), (.0105, 1.3)], "lamp_metal", steps=24)
    for z in (.46, .9):
        lathe("Joint", [(.0105, z - .011), (.0125, z - .009), (.0125, z + .009), (.0105, z + .011)], "metal", steps=24)
    lathe("Holder", [(.011, 1.295), (.02, 1.305), (.021, 1.36), (.016, 1.366)], "gloss", steps=28)
    lathe("Bulb", [(.013, 1.364), (.016, 1.385), (.029, 1.41), (.031, 1.43), (.026, 1.45), (.012, 1.463)], "glaze", steps=32)
    lathe("Shade", [(.185, 1.315), (.187, 1.318), (.128, 1.56), (.1255, 1.56), (.1825, 1.318), (.185, 1.315)],
          "curtain", steps=96, caps=(False, False))
    for low, r, lean in ((1.3135, .1865, -.0022), (1.55, .1295, -.0022)):
        lathe("Trim", [(r, low), (r + .0022, low + .001), (r + .0022 + lean, low + .011), (r + lean, low + .012)],
              "paper", steps=96, caps=(False, False))
    # Three wires carry the shade from the holder.
    for k in range(3):
        a = TAU * k / 3 + .4
        tube("Wire", [(.019 * math.cos(a), .019 * math.sin(a), 1.35), (.09 * math.cos(a), .09 * math.sin(a), 1.352),
                      (.176 * math.cos(a), .176 * math.sin(a), 1.342)], .0014, "metal", 6)
    box("Housing", (.024, .02, .052), (0, -.014, 1.08), "gloss", .005, segments=4)
    for obj in bpy.context.scene.objects:
        if obj.name.startswith(("Holder", "Bulb", "Wire")):
            obj["group"] = "Inner"


def wipeboard():
    """A wipe-clean board with an aluminium rail and a pen tray, hung like the notice board."""
    moulding("Rail", .8, .52, [(0, 0), (0, -.013), (.002, -.016), (.015, -.016), (.018, -.013), (.018, 0)], "metal")
    box("Face", (.768, .006, .488), (0, -.006, .26), "wipe_white", 0)
    for x in (-1, 1):
        for z in (.011, .509):
            pad("Corner", .03, .03, .019, .008, "casing_dark", (x * .387, .0005, z), .003, FRONT)
    # The tray is bent from one strip, deep enough for the wiper. Its lip stops the pens rolling off.
    section = [(0, .0005), (-.066, .0005), (-.066, .009), (-.0675, .009), (-.0675, -.001), (0, -.001)]
    loft("Tray", [[(x, y, z) for y, z in section] for x in (-.28, .28)], "metal", smooth=20)
    for sx in (-.282, .282):
        box("TrayCap", (.004, .069, .011), (sx, -.034, .0045), "casing_dark", .001)


def marker():
    """A dry-wipe pen lying down, one for each colour, and a felt wiper standing on its felt."""
    for i, colour in enumerate(("ink", "cover_red", "sticker")):
        lathe("Barrel", [(.0062, -.058), (.0082, -.056), (.0082, .012)], "print_white", (0, .1 * i, .0086), (0, 90, 0), 28)["group"] = f"Marker{i}"
        lathe("Band", [(.00835, -.004), (.00835, .003)], colour, (0, .1 * i, .0086), (0, 90, 0), 28)["group"] = f"Marker{i}"
        lathe("Cap", [(.0086, .012), (.0086, .05), (.0072, .058), (.0045, .0595)], colour, (0, .1 * i, .0086), (0, 90, 0), 28)["group"] = f"Marker{i}"
        lathe("End", [(.0064, -.0615), (.0064, -.058)], colour, (0, .1 * i, .0086), (0, 90, 0), 28)["group"] = f"Marker{i}"
        box("Clip", (.03, .003, .0016), (.034, .1 * i, .0178), colour, .0006)["group"] = f"Marker{i}"
        # The same pen in use, with its cap off.
        lathe("Barrel", [(.0062, -.058), (.0082, -.056), (.0082, .012), (.0056, .015), (.0046, .023)], "print_white", (0, .1 * i, .0086), (0, 90, 0), 28)["group"] = f"Open{i}"
        lathe("Band", [(.00835, -.004), (.00835, .003)], colour, (0, .1 * i, .0086), (0, 90, 0), 28)["group"] = f"Open{i}"
        lathe("End", [(.0064, -.0615), (.0064, -.058)], colour, (0, .1 * i, .0086), (0, 90, 0), 28)["group"] = f"Open{i}"
        lathe("Nib", [(.0026, .023), (.0024, .028), (.0012, .0295)], colour, (0, .1 * i, .0086), (0, 90, 0), 20)["group"] = f"Open{i}"
    pad("Felt", .1, .042, .009, .003, "grille", (0, .3, 0), .001)["group"] = "Wiper"
    pad("Grip", .104, .046, .017, .006, "sticker", (0, .3, .009), .004)["group"] = "Wiper"
    for sy in (-.0225, .0225):
        box("FingerGroove", (.084, .002, .004), (0, .3 + sy, .018), "casing_dark", .0008)["group"] = "Wiper"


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
          band, address_book, paperwork, pinned, letters, noticeboard, photo_frame, seascape, ironing, volumes, magazine, board, strike,
          floor_lamp, wipeboard, marker)}
OUT.mkdir(parents=True, exist_ok=True)
for wanted in (sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []) or MODELS:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    MODELS[wanted]()
    bpy.context.view_layer.update()
    save(wanted)
