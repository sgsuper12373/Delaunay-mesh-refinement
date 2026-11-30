# Delaunay Mesh Refinement on the GPU

GPU Programming course project. We refine a 2D constrained Delaunay mesh on the GPU (CUDA) until no angle is below 30°, and compare it with Triangle (CPU) and gDP2d (GPU). How our code works is in [src/EXPLANATION.MD](src/EXPLANATION.MD), benchmark notes are in [baselines/docs/note.md](baselines/docs/note.md).



# Baselines

- **CPU Baseline** : Triangle [link](https://www.netlib.org/voronoi/triangle.zip)
- **GPU Baseline** : gDP2d [link](https://github.com/chenzhenghai/gDP2d)

**Note** : See Baselines/note.md for more details 



## Inputs 
- For All three algorithm same input format PSLG(Plan stright line graph) is used 
- **Triangle**:  Uses .poly files create Delauney Triangulated mesh and refines it 
- **gDP2d**: Uses .poly files and builds initial mesh using triangle 
- **DMR** :  Our code also uses .poly file, for the initial mesh we use Triangle with `-pD` (conforming Delaunay), then the GPU code refines that mesh

## Test files
- `Data/input/ply_file` contains 15 Downloaded from the [link](https://people.sc.fsu.edu/~jburkardt/data/poly/poly.html)
- `Data/input/poly` This are large dataset files downloaded along with gDP2d but not pushed to github due to size limit. there are files in binary format and `bin2poly` converter is used for them to convert it to poly files 





# **Observations**

- On dataset 1.2M ours is ~18x faster than Triangle and ~21x than gDP2d, but run doesn't finish (stuck at round 329 with 1425 bad triangles, 7 Delaunay violations)
- gDP2d gets killed on mesh07 (signal 9, probably out of memory), after 2m24s and after 29s. 
- gDP2d leaves bad triangles on a, bicycle_seat, mesh08, mesh09
- ours reaches 30 deg with 0 bad and 0 violations on all 15 small files, but on mesh07 and mesh09 it loses some input segments (57 of 106 and 6 of 15). Our code only knows the outer boundary edges as segments, segments inside the mesh can get removed during refinement.
- Our code ends with more triangles than Triangle on some inputs (mesh09: 74 vs 7). This is because of the starting mesh, not the refinement:
  - Triangle starts from the input points as they are. mesh09's 8 points already make 7 good triangles (all angles above 35°), so Triangle has nothing to do
  - Our code starts from Triangle `-pD` (conforming Delaunay). Our GPU code needs every edge to be Delaunay, so `-pD` adds extra points on the segments until they are. For mesh09 that's 8 -> 24 points
  - These extra points make new thin triangles (smallest angle drops to 10°), which our code then has to refine, so we end up with 74 triangles
- box.poly is not a valid test for us, leave it out:
  - Only one side of its outer square is given as a segment, the other three sides are missing. It also has a hole inside the inner square
  - With `-p` Triangle removes everything that is not enclosed by segments. Since the outer square is open, it removes everything outside the inner square, and the hole removes the inside. Result: 0 triangles
  - The file is from Triangle's own examples and is meant to be used with `-c` (mesh the convex hull), where the outer area is kept


# **Results** (refine time / triangles / min angle / bad left)

![a: Triangle vs gDP2d vs DMR](data/output/a/compare.png)
![bicycle_seat: Triangle vs gDP2d vs DMR](data/output/mesh09/compare.png)

**Why gDP2d gives wrong meshes on a, bicycle_seat, mesh08**

- Convex hull = the smallest convex shape around all the points. It has no dents or gaps
- gDP2d builds its starting mesh with Triangle's `c` switch, so it meshes the whole convex hull, not just the shape. You can see it above: the gap between the legs of A and the two dips on top of the bicycle seat are filled with triangles
- Where these extra hull edges meet the outline of the shape they make very thin angles (3.49 deg on a). gDP2d treats them as angles from the input and does not try to fix them, so they stay as bad triangles (22 on a, 5 on bicycle_seat, 19 on mesh08)
- It also spends work refining this extra area, that's why its triangle counts are much higher (297 vs 87 on a)
- Triangle (`-p` without `-c`) and our code only mesh the area inside the segments, so they don't have this problem

Outputs are stored in `data/output/<name>/` for our code (`before.obj`, `after.obj`, `run.log`) and in `baselines/output/{triangle,gdp2d}/<name>/` for the baselines. Each of them also has a `summary.csv`.

- `python3 scripts/compare.py` makes the comparison table in `data/output/comparison.md`. Only refinement time is compared.
- `python3 scripts/plot_mesh.py ` saves `data/output/<name>/compare.png` with all three meshes side by side (only for small meshes).

| file | Triangle | gDP2d | DMR |
|---|---|---|---|
| 1.2M | 3848 / 2.91M / 2.76 | 4369 / 25.2M / 2.76 / 616 | 208 / 3.89M / 0.09 / 1425  |
| a | 0 / 87 / 30.06 | 31.7 / 297 / 3.49 / 22 | 2.3 / 108 / 30.06 / 0 |
| bicycle_seat | 0 / 210 / 32.12 | 45.2 / 336 / 17.21 / 5 | 1.0 / 210 / 32.12 / 0 |
| box | 0 / 0 / - | 12.3 / 12 / 45 / 0 | 0.6 / 12 / 45 / 0 |
| double_hex | 0 / 340 / 30.02 | 45.1 / 430 / 30.03 / 0 | 4.7 / 340 / 30.04 / 0 |
| mesh01 | 0 / 2 / 45 | 5.1 / 2 / 45 / 0 | 2.7 / 2 / 45 / 0 |
| mesh02 | 0 / 30 / 45 | 14.1 / 39 / 33.69 / 0 | 0.7 / 30 / 45 / 0 |
| mesh03 | 0 / 26 / 45 | 15.0 / 70 / 34.14 / 0 | 1.0 / 26 / 45 / 0 |
| mesh04 | 0 / 38 / 45 | 15.4 / 76 / 32.26 / 0 | 0.6 / 38 / 45 / 0 |
| mesh05 | 0 / 12 / 45 | 8.3 / 12 / 45 / 0 | 0.8 / 12 / 45 / 0 |
| mesh06 | 0 / 32 / 45 | 8.7 / 32 / 45 / 0 | 0.9 / 32 / 45 / 0 |
| mesh07 | 0 / 733 / 23.11 | killed (twice) | 2.9 / 565 / 30.01 / 0 |
| mesh08 | 0 / 56 / 42.27 | 21.1 / 197 / 15.54 / 19 | 0.7 / 56 / 42.27 / 0 |
| mesh09 | 0 / 7 / 35.75 | 20.3 / 46 / 26.57 / 3 | 2.2 / 74 / 30.23 / 0 |
| shape | 0 / 60 / 30.60 | 29.4 / 105 / 30.03 / 0 | 2.4 / 77 / 30.45 / 0 |
| square_circle_hole | 0 / 1517 / 37.45 | 5.7 / 1517 / 37.45 / 0 | 0.6 / 1517 / 37.45 / 0 |





# **Build and run**

```sh
bash baselines/build.sh          # triangle, bin2poly, gdp2d
make -C src ARCH=sm_80           # sm_80 = A100/A30, sm_90 = H100

cd src && ./dmr ../data/inputs/ply_file/a.poly --angle 30    # writes before.obj, after.obj
```

Other `dmr` options: 
- `--max-rounds N`:  stop after N rounds even if bad triangles are left (default 1000)
- `--max-batch N`:  max number of bad triangles fixed in one round (default 65536)
- `--max-walk N`: for an obtuse triangle we walk to a neighbour to find where the new point goes, this limits the number of steps (default 256)
- `--hull` - mesh the whole convex hull instead of only the area inside the segments
- Run `./dmr` without arguments to see them.

# **On the HPC**

Compute nodes can't compile, so build on the login node first and submit from the repo root. On Madhava load `cuda-12.4` and build with `ARCH=sm_90`. On Bhavani add `CCBIN=/usr/bin/g++` to the make (CUDA 11.3 doesn't accept new gcc).

```sh
sbatch baselines/run_cpu_baseline.sh            # Triangle, all files
sbatch -p gpu baselines/run_gpu_baseline.sh     # gDP2d
sbatch -p gpu scripts/run_dmr.sh                # ours
sbatch -p gpu scripts/run_dmr.sh a mesh07       # only some files
```

Angle is the first argument for the baseline scripts (default 30), `ANGLE=..` for ours. 

# **Benchmark on Madhava**

- All 16 files (1.2M + 15 small ones), target angle 30 for all three
- Table: `data/output/comparison.md` (from `scripts/compare.py`), pictures: `data/output/<name>/compare.png`



## Known issues

- At 30° refinement is not guaranteed to finish. gDP2d never finishes on mesh07.
- Our code doesn't finish 1.2M yet (1425 bad triangles left, 7 Delaunay violations).
- Our code doesn't keep segments that are inside the mesh (only the outer boundary), so mesh07 and mesh09 lose some segments.
- gDP2d meshes the convex hull, so its triangle counts are higher than the other two.
- `box.poly` only works with Triangle's `-c`, we leave it out.
