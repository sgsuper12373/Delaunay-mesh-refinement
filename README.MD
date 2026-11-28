# Delaunay Mesh Refinement on the GPU

GPU Programming course project: CUDA refinement of a 2D Delaunay mesh until no angle is below 30°. See [src/EXPLANATION.MD](src/EXPLANATION.MD) for summary on how it works.

## How to run

```sh
cd src
make ARCH=sm_75     # your GPU's architecture: sm_75 for a T4, sm_80 (the default) for an A100
./dmr 50 50 4 1     # grid of nx x ny cells, each w x h; writes before.obj and after.obj
```

CPU baseline (Triangle): `cd baselines && make test`.

## Current caveats

- The GPU code in `src/` assumes its input is already a Delaunay triangulation (for now, the grid that `main.cu` builds). It refines that mesh; it does not triangulate points itself.
- At 30°, refinement is not proven to terminate.
- Refinement stops after `--max-rounds` (default 1000), even if bad triangles remain. Large inputs may not converge in time; raise `--max-rounds` for such inputs.
- Parameters can be overridden on the command line (`./dmr --help`-style usage is printed on a bad argument): `--angle`, `--max-rounds`, `--max-batch`, `--max-walk`, `--capacity`. `MAX_CAVITY` sizes arrays, so it is compile-time: `make dmr CXXDEFS=-DMAX_CAVITY=64`.
