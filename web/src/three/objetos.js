// Objetos con datos en su sitio en el modelo 3D: puerta, ducha y sensor
// del plano (`objetos` en config.js), cada uno enlazado a su dispositivo
// real. El objeto se dibuja siempre —es parte de la casa— pero su estado
// solo se mueve con un dato real: la hoja gira si el contacto dice que
// está abierta, el agua cae si la ducha consta en uso y la luz del sensor
// se enciende si consta activo. Sin dato (`actual.activo` ausente, ver
// ui/datos-en-su-sitio.js) todo queda en reposo y neutro: no se finge
// ni abierto ni cerrado, ni en uso ni libre.
import * as THREE from 'three';
import { box, cyl, mat, at, shadows } from './kit.js';

const MADERA = '#a98459';
const BLANCO = '#eceae5';
const METAL = '#9a9fa8';

// Hoja de puerta con marco y su sensor de contacto en la esquina: la hoja
// gira sobre la bisagra (borde izquierdo) cuando el dato dice abierta.
function puerta() {
  const marco = mat('#8a6f4d', { rough: 0.65 });
  const hojaMat = mat(MADERA, { rough: 0.6 });
  const grupo = new THREE.Group();
  grupo.add(
    at(box(0.06, 2.1, 0.1, marco, { r: 0.01 }), -0.48, 0, 0),
    at(box(0.06, 2.1, 0.1, marco, { r: 0.01 }), 0.48, 0, 0),
    at(box(1.02, 0.06, 0.1, marco, { r: 0.01 }), 0, 2.1, 0),
  );
  const bisagra = new THREE.Group();
  bisagra.position.set(-0.45, 0, 0);
  const hoja = at(box(0.9, 2.04, 0.045, hojaMat, { r: 0.012 }), 0.45, 0.02, 0);
  const panel = at(box(0.68, 1.7, 0.012, mat('#96754e', { rough: 0.65 }), { r: 0.01 }), 0.45, 0.18, 0.028);
  const manilla = at(cyl(0.014, 0.014, 0.14, mat(METAL, { rough: 0.3, metal: 0.85 }), 10), 0.8, 1.02, 0.07);
  manilla.rotation.z = Math.PI / 2;
  bisagra.add(hoja, panel, manilla);
  grupo.add(bisagra);
  // El contacto magnético, arriba junto al marco: su luz dice el estado
  // solo cuando hay dato (verde cerrada, ámbar abierta, apagada sin dato).
  const luz = new THREE.MeshStandardMaterial({
    color: '#3a3f47', roughness: 0.4, emissive: '#000000', emissiveIntensity: 0,
  });
  grupo.add(
    at(box(0.16, 0.05, 0.04, mat(BLANCO, { rough: 0.5 }), { r: 0.012 }), 0.34, 1.98, 0.07),
    at(box(0.03, 0.03, 0.012, luz, { r: 0.006 }), 0.34, 1.99, 0.095),
  );
  return { grupo, bisagra, luz, alto: 2.16, ancho: 1.05 };
}

// Ducha como la del mueble `shower`, más el agua: hilos translúcidos que
// solo se ven si el dispositivo dice que está en uso.
function ducha() {
  const cristal = new THREE.MeshStandardMaterial({
    color: '#bcd8e8', roughness: 0.08, metalness: 0.1, transparent: true, opacity: 0.32,
  });
  const metal = mat(METAL, { rough: 0.25, metal: 0.9 });
  const grupo = new THREE.Group();
  grupo.add(
    at(box(0.9, 0.06, 0.9, mat(BLANCO, { rough: 0.3 }), { r: 0.02 }), 0, 0, 0),
    at(box(0.9, 0.02, 0.84, mat('#cfd8dc', { rough: 0.4 }), { r: 0.008 }), 0, 0.06, 0),
    at(box(0.9, 1.95, 0.015, cristal, { r: 0 }), 0, 0.06, 0.44),
    at(box(0.015, 1.95, 0.9, cristal, { r: 0 }), 0.45, 0.06, 0),
    at(box(0.9, 0.03, 0.03, metal, { r: 0.008 }), 0, 2.0, 0.44),
    at(cyl(0.016, 0.016, 1.9, metal, 10), -0.33, 0.06, -0.38),
    at(cyl(0.11, 0.13, 0.03, metal, 20), -0.33, 1.98, -0.3),
    at(cyl(0.035, 0.035, 0.05, metal, 14), -0.33, 1.05, -0.36),
  );
  const aguaMat = new THREE.MeshStandardMaterial({
    color: '#9fd3ec', roughness: 0.1, transparent: true, opacity: 0.55,
    emissive: '#1d4f6b', emissiveIntensity: 0.35,
  });
  const agua = new THREE.Group();
  for (let i = 0; i < 9; i++) {
    const a = (i / 9) * Math.PI * 2;
    const r = i === 0 ? 0 : 0.07;
    agua.add(at(cyl(0.006, 0.009, 1.85, aguaMat, 6),
      -0.33 + Math.cos(a) * r, 0.1, -0.3 + Math.sin(a) * r));
  }
  agua.visible = false;
  grupo.add(agua);
  return { grupo, agua, alto: 2.05, ancho: 0.95 };
}

// Sensor de pared: pastilla redonda con su luz. Cuelga a 1,5 m; `pos` del
// plano es su pie en el suelo, como el resto de objetos.
function sensor() {
  const grupo = new THREE.Group();
  const luz = new THREE.MeshStandardMaterial({
    color: '#3a3f47', roughness: 0.4, emissive: '#000000', emissiveIntensity: 0,
  });
  const cuerpo = at(cyl(0.055, 0.06, 0.035, mat(BLANCO, { rough: 0.45 }), 24), 0, 1.5, 0);
  cuerpo.rotation.x = Math.PI / 2;
  const ojo = at(cyl(0.02, 0.02, 0.012, luz, 16), 0, 1.5, 0.02);
  ojo.rotation.x = Math.PI / 2;
  grupo.add(cuerpo, ojo);
  return { grupo, luz, alto: 1.62, ancho: 0.3 };
}

const CONSTRUCTORES = { puerta, ducha, sensor };

/**
 * Una unidad seleccionable del modelo: `group` para la planta, `hit` para
 * el rayo de selección (userData {kind:'objeto', id}), `anchor` para la
 * etiqueta al pasar por encima y `apply(datos)` con el contrato de
 * datos-en-su-sitio (o null sin dato).
 */
export class ObjetoUnit {
  constructor(cfg) {
    this.cfg = cfg;
    const piezas = CONSTRUCTORES[cfg.type]();
    this.piezas = piezas;
    this.group = new THREE.Group();
    this.group.position.set(cfg.pos[0], 0, cfg.pos[1]);
    this.group.rotation.y = THREE.MathUtils.degToRad(cfg.rot || 0);
    this.group.add(piezas.grupo);
    shadows(piezas.grupo);
    // Zona de toque generosa e invisible, como las demás unidades.
    const alto = piezas.alto;
    this.hit = new THREE.Mesh(
      new THREE.BoxGeometry(Math.max(piezas.ancho, 0.5), alto, 0.7),
      new THREE.MeshBasicMaterial({ visible: false }));
    this.hit.position.set(0, alto / 2, 0);
    this.hit.userData = { kind: 'objeto', id: cfg.id };
    this.group.add(this.hit);
    this.hoverGoal = 0;
    this.hover = 0;
    this.activo = null; // null = sin dato: ni abierto ni cerrado
    this.giro = 0;      // hoja de la puerta, 0 cerrada en el dibujo
  }

  anchor(out) {
    return out.setFromMatrixPosition(this.group.matrixWorld)
      .add(new THREE.Vector3(0, this.piezas.alto + 0.15, 0));
  }

  /** Estado real informado por su dispositivo; null retira el estado. */
  apply(datos) {
    const activo = typeof datos?.actual?.activo === 'boolean'
      ? datos.actual.activo : null;
    this.activo = activo;
    const { luz, agua } = this.piezas;
    if (agua) agua.visible = activo === true;
    if (luz) {
      // Sin dato, luz apagada: el 3D no afirma un estado que no consta.
      luz.emissive.set(activo == null ? '#000000' : activo ? '#f5a623' : '#2fd85c');
      luz.emissiveIntensity = activo == null ? 0 : 1.4;
      luz.color.set(activo == null ? '#3a3f47' : activo ? '#f5a623' : '#2fd85c');
    }
  }

  /** Animación por fotograma: hoja y realce al pasar por encima. */
  update(dt) {
    let activo = false;
    const giroObjetivo = this.activo === true ? -1.15 : 0;
    if (this.piezas.bisagra && Math.abs(this.giro - giroObjetivo) > 0.001) {
      const paso = Math.sign(giroObjetivo - this.giro) * Math.min(
        Math.abs(giroObjetivo - this.giro), dt * 2.4);
      this.giro += paso;
      this.piezas.bisagra.rotation.y = this.giro;
      activo = true;
    }
    if (Math.abs(this.hover - this.hoverGoal) > 0.01) {
      this.hover += (this.hoverGoal - this.hover) * Math.min(1, dt * 10);
      const s = 1 + this.hover * 0.03;
      this.piezas.grupo.scale.set(s, s, s);
      activo = true;
    }
    return activo;
  }
}
