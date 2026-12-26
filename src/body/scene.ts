// The 3D body's drawing: one mesh and one shader, with WebGL 2 directly (a 3D library would weigh more than the body).
// It knows nothing about readings: the page says where to look, what glows and how far through a breath the body is.
export type Vec3 = [number, number, number];
export type Spot = { at: Vec3; facing: Vec3 };
export type BodyMesh = { bin: Uint8Array; views: { byteOffset: number; byteLength: number }[]; points: number; corners: number; mid: Vec3; half: number; spots: Record<string, Spot> };
/** `look`: the point of the body in the middle; `span`: how many metres of it fit top to bottom. Angles in radians. */
export type View = { yaw: number; pitch: number; look: Vec3; span: number };
/** Colours are 0 to 1. `fill` draws the skin, `lines` the contour lines `gap` metres apart, `fade` where the legs dissolve. */
export type Paint = { light: Vec3; shade: Vec3; rim: Vec3; line: Vec3; fill: number; lines: number; gap: number; fade: [number, number] };
export type Glow = { at: Vec3; color: Vec3; size: number; strength: number };

/** Reads the one-mesh .glb files in public/body, which scripts/body-mesh.mjs makes. */
export function readBody(file: ArrayBuffer): BodyMesh {
  const size = new DataView(file).getUint32(12, true);
  const json = JSON.parse(new TextDecoder().decode(new Uint8Array(file, 20, size)));
  const { translation, scale, extras } = json.nodes[0];
  const { at, facing } = extras.anchors.foot;
  return { bin: new Uint8Array(file, 28 + size), views: json.bufferViews, points: json.accessors[0].count, corners: json.accessors[3].count, mid: translation, half: scale[0], spots: { ...extras.anchors, otherFoot: { at: [-at[0], at[1], at[2]], facing: [-facing[0], facing[1], facing[2]] } } };
}

const VERTEX = `#version 300 es
layout(location=0) in vec3 aAt; layout(location=1) in vec3 aFacing; layout(location=2) in vec4 aSkin;
uniform vec3 uMid, uLook; uniform float uHalf, uBreath, uFar; uniform mat3 uTurn; uniform vec2 uLens;
out vec3 vBody, vWorld, vFacing; out float vOpen;
void main() {
  vBody = aAt * uHalf + uMid;
  vec3 p = vBody + aFacing * aSkin.g * uBreath;
  vWorld = uTurn * (p - uLook);
  vFacing = uTurn * aFacing;
  vOpen = aSkin.r;
  float away = uFar - vWorld.z, near = max(0.1, uFar - 1.6), far = uFar + 1.6;
  gl_Position = vec4(vWorld.xy * uLens, ((far + near) * away - 2.0 * far * near) / (far - near), away);
}`;

const FRAGMENT = `#version 300 es
precision highp float;
in vec3 vBody, vWorld, vFacing; in float vOpen;
uniform vec3 uLight, uShade, uRim, uLine; uniform float uFill, uLines, uGap, uFar; uniform vec2 uFade;
uniform vec4 uGlow[4]; uniform vec4 uGlowColor[4];
out vec4 color;
float lit(vec3 n, vec3 from) { float d = dot(n, normalize(from)) * 0.5 + 0.5; return d * d; }
void main() {
  vec3 n = normalize(vFacing), eye = normalize(vec3(0.0, 0.0, uFar) - vWorld);
  if (!gl_FrontFacing) n = -n;
  float edge = 1.0 - max(dot(n, eye), 0.0);
  // A big soft lamp above left, a weaker one from the right, and daylight from above, less where the body shades itself.
  float open = mix(0.28, 1.0, vOpen);
  float light = open * (0.66 * lit(n, vec3(-0.5, 0.62, 0.7)) + 0.2 * lit(n, vec3(0.9, 0.1, 0.35)) + 0.2 * (n.y * 0.5 + 0.5));
  float sheen = pow(max(dot(n, normalize(normalize(vec3(-0.5, 0.75, 0.7)) + eye)), 0.0), 22.0) * vOpen;
  vec3 c = mix(uShade, uLight, smoothstep(0.06, 1.02, light));
  c = c * (1.0 - 0.1 * edge) + (uLight - c) * sheen * 0.35 + uRim * pow(edge, 3.0) * open;
  float shown = uFill;
  if (uLines > 0.0) {
    float gap = abs(fract(vBody.y / uGap) - 0.5) * uGap, wide = fwidth(vBody.y);
    float line = smoothstep(wide * 1.25, wide * 0.35, abs(gap - 0.5 * uGap) ) * uLines;
    c = mix(c, uLine, line); shown = max(shown, line);
  }
  for (int i = 0; i < 4; i++) {
    float d = distance(vBody, uGlow[i].xyz) / max(uGlow[i].w, 0.001);
    float g = exp(-d * d) * uGlowColor[i].a;
    c = mix(c, uGlowColor[i].rgb, min(g, 0.92));
  }
  shown *= smoothstep(uFade.x, uFade.y, vBody.y);
  color = vec4(c * shown, shown);
}`;

const LENS = 1 / Math.tan((11 * Math.PI) / 180); // A long lens, 22 degrees top to bottom, so the body never looks bulged.
const turnBy = (yaw: number, pitch: number) => {
  const [c, s, cp, sp] = [Math.cos(yaw), Math.sin(yaw), Math.cos(pitch), Math.sin(pitch)];
  return [c, sp * s, -cp * s, 0, cp, sp, s, -sp * c, cp * c]; // column by column
};
const apply = (m: number[], [x, y, z]: Vec3): Vec3 => [m[0] * x + m[3] * y + m[6] * z, m[1] * x + m[4] * y + m[7] * z, m[2] * x + m[5] * y + m[8] * z];

const farOf = (v: View) => (v.span / 2) * LENS; // How far away the eye is, so that `span` metres fill the height.

/** Where a spot falls, as fractions from the top left of a canvas this wide for its height, and how squarely it faces the viewer (below 0: turned away). */
export function place(v: View, s: Spot, aspect: number) {
  const m = turnBy(v.yaw, v.pitch);
  const p = apply(m, [s.at[0] - v.look[0], s.at[1] - v.look[1], s.at[2] - v.look[2]]);
  const away = farOf(v) - p[2];
  return { x: 0.5 + (p[0] * LENS) / aspect / away / 2, y: 0.5 - (p[1] * LENS) / away / 2, facing: apply(m, s.facing)[2] };
}

/** Null where WebGL 2 isn't available; the readings beside the body say the same without it. */
export function createScene(canvas: HTMLCanvasElement, body: BodyMesh) {
  const gl = canvas.getContext('webgl2', { antialias: true, alpha: true, powerPreference: 'low-power' });
  if (!gl) return null;
  const program = gl.createProgram()!;
  for (const [type, source] of [[gl.VERTEX_SHADER, VERTEX], [gl.FRAGMENT_SHADER, FRAGMENT]] as const) {
    const shader = gl.createShader(type)!;
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    gl.attachShader(program, shader);
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS) && !gl.isContextLost()) throw new Error(gl.getShaderInfoLog(shader) ?? 'shader');
  }
  gl.linkProgram(program);
  gl.useProgram(program);
  const at = (name: string) => gl.getUniformLocation(program, name);
  const slice = (i: number) => body.bin.subarray(body.views[i].byteOffset, body.views[i].byteOffset + body.views[i].byteLength);
  gl.bindVertexArray(gl.createVertexArray());
  ([[gl.SHORT, 3, 8], [gl.BYTE, 3, 4], [gl.UNSIGNED_BYTE, 4, 4]] as const).forEach(([type, parts, stride], i) => {
    gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
    gl.bufferData(gl.ARRAY_BUFFER, slice(i), gl.STATIC_DRAW);
    gl.enableVertexAttribArray(i);
    gl.vertexAttribPointer(i, parts, type, true, stride, 0);
  });
  gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, slice(3), gl.STATIC_DRAW);
  gl.uniform3fv(at('uMid'), body.mid);
  gl.uniform1f(at('uHalf'), body.half);
  gl.enable(gl.DEPTH_TEST);
  gl.enable(gl.BLEND);
  gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
  const u = Object.fromEntries(['uLook', 'uTurn', 'uLens', 'uFar', 'uBreath', 'uLight', 'uShade', 'uRim', 'uLine', 'uFill', 'uLines', 'uGap', 'uFade', 'uGlow', 'uGlowColor'].map((n) => [n, at(n)]));

  return {
    /** `breath`: how far the ribs are out, in metres. */
    draw(v: View, p: Paint, breath = 0, glows: Glow[] = []) {
      const { width, height } = canvas;
      gl.viewport(0, 0, width, height);
      gl.clearColor(0, 0, 0, 0);
      gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
      gl.uniform3fv(u.uLook, v.look);
      gl.uniformMatrix3fv(u.uTurn, false, turnBy(v.yaw, v.pitch));
      gl.uniform2f(u.uLens, (LENS * height) / width, LENS);
      gl.uniform1f(u.uFar, farOf(v));
      gl.uniform1f(u.uBreath, breath);
      gl.uniform3fv(u.uLight, p.light); gl.uniform3fv(u.uShade, p.shade); gl.uniform3fv(u.uRim, p.rim); gl.uniform3fv(u.uLine, p.line);
      gl.uniform1f(u.uFill, p.fill); gl.uniform1f(u.uLines, p.lines); gl.uniform1f(u.uGap, p.gap); gl.uniform2fv(u.uFade, p.fade);
      const four = [0, 1, 2, 3].map((i) => glows[i]);
      gl.uniform4fv(u.uGlow, four.flatMap((g) => (g ? [...g.at, g.size] : [0, -9, 0, 0.01])));
      gl.uniform4fv(u.uGlowColor, four.flatMap((g) => (g ? [...g.color, g.strength] : [0, 0, 0, 0])));
      gl.drawElements(gl.TRIANGLES, body.corners, gl.UNSIGNED_SHORT, 0);
    },
    dispose: () => gl.getExtension('WEBGL_lose_context')?.loseContext(),
  };
}
