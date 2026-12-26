"""Puts the tracks inside an exported Android app: python3 tools/android_pack.py in.apk maps out.apk
They go in as plain files under assets/maps, which the game reads as res://maps/... (main.gd maps_dirs), with a list of the
folders, because Android can't list what's inside an app. The result still has to be aligned and signed."""
import json, os, shutil, sys, zipfile

STORE = (".jpg", ".jpeg", ".png", ".ogg", ".mp3", ".webp")   # already compressed
src, maps, out = sys.argv[1:4]
shutil.copyfile(src, out)
subs = sorted(d for d in os.listdir(maps) if os.path.isfile(os.path.join(maps, d, d + ".gltf")))
if not subs:
    sys.exit("no tracks in " + maps)
n = 0
with zipfile.ZipFile(out, "a", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
    z.writestr("assets/maps/list.json", json.dumps(subs))
    for d in subs:
        for root, _dirs, files in os.walk(os.path.join(maps, d)):
            for f in sorted(files):
                p = os.path.join(root, f)
                name = "assets/maps/" + os.path.relpath(p, maps).replace(os.sep, "/")
                z.write(p, name, zipfile.ZIP_STORED if f.lower().endswith(STORE) else zipfile.ZIP_DEFLATED)
                n += 1
size = os.path.getsize(out)
print(f"{len(subs)} tracks, {n} files, {size / 1048576:.0f} MB")
if size > 2_000_000_000:
    sys.exit("too big: Android phones refuse an app file over 2 GB")
