| graph | CPU Triangle: refine ms / tris / min° | gDP2d: refine ms / tris / min° / bad | ours: ms / tris / min° / bad / viol | ours vs gDP2d (refine) | ours vs CPU (refine) |
|---|---|---|---|---|---|
| a | 0 / 87 / 30.059 | 31.7 / 297 / 3.4932 / 22 | 2.3 / 108 / 30.06 / 0 / 0 | 13.78x | - |
| bicycle_seat | 0 / 210 / 32.118 | 45.2 / 336 / 17.2084 / 5 | 1.0 / 210 / 32.12 / 0 / 0 | 45.20x | - |
| box | 0 / 0 / 90.0 | 12.3 / 12 / 45.0000 / 0 | 0.6 / 12 / 45.00 / 0 / 0 | 20.50x | - |
| double_hex | 0 / 340 / 30.02 | 45.1 / 430 / 30.0283 / 0 | 4.7 / 340 / 30.04 / 0 / 0 | 9.60x | - |
| mesh01 | 0 / 2 / 45.0 | 5.1 / 2 / 45.0000 / 0 | 2.7 / 2 / 45.00 / 0 / 0 | 1.89x | - |
| mesh02 | 0 / 30 / 45.0 | 14.1 / 39 / 33.6901 / 0 | 0.7 / 30 / 45.00 / 0 / 0 | 20.14x | - |
| mesh03 | 0 / 26 / 45.0 | 15.0 / 70 / 34.1382 / 0 | 1.0 / 26 / 45.00 / 0 / 0 | 15.00x | - |
| mesh04 | 0 / 38 / 45.0 | 15.4 / 76 / 32.2642 / 0 | 0.6 / 38 / 45.00 / 0 / 0 | 25.67x | - |
| mesh05 | 0 / 12 / 45.0 | 8.3 / 12 / 45.0000 / 0 | 0.8 / 12 / 45.00 / 0 / 0 | 10.38x | - |
| mesh06 | 0 / 32 / 45.0 | 8.7 / 32 / 45.0000 / 0 | 0.9 / 32 / 45.00 / 0 / 0 | 9.67x | - |
| mesh07 | 0 / 733 / 23.11 | no result (killed/timed out) / - / - / - | 2.9 / 565 / 30.01 / 0 / 0 | - | - |
| mesh08 | 0 / 56 / 42.274 | 21.1 / 197 / 15.5390 / 19 | 0.7 / 56 / 42.27 / 0 / 0 | 30.14x | - |
| mesh09 | 0 / 7 / 35.754 | 20.3 / 46 / 26.5650 / 3 | 2.2 / 74 / 30.23 / 0 / 0 | 9.23x | - |
| shape | 0 / 60 / 30.596 | 29.4 / 105 / 30.0281 / 0 | 2.4 / 77 / 30.45 / 0 / 0 | 12.25x | - |
| square_circle_hole | 0 / 1517 / 37.45 | 5.7 / 1517 / 37.4500 / 0 | 0.6 / 1517 / 37.45 / 0 / 0 | 9.50x | - |
| 1.2M | 3848 / 2906031 / 2.7598 | 4368.8 / 25166829 / 2.7598 / 616 | 208.1 / 3885735 / 0.09 / 1425 / 7 | 20.99x | 18.49x |

Notes (read before comparing):
- Target angles: CPU ['30'], gDP2d ['30'], ours ['30.0']. Compare quality/time only where they match.
- Domain: gDP2d meshes the convex hull; Triangle (-pq) only the region inside the segments; ours the region inside the segments (hull only for open outlines such as box). Triangle counts differ for that reason.
- Times are refinement only for all three: CPU = Triangle's Quality phase (its timer has 1 ms resolution, so small meshes show 0); gDP2d refine = GPU refinement only (CDT and read are separate); ours = GPU refinement only (the starting mesh, Triangle -pD, is built on the CPU and not timed).
- gDP2d `bad` = triangles still below its target angle.
