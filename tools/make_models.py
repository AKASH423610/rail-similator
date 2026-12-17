"""Original low-poly models, built with Blender (bpy). Run: python3 make_models.py
Blender axes: +Y is the vehicle's forward direction (becomes -Z in Godot), Z up, origin at rail top centre."""
import bpy, math, os
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'game', 'models')
MATS = {}

def mat(name, rgb, metal=0.0, rough=0.6, emit=0.0):
    if name not in MATS:
        m = bpy.data.materials.new(name); m.use_nodes = True
        b = m.node_tree.nodes['Principled BSDF']
        lin = [((c/255+0.055)/1.055)**2.4 for c in rgb]
        b.inputs['Base Color'].default_value = (*lin, 1)
        b.inputs['Metallic'].default_value = metal
        b.inputs['Roughness'].default_value = rough
        if emit:
            b.inputs['Emission Color'].default_value = (*lin, 1)
            b.inputs['Emission Strength'].default_value = emit
        MATS[name] = m
    return MATS[name]

def mesh(verts, faces, m):
    me = bpy.data.meshes.new('m'); me.from_pydata(verts, [], faces); me.update()
    me.materials.append(m)
    o = bpy.data.objects.new('o', me); bpy.context.collection.objects.link(o)
    return o

def box(x, y, z, sx, sy, sz, m):
    v = [(x+i*sx/2, y+j*sy/2, z+k*sz/2) for i in (-1, 1) for j in (-1, 1) for k in (-1, 1)]
    f = [(0,1,3,2), (4,6,7,5), (0,4,5,1), (2,3,7,6), (0,2,6,4), (1,5,7,3)]
    return mesh(v, f, m)

def prism(profile, stations, m):
    """Loft an XZ profile along Y. stations = [(y, width_scale, top_scale)], rear to front."""
    n = len(profile); base = min(z for _, z in profile); v = []
    for y, ws, hs in stations:
        v += [(x*ws, y, base+(z-base)*hs) for x, z in profile]
    f = [(s*n+i, s*n+(i+1)%n, (s+1)*n+(i+1)%n, (s+1)*n+i) for s in range(len(stations)-1) for i in range(n)]
    f.append(tuple(range(n))[::-1]); f.append(tuple(range((len(stations)-1)*n, len(stations)*n)))
    return mesh(v, f, m)

def cyl(x, y, z, r, length, m, axis='X', n=16):
    v = []
    for s in (-length/2, length/2):
        for i in range(n):
            a = 2*math.pi*i/n; c, d = r*math.cos(a), r*math.sin(a)
            v.append({'X': (x+s, y+c, z+d), 'Y': (x+c, y+s, z+d), 'Z': (x+c, y+d, z+s)}[axis])
    f = [(i, (i+1)%n, n+(i+1)%n, n+i) for i in range(n)]
    f += [tuple(range(n))[::-1], tuple(range(n, 2*n))]
    return mesh(v, f, m)

def body(w, z0, z1, roof):
    h = w/2
    return [(-h, z0), (h, z0), (h, z1), (h*0.86, z1+roof*0.6), (h*0.45, z1+roof),
            (-h*0.45, z1+roof), (-h*0.86, z1+roof*0.6), (-h, z1)]

def bogie(y, axles, wb, r):
    dark, steel = mat('bogie', (38,38,40), 0.4), mat('wheel', (95,85,75), 0.7, 0.4)
    ys = [y + (i-(axles-1)/2)*wb for i in range(axles)]
    for yy in ys:
        cyl(0, yy, r, 0.08, 1.9, steel)
        for s in (-1, 1):
            cyl(s*0.838, yy, r, r, 0.13, steel)
            box(s*1.08, yy, r, 0.2, 0.34, 0.3, dark)
    for s in (-1, 1):
        box(s*1.05, y, r+0.22, 0.16, wb*(axles-1)+1.0, 0.22, dark)
    box(0, y, r+0.3, 2.0, 0.5, 0.2, dark)

def couplers(length, z=1.09):
    d = mat('bogie', (38,38,40), 0.4)
    for s in (-1, 1):
        box(0, s*(length/2+0.12), z, 0.3, 0.5, 0.25, d)
        box(0, s*(length/2-0.05), z, 2.6, 0.14, 0.3, d)

def pantograph(y, z):
    d = mat('panto', (60,60,65), 0.8, 0.35); red = mat('insul', (140,50,35))
    for s in (-1, 1): cyl(s*0.5, y, z+0.12, 0.07, 0.24, red, 'Z', 8)
    box(0, y, z+0.27, 1.2, 1.4, 0.07, d)
    for (y0, z0, y1, z1) in ((y-0.5, z+0.3, y+0.35, z+0.95), (y+0.35, z+0.95, y-0.1, z+1.5)):
        v = [(x, yy, zz+dz) for x in (-0.05, 0.05) for yy, zz in ((y0, z0), (y1, z1)) for dz in (0, 0.07)]
        mesh(v, [(0,1,3,2), (4,6,7,5), (0,4,5,1), (2,3,7,6), (0,2,6,4), (1,5,7,3)], d)
    box(0, y-0.1, z+1.55, 1.9, 0.12, 0.06, d)

def lamps(y, z, dx=0.45):
    for s in (-1, 1):
        cyl(s*dx, y, z, 0.13, 0.08, mat('lamp', (255,244,210), 0, 0.3, 3.0), 'Y', 10)
        cyl(s*(dx+0.45), y, z-0.7, 0.09, 0.08, mat('tail', (210,30,25), 0, 0.3, 1.5), 'Y', 8)

GLASS = lambda: mat('glass', (30,45,60), 0.5, 0.12)

def electric(name, c_main, c_band):
    """WAP-7-style Co-Co: 20.56 m over buffers, 3.15 m wide, 1.092 m wheels."""
    main, band = mat(name+'a', c_main, 0.2, 0.45), mat(name+'b', c_band, 0.2, 0.45)
    w, L = 3.15, 19.6
    prism(body(w, 1.35, 3.75, 0.45), [(-L/2, .93, .96), (-L/2+.6, 1, 1), (L/2-.6, 1, 1), (L/2, .93, .96)], main)
    for s in (-1, 1):
        box(s*(w/2+.005), 0, 2.25, .02, L-1.2, .55, band)
        for i in range(-3, 4):
            box(s*(w/2+.01), i*2.0, 3.15, .02, 1.3, .7, mat('louvre', (70,75,80), 0.4))
        for e in (-1, 1):
            box(s*(w/2+.02), e*(L/2-1.5), 3.05, .02, .8, .7, GLASS())
            box(s*(w/2+.015), e*(L/2-2.5), 2.45, .02, .7, 2.0, band)
    for e in (-1, 1):
        for s in (-1, 1): box(s*.68, e*(L/2+.005), 3.15, 1.15, .03, .85, GLASS())
        box(0, e*(L/2+.008), 2.3, 2.8, .02, .5, band)
        lamps(e*(L/2+.02), 2.3)
        box(0, e*(L/2+.1), 1.0, 2.7, .25, .35, mat('pilot', (190,40,30)))
        pantograph(e*6.2, 4.2)
        bogie(e*6.0, 3, 1.85, 0.546)
    box(0, 0, 1.0, 2.3, 6.0, 0.7, mat('under', (50,50,52), 0.3))
    box(0, 0, 4.3, 1.6, 4.5, 0.18, mat('roofgear', (110,110,112), 0.4))
    couplers(L)

def diesel(name):
    """WDM-3A-style hood unit, Co-Co."""
    main, band = mat(name+'a', (150,35,30), 0.2, 0.5), mat(name+'b', (235,200,60), 0.2, 0.5)
    box(0, 0, 1.3, 3.0, 17.2, 0.22, mat('under', (50,50,52), 0.3))
    prism(body(2.0, 1.4, 3.35, 0.3), [(-8.4, 1, 1), (3.6, 1, 1)], main)
    prism(body(3.0, 1.4, 3.7, 0.4), [(3.6, 1, 1), (6.6, 1, 1)], main)
    prism(body(2.0, 1.4, 2.7, 0.2), [(6.6, 1, 1), (8.3, .95, .97)], main)
    for s in (-1, 1):
        box(s*1.01, -2.4, 2.0, .02, 11.8, .35, band); box(s*1.51, 5.1, 2.1, .02, 2.9, .35, band)
        box(s*1.515, 5.1, 3.15, .02, 2.2, .7, GLASS())
        for i in range(10): box(s*1.015, -7.6+i*1.15, 2.75, .02, .8, .8, mat('louvre', (70,75,80), 0.4))
        box(s*1.46, 0, 2.3, .05, 16.8, .05, band)
        for i in range(9): box(s*1.46, -8.2+i*2.05, 1.85, .05, .05, .9, band)
    for y in (3.59, 6.61):
        for s in (-1, 1): box(s*.95, y, 3.25, .8, .03, .6, GLASS())
    for y in (-6, -3, 0): cyl(0, y, 3.7, .55, .12, mat('louvre', (70,75,80), 0.4), 'Z', 12)
    cyl(0, 1.8, 3.8, .28, .4, mat('bogie', (38,38,40), 0.4), 'Z', 10)
    lamps(8.33, 2.45, .3); lamps(-8.43, 2.9, .3)
    cyl(0, 0, 0.95, 0.55, 5.0, mat('under', (50,50,52), 0.3), 'Y')
    for e in (-1, 1): bogie(e*5.3, 3, 1.75, 0.546)
    couplers(17.6)

def coach(name, c_main, c_band, c_roof):
    """LHB-style coach: 23.54 m body, 3.24 m wide, bogie centres 14.9 m, 915 mm wheels."""
    main, band = mat(name+'a', c_main, 0.2, 0.45), mat(name+'b', c_band, 0.2, 0.45)
    w, L = 3.24, 23.54
    prism(body(w, 1.25, 3.55, 0.5), [(-L/2, 1, 1), (L/2, 1, 1)], main)
    prism([(-w*.4, 3.98), (w*.4, 3.98), (w*.22, 4.07), (-w*.22, 4.07)], [(-L/2+.3, 1, 1), (L/2-.3, 1, 1)], mat(name+'r', c_roof, 0.4, 0.4))
    for s in (-1, 1):
        box(s*(w/2+.005), 0, 2.75, .02, L-.1, 1.15, band)
        for i in range(10):
            box(s*(w/2+.02), -8.55+i*1.9, 2.75, .02, 1.35, .72, GLASS())
        for e in (-1, 1):
            box(s*(w/2+.02), e*10.85, 2.35, .02, .95, 2.05, mat('door', (170,175,180), 0.5, 0.4))
            box(s*(w/2+.035), e*10.85, 2.85, .02, .45, .55, GLASS())
    for e in (-1, 1):
        box(0, e*(L/2+.1), 2.45, 1.5, .2, 2.4, mat('gangway', (45,45,48)))
        bogie(e*7.45, 2, 2.56, 0.4575)
    box(0, 0, 0.95, 2.4, 7.0, 0.55, mat('under', (50,50,52), 0.3))
    couplers(L)

def vb_head(panto=False):
    """Inspired by the Vande Bharat trainset's streamlined form; not an official design."""
    white, blue = mat('vbw', (232,235,240), 0.3, 0.3), mat('vbb', (25,70,160), 0.3, 0.3)
    st = [(-11.8, 1, 1), (6.0, 1, 1), (8.3, .98, .93), (10.0, .9, .74), (11.2, .76, .53), (11.9, .55, .36)]
    prism(body(3.24, 1.0, 3.55, 0.5), st, white)
    for s in (-1, 1):
        box(s*1.625, -2.9, 2.65, .02, 17.6, 1.0, blue)
        for i in range(8): box(s*1.64, -9.6+i*1.9, 2.65, .02, 1.6, .7, GLASS())
    v = [(-1.2, 8.35, 4.01), (1.2, 8.35, 4.01), (.9, 10.6, 2.92), (-.9, 10.6, 2.92)]
    mesh([(x, y, z+.03) for x, y, z in v], [(0, 3, 2, 1)], GLASS())
    box(0, 11.92, 1.55, 1.5, .03, .28, blue); lamps(11.95, 1.85, .35)
    box(0, -11.9, 2.45, 1.6, .2, 2.4, mat('gangway', (45,45,48)))
    for e in (-1, 1): bogie(e*7.45, 2, 2.56, 0.46)
    box(0, -.5, .8, 2.9, 10.0, .5, mat('under', (50,50,52), 0.3))
    if panto: pantograph(-6, 4.0)

def wagon():
    """Open bogie freight wagon (BOXN-style)."""
    m, d = mat('rust', (120,62,40), 0.3, 0.75), mat('under', (50,50,52), 0.3)
    box(0, 0, 1.25, 3.0, 9.8, .2, d)
    for s in (-1, 1):
        box(s*1.55, 0, 2.2, .1, 9.8, 1.75, m); box(0, s*4.85, 2.2, 3.2, .1, 1.75, m)
        for i in range(7): box(s*1.62, -4.2+i*1.4, 2.2, .06, .14, 1.75, m)
    box(0, 0, 2.55, 3.0, 9.6, .25, mat('coal', (28,28,30), 0.1, 0.9))
    for e in (-1, 1): bogie(e*3.3, 2, 2.0, 0.5)
    couplers(9.8)

def house():
    box(0, 0, 1.5, 6, 7, 3, mat('wall', (222,200,165)))
    mesh([(-3.4,-3.8,3), (3.4,-3.8,3), (0,-3.8,4.8), (-3.4,3.8,3), (3.4,3.8,3), (0,3.8,4.8)],
         [(0,1,2), (3,5,4), (0,2,5,3), (1,4,5,2), (0,3,4,1)], mat('tile', (168,78,52)))
    box(3.01, 0, 1.1, .02, 1.1, 2.2, mat('wood', (90,60,40)))
    for y in (-2.2, 2.2): box(3.01, y, 1.8, .02, 1.1, 1.0, GLASS())

def block():
    box(0, 0, 6, 10, 12, 12, mat('plaster', (196,188,176)))
    for z in (2, 5, 8, 11):
        for s in (-1, 1):
            box(s*5.01, 0, z-.3, .02, 10, 1.3, GLASS()); box(0, s*6.01, z-.3, 8, .02, 1.3, GLASS())
    box(0, 0, 12.6, 3, 3, 1.2, mat('tank', (60,60,62)))

def tree():
    cyl(0, 0, 1.5, .25, 3, mat('trunk', (96,70,48)), 'Z', 6)
    g = mat('leaf', (62,112,48), 0, 0.9)
    for x, y, z, r in ((0,0,4.2,2.2), (1,.5,3.6,1.4), (-.9,-.4,3.8,1.5)):
        cyl(x, y, z, r*.8, r*1.1, g, 'Z', 7); cyl(x, y, z+r*.7, r*.45, r*.5, g, 'Z', 7)

def palm():
    cyl(0, 0, 3.5, .18, 7, mat('trunk', (96,70,48)), 'Z', 6)
    g = mat('frond', (70,128,52), 0, 0.9)
    for i in range(7):
        a = i*2*math.pi/7; c, s = math.cos(a), math.sin(a)
        mesh([(0,0,7), (2*c-.5*s, 2*s+.5*c, 7.3), (3.6*c, 3.6*s, 6.0), (2*c+.5*s, 2*s-.5*c, 7.3)],
             [(0,1,2,3), (3,2,1,0)], g)

MODELS = {
    'wap7': lambda: electric('wap', (232,232,228), (178,38,38)),
    'wag9': lambda: electric('wag', (60,120,70), (235,205,70)),
    'wdm3a': lambda: diesel('wdm'),
    'lhb': lambda: coach('lhb', (188,30,40), (205,205,208), (130,132,138)),
    'lhb_blue': lambda: coach('lhbb', (40,75,140), (150,185,220), (130,132,138)),
    'vb_head': lambda: vb_head(True),
    'vb_coach': lambda: coach('vbc', (232,235,240), (25,70,160), (150,150,155)),
    'wagon': wagon, 'house': house, 'block': block, 'tree': tree, 'palm': palm,
}
os.makedirs(OUT, exist_ok=True)
for name, fn in MODELS.items():
    bpy.ops.wm.read_factory_settings(use_empty=True); MATS.clear()
    fn()
    by_mat = {}
    for o in list(bpy.context.scene.objects): by_mat.setdefault(o.data.materials[0].name, []).append(o)
    bpy.ops.object.select_all(action='SELECT')
    bpy.context.view_layer.objects.active = bpy.context.scene.objects[0]
    bpy.ops.object.join()   # one mesh per model, one surface per material
    o = bpy.context.view_layer.objects.active; o.name = name
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.mesh.normals_make_consistent(inside=False); bpy.ops.object.mode_set(mode='OBJECT')
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name+'.glb'), export_format='GLB')
    print(name, len(o.data.polygons), 'faces')
