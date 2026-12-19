"""Download the selected PlantVillage images from GitHub raw, keeping exact file names."""
import os, subprocess, sys, urllib.parse
from concurrent.futures import ThreadPoolExecutor

BASE = "https://raw.githubusercontent.com/spMohanty/PlantVillage-Dataset/master/"
root = sys.argv[1]            # data dir
out = os.path.join(root, "pvimg")
paths = [p for p in open(os.path.join(root, "subset.txt")).read().split("\n") if p.strip()]

def fetch(p):
    dst = os.path.join(out, p)
    if os.path.exists(dst) and os.path.getsize(dst) > 2000:
        return 1
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    r = subprocess.run(["curl", "-s", "--retry", "4", "--max-time", "90", "-o", dst, BASE + urllib.parse.quote(p)])
    return int(r.returncode == 0 and os.path.exists(dst) and os.path.getsize(dst) > 2000)

with ThreadPoolExecutor(24) as ex:
    ok = 0
    for i, r in enumerate(ex.map(fetch, paths), 1):
        ok += r
        if i % 1000 == 0:
            print(i, "done,", ok, "ok", flush=True)
print("finished", ok, "of", len(paths), flush=True)
