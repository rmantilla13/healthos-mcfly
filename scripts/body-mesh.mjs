// The 3D body: public/body/man.glb and woman.glb, made from MakeHuman's base mesh and body shapes (CC0, so no credit is
// owed), smoothed into a plain mannequin with a point where each reading is taken. The files it reads aren't kept here:
// node scripts/body-mesh.mjs <folder with makehuman/data's 3dobjs, rigs and targets> [out folder]
// They're from github.com/makehumancommunity/makehuman at a8bc2d54ff0ac92e78ff71431b1023eda42bf482:
//   3dobjs/base.obj; rigs/default.mhskel and default_weights.mhw; and in targets/macrodetails, for male and female,
//   {african,asian,caucasian}-<sex>-young, universal-<sex>-young-averagemuscle-averageweight and
//   proportions/<sex>-young-averagemuscle-averageweight-idealproportions (.target)
import fs from 'node:fs';
import path from 'node:path';
import { add, close, cross, dot, frontOf, glb, nearest, neighbours, normalsOf, openness, patch, relax, smooth, stretch, sub, unit } from './mesh-tools.mjs';

const [dir, outDir = 'public/body'] = process.argv.slice(2);
const read = (f) => fs.readFileSync(path.join(dir, f), 'utf8');

// ---------- the base mesh, its rig and its shapes ----------
const base = [], groups = {};
let g;
for (const line of read('3dobjs/base.obj').split('\n')) {
  const p = line.trim().split(/\s+/);
  if (p[0] === 'v') base.push(p.slice(1, 4).map(Number));
  else if (p[0] === 'g') groups[(g = p[1])] ??= [];
  else if (p[0] === 'f') groups[g].push(p.slice(1).map((c) => parseInt(c, 10) - 1));
}
const rig = JSON.parse(read('rigs/default.mhskel'));
const weights = JSON.parse(read('rigs/default_weights.mhw')).weights;

/** The three regional shapes in equal parts, so the figure belongs to nobody in particular. */
function shape(sex) {
  const v = base.map((p) => [...p]);
  const apply = (file, w) => { for (const line of read(`targets/macrodetails/${file}.target`).split('\n')) { if (!line || line[0] === '#') continue; const [i, ...d] = line.trim().split(/\s+/).map(Number); v[i] = add(v[i], d, w); } };
  for (const e of ['african', 'asian', 'caucasian']) apply(`${e}-${sex}-young`, 1 / 3);
  apply(`universal-${sex}-young-averagemuscle-averageweight`, 1);
  apply(`proportions/${sex}-young-averagemuscle-averageweight-idealproportions`, 0.6);
  return v;
}

// ---------- the pose: each named bone turned to point a new way, the rest following ----------
const spin = (axis, a) => { const [x, y, z] = unit(axis), c = Math.cos(a), s = Math.sin(a), t = 1 - c; return [[t * x * x + c, t * x * y - s * z, t * x * z + s * y], [t * x * y + s * z, t * y * y + c, t * y * z - s * x], [t * x * z - s * y, t * y * z + s * x, t * z * z + c]]; };
const mul = (a, b) => a.map((r) => [0, 1, 2].map((j) => r[0] * b[0][j] + r[1] * b[1][j] + r[2] * b[2][j]));
const turn = (m, v) => m.map((r) => dot(r, v));
const STILL = [[1, 0, 0], [0, 1, 0], [0, 0, 1]], RAD = Math.PI / 180;
const between = (a, b) => { const c = cross(a, b), l = Math.hypot(...c); return l < 1e-6 ? STILL : spin(c, Math.atan2(l, dot(a, b))); };
/** `to`: the way the bone should point, as the left side; the right mirrors it. `curl`: degrees a finger joint closes. */
const STAND = {
  shoulder01: { via: 'upperarm01', lift: -3 },
  upperarm01: { via: 'lowerarm01', to: [0.24, -1, -0.05] },
  lowerarm01: { via: 'wrist', to: [0.17, -1, 0.2] },
  upperleg01: { via: 'lowerleg01', to: [0.03, -1, 0.02] },
  lowerleg01: { via: 'foot', to: [0.035, -1, -0.045] },
  'finger1-1': { curl: 6 }, 'finger1-2': { curl: 12 }, 'finger1-3': { curl: 14 },
  ...Object.fromEntries([2, 3, 4, 5].flatMap((f) => [[`finger${f}-1`, { curl: 5 + f }], [`finger${f}-2`, { curl: 9 + f }], [`finger${f}-3`, { curl: 6 }]])),
};
function pose(v) {
  const at = (j) => rig.joints[j].reduce((s, i) => add(s, v[i], 1 / rig.joints[j].length), [0, 0, 0]);
  const start = (b) => at(rig.bones[b].head), W = {}, H = {}, H0 = {};
  const place = (b) => {
    if (W[b]) return;
    const { parent } = rig.bones[b], side = b.slice(-2), left = side !== '.R' ? 1 : -1, s = STAND[b.replace(/\.[LR]$/, '')];
    H0[b] = start(b);
    if (!parent) { W[b] = STILL; H[b] = H0[b]; return; }
    place(parent);
    H[b] = add(turn(W[parent], sub(H0[b], H0[parent])), H[parent]);
    W[b] = W[parent];
    if (s?.to) W[b] = mul(between(unit(turn(W[parent], sub(start(s.via + side), H0[b]))), unit([s.to[0] * left, s.to[1], s.to[2]])), W[parent]);
    if (s?.lift) W[b] = mul(spin([0, 0, left], s.lift * RAD), W[b]);
    if (s?.curl) {
      // Fingers close around the line across the knuckles; the thumb closes toward the palm.
      const wrist = start('wrist' + side), across = unit(sub(start('finger5-1' + side), start('finger2-1' + side)));
      const palm = unit(cross(across, sub(start('finger3-1' + side), wrist)));
      const along = unit(sub(at(rig.bones[b].tail), H0[b])), axis = b.startsWith('finger1') ? cross(along, across) : cross(along, palm);
      W[b] = mul(spin(turn(W[parent], axis), s.curl * RAD * (b.startsWith('finger1') ? 1 : left)), W[b]);
    }
  };
  Object.keys(rig.bones).forEach(place);
  const out = v.map(() => [0, 0, 0]), sum = new Float64Array(v.length);
  for (const [b, list] of Object.entries(weights)) for (const [i, w] of list) { out[i] = add(out[i], add(turn(W[b], sub(v[i], H0[b])), H[b]), w); sum[i] += w; }
  return { v: out.map((p, i) => (sum[i] ? p.map((x) => x / sum[i]) : v[i])), joint: (b) => H[b].map((x) => x / 10) };
}

// ---------- one body ----------
function build(sex) {
  const { v: posed, joint: J } = pose(shape(sex));
  const skin = [...new Set(groups.body.flat())].sort((a, b) => a - b), at = new Map(skin.map((o, i) => [o, i]));
  const whole = skin.map((i) => posed[i].map((x) => x / 10));
  const faces = groups.body.flatMap((q) => { const [a, b, c, d] = q.map((i) => at.get(i)); return d === undefined || d === c ? [[a, b, c]] : [[a, b, c], [a, c, d]]; });
  // The insides of the mouth, the eye sockets and the nose go: what sees almost no open air, looked at closely. The holes are capped.
  const face = J('head')[1], headFaces = faces.filter((t) => t.every((i) => whole[i][1] > face - 0.05)), headIds = [...new Set(headFaces.flat())], small = new Map(headIds.map((o, i) => [o, i]));
  const skull = headIds.map((i) => whole[i]), skullFaces = headFaces.map((t) => t.map((i) => small.get(i))), seen = openness(skull, normalsOf(skull, skullFaces), skullFaces, neighbours(skull.length, skullFaces), 0.0025, 0.12, true);
  const { v, tris, from } = close(whole, faces, (t) => t.every((i) => small.has(i) && seen[small.get(i)] < 0.3 && whole[i][2] > J('head')[2] + 0.01 && Math.abs(whole[i][0]) < 0.06));
  const near = neighbours(v.length, tris), index = new Map(from.map((w, i) => [skin[w], i])), all = [...v.keys()];
  const part = (names) => { const w = new Float64Array(v.length); for (const [b, list] of Object.entries(weights)) if (names.test(b)) for (const [i, x] of list) if (index.has(i)) w[index.get(i)] += x; return w; };
  const trunk = part(/^(spine0|breast|pelvis|root|clavicle|shoulder)/), legs = part(/^upperleg/);

  // A mask for a face: smooth skin where the eyes and mouth were; the brow, nose and chin stay as soft forms.
  const eye = J('eye.L'), front = all.filter((i) => v[i][1] > face - 0.04 && v[i][2] > J('head')[2] + 0.03);
  /** The middle and half size of what a set of face bones moves. */
  const feature = (names, s = 0) => { const w = part(names), ids = front.filter((i) => w[i] > 0.45 && v[i][0] * s >= 0), lo = [0, 1, 2].map((k) => Math.min(...ids.map((i) => v[i][k]))), hi = [0, 1, 2].map((k) => Math.max(...ids.map((i) => v[i][k]))); return { mid: lo.map((x, k) => (x + hi[k]) / 2), half: lo.map((x, k) => (hi[k] - x) / 2) }; };
  const lids = feature(/^(orbicularis|eye)/, 1);
  for (const s of [1, -1]) patch(v, [lids.mid[0] * s, lids.mid[1], lids.mid[2]], [0.3 * s, 0, 1], [lids.half[0] * 1.15, lids.half[1] * 1.3], front.filter((i) => v[i][0] * s > 0.004));
  const mask = v.map((p) => smooth(face - 0.02, face + 0.05, p[1]) * smooth(0.064, 0.05, Math.abs(p[0])) * smooth(-0.02, 0.03, p[2] - J('head')[2]));
  stretch(v, tris, near, 40, mask);
  relax(v, near, 40, mask);
  relax(v, near, 5, mask, false);

  // A plain fitted suit for skin: the chest rounded, hollows bridged as cloth would.
  const breast = part(/^breast/), chest = all.filter((i) => (breast[i] > 0.02 || trunk[i] > 0.5) && v[i][2] > 0.02);
  // The tip of the chest is where the mesh is finest.
  const fine = (i) => near[i].reduce((t, j) => t + Math.hypot(...sub(v[i], v[j])), 0) / near[i].length;
  const tips = [1, -1].map((s) => chest.filter((i) => breast[i] > 0.2 && v[i][0] * s > 0.03).reduce((m, i) => (fine(i) < fine(m) ? i : m)));
  const round = (...sizes) => sizes.forEach((r) => tips.forEach((t, k) => patch(v, v[t].slice(), [k ? -0.3 : 0.3, 0, 1], [r, r], chest.filter((i) => v[i][0] * (k ? -1 : 1) > 0))));
  round(...(sex === 'female' ? [0.03, 0.055] : [0.034]));
  relax(v, near, 12, v.map((_, i) => smooth(0.02, 0.2, breast[i])), false);
  const hips = J('upperleg01.L')[1], suit = v.map((p, i) => Math.min(1, trunk[i] + legs[i] * smooth(hips - 0.2, hips - 0.08, p[1])) * smooth(face - 0.02, face - 0.07, p[1]));
  stretch(v, tris, near, 240, suit);
  stretch(v, tris, near, 420, v.map((p, i) => suit[i] * smooth(0.06, 0.03, Math.abs(p[0])) * smooth(0.0, -0.03, p[2])));
  // Cloth stretched over a chest comes to a point, so it's rounded again.
  round(0.045, 0.06);
  relax(v, near, 60, v.map((_, i) => smooth(0.01, 0.25, breast[i])));
  relax(v, near, 14, suit);
  relax(v, near, 2, v.map(() => 1));

  const floor = Math.min(...v.map((p) => p[1]));
  for (const p of v) p[1] -= floor;
  const y = (b) => J(b)[1] - floor, ribs = y('spine01'), waist = y('spine04');
  // What moves with a breath: the ribs, front and sides, fading to the collarbones and the waist, never the arms.
  const spineOnly = part(/^(spine0[1-4]|breast)/), breath = v.map((p, i) => spineOnly[i] * smooth(waist - 0.04, ribs - 0.02, p[1]) * smooth(ribs + 0.2, ribs + 0.08, p[1]) * (0.35 + 0.65 * smooth(-0.02, 0.08, p[2])));
  // Where readings are taken and what they're about: the skin at, or in front of, a place on the body.
  const on = (b, t = 0, to = b) => { const p = J(b), q = J(to), m = add(p, sub(q, p), t); return [m[0], m[1] - floor, m[2]]; };
  /** The skin on one side of a limb: `way` points out of the limb. */
  const side = ([x, y0, z], way, r = 0.07) => nearest(v, add([x, y0, z], unit(way), r));
  const spots = {
    head: frontOf(v, 0, eye[1] - floor + 0.045), heart: frontOf(v, 0.035, ribs + 0.005), lungLeft: frontOf(v, 0.1, ribs + 0.085), lungRight: frontOf(v, -0.1, ribs + 0.085),
    shoulder: side(on('upperarm01.L'), [0.2, 0.1, 1]), elbow: side(on('lowerarm01.L'), [-0.25, 0, 1]), wrist: side(on('wrist.L', 0.12, 'lowerarm01.L'), [0.75, 0, 0.65]), otherWrist: side(on('wrist.R', 0.12, 'lowerarm01.R'), [-0.75, 0, 0.65]),
    upperArm: side(on('upperarm01.R', 0.5, 'lowerarm01.R'), [-1, 0, -0.45]), middle: frontOf(v, 0, waist + 0.03), thigh: frontOf(v, J('upperleg01.R')[0], (y('upperleg01.R') + y('lowerleg01.R')) / 2, 0.04), foot: side(on('foot.R'), [0, 0.6, 1], 0.06),
  };
  return { v, tris, breath, spots, note: 'CC0, from MakeHuman (makehumancommunity.org)' };
}

fs.mkdirSync(outDir, { recursive: true });
for (const sex of ['male', 'female']) {
  const name = `${sex === 'male' ? 'man' : 'woman'}.glb`, body = build(sex), file = glb(body);
  fs.writeFileSync(path.join(outDir, name), file);
  console.log(name, body.v.length, 'points', body.tris.length, 'triangles', Math.round(file.length / 1024), 'KB', Math.max(...body.v.map((p) => p[1])).toFixed(2), 'm');
}
