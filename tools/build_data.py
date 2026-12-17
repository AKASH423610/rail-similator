"""Build game/data/map.json from open datasets. Usage: python3 build_data.py <data_dir>"""
import json, math, sys, os, collections, shapefile
from shapely.geometry import shape, LineString, Point
from shapely.ops import unary_union

D = sys.argv[1]
OUT = os.path.join(os.path.dirname(__file__), '..', 'game', 'data', 'map.json')
load = lambda n: json.load(open(os.path.join(D, n)))['features']

def km(a, b):
    return math.hypot((b[0]-a[0])*111.32*math.cos(math.radians((a[1]+b[1])/2)), (b[1]-a[1])*110.57)

rd = lambda c: [[round(x, 4), round(y, 4)] for x, y in c]
parts = lambda g: list(getattr(g, 'geoms', [g]))

# States and union territories
UT = {'Andaman & Nicobar', 'Chandigarh', 'Dadra and Nagar Haveli and Daman and Diu', 'Delhi',
      'Jammu & Kashmir', 'Ladakh', 'Lakshadweep', 'Puducherry'}
sf = shapefile.Reader(os.path.join(D, 'maps/States/Admin2'))
states, geoms = [], []
for sr in sf.shapeRecords():
    name, g = sr.record[0], shape(sr.shape.__geo_interface__).buffer(0)
    geoms.append(g)
    polys = [p for p in parts(g.simplify(0.025)) if p.area > 0.002] or [max(parts(g), key=lambda p: p.area)]
    states.append({'name': name, 'ut': name in UT, 'polys': [rd(p.exterior.coords) for p in polys]})
assert len(states) == 36 and sum(s['ut'] for s in states) == 8
india = unary_union(geoms)
area = india.buffer(0.15)

def clipped(fn, tol):
    out = []
    for f in load(fn):
        g = shape(f['geometry']).intersection(area)
        for p in parts(g):
            if p.geom_type == 'LineString' and p.length > 0.05:
                out.append(rd(p.simplify(tol).coords))
    return out

# Rail graph: join vertices, stitch small gaps, compress degree-2 chains into edges
ids, pts, adj = {}, [], collections.defaultdict(set)
def node(p):
    k = (round(p[0], 3), round(p[1], 3))
    if k not in ids:
        ids[k] = len(pts); pts.append((round(p[0], 5), round(p[1], 5)))
    return ids[k]
for f in load('ne_10m_railroads.geojson'):
    for l in parts(shape(f['geometry'])):
        if not l.intersects(area): continue
        c = list(l.coords)
        for a, b in zip(c, c[1:]):
            i, j = node(a), node(b)
            if i != j: adj[i].add(j); adj[j].add(i)

grid = collections.defaultdict(list)
for i, p in enumerate(pts): grid[(int(p[0]*10), int(p[1]*10))].append(i)
def near(p, r=1):
    for dx in range(-r, r+1):
        for dy in range(-r, r+1):
            yield from grid.get((int(p[0]*10)+dx, int(p[1]*10)+dy), [])

stitched = 0
for i in [i for i in list(adj) if len(adj[i]) == 1]:
    reach = {i}; fr = [i]
    for _ in range(12):
        fr = [m for n in fr for m in adj[n] if m not in reach]; reach.update(fr)
    c = [(km(pts[i], pts[j]), j) for j in near(pts[i]) if j not in reach and j in adj]
    if c and min(c)[0] < 4.0:
        j = min(c)[1]; adj[i].add(j); adj[j].add(i); stitched += 1

seen, comps = set(), []
for s in adj:
    if s in seen: continue
    st, comp = [s], []; seen.add(s)
    while st:
        n = st.pop(); comp.append(n)
        for m in adj[n]:
            if m not in seen: seen.add(m); st.append(m)
    comps.append(comp)
main = set(max(comps, key=len))

MAJOR = """NDLS DLI NZM BCT CSTM LTT BDTS HWH SDAH KOAA MAS MS SBC YPR SC HYB ADI BRC ST PUNE NGP BPL ET JBP GWL JHS AGC MTJ
KOTA JP AII JU BKN JSM UDZ LKO CNB ALD BSB GKP PNBE GAYA DHN RNC TATA ASN NJP GHY DBRG DMV AGTL NHLN JRBM MNDP BBS CTC PURI VSKP BZA TPTY NLR
GNT WL KZJ CBE MDU TPJ SA ERS TVC CLT CAPE MAQ MYS UBL BGM MAO VSG R BSP RIG JAT SVDK UHP PTKC ASR LDH JUC UMB CDG KLK SML DDN HW RK HSR RE
FZR BTI ANVT DR KYN PNVL RN SWV SUR WR AK BSL MMR NK AWB NED GDG GTL RU DMM SBP ROU JSG KUR PDY DADN VAPI DWK RJT BVC VRL GIMB BHUJ PLG INDB UJN
BHRB RTM MDGR STA KTE REWA MFP DBG SPJ BJU KIR MLDT APDJ NBQ RNY LMG TSK SCL""".split()

raw = {f['properties']['code']: f for f in load('railways/stations.json')}
MANUAL = {'NHLN': ('Naharlagun', [93.69, 27.10]), 'MNDP': ('Mendipathar', [90.67, 25.92])}
for c, (n, p) in MANUAL.items():
    raw[c] = {'properties': {'code': c, 'name': n}, 'geometry': {'coordinates': p}}
trains = [f['geometry']['coordinates'] for f in load('railways/trains.json') if f['geometry']]
approx = set()
def nearest_main(p, r):
    c = [(km(p, pts[j]), j) for j in near(p, r) if j in main]
    return min(c) if c else (1e9, None)

# Link important stations that the simplified line data misses, via timetable station-to-station paths
linked = []
for code in MAJOR:
    if code not in raw or not raw[code]['geometry']: continue
    p = raw[code]['geometry']['coordinates']
    if nearest_main(p, 1)[0] < 6.0: continue
    best = None
    for c in trains:
        for i, q in enumerate(c):
            if km(p, q) > 1.0: continue
            for step in (1, -1):
                path, length, k = [p], 0.0, i + step
                while 0 <= k < len(c) and length < 250:
                    length += km(path[-1], c[k]); path.append(c[k])
                    d, j = nearest_main(c[k], 1)
                    if d < 4.0:
                        if not best or length < best[0]: best = (length, path, j)
                        break
                    k += step
    if not best:
        d, j = nearest_main(p, 15)
        if d > 150: continue
        best = (d, [p], j)
    chain = [node(q) for q in best[1]] + [best[2]]
    for a, b in zip(chain, chain[1:]):
        if a != b:
            adj[a].add(b); adj[b].add(a); approx.add(frozenset((a, b)))
    main.update(chain); linked.append(code)
    for n in chain: grid[(int(pts[n][0]*10), int(pts[n][1]*10))].append(n)

# Stations snapped to the main network
stations = []
for code, f in raw.items():
    if not f['geometry']: continue
    p = f['geometry']['coordinates']
    d, j = nearest_main(p, 1)
    if d < 6.0:
        stations.append({'code': code, 'name': f['properties']['name'].title(), 'node': j, 'real': p})
by_code = {s['code']: s for s in stations}
for c in MAJOR:
    if c in by_code: by_code[c]['major'] = 1
missing = [c for c in MAJOR if c not in by_code]
print('approx links for', linked)


# Repair missing corridors (e.g. Konkan Railway): where the graph route is far longer than the
# timetable distance, add the missing station-to-station pieces of that train's path.
import heapq
def graph_km(a, b, limit):
    dist = {a: 0.0}; q = [(0.0, a)]
    while q:
        d, n = heapq.heappop(q)
        if n == b: return d
        if d > dist[n]: continue
        for x in adj[n]:
            nd = d + km(pts[n], pts[x])
            if nd <= limit and nd < dist.get(x, 1e9): dist[x] = nd; heapq.heappush(q, (nd, x))
    return 1e9

majorset = {c for c in MAJOR if c in by_code}
pairs = {}
for f in load('railways/trains.json'):
    pr = f['properties']; a, b, t = pr['from_station_code'], pr['to_station_code'], pr['distance']
    if a in majorset and b in majorset and a != b and t and f['geometry']:
        k = tuple(sorted((a, b)))
        if k not in pairs or t < pairs[k][0]: pairs[k] = (t, f['geometry']['coordinates'])
repaired, added = [], 0
for (a, b), (t, line) in sorted(pairs.items(), key=lambda kv: kv[1][0]):
    if graph_km(by_code[a]['node'], by_code[b]['node'], t * 1.25 + 15) < 1e9: continue
    chain = []
    for q in line:
        d, j = nearest_main(q, 1)
        n = j if d < 2.5 else node(q)
        if not chain or chain[-1] != n: chain.append(n)
    for x, y in zip(chain, chain[1:]):
        L = km(pts[x], pts[y])
        if L < 90 and graph_km(x, y, L * 1.25 + 3) >= 1e9:
            adj[x].add(y); adj[y].add(x); approx.add(frozenset((x, y))); added += 1
    for n in chain:
        if n not in main: main.add(n); grid[(int(pts[n][0]*10), int(pts[n][1]*10))].append(n)
    repaired.append(a + '-' + b)
print('corridor repairs', len(repaired), 'segments', added, repaired)

# compress
keep = {n for n in main if len(adj[n]) != 2} | {s['node'] for s in stations if s.get('major')}
if not keep: keep = {next(iter(main))}
remap = {}
def nid(n):
    if n not in remap: remap[n] = len(remap)
    return remap[n]
edges, done = [], set()
for s in sorted(keep):
    for m in adj[s]:
        if (s, m) in done: continue
        chain = [s, m]; done.add((s, m))
        while chain[-1] not in keep:
            nxt = [x for x in adj[chain[-1]] if x != chain[-2]]
            chain.append(nxt[0])
        done.add((chain[-1], chain[-2]))
        edges.append([nid(chain[0]), nid(chain[-1]), rd(pts[n] for n in chain),
                      int(any(frozenset(x) in approx for x in zip(chain, chain[1:])))])

majors = [{'code': s['code'], 'name': s['name'], 'node': nid(s['node']), 'p': list(pts[s['node']]), 'real': s['real']}
          for s in stations if s.get('major')]
for m in majors:
    pt = Point(m.pop('real'))
    m['state'] = states[min(range(36), key=lambda i: geoms[i].distance(pt))]['name']
halts = []
for f in load('railways/stations.json'):
    if f['geometry']:
        p = f['geometry']['coordinates']
        halts.append([round(p[0], 4), round(p[1], 4), f['properties']['name'].title(), f['properties']['code']])

json.dump({'states': states, 'edges': edges, 'majors': sorted(majors, key=lambda m: m['name']),
           'halts': halts, 'rivers': clipped('ne_10m_rivers_lake_centerlines.geojson', 0.005),
           'coast': clipped('ne_coast.geojson', 0.005)}, open(OUT, 'w'), separators=(',', ':'))
print('components', sorted(map(len, comps), reverse=True)[:6], 'stitched', stitched)
print('nodes', len(remap), 'edges', len(edges), 'majors', len(majors), 'halts', len(halts), 'missing', missing)
print('states with a selectable station', len({m['state'] for m in majors}))
print('without:', [s['name'] for s in states if s['name'] not in {m['state'] for m in majors}])
