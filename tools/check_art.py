"""Checks the shipped textures against the ArtPack manifest (0.1.194).
Usage: python tools/check_art.py <assets.json> <Art folder> [<second Art folder to compare byte for byte>]
Every TGA in the folder that the manifest names must match its SHA-256 and size; it lists the manifest entries that
are deliberately not shipped and the files that come from earlier packs (icons, button skin, logo)."""
import hashlib, json, os, struct, sys

def sha(path):
    return hashlib.sha256(open(path, "rb").read()).hexdigest()

def main():
    manifest, folder = sys.argv[1], sys.argv[2]
    other = sys.argv[3] if len(sys.argv) > 3 else None
    assets = {os.path.basename(a.get("filename") or a["file"]): a for a in json.load(open(manifest, encoding="utf-8"))["assets"]}
    shipped = sorted(f for f in os.listdir(folder))
    bad = 0
    for name in shipped:
        path = os.path.join(folder, name)
        head = open(path, "rb").read(18)
        if not name.endswith(".tga") or head[2] != 2 or not ((head[16] == 32 and (head[17] & 15) == 8) or (head[16] == 24 and (head[17] & 15) == 0)):
            print("NOT A 24/32-BIT UNCOMPRESSED TGA:", name); bad += 1
        width, height = struct.unpack("<HH", head[12:16])
        if width & (width - 1) or height & (height - 1):
            print("NOT POWER OF TWO:", name); bad += 1
        if name in assets:
            entry = assets[name]
            if sha(path) != entry["sha256"] or [width, height] != entry.get("size_px", entry.get("texture_px", [entry.get("width"), entry.get("height")])):
                print("DIFFERS FROM MANIFEST:", name); bad += 1
        if other:
            twin = os.path.join(other, name)
            if not os.path.exists(twin) or sha(twin) != sha(path):
                print("INSTALLED COPY DIFFERS:", name); bad += 1
    if other:
        for name in os.listdir(other):
            if name not in shipped:
                print("EXTRA FILE IN INSTALLED FOLDER:", name)
    from_pack = [n for n in shipped if n in assets]
    print("shipped:", len(shipped), "from this pack:", len(from_pack), "kept from earlier packs:",
          ", ".join(n for n in shipped if n not in assets))
    print("not shipped (no target):", ", ".join(sorted(n for n in assets if n not in shipped)))
    print("size: %.1f MB" % (sum(os.path.getsize(os.path.join(folder, n)) for n in shipped) / 1048576))
    print("RESULT:", "OK" if bad == 0 else "%d PROBLEM(S)" % bad)
    return 1 if bad else 0

if __name__ == "__main__":
    sys.exit(main())
