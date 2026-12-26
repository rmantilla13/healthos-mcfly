// Shared by every body: smoothing a surface, working out its light and breath, and writing the glTF file the viewer reads.
export const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
export const add = (a, b, s = 1) => [a[0] + b[0] * s, a[1] + b[1] * s, a[2] + b[2] * s];
export const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
export const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
export const unit = (a) => { const l = Math.hypot(a[0], a[1], a[2]) || 1; return [a[0] / l, a[1] / l, a[2] / l]; };
export const smooth = (lo, hi, x) => { const t = Math.min(1, Math.max(0, (x - lo) / (hi - lo))); return t * t * (3 - 2 * t); };

export function normalsOf(v, tris) {
  const n = v.map(() => [0, 0, 0]);
  for (const [a, b, c] of tris) { const f = cross(sub(v[b], v[a]), sub(v[c], v[a])); for (const i of [a, b, c]) n[i] = add(n[i], f); }
  return n.map(unit);
}
export function neighbours(count, tris) {
  const near = Array.from({ length: count }, () => new Set());
  for (const [a, b, c] of tris) { near[a].add(b).add(c); near[b].add(a).add(c); near[c].add(a).add(b); }
  return near.map((s) => [...s]);
}
const middle = (v, ids) => { const m = [0, 0, 0]; for (const j of ids) { m[0] += v[j][0]; m[1] += v[j][1]; m[2] += v[j][2]; } return m.map((x) => x / ids.length); };
/** Relax the surface by `amount[i]` (0 to 1). `keep`: push back out after each pull, so a limb doesn't thin. */
export function relax(v, near, times, amount, keep = true) {
  const some = [...v.keys()].filter((i) => amount[i] > 0);
  for (let t = 0; t < times; t++) for (const s of keep ? [0.5, -0.52] : [0.5]) { const to = some.map((i) => add(v[i], sub(middle(v, near[i]), v[i]), s * amount[i])); some.forEach((i, k) => (v[i] = to[k])); }
}
/** Fill hollows only, as cloth stretched over them would. */
export function stretch(v, tris, near, times, amount) {
  const some = [...v.keys()].filter((i) => amount[i] > 0);
  let n = normalsOf(v, tris);
  for (let t = 0; t < times; t++) { if (t % 10 === 9) n = normalsOf(v, tris); const to = some.map((i) => add(v[i], n[i], Math.max(0, dot(sub(middle(v, near[i]), v[i]), n[i])) * 0.9 * amount[i])); some.forEach((i, k) => (v[i] = to[k])); }
}

/** Solve a small set of linear equations (Gauss, with the largest pivot). */
function solve(m, y) {
  const n = y.length, a = m.map((r, i) => [...r, y[i]]);
  for (let c = 0; c < n; c++) { const best = a.slice(c).reduce((b, r, i) => (Math.abs(r[c]) > Math.abs(a[b][c]) ? c + i : b), c); [a[c], a[best]] = [a[best], a[c]]; for (let r = 0; r < n; r++) if (r !== c) { const f = a[r][c] / a[c][c]; for (let k = c; k <= n; k++) a[r][k] -= f * a[c][k]; } }
  return a.map((r, i) => r[n] / r[i]);
}
/** Replace a feature with the smooth dome or dip that fits the skin around it. `wide`: its radius across and up, in metres; `only`: the points it may use. */
export function patch(v, at, facing, wide, only) {
  const z = unit(facing), x = unit(cross([0, 1, 0], z)), y = cross(z, x), terms = (s, t) => [1, s, t, s * s, s * t, t * t];
  const local = only.map((i) => { const d = sub(v[i], at); return [i, dot(d, x), dot(d, y), dot(d, z)]; }).filter(([, s, t, h]) => Math.hypot(s / wide[0], t / wide[1]) < 1.8 && Math.abs(h) < 0.06);
  const m = Array.from({ length: 6 }, () => new Array(6).fill(0)), b = new Array(6).fill(0);
  for (const [, s, t, h] of local) { const w = smooth(0.7, 1.15, Math.hypot(s / wide[0], t / wide[1])), q = terms(s, t); for (let i = 0; i < 6; i++) { b[i] += w * q[i] * h; for (let j = 0; j < 6; j++) m[i][j] += w * q[i] * q[j]; } }
  const c = solve(m, b);
  for (const [i, s, t, h] of local) { const keep = smooth(0.55, 1.15, Math.hypot(s / wide[0], t / wide[1])); v[i] = add(v[i], z, (terms(s, t).reduce((a, q, k) => a + q * c[k], 0) - h) * (1 - keep)); }
}
/** Drop the triangles `gone` says, and close every hole left with a cap. */
export function close(v, tris, gone) {
  const kept = tris.filter((t) => !gone(t)), edge = new Set(kept.flatMap(([a, b, c]) => [`${a},${b}`, `${b},${c}`, `${c},${a}`])), next = new Map();
  for (const e of edge) { const [a, b] = e.split(',').map(Number); if (!edge.has(`${b},${a}`)) next.set(b, a); }
  let holes = 0;
  while (next.size) { const loop = []; for (let i = next.keys().next().value; next.has(i); ) { loop.push(i); const n = next.get(i); next.delete(i); i = n; } v.push(middle(v, loop)); loop.forEach((a, k) => kept.push([a, loop[(k + 1) % loop.length], v.length - 1])); holes++; }
  // Points nothing uses any more would only add weight.
  const used = [...new Set(kept.flat())].sort((a, b) => a - b), to = new Map(used.map((o, i) => [o, i]));
  return { v: used.map((i) => v[i]), tris: kept.map((t) => t.map((i) => to.get(i))), from: used, holes };
}

/** 0 to 1 for each point: how much open air it sees, from the body as blocks (1 cm, or `CELL`) and 72 looks out, each `reach` far.
 * A wall further off shades less, unless `any` wall counts the same. */
export function openness(v, n, tris, near, CELL = 0.01, reach = 0.3, any = false) {
  const lo = [0, 1, 2].map((k) => Math.min(...v.map((p) => p[k])) - 3 * CELL), size = [0, 1, 2].map((k) => Math.ceil((Math.max(...v.map((p) => p[k])) + 3 * CELL - lo[k]) / CELL));
  const grid = new Uint8Array(size[0] * size[1] * size[2]);
  const cell = (x, y, z) => { const a = Math.floor((x - lo[0]) / CELL), b = Math.floor((y - lo[1]) / CELL), c = Math.floor((z - lo[2]) / CELL); return a < 0 || b < 0 || c < 0 || a >= size[0] || b >= size[1] || c >= size[2] ? -1 : a + size[0] * (b + size[1] * c); };
  for (const [a, b, c] of tris) { const e = sub(v[b], v[a]), f = sub(v[c], v[a]), m = Math.ceil(Math.max(Math.hypot(...e), Math.hypot(...f)) / (CELL * 0.6)) || 1; for (let i = 0; i <= m; i++) for (let j = 0; j <= m - i; j++) grid[cell(...add(add(v[a], e, i / m), f, j / m))] = 1; }
  const LOOKS = Array.from({ length: 72 }, (_, i) => { const y = 1 - ((i + 0.5) / 72) * 2, a = i * 2.399963, r = Math.sqrt(1 - y * y); return [r * Math.cos(a), y, r * Math.sin(a)]; });
  let open = v.map((p, i) => {
    let seen = 0, all = 0;
    for (const d of LOOKS) {
      const c = dot(d, n[i]);
      if (c <= 0.05) continue;
      all += c;
      let hit = 0;
      for (let t = 2.4 * CELL; t < reach; t += CELL) { const k = cell(p[0] + n[i][0] * 1.2 * CELL + d[0] * t, p[1] + n[i][1] * 1.2 * CELL + d[1] * t, p[2] + n[i][2] * 1.2 * CELL + d[2] * t); if (k < 0) break; if (grid[k]) { hit = any ? 1 : 1 - t / reach; break; } }
      seen += c * (1 - hit);
    }
    return seen / all;
  });
  for (let t = 0; t < 3; t++) open = open.map((o, i) => (o + near[i].reduce((s, j) => s + open[j], 0) / near[i].length) / 2);
  return open;
}

/** The nearest skin to a place, and the front-most skin around an (x, y). */
export const nearest = (v, q) => v.reduce((m, p, i) => (Math.hypot(...sub(p, q)) < Math.hypot(...sub(v[m], q)) ? i : m), 0);
export const frontOf = (v, x, y, r = 0.025) => { let best = -1, score = -Infinity; v.forEach((p, i) => { const d = Math.hypot(p[0] - x, p[1] - y); if (d < r && p[2] - d > score) { best = i; score = p[2] - d; } }); return best; };

/**
 * The file: standard glTF, metres, y up, facing +z, feet on y = 0. `breath` and `spots` as the viewer needs them:
 * breath[i] 0 to 1, how much a point moves out as the ribs fill; spots { name: point index }, where a reading points.
 */
export function glb({ v, tris, breath, spots, note }) {
  const near = neighbours(v.length, tris), n = normalsOf(v, tris), open = openness(v, n, tris, near);
  const lo = [0, 1, 2].map((k) => Math.min(...v.map((p) => p[k]))), hi = [0, 1, 2].map((k) => Math.max(...v.map((p) => p[k])));
  const mid = lo.map((x, k) => (x + hi[k]) / 2), half = Math.max(...lo.map((x, k) => (hi[k] - x) / 2)), step = (p, k) => Math.round(((p[k] - mid[k]) / half) * 32767);
  const pos = Buffer.alloc(v.length * 8), nor = Buffer.alloc(v.length * 4), col = Buffer.alloc(v.length * 4), idx = Buffer.alloc(tris.length * 6);
  v.forEach((p, i) => { for (let k = 0; k < 3; k++) { pos.writeInt16LE(step(p, k), i * 8 + k * 2); nor.writeInt8(Math.round(n[i][k] * 127), i * 4 + k); } col.set([open[i] * 255, breath[i] * 255, 0, 255].map(Math.round), i * 4); });
  tris.flat().forEach((x, i) => idx.writeUInt16LE(x, i * 2));
  const round = (p) => p.map((x) => +x.toFixed(4)), bin = Buffer.concat([pos, nor, col, idx]);
  let off = 0;
  const view = (b, target, byteStride) => { const o = { buffer: 0, byteOffset: off, byteLength: b.length, target, ...(byteStride ? { byteStride } : {}) }; off += b.length; return o; };
  const json = {
    asset: { version: '2.0', generator: 'healthOS', copyright: note },
    extensionsUsed: ['KHR_mesh_quantization'], extensionsRequired: ['KHR_mesh_quantization'],
    scene: 0, scenes: [{ nodes: [0] }],
    nodes: [{ mesh: 0, translation: mid, scale: [half, half, half], extras: { anchors: Object.fromEntries(Object.entries(spots).map(([k, i]) => [k, { at: round(v[i]), facing: round(n[i]) }])) } }],
    meshes: [{ primitives: [{ attributes: { POSITION: 0, NORMAL: 1, COLOR_0: 2 }, indices: 3 }] }],
    accessors: [
      { bufferView: 0, componentType: 5122, normalized: true, count: v.length, type: 'VEC3', min: [0, 1, 2].map((k) => Math.min(...v.map((p) => step(p, k)))), max: [0, 1, 2].map((k) => Math.max(...v.map((p) => step(p, k)))) },
      { bufferView: 1, componentType: 5120, normalized: true, count: v.length, type: 'VEC3' },
      { bufferView: 2, componentType: 5121, normalized: true, count: v.length, type: 'VEC4' },
      { bufferView: 3, componentType: 5123, count: tris.length * 3, type: 'SCALAR' },
    ],
    bufferViews: [view(pos, 34962, 8), view(nor, 34962, 4), view(col, 34962, 4), view(idx, 34963)],
    buffers: [{ byteLength: bin.length }],
  };
  const pad = (b, c) => Buffer.concat([b, Buffer.alloc((4 - (b.length % 4)) % 4, c)]), j = pad(Buffer.from(JSON.stringify(json)), 0x20), b = pad(bin, 0);
  const head = Buffer.alloc(20), cb = Buffer.alloc(8);
  head.write('glTF'); head.writeUInt32LE(2, 4); head.writeUInt32LE(28 + j.length + b.length, 8); head.writeUInt32LE(j.length, 12); head.write('JSON', 16);
  cb.writeUInt32LE(b.length, 0); cb.write('BIN\0', 4);
  return Buffer.concat([head, j, cb, b]);
}
