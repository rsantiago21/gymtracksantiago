// =========================================================
// js/features/rutas/share-3d.js
// Vista de dron para el video de Compartir (Santiago, 30 dic): la cámara
// sigue la ruta sobre las montañas, con el satélite encima del relieve.
//
// No usa el terreno de MapLibre: pide pedazos del mapa mientras la cámara se
// mueve, y un video cuadro por cuadro tendría que esperarlos. Acá se baja
// todo una vez (una malla cerca de la ruta y otra lejana hasta el horizonte),
// así cada cuadro sale igual en la vista previa y en el archivo, y la memoria
// tiene tope: una foto de 2048 px, una de 1024 y dos mallas.
//
// Medidas en metros desde el centro de la ruta: x al este, y al norte, z arriba.
// =========================================================
import { IS_NATIVE } from '../../core/native.js';
import { DEM_URL, DEM_URL_APP } from './map.js';

const FOV = 58 * Math.PI / 180;
const SHIFT = .115;                    // lo que mira la cámara queda un poco arriba del centro (abajo van los números)
const HORIZON = [.80, .86, .90], ZENITH = [.36, .55, .74];
const lerp = (a, b, f) => a + (b - a) * f;
const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
const ease = t => { t = clamp(t, 0, 1); return t * t * t * (t * (t * 6 - 15) + 10); };

// ---------- Alturas del terreno (AWS Terrain Tiles, formato terrarium) ----------
// El PNG se lee a mano: pasarlo por un canvas puede cambiar un poco los
// colores en Safari (protección contra rastreo), y acá un punto de rojo son
// 256 metros de altura.
async function readPng(buf) {
  const v = new DataView(buf), u = new Uint8Array(buf);
  let o = 8, w = 0, h = 0, bpp = 0;
  const idat = [];
  while (o < u.length) {
    const len = v.getUint32(o), type = String.fromCharCode(...u.subarray(o + 4, o + 8));
    if (type === 'IHDR') {
      w = v.getUint32(o + 8); h = v.getUint32(o + 12);
      bpp = { 2: 3, 6: 4 }[u[o + 17]];
      if (u[o + 16] !== 8 || !bpp || u[o + 20]) throw new Error('png');
    } else if (type === 'IDAT') idat.push(u.subarray(o + 8, o + 8 + len));
    else if (type === 'IEND') break;
    o += len + 12;
  }
  const raw = new Uint8Array(await new Response(new Blob(idat).stream().pipeThrough(new DecompressionStream('deflate'))).arrayBuffer());
  const row = w * bpp, out = new Uint8Array(row * h);
  for (let y = 0, p = 0; y < h; y++) {
    const f = raw[p++], at = y * row, up = at - row;
    for (let x = 0; x < row; x++, p++) {
      const a = x >= bpp ? out[at + x - bpp] : 0, b = y ? out[up + x] : 0, c = x >= bpp && y ? out[up + x - bpp] : 0;
      let add = 0;
      if (f === 1) add = a;
      else if (f === 2) add = b;
      else if (f === 3) add = (a + b) >> 1;
      else if (f === 4) { const q = a + b - c, pa = Math.abs(q - a), pb = Math.abs(q - b), pc = Math.abs(q - c); add = pa <= pb && pa <= pc ? a : pb <= pc ? b : c; }
      out[at + x] = raw[p] + add;
    }
  }
  return { w, bpp, data: out };
}

// Alturas de un rectángulo del mundo (Web Mercator de 0 a 1) en una malla.
async function heights(rect, nx, ny, spacing, worldM, signal) {
  let z = clamp(Math.ceil(Math.log2(worldM / 256 / spacing)), 1, IS_NATIVE ? 12 : 13), x0, x1, y0, y1;
  for (; ; z--) {
    const n = 2 ** z;
    // Medio píxel de más: se interpola entre centros de píxel.
    x0 = Math.floor(rect.x0 * n - .002); x1 = Math.floor(rect.x1 * n + .002);
    y0 = Math.max(0, Math.floor(rect.y0 * n - .002)); y1 = Math.min(n - 1, Math.floor(rect.y1 * n + .002));
    if ((x1 - x0 + 1) * (y1 - y0 + 1) <= 30 || z <= 1) break;
  }
  const n = 2 ** z, cols = (x1 - x0 + 1) * 256, rows = (y1 - y0 + 1) * 256, big = new Float32Array(cols * rows);
  const list = [];
  for (let ty = y0; ty <= y1; ty++) for (let tx = x0; tx <= x1; tx++) list.push([tx, ty]);
  const get = async (tx, ty) => {
    const url = (IS_NATIVE ? DEM_URL_APP : DEM_URL).replace('{z}', z).replace('{x}', ((tx % n) + n) % n).replace('{y}', ty);
    const res = await fetch(url, { mode: 'cors', signal });
    if (!res.ok) throw new Error('relieve ' + res.status);
    return readPng(await res.arrayBuffer());
  };
  const one = async () => {
    while (list.length) {
      const [tx, ty] = list.shift();
      const { w, bpp, data } = await get(tx, ty).catch(() => get(tx, ty));
      for (let y = 0; y < 256; y++) {
        let q = ((ty - y0) * 256 + y) * cols + (tx - x0) * 256, p = y * w * bpp;
        for (let x = 0; x < 256; x++, p += bpp) big[q++] = data[p] * 256 + data[p + 1] + data[p + 2] / 256 - 32768;
      }
    }
  };
  await Promise.all(Array.from({ length: 6 }, one));
  const out = new Float32Array(nx * ny);
  for (let j = 0; j < ny; j++) for (let i = 0; i < nx; i++) {
    const px = clamp((lerp(rect.x0, rect.x1, i / (nx - 1)) * n - x0) * 256 - .5, 0, cols - 1.001);
    const py = clamp((lerp(rect.y0, rect.y1, j / (ny - 1)) * n - y0) * 256 - .5, 0, rows - 1.001);
    const a = Math.floor(px), b = Math.floor(py), fx = px - a, fy = py - b, k = b * cols + a;
    out[j * nx + i] = lerp(lerp(big[k], big[k + 1], fx), lerp(big[k + cols], big[k + cols + 1], fx), fy);
  }
  return out;
}

// ---------- WebGL ----------
const VS_LAND = `#version 300 es
precision highp float;
in vec3 p; in vec3 nrm; in vec2 uv;
uniform mat4 M; uniform vec3 eye;
out vec2 vUv; out vec3 vN; out vec3 vP; out float vD;
void main(){ vUv=uv; vN=nrm; vP=p; vD=distance(p,eye); gl_Position=M*vec4(p,1.); }`;
const FS_LAND = `#version 300 es
precision highp float;
in vec2 vUv; in vec3 vN; in vec3 vP; in float vD;
uniform sampler2D tex; uniform vec3 fogC; uniform vec2 fog; uniform vec4 hole;
out vec4 o;
void main(){
  if (vP.x>hole.x && vP.x<hole.z && vP.y>hole.y && vP.y<hole.w) discard;
  vec3 c=texture(tex,vUv).rgb;
  c=pow(c,vec3(.88))*1.06;
  float l=dot(normalize(vN),normalize(vec3(.62,-.38,.68)));      // luz del este-sureste, como la hora de la foto
  c*=mix(.66,1.18,smoothstep(.15,1.,l));
  float f=1.-exp(-pow(max(0.,vD-fog.x)/fog.y,1.6));
  o=vec4(mix(c,fogC,f),1.);
}`;
const VS_SKY = `#version 300 es
out vec2 n; void main(){ vec2 p=vec2((gl_VertexID<<1)&2,gl_VertexID&2); n=p*2.-1.; gl_Position=vec4(n,1.,1.); }`;
const FS_SKY = `#version 300 es
precision highp float;
in vec2 n; uniform vec3 F,R,U; uniform vec3 t; uniform vec3 hz,zn; out vec4 o;
void main(){ vec3 r=normalize(F+R*n.x*t.x+U*(n.y-t.z)*t.y); o=vec4(mix(hz,zn,smoothstep(.0,.42,r.z)),1.); }`;
// La línea: cada pedazo es un rectángulo que mira a la cámara, con el ancho en
// píxeles y las puntas redondas (así no quedan picos en las curvas cerradas).
// q va multiplicado por w para que se interpole parejo en la pantalla.
const VS_LINE = `#version 300 es
precision highp float;
in vec3 p; in vec3 other; in vec3 sde; in vec3 col;               // sde: lado, metros desde el inicio, 0 principio o 1 final
uniform mat4 M; uniform vec2 vp; uniform float w,ref,lift,near,cap;
out float vd; out vec3 vc; out vec4 q; flat out float len;
void main(){
  vec4 c=M*vec4(p,1.), o=M*vec4(other,1.);
  if (o.w<near && c.w>near) o=mix(c,o,(c.w-near)/(c.w-o.w));
  if (c.w<near && o.w>near) c=mix(o,c,(o.w-near)/(o.w-c.w));
  vec2 t=(o.xy/o.w-c.xy/c.w)*vp; float L=length(t);
  t=L>1e-4?t/L:vec2(1.,0.);
  float dir=sde.z>.5?-1.:1., W=w*clamp(ref/max(c.w,1.),.5,1.7);
  vec2 n=vec2(-t.y,t.x)*dir;
  c.xy+=(n*sde.x-t*cap)*W/vp*c.w;
  float along=sde.z>.5?L/W+cap:-cap;
  c.z-=2.*near*lift/max(c.w,1.);                                 // un poco delante del suelo
  q=vec4(vec3(along,sde.x,L/W)*c.w,c.w); len=L/W; vd=sde.y; vc=col; gl_Position=c;
}`;
const FS_LINE = `#version 300 es
precision highp float;
in float vd; in vec3 vc; in vec4 q; flat in float len;
uniform vec2 span; uniform vec4 flatC; uniform float alpha; uniform int part; out vec4 o;
void main(){
  if (vd<span.x||vd>span.y) discard;
  vec2 r=q.xy/q.w; float L=q.z/q.w;
  float e=length(vec2(r.x<0.?r.x:max(0.,r.x-L),r.y)), k=fwidth(e);
  float a=1.-smoothstep(1.-k*1.2,1.,e);
  if (a<=.02||(part==1&&a<.98)||(part==2&&a>=.98)) discard;
  o=flatC.a>0.?flatC:vec4(vc,alpha); o.a*=a;
}`;

function program(gl, vs, fs) {
  const p = gl.createProgram();
  for (const [t, s] of [[gl.VERTEX_SHADER, vs], [gl.FRAGMENT_SHADER, fs]]) {
    const sh = gl.createShader(t);
    gl.shaderSource(sh, s); gl.compileShader(sh); gl.attachShader(p, sh);
  }
  gl.linkProgram(p);
  if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error('3D: ' + (gl.getProgramInfoLog(p) || 'shader'));
  const u = {};
  for (let i = 0; i < gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS); i++) { const n = gl.getActiveUniform(p, i).name; u[n] = gl.getUniformLocation(p, n); }
  return { p, u, a: n => gl.getAttribLocation(p, n) };
}

function mesh(gl, prog, grid) {
  const { nx, ny, h, x0, x1, y0, y1, ex } = grid, dx = (x1 - x0) / (nx - 1), dy = (y1 - y0) / (ny - 1);
  const v = new Float32Array(nx * ny * 8), H = (i, j) => h[clamp(j, 0, ny - 1) * nx + clamp(i, 0, nx - 1)] * ex;
  for (let j = 0, q = 0; j < ny; j++) for (let i = 0; i < nx; i++) {
    const gx = (H(i + 1, j) - H(i - 1, j)) / (2 * dx), gy = (H(i, j + 1) - H(i, j - 1)) / (2 * dy), l = Math.hypot(gx, gy, 1);
    v[q++] = x0 + i * dx; v[q++] = y0 + j * dy; v[q++] = H(i, j);
    v[q++] = -gx / l; v[q++] = -gy / l; v[q++] = 1 / l;
    v[q++] = i / (nx - 1); v[q++] = j / (ny - 1);
  }
  const ix = new Uint32Array((nx - 1) * (ny - 1) * 6);
  for (let j = 0, q = 0; j < ny - 1; j++) for (let i = 0; i < nx - 1; i++) {
    const a = j * nx + i;
    ix[q++] = a; ix[q++] = a + 1; ix[q++] = a + nx; ix[q++] = a + 1; ix[q++] = a + nx + 1; ix[q++] = a + nx;
  }
  const vao = gl.createVertexArray();
  gl.bindVertexArray(vao);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer()); gl.bufferData(gl.ARRAY_BUFFER, v, gl.STATIC_DRAW);
  attrs(gl, prog, 32, [['p', 3], ['nrm', 3], ['uv', 2]]);
  gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, gl.createBuffer()); gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, ix, gl.STATIC_DRAW);
  gl.bindVertexArray(null);
  return { vao, n: ix.length };
}
function attrs(gl, prog, stride, list) {
  let o = 0;
  for (const [name, n] of list) {
    const l = prog.a(name);
    if (l >= 0) { gl.enableVertexAttribArray(l); gl.vertexAttribPointer(l, n, gl.FLOAT, false, stride, o); }
    o += n * 4;
  }
}
function texture(gl, canvas) {
  const t = gl.createTexture();
  gl.bindTexture(gl.TEXTURE_2D, t);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, canvas);
  gl.generateMipmap(gl.TEXTURE_2D);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
  const af = gl.getExtension('EXT_texture_filter_anisotropic');   // el suelo se mira de lado
  if (af) gl.texParameterf(gl.TEXTURE_2D, af.TEXTURE_MAX_ANISOTROPY_EXT, Math.min(8, gl.getParameter(af.MAX_TEXTURE_MAX_ANISOTROPY_EXT)));
  return t;
}

// ---------- Escena ----------
// El texto que piden las fuentes de las alturas (dominio público de Estados Unidos).
export const DEM_CREDIT = 'SRTM and GMTED2010 terrain data courtesy of the U.S. Geological Survey';
export const can3d = () => typeof WebGL2RenderingContext === 'function' && typeof DecompressionStream === 'function';

// satCanvas(rect, w, h, máximo de pedazos) → lienzo con el satélite, o null.
export async function droneScene(scene, satCanvas, signal) {
  const M = scene.worldM, b = scene.box, cx = (b.x0 + b.x1) / 2, cy = (b.y0 + b.y1) / 2;
  const bw = (b.x1 - b.x0) * M, bh = (b.y1 - b.y0) * M, extent = Math.max(bw, bh, 300);
  const D = clamp(extent * .52, 1900, 4600);                       // distancia de la cámara al punto
  const margin = Math.max(D * .9, extent * .22);
  const nearH = [bw / 2 + margin, bh / 2 + margin], farH = Math.max(D * 9, Math.max(...nearH) * 2.6, 16000);
  const rectOf = (hx, hy) => ({ x0: cx - hx / M, x1: cx + hx / M, y0: cy - hy / M, y1: cy + hy / M });
  // Malla: 257 puntos en el lado largo.
  const step = Math.max(...nearH) * 2 / 256;
  const nN = nearH.map(h => Math.max(33, Math.round(h * 2 / step) + 1)), nF = 161;
  const tex = Math.min(2048 / (Math.max(...nearH) * 2), 1 / 7.5);   // el satélite trae ~9,5 m por píxel
  const rn = rectOf(...nearH), rf = rectOf(farH, farH);
  const [hn, hf, sn, sf] = await Promise.all([
    heights(rn, nN[0], nN[1], step, M, signal),
    heights(rf, nF, nF, farH * 2 / (nF - 1), M, signal),
    satCanvas(rn, Math.round(nearH[0] * 2 * tex), Math.round(nearH[1] * 2 * tex), 110),
    satCanvas(rf, 1024, 1024, 40),
  ]);
  const drop = () => { for (const c of [sn, sf]) if (c) c.width = c.height = 0; };
  if (!sn || !sf) { drop(); throw new Error('satélite'); }

  // Las filas vienen de norte a sur; la malla va de sur a norte.
  const flip = (h, nx, ny) => { const o = new Float32Array(h.length); for (let j = 0; j < ny; j++) o.set(h.subarray(j * nx, (j + 1) * nx), (ny - 1 - j) * nx); return o; };
  const near = { nx: nN[0], ny: nN[1], h: flip(hn, nN[0], nN[1]), x0: -nearH[0], x1: nearH[0], y0: -nearH[1], y1: nearH[1] };
  const far = { nx: nF, ny: nF, h: flip(hf, nF, nF), x0: -farH, x1: farH, y0: -farH, y1: farH };
  // Relieve un poco exagerado (más si el lugar es plano): si no, en el teléfono se ve chato.
  let lo = Infinity, hi = -Infinity;
  for (const q of near.h) { if (q < lo) lo = q; if (q > hi) hi = q; }
  const ex = near.ex = far.ex = lerp(2, 1.25, clamp(((hi - lo) / (extent + 2 * margin) - .02) / .1, 0, 1));
  const gridAt = (g, x, y) => {
    const u = clamp((x - g.x0) / (g.x1 - g.x0) * (g.nx - 1), 0, g.nx - 1.001), v = clamp((y - g.y0) / (g.y1 - g.y0) * (g.ny - 1), 0, g.ny - 1.001);
    const i = Math.floor(u), j = Math.floor(v), k = j * g.nx + i, fx = u - i, fy = v - j;
    return lerp(lerp(g.h[k], g.h[k + 1], fx), lerp(g.h[k + g.nx], g.h[k + g.nx + 1], fx), fy) * ex;
  };
  const ground = (x, y) => gridAt(x > near.x0 && x < near.x1 && y > near.y0 && y < near.y1 ? near : far, x, y);

  // ----- La línea sobre el suelo -----
  const LIFT = D * .004;                                          // para que el suelo no la tape a pedazos
  const pts = [];                                                 // { x, y, z, d, c, gap }
  for (const q of scene.path) {
    const x = (q.x - cx) * M, y = (cy - q.y) * M, k = pts.at(-1);
    const n = k && !q.gap ? Math.max(1, Math.ceil(Math.hypot(x - k.x, y - k.y) / (step * .8))) : 1;
    for (let i = 1; i <= n; i++) {
      const f = i / n, X = n > 1 ? lerp(k.x, x, f) : x, Y = n > 1 ? lerp(k.y, y, f) : y;
      pts.push({ x: X, y: Y, z: ground(X, Y) + LIFT, d: n > 1 ? lerp(k.d, q.d, f) : q.d, c: q.c, gap: !!q.gap && i === 1 });
    }
  }
  const total = scene.total;
  const at = d => {
    let a = 0, z = pts.length - 1;
    while (z - a > 1) { const m = (a + z) >> 1; if (pts[m].d <= d) a = m; else z = m; }
    const p = pts[a], q = pts[z], f = q.d > p.d ? clamp((d - p.d) / (q.d - p.d), 0, 1) : 0;
    return [lerp(p.x, q.x, f), lerp(p.y, q.y, f), lerp(p.z, q.z, f)];
  };

  // ----- WebGL -----
  const canvas = document.createElement('canvas');
  canvas.width = 540; canvas.height = 960;
  const gl = canvas.getContext('webgl2', { alpha: false, antialias: true, stencil: true, preserveDrawingBuffer: true, powerPreference: 'high-performance' });
  if (!gl) { drop(); throw new Error('sin WebGL'); }
  const free = () => { try { gl.getExtension('WEBGL_lose_context')?.loseContext(); } catch {} canvas.width = canvas.height = 0; };
  try {
    const land = program(gl, VS_LAND, FS_LAND), sky = program(gl, VS_SKY, FS_SKY), line = program(gl, VS_LINE, FS_LINE);
    gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, true);
    const layers = [{ m: mesh(gl, land, far), t: texture(gl, sf), far: true }, { m: mesh(gl, land, near), t: texture(gl, sn) }];
    drop();
    const rgb = c => [1, 3, 5].map(i => parseInt(c.slice(i, i + 2), 16) / 255);
    const lv = [];
    let quads = 0;
    for (let i = 1; i < pts.length; i++) {
      const p = pts[i - 1], q = pts[i];
      if (q.gap) continue;
      const c = rgb(q.c);
      for (const [e, s] of [[0, -1], [0, 1], [1, -1], [1, 1]]) {
        const v = e ? q : p, o = e ? p : q;
        lv.push(v.x, v.y, v.z, o.x, o.y, o.z, s, v.d, e, ...c);
      }
      quads++;
    }
    const lix = new Uint32Array(quads * 6);
    for (let i = 0; i < quads; i++) lix.set([0, 1, 2, 1, 3, 2].map(k => i * 4 + k), i * 6);
    const lvao = gl.createVertexArray();
    gl.bindVertexArray(lvao);
    gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer()); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(lv), gl.STATIC_DRAW);
    attrs(gl, line, 48, [['p', 3], ['other', 3], ['sde', 3], ['col', 3]]);
    gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, gl.createBuffer()); gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, lix, gl.STATIC_DRAW);
    gl.bindVertexArray(null);

    // Pose: a dónde mira (x, y, z), hacia qué rumbo, cuánto baja la vista y a qué distancia.
    const camera = pose => {
      const ch = Math.cos(pose.pitch), F = [Math.sin(pose.h) * ch, Math.cos(pose.h) * ch, -Math.sin(pose.pitch)];
      const R = [Math.cos(pose.h), -Math.sin(pose.h), 0], U = [Math.sin(pose.h) * Math.sin(pose.pitch), Math.cos(pose.h) * Math.sin(pose.pitch), ch];
      const E = [pose.x - F[0] * pose.dist, pose.y - F[1] * pose.dist, pose.z - F[2] * pose.dist];
      E[2] = Math.max(E[2], ground(E[0], E[1]) + D * .05);
      const ty = Math.tan(FOV / 2), tx = ty * 9 / 16, n = pose.dist * .06, f = farH * 3;
      const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
      // Filas de la matriz: derecha, arriba, profundidad y w (la distancia hacia adelante).
      const rows = [
        [...R.map(v => v / tx), -dot(R, E) / tx],
        [...U.map((v, i) => v / ty + F[i] * SHIFT), -(dot(U, E) / ty + dot(F, E) * SHIFT)],
        [...F.map(v => v * (f + n) / (f - n)), -dot(F, E) * (f + n) / (f - n) - 2 * f * n / (f - n)],
        [...F, -dot(F, E)],
      ];
      return { E, F, R, U, tx, ty, n, rows, m: new Float32Array([0, 1, 2, 3].flatMap(c => rows.map(r => r[c]))) };
    };
    // Punto del mundo → lugar en la pantalla (0 a 1), o null si queda atrás.
    const project = (cam, p) => {
      const [x, y, , w] = cam.rows.map(r => r[0] * p[0] + r[1] * p[1] + r[2] * p[2] + r[3]);
      return w > cam.n ? [(x / w + 1) / 2, (1 - y / w) / 2] : null;
    };
    // ¿Se ve ese punto desde la cámara, o hay una montaña en medio?
    const clear = (E, p, air = 0) => {
      for (let i = 1; i < 28; i++) { const f = i / 28, x = lerp(E[0], p[0], f), y = lerp(E[1], p[1], f); if (ground(x, y) + air * (1 - f) > lerp(E[2], p[2], f) + LIFT * 1.5) return false; }
      return true;
    };

    // ----- Vista de toda la ruta: la distancia justa para que quepa -----
    const every = pts.filter((_, i) => i % Math.ceil(pts.length / 120) === 0);
    const mid = [(Math.max(...every.map(p => p.x)) + Math.min(...every.map(p => p.x))) / 2, (Math.max(...every.map(p => p.y)) + Math.min(...every.map(p => p.y))) / 2];
    const midZ = every.reduce((s, p) => s + p.z, 0) / every.length;
    const wide = h => ({ x: mid[0], y: mid[1], z: midZ, h, pitch: .92, dist: wideDist });
    let wideDist = 1;
    {
      let a = D * .6, z = farH * .8;
      for (let i = 0; i < 22; i++) {
        wideDist = (a + z) / 2;
        const ok = [-.5, 0, .5].every(h => { const cam = camera(wide(h)); return every.every(p => { const s = project(cam, [p.x, p.y, p.z]); return s && s[0] > .08 && s[0] < .92 && s[1] > .29 && s[1] < .59; }); });
        if (ok) z = wideDist; else a = wideDist;
      }
      wideDist = z;
    }

    // ----- Camino de la cámara siguiendo el punto -----
    const N = 240;
    const follow = secs => {
      const run = Math.max(3, secs - INTRO - OUTRO), sig = clamp(1.15 / run, .02, .17) * N, short = clamp(.35 / run, .008, .06) * N;
      const raw = Array.from({ length: N + 1 }, (_, i) => at(total * i / N));
      const blur = (arr, s) => {
        const r = Math.ceil(s * 2.5), w = Array.from({ length: r * 2 + 1 }, (_, k) => Math.exp(-(((k - r) / s) ** 2) / 2));
        return arr.map((_, i) => { let t = 0, n = 0; w.forEach((q, k) => { t += q * arr[clamp(i + k - r, 0, N)]; n += q; }); return t / n; });
      };
      const xs = blur(raw.map(p => p[0]), short), ys = blur(raw.map(p => p[1]), short), zs = blur(raw.map(p => p[2]), short * 1.6);
      const look = Math.max(2, Math.round(sig * .7));
      let prev = null;
      const hs = raw.map((_, i) => {
        const a = raw[Math.max(0, i - look)], b = raw[Math.min(N, i + look)];
        let h = Math.hypot(b[0] - a[0], b[1] - a[1]) > 1 ? Math.atan2(b[0] - a[0], b[1] - a[1]) : prev ?? 0;
        if (prev != null) h = prev + Math.atan2(Math.sin(h - prev), Math.cos(h - prev));
        return prev = h;
      });
      const head = blur(hs, sig);
      // Si una montaña tapa el punto, la cámara mira más desde arriba.
      const need = raw.map((p, i) => {
        for (let q = .5; q < 1.2; q += .06) {
          const cam = camera({ x: xs[i], y: ys[i], z: zs[i], h: head[i], pitch: q, dist: D });
          if (clear(cam.E, p, D * .05)) return q;
        }
        return 1.2;
      });
      const r = Math.round(short * 2), peak = need.map((_, i) => Math.max(...need.slice(Math.max(0, i - r), i + r + 1)));
      const pit = blur(peak, short * 1.5 + 2);
      return p => {
        const f = clamp(p, 0, 1) * N, i = Math.min(N - 1, Math.floor(f)), g = f - i, m = a => lerp(a[i], a[i + 1], g);
        return { x: m(xs), y: m(ys), z: m(zs), h: m(head), pitch: m(pit), dist: D };
      };
    };
    let track = null, trackFor = 0;

    const start = [pts[0].x, pts[0].y, pts[0].z], end = [pts.at(-1).x, pts.at(-1).y, pts.at(-1).z];
    return {
      canvas, free,
      size(w, h) { if (canvas.width !== w) { canvas.width = w; canvas.height = h; } },
      // Dibuja el cuadro del segundo t y dice dónde quedaron los puntos.
      draw(t, seconds) {
        if (gl.isContextLost()) throw new Error('Se perdió la vista 3D.');
        if (trackFor !== seconds) { track = follow(seconds); trackFor = seconds; }
        const p = droneProgress(t, seconds), fol = track(p);
        const t1 = seconds - OUTRO, near1 = ease((t - .15) / 2.5) * (1 - ease((t - t1 + .3) / 2.7));
        // De lejos mira un poco hacia donde va la ruta, para girar menos al acercarse y
        // al alejarse. El giro se cuenta desde un punto fijo y así nunca da la vuelta entera.
        const intro = t < seconds / 2, ref = intro ? track(droneProgress(2.65, seconds)) : track(droneProgress(t1 - .3, seconds));
        const lean = clamp(wrap((intro ? ref : track(1)).h, 0) * .25, -.45, .45);
        const wd = wide(lean + (intro ? t - 2.65 : t - seconds) * .04);
        const turn = wrap(ref.h - wd.h, 0) + fol.h - ref.h;
        const pose = { x: lerp(wd.x, fol.x, near1), y: lerp(wd.y, fol.y, near1), z: lerp(wd.z, fol.z, near1), h: wd.h + turn * near1,
          pitch: lerp(wd.pitch, fol.pitch, near1), dist: Math.exp(lerp(Math.log(wd.dist), Math.log(fol.dist), near1)) };
        const cam = camera(pose), hd = total * p, W = canvas.width, H = canvas.height, k = W / 1080;
        gl.viewport(0, 0, W, H);
        gl.disable(gl.BLEND); gl.disable(gl.DEPTH_TEST); gl.depthMask(true); gl.disable(gl.STENCIL_TEST); gl.clear(gl.DEPTH_BUFFER_BIT);
        gl.useProgram(sky.p);
        gl.uniform3fv(sky.u.F, cam.F); gl.uniform3fv(sky.u.R, cam.R); gl.uniform3fv(sky.u.U, cam.U);
        gl.uniform3f(sky.u.t, cam.tx, cam.ty, SHIFT); gl.uniform3fv(sky.u.hz, HORIZON); gl.uniform3fv(sky.u.zn, ZENITH);
        gl.drawArrays(gl.TRIANGLES, 0, 3);
        gl.enable(gl.DEPTH_TEST); gl.depthFunc(gl.LEQUAL);
        gl.useProgram(land.p);
        gl.uniformMatrix4fv(land.u.M, false, cam.m); gl.uniform3fv(land.u.eye, cam.E); gl.uniform3fv(land.u.fogC, HORIZON);
        gl.uniform2f(land.u.fog, pose.dist * 1.1, farH * .62); gl.uniform1i(land.u.tex, 0); gl.activeTexture(gl.TEXTURE0);
        const cut = farH * 2 / (nF - 1) * .5;
        for (const l of layers) {
          if (l.far) gl.uniform4f(land.u.hole, near.x0 + cut, near.y0 + cut, near.x1 - cut, near.y1 - cut); else gl.uniform4f(land.u.hole, 1, 1, 0, 0);
          gl.bindTexture(gl.TEXTURE_2D, l.t); gl.bindVertexArray(l.m.vao); gl.drawElements(gl.TRIANGLES, l.m.n, gl.UNSIGNED_INT, 0);
        }
        gl.enable(gl.BLEND); gl.blendFuncSeparate(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA, gl.ONE, gl.ONE); gl.depthMask(false);
        gl.useProgram(line.p); gl.bindVertexArray(lvao);
        gl.uniformMatrix4fv(line.u.M, false, cam.m); gl.uniform2f(line.u.vp, W / 2, H / 2); gl.uniform1f(line.u.near, cam.n); gl.uniform1f(line.u.ref, pose.dist);
        // once: lo transparente se pinta una sola vez por píxel, porque los pedazos se
        // montan. Primero el centro y después los bordes suaves donde no hay centro.
        const pass = ({ w, from = -1, to = hd, color = null, alpha = 1, lift, cap = 1, once = false, hidden = false }) => {
          gl.depthFunc(hidden ? gl.GREATER : gl.LEQUAL);
          gl.uniform1f(line.u.w, w / 2 * k); gl.uniform1f(line.u.cap, cap); gl.uniform2f(line.u.span, from, to); gl.uniform4fv(line.u.flatC, color || [0, 0, 0, 0]); gl.uniform1f(line.u.alpha, alpha); gl.uniform1f(line.u.lift, lift);
          if (once) { gl.enable(gl.STENCIL_TEST); gl.clear(gl.STENCIL_BUFFER_BIT); gl.stencilFunc(gl.EQUAL, 0, 255); gl.stencilOp(gl.KEEP, gl.KEEP, gl.INCR); }
          else gl.disable(gl.STENCIL_TEST);
          for (const part of once ? [1, 2] : [0]) { gl.uniform1i(line.u.part, part); gl.drawElements(gl.TRIANGLES, quads * 6, gl.UNSIGNED_INT, 0); }
        };
        const up = pose.dist * .012;
        pass({ w: 9, from: hd, to: total + 1, color: [1, 1, 1, .55], lift: up, once: true });  // lo que falta
        pass({ w: 15, alpha: .3, lift: up, once: true, hidden: true });                        // recorrido detrás de una montaña
        pass({ w: 25, color: [.043, .051, .063, 1], lift: up });                               // borde oscuro
        pass({ w: 15, lift: up * 1.15 });                                                       // colores por pendiente
        pass({ w: 15, lift: up * 1.2, cap: 0 });                                                // cada color termina parejo
        gl.disable(gl.STENCIL_TEST);
        gl.bindVertexArray(null);
        const see = q => clear(cam.E, q) ? project(cam, q) : null;
        return { p, head: project(cam, at(hd)), start: see(start), end: p >= 1 ? see(end) : null, near: near1 };
      },
    };
  } catch (e) { free(); drop(); throw e; }
}
const wrap = (a, c) => c + Math.atan2(Math.sin(a - c), Math.cos(a - c));

// Cuánto de la ruta va recorrido en el segundo t (0 a 1).
const INTRO = 1.3, OUTRO = 3;
export function droneProgress(t, seconds) {
  const r = clamp((t - INTRO) / (seconds - OUTRO - INTRO), 0, 1);
  return r * .8 + r * r * (3 - 2 * r) * .2;
}
