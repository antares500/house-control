// Modos de festividad sobre la casa y su calle real (config.entorno si lo
// hay; si no, alrededor de la casa): Reyes (la estrella y regalos), Año
// Nuevo europeo (fuegos y confeti), Año Nuevo chino (farolillos rojos
// entre edificios), Carnaval (papel picado y confeti) y San Juan (la
// hoguera en la calle). Navidad vive en christmas.js; esto es el resto.
//
// Todo barato para teléfonos: unos cientos de puntos por sistema, mallas
// instanciadas o fusionadas a mano y una sola luz extra en la hoguera.
import * as THREE from 'three';
import { mat, rng } from './kit.js';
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

// Puntos de colores con tamaño en metros, como las bombillas de Navidad.
function puntos(posiciones, colores, size) {
  const geo = new THREE.BufferGeometry()
    .setAttribute('position', new THREE.Float32BufferAttribute(posiciones, 3))
    .setAttribute('color', new THREE.Float32BufferAttribute(colores, 3));
  const pts = new THREE.Points(geo, new THREE.PointsMaterial({
    size, map: dot(), vertexColors: true, transparent: true,
    depthWrite: false, blending: THREE.AdditiveBlending,
    sizeAttenuation: true,
  }));
  pts.frustumCulled = false;
  return pts;
}

const colorArray = (n, paleta, rand) => {
  const out = new Float32Array(n * 3);
  const c = new THREE.Color();
  for (let i = 0; i < n; i++) c.set(paleta[i % paleta.length]).toArray(out, i * 3);
  return out;
};

/**
 * Crea el decorado de una festividad. `id`: reyes | anonuevo | chino |
 * carnaval | sanjuan. Devuelve { set, update, animating, dispose } con la
 * misma forma que el modo Navidad para que world.js los trate igual.
 */
export function createFestividad(scene, config, id) {
  const root = new THREE.Group();
  root.visible = false;
  scene.add(root);
  const rand = rng(600 + id.length * 37 + id.charCodeAt(0));
  const { minX, minZ, maxX, maxZ } = config.bounds;
  const cx = (minX + maxX) / 2;
  const cz = (minZ + maxZ) / 2;
  const span = Math.max(maxX - minX, maxZ - minZ);
  const calleY = config.building?.baseElevation > 0
    ? -config.building.baseElevation : -0.3;
  const techoY = config.wallHeight + 0.4;

  // Anclas para colgar cosas: edificios del entorno si los hay (el propio
  // y los vecinos), si no las esquinas de la casa.
  const centroide = (contorno) => contorno.reduce(
    (a, p) => [a[0] + p[0] / contorno.length, a[1] + p[1] / contorno.length],
    [0, 0]);
  const anclas = [];
  if (config.entorno) {
    const e = config.entorno;
    if (e.edificios[0]) {
      anclas.push({ c: centroide(e.edificios[0].contorno), h: e.edificios[0].altura });
    }
    for (const v of e.vecinos) anclas.push({ c: centroide(v.contorno), h: v.altura });
  }
  if (anclas.length < 2) {
    for (const [x, z] of [[minX, minZ], [maxX, minZ], [maxX, maxZ], [minX, maxZ]]) {
      anclas.push({ c: [x, z], h: config.wallHeight });
    }
  }
  const cercanas = anclas
    .filter(({ c }) => Math.hypot(c[0] - cx, c[1] - cz) < 70)
    .slice(0, 14);

  // Una catenaria entre dos anclas a la altura dada; `pieza(s, x, y, z)`
  // coloca lo que cuelga en cada punto.
  function catenarias(altura, pieza, paso = 0.9) {
    let puestas = 0;
    for (let i = 0; i < cercanas.length && puestas < 12; i++) {
      for (let j = i + 1; j < cercanas.length && puestas < 12; j++) {
        const a = cercanas[i]; const b = cercanas[j];
        const dist = Math.hypot(a.c[0] - b.c[0], a.c[1] - b.c[1]);
        if (dist < 6 || dist > 55) continue;
        const y = calleY + Math.min(altura, Math.min(a.h, b.h) * 0.75 + 2);
        const n = Math.max(4, Math.round(dist / paso));
        for (let k = 0; k <= n; k++) {
          const s = k / n;
          pieza(s,
            a.c[0] + (b.c[0] - a.c[0]) * s,
            y - Math.sin(Math.PI * s) * Math.min(1.6, dist * 0.08),
            a.c[1] + (b.c[1] - a.c[1]) * s);
        }
        puestas++;
      }
    }
  }

  const animados = []; // funciones (dt, t) => void
  let on = false;
  let fade = 0;
  let tiempo = 0;

  /* ---------- piezas comunes ---------- */

  // Confeti cayendo sobre la casa y la calle, de los colores dados.
  function confeti(paleta, n = 420) {
    const pos = new Float32Array(n * 3);
    const vel = new Float32Array(n);
    const radio = span * 0.9 + 6;
    for (let i = 0; i < n; i++) {
      pos[i * 3] = cx + (rand() - 0.5) * radio * 2;
      pos[i * 3 + 1] = calleY + rand() * 14;
      pos[i * 3 + 2] = cz + (rand() - 0.5) * radio * 2;
      vel[i] = 0.5 + rand() * 0.8;
    }
    const pts = puntos(pos, colorArray(n, paleta, rand), 0.14);
    root.add(pts);
    animados.push((dt, t) => {
      const paso = calm() ? dt * 0.4 : dt;
      for (let i = 0; i < n; i++) {
        pos[i * 3 + 1] -= vel[i] * paso;
        pos[i * 3] += Math.sin(t * 1.7 + i) * 0.25 * paso;
        if (pos[i * 3 + 1] < calleY + 0.05) {
          pos[i * 3 + 1] = calleY + 11 + rand() * 4;
          pos[i * 3] = cx + (rand() - 0.5) * radio * 2;
          pos[i * 3 + 2] = cz + (rand() - 0.5) * radio * 2;
        }
      }
      pts.geometry.attributes.position.needsUpdate = true;
      pts.material.opacity = fade;
    });
  }

  // Fuegos artificiales: estallidos periódicos sobre la calle.
  function fuegos(paleta) {
    const N = 900;
    const pos = new Float32Array(N * 3).fill(-999);
    const vel = new Float32Array(N * 3);
    const vida = new Float32Array(N);
    const pts = puntos(pos, colorArray(N, paleta, rand), 0.22);
    root.add(pts);
    let siguiente = 0;
    let espera = 0.4;
    animados.push((dt) => {
      if (on && !calm()) {
        espera -= dt;
        if (espera <= 0) {
          espera = 1.6 + rand() * 2.4;
          const ox = cx + (rand() - 0.5) * (span + 16);
          const oy = calleY + 13 + rand() * 7;
          const oz = cz + (rand() - 0.5) * (span + 16);
          const cuenta = 130;
          for (let k = 0; k < cuenta; k++) {
            const i = siguiente; siguiente = (siguiente + 1) % N;
            const a = rand() * TAU;
            const e = Math.acos(2 * rand() - 1);
            const v = 2.2 + rand() * 2.6;
            pos.set([ox, oy, oz], i * 3);
            vel.set([
              Math.sin(e) * Math.cos(a) * v,
              Math.cos(e) * v,
              Math.sin(e) * Math.sin(a) * v,
            ], i * 3);
            vida[i] = 1.4 + rand() * 0.8;
          }
        }
      }
      for (let i = 0; i < N; i++) {
        if (vida[i] <= 0) continue;
        vida[i] -= dt;
        vel[i * 3 + 1] -= 2.4 * dt;
        pos[i * 3] += vel[i * 3] * dt;
        pos[i * 3 + 1] += vel[i * 3 + 1] * dt;
        pos[i * 3 + 2] += vel[i * 3 + 2] * dt;
        if (vida[i] <= 0) pos[i * 3 + 1] = -999;
      }
      pts.geometry.attributes.position.needsUpdate = true;
      pts.material.opacity = fade;
    });
  }

  // Guirnalda de bombillas entre edificios, de la paleta dada.
  function guirnaldas(paleta, altura = 8) {
    const pos = [];
    catenarias(altura, (s, x, y, z) => pos.push(x, y, z), 0.55);
    if (!pos.length) return;
    const pts = puntos(pos, colorArray(pos.length / 3, paleta, rand), 0.24);
    root.add(pts);
    animados.push(() => { pts.material.opacity = fade; });
  }

  /* ---------- cada festividad ---------- */

  if (id === 'reyes') {
    // La estrella sobre la casa, con su estela, y regalos a pie de calle.
    const forma = new THREE.Shape();
    for (let i = 0; i < 10; i++) {
      const r = i % 2 ? 0.42 : 1;
      const a = (i / 10) * TAU - Math.PI / 2;
      const x = Math.cos(a) * r; const y = Math.sin(a) * r;
      if (i === 0) forma.moveTo(x, y); else forma.lineTo(x, y);
    }
    forma.closePath();
    const estrella = new THREE.Mesh(
      new THREE.ExtrudeGeometry(forma, { depth: 0.18, bevelEnabled: false }),
      new THREE.MeshStandardMaterial({
        color: '#ffd66b', emissive: '#ffb21f', emissiveIntensity: 1.6,
        roughness: 0.4, transparent: true,
      }));
    estrella.position.set(cx - span * 0.35, techoY + 6.5, cz - span * 0.3);
    estrella.scale.setScalar(1.5);
    root.add(estrella);
    const estela = [];
    for (let i = 0; i < 90; i++) {
      const s = i / 90;
      estela.push(
        estrella.position.x - s * span * 0.9,
        estrella.position.y + s * 2.4 + Math.sin(s * 9) * 0.15,
        estrella.position.z - s * span * 0.25);
    }
    const estelaPts = puntos(estela,
      colorArray(90, ['#ffe7b3', '#ffd66b', '#fff6dd'], rand), 0.2);
    root.add(estelaPts);
    animados.push((dt, t) => {
      estrella.rotation.z = Math.sin(t * 0.7) * 0.08;
      estrella.material.opacity = fade;
      estrella.material.emissiveIntensity = 1.3 + Math.sin(t * 2.4) * 0.45;
      estelaPts.material.opacity = fade * (0.75 + Math.sin(t * 3) * 0.25);
    });
    guirnaldas(['#ffd47a', '#ffe7b3', '#ffc35a'], 8);
    // Regalos envueltos junto a la puerta: cajas con su lazo.
    const papeles = ['#b3202c', '#1f6f4a', '#274b8f', '#7a3b8f'];
    for (let i = 0; i < 6; i++) {
      const s = 0.32 + rand() * 0.3;
      const caja = new THREE.Mesh(
        new THREE.BoxGeometry(s, s * 0.75, s),
        mat(papeles[i % papeles.length], { rough: 0.7 }));
      const lazo = new THREE.Mesh(
        new THREE.BoxGeometry(s * 1.02, s * 0.78, s * 0.22),
        mat('#ffd66b', { rough: 0.5 }));
      const g = new THREE.Group();
      g.add(caja, lazo);
      g.position.set(
        cx + (rand() - 0.5) * span * 0.7,
        calleY + s * 0.38,
        maxZ + 1.1 + rand() * 0.8);
      g.rotation.y = rand() * TAU;
      root.add(g);
    }
  }

  if (id === 'anonuevo') {
    fuegos(['#ffd66b', '#fff2c4', '#9cc0ff', '#ff8fb2', '#b6ffd9']);
    confeti(['#ffd66b', '#e8ecf6', '#9cc0ff', '#fff2c4'], 380);
    guirnaldas(['#ffd47a', '#e8ecf6', '#9cc0ff'], 9);
  }

  if (id === 'chino') {
    // Farolillos rojos colgando entre edificios y sobre la calle.
    const farolillos = [];
    catenarias(7.5, (s, x, y, z) => {
      if (s > 0.04 && s < 0.96) farolillos.push([x, y - 0.32, z]);
    }, 1.15);
    if (config.entorno) {
      for (const calle of config.entorno.calles.slice(0, 5)) {
        for (const [x, z] of calle.linea) {
          farolillos.push([x, calleY + 5.2, z]);
        }
      }
    }
    const cuerpo = new THREE.SphereGeometry(0.3, 14, 10);
    cuerpo.scale(1, 0.82, 1);
    const rojo = new THREE.MeshStandardMaterial({
      color: '#c8102e', emissive: '#ff3b30', emissiveIntensity: 0.85,
      roughness: 0.6, transparent: true,
    });
    const malla = new THREE.InstancedMesh(
      cuerpo, rojo, Math.max(1, farolillos.length));
    const m = new THREE.Matrix4();
    farolillos.forEach(([x, y, z], i) => {
      m.makeScale(1, 1, 1).setPosition(x, y, z);
      malla.setMatrixAt(i, m);
    });
    malla.count = farolillos.length;
    root.add(malla);
    // Borlas doradas bajo cada farolillo.
    const borlas = farolillos.flatMap(([x, y, z]) => [x, y - 0.42, z]);
    const borlaPts = puntos(borlas,
      colorArray(farolillos.length, ['#ffd66b'], rand), 0.16);
    root.add(borlaPts);
    animados.push((dt, t) => {
      rojo.opacity = fade;
      rojo.emissiveIntensity = 0.75 + Math.sin(t * 2.1) * 0.2;
      borlaPts.material.opacity = fade;
    });
    fuegos(['#ff3b30', '#ffd66b', '#fff2c4']);
  }

  if (id === 'carnaval') {
    // Papel picado: banderines de colores entre edificios.
    const colores = ['#ff3b6b', '#ffb21f', '#2fd85c', '#3b82ff', '#ff4fd2', '#7a3bff'];
    const triangulo = new THREE.BufferGeometry();
    triangulo.setAttribute('position', new THREE.Float32BufferAttribute([
      -0.22, 0, 0, 0.22, 0, 0, 0, -0.42, 0,
    ], 3));
    triangulo.computeVertexNormals();
    const banderines = [];
    catenarias(7, (s, x, y, z) => {
      if (s > 0.03 && s < 0.97) banderines.push([x, y, z]);
    }, 0.62);
    const malla = new THREE.InstancedMesh(
      triangulo,
      new THREE.MeshStandardMaterial({
        roughness: 0.85, side: THREE.DoubleSide, transparent: true,
        vertexColors: false,
      }),
      Math.max(1, banderines.length));
    const m = new THREE.Matrix4();
    const q = new THREE.Quaternion();
    const e = new THREE.Euler();
    const c = new THREE.Color();
    banderines.forEach(([x, y, z], i) => {
      e.set(0, rand() * TAU, 0);
      q.setFromEuler(e);
      m.compose(new THREE.Vector3(x, y, z), q, new THREE.Vector3(1, 1, 1));
      malla.setMatrixAt(i, m);
      malla.setColorAt(i, c.set(colores[i % colores.length]));
    });
    malla.count = banderines.length;
    root.add(malla);
    animados.push((dt, t) => {
      malla.material.opacity = fade;
      malla.rotation.y = Math.sin(t * 0.5) * 0.004;
    });
    confeti(colores, 520);
    guirnaldas(colores, 8.5);
  }

  if (id === 'sanjuan') {
    // La hoguera en la calle, delante de la casa: troncos, llamas y chispas.
    const hx = cx + span * 0.18;
    const hz = maxZ + 3.4;
    const hoguera = new THREE.Group();
    hoguera.position.set(hx, calleY, hz);
    const troncoMat = mat('#4a3322', { rough: 1 });
    for (let i = 0; i < 7; i++) {
      const tronco = new THREE.Mesh(
        new THREE.CylinderGeometry(0.07, 0.09, 1.15, 7), troncoMat);
      const a = (i / 7) * TAU;
      tronco.position.set(Math.cos(a) * 0.34, 0.16, Math.sin(a) * 0.34);
      tronco.rotation.set(Math.sin(a) * 0.9, 0, Math.cos(a) * 0.9);
      hoguera.add(tronco);
    }
    const llamas = [];
    const coloresLlama = ['#ff7a1f', '#ffb21f', '#ffd66b'];
    for (let i = 0; i < 3; i++) {
      const llama = new THREE.Mesh(
        new THREE.ConeGeometry(0.42 - i * 0.11, 1.25 - i * 0.22, 10),
        new THREE.MeshStandardMaterial({
          color: coloresLlama[i], emissive: coloresLlama[i],
          emissiveIntensity: 1.5, transparent: true, opacity: 0.85,
          roughness: 0.6,
        }));
      llama.position.y = 0.75 - i * 0.08;
      hoguera.add(llama);
      llamas.push(llama);
    }
    const luz = new THREE.PointLight(0xff9a3c, 0, 16, 1.6);
    luz.position.set(0, 1.3, 0);
    hoguera.add(luz);
    root.add(hoguera);
    // Chispas subiendo.
    const N = 160;
    const pos = new Float32Array(N * 3);
    const vel = new Float32Array(N);
    for (let i = 0; i < N; i++) {
      pos.set([hx + (rand() - 0.5) * 0.6, calleY + rand() * 3.4,
        hz + (rand() - 0.5) * 0.6], i * 3);
      vel[i] = 0.7 + rand() * 1.1;
    }
    const chispas = puntos(pos,
      colorArray(N, ['#ffb21f', '#ffd66b', '#ff7a1f'], rand), 0.11);
    root.add(chispas);
    animados.push((dt, t) => {
      const quieto = calm();
      llamas.forEach((llama, i) => {
        const s = quieto ? 1 : 1 + Math.sin(t * (6 + i * 2) + i * 2) * 0.13;
        llama.scale.set(1, s, 1);
        llama.rotation.y = t * (0.8 + i * 0.4);
        llama.material.opacity = 0.85 * fade;
      });
      luz.intensity = fade * (quieto ? 14 : 13 + Math.sin(t * 9) * 3
        + Math.sin(t * 23) * 2);
      for (let i = 0; i < N; i++) {
        pos[i * 3 + 1] += vel[i] * dt;
        pos[i * 3] += Math.sin(t * 3 + i) * 0.18 * dt;
        if (pos[i * 3 + 1] > calleY + 3.8) {
          pos[i * 3 + 1] = calleY + 0.5;
          pos[i * 3] = hx + (rand() - 0.5) * 0.6;
          pos[i * 3 + 2] = hz + (rand() - 0.5) * 0.6;
        }
      }
      chispas.geometry.attributes.position.needsUpdate = true;
      chispas.material.opacity = fade;
    });
    guirnaldas(['#ffd47a', '#ffb21f', '#ffe7b3'], 6.5);
  }

  if (id === 'orgullo') {
    // Orgullo LGTBIQ+: banderas arcoíris entre edificios, guirnaldas y
    // confeti de los seis colores sobre la calle.
    const arcoiris = ['#e40303', '#ff8c00', '#ffed00', '#008026', '#24408e', '#732982'];
    // Banderas: rectángulos con las seis franjas, colgando de las catenarias.
    const lienzo = document.createElement('canvas');
    lienzo.width = 64; lienzo.height = 42;
    const g = lienzo.getContext('2d');
    arcoiris.forEach((color, i) => {
      g.fillStyle = color;
      g.fillRect(0, (i * 42) / 6, 64, 42 / 6 + 1);
    });
    const textura = new THREE.CanvasTexture(lienzo);
    textura.colorSpace = THREE.SRGBColorSpace;
    const banderas = [];
    catenarias(7.5, (s, x, y, z) => {
      if (s > 0.06 && s < 0.94) banderas.push([x, y - 0.55, z]);
    }, 2.4);
    const malla = new THREE.InstancedMesh(
      new THREE.PlaneGeometry(1.35, 0.88),
      new THREE.MeshStandardMaterial({
        map: textura, side: THREE.DoubleSide, roughness: 0.85,
        transparent: true,
      }),
      Math.max(1, banderas.length));
    const m = new THREE.Matrix4();
    const q = new THREE.Quaternion();
    const e = new THREE.Euler();
    banderas.forEach(([x, y, z], i) => {
      e.set(0, rand() * TAU, 0);
      q.setFromEuler(e);
      m.compose(new THREE.Vector3(x, y, z), q, new THREE.Vector3(1, 1, 1));
      malla.setMatrixAt(i, m);
    });
    malla.count = banderas.length;
    root.add(malla);
    animados.push((dt, t) => {
      malla.material.opacity = fade;
      malla.rotation.y = Math.sin(t * 0.6) * 0.01;
    });
    guirnaldas(arcoiris, 8.5);
    confeti(arcoiris, 520);
  }

  if (id === 'ochoeme') {
    // 8M: morado en guirnaldas y banderines, lazos y confeti morado y
    // blanco sobre la calle.
    const morados = ['#7a3bff', '#9b5de5', '#5a189a', '#c77dff', '#f1fa8c'];
    const banderines = [];
    catenarias(7, (s, x, y, z) => {
      if (s > 0.03 && s < 0.97) banderines.push([x, y, z]);
    }, 0.62);
    const triangulo = new THREE.BufferGeometry();
    triangulo.setAttribute('position', new THREE.Float32BufferAttribute([
      -0.22, 0, 0, 0.22, 0, 0, 0, -0.42, 0,
    ], 3));
    triangulo.computeVertexNormals();
    const malla = new THREE.InstancedMesh(
      triangulo,
      new THREE.MeshStandardMaterial({
        roughness: 0.85, side: THREE.DoubleSide, transparent: true,
      }),
      Math.max(1, banderines.length));
    const m = new THREE.Matrix4();
    const q = new THREE.Quaternion();
    const e = new THREE.Euler();
    const c = new THREE.Color();
    banderines.forEach(([x, y, z], i) => {
      e.set(0, rand() * TAU, 0);
      q.setFromEuler(e);
      m.compose(new THREE.Vector3(x, y, z), q, new THREE.Vector3(1, 1, 1));
      malla.setMatrixAt(i, m);
      malla.setColorAt(i, c.set(morados[i % 4]));
    });
    malla.count = banderines.length;
    root.add(malla);
    // Lazos morados grandes en las esquinas de la casa y los edificios.
    const lazoMat = new THREE.MeshStandardMaterial({
      color: '#7a3bff', emissive: '#5a189a', emissiveIntensity: 0.7,
      roughness: 0.6, transparent: true, side: THREE.DoubleSide,
    });
    const lazos = new THREE.Group();
    for (const { c: centro } of cercanas.slice(0, 6)) {
      const lazo = new THREE.Group();
      for (const lado of [-1, 1]) {
        const ala = new THREE.Mesh(
          new THREE.ConeGeometry(0.34, 0.85, 4), lazoMat);
        ala.rotation.z = lado * 1.15;
        ala.position.x = lado * 0.3;
        ala.scale.z = 0.35;
        lazo.add(ala);
      }
      const nudo = new THREE.Mesh(
        new THREE.SphereGeometry(0.16, 10, 8), lazoMat);
      lazo.add(nudo);
      lazo.position.set(centro[0], calleY + 4.6, centro[1]);
      lazo.rotation.y = rand() * TAU;
      lazos.add(lazo);
    }
    root.add(lazos);
    animados.push(() => {
      malla.material.opacity = fade;
      lazoMat.opacity = fade;
    });
    guirnaldas(morados, 8.5);
    confeti(['#7a3bff', '#c77dff', '#ffffff', '#5a189a'], 460);
  }

  return {
    get on() { return on; },
    get animating() { return on || fade > 0.001; },
    set(next) {
      on = Boolean(next);
      if (on) root.visible = true;
    },
    update(dt) {
      const goal = on ? 1 : 0;
      if (fade === goal && !on) { root.visible = false; return; }
      fade += (goal - fade) * (1 - Math.exp(-dt * 3));
      if (Math.abs(goal - fade) < 0.002) fade = goal;
      tiempo += dt;
      root.visible = fade > 0.001;
      for (const fn of animados) fn(dt, tiempo);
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
