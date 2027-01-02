// Objetos con datos en su sitio en el modelo 3D: puerta, ventana,
// termómetro, ducha, sensor, altavoz, persiana, lavadora, enchufe y
// regleta del plano
// (`objetos` en config.js), cada uno enlazado a su dispositivo real:
// la identidad de la familia en el objeto, sin importar la marca. El
// objeto se dibuja siempre —es parte de la casa— pero su estado solo
// se mueve con un dato real: la hoja de la puerta o de la ventana gira
// si el contacto dice que está abierta, la pantalla del termómetro se
// ilumina si su medida consta, el agua cae si la ducha consta en uso,
// la luz del sensor se enciende si consta activo, el anillo del
// altavoz se enciende si consta reproduciendo/encendido, las lamas
// suben hasta la posición real declarada de la persiana (o del todo
// si solo consta abierta) y el tambor gira si la lavadora
// consta en marcha. Sin dato (`actual.activo` ausente, ver
// ui/datos-en-su-sitio.js) todo queda en reposo y neutro: no se finge
// ni abierto ni cerrado, ni una medida, ni en uso ni libre, ni
// sonando ni en marcha. En el enchufe y la regleta la luz de estado es
// verde solo si consta encendido (por canal si `datos.canales` trae
// cada canal con true/false/null, en el orden de las tomas); apagado
// consta en gris tenue y sin dato queda apagada, nunca verde fingido.
// Una estimación declarada (`actual.estimado`, p. ej. el estado que
// la app supone de un mando infrarrojo o una posición calculada) se
// mueve igual pero su luz va en ámbar tenue: se ve que es supuesta,
// no informada. La identidad declarada (`datos.identidad`) queda en
// el objeto (`group.name` y `hit.userData.identidad`) para que la
// etiqueta al acercarse nombre el aparato real, sea de la marca que
// sea, sin pintar valores crudos en el modelo.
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

// Ventana con marco, cristal y hoja practicable: la hoja gira sobre
// su bisagra cuando el contacto dice abierta, igual que la puerta.
// `pos` es su pie en el suelo y la ventana cuelga de 0,9 a 2,1 m.
function ventana() {
  const marco = mat(BLANCO, { rough: 0.5 });
  const cristal = new THREE.MeshStandardMaterial({
    color: '#bcd8e8', roughness: 0.08, metalness: 0.1,
    transparent: true, opacity: 0.35,
  });
  const grupo = new THREE.Group();
  grupo.add(
    at(box(0.07, 1.24, 0.09, marco, { r: 0.01 }), -0.53, 0.88, 0),
    at(box(0.07, 1.24, 0.09, marco, { r: 0.01 }), 0.53, 0.88, 0),
    at(box(1.13, 0.07, 0.09, marco, { r: 0.01 }), 0, 2.05, 0),
    at(box(1.2, 0.05, 0.16, marco, { r: 0.01 }), 0, 0.86, 0.02),
    at(box(0.03, 1.14, 0.05, marco, { r: 0.008 }), 0, 0.95, 0),
  );
  const bisagra = new THREE.Group();
  bisagra.position.set(0.015, 0, 0);
  const hojaMarco = mat(BLANCO, { rough: 0.45 });
  bisagra.add(
    at(box(0.46, 1.1, 0.015, cristal, { r: 0 }), 0.25, 0.98, 0),
    at(box(0.5, 0.05, 0.05, hojaMarco, { r: 0.008 }), 0.25, 2.03, 0),
    at(box(0.5, 0.05, 0.05, hojaMarco, { r: 0.008 }), 0.25, 0.95, 0),
    at(box(0.05, 1.13, 0.05, hojaMarco, { r: 0.008 }), 0.48, 0.95, 0),
    at(cyl(0.012, 0.012, 0.12, mat(METAL, { rough: 0.3, metal: 0.85 }), 10),
      0.44, 1.45, 0.05),
  );
  // Cristal fijo de la otra mitad.
  grupo.add(at(box(0.46, 1.1, 0.015, cristal, { r: 0 }), -0.27, 0.98, 0));
  grupo.add(bisagra);
  // El contacto magnético, arriba junto al marco, como en la puerta.
  const luz = new THREE.MeshStandardMaterial({
    color: '#3a3f47', roughness: 0.4, emissive: '#000000',
    emissiveIntensity: 0,
  });
  grupo.add(
    at(box(0.14, 0.045, 0.035, mat(BLANCO, { rough: 0.5 }), { r: 0.01 }),
      0.4, 2.0, 0.06),
    at(box(0.028, 0.028, 0.012, luz, { r: 0.006 }), 0.4, 2.01, 0.082),
  );
  return { grupo, bisagra, luz, alto: 2.16, ancho: 1.2 };
}

// Termómetro de pared: pastilla con pantalla. La pantalla solo se
// ilumina cuando la medida real consta (`actual.texto`); el número
// vive en su hoja y su tarjeta, no se finge un dígito en el 3D.
function termometro() {
  const grupo = new THREE.Group();
  const pantalla = new THREE.MeshStandardMaterial({
    color: '#22262d', roughness: 0.35, emissive: '#000000',
    emissiveIntensity: 0,
  });
  grupo.add(
    at(box(0.16, 0.22, 0.035, mat(BLANCO, { rough: 0.45 }), { r: 0.03 }),
      0, 1.42, 0),
    at(box(0.12, 0.14, 0.012, pantalla, { r: 0.015 }), 0, 1.48, 0.02),
    at(box(0.07, 0.018, 0.012, mat('#c9cdd4', { rough: 0.5 }), { r: 0.006 }),
      0, 1.44, 0.02),
  );
  return { grupo, pantalla, alto: 1.7, ancho: 0.35 };
}

// Altavoz de estantería: caja con woofer, tweeter y anillo de estado.
// El anillo solo se enciende si el dispositivo dice que está activo
// (reproduciendo/encendido); sin dato queda apagado y neutro.
function altavoz() {
  const grupo = new THREE.Group();
  const caja = mat('#2c2f36', { rough: 0.55 });
  const cono = mat('#17191d', { rough: 0.7 });
  grupo.add(
    at(box(0.24, 0.42, 0.24, caja, { r: 0.02 }), 0, 0.45, 0),
    at(box(0.05, 0.45, 0.05, mat(METAL, { rough: 0.35, metal: 0.8 }), { r: 0.01 }), 0, 0, 0),
    at(cyl(0.14, 0.16, 0.03, mat('#3a3f47', { rough: 0.5 }), 24), 0, 0, 0),
  );
  const woofer = at(cyl(0.085, 0.085, 0.02, cono, 28), 0, 0.56, 0.12);
  woofer.rotation.x = Math.PI / 2;
  const centro = at(cyl(0.035, 0.035, 0.03, mat('#4a505c', { rough: 0.4 }), 20), 0, 0.56, 0.12);
  centro.rotation.x = Math.PI / 2;
  const tweeter = at(cyl(0.032, 0.032, 0.02, cono, 20), 0, 0.78, 0.12);
  tweeter.rotation.x = Math.PI / 2;
  const luz = new THREE.MeshStandardMaterial({
    color: '#3a3f47', roughness: 0.4, emissive: '#000000', emissiveIntensity: 0,
  });
  const anillo = new THREE.Mesh(new THREE.TorusGeometry(0.095, 0.008, 10, 36), luz);
  anillo.position.set(0, 0.645, 0.125);
  grupo.add(woofer, centro, tweeter, anillo);
  return { grupo, luz, alto: 0.95, ancho: 0.4 };
}

// Persiana de ventana: marco, cajón y lamas que suben si el dato dice
// abierta. Sin dato las lamas quedan bajadas en el dibujo y sin luz de
// estado, como la hoja de la puerta en reposo: no se afirma cerrada.
function persiana() {
  const grupo = new THREE.Group();
  const marco = mat(BLANCO, { rough: 0.5 });
  const lamaMat = mat('#d8d3c8', { rough: 0.6 });
  grupo.add(
    at(box(0.06, 1.7, 0.08, marco, { r: 0.01 }), -0.53, 0.55, 0),
    at(box(0.06, 1.7, 0.08, marco, { r: 0.01 }), 0.53, 0.55, 0),
    at(box(1.12, 0.06, 0.08, marco, { r: 0.01 }), 0, 2.25, 0),
    at(box(1.12, 0.05, 0.1, marco, { r: 0.01 }), 0, 0.5, 0),
    // Cristal tras las lamas: se ve la luz cuando suben.
    at(box(1.0, 1.68, 0.015, new THREE.MeshStandardMaterial({
      color: '#bcd8e8', roughness: 0.08, metalness: 0.1,
      transparent: true, opacity: 0.28,
    }), { r: 0 }), 0, 0.56, -0.03),
    at(box(1.04, 0.12, 0.1, mat('#c9c2b4', { rough: 0.55 }), { r: 0.02 }), 0, 2.13, 0.02),
  );
  const lamas = new THREE.Group();
  for (let i = 0; i < 11; i++) {
    lamas.add(at(box(1.0, 0.11, 0.015, lamaMat, { r: 0.005 }),
      0, 0.62 + i * 0.135, 0.02));
  }
  grupo.add(lamas);
  // Luz de estado en el cajón, como el contacto de la puerta: ámbar
  // abierta que consta, verde cerrada que consta, ámbar tenue si es
  // estimación y apagada sin dato.
  const luz = new THREE.MeshStandardMaterial({
    color: '#3a3f47', roughness: 0.4, emissive: '#000000',
    emissiveIntensity: 0,
  });
  grupo.add(at(box(0.05, 0.025, 0.012, luz, { r: 0.006 }), 0.42, 2.19, 0.08));
  return { grupo, lamas, luz, alto: 2.35, ancho: 1.15 };
}

// Lavadora de carga frontal: mueble, puerta con cristal, tambor que
// gira solo si consta en marcha y luz de estado con el mismo contrato
// que el sensor (sin dato, apagada).
function lavadora() {
  const grupo = new THREE.Group();
  const cuerpo = mat(BLANCO, { rough: 0.35 });
  grupo.add(
    at(box(0.62, 0.86, 0.58, cuerpo, { r: 0.03 }), 0, 0, 0),
    at(box(0.62, 0.1, 0.02, mat('#d9d7d2', { rough: 0.4 }), { r: 0.01 }), 0, 0.76, 0.29),
    at(cyl(0.035, 0.035, 0.03, mat(METAL, { rough: 0.3, metal: 0.85 }), 20), -0.2, 0.78, 0.3),
  );
  const luz = new THREE.MeshStandardMaterial({
    color: '#3a3f47', roughness: 0.4, emissive: '#000000', emissiveIntensity: 0,
  });
  grupo.add(at(box(0.16, 0.035, 0.012, luz, { r: 0.006 }), 0.14, 0.795, 0.305));
  const aro = new THREE.Mesh(
    new THREE.TorusGeometry(0.21, 0.028, 12, 40),
    mat('#3a3f47', { rough: 0.35, metal: 0.6 }));
  aro.position.set(0, 0.46, 0.29);
  const cristal = at(cyl(0.2, 0.2, 0.02, new THREE.MeshStandardMaterial({
    color: '#8fb6c9', roughness: 0.1, metalness: 0.1,
    transparent: true, opacity: 0.45,
  }), 32), 0, 0.36, 0.28);
  cristal.rotation.x = Math.PI / 2;
  // Tambor tras el cristal: tres palas que giran en marcha.
  const tambor = new THREE.Group();
  tambor.position.set(0, 0.46, 0.24);
  const palaMat = mat('#9fb4c0', { rough: 0.45, metal: 0.5 });
  for (let i = 0; i < 3; i++) {
    const pala = at(box(0.05, 0.3, 0.02, palaMat, { r: 0.01 }), 0, -0.05, 0);
    const brazo = new THREE.Group();
    brazo.rotation.z = (i / 3) * Math.PI * 2;
    brazo.add(pala);
    tambor.add(brazo);
  }
  grupo.add(aro, cristal, tambor);
  return { grupo, luz, tambor, alto: 0.95, ancho: 0.7 };
}

// Toma de pared europea: placa con su pocillo redondo, dos agujeros y
// la luz de estado arriba. Cuelga a 0,35 m; `pos` es su pie en el suelo.
function toma(x, y, luces) {
  const grupo = new THREE.Group();
  const pocillo = at(cyl(0.032, 0.032, 0.014, mat('#d8d5cf', { rough: 0.45 }), 24), x, y, 0.012);
  pocillo.rotation.x = Math.PI / 2;
  grupo.add(pocillo);
  for (const dx of [-0.011, 0.011]) {
    const agujero = at(cyl(0.004, 0.004, 0.006, mat('#2c2f36', { rough: 0.6 }), 10), x + dx, y, 0.02);
    agujero.rotation.x = Math.PI / 2;
    grupo.add(agujero);
  }
  const luz = new THREE.MeshStandardMaterial({
    color: '#3a3f47', roughness: 0.4, emissive: '#000000', emissiveIntensity: 0,
  });
  luces.push(luz);
  grupo.add(at(box(0.018, 0.008, 0.008, luz, { r: 0.003 }), x, y + 0.045, 0.016));
  return grupo;
}

function enchufe() {
  const grupo = new THREE.Group();
  const luces = [];
  grupo.add(at(box(0.11, 0.11, 0.025, mat(BLANCO, { rough: 0.45 }), { r: 0.018 }), 0, 0.35, 0));
  grupo.add(toma(0, 0.35, luces));
  return { grupo, luces, alto: 0.55, ancho: 0.35 };
}

// Regleta: cuerpo alargado con una toma por canal declarado en el
// plano (`canales`, 2–8; ver config.js), apoyada a ras de suelo contra
// la pared. Cada toma lleva su luz; sin dato por canal solo se mueve
// la primera con el estado general, el resto queda apagado.
function regleta(cfg) {
  const canales = Math.min(8, Math.max(2, Math.round(Number(cfg?.canales)) || 2));
  const ancho = 0.09 * canales + 0.05;
  const grupo = new THREE.Group();
  const luces = [];
  grupo.add(at(box(ancho, 0.07, 0.09, mat(BLANCO, { rough: 0.45 }), { r: 0.02 }), 0, 0.035, 0));
  for (let i = 0; i < canales; i++) {
    const x = -ancho / 2 + 0.07 + i * 0.09;
    grupo.add(toma(x, 0.045, luces));
  }
  return { grupo, luces, alto: 0.35, ancho: Math.max(ancho, 0.4) };
}

const CONSTRUCTORES = { puerta, ventana, termometro, ducha, sensor, altavoz, persiana, lavadora, enchufe, regleta };

/**
 * Una unidad seleccionable del modelo: `group` para la planta, `hit` para
 * el rayo de selección (userData {kind:'objeto', id}), `anchor` para la
 * etiqueta al pasar por encima y `apply(datos)` con el contrato de
 * datos-en-su-sitio (o null sin dato).
 */
export class ObjetoUnit {
  constructor(cfg) {
    this.cfg = cfg;
    const piezas = CONSTRUCTORES[cfg.type](cfg);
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
    this.hit.userData = { kind: 'objeto', id: cfg.id, tipo: cfg.type };
    this.group.name = cfg.name || cfg.id;
    this.group.add(this.hit);
    this.hoverGoal = 0;
    this.hover = 0;
    this.activo = null; // null = sin dato: ni abierto ni cerrado
    this.estimado = false; // el estado es supuesto, no informado
    this.posicion = null;  // persiana: fracción real 0–1 si consta
    this.giro = 0;      // hoja de la puerta, 0 cerrada en el dibujo
    this.subida = 0;    // lamas de la persiana, 0 bajadas en el dibujo
  }

  anchor(out) {
    return out.setFromMatrixPosition(this.group.matrixWorld)
      .add(new THREE.Vector3(0, this.piezas.alto + 0.15, 0));
  }

  /** Estado real informado por su dispositivo; null retira el estado. */
  apply(datos) {
    // Sin conexión el actual es la última lectura: la hoja no
    // gira ni la pantalla se enciende como si constara ahora.
    const sinConexion = datos?.online === false;
    const activo = !sinConexion
      && typeof datos?.actual?.activo === 'boolean'
      ? datos.actual.activo : null;
    this.activo = activo;
    this.estimado = !sinConexion && datos?.actual?.estimado === true;
    // Posición de persiana solo si la cuenta la declara como
    // fracción 0–1 (0 cerrada, 1 abierta); otro número no se
    // convierte a porcentaje supuesto.
    const posicion = datos?.actual?.posicion;
    this.posicion = !sinConexion && typeof posicion === 'number'
      && Number.isFinite(posicion) && posicion >= 0 && posicion <= 1
      ? posicion : null;
    // Identidad en el objeto 3D: nombre/tipo/marca/habitación/casa
    // declarados, limpios; sin declaración se retira la anterior.
    const identidadCruda = datos?.identidad;
    const identidad = {};
    if (identidadCruda && typeof identidadCruda === 'object') {
      for (const clave of ['nombre', 'tipo', 'marca', 'habitacion', 'casa']) {
        const valor = identidadCruda[clave];
        if (typeof valor === 'string' && valor.trim()) {
          identidad[clave] = valor.trim();
        }
      }
    }
    this.identidad = Object.keys(identidad).length ? identidad : null;
    this.hit.userData.identidad = this.identidad;
    if (identidad.nombre) this.group.name = identidad.nombre;
    const { luz, agua, pantalla } = this.piezas;
    if (pantalla) {
      // Pantalla encendida solo si la medida consta; apagada y
      // neutra sin dato, sin número fingido en el modelo.
      const hayMedida = !sinConexion
        && typeof datos?.actual?.texto === 'string'
        && datos.actual.texto.length > 0;
      const colorPantalla = this.estimado ? '#f5a623' : '#7fd4c1';
      pantalla.emissive.set(hayMedida ? colorPantalla : '#000000');
      pantalla.emissiveIntensity = hayMedida
        ? (this.estimado ? 0.3 : 0.55) : 0;
      pantalla.color.set(hayMedida
        ? (this.estimado ? '#4a3a1a' : '#274b45') : '#22262d');
    }
    if (agua) agua.visible = activo === true;
    if (luz) {
      // Sin dato, luz apagada: el 3D no afirma un estado que no
      // consta. En la persiana la posición declarada también es
      // dato (abierta si > 0) aunque no venga el booleano.
      const estadoLuz = activo ?? (this.posicion == null
        ? null : this.posicion > 0);
      if (estadoLuz == null) {
        luz.emissive.set('#000000'); luz.emissiveIntensity = 0;
        luz.color.set('#3a3f47');
      } else if (this.estimado) {
        luz.emissive.set('#f5a623'); luz.emissiveIntensity = 0.45;
        luz.color.set('#f5a623');
      } else {
        const color = estadoLuz ? '#f5a623' : '#2fd85c';
        luz.emissive.set(color); luz.emissiveIntensity = 1.4;
        luz.color.set(color);
      }
    }
    if (this.piezas.luces) {
      // Enchufe/regleta: verde solo encendido que consta, gris
      // tenue apagado que consta y apagada sin dato. Por canal
      // solo si `datos.canales` los trae todos en orden; si no,
      // el estado general mueve solo la primera toma y no se
      // reparte a canales que no constan.
      const porCanal = Array.isArray(datos?.canales)
        && datos.canales.length === this.piezas.luces.length
        ? datos.canales : null;
      // Canales declarados que no casan con las tomas dibujadas:
      // no se reparte el estado general a la primera toma, que
      // podría ser otro canal; quedan sin dato hasta que el
      // plano declare las tomas que la cuenta informa.
      const canalesNoCasan = Array.isArray(datos?.canales)
        && datos.canales.length > 0 && !porCanal;
      this.piezas.luces.forEach((luzCanal, i) => {
        const estado = porCanal
          ? (typeof porCanal[i] === 'boolean' ? porCanal[i] : null)
          : canalesNoCasan ? null
            : (i === 0 ? activo : null);
        luzCanal.emissive.set(estado === true ? '#62f0a2' : '#000000');
        luzCanal.emissiveIntensity = estado === true ? 1.4 : 0;
        luzCanal.color.set(estado === true ? '#62f0a2'
          : estado === false ? '#6b7280' : '#3a3f47');
      });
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
    const subidaObjetivo = this.posicion ?? (this.activo === true ? 1 : 0);
    if (this.piezas.lamas && Math.abs(this.subida - subidaObjetivo) > 0.001) {
      const paso = Math.sign(subidaObjetivo - this.subida) * Math.min(
        Math.abs(subidaObjetivo - this.subida), dt * 1.6);
      this.subida += paso;
      // Las lamas se recogen hacia el cajón y se aclaran al subir.
      this.piezas.lamas.position.y = this.subida * 1.32;
      this.piezas.lamas.scale.y = 1 - this.subida * 0.88;
      activo = true;
    }
    if (this.piezas.tambor && this.activo === true) {
      // Solo gira con dato de en marcha; sin dato, quieto.
      this.piezas.tambor.rotation.z -= dt * 2.2;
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
