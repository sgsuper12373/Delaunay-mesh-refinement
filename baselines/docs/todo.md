# Baseline TODO

## CPU baseline (Triangle)
- [x] Download Triangle source into `baselines/triangle/`
- [x] Binary dataset -> `.poly` converter (`bin2poly.c`)
- [x] Makefile (binaries in `bin/`) and `run_cpu_baseline.sh`
- [x] Verify on `A.poly` and the 1.2M dataset (`-C` consistency check, `-V` angle histogram)
- [x] Only the small `.poly` files and the 1.2M dataset are kept; the larger datasets (3.2M-9.4M) were removed
- [x] Write Python visualizer `scripts/plot_mesh.py`
  - [x] Read `.node` / `.ele` (Triangle output)
  - [x] Side-by-side plot of all three meshes saved as PNG (`--no-show` works without a display)
  - [ ] Zoomed-window plot for 1.2M (too big to plot whole)
- [x] Mesh checker (triangle count, min angle, Delaunay violations): `validate()` in `src/mesh.cuh`, run by `dmr` before and after refinement

## GPU baseline (A100, HPC)
- [x] Confirm CUDA module/version on the HPC (Bhavani: `cuda/11.3` + `/usr/bin/g++`, A30/L40 GPUs)
- [x] Set up gDP2d (GPU constrained Delaunay refinement) with a Linux build in `gDP2d/linux/`
- [x] `run_gpu_baseline.sh` writing timings to `logs/`

## Comparison
- [x] Compare our algorithm vs Triangle: time, triangle count, min angle
- [x] Compare our algorithm vs GPU baselines
