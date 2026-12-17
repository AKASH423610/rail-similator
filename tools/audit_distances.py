"""Compare shortest-path distance in map.json with timetable distances. Usage: audit_distances.py <data_dir>"""
import json, math, sys, os, heapq, collections
D = sys.argv[1]
m = json.load(open(os.path.join(os.path.dirname(__file__), '..', 'game/data/map.json')))
def km(a, b): return math.hypot((b[0]-a[0])*111.32*math.cos(math.radians((a[1]+b[1])/2)), (b[1]-a[1])*110.57)
adj = collections.defaultdict(list)
for a, b, l, _ in m['edges']:
    d = sum(map(km, l, l[1:])); adj[a].append((b, d)); adj[b].append((a, d))
maj = {s['code']: s['node'] for s in m['majors']}
def dij(s):
    dist = {s: 0}; q = [(0, s)]
    while q:
        d, n = heapq.heappop(q)
        if d > dist[n]: continue
        for x, w in adj[n]:
            if d+w < dist.get(x, 1e9): dist[x] = d+w; heapq.heappush(q, (d+w, x))
    return dist
cache, rows = {}, {}
for f in json.load(open(os.path.join(D, 'railways/trains.json')))['features']:
    p = f['properties']; a, b, t = p['from_station_code'], p['to_station_code'], p['distance']
    if a in maj and b in maj and a != b and t:
        k = tuple(sorted((a, b)))
        rows[k] = min(rows.get(k, 1e9), t)
r = []
for (a, b), t in rows.items():
    cache.setdefault(a, dij(maj[a]))
    g = cache[a].get(maj[b], 1e9)
    r.append((g/t, a, b, round(g), t))
good = sum(0.85 < x[0] < 1.15 for x in r)
print(f'{len(r)} station pairs; within 15% of timetable: {good} ({100*good/len(r):.0f}%); over 1.3x: {sum(x[0]>1.3 for x in r)}')
for x in sorted([x for x in r if x[0] > 1.3 and x[4] < 700], key=lambda x: -x[0])[:40]: print('  %.1f %s-%s map %d timetable %d' % x)
