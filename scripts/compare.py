#!/usr/bin/env python3
"""
    Compare our GPU refinement with the Triangle (CPU) and gDP2d (GPU) baselines.
"""
import argparse, csv, re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ap = argparse.ArgumentParser()
ap.add_argument("--params", help='only our rows whose params column equals this, e.g. "--angle 20"')
ap.add_argument("--ours", default=str(ROOT / "data/output/summary.csv"))
ap.add_argument("--out", default=str(ROOT / "data/output/comparison"))
a = ap.parse_args()


def last_rows(path, keep=lambda r: True):
    p = Path(path)
    if not p.exists():
        return {}
    rows = {}
    with p.open() as f:
        for r in csv.DictReader(f):
            if r.get("status") == "ok" and keep(r):
                rows[r["name"]] = r
    return rows


def num(x, cast=float):
    try:
        return cast(x)
    except (TypeError, ValueError):
        return None


ours = last_rows(a.ours, lambda r: a.params is None or r.get("params", "") == a.params)
cpu = last_rows(ROOT / "baselines/output/triangle/summary.csv")
gpu = last_rows(ROOT / "baselines/output/gdp2d/summary.csv")


def triangle_min_angle(name):
    log = ROOT / f"baselines/output/triangle/{name}/run.log"
    if log.exists():
        m = re.search(r"Smallest angle:\s+([0-9.eE+-]+)", log.read_text())
        if m:
            return float(m.group(1))
    return None


def ours_target(r):
    m = re.search(r"--angle\s+([0-9.]+)", r.get("params", ""))
    return float(m.group(1)) if m else 30.0


names = sorted(set(ours) | set(cpu) | set(gpu), key=lambda n: (not n[0].isalpha(), n))
cols = ["name",
        "cpu_target", "cpu_time_s", "cpu_refine_ms", "cpu_points", "cpu_tris", "cpu_min_angle",
        "gdp2d_target", "gdp2d_refine_ms", "gdp2d_total_ms", "gdp2d_points", "gdp2d_tris", "gdp2d_min_angle", "gdp2d_bad",
        "ours_target", "ours_ms", "ours_points", "ours_tris", "ours_min_angle", "ours_bad", "ours_delaunay_viol",
        "ours_speedup_vs_gdp2d_refine", "ours_speedup_vs_cpu"]
table = []
for n in names:
    c, g, o = cpu.get(n), gpu.get(n), ours.get(n)
    row = {"name": n}
    if c:
        row.update(cpu_target=c["min_angle"], cpu_time_s=c["wall_s"], cpu_refine_ms=c.get("refine_ms"), cpu_points=c["out_vertices"],
                   cpu_tris=c["triangles"], cpu_min_angle=triangle_min_angle(n))
    if not g and (ROOT / f"baselines/output/gdp2d/{n}").is_dir():
        row["gdp2d_refine_ms"] = "no result (killed/timed out)"
    if g:
        tot = sum(num(g[k]) or 0 for k in ("read_ms", "cdt_ms", "refine_ms"))
        row.update(gdp2d_target=g["min_angle"], gdp2d_refine_ms=g["refine_ms"], gdp2d_total_ms=f"{tot:.1f}",
                   gdp2d_points=g["out_vertices"], gdp2d_tris=g["triangles"],
                   gdp2d_min_angle=g["min_angle_out"], gdp2d_bad=g["below_theta"])
    if o:
        row.update(ours_target=ours_target(o), ours_ms=o["ms"], ours_points=o["points_out"], ours_tris=o["tris_out"],
                   ours_min_angle=o["min_angle_out"], ours_bad=o["bad_left"], ours_delaunay_viol=o["delaunay_viol_after"])
        om = num(o["ms"])
        if om:
            gr = num(g["refine_ms"]) if g else None
            ct = num(c.get("refine_ms")) if c else None
            if gr: row["ours_speedup_vs_gdp2d_refine"] = f"{gr / om:.2f}"
            if ct: row["ours_speedup_vs_cpu"] = f"{ct / om:.2f}"
    table.append(row)

out = Path(a.out)
out.parent.mkdir(parents=True, exist_ok=True)
with out.with_suffix(".csv").open("w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=cols)
    w.writeheader()
    w.writerows(table)

md = ["| graph | CPU Triangle: refine ms / tris / min° | gDP2d: refine ms / tris / min° / bad | ours: ms / tris / min° / bad / viol | ours vs gDP2d (refine) | ours vs CPU (refine) |",
      "|---|---|---|---|---|---|"]
dash = lambda v: "-" if v in (None, "") else str(v)
for r in table:
    md.append("| {} | {} / {} / {} | {} / {} / {} / {} | {} / {} / {} / {} / {} | {} | {} |".format(
        r["name"],
        dash(r.get("cpu_refine_ms")), dash(r.get("cpu_tris")), dash(r.get("cpu_min_angle")),
        dash(r.get("gdp2d_refine_ms")), dash(r.get("gdp2d_tris")), dash(r.get("gdp2d_min_angle")), dash(r.get("gdp2d_bad")),
        dash(r.get("ours_ms")), dash(r.get("ours_tris")), dash(r.get("ours_min_angle")), dash(r.get("ours_bad")), dash(r.get("ours_delaunay_viol")),
        dash(r.get("ours_speedup_vs_gdp2d_refine")) + "x" if r.get("ours_speedup_vs_gdp2d_refine") else "-",
        dash(r.get("ours_speedup_vs_cpu")) + "x" if r.get("ours_speedup_vs_cpu") else "-"))

targets = {k: sorted({str(r[k]) for r in table if r.get(k) not in (None, "")}) for k in ("cpu_target", "gdp2d_target", "ours_target")}
notes = ["", "Notes (read before comparing):",
         f"- Target angles: CPU {targets['cpu_target']}, gDP2d {targets['gdp2d_target']}, ours {targets['ours_target']}. "
         "Compare quality/time only where they match.",
         "- Domain: gDP2d meshes the convex hull; Triangle (-pq) only the region inside the segments; ours the region inside "
         "the segments (hull only for open outlines such as box). Triangle counts differ for that reason.",
         "- Times are refinement only for all three: CPU = Triangle's Quality phase (its timer has 1 ms resolution, so small meshes show 0); gDP2d refine = GPU refinement only (CDT and read are separate); "
         "ours = GPU refinement only (the starting mesh, Triangle -pD, is built on the CPU and not timed).",
         "- gDP2d `bad` = triangles still below its target angle."]
out.with_suffix(".md").write_text("\n".join(md + notes) + "\n")
print("\n".join(md + notes))
print(f"\nwritten: {out.with_suffix('.md')} and {out.with_suffix('.csv')}", file=sys.stderr)
