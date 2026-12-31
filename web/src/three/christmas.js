// Modo Navidad alrededor de la casa: nieve cayendo junto a las paredes y posándose en sus altos, un
// suelo nevado que destella, abetos nevados y un muñeco de nieve fuera, luces a lo largo de los altos de
// las paredes exteriores y alrededor de las ventanas — y, de vez en cuando, el trineo de Papá Noel volando por encima.
//
// La nieve que cae y los destellos se calculan en la GPU desde un reloj (un uniform por fotograma),
// así que unos miles de copos no cuestan nada en la CPU. Con "reducir movimiento" activado, la nieve sigue
// cayendo, más despacio y directamente hacia abajo, y las luces se quedan fijas.
//
// Todo corre en cada fotograma mientras el modo está encendido, así que se mantiene barato para teléfonos. Lo que está
// fuera lo iluminan solo la luna y el cielo, en un pequeño shader propio: los materiales de serie
// calcularían cada lámpara de la casa (y sus sombras) para cada píxel de nieve. Los árboles y
// el muñeco de nieve son una malla que crece en la GPU, el trineo de Papá Noel un puñado, y las bombillas destellan
// en la GPU también.
import * as THREE from 'three';
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js';
import { cyl, mat, at, rng } from './kit.js';
import { calm, tierGeometry } from './festive.js';

const TAU = Math.PI * 2;
const smooth = (x) => { const t = Math.min(1, Math.max(0, x)); return t * t * (3 - 2 * t); };
const backOut = (x) => { const t = Math.min(1, Math.max(0, x)) - 1; return 1 + t * t * (2.6 * t + 1.6); };

let dotTexture = null;
// Un punto redondo suave, para copos de nieve, destellos y las bombillas a lo largo de las paredes.
function dot() {
  if (dotTexture) return dotTexture;
  const c = document.createElement('canvas');
  c.width = c.height = 64;
  const g = c.getContext('2d');
  const grad = g.createRadialGradient(32, 32, 0, 32, 32, 32);
  grad.addColorStop(0, 'rgba(255,255,255,1)');
  grad.addColorStop(0.35, 'rgba(255,255,255,0.85)');
  grad.addColorStop(1, 'rgba(255,255,255,0)');
  g.fillStyle = grad;
  g.fillRect(0, 0, 64, 64);
  dotTexture = new THREE.CanvasTexture(c);
  dotTexture.colorSpace = THREE.SRGBColorSpace;
  return dotTexture;
}

// Píxeles por metro a un metro de la cámara, para tamaños de punto dados en metros.
const drawSize = new THREE.Vector2();
function pointScale(renderer, camera) {
  renderer.getDrawingBufferSize(drawSize);
  return drawSize.y / (2 * Math.tan(THREE.MathUtils.degToRad(camera.fov) / 2));
}

/* ---------- nieve que cae ---------- */

const SNOW_VERTEX = /* glsl */ `
  attribute float speed;
  attribute float size;
  attribute float phase;
  uniform float time;
  uniform float scale;
  uniform float wind;
  uniform float sway;
  uniform float roofY;
  uniform float opacity;
  uniform vec4 area;   // x0, z0, ancho, profundidad de la caja por la que cae la nieve
  uniform vec2 column; // su suelo y altura
  uniform vec4 roof;   // minX, minZ, maxX, maxZ de la casa: la nieve se posa en sus paredes ahí
  varying float vAlpha;
  void main() {
    vec3 p = position;
    p.y = column.x + mod(p.y - column.x - time * speed, column.y);
    p.x = area.x + mod(p.x - area.x + time * wind * (0.6 + phase * 0.8), area.z);
    float w = time * (0.45 + phase * 0.9) + phase * 40.0;
    p.x += sin(w) * 0.14 * sway;
    p.z += cos(w * 0.77) * 0.14 * sway;
    // Entra por arriba, sale por abajo y por los extremos de los que el viento la trae de vuelta.
    float a = smoothstep(column.x, column.x + 0.3, p.y) * (1.0 - smoothstep(column.x + column.y - 1.0, column.x + column.y, p.y));
    a *= smoothstep(0.0, 1.2, min(p.x - area.x, area.x + area.z - p.x));
    if (p.x > roof.x && p.x < roof.z && p.z > roof.y && p.z < roof.w) a *= smoothstep(roofY, roofY + 0.3, p.y);
    vec4 mv = modelViewMatrix * vec4(p, 1.0);
    gl_PointSize = max(1.5, size * scale / -mv.z);
    gl_Position = projectionMatrix * mv;
    vAlpha = a * opacity * (0.5 + 0.5 * phase);
  }
`;
const SNOW_FRAGMENT = /* glsl */ `
  uniform sampler2D map;
  varying float vAlpha;
  void main() {
    float a = texture2D(map, gl_PointCoord).a * vAlpha;
    if (a < 0.01) discard;
    gl_FragColor = vec4(0.93, 0.96, 1.0, a);
  }
`;

// Copos cayendo por `box` ({ x0, x1, z0, z1, y0, y1 }), más cuantos más grande es.
function snowfall(box, rand) {
  const w = box.x1 - box.x0;
  const d = box.z1 - box.z0;
  const h = box.y1 - box.y0;
  const n = Math.round(Math.min(4200, Math.max(1500, w * d * h * 1.25)));
  const pos = new Float32Array(n * 3);
  const speed = new Float32Array(n);
  const size = new Float32Array(n);
  const phase = new Float32Array(n);
  for (let i = 0; i < n; i++) {
    pos[i * 3] = box.x0 + rand() * w;
    pos[i * 3 + 1] = box.y0 + rand() * h;
    pos[i * 3 + 2] = box.z0 + rand() * d;
    // La mayoría de los copos son pequeños; unos pocos grandes, lentos y suaves derivan más cerca del ojo.
    const r = rand();
    size[i] = r < 0.72 ? 0.028 + rand() * 0.018 : r < 0.95 ? 0.05 + rand() * 0.02 : 0.08 + rand() * 0.04;
    speed[i] = (0.35 + rand() * 0.35) * (size[i] > 0.07 ? 0.7 : 1);
    phase[i] = rand();
  }
  const geo = new THREE.BufferGeometry()
    .setAttribute('position', new THREE.BufferAttribute(pos, 3))
    .setAttribute('speed', new THREE.BufferAttribute(speed, 1))
    .setAttribute('size', new THREE.BufferAttribute(size, 1))
    .setAttribute('phase', new THREE.BufferAttribute(phase, 1));
  const uniforms = {
    map: { value: dot() }, time: { value: 0 }, scale: { value: 800 }, opacity: { value: 0 },
    wind: { value: 0.12 }, sway: { value: 1 }, roofY: { value: 3 },
    area: { value: new THREE.Vector4(box.x0, box.z0, w, d) },
    column: { value: new THREE.Vector2(box.y0, h) },
    roof: { value: new THREE.Vector4() },
  };
  const points = new THREE.Points(geo, new THREE.ShaderMaterial({
    uniforms, vertexShader: SNOW_VERTEX, fragmentShader: SNOW_FRAGMENT, transparent: true, depthWrite: false,
  }));
  points.frustumCulled = false;
  points.onBeforeRender = (renderer, scene, camera) => { uniforms.scale.value = pointScale(renderer, camera); };
  return { points, uniforms };
}

/* ---------- el suelo ---------- */

// El suelo alrededor de la casa: blanco, sombreado en ventisqueros suaves, desvaneciéndose en la noche, con una
// sombra suave bajo cada cosa en `spots` ([x, z, r] desde su centro). Lo iluminan solo la luna
// y el cielo (ver update), así que cuesta casi nada llene lo que llene de la vista.
const GROUND_VERTEX = /* glsl */ `
  varying vec2 vUv;
  void main() {
    vUv = uv;
    gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
  }
`;
const GROUND_FRAGMENT = /* glsl */ `
  uniform sampler2D map;
  uniform sampler2D alphaMap;
  uniform vec3 light;
  uniform vec3 glow;
  uniform float opacity;
  varying vec2 vUv;
  void main() {
    vec3 c = texture2D(map, vUv).rgb * light + glow;
    gl_FragColor = vec4(c, texture2D(alphaMap, vUv).g * opacity);
  }
`;
function snowGround(radius, spots, rand) {
  const size = 512;
  const c = document.createElement('canvas');
  c.width = c.height = size;
  const g = c.getContext('2d');
  g.fillStyle = '#ffffff';
  g.fillRect(0, 0, size, size);
  for (let i = 0; i < 70; i++) {
    const x = rand() * size;
    const y = rand() * size;
    const r = 20 + rand() * 70;
    const grad = g.createRadialGradient(x, y, 0, x, y, r);
    grad.addColorStop(0, `rgba(170,190,220,${0.1 + rand() * 0.12})`);
    grad.addColorStop(1, 'rgba(170,190,220,0)');
    g.fillStyle = grad;
    g.fillRect(x - r, y - r, r * 2, r * 2);
  }
  // La uv del círculo corre a lo largo de x y contra z (está tumbado plano), el lienzo de arriba abajo.
  const px = size / (2 * radius);
  for (const [x, z, r] of spots) {
    const u = size / 2 + x * px;
    const v = size / 2 + z * px;
    const R = r * px;
    const grad = g.createRadialGradient(u, v, 0, u, v, R);
    grad.addColorStop(0, 'rgba(80,100,140,0.45)');
    grad.addColorStop(0.55, 'rgba(90,110,150,0.25)');
    grad.addColorStop(1, 'rgba(90,110,150,0)');
    g.fillStyle = grad;
    g.fillRect(u - R, v - R, R * 2, R * 2);
  }
  const map = new THREE.CanvasTexture(c);
  map.colorSpace = THREE.SRGBColorSpace;

  const a = document.createElement('canvas');
  a.width = a.height = 256;
  const ag = a.getContext('2d');
  const grad = ag.createRadialGradient(128, 128, 20, 128, 128, 128);
  grad.addColorStop(0, '#ffffff');
  grad.addColorStop(0.6, '#ffffff');
  grad.addColorStop(1, '#000000');
  ag.fillStyle = grad;
  ag.fillRect(0, 0, 256, 256);
  const alpha = new THREE.CanvasTexture(a);

  const uniforms = {
    map: { value: map }, alphaMap: { value: alpha }, opacity: { value: 0 },
    light: { value: new THREE.Vector3(1, 1, 1) },
    glow: { value: lit('#2a3a5c', 0.9) },
  };
  const material = new THREE.ShaderMaterial({
    uniforms, vertexShader: GROUND_VERTEX, fragmentShader: GROUND_FRAGMENT, transparent: true, depthWrite: false,
  });
  const mesh = new THREE.Mesh(new THREE.CircleGeometry(radius, 64), material);
  mesh.rotation.x = -Math.PI / 2;
  return { mesh, uniforms, albedo: new THREE.Color('#e3eaf5') };
}

// Un color (hex sRGB) por una intensidad, en luz lineal, como vector para un uniform.
function lit(hex, k = 1) {
  const c = new THREE.Color(hex).multiplyScalar(k);
  return new THREE.Vector3(c.r, c.g, c.b);
}

/* ---------- mallas a la luz de la luna ---------- */

// Cosas de fuera, todas en una geometría: cada vértice tiene su color, su resplandor (emisivo) y
// de dónde crece su cosa desde la nieve, con el retraso antes de hacerlo. Luz difusa
// solo de la luna y el cielo, como lo calcularía MeshStandardMaterial.
const MOONLIT_VERTEX = /* glsl */ `
  attribute vec3 color;
  attribute vec3 glow;
  attribute vec4 grow; // xyz: el pie del que crece; w: su retraso
  uniform float growth;
  uniform float rising;
  uniform float still;
  varying vec3 vColor;
  varying vec3 vGlow;
  varying vec3 vNormal;
  float ease(float x) { float t = clamp(x, 0.0, 1.0); return t * t * (3.0 - 2.0 * t); }
  float backOut(float x) { float t = clamp(x, 0.0, 1.0) - 1.0; return 1.0 + t * t * (2.6 * t + 1.6); }
  void main() {
    float k = (growth * 1.8 - grow.w) / 0.8;
    float e = rising > 0.5 ? (still > 0.5 ? ease(k) : backOut(k)) : ease(growth * 1.8 - grow.w * 0.3);
    vec3 p = grow.xyz + (position - grow.xyz) * max(0.001, e);
    vColor = color;
    vGlow = glow;
    vNormal = normalize(mat3(modelMatrix) * normal);
    gl_Position = projectionMatrix * modelViewMatrix * vec4(p, 1.0);
  }
`;
const MOONLIT_FRAGMENT = /* glsl */ `
  uniform vec3 moonDir;
  uniform vec3 moonColor;
  uniform vec3 sky;
  uniform vec3 earth;
  varying vec3 vColor;
  varying vec3 vGlow;
  varying vec3 vNormal;
  void main() {
    vec3 n = normalize(vNormal) * (gl_FrontFacing ? 1.0 : -1.0);
    vec3 light = moonColor * max(dot(n, moonDir), 0.0) + mix(earth, sky, 0.5 * n.y + 0.5);
    gl_FragColor = vec4(vColor * light * 0.31830989 + vGlow, 1.0);
  }
`;

function moonlitMaterial(sky) {
  return new THREE.ShaderMaterial({
    uniforms: { ...sky, growth: { value: 1 }, rising: { value: 1 }, still: { value: 1 } },
    vertexShader: MOONLIT_VERTEX, fragmentShader: MOONLIT_FRAGMENT, side: THREE.DoubleSide,
  });
}

// Las mallas de `obj` como geometrías simples para una malla a la luz de la luna —en el espacio del padre de obj, o con
// `local` en el propio de obj— cada una con el color y resplandor de su material, creciendo desde `foot` tras
// `delay`. `flat` da normales facetadas; las mallas bajo `skip` se dejan fuera.
function bake(obj, { foot = obj.position, delay = 0, flat = false, local = false, skip = [] } = {}) {
  obj.updateMatrixWorld(true);
  const base = local ? obj.matrixWorld.clone().invert()
    : obj.parent ? obj.parent.matrixWorld.clone().invert() : new THREE.Matrix4();
  const f = [foot.x, foot.y, foot.z, delay];
  const fill = (n, v) => { const a = new Float32Array(n * v.length); for (let i = 0; i < a.length; i++) a[i] = v[i % v.length]; return a; };
  const out = [];
  const visit = (o) => {
    if (skip.includes(o)) return;
    if (o.isMesh) {
      const g = o.geometry.index ? o.geometry.toNonIndexed() : o.geometry.clone();
      for (const name of Object.keys(g.attributes)) if (!['position', 'normal', 'color'].includes(name)) g.deleteAttribute(name);
      g.applyMatrix4(new THREE.Matrix4().multiplyMatrices(base, o.matrixWorld));
      if (flat || !g.attributes.normal) g.computeVertexNormals();
      const n = g.attributes.position.count;
      const m = o.material;
      if (!g.attributes.color) {
        // El metal tiene poco color propio a la luz de la luna: más oscuro, y su resplandor hace el resto.
        g.setAttribute('color', new THREE.BufferAttribute(fill(n, m.color.clone().multiplyScalar(1 - (m.metalness || 0) * 0.55).toArray()), 3));
      }
      const e = m.emissive ? m.emissive.clone().multiplyScalar(m.emissiveIntensity ?? 1) : new THREE.Color(0);
      g.setAttribute('glow', new THREE.BufferAttribute(fill(n, e.toArray()), 3));
      g.setAttribute('grow', new THREE.BufferAttribute(fill(n, f), 4));
      out.push(g);
    }
    for (const c of o.children) visit(c);
  };
  visit(obj);
  return out;
}

// Cambia las mallas de `group` (menos las bajo `skip`) por una malla a la luz de la luna en su lugar.
function flatten(group, material, skip = []) {
  const geos = bake(group, { local: true, skip });
  const gone = [];
  const visit = (o) => { if (skip.includes(o)) return; if (o.isMesh) gone.push(o); for (const c of o.children) visit(c); };
  visit(group);
  for (const o of gone) o.parent.remove(o);
  if (geos.length) group.add(new THREE.Mesh(mergeGeometries(geos), material));
}

const GLINT_VERTEX = /* glsl */ `
  attribute float phase;
  uniform float time;
  uniform float scale;
  uniform float opacity;
  varying float vAlpha;
  void main() {
    float tw = sin(time * (0.6 + phase * 1.8) + phase * 60.0);
    vAlpha = pow(max(0.0, tw), 14.0) * opacity;
    vec4 mv = modelViewMatrix * vec4(position, 1.0);
    gl_PointSize = max(1.0, 0.06 * scale / -mv.z);
    gl_Position = projectionMatrix * mv;
  }
`;
const GLINT_FRAGMENT = /* glsl */ `
  uniform sampler2D map;
  varying float vAlpha;
  void main() {
    float a = texture2D(map, gl_PointCoord).a * vAlpha;
    if (a < 0.01) discard;
    gl_FragColor = vec4(vec3(1.7, 1.85, 2.2) * a, 1.0);
  }
`;

// Destellos que atrapan la luz aquí y allá en la nieve.
function glints(points, rand) {
  const n = points.length / 3;
  const geo = new THREE.BufferGeometry()
    .setAttribute('position', new THREE.Float32BufferAttribute(points, 3))
    .setAttribute('phase', new THREE.BufferAttribute(Float32Array.from({ length: n }, () => rand()), 1));
  const uniforms = { map: { value: dot() }, time: { value: 0 }, scale: { value: 800 }, opacity: { value: 0 } };
  const mesh = new THREE.Points(geo, new THREE.ShaderMaterial({
    uniforms, vertexShader: GLINT_VERTEX, fragmentShader: GLINT_FRAGMENT,
    transparent: true, depthWrite: false, blending: THREE.AdditiveBlending,
  }));
  mesh.frustumCulled = false;
  mesh.onBeforeRender = (renderer, scene, camera) => { uniforms.scale.value = pointScale(renderer, camera); };
  return { mesh, uniforms };
}

/* ---------- fuera: abetos y un muñeco de nieve ---------- */

// Agujas oscuras con nieve sobre cada punta.
const SNOWY_NEEDLES = { base: '#143524', tip: '#f2f6fb' };
// Solo horneado (ver bake): sus colores están en la geometría.
const firMaterial = new THREE.MeshStandardMaterial({ roughness: 0.95 });

function colored(geo, hex) {
  const c = new THREE.Color(hex);
  const n = geo.attributes.position.count;
  const colors = new Float32Array(n * 3);
  for (let i = 0; i < n; i++) { colors[i * 3] = c.r; colors[i * 3 + 1] = c.g; colors[i * 3 + 2] = c.b; }
  geo.setAttribute('color', new THREE.BufferAttribute(colors, 3));
  return geo;
}

// Un abeto nevado de `h` metros de alto, todo una malla: su tronco, sus pisos y un montículo de nieve alrededor.
// Devuelve la malla y el radio exterior a una altura, para las luces que algunos llevan.
function fir(h, material, rand) {
  const R = h * (0.27 + rand() * 0.07);
  const trunkH = h * 0.12;
  const y0 = trunkH * 0.8;
  const span = h - y0;
  const tiers = Math.min(5, 3 + Math.round(h));
  const geos = [colored(cyl(R * 0.08, R * 0.11, trunkH + 0.05, null, 7).geometry, '#3b2a1d')];
  const mound = new THREE.SphereGeometry(1, 12, 5, 0, TAU, 0, Math.PI / 2);
  mound.scale(R * 0.95, 0.09, R * 0.95);
  geos.push(colored(mound, '#eef3fa'));
  const radiusAt = (y) => R * Math.max(0, 1 - (y - y0) / span);
  const tierH = (span / tiers) * 1.7;
  const rings = [];
  for (let i = 0; i < tiers; i++) {
    const yb = y0 + (span - tierH * 0.55) * (i / Math.max(1, tiers - 1));
    const yt = Math.min(h, yb + tierH);
    const rb = radiusAt(yb) * 1.1;
    const rt = Math.max(0.01, radiusAt(yt) * 0.3);
    rings.push({ yb, yt, rb, rt });
    const g = tierGeometry(rb, rt, yt - yb, 0.06 * h * 0.35, SNOWY_NEEDLES, rand);
    g.rotateY(rand() * TAU);
    g.translate(0, (yb + yt) / 2, 0);
    geos.push(g);
  }
  const mesh = new THREE.Mesh(mergeGeometries(geos), material);
  const outer = (y) => rings.reduce((best, t) => (y < t.yb || y > t.yt ? best
    : Math.max(best, t.rb + (t.rt - t.rb) * ((y - t.yb) / (t.yt - t.yb)))), 0);
  return { mesh, outer, y0, span };
}

// Un muñeco de nieve de tres bolas, con ojos y botones de carbón, nariz de zanahoria, brazos de ramita, sombrero y
// bufanda. Mira a lo largo de +z.
function snowman() {
  const g = new THREE.Group();
  const snow = new THREE.MeshStandardMaterial({ color: '#f4f7fc', roughness: 0.9, emissive: '#22304c', emissiveIntensity: 0.35 });
  const coal = mat('#15161a', { rough: 0.6 });
  const balls = [[0.3, 0.26], [0.22, 0.68], [0.155, 0.99]];
  for (const [r, y] of balls) {
    const ball = new THREE.Mesh(new THREE.SphereGeometry(r, 20, 14), snow);
    ball.position.y = y;
    ball.scale.y = 0.94;
    g.add(ball);
  }
  for (const x of [-0.05, 0.05]) g.add(at(new THREE.Mesh(new THREE.SphereGeometry(0.018, 8, 6), coal), x, 1.03, 0.14));
  for (const y of [0.6, 0.7, 0.8]) g.add(at(new THREE.Mesh(new THREE.SphereGeometry(0.02, 8, 6), coal), 0, y, 0.215 - Math.abs(y - 0.68) * 0.25));
  const nose = new THREE.Mesh(new THREE.ConeGeometry(0.025, 0.14, 10), mat('#ec7a1c', { rough: 0.5 }));
  nose.rotation.x = Math.PI / 2;
  nose.position.set(0, 0.99, 0.2);
  g.add(nose);
  const twig = mat('#4a3322', { rough: 0.9 });
  for (const side of [-1, 1]) {
    const arm = new THREE.Mesh(new THREE.CylinderGeometry(0.012, 0.016, 0.42, 6), twig);
    arm.position.set(side * 0.34, 0.78, 0);
    arm.rotation.z = side * -1.05;
    g.add(arm);
    const finger = new THREE.Mesh(new THREE.CylinderGeometry(0.008, 0.01, 0.12, 5), twig);
    finger.position.set(side * 0.5, 0.92, 0);
    finger.rotation.z = side * -0.3;
    g.add(finger);
  }
  const felt = mat('#1b1d24', { rough: 0.7 });
  g.add(at(cyl(0.13, 0.13, 0.015, felt, 20), 0, 1.11, 0));
  g.add(at(cyl(0.085, 0.09, 0.16, felt, 20), 0, 1.12, 0));
  g.add(at(cyl(0.091, 0.091, 0.03, mat('#b3202c', { rough: 0.6 }), 20), 0, 1.13, 0));
  const wool = mat('#c8102e', { rough: 0.95 });
  const scarf = new THREE.Mesh(new THREE.TorusGeometry(0.15, 0.035, 8, 20), wool);
  scarf.rotation.x = Math.PI / 2;
  scarf.position.y = 0.86;
  g.add(scarf);
  const tail = new THREE.Mesh(new THREE.BoxGeometry(0.07, 0.24, 0.025), wool);
  tail.position.set(0.09, 0.74, 0.17);
  tail.rotation.z = 0.25;
  g.add(tail);
  return g;
}

/* ---------- Papá Noel ---------- */

// Un reno mirando a lo largo de +z, sus patas en pivotes para poder galopar por el aire.
function reindeer(nose) {
  const g = new THREE.Group();
  const fur = mat('#7a5534', { rough: 0.9 });
  const pale = mat('#c9a77d', { rough: 0.9 });
  const dark = mat('#2b1d14', { rough: 0.8 });
  const body = new THREE.Mesh(new THREE.CapsuleGeometry(0.13, 0.36, 4, 10), fur);
  body.rotation.x = Math.PI / 2;
  body.position.y = 0.5;
  g.add(body);
  const neck = new THREE.Mesh(new THREE.CylinderGeometry(0.06, 0.08, 0.3, 8), fur);
  neck.position.set(0, 0.68, 0.27);
  neck.rotation.x = 0.6;
  g.add(neck);
  const head = new THREE.Mesh(new THREE.CapsuleGeometry(0.065, 0.12, 4, 8), fur);
  head.rotation.x = Math.PI / 2 - 0.25;
  head.position.set(0, 0.82, 0.38);
  g.add(head);
  const muzzle = new THREE.Mesh(new THREE.SphereGeometry(0.05, 8, 6), pale);
  muzzle.position.set(0, 0.79, 0.47);
  g.add(muzzle);
  const noseMat = nose
    ? new THREE.MeshStandardMaterial({ color: '#ff2a2a', emissive: '#ff1a1a', emissiveIntensity: 3.2, roughness: 0.3 })
    : dark;
  g.add(at(new THREE.Mesh(new THREE.SphereGeometry(nose ? 0.034 : 0.022, 10, 8), noseMat), 0, 0.8, 0.52));
  const antler = mat('#d8c19a', { rough: 0.7 });
  for (const side of [-1, 1]) {
    const main = new THREE.Mesh(new THREE.CylinderGeometry(0.008, 0.012, 0.2, 5), antler);
    main.position.set(side * 0.06, 0.95, 0.33);
    main.rotation.z = side * -0.5;
    main.rotation.x = -0.3;
    g.add(main);
    const tine = new THREE.Mesh(new THREE.CylinderGeometry(0.006, 0.009, 0.09, 5), antler);
    tine.position.set(side * 0.1, 0.99, 0.37);
    tine.rotation.z = side * 0.2;
    tine.rotation.x = 0.5;
    g.add(tine);
    const ear = new THREE.Mesh(new THREE.ConeGeometry(0.025, 0.07, 6), fur);
    ear.position.set(side * 0.07, 0.88, 0.32);
    ear.rotation.z = side * -1.2;
    g.add(ear);
  }
  g.add(at(new THREE.Mesh(new THREE.SphereGeometry(0.04, 8, 6), pale), 0, 0.55, -0.31));
  // Un arnés rojo con un cascabel dorado.
  const strap = new THREE.Mesh(new THREE.TorusGeometry(0.135, 0.018, 6, 16), mat('#b3202c', { rough: 0.5 }));
  strap.position.set(0, 0.5, 0.12);
  g.add(strap);
  g.add(at(new THREE.Mesh(new THREE.SphereGeometry(0.03, 8, 6), mat('#e0b64a', { rough: 0.3, metal: 0.8 })), 0, 0.36, 0.14));
  const legs = [];
  for (const [x, z, front] of [[-0.07, 0.2, 1], [0.07, 0.2, 1], [-0.07, -0.2, 0], [0.07, -0.2, 0]]) {
    const hip = new THREE.Group();
    hip.position.set(x, 0.45, z);
    const leg = new THREE.Mesh(new THREE.CylinderGeometry(0.022, 0.018, 0.36, 6), fur);
    leg.position.y = -0.18;
    const hoof = new THREE.Mesh(new THREE.CylinderGeometry(0.022, 0.024, 0.04, 6), dark);
    hoof.position.y = -0.37;
    hip.add(leg, hoof);
    hip.userData.front = front;
    legs.push(hip);
    g.add(hip);
  }
  g.userData.legs = legs;
  return g;
}

// Papá Noel en su trineo con un saco de regalos tras él y cuatro renos delante, todos
// mirando a lo largo de +z. Devuelve el grupo, los renos y de dónde dejan chispas los patines.
function sleighTeam(material) {
  const team = new THREE.Group();
  const sleigh = new THREE.Group();
  team.add(sleigh);
  const red = new THREE.MeshStandardMaterial({ color: '#b5121b', roughness: 0.4, metalness: 0.15 });
  const gold = new THREE.MeshStandardMaterial({ color: '#e2b552', roughness: 0.25, metalness: 0.85, emissive: '#5a3a00', emissiveIntensity: 0.4 });

  // El cuerpo: un perfil lateral con el frente rizado, extruido a lo ancho del trineo.
  const W = 0.62;
  const shape = new THREE.Shape();
  shape.moveTo(-0.6, 0);
  shape.lineTo(-0.62, 0.6);
  shape.quadraticCurveTo(-0.6, 0.66, -0.5, 0.62);
  shape.lineTo(-0.34, 0.34);
  shape.lineTo(0.3, 0.32);
  shape.quadraticCurveTo(0.6, 0.36, 0.62, 0.52);
  shape.quadraticCurveTo(0.7, 0.36, 0.5, 0.12);
  shape.quadraticCurveTo(0.42, 0, 0.3, 0);
  shape.lineTo(-0.6, 0);
  const bodyGeo = new THREE.ExtrudeGeometry(shape, { depth: W, bevelEnabled: true, bevelSize: 0.02, bevelThickness: 0.02, bevelSegments: 2, curveSegments: 10 });
  bodyGeo.rotateY(-Math.PI / 2);
  bodyGeo.translate(W / 2, 0.12, 0);
  sleigh.add(new THREE.Mesh(bodyGeo, red));
  // Un ribete dorado a lo largo de cada lado.
  for (const side of [-1, 1]) {
    const trim = new THREE.Mesh(new THREE.BoxGeometry(0.02, 0.035, 0.86), gold);
    trim.position.set(side * (W / 2 + 0.02), 0.3, 0);
    sleigh.add(trim);
  }
  // Patines que se rizan hacia arriba delante, sobre puntales.
  for (const side of [-1, 1]) {
    const x = side * (W / 2 - 0.04);
    const curve = new THREE.CatmullRomCurve3([
      new THREE.Vector3(x, 0.02, -0.72), new THREE.Vector3(x, -0.04, -0.5), new THREE.Vector3(x, -0.04, 0.45),
      new THREE.Vector3(x, 0.02, 0.72), new THREE.Vector3(x, 0.18, 0.82), new THREE.Vector3(x, 0.26, 0.72),
    ]);
    sleigh.add(new THREE.Mesh(new THREE.TubeGeometry(curve, 40, 0.018, 6), gold));
    for (const z of [-0.4, 0.3]) sleigh.add(at(new THREE.Mesh(new THREE.CylinderGeometry(0.012, 0.012, 0.16, 6), gold), x, 0.04, z));
  }

  // Papá Noel, sentado atrás.
  const santa = new THREE.Group();
  santa.position.set(0, 0.34, -0.3);
  const coat = mat('#c8141e', { rough: 0.7 });
  const fur = mat('#f3f1ec', { rough: 0.95 });
  const skin = mat('#f0bfa0', { rough: 0.8 });
  const torso = new THREE.Mesh(new THREE.SphereGeometry(0.2, 16, 12), coat);
  torso.scale.set(1, 1.15, 0.95);
  torso.position.y = 0.2;
  santa.add(torso);
  santa.add(at(cyl(0.2, 0.2, 0.05, mat('#17181c', { rough: 0.5 }), 16), 0, 0.14, 0));
  santa.add(at(new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.045, 0.02), gold), 0, 0.165, 0.2));
  santa.add(at(new THREE.Mesh(new THREE.SphereGeometry(0.1, 14, 10), skin), 0, 0.5, 0.02));
  const beard = new THREE.Mesh(new THREE.ConeGeometry(0.1, 0.2, 12), fur);
  beard.rotation.x = Math.PI;
  beard.position.set(0, 0.4, 0.07);
  santa.add(beard);
  santa.add(at(new THREE.Mesh(new THREE.SphereGeometry(0.022, 8, 6), mat('#e7928a', { rough: 0.6 })), 0, 0.5, 0.115));
  const brim = new THREE.Mesh(new THREE.TorusGeometry(0.095, 0.03, 8, 18), fur);
  brim.rotation.x = Math.PI / 2;
  brim.position.y = 0.58;
  santa.add(brim);
  const hat = new THREE.Mesh(new THREE.ConeGeometry(0.095, 0.24, 14), coat);
  hat.position.set(0, 0.68, -0.03);
  hat.rotation.x = -0.45;
  santa.add(hat);
  santa.add(at(new THREE.Mesh(new THREE.SphereGeometry(0.035, 10, 8), fur), 0, 0.76, -0.12));
  for (const side of [-1, 1]) {
    const arm = new THREE.Mesh(new THREE.CapsuleGeometry(0.05, 0.2, 4, 8), coat);
    arm.position.set(side * 0.17, 0.26, 0.12);
    arm.rotation.x = 1.1;
    santa.add(arm);
    santa.add(at(new THREE.Mesh(new THREE.SphereGeometry(0.045, 8, 6), mat('#202227', { rough: 0.7 })), side * 0.15, 0.2, 0.25));
  }
  sleigh.add(santa);
  // Su saco, abultado de regalos.
  const sack = new THREE.Mesh(new THREE.SphereGeometry(0.22, 14, 10), mat('#7a4f2c', { rough: 0.95 }));
  sack.scale.set(1, 1.1, 0.9);
  sack.position.set(0, 0.52, -0.52);
  sleigh.add(sack);
  for (const [x, c] of [[-0.1, '#2e7d4f'], [0.1, '#2e4fa8']]) {
    const gift = new THREE.Mesh(new THREE.BoxGeometry(0.12, 0.12, 0.12), mat(c, { rough: 0.6 }));
    gift.position.set(x, 0.74, -0.5);
    gift.rotation.y = x * 4;
    sleigh.add(gift);
  }

  // El equipo: dos parejas, Rudolph al frente a la izquierda.
  const deer = [];
  for (let row = 0; row < 2; row++) {
    for (const side of [-1, 1]) {
      const r = reindeer(row === 1 && side === -1);
      r.position.set(side * 0.24, -0.08, 1.35 + row * 0.95);
      r.userData.phase = row * 1.3 + (side > 0 ? 0.5 : 0);
      deer.push(r);
      team.add(r);
    }
  }
  // Riendas de las manos de Papá Noel al arnés de los de delante.
  const reins = [];
  for (const side of [-1, 1]) {
    reins.push(side * 0.15, 0.55, -0.05, side * 0.24, 0.43, 1.45);
    reins.push(side * 0.24, 0.43, 1.45, side * 0.24, 0.43, 2.4);
  }
  team.add(new THREE.LineSegments(new THREE.BufferGeometry().setAttribute('position', new THREE.Float32BufferAttribute(reins, 3)),
    new THREE.LineBasicMaterial({ color: '#d8b04a' })));
  // Unas docenas de dibujos en vez de un par de cientos: el trineo con Papá Noel es uno, cada
  // reno uno y una pata cada uno.
  flatten(sleigh, material);
  for (const r of deer) {
    for (const leg of r.userData.legs) flatten(leg, material);
    flatten(r, material, r.userData.legs);
  }
  return { team, deer };
}

/* ---------- las luces a lo largo de las paredes y en los árboles ---------- */

// Bombillas grandes multicolores a la antigua, y blancas cálidas.
const MULTI = ['#ff3b3b', '#ffb21f', '#2fd85c', '#3b82ff', '#ff4fd2', '#fff1c9'];
const WARM = ['#ffd47a', '#ffe7b3', '#ffc35a'];

// Las bombillas destellan en la GPU: cada una tiene su color y una fase, la hebra un reloj y un nivel.
const BULB_VERTEX = /* glsl */ `
  attribute vec3 color;
  attribute float phase;
  uniform float time;
  uniform float level;
  uniform float still;
  uniform float size;
  uniform float scale;
  varying vec3 vColor;
  void main() {
    float tw = still > 0.5 ? 1.0 : 0.55 + 0.45 * sin(time * (0.8 + phase) + phase * 30.0);
    vColor = color * level * tw;
    vec4 mv = modelViewMatrix * vec4(position, 1.0);
    gl_PointSize = size * scale / -mv.z;
    gl_Position = projectionMatrix * mv;
  }
`;
const BULB_FRAGMENT = /* glsl */ `
  uniform sampler2D map;
  varying vec3 vColor;
  void main() {
    float a = texture2D(map, gl_PointCoord).a;
    if (a < 0.01) discard;
    gl_FragColor = vec4(vColor, a);
  }
`;
// Un conjunto de uniforms para cada hebra: todas destellan con el mismo reloj.
const bulbUniforms = () => ({
  map: { value: dot() }, time: { value: 0 }, level: { value: 0 }, still: { value: 0 }, scale: { value: 400 },
});

function bulbString(points, palette, size, uniforms, rand) {
  const n = points.length / 3;
  const colors = new Float32Array(n * 3);
  const c = new THREE.Color();
  for (let i = 0; i < n; i++) c.set(palette[i % palette.length]).toArray(colors, i * 3);
  const geo = new THREE.BufferGeometry()
    .setAttribute('position', new THREE.Float32BufferAttribute(points, 3))
    .setAttribute('color', new THREE.BufferAttribute(colors, 3))
    .setAttribute('phase', new THREE.BufferAttribute(Float32Array.from({ length: n }, () => rand()), 1));
  const pts = new THREE.Points(geo, new THREE.ShaderMaterial({
    uniforms: { ...uniforms, size: { value: size } }, vertexShader: BULB_VERTEX, fragmentShader: BULB_FRAGMENT,
    transparent: true, depthWrite: false, blending: THREE.AdditiveBlending,
  }));
  pts.visible = false;
  pts.frustumCulled = false;
  // Puntos dimensionados como los de PointsMaterial: `size` metros a la mitad de la altura del búfer de dibujo.
  pts.onBeforeRender = (renderer) => { renderer.getDrawingBufferSize(drawSize); uniforms.scale.value = drawSize.y / 2; };
  return { pts };
}

// Nieve sobre los altos de las paredes exteriores: montones de ella, una malla instanciada por lado, en
// `stretches` ({ axis, c, a, b, y }). La malla está en lo alto de la pared, así que escalarla en y
// deja que la nieve se pose y se derrita.
const lumpGeo = new THREE.SphereGeometry(1, 9, 6);
function wallSnow(stretches, material, rand) {
  const lumps = [];
  for (const s of stretches) {
    for (let u = s.a + 0.03; u < s.b - 0.02; u += 0.075) {
      const along = 0.075 + rand() * 0.03;
      const across = 0.12 + rand() * 0.025;
      const up = 0.028 + rand() * 0.022;
      const off = (rand() - 0.5) * 0.02;
      lumps.push(s.axis === 'x' ? [u, s.c + off, along, up, across, s.y] : [s.c + off, u, across, up, along, s.y]);
    }
  }
  if (!lumps.length) return null;
  const mesh = new THREE.InstancedMesh(lumpGeo, material, lumps.length);
  const m = new THREE.Matrix4();
  lumps.forEach(([x, z, sx, sy, sz], i) => mesh.setMatrixAt(i, m.makeScale(sx, sy, sz).setPosition(x, 0, z)));
  mesh.position.y = lumps[0][5] + 0.005;
  mesh.castShadow = false;
  mesh.receiveShadow = true;
  mesh.visible = false;
  return mesh;
}

/**
 * Modo Navidad alrededor de la casa. `houses` son los resultados de `buildHouse` de las plantas (su `decor`
 * dice dónde van las luces y la nieve en las paredes) con el grupo en el que está cada planta;
 * `azimuth()` es desde dónde mira la cámara, en grados, que Papá Noel cruza volando.
 */
export function createChristmas(scene, config, houses, { azimuth = () => config.camera.azimuth } = {}) {
  const root = new THREE.Group();
  root.visible = false;
  scene.add(root);
  const rand = rng(1225);
  const { minX, minZ, maxX, maxZ } = config.bounds;
  const cx = (minX + maxX) / 2;
  const cz = (minZ + maxZ) / 2;
  const span = Math.max(maxX - minX, maxZ - minZ);
  const groundR = span * 0.75 + 3.5;
  // El suelo está a la altura del pie del zócalo; en planta alta, en la calle, bajo el edificio.
  const ground0 = -(config.building?.baseElevation || 0) - 0.3;

  // La luna y el cielo iluminan todo lo de fuera (ver moonlit); sus uniforms se comparten.
  let moon = null;
  let hemi = null;
  scene.traverse((o) => { if (o.isDirectionalLight && !moon) moon = o; if (o.isHemisphereLight && !hemi) hemi = o; });
  const sky = {
    moonDir: { value: new THREE.Vector3(0, 1, 0) }, moonColor: { value: new THREE.Vector3() },
    sky: { value: new THREE.Vector3() }, earth: { value: new THREE.Vector3() },
  };
  const outsideMat = moonlitMaterial(sky);
  const santaMat = moonlitMaterial(sky);

  // Dónde termina la casa en una dirección: la distancia de su centro al borde del zócalo.
  const hw = (maxX - minX) / 2 + 0.35;
  const hd = (maxZ - minZ) / 2 + 0.35;
  const edge = (a) => Math.min(hw / Math.max(1e-3, Math.abs(Math.cos(a))), hd / Math.max(1e-3, Math.abs(Math.sin(a))));
  // La cámara mira desde esta dirección (x, z) por defecto; las cosas delante de la casa se quedan bajas.
  const az0 = THREE.MathUtils.degToRad(config.camera.azimuth);
  const front = (a) => Math.cos(a) * Math.sin(az0) + Math.sin(a) * Math.cos(az0);

  // Lo que está fuera, horneado en una malla que crece desde la nieve en la GPU: cada cosa
  // aparece por turnos. Las luces de los árboles crecen con ellos (growers).
  const parts = [];
  const growers = [];
  const spots = []; // [x, z, r] desde el centro: sombras suaves en la nieve

  // El muñeco de nieve, al lado de la esquina delantera de la casa, girado hacia la cámara.
  const man = snowman();
  {
    const a = Math.atan2(Math.cos(az0), Math.sin(az0)) + 0.62;
    const d = edge(a) + 0.9;
    man.position.set(cx + Math.cos(a) * d, ground0, cz + Math.sin(a) * d);
    man.rotation.y = az0 - 0.35;
    parts.push(...bake(man, { delay: 0.25 }));
    spots.push([man.position.x - cx, man.position.z - cz, 0.55]);
  }

  // Abetos en un anillo suelto alrededor de la casa: altos detrás y a los lados, pequeños delante.
  const strings = [];
  const bulbs = bulbUniforms();
  const firs = [];
  const count = Math.round(Math.min(22, Math.max(12, span * 1.5)));
  for (let i = 0; i < count; i++) {
    const a = (i / count) * TAU + (rand() - 0.5) * (TAU / count) * 0.8;
    const facing = front(a);
    let h = 1.1 + rand() * 1.3;
    let gap = 0.7 + rand() * 1.9;
    if (facing > 0.55) { h *= 0.55; gap += 1.2; }
    const d = edge(a) + gap + h * 0.25;
    const x = cx + Math.cos(a) * d;
    const z = cz + Math.sin(a) * d;
    if (d > groundR * 0.86) continue;
    if (Math.hypot(x - man.position.x, z - man.position.z) < 0.9) continue;
    if (firs.some((f) => Math.hypot(f.x - x, f.z - z) < 0.75)) continue;
    const tree = fir(h, firMaterial, rand);
    const delay = 0.1 + rand() * 0.8;
    tree.mesh.position.set(x, ground0, z);
    parts.push(...bake(tree.mesh, { delay, flat: true }));
    spots.push([x - cx, z - cz, h * 0.42]);
    firs.push({ x, z, tree, h, facing, delay });
  }
  const outside = new THREE.Group();
  root.add(outside);
  const ground = snowGround(groundR, spots, rand);
  ground.mesh.position.set(cx, ground0, cz);
  outside.add(ground.mesh);
  outside.add(new THREE.Mesh(mergeGeometries(parts), outsideMat));
  for (const g of parts) g.dispose();

  // Unos pocos de los altos a los lados y detrás llevan luces, blancas cálidas y de colores por turnos.
  const tall = firs.filter((f) => f.h > 1.4 && f.facing < 0.3);
  const pick = Math.min(4, tall.length);
  for (let k = 0; k < pick; k++) {
    const { x, z, tree, h, delay } = tall[Math.floor((k + 0.5) * tall.length / pick)];
    const pts = [];
    const turns = 3 + Math.round(h * 1.5);
    const n = Math.round(30 + h * 22);
    for (let i = 0; i < n; i++) {
      const s = (i + 0.5) / n;
      const y = tree.y0 + 0.05 + s * tree.span * 0.9;
      const a = s * turns * TAU;
      const r = tree.outer(y) * 1.02 + 0.03;
      pts.push(Math.cos(a) * r, y, Math.sin(a) * r);
    }
    const string = bulbString(pts, k % 2 ? MULTI : WARM, 0.17, bulbs, rand);
    const g = new THREE.Group();
    g.position.set(x, ground0, z);
    g.add(string.pts);
    outside.add(g);
    growers.push({ obj: g, delay });
    strings.push(string);
  }

  // Destellos en la nieve alrededor de la casa.
  const glintPts = [];
  for (let i = 0; i < 520; i++) {
    const a = rand() * TAU;
    const d = edge(a) + 0.15 + Math.sqrt(rand()) * (groundR * 0.78 - edge(a));
    glintPts.push(cx + Math.cos(a) * d, ground0 + 0.02, cz + Math.sin(a) * d);
  }
  const glint = glints(glintPts, rand);
  outside.add(glint.mesh);

  // Nieve: cayendo por una caja un poco más grande que la casa y su jardín.
  const pad = 3.5;
  const fall = snowfall({ x0: minX - pad, x1: maxX + pad, z0: minZ - pad, z1: maxZ + pad, y0: ground0, y1: 7 }, rand);
  root.add(fall.points);

  // Luces a lo largo de las paredes, emparentadas a las paredes para que se hundan con una pared recortada,
  // y la nieve sobre sus altos.
  const capMat = new THREE.MeshStandardMaterial({ color: '#f2f6fc', roughness: 0.92, emissive: '#26344f', emissiveIntensity: 0.45 });
  const caps = [];
  for (const { house } of houses) {
    for (const { parent, points, snow } of house.decor || []) {
      const cap = wallSnow(snow || [], capMat, rand);
      if (cap) { parent.add(cap); caps.push(cap); }
      if (!points.length) continue;
      const s = bulbString(points, MULTI, 0.2, bulbs, rand);
      parent.add(s.pts);
      strings.push(s);
    }
  }

  // Navidad en la calle real (config.entorno, modo realista): guirnaldas
  // colgando entre edificios, festón sobre el trazado de la calle y los
  // árboles que OSM tiene, vestidos de abeto con sus luces. Sin entorno
  // no se inventa calle: queda la Navidad de la casa de siempre.
  if (config.entorno) {
    const e = config.entorno;
    const calleY = config.building?.baseElevation > 0
      ? -config.building.baseElevation : -0.3;
    const centroide = (contorno) => contorno.reduce(
      (a, p) => [a[0] + p[0] / contorno.length, a[1] + p[1] / contorno.length],
      [0, 0]);
    // Catenaria de bombillas entre dos puntos, con su comba.
    const guirnalda = (a, b, palette) => {
      const dist = Math.hypot(b[0] - a[0], b[2] - a[2]);
      const n = Math.max(8, Math.round(dist / 0.55));
      const pts = [];
      for (let i = 0; i <= n; i++) {
        const s = i / n;
        pts.push(
          a[0] + (b[0] - a[0]) * s,
          a[1] + (b[1] - a[1]) * s - Math.sin(Math.PI * s) * Math.min(1.6, dist * 0.08),
          a[2] + (b[2] - a[2]) * s);
      }
      const s = bulbString(pts, palette, 0.22, bulbs, rand);
      root.add(s.pts);
      strings.push(s);
    };
    // Entre edificios: el propio y cada vecino cercano, y vecinos entre sí.
    const edificios = [
      ...(e.edificios[0] ? [{ c: centroide(e.edificios[0].contorno), h: e.edificios[0].altura }] : []),
      ...e.vecinos.map((v) => ({ c: centroide(v.contorno), h: v.altura })),
    ].filter(({ c }) => Math.hypot(c[0] - cx, c[1] - cz) < 70);
    let puestas = 0;
    for (let i = 0; i < edificios.length && puestas < 14; i++) {
      for (let j = i + 1; j < edificios.length && puestas < 14; j++) {
        const a = edificios[i]; const b = edificios[j];
        const dist = Math.hypot(a.c[0] - b.c[0], a.c[1] - b.c[1]);
        if (dist < 9 || dist > 55) continue;
        const y = calleY + Math.min(9, Math.min(a.h, b.h) * 0.75 + 2);
        guirnalda([a.c[0], y, a.c[1]], [b.c[0], y, b.c[1]],
          puestas % 2 ? WARM : MULTI);
        puestas++;
      }
    }
    // Festón sobre la calle: tramos del trazado real a unos 6 m.
    for (const calle of e.calles.slice(0, 6)) {
      const pts = calle.linea;
      for (let i = 1; i < pts.length; i++) {
        const dist = Math.hypot(pts[i][0] - pts[i - 1][0],
          pts[i][1] - pts[i - 1][1]);
        if (dist < 6 || dist > 60) continue;
        guirnalda([pts[i - 1][0], calleY + 6, pts[i - 1][1]],
          [pts[i][0], calleY + 6, pts[i][1]], WARM);
      }
    }
    // Los árboles de la calle, de abeto nevado y con luces los cercanos.
    const cercanos = [...e.arboles]
      .sort((a, b) => Math.hypot(a[0] - cx, a[1] - cz)
        - Math.hypot(b[0] - cx, b[1] - cz))
      .slice(0, 24);
    cercanos.forEach(([x, z], i) => {
      const h = 2.6 + rand() * 1.6;
      const tree = fir(h, firMaterial, rand);
      const g = new THREE.Group();
      g.position.set(x, calleY, z);
      g.add(tree.mesh);
      root.add(g);
      growers.push({ obj: g, delay: 0.1 + rand() * 0.7 });
      if (i < 8) {
        const pts = [];
        const n = Math.round(26 + h * 14);
        for (let k = 0; k < n; k++) {
          const s = (k + 0.5) / n;
          const y = tree.y0 + 0.05 + s * tree.span * 0.9;
          const a = s * 4 * TAU;
          const r = tree.outer(y) * 1.02 + 0.03;
          pts.push(Math.cos(a) * r, y, Math.sin(a) * r);
        }
        const s = bulbString(pts, i % 2 ? MULTI : WARM, 0.18, bulbs, rand);
        const lg = new THREE.Group();
        lg.position.set(x, calleY, z);
        lg.add(s.pts);
        root.add(lg);
        growers.push({ obj: lg, delay: 0.1 + rand() * 0.7 });
        strings.push(s);
      }
    });
  }

  // Papá Noel: de vez en cuando su trineo vuela sobre la casa, dejando chispas.
  const air = new THREE.Group();
  root.add(air);
  const { team, deer } = sleighTeam(santaMat);
  team.visible = false;
  team.scale.setScalar(1.1);
  air.add(team);
  const SPARKS = 220;
  const sparkPos = new Float32Array(SPARKS * 3);
  const sparkCol = new Float32Array(SPARKS * 3);
  const sparkVel = new Float32Array(SPARKS * 3);
  const sparkLife = new Float32Array(SPARKS);
  const sparkGeo = new THREE.BufferGeometry()
    .setAttribute('position', new THREE.BufferAttribute(sparkPos, 3))
    .setAttribute('color', new THREE.BufferAttribute(sparkCol, 3));
  const sparks = new THREE.Points(sparkGeo, new THREE.PointsMaterial({
    size: 0.18, map: dot(), vertexColors: true, transparent: true, depthWrite: false, blending: THREE.AdditiveBlending,
  }));
  sparks.frustumCulled = false;
  sparks.visible = false;
  air.add(sparks);
  const SPARK_COLORS = ['#ffd66b', '#fff2c4', '#ffb84a', '#d9ecff'].map((h) => new THREE.Color(h));
  let nextSpark = 0;
  let sparksAlive = false;
  let flight = null;   // { from, to, height, t, duration }
  let untilSanta = 6;  // segundos hasta el próximo vuelo
  const v = new THREE.Vector3();
  const ahead = new THREE.Vector3();

  function startFlight() {
    const a = THREE.MathUtils.degToRad(azimuth());
    // Cruzando la vista, de un lado al otro, un poco detrás de la casa.
    const right = new THREE.Vector3(Math.cos(a), 0, -Math.sin(a));
    const away = new THREE.Vector3(-Math.sin(a), 0, -Math.cos(a));
    const dir = rand() < 0.5 ? 1 : -1;
    const L = span * 0.7 + 5;
    const mid = new THREE.Vector3(cx, 0, cz).addScaledVector(away, 0.6 + rand() * 1.2);
    flight = {
      from: mid.clone().addScaledVector(right, -L * dir),
      to: mid.clone().addScaledVector(right, L * dir),
      height: level.wallHeight + 1.2 + rand() * 0.6,
      t: 0,
      duration: (calm() ? 13 : 9) + span * 0.25,
    };
    team.visible = true;
    sparks.visible = true;
  }

  // Dónde está el trineo en `s` (0…1) de su vuelo: una suave caída en picado sobre la casa.
  function flightAt(s, out) {
    out.lerpVectors(flight.from, flight.to, s);
    out.y = flight.height + 1.1 * (1 - Math.sin(Math.PI * s)) + 0.12 * Math.sin(s * TAU * 3);
    return out;
  }

  function updateSanta(dt) {
    if (!flight) {
      if (on) untilSanta -= dt;
      if (untilSanta <= 0 && on) startFlight();
    }
    if (flight) {
      flight.t += dt;
      const s = flight.t / flight.duration;
      if (s >= 1) {
        flight = null;
        team.visible = false;
        untilSanta = 50 + rand() * 70;
      } else {
        flightAt(s, team.position);
        flightAt(Math.min(1, s + 0.01), ahead);
        team.lookAt(ahead.add(air.position));
        for (const r of deer) {
          const w = flight.t * 9 + r.userData.phase;
          r.position.y = -0.08 + Math.sin(w) * 0.04;
          for (const leg of r.userData.legs) leg.rotation.x = (leg.userData.front ? 1 : -1) * (0.25 + 0.55 * Math.sin(w));
        }
        // Chispas de los patines, cayendo y desvaneciéndose detrás.
        nextSpark -= dt;
        while (nextSpark <= 0) {
          nextSpark += 1 / 45;
          let i = -1;
          for (let k = 0; k < SPARKS; k++) if (sparkLife[k] <= 0) { i = k; break; }
          if (i < 0) break;
          team.updateMatrix();
          v.set((rand() - 0.5) * 0.5, -0.02, -0.5 - rand() * 0.2).applyMatrix4(team.matrix);
          sparkPos[i * 3] = v.x; sparkPos[i * 3 + 1] = v.y; sparkPos[i * 3 + 2] = v.z;
          sparkVel[i * 3] = (rand() - 0.5) * 0.25;
          sparkVel[i * 3 + 1] = -0.15 - rand() * 0.25;
          sparkVel[i * 3 + 2] = (rand() - 0.5) * 0.25;
          sparkLife[i] = 1;
          sparksAlive = true;
        }
      }
    }
    // Entre vuelos no hay nada que mover ni enviar a la GPU.
    if (!sparksAlive) return;
    let alive = false;
    for (let i = 0; i < SPARKS; i++) {
      if (sparkLife[i] <= 0) { sparkCol[i * 3] = sparkCol[i * 3 + 1] = sparkCol[i * 3 + 2] = 0; continue; }
      alive = true;
      sparkLife[i] -= dt / 1.8;
      for (let k = 0; k < 3; k++) sparkPos[i * 3 + k] += sparkVel[i * 3 + k] * dt;
      const c = SPARK_COLORS[i % SPARK_COLORS.length];
      const f = Math.max(0, sparkLife[i]) ** 1.5 * (0.7 + 0.6 * Math.sin(time * 20 + i)) * 1.8;
      sparkCol[i * 3] = c.r * f; sparkCol[i * 3 + 1] = c.g * f; sparkCol[i * 3 + 2] = c.b * f;
    }
    sparksAlive = alive;
    sparks.visible = alive || Boolean(flight);
    sparkGeo.attributes.position.needsUpdate = true;
    sparkGeo.attributes.color.needsUpdate = true;
  }

  let on = false;
  let fade = 0;  // la nieve, las luces y el suelo apareciendo y desapareciendo
  let grow = 0;  // los árboles y el muñeco de nieve saliendo de la nieve
  let time = 0;
  let level = config.levels[0];

  // La luna gira con la cámara: lo de fuera se ilumina desde donde está ahora.
  const tint = new THREE.Color();
  function moonlight() {
    if (moon) {
      sky.moonDir.value.subVectors(moon.position, moon.target.position).normalize();
      tint.copy(moon.color).multiplyScalar(moon.intensity);
      sky.moonColor.value.set(tint.r, tint.g, tint.b);
    }
    if (hemi) {
      tint.copy(hemi.color).multiplyScalar(hemi.intensity);
      sky.sky.value.set(tint.r, tint.g, tint.b);
      tint.copy(hemi.groundColor).multiplyScalar(hemi.intensity);
      sky.earth.value.set(tint.r, tint.g, tint.b);
    }
    // El suelo está plano: una luz para todo él.
    const up = Math.max(0, sky.moonDir.value.y);
    const m = sky.moonColor.value;
    const k = sky.sky.value;
    const { r, g, b } = ground.albedo;
    ground.uniforms.light.value.set(r * (m.x * up + k.x) / Math.PI, g * (m.y * up + k.y) / Math.PI, b * (m.z * up + k.z) / Math.PI);
  }

  // Las plantas bajo la que se muestra siguen dibujadas, así que el jardín también: la nieve cae desde
  // sobre la planta en muestra hasta el suelo y se posa en las paredes de esa planta.
  function placeLevel() {
    if (!flight) air.position.y = level.elevation; // en mitad del vuelo el trineo sube ahí (update)
    fall.uniforms.column.value.set(ground0, level.elevation + 7 - ground0);
    const b = config.bounds;
    fall.uniforms.roof.value.set(b.minX - 0.1, b.minZ - 0.1, b.maxX + 0.1, b.maxZ + 0.1);
    fall.uniforms.roofY.value = level.elevation + level.wallHeight;
  }

  return {
    get on() { return on; },
    /** True mientras algo de él se mueve (nieve que cae, bombillas que destellan, aparece o desaparece). */
    get animating() { return on || fade > 0.001 || grow > 0.001 || Boolean(flight); },
    set(next) {
      on = Boolean(next);
      if (on) { root.visible = true; untilSanta = Math.min(untilSanta, 6); }
    },
    setLevel(l) { level = l; placeLevel(); },
    /** Envía a Papá Noel ahora (si no viene ya de camino). */
    santa() { if (on && !flight) startFlight(); },
    /** Mueve todo `dt` segundos. */
    update(dt) {
      const goal = on ? 1 : 0;
      if (fade === goal && grow === goal && !on && !flight) return;
      fade += (goal - fade) * (1 - Math.exp(-dt * 3));
      if (Math.abs(goal - fade) < 0.002) fade = goal;
      grow = on ? Math.min(1, grow + dt / 2.2) : Math.max(0, grow - dt / 1.2);
      time += dt;
      root.visible = fade > 0.001 || grow > 0.001;
      const still = calm();
      moonlight();

      ground.uniforms.opacity.value = fade;
      fall.uniforms.time.value = time;
      fall.uniforms.opacity.value = 0.9 * fade;
      fall.uniforms.wind.value = still ? 0 : 0.12;
      fall.uniforms.sway.value = still ? 0 : 1;
      // Con menos movimiento la nieve cae más despacio: su reloj corre al 60 %.
      if (still) fall.uniforms.time.value = time * 0.6;
      glint.uniforms.time.value = still ? time * 0.3 : time;
      glint.uniforms.opacity.value = fade;

      const u = outsideMat.uniforms;
      u.growth.value = grow;
      u.rising.value = on ? 1 : 0;
      u.still.value = still ? 1 : 0;
      for (const { obj, delay } of growers) {
        const k = (grow * 1.8 - delay) / 0.8;
        const e = on ? (still ? smooth(k) : backOut(k)) : smooth(grow * 1.8 - delay * 0.3);
        obj.visible = e > 0.001;
        obj.scale.setScalar(Math.max(0.001, e));
      }
      for (const cap of caps) {
        cap.visible = grow > 0.001;
        cap.scale.y = Math.max(0.001, smooth(grow * 1.5));
      }
      bulbs.time.value = time;
      bulbs.level.value = 3 * fade;
      bulbs.still.value = still ? 1 : 0;
      for (const s of strings) s.pts.visible = fade > 0.01;

      air.position.y += (level.elevation - air.position.y) * (1 - Math.exp(-dt * 2.5));
      updateSanta(dt);
      if (!on && fade === 0 && flight) { flight = null; team.visible = false; }
    },
    dispose() {
      scene.remove(root);
      for (const s of strings) s.pts.parent?.remove(s.pts);
      for (const cap of caps) cap.parent?.remove(cap);
    },
  };
}
