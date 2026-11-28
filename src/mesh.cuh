#pragma once
#include "geometry.cuh"
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <string>
#include <vector>

struct Triangle {
  int v[3];
  int nbr[3];
};

struct MeshView {
  Point *points;
  Triangle *tris;
  int *num_points;
  int *num_tris;
  int max_points;
  int max_tris;
  double min_angle; // target minimum angle (degrees)
  int max_walk;     // obtuse-walk step limit
  int max_batch;    // bad triangles handled per round
};

struct HostMesh {
  std::vector<Point> points;
  std::vector<Triangle> tris;

  void link_neighbours() {
    std::map<std::pair<int, int>, std::pair<int, int>>
        edges; // (from, to) -> (triangle, slot)
    for (int t = 0; t < (int)tris.size(); ++t)
      for (int i = 0; i < 3; ++i) {
        tris[t].nbr[i] = -1;
        edges[{tris[t].v[(i + 1) % 3], tris[t].v[(i + 2) % 3]}] = {t, i};
      }
    for (int t = 0; t < (int)tris.size(); ++t)
      for (int i = 0; i < 3; ++i) {
        auto twin =
            edges.find({tris[t].v[(i + 2) % 3],
                        tris[t].v[(i + 1) % 3]}); // same edge, other way round
        if (twin != edges.end())
          tris[t].nbr[i] = twin->second.first;
      }
  }

  static HostMesh grid(int nx, int ny, double w, double h) {
    HostMesh m;
    for (int j = 0; j <= ny; ++j)
      for (int i = 0; i <= nx; ++i)
        m.points.push_back(Point{i * w, j * h});
    auto id = [nx](int i, int j) { return j * (nx + 1) + i; };
    for (int j = 0; j < ny; ++j)
      for (int i = 0; i < nx; ++i) {
        int p00 = id(i, j), p10 = id(i + 1, j), p11 = id(i + 1, j + 1),
            p01 = id(i, j + 1);
        m.tris.push_back(Triangle{{p00, p10, p11}, {-1, -1, -1}});
        m.tris.push_back(Triangle{{p00, p11, p01}, {-1, -1, -1}});
      }
    m.link_neighbours();
    return m;
  }


  // Read Triangle output (<prefix>.node + <prefix>.ele): points then triangles.
  // Honours the 0/1 index base, skips attributes/markers, forces CCW order.
  bool load_triangle(const std::string &prefix) {
    points.clear();
    tris.clear();
    FILE *fn = fopen((prefix + ".node").c_str(), "r");
    FILE *fe = fopen((prefix + ".ele").c_str(), "r");
    bool ok = fn && fe;
    if (ok) ok = read_nodes(fn) && read_elements(fe);
    if (fn) fclose(fn);
    if (fe) fclose(fe);
    if (!ok) return false;
    link_neighbours();
    return true;
  }

  struct Check {
    int not_ccw = 0, asym_nbr = 0, delaunay_bad = 0, boundary_edges = 0;
    bool ok() const { return !not_ccw && !asym_nbr && !delaunay_bad; }
  };

  // Mesh sanity: orientation, neighbour symmetry, empty-circumcircle test.
  Check validate() const {
    Check c;
    for (int t = 0; t < (int)tris.size(); ++t) {
      const Triangle &T = tris[t];
      Point a = points[T.v[0]], b = points[T.v[1]], d = points[T.v[2]];
      if (orient(a, b, d) <= 0) ++c.not_ccw;
      for (int i = 0; i < 3; ++i) {
        int n = T.nbr[i];
        if (n < 0) { ++c.boundary_edges; continue; }
        const Triangle &N = tris[n];
        int back = -1;
        for (int k = 0; k < 3; ++k) if (N.nbr[k] == t) back = k;
        if (back < 0) { ++c.asym_nbr; continue; }
        if (n < t) continue; // test each interior edge once
        Point opp = points[N.v[back]];
        // relative tolerance: cocircular points are not violations
        double scale = dist2(a, b) + dist2(b, d) + dist2(d, a);
        if (incircle(a, b, d, opp) > 1e-9 * scale * scale) ++c.delaunay_bad;
      }
    }
    return c;
  }

private:
  static bool next_line(FILE *f, char *buf, int n) {
    while (fgets(buf, n, f)) {
      char *p = buf;
      while (*p == ' ' || *p == '\t') ++p;
      if (*p && *p != '#' && *p != '\n' && *p != '\r') return true;
    }
    return false;
  }
  int base_ = 1;
  bool read_nodes(FILE *f) {
    char buf[1024];
    int n, dim, nattr, nmark;
    if (!next_line(f, buf, sizeof buf) ||
        sscanf(buf, "%d %d %d %d", &n, &dim, &nattr, &nmark) != 4 || dim != 2)
      return false;
    points.resize(n);
    int first = 0;
    for (int i = 0; i < n; ++i) {
      if (!next_line(f, buf, sizeof buf)) return false;
      int id;
      double x, y;
      if (sscanf(buf, "%d %lf %lf", &id, &x, &y) != 3) return false;
      if (i == 0) first = id;
      points[i] = Point{x, y};
    }
    base_ = first;
    return true;
  }
  bool read_elements(FILE *f) {
    char buf[1024];
    int n, per, nattr;
    if (!next_line(f, buf, sizeof buf) ||
        sscanf(buf, "%d %d %d", &n, &per, &nattr) != 3 || per != 3)
      return false;
    tris.resize(n);
    for (int i = 0; i < n; ++i) {
      if (!next_line(f, buf, sizeof buf)) return false;
      int id, a, b, c;
      if (sscanf(buf, "%d %d %d %d", &id, &a, &b, &c) != 4) return false;
      a -= base_; b -= base_; c -= base_;
      int np = (int)points.size();
      if (a < 0 || b < 0 || c < 0 || a >= np || b >= np || c >= np) return false;
      if (orient(points[a], points[b], points[c]) < 0) std::swap(b, c);
      tris[i] = Triangle{{a, b, c}, {-1, -1, -1}};
    }
    return true;
  }
public:

  double min_angle() const {
    double smallest = 180.0;
    for (const Triangle &t : tris)
      smallest = fmin(smallest, min_angle_deg(points[t.v[0]], points[t.v[1]],
                                              points[t.v[2]]));
    return smallest;
  }

  int count_bad(double angle_deg) const {
    int bad = 0;
    for (const Triangle &t : tris)
      bad += min_angle_deg(points[t.v[0]], points[t.v[1]], points[t.v[2]]) <
             angle_deg;
    return bad;
  }

  bool save_obj(const char *path) const {
    FILE *f = fopen(path, "w");
    if (!f)
        return false;
    for (const Point &p : points)
        fprintf(f, "v %.17g %.17g 0\n", p.x, p.y);
    for (const Triangle &t : tris)
        fprintf(f, "f %d %d %d\n", t.v[0] + 1, t.v[1] + 1, t.v[2] + 1);
    fclose(f);
    return true;
  }
};