#!/usr/bin/env python3
# Plot one input's refined mesh from Triangle, gDP2d and our DMR side by side.

import argparse, math, sys
from pathlib import Path

import matplotlib
import matplotlib.pyplot as plt

ROOT = Path(__file__).resolve().parent.parent


def rows(path):
    for line in Path(path).read_text().splitlines():
        line = line.split("#", 1)[0].split()
        if line:
            yield line


def read_triangle(base):
    """Triangle-format .node/.ele; index base (0 or 1) taken from the first vertex id."""
    node = list(rows(f"{base}.node"))
    ids = [int(r[0]) for r in node[1:]]
    pts = {i: (float(r[1]), float(r[2])) for i, r in zip(ids, node[1:])}
    tris = [tuple(int(v) for v in r[1:4]) for r in list(rows(f"{base}.ele"))[1:]]
    return pts, tris


def read_obj(path):
    pts, tris = {}, []
    for r in rows(path):
        if r[0] == "v":
            pts[len(pts) + 1] = (float(r[1]), float(r[2]))
        elif r[0] == "f":
            tris.append(tuple(int(v.split("/")[0]) for v in r[1:4]))
    return pts, tris


def min_angle(pts, tris):
    best = 180.0
    for t in tris:
        p = [pts[i] for i in t]
        for k in range(3):
            a, b, c = p[k], p[(k + 1) % 3], p[(k + 2) % 3]
            u = (b[0] - a[0], b[1] - a[1]); v = (c[0] - a[0], c[1] - a[1])
            n = math.hypot(*u) * math.hypot(*v)
            if n > 0:
                best = min(best, math.degrees(math.acos(max(-1, min(1, (u[0]*v[0] + u[1]*v[1]) / n)))))
    return best


def plot(name, show):
    sources = [
        ("Triangle (CPU)", ROOT / f"baselines/output/triangle/{name}/{name}.1", read_triangle),
        ("gDP2d (GPU)", ROOT / f"baselines/output/gdp2d/{name}/{name}.1", read_triangle),
        ("DMR (ours)", ROOT / f"data/output/{name}/after.obj", read_obj),
    ]
    fig, axes = plt.subplots(1, 3, figsize=(15, 5.5), sharex=True, sharey=True)
    for ax, (label, path, reader) in zip(axes, sources):
        ax.set_aspect("equal"); ax.set_xticks([]); ax.set_yticks([])
        exists = path.exists() if path.suffix == ".obj" else Path(f"{path}.ele").exists()
        if not exists:
            ax.set_title(f"{label}\n(no output)"); continue
        pts, tris = reader(path)
        for t in tris:
            xs = [pts[i][0] for i in t] + [pts[t[0]][0]]
            ys = [pts[i][1] for i in t] + [pts[t[0]][1]]
            ax.plot(xs, ys, lw=0.4 if len(tris) > 2000 else 0.8, color="#2b5d8a")
        ax.set_title(f"{label}\n{len(pts)} points, {len(tris)} triangles, min angle {min_angle(pts, tris):.1f}°")
    fig.suptitle(name, fontweight="bold")
    fig.tight_layout(rect=(0, 0, 1, 0.95))
    out = ROOT / f"data/output/{name}/compare.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(out, dpi=150)
    print(f"wrote {out.relative_to(ROOT)}")
    if not show:
        plt.close(fig)


ap = argparse.ArgumentParser()
ap.add_argument("names", nargs="+")
ap.add_argument("--no-show", action="store_true")
a = ap.parse_args()
if a.no_show:
    matplotlib.use("Agg")
for n in a.names:
    plot(n, not a.no_show)
if not a.no_show:
    plt.show()
