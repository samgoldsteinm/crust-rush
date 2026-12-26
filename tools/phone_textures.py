"""Phone builds only (run before Godot's import, in ios.yml and android.yml): the finished scenery's pictures (assets/hd) are kept in
the graphics chip's own packed format, with smaller copies for the distance. Unpacked, as Godot's importer leaves a picture by default,
Hawaiian Bay's alone took over 300 MB (eleven 2048 x 2048 pictures for the waterfall), and Android closed the game as soon as the
player looked at another app. Four to eight times smaller, quicker to draw, and no shimmer far away.
usage: python tools/phone_textures.py [project folder]"""
import os, struct, sys

root = sys.argv[1] if len(sys.argv) > 1 else "."
STUB = """[remap]

importer="texture"
type="CompressedTexture2D"

[deps]

source_file="res://%s"

[params]

compress/mode=2
compress/high_quality=%s
compress/lossy_quality=0.7
compress/hdr_compression=1
compress/normal_map=2
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=0
roughness/src_normal=""
process/fix_alpha_border=true
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=0
"""


def pictures_in(glb):
    """takes the pictures out of a .glb, under the names Godot would give them (it then uses these, with their settings)"""
    import json
    with open(glb, "rb") as f:
        f.read(12)
        n, _ = struct.unpack("<II", f.read(8))
        j = json.loads(f.read(n))
        f.read(8)
        data = f.read()
    base = os.path.splitext(os.path.basename(glb))[0]
    out = []
    for i, im in enumerate(j.get("images", [])):
        v = j["bufferViews"][im["bufferView"]]
        at = v.get("byteOffset", 0)
        out.append("%s_%s.%s" % (base, im.get("name") or str(i), "png" if im.get("mimeType") == "image/png" else "jpg"))
        with open(os.path.join(os.path.dirname(glb), out[-1]), "wb") as f:
            f.write(data[at:at + v["byteLength"]])
    return out


todo = []
for d, _, fs in os.walk(os.path.join(root, "assets", "hd")):
    for f in fs:
        p = os.path.join(d, f)
        if f.endswith((".jpg", ".png")) and f != "mount_h.png":      # (its heights are read back, exactly)
            todo.append(p)
        elif f.endswith(".glb"):
            todo += [os.path.join(d, q) for q in pictures_in(p)]
for p in sorted(set(todo)):
    rel = os.path.relpath(p, root).replace(os.sep, "/")
    with open(p + ".import", "w", newline="\n") as f:
        f.write(STUB % (rel, "false" if "/waterfall/" in rel else "true"))
print("%d pictures set to be packed for the phone's graphics chip" % len(set(todo)))
