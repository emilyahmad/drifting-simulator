"""Bakes data/giza_map.json, the real Giza: the street network of the pyramids plateau,
Nazlet El-Semman and the Al Haram district from OpenStreetMap, real building footprints (OSM plus
the Google Open Buildings and Microsoft ML footprints distributed by Overture Maps), and the
pyramids and Sphinx at their true positions.

Data: (c) OpenStreetMap contributors and Overture Maps Foundation, ODbL 1.0.

Inputs (already downloaded into tools/osm/):
  giza_ways.json      Overpass API answer to tools/osm/overpass_query.txt (roads, `out tags geom`)
  giza_buildings.csv  Overture buildings in the same box. To refresh it:
      duckdb -c "INSTALL spatial; LOAD spatial; INSTALL httpfs; LOAD httpfs; SET s3_region='us-west-2';
        COPY (SELECT id, height, num_floors, class, sources[1].dataset AS src, sources[1].record_id AS rid,
              ST_AsText(geometry) AS wkt
        FROM read_parquet('s3://overturemaps-us-west-2/release/<release>/theme=buildings/type=building/*')
        WHERE bbox.xmin > 31.112 AND bbox.xmax < 31.172 AND bbox.ymin > 29.962 AND bbox.ymax < 30.006)
        TO 'tools/osm/giza_buildings.csv' (HEADER)"

Run:  python3 tools/bake_giza.py      (needs `pip install shapely`)

Game coordinates: metres, x east, z south, origin at the centre of the box.
"""
import csv, json, math, os, zlib
from shapely import wkt as shp_wkt
from shapely.geometry import LineString, Polygon, box
from shapely.ops import unary_union
from shapely.strtree import STRtree

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WAYS = os.path.join(ROOT, "tools/osm/giza_ways.json")
BUILDINGS = os.path.join(ROOT, "tools/osm/giza_buildings.csv")
OUT = os.path.join(ROOT, "data/giza_map.json")

LAT0, LON0 = 29.984, 31.142
M_LAT, M_LON = 110574.0, 111320.0 * math.cos(math.radians(LAT0))
HALF = 2350.0


def proj(lat, lon):
    return ((lon - LON0) * M_LON, -(lat - LAT0) * M_LAT)


def h01(*k):
    """Stable 0..1 hash, so a re-bake gives every building the same height."""
    return (zlib.crc32(repr(k).encode()) % 100000) / 100000.0


# --- Roads ------------------------------------------------------------------------------------

WIDTH = {"motorway": 16.0, "trunk": 14.4, "primary": 12.4, "secondary": 11.0, "tertiary": 9.0,
         "motorway_link": 8.0, "trunk_link": 8.0, "primary_link": 8.0, "secondary_link": 7.5,
         "tertiary_link": 7.0, "unclassified": 7.0, "residential": 6.2, "living_street": 5.5, "service": 5.0}
SKIP_SERVICE = {"parking_aisle", "driveway", "drive-through", "emergency_access"}

square = box(-HALF + 15.0, -HALF + 15.0, HALF - 15.0, HALF - 15.0)
roads, road_shapes, named = [], [], []
for e in json.load(open(WAYS))["elements"]:
    t = e.get("tags", {})
    hw = t.get("highway")
    if e["type"] != "way" or hw not in WIDTH or "geometry" not in e:
        continue
    if t.get("tunnel") in ("yes", "building_passage") or t.get("area") == "yes" or t.get("access") == "private":
        continue
    if hw == "service" and t.get("service") in SKIP_SERVICE:
        continue
    w = WIDTH[hw]
    if hw in ("primary", "secondary", "trunk") and t.get("oneway") == "yes":
        w *= 0.7          # a dual carriageway is drawn as two one-way ways
    coords = [proj(p["lat"], p["lon"]) for p in e["geometry"]]
    # One-way streets (traffic only drives them point order first); "-1" runs against the drawing.
    oneway = t.get("oneway") in ("yes", "1", "true", "-1") or t.get("junction") in ("roundabout", "circular") \
        or (hw.startswith("motorway") and t.get("oneway") != "no")
    if t.get("oneway") == "-1":
        coords.reverse()
    line = LineString(coords).simplify(0.6)
    clipped = line.intersection(square)
    for part in getattr(clipped, "geoms", [clipped]):
        if part.is_empty or part.geom_type != "LineString" or part.length < 8.0:
            continue
        pts = [[round(x, 1), round(z, 1)] for x, z in part.coords]
        road = {"w": round(w, 1), "p": pts}
        if oneway:
            road["o"] = 1
        roads.append(road)
        road_shapes.append(part.buffer(w * 0.5 + (2.6 if w >= 8.5 else 1.0), cap_style="flat"))
        named.append(t.get("name:en", ""))

# Biggest first, so the street dressing lays main-road paint before side-street paint.
order = sorted(range(len(roads)), key=lambda i: -roads[i]["w"])
roads = [roads[i] for i in order]
named = [named[i] for i in order]
road_shapes = [road_shapes[i] for i in order]

# --- Landmarks --------------------------------------------------------------------------------

LM = [("great_pyramid", "THE GREAT PYRAMID", "الهرم الأكبر", 29.97917, 31.13417, 150.0),
      ("khafre", "PYRAMID OF KHAFRE", "هرم خفرع", 29.97611, 31.13083, 140.0),
      ("menkaure", "PYRAMID OF MENKAURE", "هرم منقرع", 29.97250, 31.12833, 90.0),
      ("sphinx", "THE GREAT SPHINX", "أبو الهول", 29.97530, 31.13760, 70.0)]
landmarks = []
for id_, n, ar, la, lo, r in LM:
    x, z = proj(la, lo)
    landmarks.append({"id": id_, "name": n, "ar": ar, "x": round(x, 1), "z": round(z, 1), "r": r})
# Monuments are modelled by the game; keep footprints and roads off them.
keep_out = [Polygon.from_bounds(l["x"] - b, l["z"] - b, l["x"] + b, l["z"] + b)
            for l, b in zip(landmarks, (125.0, 118.0, 62.0, 40.0))]

# Spawn on Al Haram Street (Pyramids Road), facing west down it towards the pyramids.
best = None
target = proj(29.9884, 31.1468)
for r, name in zip(roads, named):
    if name != "Al Ahram Street":
        continue
    for i in range(1, len(r["p"])):
        a, b = r["p"][i - 1], r["p"][i]
        d = math.dist(a, target)
        if best is None or d < best[0]:
            best = (d, a, b)
_, a, b = best
d = (b[0] - a[0], b[1] - a[1])
if d[0] > 0:            # face west, towards the pyramids
    d = (-d[0], -d[1])
spawn = [round(a[0], 1), round(a[1], 1)]
spawn_yaw = math.atan2(-d[0], -d[1])
# Plateau teleport: the open sand between the Great Pyramid and the Sphinx.
gp, sx = landmarks[0], landmarks[3]
plateau = [round((gp["x"] + sx["x"]) * 0.5 + 40.0, 1), round((gp["z"] + sx["z"]) * 0.5 + 10.0, 1)]

# --- Buildings --------------------------------------------------------------------------------

ruins_osm = set()
for e in json.load(open(WAYS))["elements"]:
    if e.get("tags", {}).get("building") in ("ruins", "tomb", "pyramid"):
        ruins_osm.add(e["id"])

road_tree = STRtree(road_shapes)
blocked = unary_union(keep_out)
buildings = []
dropped = 0
for row in csv.DictReader(open(BUILDINGS)):
    g = shp_wkt.loads(row["wkt"])
    if g.geom_type == "MultiPolygon":
        g = max(g.geoms, key=lambda p: p.area)
    if g.geom_type != "Polygon":
        continue
    poly = Polygon([proj(la, lo) for lo, la in g.exterior.coords])
    if not poly.is_valid:
        poly = poly.buffer(0)
    if not square.contains(poly.centroid) or poly.intersects(blocked):
        dropped += 1
        continue
    # Satellite-traced footprints often spill onto the carriageway: trim them back to the kerb.
    hits = road_tree.query(poly)
    if len(hits):
        poly = poly.difference(unary_union([road_shapes[i] for i in hits]))
        if poly.geom_type == "MultiPolygon":
            poly = max(poly.geoms, key=lambda p: p.area)
    if poly.is_empty or poly.geom_type != "Polygon" or poly.area < 22.0:
        dropped += 1
        continue
    poly = poly.simplify(0.5)
    if poly.is_empty or poly.geom_type != "Polygon" or poly.area < 22.0:
        dropped += 1
        continue
    area = poly.area
    cx, cz = poly.centroid.x, poly.centroid.y
    rid = row["rid"] or ""
    osm_id = int(rid[1:].split("@")[0]) if rid.startswith("w") else -1
    near_plateau = cx < -250.0 and cz > 500.0        # Giza necropolis: mastaba tombs, not flats
    kind = 1 if (osm_id in ruins_osm or (near_plateau and row["src"] == "OpenStreetMap")) else 0
    floors = None
    if row["num_floors"]:
        floors = float(row["num_floors"])
    if row["height"]:
        floors = float(row["height"]) / 3.2
    r = h01(row["id"])
    if kind == 1:
        height = 2.2 + r * 3.0
    else:
        if floors is None:
            if area < 50.0:
                floors = 1 + int(r * 2)
            elif area < 140.0:
                floors = 2 + int(r * 4)
            elif area > 3000.0:
                floors = 2 + int(r * 3)         # factories, hotels, the odd mall
            elif cx > 200.0:
                floors = 4 + int(r * r * 9)     # Al Haram: dense 5-12 storey blocks
            else:
                floors = 2 + int(r * 5)         # Nazlet El-Semman and the village edges
        height = max(1.0, floors) * 3.2
    ring = list(poly.exterior.coords)[:-1]
    flat = []
    for x, z in ring:
        flat += [round(x, 1), round(z, 1)]
    buildings.append({"h": round(height, 1), "k": kind, "c": flat})

# --- Infill -----------------------------------------------------------------------------------
# The satellite footprints cover maybe half of what is really there: Al Haram and Nazlet El-Semman
# are built up wall to wall. Every real city block (the space the real streets enclose) gets its
# street frontage filled with plots wherever no real footprint stands, so the streets read as
# the canyons they are. The desert, the plateau and the big open lots stay empty.
from shapely import affinity
from shapely.ops import polygonize

real_tree = STRtree([Polygon(list(zip(b["c"][0::2], b["c"][1::2]))).buffer(1.2) for b in buildings])
real_polys = real_tree.geometries
blocks = list(polygonize(unary_union([LineString(r["p"]) for r in roads] + [square.exterior])))


def in_desert(x, z):
    # The plateau and the open desert west and south-west of it.
    return (x < -220.0 and z > 120.0) or (x < -1300.0 and z > -700.0)


infill = 0
LOT_W, LOT_D, FRONT = 12.0, 15.0, 40.0
for blk in blocks:
    a = blk.area
    c = blk.centroid
    if a < 300.0 or a > 90000.0 or in_desert(c.x, c.y) or blk.intersects(blocked):
        continue
    free = blk
    hits = road_tree.query(blk)
    if len(hits):
        free = free.difference(unary_union([road_shapes[i] for i in hits]))
    hits = real_tree.query(blk)
    if len(hits):
        free = free.difference(unary_union([real_polys[i] for i in hits]))
    inner = blk.buffer(-FRONT)
    if not inner.is_empty:
        free = free.difference(inner)
    if free.is_empty or free.area < 60.0:
        continue
    # Lot grid lined up with the block's long side.
    mrr = blk.minimum_rotated_rectangle
    pts = list(mrr.exterior.coords)
    e = max([(pts[i], pts[i + 1]) for i in range(4)], key=lambda s: math.dist(*s))
    ang = math.atan2(e[1][1] - e[0][1], e[1][0] - e[0][0])
    local = affinity.rotate(free, -ang, origin=(c.x, c.y), use_radians=True)
    minx, minz, maxx, maxz = local.bounds
    j = 0
    z = minz
    while z < maxz:
        i = 0
        x = minx
        while x < maxx:
            w = LOT_W * (0.75 + 0.5 * h01("w", round(c.x), round(c.y), i, j))
            cell = box(x + 0.25, z + 0.25, x + w - 0.25, z + LOT_D - 0.25)
            part = cell.intersection(local)
            if part.geom_type == "MultiPolygon":
                part = max(part.geoms, key=lambda p: p.area)
            if part.geom_type == "Polygon" and part.area > 0.45 * cell.area:
                part = affinity.rotate(part.simplify(0.6), ang, origin=(c.x, c.y), use_radians=True)
                if part.geom_type == "Polygon" and len(part.exterior.coords) <= 14:
                    r = h01("f", round(part.centroid.x, 1), round(part.centroid.y, 1))
                    floors = (4 + int(r * r * 9)) if part.centroid.x > 200.0 else (2 + int(r * 5))
                    flat = []
                    for px, pz in list(part.exterior.coords)[:-1]:
                        flat += [round(px, 1), round(pz, 1)]
                    buildings.append({"h": round(floors * 3.2, 1), "k": 0, "c": flat})
                    infill += 1
            x += w
            i += 1
        z += LOT_D
        j += 1
print(f"{len(blocks)} blocks, {infill} infill plots")

# Grouped by tile so the game can build each tile's mesh in one pass (TILE must match giza_map.gd).
TILE = 250.0
def tile(b):
    xs, zs = b["c"][0::2], b["c"][1::2]
    return (math.floor(sum(xs) / len(xs) / TILE), math.floor(sum(zs) / len(zs) / TILE))
buildings.sort(key=tile)

# Occupancy: one bit per 4 m cell (row-major from -HALF, -HALF) where a building stands, so the
# game's street props and palms stay on the pavement.
import base64
from shapely import contains_xy
import numpy as np
OCC = 4.0
n_occ = int(math.ceil(HALF * 2 / OCC))
grid = np.zeros((n_occ, n_occ), dtype=bool)
for b in buildings:
    poly = Polygon(list(zip(b["c"][0::2], b["c"][1::2])))
    x0, z0, x1, z1 = poly.bounds
    i0, i1 = int((x0 + HALF) // OCC), int((x1 + HALF) // OCC)
    j0, j1 = int((z0 + HALF) // OCC), int((z1 + HALF) // OCC)
    ii, jj = np.meshgrid(np.arange(i0, i1 + 1), np.arange(j0, j1 + 1))
    cx = (ii + 0.5) * OCC - HALF
    cz = (jj + 0.5) * OCC - HALF
    inside = contains_xy(poly, cx, cz)
    c = poly.centroid
    ci, cj = int((c.x + HALF) // OCC), int((c.y + HALF) // OCC)
    inside |= (ii == ci) & (jj == cj)
    ok = (ii >= 0) & (ii < n_occ) & (jj >= 0) & (jj < n_occ) & inside
    grid[jj[ok], ii[ok]] = True
occ = base64.b64encode(np.packbits(grid.ravel(), bitorder="little").tobytes()).decode()

# --- Road surface -----------------------------------------------------------------------------
# Every road merged into one surface (round joins, so junctions and bends close up cleanly), plus a
# concrete pavement band along the city streets. Cut into tiles and triangulated here, so the game
# just loads vertex and index arrays.
import struct
from shapely import constrained_delaunay_triangles

def surface(lines_w, pad):
    return unary_union([LineString(p).buffer(w * 0.5 + pad, quad_segs=3) for p, w in lines_w])

road_lines = [(r["p"], r["w"]) for r in roads]
carriageway = surface(road_lines, 0.0).simplify(0.15)
pave_lines = [(r["p"], r["w"]) for r in roads
              if not in_desert(*LineString(r["p"]).interpolate(0.5, normalized=True).coords[0])]
pavement = unary_union([LineString(p).buffer(w * 0.5 + (2.4 if w >= 8.5 else 1.0), quad_segs=3)
                        for p, w in pave_lines]).difference(carriageway).simplify(0.15)

def tiles_of(geom):
    out = {}
    n = int(math.ceil(HALF / TILE))
    for i in range(-n, n):
        for j in range(-n, n):
            cell = box(i * TILE, j * TILE, (i + 1) * TILE, (j + 1) * TILE)
            part = geom.intersection(cell)
            if part.is_empty:
                continue
            verts, index, seen = [], [], {}
            for tri in constrained_delaunay_triangles(part).geoms:
                cs = list(tri.exterior.coords)[:3]
                # Godot front faces are clockwise seen from above (+y): in x/z that is
                # counter-clockwise by the usual formula, since z points south.
                (ax, az), (bx, bz), (cx, cz) = cs
                if (bx - ax) * (cz - az) - (bz - az) * (cx - ax) < 0:
                    cs = [cs[0], cs[2], cs[1]]
                for x, z in cs:
                    k = (round(x, 2), round(z, 2))
                    if k not in seen:
                        seen[k] = len(verts)
                        verts.append(k)
                    index.append(seen[k])
            if index:
                vb = b"".join(struct.pack("<fff", x, 0.0, z) for x, z in verts)
                ib = struct.pack("<%di" % len(index), *index)
                out[f"{i},{j}"] = [base64.b64encode(vb).decode(), base64.b64encode(ib).decode()]
    return out

road_tiles = tiles_of(carriageway)
pave_tiles = tiles_of(pavement)

json.dump({"half": HALF, "spawn": spawn, "spawn_yaw": round(spawn_yaw, 4), "plateau": plateau,
           "attribution": "(c) OpenStreetMap contributors, Overture Maps Foundation (ODbL)",
           "roads": roads, "landmarks": landmarks, "buildings": buildings,
           "occ_cell": OCC, "occ_n": n_occ, "occ": occ, "tile": TILE,
           "road_tiles": road_tiles, "pave_tiles": pave_tiles},
          open(OUT, "w"), separators=(",", ":"), ensure_ascii=False)
total = sum(LineString(r["p"]).length for r in roads)
print(f"{len(roads)} roads ({total / 1000:.0f} km), {len(buildings)} buildings ({dropped} dropped), "
      f"spawn {spawn} yaw {spawn_yaw:.2f}, plateau {plateau}, {os.path.getsize(OUT) / 1e6:.1f} MB")
