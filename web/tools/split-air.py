#!/usr/bin/env python3
"""Turn one Metal AIR module (what Apple's compiler makes of ../Shaders) into one small LLVM module per shader.
usage: split-air.py pelagia.air outdir      needs: pip install llvmlite"""
import os, re, sys
import llvmlite.binding as llvm

llvm.initialize_native_target(); llvm.initialize_native_asmprinter()
UNROLL = {'bakeNoise'}   # loops nested in a way Naga can't follow: lay the short ones out flat
src, out = sys.argv[1], sys.argv[2]
text = str(llvm.parse_bitcode(open(src, 'rb').read()))   # modern LLVM upgrades typed pointers on the way in
os.makedirs(out, exist_ok=True)
NAME = r'@("?[\w.$]+"?)'
defs = {}
def grab(m):
    defs[re.search(NAME + r'\s*\(', m.group(0)).group(1)] = m.group(0)
    return ''
rest = re.sub(r'^define [^\n]*\{\n.*?^\}\n', grab, text, flags=re.M | re.S)
# [[point_coord]] has no WGSL twin either: make it an ordinary input that the host's quads fill in
rest = re.sub(r'!"air\.point_coord"', '!"air.fragment_input", !"user(pc)", !"air.center", !"air.no_perspective"', rest)
nodes = dict(re.findall(r'^(!\d+) = (.*)$', rest, flags=re.M))
stages = {}
for stage in ('kernel', 'vertex', 'fragment'):
    m = re.search(r'^!air\.%s = !\{(.*)\}$' % stage, rest, flags=re.M)
    for n in re.findall(r'!\d+', m.group(1)) if m else []:
        stages[re.search(NAME, nodes[n]).group(1)] = (stage, n)

def unroll(ll):
    m = llvm.parse_assembly(ll)
    tm = llvm.Target.from_default_triple().create_target_machine()
    pb = llvm.create_pass_builder(tm, llvm.create_pipeline_tuning_options(speed_level=2))
    pm = llvm.create_new_module_pass_manager()
    for p in ('loop_simplify', 'lcssa', 'loop_unroll', 'sccp', 'simplify_cfg', 'aggressive_dce'):
        getattr(pm, f'add_{p}_pass')()
    pm.run(m, pb)
    return str(m)

LINE = 256   # values in each scratch buffer: one FFT line (N in 20_Ocean.metal)
def join_scratch(ll):
    """SPIR-V can't choose between two threadgroup buffers through a pointer. Where a shader ping-pongs between a pair,
    put them end to end in one buffer and choose an offset instead."""
    sel = re.compile(r'^  %(\S+) = select i1 (\S+), ptr addrspace\(3\) (%\d+), ptr addrspace\(3\) (%\d+)$', re.M)
    pairs = {tuple(sorted(m.group(3, 4), key=lambda v: int(v[1:]))) for m in sel.finditer(ll)}
    if not pairs: return ll
    (a, b), = pairs
    elem = re.search(r'getelementptr [^\n]*?(%struct[\w.]*), ptr addrspace\(3\) ' + re.escape(a) + ',', ll).group(1)
    names = [m.group(1) for m in sel.finditer(ll)]
    def pick(m):
        d, c, x, y = m.groups()
        return (f'  %at{d} = select i1 {c}, i64 {LINE if x == b else 0}, i64 {LINE if y == b else 0}\n'
                f'  %swap{d} = getelementptr inbounds {elem}, ptr addrspace(3) {a}, i64 %at{d}')
    ll = sel.sub(pick, ll)
    for d in names: ll = re.sub(r'%' + re.escape(d) + r'(?![\w.])(?=[,)\s])', '%swap' + d, ll)
    return ll

for f, (stage, node) in stages.items():
    keep, todo = [], [f]
    while todo:
        x = todo.pop()
        if x in keep or x not in defs: continue
        keep.append(x); todo += [c for c in re.findall(NAME, defs[x]) if c in defs]
    t = rest
    for s in ('kernel', 'vertex', 'fragment'):
        t = re.sub(r'^!air\.%s = .*\n' % s, '!air.%s = !{%s}\n' % (s, node) if s == stage else '', t, flags=re.M)
    for g, (s, n) in stages.items():
        if g != f: t = re.sub(r'^%s = .*\n' % re.escape(n), '%s = !{}\n' % n, t, flags=re.M)
    at = re.search(r'^(declare|attributes|!)', t, flags=re.M).start()
    code = '\n'.join(defs[k] for k in keep)
    used = set(re.findall(NAME, code))
    ll = '\n'.join(l for l in (t[:at] + code + '\n' + t[at:]).split('\n')
                   if not l.startswith('declare') or re.search(NAME + r'\s*\(', l).group(1) in used)
    if f in UNROLL: ll = unroll(ll)
    ll = join_scratch(ll)
    open(os.path.join(out, f'{f}.{stage}.ll'), 'w').write(ll)
print(len(stages), 'shaders', file=sys.stderr)
