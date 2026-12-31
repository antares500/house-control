// Convierte las habitaciones + aberturas de un plano en suelos, paredes y ventanas.
import * as THREE from 'three';
import { box, cyl, mat, at, floorMesh } from './kit.js';
import { SLAB } from '../config.js';

const EXT_T = 0.2;   // grosor de la pared exterior
const INT_T = 0.1;   // grosor de la pared interior
const CURB = 0.14;   // altura de las paredes recortadas del lado de la cámara
const EPS = 1e-4;
const NEAR = 0.15;   // cuánto de frente debe mirar una pared exterior a la cámara para recortarse
const NEAR_BAND = 0.05; // ...y cuánto más allá antes de cambiar de opinión
const WALL_TIME = 0.28; // segundos para que una pared se hunda o suba

const key = (v) => Math.round(v * 1000);

// Divide cada borde de habitación en segmentos de pared, clasificando cada uno como exterior / interior
// y enganchando la abertura (puerta, ventana, ...) que lo cubre, si hay alguna.
function wallSegments(config) {
  const lines = new Map();
  const line = (axis, c) => {
    const k = `${axis}:${key(c)}`;
    if (!lines.has(k)) lines.set(k, { axis, c, edges: [], openings: [] });
    return lines.get(k);
  };

  for (const r of config.rooms) {
    if (r.polygon) continue; // su contorno lo levantan las paredes poligonales
    line('x', r.z).edges.push({ a: r.x, b: r.x + r.w, inside: 1 });
    line('x', r.z + r.d).edges.push({ a: r.x, b: r.x + r.w, inside: -1 });
    line('z', r.x).edges.push({ a: r.z, b: r.z + r.d, inside: 1 });
    line('z', r.x + r.w).edges.push({ a: r.z, b: r.z + r.d, inside: -1 });
  }
  for (const o of config.openings) {
    if (o.from[0] !== o.to[0] && o.from[1] !== o.to[1]) continue; // diagonal
    const alongX = o.from[1] === o.to[1];
    const k = alongX ? `x:${key(o.from[1])}` : `z:${key(o.from[0])}`;
    const l = lines.get(k);
    if (!l) continue; // abertura que no está en ninguna pared: ignórala
    const p = alongX ? [o.from[0], o.to[0]] : [o.from[1], o.to[1]];
    l.openings.push({ ...o, a: Math.min(...p), b: Math.max(...p) });
  }

  const segments = [];
  for (const l of lines.values()) {
    const pts = [...new Set([...l.edges, ...l.openings].flatMap((e) => [key(e.a), key(e.b)]))]
      .sort((p, q) => p - q).map((p) => p / 1000);
    const run = [];
    for (let i = 0; i < pts.length - 1; i++) {
      const mid = (pts[i] + pts[i + 1]) / 2;
      const covering = l.edges.filter((e) => e.a < mid && mid < e.b);
      if (!covering.length) continue;
      const seg = {
        axis: l.axis, c: l.c, a: pts[i], b: pts[i + 1],
        kind: covering.length > 1 ? 'interior' : 'exterior',
        inside: covering[0].inside,
        opening: l.openings.find((o) => o.a < mid && mid < o.b) || null,
      };
      const prev = run[run.length - 1];
      if (prev && Math.abs(prev.b - seg.a) < EPS && prev.kind === seg.kind
        && prev.inside === seg.inside && prev.opening === seg.opening) prev.b = seg.b;
      else run.push(seg);
    }
    // Los extremos libres reciben una pequeña extensión para que las esquinas se cierren.
    run.forEach((s, i) => {
      s.freeA = !(run[i - 1] && Math.abs(run[i - 1].b - s.a) < EPS);
      s.freeB = !(run[i + 1] && Math.abs(run[i + 1].a - s.b) < EPS);
    });
    segments.push(...run);
  }
  return segments;
}


// Paredes de las estancias poligonales: pasillo en L/T/U/Z/Y, trapecios,
// medio hexágono, esquinas en chaflán. Cada borde del contorno se parte
// donde otra estancia comparte ese tramo de pared (interior, se dibuja una
// sola vez) o donde una abertura colineal lo cruza (puerta, también en
// diagonal como en los brazos de la Y). Lo demás es fachada.
function polygonWallSegments(rooms, openings) {
  const edgesOf = (r) => {
    const pts = r.polygon || [[r.x, r.z], [r.x + r.w, r.z],
      [r.x + r.w, r.z + r.d], [r.x, r.z + r.d]];
    return pts.map((p, i) => ({ a: p, b: pts[(i + 1) % pts.length], room: r }));
  };
  const allEdges = rooms.flatMap(edgesOf);
  const segments = [];
  const drawnInterior = new Set();
  const keyPt = (p) => `${Math.round(p[0] * 1000)},${Math.round(p[1] * 1000)}`;
  for (const room of rooms) {
    if (!room.polygon) continue;
    // Sentido del contorno: dice a qué lado del borde queda el interior.
    let twice = 0;
    room.polygon.forEach((p, i) => {
      const q = room.polygon[(i + 1) % room.polygon.length];
      twice += p[0] * q[1] - q[0] * p[1];
    });
    for (const edge of edgesOf(room)) {
      const dx = edge.b[0] - edge.a[0];
      const dz = edge.b[1] - edge.a[1];
      const len = Math.hypot(dx, dz);
      if (len < 0.01) continue;
      const ux = dx / len;
      const uz = dz / len;
      // Tramos colineales que se solapan: pared compartida o abertura.
      const overlaps = [];
      const consider = (p, q, info) => {
        const d1 = Math.abs((p[0] - edge.a[0]) * uz - (p[1] - edge.a[1]) * ux);
        const d2 = Math.abs((q[0] - edge.a[0]) * uz - (q[1] - edge.a[1]) * ux);
        if (d1 > 0.02 || d2 > 0.02) return;
        const t1 = (p[0] - edge.a[0]) * ux + (p[1] - edge.a[1]) * uz;
        const t2 = (q[0] - edge.a[0]) * ux + (q[1] - edge.a[1]) * uz;
        const from = Math.max(0, Math.min(t1, t2));
        const to = Math.min(len, Math.max(t1, t2));
        if (to - from > 0.02) overlaps.push({ from, to, ...info });
      };
      for (const other of allEdges) {
        if (other.room !== room) consider(other.a, other.b, { shared: true });
      }
      for (const o of openings) consider(o.from, o.to, { opening: o });
      const cuts = [...new Set([0, len,
        ...overlaps.flatMap((o) => [o.from, o.to])])].sort((a, b) => a - b);
      const outward = twice > 0 ? [uz, -ux] : [-uz, ux];
      for (let i = 0; i < cuts.length - 1; i++) {
        const from = cuts[i];
        const to = cuts[i + 1];
        if (to - from < 0.02) continue;
        const mid = (from + to) / 2;
        const shared = overlaps.some((o) => o.shared && o.from < mid && mid < o.to);
        const opening = overlaps.find((o) => o.opening && o.from < mid && mid < o.to)?.opening || null;
        const p1 = [edge.a[0] + ux * from, edge.a[1] + uz * from];
        const p2 = [edge.a[0] + ux * to, edge.a[1] + uz * to];
        if (shared) {
          const k = [keyPt(p1), keyPt(p2)].sort().join('|');
          if (drawnInterior.has(k)) continue;
          drawnInterior.add(k);
        }
        segments.push({ p1, p2, kind: shared ? 'interior' : 'exterior', opening, outward });
      }
    }
  }
  return segments;
}

// La fachada de las plantas bajo la vivienda: una textura procedural de 4×2 ventanas
// (unas encendidas, otras no) que se repite por planta y por hueco. Devuelve el material
// para una cara de `width` metros y `floors` plantas de alto.
function facadeMaterial(width, floors) {
  const COLS = 4;
  const ROWS = 2;
  const S = 256;
  const wall = document.createElement('canvas');
  const lit = document.createElement('canvas');
  wall.width = wall.height = lit.width = lit.height = S;
  const g = wall.getContext('2d');
  const e = lit.getContext('2d');
  g.fillStyle = '#2f3a56';
  g.fillRect(0, 0, S, S);
  e.fillStyle = '#000';
  e.fillRect(0, 0, S, S);
  let seed = 1234567;
  const rand = () => { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return seed / 0x7fffffff; };
  for (let r = 0; r < ROWS; r++) {
    // La línea de cada forjado.
    g.fillStyle = 'rgba(255,255,255,0.07)';
    g.fillRect(0, (r * S) / ROWS, S, 2);
    for (let c = 0; c < COLS; c++) {
      const x = ((c + 0.24) * S) / COLS;
      const y = ((r + 0.2) * S) / ROWS;
      const w = (0.52 * S) / COLS;
      const h = (0.58 * S) / ROWS;
      const on = rand() < 0.45;
      g.fillStyle = on ? '#e8b877' : '#1a2745';
      g.fillRect(x, y, w, h);
      g.fillStyle = 'rgba(255,255,255,0.16)';
      g.fillRect(x, y, w, 2);
      if (on) { e.fillStyle = '#ffbe78'; e.fillRect(x, y, w, h); }
    }
  }
  const tex = (canvas) => {
    const t = new THREE.CanvasTexture(canvas);
    t.wrapS = t.wrapT = THREE.RepeatWrapping;
    t.colorSpace = THREE.SRGBColorSpace;
    t.anisotropy = 8;
    // Un hueco cada ~1,7 m; una repetición cubre COLS huecos y ROWS plantas.
    t.repeat.set(Math.max(0.5, width / 1.7 / COLS), Math.max(0.5, floors / ROWS));
    return t;
  };
  return new THREE.MeshStandardMaterial({
    map: tex(wall), emissiveMap: tex(lit), emissive: new THREE.Color('#ffb46b'),
    emissiveIntensity: 0.55, roughness: 0.92,
  });
}

// El edificio bajo una vivienda en planta alta y la calle al fondo: la losa de la vivienda
// en y = 0, la fachada bajando `baseElevation` metros y la calle en y = -baseElevation.
function buildingBelow(config, bounds) {
  const { baseElevation: base, floor } = config.building;
  const { minX, minZ, maxX, maxZ } = bounds;
  const w = maxX - minX;
  const d = maxZ - minZ;
  const cx = (minX + maxX) / 2;
  const cz = (minZ + maxZ) / 2;
  const group = new THREE.Group();
  const slab = box(w + 0.26, 0.28, d + 0.26, mat('#1d2232', { rough: 0.9 }), { r: 0.03 });
  at(slab, cx, -0.28, cz);
  slab.receiveShadow = true;
  group.add(slab);
  const shaftH = Math.max(0.4, base - 0.28);
  const sideX = facadeMaterial(d, floor); // caras este/oeste: ancho = fondo
  const sideZ = facadeMaterial(w, floor);
  const cap = mat('#161c2c', { rough: 0.95 });
  const shaft = new THREE.Mesh(
    new THREE.BoxGeometry(w + 0.1, shaftH, d + 0.1),
    [sideX, sideX, cap, cap, sideZ, sideZ],
  );
  shaft.position.set(cx, -0.28 - shaftH / 2, cz);
  group.add(shaft);
  // La calle, muy abajo, solo si el plano sabe dónde está la vivienda: la cartografía
  // real (teselas oscuras de Carto sobre datos de OpenStreetMap; la atribución la pone
  // panel.js) tendida a nivel de calle bajo el edificio. Sin coordenadas no se inventa
  // ningún suelo genérico: la fachada baja hasta la calle y el fondo hace el resto.
  const street = streetMap(config.building, cx, cz);
  if (street) { street.position.y = -base; group.add(street); }
  return group;
}

// La calle real bajo el edificio: 3×3 teselas de Carto (dark_all, datos © OpenStreetMap)
// a zoom 18 compuestas en un lienzo, centradas en las coordenadas de la vivienda y
// desvanecidas por los bordes para fundirse con el fondo. El plano se supone con el
// norte hacia -z y el este hacia +x. Sin red o sin coordenadas no hay calle que poner:
// el material nace transparente y solo aparece si las teselas llegan.
function streetMap(building, cx, cz) {
  const { lat, lon } = building || {};
  if (!Number.isFinite(lat) || !Number.isFinite(lon)) return null;
  const Z = 18;
  const n = 2 ** Z;
  const latRad = (lat * Math.PI) / 180;
  const tileX = ((lon + 180) / 360) * n;
  const tileY = ((1 - Math.log(Math.tan(latRad) + 1 / Math.cos(latRad)) / Math.PI) / 2) * n;
  // Metros por píxel de tesela (256 px) a esta latitud y zoom: el tamaño real del plano.
  const mPerPx = (156543.03392 * Math.cos(latRad)) / n;
  const S = 768; // 3×3 teselas
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = S;
  const g = canvas.getContext('2d');
  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.anisotropy = 8;
  const material = new THREE.MeshBasicMaterial({ map: tex, transparent: true, opacity: 0, depthWrite: false });
  const plane = new THREE.Mesh(new THREE.PlaneGeometry(S * mPerPx, S * mPerPx), material);
  plane.rotation.x = -Math.PI / 2;
  // El centro del lienzo es la vivienda: se desplaza el plano para que caiga en (cx, cz).
  plane.position.set(cx, 0, cz);
  let loaded = 0;
  const draw = () => {
    // Fundido radial: la cartografía se apaga hacia los bordes en vez de cortarse.
    g.globalCompositeOperation = 'destination-in';
    const grad = g.createRadialGradient(S / 2, S / 2, S * 0.18, S / 2, S / 2, S * 0.5);
    grad.addColorStop(0, 'rgba(0,0,0,1)');
    grad.addColorStop(0.75, 'rgba(0,0,0,0.85)');
    grad.addColorStop(1, 'rgba(0,0,0,0)');
    g.fillStyle = grad;
    g.fillRect(0, 0, S, S);
    g.globalCompositeOperation = 'source-over';
    tex.needsUpdate = true;
    material.opacity = 0.92;
  };
  for (let dy = -1; dy <= 1; dy++) {
    for (let dx = -1; dx <= 1; dx++) {
      const tx = Math.floor(tileX) + dx;
      const ty = Math.floor(tileY) + dy;
      const img = new Image();
      img.crossOrigin = 'anonymous';
      img.onload = () => {
        // La vivienda cae dentro de su tesela según la fracción; el lienzo se centra en ella.
        const px = S / 2 + (tx - tileX) * 256;
        const py = S / 2 + (ty - tileY) * 256;
        g.drawImage(img, px, py, 256, 256);
        if (++loaded === 9) draw();
      };
      img.onerror = () => { if (++loaded === 9) draw(); };
      img.src = `https://basemaps.cartocdn.com/dark_all/${Z}/${tx}/${ty}.png`;
    }
  }
  return plane;
}

// Extruye un contorno [x, z]… desde `y0` hasta `y0 + altura`: el volumen bruto de
// un edificio del Catastro o de un vecino de OSM, sin inventar fachada.
function volumen(contorno, y0, altura, material) {
  const forma = new THREE.Shape();
  contorno.forEach(([x, z], i) => (i === 0 ? forma.moveTo(x, z) : forma.lineTo(x, z)));
  forma.closePath();
  const geo = new THREE.ExtrudeGeometry(forma, { depth: altura, bevelEnabled: false });
  geo.rotateX(Math.PI / 2); // la extrusión baja desde y0; el contorno queda en XZ
  const mesh = new THREE.Mesh(geo, material);
  mesh.position.y = y0 + altura;
  mesh.castShadow = mesh.receiveShadow = true;
  return mesh;
}

function contornoLinea(contorno, y, color, opacity = 0.9) {
  const pts = [...contorno, contorno[0]].map(([x, z]) => new THREE.Vector3(x, y, z));
  const linea = new THREE.Line(
    new THREE.BufferGeometry().setFromPoints(pts),
    new THREE.LineBasicMaterial({ color, transparent: true, opacity }));
  return linea;
}

// La calle real y el modelo bruto exterior (config.entorno, ya mapeado al plano):
// trazado de calles de CartoCiudad/OSM, parcela y edificios del Catastro, vecinos
// con su altura y árboles, todo apoyado en `calleY`. La vivienda se señala con su
// banda ámbar en y = 0 y los locales de planta baja con la suya a pie de calle;
// por encima de la vivienda el resto del edificio se insinúa translúcido para no
// tapar las habitaciones. Sin entorno no se inventa nada de esto.
function entornoReal(config, calleY) {
  const e = config.entorno;
  const group = new THREE.Group();
  if (!e) return group;
  const { floor, floors, floorHeight } = config.building;
  // Calles: cinta de asfalto sobre el trazado real, con su eje discontinuo.
  const asfalto = mat('#232936', { rough: 0.98 });
  for (const calle of e.calles) {
    const pts = calle.linea;
    const pos = [];
    const idx = [];
    for (let i = 0; i < pts.length; i++) {
      const [x, z] = pts[i];
      const [px, pz] = pts[Math.max(0, i - 1)];
      const [nx, nz] = pts[Math.min(pts.length - 1, i + 1)];
      let dx = nx - px; let dz = nz - pz;
      const len = Math.hypot(dx, dz) || 1;
      dx /= len; dz /= len;
      const ancho = 2.6;
      pos.push(x - dz * ancho, calleY + 0.02, z + dx * ancho,
        x + dz * ancho, calleY + 0.02, z - dx * ancho);
      if (i > 0) {
        const a = (i - 1) * 2;
        idx.push(a, a + 1, a + 2, a + 1, a + 3, a + 2);
      }
    }
    const geo = new THREE.BufferGeometry();
    geo.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
    geo.setIndex(idx);
    geo.computeVertexNormals();
    const cinta = new THREE.Mesh(geo, asfalto);
    cinta.receiveShadow = true;
    group.add(cinta);
  }
  if (e.parcela) group.add(contornoLinea(e.parcela, calleY + 0.05, '#e8b877', 0.75));
  // Vecinos: volumen bruto con su altura cartografiada.
  const vecinoMat = mat('#8a7f72', { rough: 0.95, opacity: 0.96 });
  for (const vecino of e.vecinos) {
    group.add(volumen(vecino.contorno, calleY, vecino.altura, vecinoMat));
  }
  // Árboles de la calle donde OSM los tiene.
  const tronco = mat('#4a3826', { rough: 1 });
  const copa = mat('#2e5d3a', { rough: 1 });
  for (const [x, z] of e.arboles.slice(0, 80)) {
    const arbol = new THREE.Group();
    const t = new THREE.Mesh(new THREE.CylinderGeometry(0.07, 0.1, 1.6, 6), tronco);
    t.position.y = 0.8;
    const c = new THREE.Mesh(new THREE.SphereGeometry(0.95, 10, 8), copa);
    c.position.y = 2.3;
    c.castShadow = true;
    arbol.add(t, c);
    arbol.position.set(x, calleY, z);
    group.add(arbol);
  }
  // El edificio propio: bajo la vivienda ya lo baja buildingBelow cuando hay
  // planta alta; aquí van la banda de locales a pie de calle, la de la vivienda
  // y lo que queda por encima, translúcido.
  const propio = e.edificios[0];
  if (propio) {
    const hayLocales = e.locales.some((l) => l.planta === 0);
    if (hayLocales && floor > 0) {
      group.add(volumen(propio.contorno, calleY, floorHeight,
        new THREE.MeshStandardMaterial({
          color: '#7a5a34', roughness: 0.9, transparent: true, opacity: 0.55,
          emissive: '#e8b877', emissiveIntensity: 0.25, side: THREE.DoubleSide,
        })));
    }
    group.add(contornoLinea(propio.contorno, 0.04, '#ffb46b', 0.95));
    const encima = floors && floor != null ? floors - floor - 1 : 0;
    if (encima > 0) {
      const alto = encima * floorHeight;
      group.add(volumen(propio.contorno, config.wallHeight + 0.35, alto,
        new THREE.MeshStandardMaterial({
          color: '#4a5878', roughness: 0.95, transparent: true, opacity: 0.30,
          side: THREE.DoubleSide, depthWrite: false,
        })));
    }
    // Los demás edificios de la parcela, enteros y brutos.
    for (const otro of e.edificios.slice(1)) {
      group.add(volumen(otro.contorno, calleY, otro.altura, vecinoMat));
    }
  }
  return group;
}

// Emplazamiento cuando aún no hay dirección: calle, acera, vecinos,
// árboles y coches alrededor de la vivienda, como en las referencias.
// Con dirección, el entorno real del Catastro sustituye a este.
function entornoGenerico(config, bounds, calleY) {
  const g = new THREE.Group();
  const { minX, minZ, maxX, maxZ } = bounds;
  const cx = (minX + maxX) / 2, w = maxX - minX, d = maxZ - minZ;
  const acera = box(w + 14, 0.08, d + 12, mat('#b8b2a6', { rough: 1 }), { r: 0.04 });
  at(acera, cx, calleY - 0.08, (minZ + maxZ) / 2 + 1); acera.receiveShadow = true; g.add(acera);
  const calle = box(w + 16, 0.06, 4.6, mat('#3a3f47', { rough: 1 }), { r: 0.02 });
  at(calle, cx, calleY - 0.02, maxZ + 4.4); calle.receiveShadow = true; g.add(calle);
  for (let i = -3; i <= 3; i++) {
    const raya = box(1.4, 0.02, 0.16, mat('#f5f5f0'), { r: 0.01 });
    at(raya, cx + i * 3, calleY + 0.02, maxZ + 4.4); g.add(raya);
  }
  const vecino = (x, z, ancho, fondo, alto, color) => {
    const b = box(ancho, alto, fondo, mat(color, { rough: 0.95 }), { r: 0.05 });
    at(b, x, calleY, z); b.castShadow = true; g.add(b);
    for (let f = 0; f < Math.floor(alto / 1.4); f++)
      for (let c = 0; c < Math.floor(ancho / 1.3); c++) {
        const v = box(0.62, 0.85, 0.06, mat('#9db8c8', { rough: 0.4 }), { r: 0.02 });
        at(v, x - ancho / 2 + 0.8 + c * 1.3, calleY + 0.7 + f * 1.4, z + fondo / 2 + 0.03); g.add(v);
      }
  };
  vecino(minX - 4.6, (minZ + maxZ) / 2, 5.5, d + 2, 6.5, '#cbb9a0');
  vecino(maxX + 4.8, (minZ + maxZ) / 2 - 1, 6, d + 3, 8.5, '#b7a58e');
  vecino(cx - 2, minZ - 5, w + 4, 5, 7.5, '#d6c6ae');
  const copa = mat('#5d8a4e', { rough: 1 }), tronco = mat('#6b4a2f', { rough: 1 });
  for (const x of [minX - 1, cx, maxX + 1]) {
    const t = cyl(0.07, 0.1, 1.5, tronco, 6); at(t, x, calleY, maxZ + 1.6); g.add(t);
    const c = new THREE.Mesh(new THREE.SphereGeometry(0.95, 10, 8), copa);
    c.position.set(x, calleY + 2.2, maxZ + 1.6); c.castShadow = true; g.add(c);
  }
  for (const [x, color] of [[cx - w / 3, '#e8e8e8'], [cx + w / 3, '#44506a']]) {
    const coche = box(1.9, 0.55, 0.95, mat(color, { rough: 0.35, metal: 0.3 }), { r: 0.16 });
    at(coche, x, calleY + 0.12, maxZ + 3.4); coche.castShadow = true; g.add(coche);
    const cabina = box(1.0, 0.45, 0.85, mat('#2c3644', { rough: 0.25 }), { r: 0.14 });
    at(cabina, x, calleY + 0.62, maxZ + 3.4); g.add(cabina);
  }
  return g;
}

// Una planta de la casa, apoyada en y = 0: `level` es uno de config.levels. La más baja
// se apoya en un zócalo; una planta sobre ella descansa en una losa bajo cada una de sus habitaciones.
// Las paredes exteriores que miran a la cámara se hunden hasta un bordillo para que las habitaciones sigan a la vista: `view()` dice
// dónde está la cámara, `update()` mueve las paredes e informa de cuándo han parado.
export function buildHouse(config, level = config.levels[0]) {
  const group = new THREE.Group();
  const floors = [];
  const H = level.wallHeight;
  const Hi = Math.min(config.interiorWallHeight, H);
  const rooms = config.rooms.filter((r) => r.level === level.id);
  const openings = config.openings.filter((o) => o.level === level.id);
  const { minX, minZ, maxX, maxZ } = level.bounds;

  if (level.elevation === 0 && !(config.building?.baseElevation > 0)) {
    // Planta baja, sin datos del edificio o a ras de tierra por elección: zócalo
    // sobre el que se apoya el modelo. En modo realista la calle de verdad, los
    // vecinos y los árboles rodean el zócalo a su altura.
    const plinth = box(maxX - minX + 0.7, 0.3, maxZ - minZ + 0.7, mat('#141927', { rough: 0.9 }), { r: 0.12 });
    at(plinth, (minX + maxX) / 2, -0.305, (minZ + maxZ) / 2);
    plinth.receiveShadow = true;
    group.add(plinth);
    group.add(config.entorno ? entornoReal(config, -0.3) : entornoGenerico(config, level.bounds, -0.3));
  } else if (level.elevation === 0) {
    // Planta alta en modo realista: nada de suelo genérico bajo la vivienda. El edificio
    // baja desde su losa hasta la calle real —fachada con las ventanas de las plantas de
    // debajo, locales a pie de calle, vecinos y árboles del entorno— a la altura que
    // dicen los datos del plano (config.building).
    group.add(buildingBelow(config, level.bounds));
    if (config.entorno) {
      group.add(entornoReal(config, -config.building.baseElevation));
    }
  } else {
    const slab = mat('#1d2232', { rough: 0.9 });
    for (const r of rooms) {
      const s = box(r.w + EXT_T, SLAB - 0.01, r.d + EXT_T, slab, { r: 0 });
      at(s, r.x + r.w / 2, -SLAB, r.z + r.d / 2);
      s.receiveShadow = true;
      group.add(s);
    }
  }

  for (const room of rooms) {
    const floor = floorMesh(room, room.floor);
    floor.userData = { kind: 'room', id: room.id };
    floors.push(floor);
    group.add(floor);
  }

  const wallBody = mat('#e7e3db', { rough: 0.95 });
  const wallCap = mat('#262b3a', { rough: 0.8 });
  const wallMats = [wallBody, wallBody, wallCap, wallBody, wallBody, wallBody];
  const blocker = new THREE.MeshBasicMaterial({ colorWrite: false, depthWrite: false });
  const glass = new THREE.MeshStandardMaterial({
    color: '#9cc0ff', roughness: 0.08, transparent: true, opacity: 0.22,
    emissive: '#3d5fae', emissiveIntensity: 0.5,
  });
  const frame = mat('#2c3142', { rough: 0.6 });

  // Una pieza de pared que va de a..b a lo largo de su eje, entre las alturas y0..y1.
  const piece = (s, a, b, y0, y1, t, materials = wallMats, parent = group) => {
    const len = b - a;
    const geo = s.axis === 'x' ? new THREE.BoxGeometry(len, y1 - y0, t) : new THREE.BoxGeometry(t, y1 - y0, len);
    const m = new THREE.Mesh(geo, materials);
    const mid = (a + b) / 2;
    m.position.set(s.axis === 'x' ? mid : s.c, (y0 + y1) / 2, s.axis === 'x' ? s.c : mid);
    m.castShadow = m.receiveShadow = true;
    parent.add(m);
    return m;
  };

  // Los cuatro lados de la planta, cada uno con sus paredes exteriores en pie y recortadas.
  const sides = new Map();
  const sideOf = (nx, nz) => {
    const k = `${nx},${nz}`;
    if (!sides.has(k)) {
      const side = { nx, nz, tall: new THREE.Group(), curb: new THREE.Group(), near: null, up: 1, decor: [], snow: [] };
      group.add(side.tall, side.curb);
      sides.set(k, side);
    }
    return sides.get(k);
  };

  for (const s of wallSegments({ rooms, openings })) {
    const exterior = s.kind === 'exterior';
    const t = exterior ? EXT_T : INT_T;
    const a = s.a - (s.freeA ? EXT_T / 2 : 0);
    const b = s.b + (s.freeB ? EXT_T / 2 : 0);
    const type = s.opening?.type;
    let parent = group;

    let side = null;
    if (exterior) {
      // La normal hacia fuera de una pared exterior apunta lejos de su habitación.
      side = sideOf(s.axis === 'z' ? -s.inside : 0, s.axis === 'x' ? -s.inside : 0);
      if (type !== 'door') piece(s, a, b, 0, CURB, t, wallMats, side.curb);
      parent = side.tall;
    }
    if (type === 'door' || type === 'open') continue;

    // El modo Navidad cuelga luces a lo largo de lo alto de cada pared exterior y alrededor de sus ventanas, por
    // dentro, donde la cámara las ve (festive.js). Puntos a lo largo de `u` a altura `y`, a `off`
    // metros hacia dentro desde el centro de la pared.
    if (side) {
      const put = (u, y, off = 0) => (s.axis === 'x' ? side.decor.push(u, y, s.c + off) : side.decor.push(s.c + off, y, u));
      for (let u = a + 0.08; u < b - 0.04; u += 0.16) put(u, H + 0.06);
      // ...y pone nieve a lo largo de ese alto, sobre la que se apoyan las luces.
      side.snow.push({ axis: s.axis, c: s.c, a, b, y: H });
      if (type === 'window') {
        const { sill, head } = s.opening;
        const off = s.inside * (t / 2 + 0.02);
        const top = Math.min(head, H) - 0.05;
        for (let u = s.a + 0.06; u < s.b - 0.03; u += 0.11) { put(u, top, off); put(u, sill + 0.05, off); }
        for (let y = sill + 0.16; y < top - 0.05; y += 0.11) { put(s.a + 0.06, y, off); put(s.b - 0.06, y, off); }
      }
    }

    const height = exterior ? H : Hi;
    if (type === 'window' && exterior) {
      const { sill, head } = s.opening;
      piece(s, a, b, 0, sill, t, wallMats, parent);
      piece(s, a, b, Math.min(head, H), H, t, wallMats, parent);
      const pane = piece(s, a, b, sill, head, 0.03, glass, parent);
      pane.castShadow = false;
      const fw = 0.05;
      const bars = [[a, a + fw, sill, head], [b - fw, b, sill, head], [a, b, sill, sill + fw], [a, b, head - fw, head]];
      if (b - a > 1.2) bars.push([(a + b) / 2 - fw / 2, (a + b) / 2 + fw / 2, sill, head]);
      for (const [fa, fb, y0, y1] of bars) piece(s, fa, fb, y0, y1, 0.07, frame, parent);
      continue;
    }
    if (type === 'window') continue; // una ventana en una pared interior es solo un hueco

    piece(s, a, b, 0, height, t, wallMats, parent);
    // Las paredes interiores se dibujan recortadas bajas, pero las lámparas deben seguir contenidas por la
    // pared real de altura completa: un proyector de sombra invisible rellena la parte que falta.
    if (!exterior && Hi < H) piece(s, a, b, Hi, H, 0.04, blocker).receiveShadow = false;
  }


  // Las paredes poligonales se levantan como piezas giradas a lo largo de
  // cada tramo, con el mismo trato que las de ejes: fachada que se hunde
  // ante la cámara (lado según su normal, cuantizada a 45°), puerta sin
  // pared, ventana con cristal y tabique bajo con proyector de sombra.
  const pieceAlong = (p1, p2, y0, y1, t, materials = wallMats, parent = group) => {
    const len = Math.hypot(p2[0] - p1[0], p2[1] - p1[1]);
    const m = new THREE.Mesh(new THREE.BoxGeometry(len, y1 - y0, t), materials);
    m.position.set((p1[0] + p2[0]) / 2, (y0 + y1) / 2, (p1[1] + p2[1]) / 2);
    m.rotation.y = -Math.atan2(p2[1] - p1[1], p2[0] - p1[0]);
    m.castShadow = m.receiveShadow = true;
    parent.add(m);
    return m;
  };
  for (const seg of polygonWallSegments(rooms, openings)) {
    const exterior = seg.kind === 'exterior';
    const t = exterior ? EXT_T : INT_T;
    const type = seg.opening?.type;
    let parent = group;
    if (exterior) {
      const ang = Math.round(Math.atan2(seg.outward[1], seg.outward[0]) / (Math.PI / 4)) * (Math.PI / 4);
      const side = sideOf(Math.cos(ang), Math.sin(ang));
      if (type !== 'door') pieceAlong(seg.p1, seg.p2, 0, CURB, t, wallMats, side.curb);
      parent = side.tall;
    }
    if (type === 'door' || type === 'open') continue;
    if (type === 'window' && exterior) {
      const { sill, head } = seg.opening;
      pieceAlong(seg.p1, seg.p2, 0, sill, t, wallMats, parent);
      pieceAlong(seg.p1, seg.p2, Math.min(head, H), H, t, wallMats, parent);
      pieceAlong(seg.p1, seg.p2, sill, head, 0.03, glass, parent).castShadow = false;
      continue;
    }
    if (type === 'window') continue;
    const height = exterior ? H : Hi;
    pieceAlong(seg.p1, seg.p2, 0, height, t, wallMats, parent);
    if (!exterior && Hi < H) pieceAlong(seg.p1, seg.p2, Hi, H, 0.04, blocker).receiveShadow = false;
  }

  const low = CURB / H;
  const pose = (side) => {
    const sunk = side.up === 0;
    side.curb.visible = sunk;
    side.tall.visible = !sunk;
    side.tall.scale.y = low + (1 - low) * side.up * side.up * (3 - 2 * side.up);
  };

  return {
    group,
    floors,
    // Dónde van las luces del modo Navidad en cada lado exterior: [x, y, z, …] en el grupo de pared de ese lado.
    decor: [...sides.values()].map((side) => ({ parent: side.tall, points: side.decor, snow: side.snow })),
    /** Si las paredes exteriores que miran a (nx, nz) están en pie (no recortadas para la cámara). */
    standing(nx, nz) { const side = sides.get(`${nx},${nz}`); return !side || side.up > 0.5; },
    // La cámara mira desde (dx, dz), un vector unitario horizontal. La primera llamada pone las paredes al instante.
    view(dx, dz) {
      for (const side of sides.values()) {
        const facing = side.nx * dx + side.nz * dz;
        if (side.near === null) {
          side.near = facing > NEAR;
          side.up = side.near ? 0 : 1;
          pose(side);
        } else {
          side.near = facing > NEAR + (side.near ? -NEAR_BAND : NEAR_BAND);
        }
      }
    },
    // Devuelve 'moving' mientras una pared se hunde o sube, 'stopped' en el fotograma en que la última
    // llega a reposo (las sombras están desactualizadas entonces), y null en otro caso.
    update(dt) {
      let moving = false;
      let stopped = false;
      for (const side of sides.values()) {
        const goal = side.near ? 0 : 1;
        if (side.up === goal) continue;
        const step = dt / WALL_TIME;
        side.up = goal > side.up ? Math.min(goal, side.up + step) : Math.max(goal, side.up - step);
        pose(side);
        if (side.up === goal) stopped = true;
        else moving = true;
      }
      return moving ? 'moving' : stopped ? 'stopped' : null;
    },
  };
}
