# Baseline Notes 

- Baseline choice
  - CPU: Triangle (Shewchuk), handles constrained Delaunay + Ruppert refinement, reads `.poly`
  - GPU: gDP2d (Chen, Tan & Ong), GPU constrained Delaunay refinement (see the gDP2d section below)
- Input format (`data/inputs/input/`, files named `.txt` but are **binary**)
  - `*_vertex.txt`: int32 `n`, then `n` x (float32 x, float32 y)
  - `*_constraint.txt`: int32 `m`, then `m` x (int32 a, int32 b), 0-based vertex ids

# Triangle
- Source downloaded from [link](https://www.netlib.org/voronoi/triangle.zip) into `baselines/triangle/`
- Triangle `.poly` needs a holes count (`0`) after the segments, otherwise "Unexpected end of file"
- `bin2poly.c` converts the binary dataset files to `.poly`
- Layout
  - `bin/` binaries, 
  - `tests/` test files (`A.poly`)
  - `output/` generated meshes, 
  - `triangle/` source, 
  - `docs/` notes
- Commands (run from `baselines/`)
  - Build `make all`
  - Run a dataset: `./run_cpu_baseline.sh 1.2M [min_angle=20]`
  - Timing log: `../logs/cpu_baseline.log`
  - Clean: `make clean`


# GPU baseline: gDP2d

- Source: https://github.com/chenzhenghai/gDP2d 
- Commands
  - `sbatch baselines/run_gpu_baseline.sh [min_angle=20] [name ...]`
  - Direct: `bin/gdp2d <file.poly> -q 20 [-s max_edge] [-o outdir] [--chew] [--old]`
  - results in `baselines/output`
- Comparison caveats vs Triangle CPU baseline
  - gDP2d triangulates the whole convex hull (`c` switch); our CPU run uses `-pq20` without `-c`, which removes triangles outside the segments, so triangle counts differ. 




# What is a Delaunay violation

- In a good (Delaunay) mesh, the circle through the 3 corners of any triangle has no other mesh point inside it
- A violation is a place where this breaks: a point from the neighbouring triangle falls inside that circle. Flipping the shared edge between the two triangles would fix it
- Our code checks this for every shared edge at the end of a run. On 1.2M it found 7 such edges (out of ~5.8M), so that mesh is not fully correct yet. All small meshes had 0



# PSLG Format

- PSLG = Planar Straight Line Graph. It is the input for all three codes: a set of points, plus straight segments between some of them that must stay as edges in the final mesh (outline of the shape, inside lines). Holes are areas that should not be meshed
- Stored as a `.poly` file (Triangle's format). Lines starting with `#` are comments, blank lines are ignored
- Point numbers start at 0 or 1, whichever the first point uses. Segments refer to points by this number

The file has 4 parts, in this order:

1. Points
   - first line: `<no. of points> 2 <no. of attributes> <boundary marker 0/1>`
   - then one line per point: `<id> <x> <y> [attributes] [marker]`
2. Segments
   - first line: `<no. of segments> <boundary marker 0/1>`
   - then one line per segment: `<id> <point a> <point b> [marker]`
3. Holes
   - first line: `<no. of holes>`
   - then one line per hole: `<id> <x> <y>`, any point inside the hole. Triangle removes everything around it up to the segments
   - must be there even if it is `0`, otherwise Triangle gives "Unexpected end of file"
4. Regions 

Example: 4x4 square with a 2x2 square hole in the middle

```
# points: 8 points, 2D, no attributes, no markers
8 2 0 0
1  0 0
2  4 0
3  4 4
4  0 4
5  1 1
6  3 1
7  3 3
8  1 3
# segments: 8, no markers
8 0
1  1 2
2  2 3
3  3 4
4  4 1
5  5 6
6  6 7
7  7 8
8  8 5
# holes: 1, the point (2, 2) is inside the inner square
1
1  2 2
```

`triangle -pq30 square.poly` meshes the area between the two squares (12 triangles).

## Binary dataset format (1.2M)

The big dataset is not in `.poly`, it comes as two binary files (named `.txt` but they are binary):

- `1.2M_vertex.txt`: int32 `n`, then `n` x (float32 x, float32 y)
- `1.2M_constraint.txt`: int32 `m`, then `m` x (int32 a, int32 b), point ids start at 0
- No holes. `bin2poly` reads both and writes `data/inputs/poly/1.2M.poly` (1,177,332 points, 1,176,943 segments), which all three codes use
