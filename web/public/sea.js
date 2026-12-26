// Pelagia on the web. The Swift app and its Metal shaders arrive already compiled (pelagia.wasm, shaders.json);
// this file is the ground they stand on: a tiny WASI, and Metal's calls spoken as WebGPU.

const F = [null, 'r8unorm', 'rgba8unorm', 'bgra8unorm', 'r32float', 'rgba16float', 'rgba32float', 'rg11b10ufloat', 'depth32float'];
const CMP = ['never', 'less', 'equal', 'less-equal', 'greater', 'not-equal', 'greater-equal', 'always'];
const BLEND = ['zero', 'one', 'src-alpha', 'one-minus-src-alpha'];
const TOPO = ['triangle-strip', 'line-list', 'line-strip', 'triangle-list', 'triangle-strip'];

export async function open(canvas, { base = '', say = () => {}, api = '/api/', power = 'high-performance' } = {}) {
  const adapter = await navigator.gpu?.requestAdapter({ powerPreference: power });
  if (!adapter) throw new Error('no-webgpu');
  const has = f => adapter.features.has(f), half = has('shader-f16'), wide = has('rg11b10ufloat-renderable'), clock = has('timestamp-query');
  if (!has('float32-filterable')) F[4] = 'rgba16float';
  const lost = {}, dev = await adapter.requestDevice({ requiredFeatures: ['shader-f16', 'rg11b10ufloat-renderable', 'timestamp-query', 'float32-filterable'].filter(has) });
  dev.lost.then(i => { lost.why = i.reason; say(8, 0, i.message); });
  dev.addEventListener('uncapturederror', e => say(9, 0, e.error.message));
  const [pack, wasm, spots, warm] = await Promise.all([
    fetch(base + 'shaders.json').then(r => r.json()), fetch(base + 'pelagia.wasm').then(r => { let n = 0; const seen = new TransformStream({ transform(c, k) { n += c.length; say(3, Math.min(1, n / 8.2e6) * .7); k.enqueue(c); } }); return WebAssembly.compileStreaming(new Response(r.body.pipeThrough(seen), { headers: { 'content-type': 'application/wasm' } })); }),
    fetch(base + 'spots.json').then(r => r.arrayBuffer()), fetch(base + 'pipelines.json').then(r => r.ok ? r.json() : []).catch(() => [])]);
  const ctx = canvas.getContext('webgpu'), form = navigator.gpu.getPreferredCanvasFormat();
  const p3 = matchMedia('(color-gamut: p3)').matches;
  ctx.configure({ device: dev, format: form, colorSpace: p3 ? 'display-p3' : 'srgb', alphaMode: 'opaque' });

  let mem, X; const u8 = () => new Uint8Array(mem.buffer), dv = () => new DataView(mem.buffer), utf = new TextDecoder();
  const str = p => { const m = u8(); let e = p; while (m[e]) e++; return utf.decode(m.subarray(p, e)); };

  // ── resources ──
  const obj = [null], add = o => obj.push(o) - 1, U = GPUTextureUsage, B = GPUBufferUsage, q = dev.queue;
  // formats WebGPU can't store into get the nearest one it can
  const real = (f, usage) => F[f] === 'r8unorm' ? 'rgba8unorm' : F[f] === 'rg11b10ufloat' && (usage & 2 || !wide) ? 'rgba16float' : F[f];
  const all = t => t.view ??= t.g.createView({ dimension: t.dim }), level = (t, l) => (t.levels ??= [])[l] ??= t.g.createView({ dimension: t.dim, baseMipLevel: l, mipLevelCount: 1 });
  let canvasTex = 0;

  // ── one arena per command buffer holds every setBytes ──
  const ARENA = 1 << 18, bytes = new Uint8Array(ARENA), arena = dev.createBuffer({ size: ARENA, usage: B.UNIFORM | B.STORAGE | B.COPY_DST }); let used = 0;
  const put = (src, n) => { const at = used; bytes.set(src, at); used += Math.ceil(n / 256) * 256; return { buffer: arena, offset: at, size: Math.max(16, Math.ceil(n / 16) * 16) }; };

  // ── pipelines, compiled once per shape and format ──
  const mods = {}, pipes = {}, seen = [], samplers = {};
  const source = (n, fill) => { let c = pack[n].code; for (const k in fill) c = c.replaceAll(k, fill[k]); return half ? c : c.replace(/enable f16;/, '').replaceAll('f16', 'f32').replace(/(\d)h\b/g, '$1f'); };
  const mod = (n, fill = {}) => mods[n + JSON.stringify(fill)] ??= dev.createShaderModule({ label: n, code: source(n, fill) });
  const kernelDesc = (n, fill) => ({ label: n, layout: 'auto', compute: { module: mod(n, fill), entryPoint: 'main' } });
  const drawDesc = k => { const depth = k.depth ? { depthStencil: { format: F[k.depth], depthCompare: CMP[k.cmp], depthWriteEnabled: !!k.write } } : {}; const b = { srcFactor: BLEND[k.src], dstFactor: BLEND[k.dst] };
    return { label: k.vs + '+' + k.fs, layout: 'auto', vertex: { module: mod(k.vs), entryPoint: 'main' }, fragment: { module: mod(k.fs), entryPoint: 'main', targets: [{ format: k.color, ...(k.blend ? { blend: { color: b, alpha: b } } : {}) }] },
      primitive: { topology: TOPO[k.topo], ...(k.strip ? { stripIndexFormat: 'uint32' } : {}) }, ...depth }; };
  const wrap = p => ({ p, layouts: [] }), layout = (p, g) => p.layouts[g] ??= p.p.getBindGroupLayout(g);
  const kernelPipe = (n, fill) => { const k = n + JSON.stringify(fill); return pipes[k] ??= (seen.push([n, fill]), wrap(dev.createComputePipeline(kernelDesc(n, fill)))); };
  const drawPipe = d => { const k = JSON.stringify(d); return pipes[k] ??= (seen.push([d]), wrap(dev.createRenderPipeline(drawDesc(d)))); };
  // compile everything the first frame needs side by side, before it is asked for
  let ready = 0; const jobs = warm.filter(w => w.length > 1 || w[0].color !== 'canvas' || true).map(async w => { try {
    if (w.length > 1) pipes[w[0] + JSON.stringify(w[1])] = wrap(await dev.createComputePipelineAsync(kernelDesc(w[0], w[1])));
    else { const d = { ...w[0] }; if (d.color === 'canvas') d.color = form; else if (d.color === 'rg11b10ufloat' && !wide) d.color = 'rgba16float'; pipes[JSON.stringify(d)] = wrap(await dev.createRenderPipelineAsync(drawDesc(d))); } } catch {} say(3, .7 + .3 * ++ready / warm.length); });
  await Promise.all(jobs);

  // ── mip chains: a box filter, as Metal's blit makes them ──
  const mipPipe = {}, tri = dev.createSampler({ magFilter: 'linear', minFilter: 'linear' });
  function mipFor(dim, format) { return mipPipe[dim + format] ??= (() => { const d3 = dim === '3d', arr = dim === '2d-array', T = d3 ? 'texture_3d<f32>' : arr ? 'texture_2d_array<f32>' : 'texture_2d<f32>', S = `texture_storage_${d3 ? '3d' : arr ? '2d_array' : '2d'}<${format},write>`;
    const at = (x, y, z = 0) => d3 ? `textureLoad(s,min(i*2u+vec3u(${x},${y},${z}),m),0)` : `textureLoad(s,min(i.xy*2u+vec2u(${x},${y}),m)${arr ? ',i.z' : ''},0)`;
    const sum = d3 ? '(' + [0, 1, 2, 3, 4, 5, 6, 7].map(k => at(k & 1, k >> 1 & 1, k >> 2)).join('+') + ')*.125' : `(${at(0, 0)}+${at(1, 0)}+${at(0, 1)}+${at(1, 1)})*.25`;
    return dev.createComputePipeline({ layout: 'auto', compute: { module: dev.createShaderModule({ code: `@group(0)@binding(0) var s:${T};@group(0)@binding(1) var o:${S};@compute @workgroup_size(8,8) fn main(@builtin(global_invocation_id) i:vec3u){let m=textureDimensions(s)-1u;textureStore(o,${d3 ? 'i' : arr ? 'i.xy,i.z' : 'i.xy'},${sum});}` }), entryPoint: 'main' } }); })(); }
  function mips(t) { const p = mipFor(t.dim, t.format); t.mipSets ??= Array.from({ length: t.mips - 1 }, (_, l) => dev.createBindGroup({ layout: p.getBindGroupLayout(0), entries: [{ binding: 0, resource: level(t, l) }, { binding: 1, resource: level(t, l + 1) }] }));
    pass.setPipeline(p); for (let l = 1; l < t.mips; l++) { pass.setBindGroup(0, t.mipSets[l - 1]); pass.dispatchWorkgroups(Math.ceil(Math.max(1, t.w >> l) / 8), Math.ceil(Math.max(1, t.h >> l) / 8), t.dim === '3d' ? Math.max(1, t.d >> l) : t.layers || 1); } }

  // ── encoding ──
  const prof = globalThis.PROF; let labels = [], label = '';
  let enc = null, pass = null, kind = '', cur = null, depth = [7, 0], port = [0, 0], shared = new Set(), marks = 0; const slots = [{ t: [], b: [] }, { t: [], b: [] }];
  const MARKS = 128, qs = clock && dev.createQuerySet({ type: 'timestamp', count: MARKS }), qb = clock && dev.createBuffer({ size: MARKS * 8, usage: B.QUERY_RESOLVE | B.COPY_SRC }), reads = [];
  const stamp = () => (prof && (labels[marks >> 1] = label), clock && marks < MARKS) ? { timestampWrites: { querySet: qs, beginningOfPassWriteIndex: marks++, endOfPassWriteIndex: marks++ } } : {};
  const begin = () => enc ??= dev.createCommandEncoder(), compute = () => { begin(); if (kind !== 'c') { close(); pass = enc.beginComputePass(stamp()); kind = 'c'; } }, close = () => { if (pass) { pass.end(); pass = null; kind = ''; } };
  function group(g, p, name) { const s = slots[g], entries = [];
    for (const b of pack[name].bind) { let r; if (b.sampler) r = samplers[JSON.stringify(b.sampler)] ??= dev.createSampler(b.sampler); else if (b.tex !== undefined) { const t = obj[s.t[b.tex]]; r = b.store ? level(t, 0) : all(t); } else { r = s.b[b.buf]; if (b.write && r.host) shared.add(r.host); r = { buffer: r.buffer, offset: r.offset, ...(r.size ? { size: r.size } : {}) }; } entries.push({ binding: b.at, resource: r }); }
    if (pack[name].point) entries.push({ binding: 63, resource: put(new Uint8Array(new Float32Array([...port, 0, 0]).buffer), 16) });
    if (entries.length) pass.setBindGroup(g, dev.createBindGroup({ layout: layout(p, g), entries })); }

  const web = {
    tex(f, w, h, d, layers, mips, samples, usage) { const format = real(f, usage), dim = d > 1 ? '3d' : layers ? '2d-array' : '2d';
      return add({ format, dim, w, h, d, layers, mips, g: dev.createTexture({ format, dimension: d > 1 ? '3d' : '2d', size: [w, h, d > 1 ? d : layers || 1], mipLevelCount: mips, sampleCount: samples, usage: (usage & 1 ? U.TEXTURE_BINDING : 0) | (usage & 2 ? U.STORAGE_BINDING : 0) | (usage & 4 ? U.RENDER_ATTACHMENT : 0) }) }); },
    buf(n, from, host) { const size = Math.ceil(n / 16) * 16 * (half || from || host ? 1 : 2), buffer = dev.createBuffer({ size, usage: B.STORAGE | B.INDEX | B.COPY_DST | B.COPY_SRC }); if (from) q.writeBuffer(buffer, 0, u8().slice(from, from + n)); const b = { buffer, n: size, busy: false }; if (host) b.host = b, b.at = host; return add(b); },
    drop(id) { const o = obj[id]; obj[id] = null; if (o) q.onSubmittedWorkDone().then(() => (o.g || o.buffer).destroy()); },
    kernel: n => add({ kernel: str(n) }),
    draws(vs, fs, color, depth, samples, blend, src, dst) { return add({ vs: str(vs), fs: str(fs), color: color === 7 && !wide ? 'rgba16float' : F[color], depth, blend, src, dst }); },
    compute() {},
    pass(c, r, d, clear) { begin(); close(); label = d ? 'scene' : 'post'; const t = obj[c]; pass = enc.beginRenderPass({ ...stamp(), colorAttachments: [{ view: all(t), loadOp: 'clear', storeOp: 'store' }], ...(d ? { depthStencilAttachment: { view: all(obj[d]), depthClearValue: clear, depthLoadOp: 'clear', depthStoreOp: 'discard' } } : {}) }); kind = 'r'; port = [t.w, t.h]; },
    pipe(id) { cur = obj[id]; }, depth(c, w) { depth = [c, w]; }, view(x, y, w, h) { port = [w, h]; pass.setViewport(x, y, w, h, 0, 1); }, clip(x, y, w, h) { pass.setScissorRect(x, y, w, h); },
    setTex(g, i, id) { slots[g].t[i] = id; }, setBuf(g, i, id, offset) { const b = obj[id]; slots[g].b[i] = { buffer: b.buffer, offset, host: b.host }; }, setBytes(g, i, p, n) { slots[g].b[i] = put(u8().subarray(p, p + n), n); },
    dispatch(threads, x, y, z, w, h, d) { compute(); const n = cur.kernel, fill = { SIZE: w + ', ' + h + ', ' + d }; for (const b of pack[n].bind) if (b.store) fill['FORMAT' + b.at] = obj[slots[0].t[b.tex]].format;
      if (prof) { close(); label = n; compute(); } const p = kernelPipe(n, fill); pass.setPipeline(p.p); group(0, p, n); threads ? pass.dispatchWorkgroups(Math.ceil(x / w), Math.ceil(y / h), Math.ceil(z / d)) : pass.dispatchWorkgroups(x, y, z); },
    draw(topo, start, count, index, offset) { const { vs, fs, color, depth: z, blend, src, dst } = cur; const p = drawPipe({ vs, fs, color, depth: z, cmp: depth[0], write: depth[1], blend, src, dst, topo, strip: index ? 1 : 0 }); pass.setPipeline(p.p); group(0, p, vs); group(1, p, fs);
      if (index) { pass.setIndexBuffer(obj[index].buffer, 'uint32', offset); pass.drawIndexed(count); } else if (!topo) pass.draw(4, count, 0, start); else pass.draw(count, 1, start); },
    mips(id) { if (prof) { close(); label = 'mips'; } compute(); mips(obj[id]); },
    end() { if (kind === 'r') close(); slots[0].t.length = slots[0].b.length = slots[1].t.length = slots[1].b.length = 0; },
    commit(ticket) { begin(); close(); let read = null; const host = [...shared].filter(b => !b.busy); shared = new Set();
      if (ticket && marks || host.length) { read = reads.pop() || dev.createBuffer({ size: MARKS * 8 + 1024, usage: B.MAP_READ | B.COPY_DST }); }
      const n = marks, tags = labels; labels = []; if (ticket && n) { enc.resolveQuerySet(qs, 0, n, qb, 0); enc.copyBufferToBuffer(qb, 0, read, 0, n * 8); } host.forEach((b, i) => { b.busy = true; enc.copyBufferToBuffer(b.buffer, 0, read, MARKS * 8 + i * 256, Math.min(256, b.n)); });
      if (used) q.writeBuffer(arena, 0, bytes, 0, used); const t0 = performance.now(); q.submit([enc.finish()]); enc = null; used = 0; marks = 0; api_.flying++;
      const over = (a, b) => { api_.flying--; if (ticket) X.site_done(ticket, a, b); };
      if (read) read.mapAsync(GPUMapMode.READ).then(() => { const r = read.getMappedRange(); host.forEach((b, i) => { b.busy = false; u8().set(new Uint8Array(r, MARKS * 8 + i * 256, Math.min(256, b.n)), b.at); });
        let a = 0, b = (performance.now() - t0) / 1000; if (ticket && n) { const t = new BigUint64Array(r, 0, n); let sum = 0; for (let i = 0; i < n; i += 2) { const d = Math.max(0, Number(t[i + 1] - t[i])); sum += d; if (prof) { (prof[tags[i >> 1]] ??= []).push(d / 1e6); } } a = 0; b = sum / 1e9; } read.unmap(); reads.push(read); over(a, b); }, () => {});
      else q.onSubmittedWorkDone().then(() => over(0, (performance.now() - t0) / 1000), () => {}); },
    canvas(size) { const g = ctx.getCurrentTexture(), d = dv(); d.setInt32(size, g.width, true); d.setInt32(size + 4, g.height, true); const t = { g, w: g.width, h: g.height, dim: '2d', format: form }; if (canvasTex) obj[canvasTex] = t; else canvasTex = add(t); return canvasTex; },
    load(ticket, url) { const u = new URL(str(url)); fetch(api + (u.host.startsWith('marine') ? 'marine' : 'weather')).then(r => { if (!r.ok) throw 0; return r.arrayBuffer(); }).then(b => { const p = X.site_alloc(b.byteLength); u8().set(new Uint8Array(b), p); X.site_loaded(ticket, p, b.byteLength); }, () => X.site_loaded(ticket, 0, 0)); },
    say(what, v, text) { say(what, v, text ? str(text) : ''); },
  };

  // ── just enough of an operating system: a clock, some randomness, and one file ──
  const files = { 'app/spots.json': new Uint8Array(spots) }, dirs = ['', 'app', 'app/Shaders'], fds = { 3: { path: '' } }; let nextFd = 4; const norm = p => p.split('/').filter(x => x && x !== '.').join('/');
  const E = { bad: 8, none: 44 }, stat = (p, path) => { const d = dv(); for (let i = 0; i < 64; i += 8) d.setBigUint64(p + i, 0n, true); const f = files[path]; d.setUint8(p + 16, f ? 4 : 3); d.setBigUint64(p + 24, 1n, true); d.setBigUint64(p + 32, BigInt(f ? f.length : 0), true); return 0; };
  const ok = () => 0, wasi = {
    args_sizes_get: (n, s) => { dv().setUint32(n, 1, true); dv().setUint32(s, 8, true); return 0; }, args_get: (v, b) => { dv().setUint32(v, b, true); u8().set(new TextEncoder().encode('pelagia\0'), b); return 0; },
    environ_sizes_get: (n, s) => { dv().setUint32(n, 0, true); dv().setUint32(s, 0, true); return 0; }, environ_get: ok,
    clock_time_get: (id, _, p) => { dv().setBigUint64(p, id ? BigInt(Math.round(performance.now() * 1e6)) : BigInt(Date.now()) * 1000000n, true); return 0; }, clock_res_get: (_, p) => { dv().setBigUint64(p, 1000n, true); return 0; },
    random_get: (p, n) => { crypto.getRandomValues(u8().subarray(p, p + n)); return 0; }, proc_exit: c => { throw new Error('exit ' + c); }, sched_yield: ok,
    fd_write: (fd, v, n, out) => { const d = dv(); let s = '', t = 0; for (let i = 0; i < n; i++) { const a = d.getUint32(v + i * 8, true), l = d.getUint32(v + i * 8 + 4, true); s += utf.decode(u8().subarray(a, a + l)); t += l; } d.setUint32(out, t, true); if (s.trim()) say(fd === 2 ? 9 : 4, 0, s); return 0; },
    fd_prestat_get: (fd, p) => { if (fd !== 3) return E.bad; dv().setUint32(p, 0, true); dv().setUint32(p + 4, 1, true); return 0; }, fd_prestat_dir_name: (fd, p) => { u8()[p] = 47; return 0; },
    path_open: (fd, _, p, n, o, r1, r2, fl, out) => { const path = norm(fds[fd].path + '/' + utf.decode(u8().subarray(p, p + n))); if (!files[path] && !dirs.includes(path)) return E.none; fds[nextFd] = { path, at: 0 }; dv().setUint32(out, nextFd++, true); return 0; },
    path_filestat_get: (fd, _, p, n, out) => { const path = norm(fds[fd].path + '/' + utf.decode(u8().subarray(p, p + n))); return files[path] || dirs.includes(path) ? stat(out, path) : E.none; }, path_readlink: () => 28,
    fd_filestat_get: (fd, p) => fds[fd] ? stat(p, fds[fd].path) : E.bad, fd_fdstat_get: (fd, p) => { if (fd > 2 && !fds[fd]) return E.bad; const d = dv(); d.setUint8(p, fd < 3 ? 2 : files[fds[fd].path] ? 4 : 3); d.setUint16(p + 2, 0, true); d.setBigUint64(p + 8, ~0n, true); d.setBigUint64(p + 16, ~0n, true); return 0; }, fd_fdstat_set_flags: ok,
    fd_read: (fd, v, n, out) => { const f = fds[fd], b = f && files[f.path]; if (!b) return E.bad; const d = dv(); let t = 0; for (let i = 0; i < n; i++) { const a = d.getUint32(v + i * 8, true), l = d.getUint32(v + i * 8 + 4, true), c = b.subarray(f.at, f.at + l); u8().set(c, a); f.at += c.length; t += c.length; } d.setUint32(out, t, true); return 0; },
    fd_seek: (fd, off, w, out) => { const f = fds[fd]; if (!f) return 70; f.at = Number(off) + (w === 1 ? f.at : w === 2 ? files[f.path].length : 0); dv().setBigUint64(out, BigInt(f.at), true); return 0; },
    fd_readdir: (fd, p, n, c, out) => { dv().setUint32(out, 0, true); return 0; }, fd_close: fd => { delete fds[fd]; return 0; },
  };
  const wasiAll = new Proxy(wasi, { get: (t, k) => t[k] || (() => 52) }), imports = { web, wasi_snapshot_preview1: {} };
  for (const i of WebAssembly.Module.imports(wasm)) if (i.module === 'wasi_snapshot_preview1') imports.wasi_snapshot_preview1[i.name] = wasiAll[i.name];

  const api_ = { flying: 0, dev, lost, seen: () => seen.map(w => w.length > 1 ? w : [{ ...w[0], color: w[0].color === form ? 'canvas' : w[0].color }]), form };
  const inst = await WebAssembly.instantiate(wasm, imports); X = inst.exports; mem = X.memory; X._initialize?.();
  api_.start = eco => X.site_start(canvas.width, canvas.height, eco ? 1 : 0, form === 'rgba8unorm' ? 1 : 0);
  api_.warm = n => X.site_warm(n); api_.frame = t => X.site_frame(t); api_.time = m => X.site_time(['now', 'sunrise', 'midday', 'golden', 'dusk', 'night'].indexOf(m)); api_.sun = () => X.site_sun(); api_.report = () => X.site_report();
  return api_;
}
