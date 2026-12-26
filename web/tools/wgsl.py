#!/usr/bin/env python3
"""Make Naga's WGSL legal in a browser and pack every shader, with its binding table, into one JSON file.
usage: wgsl.py wgsl_dir spv_dir ir_dir out.json"""
import glob, json, os, re, sys
wgsl, spv, ir, out = sys.argv[1:5]
ADDR = {0: 'clamp-to-edge', 1: 'clamp-to-edge', 2: 'repeat', 3: 'mirror-repeat'}
def sampler(w):   # Metal packs a constexpr sampler into one word
    mip = (w >> 13) & 3; d = dict(addressModeU=ADDR[w & 7], addressModeV=ADDR[w >> 3 & 7], addressModeW=ADDR[w >> 6 & 7],
             magFilter=['nearest', 'linear'][w >> 9 & 3], minFilter=['nearest', 'linear'][w >> 11 & 3])
    if mip: d['mipmapFilter'] = ['', 'nearest', 'linear'][mip]
    else: d['lodMaxClamp'] = 0
    if w >> 20 & 15: d['maxAnisotropy'] = (w >> 20 & 15) + 1
    return d
def unsized(code, t, seen=()):
    if re.search(r'array<[^,<>]+(<[^<>]*>)?>', t): return True
    m = re.search(r'struct %s \{(.*?)\n\}' % re.escape(t), code, re.S)
    return bool(m) and any(unsized(code, x.strip().rstrip(',')) for x in re.findall(r': (.*)', m.group(1)))
pack = {}
for path in sorted(glob.glob(wgsl + '/*.wgsl')):
    n = os.path.basename(path)[:-5]; c = open(path).read(); r = json.load(open(f'{spv}/{n}.json')); stage = r['stage'].lower()
    words = [int(x) for x in re.findall(r'^@__air_sampler_state\S* = .*?\[i64 (\d+)', open(glob.glob(f'{ir}/{n}.*.ll')[0]).read(), re.M)]
    c = c.replace('u64(', 'u32('); c = re.sub(r'\b(\d+)lu\b', r'\1u', c)
    c = re.sub(r'^    global_\d+ = array<type_\d+, \d+>\(\);\n', '', c, flags=re.M)      # threadgroup memory starts undefined in Metal
    live = [b for b in r['bindings'] if b['descriptor']]; by = {b['descriptor']['binding']: b for b in live}; first = 32 + sum(b['kind'] != 'Buffer' for b in live)
    group = 1 if stage == 'fragment' else 0; table = []
    def bind(m):
        at, kind, var, ty = int(m[1]), m[2] or '', m[3], m[4]
        if 'sampler' == ty: table.append(dict(at=at, sampler=sampler(words[at - first]))); new = f'var {var}: {ty};'
        elif at >= 32:
            store = 'storage' in ty; dim = '3d' if '3d' in ty else '2d-array' if 'array' in ty else '2d'
            if store: ty = re.sub(r'<.*>', f'<FORMAT{at},write>', ty)
            table.append(dict(at=at, tex=at - 32, dim=dim, store=store)); new = f'var {var}: {ty};'
        else:
            const = by[at]['address_space'] == 2; kind = 'uniform' if const and not unsized(c, ty) else 'storage, read' if const or stage != 'kernel' else 'storage, read_write'
            table.append(dict(at=at, buf=at, write=kind.endswith('write'))); new = f'var<{kind}> {var}: {ty};'
        return f'@group({group}) @binding({at})\n{new}'
    c = re.sub(r'@group\(0\) @binding\((\d+)\)\nvar(<[^>]*>)? (\w+): (.*);', bind, c)
    if stage == 'kernel': c = c.replace('@workgroup_size(64, 1, 1)', '@workgroup_size(SIZE)')
    point = '@location(15)' in c
    if point:   # one point → one quad, with [[point_coord]] as a varying after the shader's own
        at = 1 + max([int(x) for x in re.findall(r'@location\((\d+)\)', c) if x != '15'])
        c = re.sub(r'@location\(15\) (\w+): f32', rf'@location({at}) \1: vec2<f32>', c)
        c = c.replace('@builtin(vertex_index) param: u32', '@builtin(instance_index) param: u32, @builtin(vertex_index) corner: u32')
        c = re.sub(r'return VertexOutput\((\w+), (\w+)', r'let pc = vec2<f32>(f32(corner & 1u), f32(corner >> 1u));\n    return VertexOutput(vec4<f32>(\1.xy + (pc * 2f - 1f) * vec2<f32>(1f, -1f) * \2 / viewport.xy * \1.w, \1.zw), pc', c)
        c = '@group(0) @binding(63) var<uniform> viewport: vec4<f32>;\n' + c
    if stage == 'fragment': c = 'diagnostic(off, derivative_uniformity);\n' + c if 'enable' not in c else c
    c = re.sub(r'\n\s*\n+', '\n', c)
    pack[n] = dict(stage=stage, code=c, bind=table, **(dict(point=True) if point else {}))
json.dump(pack, open(out, 'w'), separators=(',', ':')); print(len(pack), 'shaders,', os.path.getsize(out) // 1024, 'KB')
