#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

#include "refine.cuh"
#include "triangle_io.hpp"

static void usage(const char *p)
{
    fprintf(stderr,
            "usage: %s <file.poly> [options]\n"
            "       %s --grid nx ny w h [options]\n"
            "input:\n"
            "  --triangle PATH   Triangle binary (default $TRIANGLE or ../baselines/bin/triangle)\n"
            "  --hull            mesh the convex hull (default: only the region inside the segments)\n"
            "  --check-only      build + validate the Delaunay input mesh, skip the GPU refinement\n"
            "refinement (defaults from kernels.cuh):\n"
            "  --angle DEG       minimum angle target            (default 30)\n"
            "  --max-rounds N    stop after N rounds             (default 1000)\n"
            "  --max-batch N     bad triangles fixed per round   (default 65536)\n"
            "  --max-walk N      obtuse-walk step limit          (default 256)\n"
            "  --capacity F      allocate F x the input size for points/triangles (default 20)\n"
            "  (cavity size MAX_CAVITY is compile-time: make CXXDEFS=-DMAX_CAVITY=64)\n",
            p, p);
}

int main(int argc, char **argv)
{
    std::string input, triangle = getenv("TRIANGLE") ? getenv("TRIANGLE") : "../baselines/bin/triangle";
    bool hull = false, check_only = false, grid = false;
    int nx = 200, ny = 200;
    double w = 4.0, h = 1.0;
    RefineParams prm;
    double capacity = 20;

    for (int i = 1; i < argc; ++i)
    {
        if (!strcmp(argv[i], "--triangle") && i + 1 < argc) triangle = argv[++i];
        else if (!strcmp(argv[i], "--hull")) hull = true;
        else if (!strcmp(argv[i], "--check-only")) check_only = true;
        else if (!strcmp(argv[i], "--angle") && i + 1 < argc) prm.min_angle = atof(argv[++i]);
        else if (!strcmp(argv[i], "--max-rounds") && i + 1 < argc) prm.max_rounds = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--max-batch") && i + 1 < argc) prm.max_batch = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--max-walk") && i + 1 < argc) prm.max_walk = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--capacity") && i + 1 < argc) capacity = atof(argv[++i]);
        else if (!strcmp(argv[i], "--grid") && i + 4 < argc)
        {
            grid = true;
            nx = atoi(argv[i + 1]); ny = atoi(argv[i + 2]);
            w = atof(argv[i + 3]); h = atof(argv[i + 4]);
            i += 4;
        }
        else if (argv[i][0] != '-' && input.empty()) input = argv[i];
        else { usage(argv[0]); return 1; }
    }
    if (grid == !input.empty()) { usage(argv[0]); return 1; }
    if (prm.min_angle <= 0 || prm.min_angle >= 60 || prm.max_rounds <= 0 || prm.max_batch <= 0 ||
        prm.max_walk <= 0 || capacity < 1)
    {
        fprintf(stderr, "invalid option: need 0 < angle < 60, rounds/batch/walk > 0, capacity >= 1\n");
        return 1;
    }
    if (grid && (nx <= 0 || ny <= 0 || w <= 0 || h <= 0)) { usage(argv[0]); return 1; }

    HostMesh mesh;
    if (grid)
        mesh = HostMesh::grid(nx, ny, w, h);
    else
    {
        bool used_hull = false;
        if (!mesh_from_poly(input, triangle, mesh, hull, &used_hull))
        {
            fprintf(stderr, "could not build a mesh from %s (is Triangle at '%s'?)\n", input.c_str(), triangle.c_str());
            return 1;
        }
        printf("input: %s, Delaunay triangulation by Triangle (-pD%s)\n", input.c_str(), used_hull ? "c" : "");
    }

    HostMesh::Check chk = mesh.validate();
    printf("start: %zu points, %zu triangles, %d boundary edges, smallest angle %.2f deg, %d below %.1f deg\n",
           mesh.points.size(), mesh.tris.size(), chk.boundary_edges, mesh.min_angle(), mesh.count_bad(prm.min_angle), prm.min_angle);
    printf("check: %d not CCW, %d asymmetric neighbours, %d Delaunay violations -> %s\n",
           chk.not_ccw, chk.asym_nbr, chk.delaunay_bad, chk.ok() ? "OK" : "FAIL");
    if (!chk.ok()) return 2;
    mesh.save_obj("before.obj");
    if (check_only) return 0;

    // Room to grow (size_t first: int * 20 overflows for large meshes)
    size_t mp = (size_t)(mesh.points.size() * capacity), mt = (size_t)(mesh.tris.size() * capacity);
    if (mp > INT_MAX || mt > INT_MAX)
    {
        fprintf(stderr, "mesh too large for %gx capacity (int indices)\n", capacity);
        return 1;
    }
    int max_points = (int)mp, max_tris = (int)mt;

    cudaEvent_t start, stop;
    CUDA_CHECK(cudaEventCreate(&start));
    CUDA_CHECK(cudaEventCreate(&stop));
    CUDA_CHECK(cudaEventRecord(start));
    RefineStats stats = refine(mesh, max_points, max_tris, prm);
    CUDA_CHECK(cudaEventRecord(stop));
    CUDA_CHECK(cudaEventSynchronize(stop));
    float ms = 0;
    CUDA_CHECK(cudaEventElapsedTime(&ms, start, stop));
    CUDA_CHECK(cudaGetLastError());
    cudaEventDestroy(start);
    cudaEventDestroy(stop);

    printf("done:  %zu points (+%d), %zu triangles, %d rounds, %.1f ms\n",
           mesh.points.size(), stats.points_added, mesh.tris.size(), stats.rounds, ms);
    printf("       smallest angle %.2f deg, %d triangles still below %.1f deg%s\n",
           mesh.min_angle(), mesh.count_bad(prm.min_angle), prm.min_angle,
           stats.out_of_room ? " (stopped: out of room, mesh may be incomplete)" : "");
    if (prm.min_angle > 30)
        printf("       (above ~30 degrees refinement is not proven to end: some bad triangles may remain)\n");
    mesh.link_neighbours();
    HostMesh::Check after = mesh.validate();
    printf("after: %d not CCW, %d asymmetric neighbours, %d Delaunay violations\n",
           after.not_ccw, after.asym_nbr, after.delaunay_bad);
    mesh.save_obj("after.obj");
    return 0;
}