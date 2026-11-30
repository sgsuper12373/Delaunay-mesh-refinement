# DMR on the GPU (using CUDA)

We follows Chew's refinement algorithm in the form used by the Galois / LonestarGPU DMR benchmark.

## Reference

R. Nasre, M. Burtscher, K. Pingali. *Morph Algorithms on GPUs.* PPoPP 2013.
GPU code of the original benchmark: https://github.com/IntelligentSoftwareSystems/Galois,
`lonestar/scientific/gpu/delaunayrefinement/`.

## Algorithm

A triangle is bad if its smallest angle is below the target angle (`--angle`, default 30°). Mesh-boundary edges (`nbr == -1`) are the segments. One round:

1. **`find_bad`**: each thread tests one triangle.
2. **`build_cavities`**: for each bad triangle, find the point to insert and the triangles it replaces.
   - If the triangle is obtuse, walk across the edge opposite the obtuse corner until reaching a non-obtuse triangle, so the circumcenter `c` lies inside the mesh.
   - The cavity is all triangles whose circumcircle contains `c` (`dist² <= r²`), grown by BFS.
   - If `c` encroaches on a segment (lies in its diametral circle), split that segment at its midpoint instead.
   - The cavity is kept only if every boundary edge `(a, b)` has `orient(a, b, c) > 0` and it has at most `MAX_CAVITY` triangles.
3. **`claim`**: overlapping cavities conflict, so each triangle and each outside neighbour, goes to the lowest cavity id (`atomicMin`).
4. **`retriangulate`**: a cavity that won all its triangles is replaced by a fan of triangles from the new point to its boundary edges.

`refine()` repeats rounds until no bad triangle is left, a round inserts nothing  or `MAX_ROUNDS` is reached.

## How it relates to other algorithms and code?

- **Chew's algorithm**: same core. A bad triangle (angle below 30 degree) is fixed by inserting its circumcenter and re-triangulating the cavity (Bowyer-Watson).
  - Difference: Chew proves 30 degree only for a uniform mesh. Our mesh is graded, so 30 degree has no termination proof, hence `MAX_ROUNDS`.
- **Ruppert's algorithm**: same boundary rule. If the new point lies in a segment's diametral circle, the segment is split at its midpoint instead.
  - Difference: Ruppert splits a segment encroached by *any* vertex. We only test the new point and only against segments on the cavity's triangles. The midpoint is not tested again.
- **Galois DMR (CPU)**: same algorithm structure: the obtuse walk, the cavity grown by BFS and segments handled as elements to split.
  - Difference: Galois runs threads speculatively and rolls back on conflict. We never roll back: cavities are planned first and only winners write.
- **LonestarGPU DMR (Nasre et al.)**: same GPU scheme: rounds of find bad -> build cavities -> mark triangles with a cavity id -> only cavities that own all their triangles re-triangulate.
  - Difference: we mark triangles with atomics (`atomicMin`, lowest id wins). The paper avoids atomics and uses plain writes with an extra priority-check phase.
  - Downside: ids follow triangle order, so on a grid only a few cavities win per round.
