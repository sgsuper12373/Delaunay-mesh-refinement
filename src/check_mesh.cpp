// CPU-only check (no GPU needed): build the Delaunay mesh from each .poly and validate it.
#include <cstdio>
#include <string>
#include "triangle_io.hpp"

int main(int argc, char **argv)
{
    std::string tri = getenv("TRIANGLE") ? getenv("TRIANGLE") : "../baselines/bin/triangle";
    int fails = 0;
    for (int i = 1; i < argc; ++i)
    {
        HostMesh m;
        bool hull = false;
        if (!mesh_from_poly(argv[i], tri, m, false, &hull)) { printf("%-28s FAIL (no mesh)\n", argv[i]); ++fails; continue; }
        HostMesh::Check c = m.validate();
        printf("%-28s %7zu pts %7zu tris %5d bnd  minang %6.2f  hull=%d  ccw!=%d asym=%d delaunay_viol=%d  %s\n",
               argv[i], m.points.size(), m.tris.size(), c.boundary_edges, m.min_angle(), hull,
               c.not_ccw, c.asym_nbr, c.delaunay_bad, c.ok() ? "OK" : "FAIL");
        fails += !c.ok();
    }
    printf("%d failure(s)\n", fails);
    return fails != 0;
}
