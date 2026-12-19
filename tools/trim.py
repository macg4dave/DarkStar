"""Derive a smaller GLB by dropping named nodes and all but the listed animations.

python tools/trim.py IN.glb OUT.glb --drop Knife Cape --keep Idle Walking_A
"""
import argparse
import json
from pathlib import Path
import struct
import sys


def load(path):
    data = path.read_bytes()
    magic, version, size = struct.unpack_from("<III", data)
    if magic != 0x46546C67 or version != 2 or size != len(data):
        raise ValueError("expected a GLB 2 file")
    length, _ = struct.unpack_from("<II", data, 12)
    document = json.loads(data[20:20+length])
    if len(document.get("buffers", [])) != 1 or "uri" in document["buffers"][0]:
        raise ValueError("expected one embedded buffer")
    return document, data[28+length:]


def compact(document, key, used):
    """Keep used entries of a top-level list and return old to new indices."""
    remap = {old:new for new, old in enumerate(sorted(used))}
    document[key] = [document[key][old] for old in sorted(used)]
    return remap


def trim(document, binary, drop, keep):
    nodes = document["nodes"]
    missing = set(drop) - {n.get("name") for n in nodes} | set(keep) - {a["name"] for a in document["animations"]}
    if missing:
        raise ValueError(f"not found: {sorted(missing)}")
    # Dropped nodes become empty attachment points, so bone and node indices stay valid.
    for node in nodes:
        if node.get("name") in drop:
            node.pop("mesh", None)
            node.pop("skin", None)
    document["animations"] = [a for a in document["animations"] if a["name"] in keep]
    meshes = compact(document, "meshes", {n["mesh"] for n in nodes if "mesh" in n})
    for node in nodes:
        if "mesh" in node:
            node["mesh"] = meshes[node["mesh"]]
    slots = []
    for mesh in document["meshes"]:
        for part in mesh["primitives"]:
            slots += [(part["attributes"], k) for k in part["attributes"]]
            slots += [(part, "indices")] if "indices" in part else []
            if part.get("targets") or part.get("extensions"):
                raise ValueError("morph targets and compressed meshes are unsupported")
    slots += [(skin, "inverseBindMatrices") for skin in document.get("skins", []) if "inverseBindMatrices" in skin]
    slots += [(s, k) for a in document["animations"] for s in a["samplers"] for k in ("input", "output")]
    accessors = compact(document, "accessors", {owner[key] for owner, key in slots})
    for owner, key in slots:
        owner[key] = accessors[owner[key]]
    if any("sparse" in a for a in document["accessors"]):
        raise ValueError("sparse accessors are unsupported")
    holders = [x for x in document["accessors"] + document.get("images", []) if "bufferView" in x]
    views = compact(document, "bufferViews", {x["bufferView"] for x in holders})
    for holder in holders:
        holder["bufferView"] = views[holder["bufferView"]]
    out = bytearray()
    for view in document["bufferViews"]:
        start = view.get("byteOffset", 0)
        out += b"\0" * (-len(out) % 4)
        view["byteOffset"] = len(out)
        out += binary[start:start+view["byteLength"]]
    out += b"\0" * (-len(out) % 4)
    document["buffers"] = [{"byteLength":len(out)}]
    return bytes(out)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--drop", nargs="*", default=[])
    parser.add_argument("--keep", nargs="*", default=[])
    args = parser.parse_args()
    document, binary = load(args.source)
    binary = trim(document, binary, args.drop, args.keep)
    text = json.dumps(document, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    size = 28 + len(text) + len(binary)
    args.output.write_bytes(struct.pack("<III", 0x46546C67, 2, size) + struct.pack("<II", len(text), 0x4E4F534A) + text
                            + struct.pack("<II", len(binary), 0x004E4942) + binary)
    print("TRIMMED", args.output, size)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError) as error:
        sys.exit(f"Trim error: {error}")
