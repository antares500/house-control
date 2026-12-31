// Pequeño kit de modelado: materiales en caché, ayudantes de primitivas y texturas de suelo procedurales.
import * as THREE from 'three';
import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js';
import { estiloCasa } from '../temas.js';

const materials = new Map();

// Estilo de la casa (Ajustes › Apariencia): realista deja el color tal
// cual; original cálido lo tiñe hacia el ámbar y levanta las sombras,
// como las capturas isométricas cálidas del diseño original; arcilla
// blanca lo lleva a un blanco cálido mate conservando
// solo la luminosidad (maqueta de arcilla, las luces siguen luciendo
// por su emissive); alto contraste conserva el tono de cada objeto,
// lo aviva sin chillar y separa la luminosidad en bandas con suelo
// mínimo: ningún color cae a negro y la casa sigue acogedora.
export function colorEstilo(color) {
  const estilo = estiloCasa();
  if (estilo === 'realista') return color;
  const c = new THREE.Color(color);
  const hsl = {};
  c.getHSL(hsl);
  if (estilo === 'arcilla') c.setHSL(0.09, 0.08, 0.72 + hsl.l * 0.24);
  else if (estilo === 'original') {
    // Tono hacia el ámbar sin perder el color de cada cosa, saturación
    // un poco más viva y sombras levantadas: nada cae a negro frío.
    const haciaAmbar = ((0.09 - hsl.h + 1.5) % 1) - 0.5;
    c.setHSL((hsl.h + haciaAmbar * 0.22 + 1) % 1,
      Math.min(0.8, hsl.s * 1.18 + 0.04),
      0.16 + hsl.l * 0.82);
  } else {
    // Bandas separadas pero cálidas: oscuros en marrón/azul profundo
    // legible (nunca mancha negra), claros en crema, medios vivos.
    const l = hsl.l < 0.3 ? 0.22 + hsl.l * 0.45
      : hsl.l < 0.55 ? 0.42 + (hsl.l - 0.3) * 0.8
      : 0.72 + (hsl.l - 0.55) * 0.5;
    c.setHSL(hsl.h, Math.min(0.85, hsl.s * 1.45 + 0.12), Math.min(0.94, l));
  }
  return `#${c.getHexString()}`;
}

export function mat(color, { rough = 0.85, metal = 0, emissive = null, emissiveIntensity = 1, opacity = 1 } = {}) {
  const estilo = estiloCasa();
  const key = [color, rough, metal, emissive, emissiveIntensity, opacity].join('|');
  let m = materials.get(key);
  if (!m) {
    m = new THREE.MeshStandardMaterial({
      color: colorEstilo(color),
      roughness: estilo === 'arcilla' ? 0.95 : rough,
      metalness: estilo === 'arcilla' ? 0 : metal,
    });
    if (emissive) { m.emissive = new THREE.Color(emissive); m.emissiveIntensity = emissiveIntensity; }
    if (opacity < 1) { m.transparent = true; m.opacity = opacity; }
    m.userData.base = { color, rough, metal };
    materials.set(key, m);
  }
  return m;
}

// Caja apoyada en y = 0, centrada en x/z.
export function box(w, h, d, material, { r = 0.02 } = {}) {
  const radius = Math.max(0, Math.min(r, Math.min(w, h, d) / 2 - 0.001));
  const geo = radius > 0.002 ? new RoundedBoxGeometry(w, h, d, 2, radius) : new THREE.BoxGeometry(w, h, d);
  geo.translate(0, h / 2, 0);
  return new THREE.Mesh(geo, material);
}

// Cilindro apoyado en y = 0.
export function cyl(rTop, rBottom, h, material, seg = 28) {
  const geo = new THREE.CylinderGeometry(rTop, rBottom, h, seg);
  geo.translate(0, h / 2, 0);
  return new THREE.Mesh(geo, material);
}

export function at(mesh, x = 0, y = 0, z = 0) {
  mesh.position.set(x, y, z);
  return mesh;
}

export function shadows(root, cast = true, receive = true) {
  root.traverse((o) => {
    if (o.isMesh) { o.castShadow = cast; o.receiveShadow = receive; }
  });
  return root;
}

// Pseudoaleatorio determinista para que un plano se dibuje siempre igual.
export function rng(seed) {
  let s = seed >>> 0 || 1;
  return () => {
    s = (s + 0x6d2b79f5) | 0;
    let t = Math.imul(s ^ (s >>> 15), 1 | s);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/* ---------- texturas de suelo ---------- */

const TILE = 2.4; // metros que cubre una repetición de textura

function canvasTexture(size, draw) {
  const c = document.createElement('canvas');
  c.width = c.height = size;
  draw(c.getContext('2d'), size);
  const tex = new THREE.CanvasTexture(c);
  tex.wrapS = tex.wrapT = THREE.RepeatWrapping;
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.anisotropy = 8;
  return tex;
}

function shade(hex, amount) {
  const c = new THREE.Color(hex);
  const hsl = {};
  c.getHSL(hsl);
  c.setHSL(hsl.h, hsl.s, Math.min(1, Math.max(0, hsl.l + amount)));
  return `#${c.getHexString()}`;
}

function planks(base) {
  return canvasTexture(1024, (g, s) => {
    const rand = rng(base.length * 97 + base.charCodeAt(3));
    const rows = 16;
    const rh = s / rows;
    for (let r = 0; r < rows; r++) {
      let x = -rand() * s * 0.5;
      while (x < s) {
        const len = s * (0.35 + rand() * 0.35);
        g.fillStyle = shade(base, (rand() - 0.5) * 0.09);
        g.fillRect(x, r * rh, len, rh);
        g.fillStyle = 'rgba(0,0,0,0.28)';
        g.fillRect(x, r * rh, 1.5, rh);
        // grano tenue
        g.strokeStyle = 'rgba(0,0,0,0.05)';
        for (let k = 0; k < 3; k++) {
          const y = r * rh + rand() * rh;
          g.beginPath(); g.moveTo(x, y); g.lineTo(x + len, y + (rand() - 0.5) * 3); g.stroke();
        }
        x += len;
      }
      g.fillStyle = 'rgba(0,0,0,0.3)';
      g.fillRect(0, r * rh, s, 1.5);
    }
  });
}

function tiles(base, perSide, grout) {
  return canvasTexture(512, (g, s) => {
    const rand = rng(perSide * 31 + base.charCodeAt(2));
    const t = s / perSide;
    g.fillStyle = grout;
    g.fillRect(0, 0, s, s);
    for (let i = 0; i < perSide; i++) {
      for (let j = 0; j < perSide; j++) {
        g.fillStyle = shade(base, (rand() - 0.5) * 0.05);
        g.fillRect(i * t + 2, j * t + 2, t - 4, t - 4);
      }
    }
  });
}

const FLOORS = {
  oak: () => planks('#c7a47c'),
  walnut: () => planks('#94705a'),
  tile: () => tiles('#d5dade', 4, '#aab0b8'),
  stone: () => tiles('#a2a7ae', 3, '#7c828b'),
};

const floorMaterials = new Map();

export function floorMaterial(kind) {
  const name = FLOORS[kind] ? kind : 'oak';
  const estilo = estiloCasa();
  const clave = name;
  if (!floorMaterials.has(clave)) {
    floorMaterials.set(clave, estilo === 'arcilla'
      // Arcilla: suelo blanco mate sin textura, como el resto de la maqueta.
      ? new THREE.MeshStandardMaterial({ color: '#f2ede4', roughness: 0.95 })
      : new THREE.MeshStandardMaterial({
        map: FLOORS[name](),
        // Alto contraste: tinte miel cálido, veta y juntas visibles.
        color: estilo === 'contraste' ? '#ffd9a3' : estilo === 'original' ? '#ffdfae' : '#ffffff',
        roughness: name === 'tile' || name === 'stone' ? 0.55 : estilo === 'original' ? 0.65 : 0.75,
      }));
  }
  return floorMaterials.get(clave);
}

// Suelo cuyas UV están en metros del mundo, para que cada habitación comparta una escala de textura.
// Una estancia poligonal (pasillo en L/T/U/Z/Y, trapecio, medio hexágono) se triangula
// desde su contorno; el resto sigue siendo el cuadrilátero de siempre.
export function floorMesh(room, kind) {
  if (room.polygon?.length >= 3) {
    // Shape vive en (x, y) y al tumbarlo y pasa a -z: se le da (x, -z) y se
    // invierte el orden si hace falta para que la cara mire hacia arriba.
    let pts = room.polygon.map(([x, z]) => new THREE.Vector2(x, -z));
    if (THREE.ShapeUtils.area(pts) < 0) pts = pts.reverse();
    const geo = new THREE.ShapeGeometry(new THREE.Shape(pts));
    geo.rotateX(-Math.PI / 2);
    const pos = geo.attributes.position;
    const uv = new Float32Array(pos.count * 2);
    for (let i = 0; i < pos.count; i++) {
      uv[i * 2] = pos.getX(i) / TILE;
      uv[i * 2 + 1] = pos.getZ(i) / TILE;
    }
    geo.setAttribute('uv', new THREE.BufferAttribute(uv, 2));
    const mesh = new THREE.Mesh(geo, floorMaterial(kind));
    mesh.receiveShadow = true;
    return mesh;
  }
  const geo = new THREE.PlaneGeometry(room.w, room.d);
  geo.rotateX(-Math.PI / 2);
  geo.translate(room.x + room.w / 2, 0, room.z + room.d / 2);
  const pos = geo.attributes.position;
  const uv = geo.attributes.uv;
  for (let i = 0; i < pos.count; i++) uv.setXY(i, pos.getX(i) / TILE, pos.getZ(i) / TILE);
  const mesh = new THREE.Mesh(geo, floorMaterial(kind));
  mesh.receiveShadow = true;
  return mesh;
}

// Repintado en vivo al cambiar de estilo: cada material recuerda su
// color base y se transforma sin reconstruir la casa ni recargar.
window.addEventListener('hc-apariencia', () => {
  const estilo = estiloCasa();
  for (const m of materials.values()) {
    if (!m.userData.base) continue;
    m.color.set(colorEstilo(m.userData.base.color));
    m.roughness = estilo === 'arcilla' ? 0.95 : m.userData.base.rough;
    m.metalness = estilo === 'arcilla' ? 0 : m.userData.base.metal;
    m.needsUpdate = true;
  }
  for (const [name, m] of floorMaterials) {
    if (estilo === 'arcilla') { m.map = null; m.color.set('#f2ede4'); }
    else {
      if (!m.map) m.map = FLOORS[name]();
      m.color.set(estilo === 'contraste' ? '#ffd9a3' : estilo === 'original' ? '#ffdfae' : '#ffffff');
    }
    m.needsUpdate = true;
  }
});
