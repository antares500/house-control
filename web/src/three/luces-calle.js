// Luces de calle de Navidad, Reyes y Año Nuevo: guirnaldas de edificio
// a edificio cruzando la calle real, con una forma colgando en el
// centro (estrella, árbol, campana, corona, reloj…), y lucecitas en
// los balcones de los vecinos. El balcón propio solo se ilumina si la
// persona tiene luces festivas en su casa (un dispositivo festivo en
// el plano): la app no decora por ella.
//
// Los tipos cambian cada año, como en la calle de verdad: la forma y
// la paleta salen del año en curso, estables durante la temporada.
// En desarrollo, cada activación avanza al siguiente tipo para poder
// verlos todos sin esperar un año.
//
// Sin entorno real (Catastro/OSM) no se inventan edificios ni calle:
// sin vecinos no hay guirnaldas ni balcones.
import * as THREE from 'three';
import { rng } from './kit.js';
import { calm } from './festive.js';

const TAU = Math.PI * 2;

let dotTexture = null;
function dot() {
  if (dotTexture) return dotTexture;
  const c = document.createElement('canvas');
  c.width = c.height = 64;
  const g = c.getContext('2d');
  const grad = g.createRadialGradient(32, 32, 0, 32, 32, 32);
  grad.addColorStop(0, 'rgba(255,255,255,1)');
  grad.addColorStop(0.4, 'rgba(255,255,255,0.8)');
  grad.addColorStop(1, 'rgba(255,255,255,0)');
  g.fillStyle = grad;
  g.fillRect(0, 0, 64, 64);
  dotTexture = new THREE.CanvasTexture(c);
  dotTexture.colorSpace = THREE.SRGBColorSpace;
  return dotTexture;
}

// Formas colgantes como contorno de bombillas en [-1, 1]².
function contornoForma(nombre) {
  const pts = [];
  const linea = (a, b, n = 8) => {
    for (let i = 0; i <= n; i++) {
      pts.push([a[0] + (b[0] - a[0]) * (i / n),
        a[1] + (b[1] - a[1]) * (i / n)]);
    }
  };
  const circulo = (cx, cy, r, n = 22) => {
    for (let i = 0; i < n; i++) {
      const a = (i / n) * TAU;
      pts.push([cx + Math.cos(a) * r, cy + Math.sin(a) * r]);
    }
  };
  if (nombre === 'estrella') {
    let anterior = null;
    for (let i = 0; i <= 10; i++) {
      const r = i % 2 ? 0.45 : 1;
      const a = (i / 10) * TAU - Math.PI / 2;
      const p = [Math.cos(a) * r, Math.sin(a) * r];
      if (anterior) linea(anterior, p, 5);
      anterior = p;
    }
  } else if (nombre === 'arbol') {
    linea([0, 1], [0.75, -0.55], 12);
    linea([0.75, -0.55], [-0.75, -0.55], 12);
    linea([-0.75, -0.55], [0, 1], 12);
    linea([-0.45, -0.05], [0.45, -0.05], 8);
    linea([-0.28, 0.42], [0.28, 0.42], 6);
    linea([0, -0.55], [0, -0.95], 3);
  } else if (nombre === 'campana') {
    for (let i = 0; i <= 16; i++) {
      const a = Math.PI * (i / 16);
      pts.push([Math.cos(a) * 0.72, 0.55 - Math.sin(a) * 0.15
        - (i / 16) * 0.1]);
    }
    linea([-0.72, 0.45], [-0.85, -0.55], 8);
    linea([0.72, 0.45], [0.85, -0.55], 8);
    linea([-0.85, -0.55], [0.85, -0.55], 12);
    circulo(0, -0.78, 0.16, 10);
    circulo(0, 0.78, 0.14, 10);
  } else if (nombre === 'corona') {
    circulo(0, 0, 0.82, 30);
    circulo(0, 0, 0.58, 24);
    linea([-0.2, 0.82], [0, 0.58], 3);
    linea([0.2, 0.82], [0, 0.58], 3);
  } else if (nombre === 'copo') {
    for (let i = 0; i < 6; i++) {
      const a = (i / 6) * TAU;
      const dir = [Math.cos(a), Math.sin(a)];
      linea([0, 0], dir, 7);
      for (const s of [0.55, 0.8]) {
        for (const lado of [-1, 1]) {
          const b = a + lado * 0.7;
          linea([dir[0] * s, dir[1] * s],
            [dir[0] * s + Math.cos(b) * 0.28,
              dir[1] * s + Math.sin(b) * 0.28], 3);
        }
      }
    }
  } else if (nombre === 'regalo') {
    linea([-0.7, -0.8], [0.7, -0.8], 10);
    linea([0.7, -0.8], [0.7, 0.35], 8);
    linea([0.7, 0.35], [-0.7, 0.35], 10);
    linea([-0.7, 0.35], [-0.7, -0.8], 8);
    linea([0, -0.8], [0, 0.35], 8);
    linea([-0.85, 0.35], [0.85, 0.35], 10);
    circulo(-0.28, 0.62, 0.24, 12);
    circulo(0.28, 0.62, 0.24, 12);
  } else if (nombre === 'reloj') {
    circulo(0, 0, 0.9, 32);
    linea([0, 0], [0, 0.62], 6);
    linea([0, 0], [0.45, -0.2], 5);
    for (let i = 0; i < 12; i++) {
      const a = (i / 12) * TAU;
      pts.push([Math.cos(a) * 0.74, Math.sin(a) * 0.74]);
    }
  } else { // bola
    circulo(0, -0.15, 0.78, 30);
    linea([-0.25, 0.72], [0.25, 0.72], 4);
    linea([-0.25, 0.72], [-0.25, 0.5], 2);
    linea([0.25, 0.72], [0.25, 0.5], 2);
    linea([-0.55, -0.15], [0.55, -0.15], 8);
  }
  return pts;
}

const TIPOS = {
  navidad: {
    formas: ['estrella', 'arbol', 'campana', 'corona', 'copo', 'bola'],
    paletas: [
      ['#ffd47a', '#fff2c4', '#ffb21f'],
      ['#ff5a4e', '#ffd47a', '#2fd85c', '#fff2c4'],
      ['#9cc0ff', '#e8ecf6', '#ffd47a'],
      ['#ff8fb2', '#ffd47a', '#b6ffd9', '#fff2c4'],
    ],
  },
  reyes: {
    formas: ['estrella', 'corona', 'regalo', 'estrella'],
    paletas: [
      ['#ffd47a', '#ffe7b3', '#ffc35a'],
      ['#c77dff', '#ffd47a', '#fff2c4'],
      ['#ff5a4e', '#ffd47a', '#2fd85c'],
    ],
  },
  anonuevo: {
    formas: ['reloj', 'bola', 'estrella', 'campana'],
    paletas: [
      ['#ffd66b', '#e8ecf6', '#9cc0ff'],
      ['#ff8fb2', '#ffd66b', '#b6ffd9'],
      ['#9cc0ff', '#c77dff', '#fff2c4'],
    ],
  },
};

// Activaciones en desarrollo: cada vez que se enciende, siguiente
// tipo. En producción manda solo el año.
const activaciones = {};

export function tipoDelAno(id, fecha = new Date()) {
  const tipos = TIPOS[id] || TIPOS.navidad;
  const semilla = fecha.getFullYear() * 7
    + [...id].reduce((a, c) => a + c.charCodeAt(0), 0);
  const extra = import.meta.env?.DEV ? (activaciones[id] || 0) : 0;
  return {
    forma: tipos.formas[(semilla + extra) % tipos.formas.length],
    paleta: tipos.paletas[(semilla + extra) % tipos.paletas.length],
  };
}

/**
 * Luces de calle y balcones de una festividad con luces
 * (navidad | reyes | anonuevo). Misma forma que createFestividad:
 * { set, update, animating, dispose }.
 */
export function createLucesCalle(scene, config, id) {
  const root = new THREE.Group();
  root.visible = false;
  scene.add(root);
  const rand = rng(900 + id.length * 53 + id.charCodeAt(0));
  const calleY = config.building?.baseElevation > 0
    ? -config.building.baseElevation : -0.3;
  const e = config.entorno;
  let on = false;
  let fade = 0;
  let tiempo = 0;
  let construido = false;
  const materiales = [];

  const centroide = (contorno) => contorno.reduce(
    (a, p) => [a[0] + p[0] / contorno.length,
      a[1] + p[1] / contorno.length], [0, 0]);

  function edificios() {
    if (!e) return [];
    const lista = [];
    if (e.edificios[0]) {
      lista.push({ contorno: e.edificios[0].contorno,
        altura: e.edificios[0].altura, propio: true });
    }
    for (const otro of e.edificios.slice(1)) {
      lista.push({ contorno: otro.contorno, altura: otro.altura });
    }
    for (const v of e.vecinos) {
      lista.push({ contorno: v.contorno, altura: v.altura });
    }
    return lista
      .filter((b) => b.contorno?.length >= 3 && b.altura > 2)
      .map((b) => ({ ...b, c: centroide(b.contorno) }))
      .slice(0, 40);
  }

  // ¿El segmento a-b cruza alguna calle real o pasa sobre ella?
  function cruzaCalle(a, b) {
    if (!e?.calles?.length) return true;
    const cruza = (p, q, r, s) => {
      const d = (q[0] - p[0]) * (s[1] - r[1])
        - (q[1] - p[1]) * (s[0] - r[0]);
      if (!d) return false;
      const t = ((r[0] - p[0]) * (s[1] - r[1])
        - (r[1] - p[1]) * (s[0] - r[0])) / d;
      const u = ((r[0] - p[0]) * (q[1] - p[1])
        - (r[1] - p[1]) * (q[0] - p[0])) / d;
      return t > 0.05 && t < 0.95 && u > 0 && u < 1;
    };
    for (const calle of e.calles) {
      for (let i = 1; i < calle.linea.length; i++) {
        if (cruza(a, b, calle.linea[i - 1], calle.linea[i])) return true;
      }
    }
    return false;
  }

  function puntosLuces(posiciones, paleta, size) {
    if (!posiciones.length) return;
    const n = posiciones.length / 3;
    const colores = new Float32Array(n * 3);
    const c = new THREE.Color();
    for (let i = 0; i < n; i++) {
      c.set(paleta[i % paleta.length]).toArray(colores, i * 3);
    }
    const geo = new THREE.BufferGeometry()
      .setAttribute('position',
        new THREE.Float32BufferAttribute(posiciones, 3))
      .setAttribute('color', new THREE.BufferAttribute(colores, 3));
    const material = new THREE.PointsMaterial({
      size, map: dot(), vertexColors: true, transparent: true,
      opacity: 0, depthWrite: false, blending: THREE.AdditiveBlending,
      sizeAttenuation: true,
    });
    materiales.push(material);
    const pts = new THREE.Points(geo, material);
    pts.frustumCulled = false;
    root.add(pts);
  }

  // Fachada útil de un edificio: su arista larga más cercana a la
  // calle o a la casa propia, con su normal hacia fuera.
  function fachada(edificio, hacia) {
    let mejor = null;
    const pts = edificio.contorno;
    for (let i = 0; i < pts.length; i++) {
      const a = pts[i];
      const b = pts[(i + 1) % pts.length];
      const largo = Math.hypot(b[0] - a[0], b[1] - a[1]);
      if (largo < 3) continue;
      const medio = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2];
      const dist = Math.hypot(medio[0] - hacia[0], medio[1] - hacia[1]);
      const nota = largo - dist * 0.35;
      if (!mejor || nota > mejor.nota) {
        const dir = [(b[0] - a[0]) / largo, (b[1] - a[1]) / largo];
        let normal = [dir[1], -dir[0]];
        if ((medio[0] + normal[0] - edificio.c[0]) ** 2
          + (medio[1] + normal[1] - edificio.c[1]) ** 2
          < (medio[0] - edificio.c[0]) ** 2
          + (medio[1] - edificio.c[1]) ** 2) {
          normal = [-normal[0], -normal[1]];
        }
        mejor = { a, b, dir, normal, largo, nota };
      }
    }
    return mejor;
  }

  // Lucecitas de un balcón: guirnalda combada en la barandilla y
  // caídas en los lados. `centro` es el punto de la fachada.
  function balcon(pos, centro, dir, normal, y) {
    const ancho = 1.7;
    for (let i = 0; i <= 10; i++) {
      const s = i / 10 - 0.5;
      pos.push(
        centro[0] + dir[0] * s * ancho + normal[0] * 0.55,
        y - Math.cos(s * Math.PI) * 0.16,
        centro[1] + dir[1] * s * ancho + normal[1] * 0.55);
    }
    for (const lado of [-0.5, 0.5]) {
      for (let i = 1; i <= 3; i++) {
        pos.push(
          centro[0] + dir[0] * lado * ancho + normal[0] * 0.55,
          y - i * 0.22,
          centro[1] + dir[1] * lado * ancho + normal[1] * 0.55);
      }
    }
  }

  function construir() {
    construido = true;
    const lista = edificios();
    if (lista.length < 1) return;
    const { forma, paleta } = tipoDelAno(id);
    const propio = lista.find((b) => b.propio);
    const centroCasa = propio?.c
      || [(config.bounds.minX + config.bounds.maxX) / 2,
        (config.bounds.minZ + config.bounds.maxZ) / 2];

    // Guirnaldas de edificio a edificio cruzando la calle, con la
    // forma del año colgando en el centro.
    const guirnalda = [];
    const formaPts = [];
    const parejas = new Set();
    let puestas = 0;
    for (const a of lista) {
      const cercanas = lista
        .filter((b) => b !== a)
        .map((b) => ({ b, d: Math.hypot(b.c[0] - a.c[0], b.c[1] - a.c[1]) }))
        .filter(({ d }) => d >= 8 && d <= 60)
        .sort((x, y) => x.d - y.d)
        .slice(0, 2);
      for (const { b, d } of cercanas) {
        if (puestas >= 10) break;
        const clave = [lista.indexOf(a), lista.indexOf(b)].sort().join('-');
        if (parejas.has(clave) || !cruzaCalle(a.c, b.c)) continue;
        parejas.add(clave);
        puestas++;
        const y = calleY + Math.min(a.altura, b.altura) * 0.72 + 1.2;
        const comba = Math.min(1.8, d * 0.07);
        const n = Math.max(10, Math.round(d / 0.55));
        for (let k = 0; k <= n; k++) {
          const s = k / n;
          guirnalda.push(
            a.c[0] + (b.c[0] - a.c[0]) * s,
            y - Math.sin(Math.PI * s) * comba,
            a.c[1] + (b.c[1] - a.c[1]) * s);
        }
        // La forma, en el plano vertical de la guirnalda, bajo su centro.
        const dir = [(b.c[0] - a.c[0]) / d, (b.c[1] - a.c[1]) / d];
        const escala = Math.min(2.6, d * 0.16);
        const cy = y - comba - escala * 0.85;
        for (const [u, v] of contornoForma(forma)) {
          formaPts.push(
            (a.c[0] + b.c[0]) / 2 + dir[0] * u * escala,
            cy + v * escala,
            (a.c[1] + b.c[1]) / 2 + dir[1] * u * escala);
        }
      }
    }
    puntosLuces(guirnalda, paleta, 0.26);
    puntosLuces(formaPts, paleta, 0.3);

    // Balcones de los vecinos: no todos decoran, y no en todas las
    // plantas; determinista por edificio para que no baile.
    const balcones = [];
    for (const vecino of lista) {
      if (vecino.propio) continue;
      if (Math.hypot(vecino.c[0] - centroCasa[0],
        vecino.c[1] - centroCasa[1]) > 75) continue;
      const f = fachada(vecino, centroCasa);
      if (!f) continue;
      const plantas = Math.floor((vecino.altura - 1) / 3);
      for (let planta = 1; planta <= plantas; planta++) {
        const huecos = Math.max(1, Math.floor(f.largo / 2.6));
        for (let h = 0; h < huecos; h++) {
          if (rand() < 0.45) continue; // ese vecino no ha puesto nada
          const s = (h + 0.5) / huecos;
          const centro = [f.a[0] + (f.b[0] - f.a[0]) * s,
            f.a[1] + (f.b[1] - f.a[1]) * s];
          balcon(balcones, centro, f.dir, f.normal,
            calleY + planta * 3 + 1.05);
        }
      }
    }
    // El balcón propio, solo si la persona tiene luces festivas en
    // su casa: es su decisión, no del modo.
    const usuarioPusoLuces = (config.lights || [])
      .some((l) => l.festive);
    if (propio && usuarioPusoLuces) {
      const f = fachada(propio, centroCasa);
      if (f) {
        const huecos = Math.max(1, Math.floor(f.largo / 2.6));
        for (let h = 0; h < huecos; h++) {
          const s = (h + 0.5) / huecos;
          const centro = [f.a[0] + (f.b[0] - f.a[0]) * s,
            f.a[1] + (f.b[1] - f.a[1]) * s];
          balcon(balcones, centro, f.dir, f.normal, 1.15);
        }
      }
    }
    puntosLuces(balcones, paleta, 0.2);
  }

  return {
    get on() { return on; },
    get animating() { return on || fade > 0.001; },
    set(next) {
      const encender = Boolean(next);
      if (encender && !on) {
        // En desarrollo cada activación enseña el siguiente tipo;
        // se reconstruye con la forma y paleta que toquen.
        if (import.meta.env?.DEV && construido) {
          activaciones[id] = (activaciones[id] || 0) + 1;
          root.clear();
          materiales.length = 0;
          construido = false;
        }
        if (!construido) construir();
      }
      on = encender;
      if (on) root.visible = true;
    },
    update(dt) {
      const goal = on ? 1 : 0;
      if (fade === goal && !on) { root.visible = false; return; }
      fade += (goal - fade) * (1 - Math.exp(-dt * 3));
      if (Math.abs(goal - fade) < 0.002) fade = goal;
      tiempo += dt;
      root.visible = fade > 0.001;
      const brillo = calm() ? 1 : 0.88 + Math.sin(tiempo * 2.6) * 0.12;
      for (const m of materiales) m.opacity = fade * brillo;
    },
    dispose() {
      scene.remove(root);
      root.traverse((o) => {
        o.geometry?.dispose?.();
        if (o.material) (Array.isArray(o.material)
          ? o.material : [o.material]).forEach((mm) => mm.dispose?.());
      });
    },
  };
}
