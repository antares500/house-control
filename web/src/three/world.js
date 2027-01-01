// El escenario 3D: dibujante, equipo de cámara, selección y el bucle de animación por fotograma.
import * as THREE from 'three';
import { EffectComposer } from 'three/addons/postprocessing/EffectComposer.js';
import { RenderPass } from 'three/addons/postprocessing/RenderPass.js';
import { UnrealBloomPass } from 'three/addons/postprocessing/UnrealBloomPass.js';
import { OutputPass } from 'three/addons/postprocessing/OutputPass.js';
import { buildHouse } from './house.js';
import { buildFurniture } from './furniture.js';
import { LightUnit } from './lights.js';
import { ACUnit } from './ac.js';
import { BoilerUnit } from './boiler.js';
import { CameraUnit, verticalFov } from './camera.js';
import { festiveUnit } from './festive.js';
import { createChristmas } from './christmas.js';
import { createFestividad } from './festividades.js';
import { createLucesCalle } from './luces-calle.js';
import { VacuumUnit } from './vacuum.js';
import { TVUnit } from './tv.js';
import { ObjetoUnit } from './objetos.js';
import { temaInterfaz, estiloCasa } from '../temas.js';

export const STAGE_BG = '#0a0e1a';

// Fondo del escenario según tema y estilo: claro y arcilla piden un
// fondo luminoso para que la maqueta blanca se lea; sepia, cálido.
export function fondoEscenario() {
  // Original cálido: fondo marfil tostado de captura isométrica.
  if (estiloCasa() === 'original') return temaInterfaz() === 'claro' ? '#f3e2c7' : '#2b2118';
  if (estiloCasa() === 'arcilla') return temaInterfaz() === 'claro' ? '#e8ecf2' : '#232936';
  if (temaInterfaz() === 'claro') return '#dfe6f0';
  if (estiloCasa() === 'contraste') return '#f0dcbc'; // marfil tostado: maqueta iluminada, no silueta
  if (temaInterfaz() === 'sepia') return '#3a2a16';
  return STAGE_BG;
}

const rad = THREE.MathUtils.degToRad;
const clamp = THREE.MathUtils.clamp;
const EL_MIN = 6;          // casi a ras del suelo
const EL_MAX = 89;         // directamente hacia abajo, antes de donde "arriba" deja de significar algo
const ZOOM_MIN = 0.3;      // lo más cerca
const ZOOM_MAX = 1.2;
const PAN_MARGIN = 1;      // metros que el centro de la vista puede pasar del borde del suelo
const PAN_TILT_MIN = 0.35; // mantiene sensato un arrastre de dos dedos al mirar casi a lo largo del suelo

export function createWorld(canvas, config, store, { onHover, onPick, onLevel = () => {}, onView = () => {}, level: firstLevel, background = fondoEscenario() }) {
  const renderer = new THREE.WebGLRenderer({ canvas, antialias: false, alpha: false, powerPreference: 'high-performance' });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
  renderer.toneMapping = THREE.ACESFilmicToneMapping;
  renderer.toneMappingExposure = 1.05;
  renderer.shadowMap.enabled = true;
  renderer.shadowMap.type = THREE.PCFShadowMap;
  renderer.shadowMap.autoUpdate = false; // el modelo es estático: los mapas de sombras se dibujan una vez

  const scene = new THREE.Scene();
  scene.background = new THREE.Color(background);

  const camera = new THREE.PerspectiveCamera(24, 1, 0.5, 120);

  const { minX, minZ, maxX, maxZ } = config.bounds;
  const center = new THREE.Vector3((minX + maxX) / 2, 0, (minZ + maxZ) / 2);
  const span = Math.max(maxX - minX, maxZ - minZ);
  // Una casa de varias plantas muestra una cada vez, con las plantas bajo ella: `level` es esa.
  const levelById = new Map(config.levels.map((l) => [l.id, l]));
  let level = levelById.get(firstLevel) || config.levels[0];

  const baseAz = config.camera.azimuth;
  const baseEl = config.camera.elevation;

  /* ---------- contenido ---------- */

  let shadowFrames = 3; // los mapas de sombras se dibujan otra vez durante estos fotogramas
  let wallsMoved = false; // los mapas de sombras de las lámparas están desactualizados
  const floors = new Map(); // id de planta -> { group, house }
  for (const l of config.levels) {
    const group = new THREE.Group();
    group.position.y = l.elevation;
    const house = buildHouse(config, l);
    group.add(house.group, buildFurniture(config.furniture.filter((f) => f.level === l.id)));
    scene.add(group);
    floors.set(l.id, { group, house });
  }

  const lights = new Map();
  // Las sombras de una lámpara solo cambian cuando lo hacen las paredes, y son las costosas: seis caras por
  // lámpara. Se dibujan bajo petición; las de la luna, cada vez que se dibuja cualquier mapa de sombras.
  const lampShadows = [];
  for (const cfg of config.lights) {
    const H = levelById.get(cfg.level).wallHeight;
    const unit = cfg.festive ? festiveUnit(cfg, H) : new LightUnit(cfg, H);
    lights.set(cfg.id, unit);
    floors.get(cfg.level).group.add(unit.group);
    for (const l of unit.lights) {
      if (l.userData.canShadow) { l.shadow.autoUpdate = false; lampShadows.push(l.shadow); }
    }
  }

  // Cada lámpara que proyecta sombra cuesta al shader un muestreador de textura, y WebGL limita cuántos
  // puede usar un programa (16 en las GPU de Apple — y la luz de la luna ocupa uno también). Pasado
  // el límite el programa ya no enlaza, three.js registra `useProgram: program not valid` en
  // cada dibujo y todo el escenario se dibuja negro. Los planos de demostración incluidos tienen 11 lámparas, así que
  // esto solo aparece en un plano real. Da las plazas de sombra a las lámparas más importantes
  // y deja que el resto ilumine la habitación sin proyectar.
  const SHADOW_PRIORITY = { ceiling: 0, pendant: 1, floor: 2, spots: 3, table: 4, strip: 9 };
  const canShadow = (unit) => unit.lights.some((l) => l.userData.canShadow);
  const shadowCap = Math.max(1, Math.min(8, renderer.capabilities.maxTextures - 6));
  // Solo la planta en muestra ilumina sus habitaciones, así que las plazas van a sus lámparas.
  function assignShadows() {
    const ranked = [...lights.values()].filter((u) => u.cfg.level === level.id).sort((a, b) =>
      (SHADOW_PRIORITY[a.cfg.type] ?? 9) - (SHADOW_PRIORITY[b.cfg.type] ?? 9));
    // Primero una lámpara por habitación, para que cada habitación mantenga algo de profundidad, y luego rellena hasta el límite.
    const shadowOrder = [];
    const seenRooms = new Set();
    for (const unit of ranked) {
      if (shadowOrder.length >= shadowCap) break;
      if (canShadow(unit) && !seenRooms.has(unit.cfg.room)) { shadowOrder.push(unit); seenRooms.add(unit.cfg.room); }
    }
    for (const unit of ranked) {
      if (shadowOrder.length >= shadowCap) break;
      if (canShadow(unit) && !shadowOrder.includes(unit)) shadowOrder.push(unit);
    }
    for (const unit of lights.values()) {
      const keep = shadowOrder.includes(unit);
      for (const l of unit.lights) if (l.userData.canShadow) l.castShadow = keep;
    }
  }

  const acs = new Map();
  for (const cfg of config.acs) {
    const unit = new ACUnit(cfg);
    acs.set(cfg.id, unit);
    floors.get(cfg.level).group.add(unit.group);
  }
  const boilers = new Map();
  for (const cfg of config.boilers || []) {
    const unit = new BoilerUnit(cfg);
    boilers.set(cfg.id, unit);
    floors.get(cfg.level).group.add(unit.group);
  }
  const cameras = new Map();
  for (const cfg of config.cameras || []) {
    const unit = new CameraUnit(cfg);
    cameras.set(cfg.id, unit);
    floors.get(cfg.level).group.add(unit.group);
  }
  const vacuums = new Map();
  for (const cfg of config.vacuums || []) {
    const unit = new VacuumUnit(cfg, config, { onReturnTime: (seconds) => store.setReturnTime?.(cfg.id, seconds) });
    vacuums.set(cfg.id, unit);
    floors.get(cfg.level).group.add(unit.group);
  }
  const tvs = new Map();
  for (const cfg of config.tvs || []) {
    const unit = new TVUnit(cfg);
    tvs.set(cfg.id, unit);
    floors.get(cfg.level).group.add(unit.group);
  }
  // Puertas, duchas y sensores enlazados a su dispositivo: al acercarse
  // (foco) o seleccionarlos se ven su actual y su histórico en la hoja.
  const objetos = new Map();
  for (const cfg of config.objetos || []) {
    const unit = new ObjetoUnit(cfg);
    objetos.set(cfg.id, unit);
    floors.get(cfg.level).group.add(unit.group);
  }
  // Lo que se muestra a un aspirador: su estado, y si es uno real (cuya limpieza nunca termina aquí).
  const vacuumState = (id) => ({ ...store.state.vacuums[id], real: !store.isDemoVacuum(id) });
  let hitTargets = [];
  // Modo Navidad alrededor de la casa: se crea la primera vez que se enciende.
  let christmas = null;
  // Luces de calle (edificio a edificio y balcones de vecinos) de
  // Navidad, Reyes y Año Nuevo; una instancia por festividad.
  const lucesCalle = new Map();
  function setLucesCalle(id, on) {
    if (on && !lucesCalle.has(id)) {
      lucesCalle.set(id, createLucesCalle(scene, config, id));
    }
    lucesCalle.get(id)?.set(on);
  }
  function setFestive(on) {
    if (on && !christmas) christmas = createChristmas(scene, config, [...floors.values()], { azimuth: () => rig.az });
    setLucesCalle('navidad', on);
    if (!christmas) { wake(4); return; }
    christmas.set(on);
    christmas.setLevel(level);
    wake(4);
  }

  // Los demás modos de ambiente: niebla (combinable) y una festividad cada
  // vez — Reyes, Año Nuevo europeo o chino, Carnaval, San Juan, Orgullo,
  // 8M — que viste la casa y su calle (festividades.js).
  let festividad = null;
  let festividadId = null;
  function setFestividad(id) {
    if (id === festividadId) { festividad?.set(Boolean(id)); return; }
    festividad?.dispose();
    festividad = null;
    festividadId = id || null;
    if (id) {
      festividad = createFestividad(scene, config, id);
      festividad.set(true);
    }
    for (const conLuces of ['reyes', 'anonuevo']) {
      setLucesCalle(conLuces, id === conLuces);
    }
    wake(4);
  }

  // Niebla solo fuera de la casa: bancos bajos a pie de calle, en un
  // anillo que nunca cruza la huella del inmueble, y velo por distancia
  // que empieza pasado el fondo de la casa. Dentro no hay niebla: ni
  // bancos sobre el suelo de las estancias ni interior velado.
  // Entra y sale suave; con «reducir movimiento» no deriva.
  const niebla = { on: false, nivel: 0, bancos: null, materiales: [] };
  function crearBancosNiebla() {
    const grupo = new THREE.Group();
    const calleY = config.building?.baseElevation > 0
      ? -config.building.baseElevation : -0.3;
    const lienzo = document.createElement('canvas');
    lienzo.width = lienzo.height = 128;
    const g = lienzo.getContext('2d');
    const grad = g.createRadialGradient(64, 64, 4, 64, 64, 64);
    grad.addColorStop(0, 'rgba(214,224,240,0.55)');
    grad.addColorStop(0.6, 'rgba(214,224,240,0.22)');
    grad.addColorStop(1, 'rgba(214,224,240,0)');
    g.fillStyle = grad;
    g.fillRect(0, 0, 128, 128);
    const textura = new THREE.CanvasTexture(lienzo);
    // Anillo exterior: el centro de cada banco queda más allá de la
    // semidiagonal de la casa más medio fondo del banco, así ni su
    // borde entra en la huella aunque el grupo gire derivando.
    const radioCasa = Math.hypot(maxX - minX, maxZ - minZ) / 2;
    for (let i = 0; i < 14; i++) {
      const material = new THREE.MeshBasicMaterial({
        map: textura, transparent: true, opacity: 0, depthWrite: false,
        fog: false,
      });
      const fondoBanco = span * 0.4;
      const banco = new THREE.Mesh(
        new THREE.PlaneGeometry(span * (0.7 + (i % 4) * 0.18), fondoBanco),
        material);
      const angulo = (i / 14) * Math.PI * 2 + (i % 3) * 0.21;
      const radio = radioCasa + fondoBanco / 2 + span * (0.12 + (i % 4) * 0.14);
      banco.rotation.x = -Math.PI / 2;
      // Tangente al anillo: el ancho sigue la calle, el fondo apunta
      // fuera; girando el grupo, el banco sigue fuera de la casa.
      banco.rotation.z = -angulo;
      banco.position.set(
        Math.sin(angulo) * radio,
        calleY + 0.3 + (i % 3) * 0.4,
        Math.cos(angulo) * radio);
      banco.renderOrder = 5;
      grupo.add(banco);
      niebla.materiales.push(material);
    }
    grupo.position.set(center.x, 0, center.z);
    grupo.visible = false;
    scene.add(grupo);
    return grupo;
  }
  function setNiebla(on) {
    niebla.on = Boolean(on);
    if (on && !niebla.bancos) niebla.bancos = crearBancosNiebla();
    wake(4);
  }
  function updateModos(dt) {
    let ambient = false;
    if (festividad?.animating) { festividad.update(dt); ambient = true; }
    for (const luces of lucesCalle.values()) {
      if (luces.animating) { luces.update(dt); ambient = true; }
    }
    const goal = niebla.on ? 1 : 0;
    if (niebla.nivel !== goal) {
      niebla.nivel += (goal - niebla.nivel) * (1 - Math.exp(-dt * 1.6));
      if (Math.abs(goal - niebla.nivel) < 0.004) niebla.nivel = goal;
      ambient = true;
    }
    if (niebla.nivel > 0.001) {
      ambient = true;
      // El velo empieza pasado el fondo de la casa (distancia de la
      // cámara al centro más la semidiagonal): el interior, a
      // cualquier distancia de cámara, queda sin niebla y solo se
      // pierden la calle y los vecinos de detrás.
      const radioCasa = Math.hypot(maxX - minX, maxZ - minZ) / 2;
      const cerca = camera.position.distanceTo(center) + radioCasa + span * 0.25;
      const lejos = cerca + span * (2.6 - 1.5 * niebla.nivel);
      const colorNiebla = new THREE.Color(fondoEscenario())
        .lerp(new THREE.Color(0xd6e0f0), 0.45);
      scene.fog = new THREE.Fog(colorNiebla, cerca, Math.max(cerca + 4, lejos));
      if (niebla.bancos) {
        niebla.bancos.visible = true;
        niebla.bancos.rotation.y += dt * 0.008;
        niebla.materiales.forEach((material, i) => {
          material.opacity = niebla.nivel * (0.16 + (i % 4) * 0.045);
        });
      }
    } else {
      scene.fog = null;
      if (niebla.bancos) niebla.bancos.visible = false;
    }
    return ambient;
  }

  // Las plantas sobre la que se muestra se retiran; las de bajo ella se quedan, sin iluminar, como su base.
  function showLevel() {
    for (const [id, { group }] of floors) group.visible = levelById.get(id).elevation <= level.elevation;
    for (const unit of [...lights.values(), ...acs.values(), ...boilers.values(), ...cameras.values(), ...vacuums.values(), ...tvs.values(), ...objetos.values()]) unit.group.visible = unit.cfg.level === level.id;
    hitTargets = [
      ...[...tvs.values()].filter((u) => u.group.visible).map((u) => u.hit),
      ...[...vacuums.values()].filter((u) => u.group.visible).map((u) => u.hit),
      ...[...lights.values()].filter((u) => u.group.visible).map((u) => u.hit),
      ...[...acs.values()].filter((u) => u.group.visible).map((u) => u.hit),
      ...[...boilers.values()].filter((u) => u.group.visible).map((u) => u.hit),
      ...[...cameras.values()].filter((u) => u.group.visible).map((u) => u.hit),
      ...[...objetos.values()].filter((u) => u.group.visible).map((u) => u.hit),
      ...floors.get(level.id).house.floors,
    ];
    assignShadows();
    moon.target.position.set(center.x, level.elevation, center.z);
    christmas?.setLevel(level);
    shadowFrames = 3;
  }

  // La luna gira con la cámara, inclinada y desde el lado de quien mira, para que las caras que
  // miramos sigan legibles. Sus sombras se ponen al día cuando la cámara llega a reposo.
  function placeMoon(az) {
    const a = rad(baseAz);
    const x = Math.sin(a) * 3.2 + 1.5;
    const z = Math.cos(a) * 3.2 - 1.5;
    const turn = rad(az - baseAz);
    const c = Math.cos(turn);
    const s = Math.sin(turn);
    moon.position.set(center.x + x * c + z * s, level.elevation + 10, center.z + z * c - x * s);
  }

  // Ambiente nocturno: suficiente para leer el modelo con todas las lámparas apagadas.
  const luminoso = temaInterfaz() === 'claro' || estiloCasa() === 'arcilla' || estiloCasa() === 'contraste' || estiloCasa() === 'original';
  scene.add(new THREE.HemisphereLight(luminoso ? 0xffffff : 0x8ea6ff,
    luminoso ? 0xcfd6e2 : 0x0b0e17, luminoso ? 0.95 : 0.42));
  const moon = new THREE.DirectionalLight(luminoso ? 0xfff2df : 0xa9c0ff, luminoso ? 1.1 : 0.6);
  moon.castShadow = true;
  moon.shadow.mapSize.set(2048, 2048);
  const sc = moon.shadow.camera;
  sc.left = sc.bottom = -span * 0.85;
  sc.right = sc.top = span * 0.85;
  sc.near = 1;
  sc.far = 30;
  showLevel();
  moon.shadow.bias = -0.0008;
  moon.shadow.normalBias = 0.04;
  moon.shadow.radius = 4;
  scene.add(moon, moon.target);
  const hemi = scene.children.find((o) => o.isHemisphereLight);
  window.addEventListener('hc-apariencia', () => {
    scene.background = new THREE.Color(fondoEscenario());
    const luz = temaInterfaz() === 'claro' || estiloCasa() === 'arcilla' || estiloCasa() === 'contraste' || estiloCasa() === 'original';
    if (hemi) {
      hemi.intensity = estiloCasa() === 'contraste' || estiloCasa() === 'original' ? 1.05 : luz ? 0.95 : 0.42;
      hemi.color.set(luz ? 0xfff4e0 : 0x8ea6ff);
      hemi.groundColor.set(luz ? 0xe2cda8 : 0x0b0e17);
    }
    moon.intensity = estiloCasa() === 'contraste' || estiloCasa() === 'original' ? 1.2 : luz ? 1.1 : 0.6;
    moon.color.set(luz ? 0xfff2df : 0xa9c0ff);
  });

  /* ---------- posprocesado ---------- */

  const target = new THREE.WebGLRenderTarget(4, 4, { type: THREE.HalfFloatType, samples: 4 });
  const composer = new EffectComposer(renderer, target);
  composer.addPass(new RenderPass(scene, camera));
  const bloom = new UnrealBloomPass(new THREE.Vector2(4, 4), 0.34, 0.5, 1.0);
  composer.addPass(bloom);
  composer.addPass(new OutputPass());

  /* ---------- equipo de cámara ---------- */

  const rig = {
    az: baseAz, el: baseEl, dist: 30, target: center.clone(),
    goal: { az: baseAz, el: baseEl, dist: 30, target: center.clone() },
    zoom: 1, focus: null,
    pan: new THREE.Vector3(), // el centro de la vista, movido de lo que encuadra
    framed: center.clone(),   // el centro de lo que encuadra
  };
  // Dónde ha puesto la persona la cámara: una habitación se encuadra desde este ángulo, y salir de una habitación
  // o un dispositivo vuelve a esta vista entera.
  const home = { az: baseAz, el: baseEl, zoom: 1, pan: new THREE.Vector3() };
  // La misma dirección que `az`, los menos grados desde `from`, para que una vuelta entera no se desenrolle.
  const nearestAz = (az, from) => from + ((((az - from) % 360) + 540) % 360) - 180;
  let width = 1;
  let height = 1;
  let topInset = 0;    // píxeles arriba tapados por la cabecera
  let bottomInset = 0; // píxeles abajo tapados por el panel

  const v = new THREE.Vector3();
  const right = new THREE.Vector3();
  const up = new THREE.Vector3();
  const fwd = new THREE.Vector3();

  function basis(az, el) {
    const a = rad(az);
    const e = rad(el);
    fwd.set(-Math.sin(a) * Math.cos(e), -Math.sin(e), -Math.cos(a) * Math.cos(e));
    right.set(Math.cos(a), 0, -Math.sin(a));
    up.crossVectors(right, fwd);
  }

  // Menor distancia a la que `box` cabe en la parte usable de la ventana gráfica.
  function fitDistance(box, az, el, fill) {
    basis(az, el);
    const c = box.getCenter(new THREE.Vector3());
    const usableH = Math.max(0.3, (height - topInset - bottomInset) / height);
    const tanV = Math.tan(rad(camera.fov / 2)) * fill * usableH;
    const tanH = Math.tan(rad(camera.fov / 2)) * camera.aspect * fill;
    let dist = 0;
    for (let i = 0; i < 8; i++) {
      v.set(i & 1 ? box.max.x : box.min.x, i & 2 ? box.max.y : box.min.y, i & 4 ? box.max.z : box.min.z).sub(c);
      const depth = v.dot(fwd);
      dist = Math.max(dist, Math.abs(v.dot(right)) / tanH - depth, Math.abs(v.dot(up)) / tanV - depth);
    }
    return { dist, center: c };
  }

  function frameGoal() {
    const f = rig.focus;
    let box;
    let fill = 0.96;
    const y = level.elevation;
    const H = level.wallHeight;
    if (f?.kind === 'room') {
      const r = config.rooms.find((x) => x.id === f.id);
      box = new THREE.Box3(new THREE.Vector3(r.x, y, r.z), new THREE.Vector3(r.x + r.w, y + H * 0.75, r.z + r.d));
      fill = 0.84;
    } else if (f?.kind === 'camera') {
      // La cámara y la parte de su habitación que mira.
      const unit = cameras.get(f.id);
      const p = unit.group.getWorldPosition(new THREE.Vector3());
      const out = new THREE.Vector3(0, 0, 1).applyQuaternion(unit.group.quaternion);
      box = new THREE.Box3().setFromCenterAndSize(
        new THREE.Vector3(p.x + out.x * 1.5, y + 1.1, p.z + out.z * 1.5), new THREE.Vector3(3.8, 2.6, 3.8));
      fill = 0.9;
    } else if (f?.kind === 'tv') {
      // La pantalla y el lado del sofá de la habitación frente a ella.
      const unit = tvs.get(f.id);
      const p = unit.focusPoint(new THREE.Vector3());
      const out = new THREE.Vector3(0, 0, 1).applyQuaternion(unit.group.quaternion);
      const w = unit.cfg.width;
      box = new THREE.Box3().setFromCenterAndSize(
        new THREE.Vector3(p.x + out.x * 0.9, p.y - 0.2, p.z + out.z * 0.9), new THREE.Vector3(w + 1.6, w * 0.8 + 0.6, w + 1.6));
      fill = 0.9;
    } else if (f?.kind === 'vacuum') {
      // La habitación en la que está el robot, o la de su base.
      const unit = vacuums.get(f.id);
      const id = unit.roomOf(unit.where) || unit.cfg.room;
      const r = config.rooms.find((x) => x.id === id);
      box = new THREE.Box3(new THREE.Vector3(r.x, y, r.z), new THREE.Vector3(r.x + r.w, y + H * 0.5, r.z + r.d));
      fill = 0.84;
    } else if (f?.kind === 'light') {
      // Un árbol o una guirnalda, y un poco de la habitación a su alrededor.
      const unit = lights.get(f.id);
      const p = unit.group.getWorldPosition(new THREE.Vector3());
      const tree = unit.cfg.festive?.kind === 'tree';
      const size = tree ? Math.max(1.6, unit.cfg.festive.width + 1) : Math.max(2.2, (unit.cfg.festive?.length ?? 1) + 0.8);
      const out = new THREE.Vector3(0, 0, 1).applyQuaternion(unit.group.quaternion);
      const c = tree ? p.clone() : p.clone().addScaledVector(out, 0.9);
      const h = tree ? unit.cfg.festive.height + 0.2 : H;
      box = new THREE.Box3().setFromCenterAndSize(new THREE.Vector3(c.x, y + h / 2, c.z), new THREE.Vector3(size, h, size));
      fill = 0.86;
    } else if (f?.kind === 'boiler') {
      // La caldera y un poco de la habitación frente a ella, como un aire.
      const unit = boilers.get(f.id);
      const p = unit.group.getWorldPosition(new THREE.Vector3());
      const out = new THREE.Vector3(0, 0, 1).applyQuaternion(unit.group.quaternion);
      box = new THREE.Box3().setFromCenterAndSize(
        new THREE.Vector3(p.x + out.x * 1.1, y + 1.1, p.z + out.z * 1.1), new THREE.Vector3(3.2, 2.4, 3.2));
      fill = 0.92;
    } else if (f?.kind === 'ac') {
      const unit = acs.get(f.id);
      const p = unit.group.getWorldPosition(new THREE.Vector3());
      const out = new THREE.Vector3(0, 0, 1).applyQuaternion(unit.group.quaternion);
      box = new THREE.Box3().setFromCenterAndSize(
        new THREE.Vector3(p.x + out.x * 1.3, y + 1.25, p.z + out.z * 1.3), new THREE.Vector3(3.6, 2.6, 3.6));
      fill = 0.92;
    } else if (f?.kind === 'objeto') {
      // El objeto y un poco de su habitación frente a él, como una caldera.
      const unit = objetos.get(f.id);
      const p = unit.group.getWorldPosition(new THREE.Vector3());
      const out = new THREE.Vector3(0, 0, 1).applyQuaternion(unit.group.quaternion);
      box = new THREE.Box3().setFromCenterAndSize(
        new THREE.Vector3(p.x + out.x * 0.9, y + 1.05, p.z + out.z * 0.9), new THREE.Vector3(2.8, 2.4, 2.8));
      fill = 0.9;
    } else {
      const b = level.bounds;
      // En planta alta se encuadra también un tramo del edificio bajo la vivienda, para que
      // se lea la altura sin que la vivienda se haga pequeña: planta y media, no toda la calle.
      const below = level.elevation === 0
        ? Math.min(config.building?.baseElevation || 0, (config.building?.floorHeight || 2.9) * 1.5)
        : 0;
      box = new THREE.Box3(new THREE.Vector3(b.minX, y - below, b.minZ), new THREE.Vector3(b.maxX, y + H * 0.8, b.maxZ));
    }
    const { dist, center: c } = fitDistance(box, rig.goal.az, rig.goal.el, fill);
    rig.goal.dist = dist * rig.zoom;
    rig.framed.copy(c);
    const b = level.bounds;
    rig.goal.target.copy(c).add(rig.pan);
    rig.goal.target.x = clamp(rig.goal.target.x, b.minX - PAN_MARGIN, b.maxX + PAN_MARGIN);
    rig.goal.target.z = clamp(rig.goal.target.z, b.minZ - PAN_MARGIN, b.maxZ + PAN_MARGIN);
    rig.pan.subVectors(rig.goal.target, c);
  }

  // Dónde en el suelo está un punto a `px, py` píxeles del centro de la vista, respecto a ese centro.
  function floorOffset(px, py, dist) {
    const a = rad(rig.goal.az);
    const scale = (2 * dist * Math.tan(rad(camera.fov / 2))) / height;
    const away = (-py * scale) / Math.max(PAN_TILT_MIN, Math.sin(rad(rig.goal.el)));
    return {
      x: Math.cos(a) * px * scale - Math.sin(a) * away,
      z: -Math.sin(a) * px * scale - Math.cos(a) * away,
    };
  }

  // Dice a la página si la cámara está en algún sitio del que se la puede hacer volver.
  let viewMoved = false;
  function reportView() {
    const off = Math.abs(nearestAz(rig.goal.az, baseAz) - baseAz) > 1 || Math.abs(rig.goal.el - baseEl) > 1
      || Math.abs(rig.zoom - 1) > 0.01 || rig.pan.lengthSq() > 0.01;
    if (off !== viewMoved) { viewMoved = off; onView(off); }
  }

  // La persona movió la cámara: recuérdalo, para que siga ahí tras una habitación o un dispositivo.
  function userMoved() {
    if (!['ac', 'boiler', 'camera', 'light', 'tv', 'objeto'].includes(rig.focus?.kind)) { home.az = rig.goal.az; home.el = rig.goal.el; }
    if (!rig.focus) { home.zoom = rig.zoom; home.pan.copy(rig.pan); }
    reportView();
  }

  let flyRate = 0; // >0 mientras dura el vuelo de llegada a una casa (intro/flyHome)
  function updateRig(dt, instant = false) {
    // Dos dedos mueven el modelo con ellos, para que se quede bajo ellos; el resto se desliza.
    const held = pinch || magnify || performance.now() < wheelUntil;
    const k = instant ? 1 : 1 - Math.exp(-dt * (held ? 28 : flyRate || 5.5));
    const g = rig.goal;
    const delta = Math.abs(g.az - rig.az) + Math.abs(g.el - rig.el) + Math.abs(g.dist - rig.dist) * 2
      + rig.target.distanceTo(g.target) * 4;
    rig.az += (g.az - rig.az) * k;
    rig.el += (g.el - rig.el) * k;
    rig.dist += (g.dist - rig.dist) * k;
    rig.target.lerp(g.target, k);
    if (flyRate && delta < 0.05) flyRate = 0;
    basis(rig.az, rig.el);
    camera.position.copy(rig.target).addScaledVector(fwd, -rig.dist);
    camera.up.set(0, 1, 0);
    camera.lookAt(rig.target);
    const a = rad(rig.az);
    for (const { house } of floors.values()) house.view(Math.sin(a), Math.cos(a));
    if (instant) hangOnWalls();
    placeMoon(rig.az);
    return delta > 0.002;
  }

  // Las paredes exteriores siguen a la cámara. Las sombras esperan a que pare, para que girar nunca dé tirones.
  function updateWalls(dt) {
    let active = false;
    for (const { house } of floors.values()) {
      const state = house.update(dt);
      if (state) active = true;
      if (state === 'stopped') wallsMoved = true;
    }
    if (active) hangOnWalls();
    return active;
  }

  // Una guirnalda en una pared exterior va con la pared cuando se recorta para la cámara, en vez
  // de colgar en el aire donde estaba la pared.
  const onOuterWalls = [...lights.values()].filter((u) => u.cfg.festive?.kind === 'garland' && u.cfg.mount && !u.cfg.mount.interior);
  function hangOnWalls() {
    for (const unit of onOuterWalls) {
      const [nx, nz] = unit.cfg.mount.out;
      const standing = floors.get(unit.cfg.level).house.standing(nx, nz);
      unit.model.visible = standing;
      for (const l of unit.lights) l.visible = standing;
    }
  }

  /* ---------- sincronización de estado ---------- */

  function syncAll(opts = {}) {
    let i = 0;
    for (const [id, unit] of lights) {
      unit.apply(store.state.lights[id], { ...opts, delay: opts.stagger ? 0.25 + i++ * 0.06 : 0 });
    }
    for (const [id, unit] of acs) unit.apply(store.state.acs[id], opts);
    for (const [id, unit] of boilers) unit.apply(store.state.boilers[id], opts);
    for (const [id, unit] of cameras) unit.apply(store.state.cameras[id], opts);
    for (const [id, unit] of vacuums) unit.apply(vacuumState(id), opts);
    for (const [id, unit] of tvs) unit.apply(store.state.tvs[id], opts);
    for (const [id, unit] of objetos) unit.apply(store.datosEnSuSitio({ kind: 'objeto', id }));
    setFestive(store.state.festive);
    setNiebla(store.state.modos?.niebla === true);
    setFestividad(store.state.modos?.festividad || null);
    wake();
  }

  const unsubscribe = store.on((change) => {
    if (change.type === 'tick' || change.type === 'event') return;
    if (change.type === 'camera') cameras.get(change.id)?.apply(store.state.cameras[change.id]);
    else if (change.type === 'tv') {
      const unit = tvs.get(change.id);
      unit?.apply(store.state.tvs[change.id]);
      if (change.key) unit?.pulse();
    }
    else if (change.type === 'vacuum') {
      const unit = vacuums.get(change.id);
      if (change.locate) unit?.locate(); else unit?.apply(vacuumState(change.id));
    }
    else if (change.type === 'light') lights.get(change.id).apply(store.state.lights[change.id]);
    else if (change.type === 'ac') acs.get(change.id).apply(store.state.acs[change.id]);
    else if (change.type === 'boiler') boilers.get(change.id)?.apply(store.state.boilers[change.id]);
    else syncAll();
    wake();
  });

  /* ---------- selección ---------- */

  const raycaster = new THREE.Raycaster();
  const ndc = new THREE.Vector2();
  let hovered = null;
  let drag = null;

  function pick(ev) {
    const r = canvas.getBoundingClientRect();
    ndc.set(((ev.clientX - r.left) / r.width) * 2 - 1, -((ev.clientY - r.top) / r.height) * 2 + 1);
    raycaster.setFromCamera(ndc, camera);
    const hits = raycaster.intersectObjects(hitTargets, false);
    if (!hits.length) return null;
    // Los dispositivos ganan al suelo sobre el que están.
    const device = hits.find((h) => h.object.userData.kind !== 'room');
    return (device || hits[0]).object.userData;
  }

  function unitOf(t) {
    return t?.kind === 'light' ? lights.get(t.id) : t?.kind === 'ac' ? acs.get(t.id) : t?.kind === 'boiler' ? boilers.get(t.id) : t?.kind === 'camera' ? cameras.get(t.id)
      : t?.kind === 'vacuum' ? vacuums.get(t.id) : t?.kind === 'tv' ? tvs.get(t.id)
        : t?.kind === 'objeto' ? objetos.get(t.id) : null;
  }

  function screenAnchor(t) {
    const unit = unitOf(t);
    if (!unit) return null;
    unit.anchor(v).project(camera);
    return { x: (v.x * 0.5 + 0.5) * width, y: (-v.y * 0.5 + 0.5) * height };
  }

  function setHover(t) {
    const same = hovered?.kind === t?.kind && hovered?.id === t?.id;
    if (same) return;
    const prev = unitOf(hovered);
    if (prev) prev.hoverGoal = 0;
    hovered = t && t.kind !== 'room' ? t : null;
    const next = unitOf(hovered);
    if (next) next.hoverGoal = 1;
    canvas.style.cursor = hovered ? 'pointer' : drag?.moved ? 'grabbing' : 'grab';
    onHover(hovered ? { ...hovered, ...screenAnchor(hovered) } : null);
    wake();
  }

  // Dos dedos mueven el modelo y pellizcan para ampliar, manteniendo lo que hay bajo ellos bajo ellos.
  // Un ratón lo mueve igual, con el botón derecho o central o Shift pulsado.
  const fingers = new Map();
  let pinch = null;
  let magnify = null;  // el pellizco de un trackpad
  let wheelMode = null;
  let wheelAt = 0;
  let wheelUntil = 0;
  const pair = () => {
    const [a, b = a] = fingers.values();
    return [a, b];
  };
  const spread = () => {
    const [a, b] = pair();
    return Math.max(1, Math.hypot(a.x - b.x, a.y - b.y));
  };
  // Un punto de la ventana, en píxeles desde el centro de la vista.
  const offCentre = (x, y) => {
    const r = canvas.getBoundingClientRect();
    return { x: x - r.left - width / 2, y: y - r.top - height / 2 - (topInset - bottomInset) / 2 };
  };
  const between = () => {
    const [a, b] = pair();
    return offCentre((a.x + b.x) / 2, (a.y + b.y) / 2);
  };
  // El punto del suelo en un punto desde el centro, y mover la vista para volver a ponerlo ahí.
  const spotAt = (m) => {
    const off = floorOffset(m.x, m.y, rig.goal.dist);
    return { x: rig.goal.target.x + off.x, z: rig.goal.target.z + off.z };
  };
  function holdSpot(spot, m) {
    const off = floorOffset(m.x, m.y, rig.goal.dist);
    rig.pan.set(spot.x - off.x - rig.framed.x, 0, spot.z - off.z - rig.framed.z);
    frameGoal();
    userMoved();
    wake();
  }
  function zoomTo(zoom, spot, m) {
    rig.zoom = clamp(zoom, ZOOM_MIN, ZOOM_MAX);
    frameGoal();
    holdSpot(spot, m);
  }
  function startPinch() {
    pinch = { fingers: Math.min(2, fingers.size), spread: spread(), zoom: rig.zoom, spot: spotAt(between()) };
  }
  const movePinch = () => zoomTo(pinch.zoom * pinch.spread / spread(), pinch.spot, between());

  canvas.addEventListener('pointerdown', (ev) => {
    flyRate = 0; // tocar el modelo corta el vuelo de llegada
    canvas.setPointerCapture(ev.pointerId);
    fingers.set(ev.pointerId, { x: ev.clientX, y: ev.clientY });
    const mouseMoves = ev.pointerType === 'mouse' && (ev.button === 1 || ev.button === 2 || ev.shiftKey);
    if (fingers.size === 2 || mouseMoves) {
      startPinch();
      drag = null;
      setHover(null);
      if (mouseMoves) canvas.style.cursor = 'grabbing';
      return;
    }
    if (fingers.size > 2) return;
    drag = { x: ev.clientX, y: ev.clientY, az: rig.goal.az, el: rig.goal.el, moved: false };
  });
  canvas.addEventListener('pointermove', (ev) => {
    if (fingers.has(ev.pointerId)) fingers.set(ev.pointerId, { x: ev.clientX, y: ev.clientY });
    if (pinch) {
      if (fingers.size >= pinch.fingers) movePinch();
      return;
    }
    if (drag) {
      const dx = ev.clientX - drag.x;
      const dy = ev.clientY - drag.y;
      if (!drag.moved && Math.hypot(dx, dy) > 5) { drag.moved = true; setHover(null); canvas.style.cursor = 'grabbing'; }
      if (drag.moved) {
        rig.goal.az = drag.az - dx * 0.35;
        rig.goal.el = clamp(drag.el + dy * 0.3, EL_MIN, EL_MAX);
        frameGoal();
        userMoved();
        wake();
      }
      return;
    }
    setHover(pick(ev));
  });
  const release = (ev) => {
    fingers.delete(ev.pointerId);
    if (pinch) { // levantar tras un pellizco no selecciona nada
      if (!fingers.size) { pinch = null; canvas.style.cursor = 'grab'; }
      else if (fingers.size >= 2) startPinch();
      return;
    }
    if (!drag) return;
    const wasDrag = drag.moved;
    drag = null;
    canvas.style.cursor = 'grab';
    if (wasDrag) return;
    const t = pick(ev);
    if (!t) { onPick(null); return; }
    if (t.kind === 'light') lights.get(t.id).bump();
    onPick(t);
    wake();
  };
  canvas.addEventListener('pointerup', release);
  canvas.addEventListener('pointercancel', (ev) => {
    fingers.delete(ev.pointerId);
    if (!fingers.size) { pinch = null; canvas.style.cursor = 'grab'; }
    else if (pinch && fingers.size >= 2) startPinch();
    drag = null;
  });
  canvas.addEventListener('contextmenu', (ev) => ev.preventDefault());
  canvas.addEventListener('pointerleave', () => { if (!drag) setHover(null); });
  // Dos dedos en un trackpad mueven el modelo. Una rueda de ratón, que hace clic por muescas enteras,
  // amplía, y también ⌘ / Ctrl con cualquiera de los dos. Una ráfaga de desplazamiento es todo una cosa o la otra.
  canvas.addEventListener('wheel', (ev) => {
    ev.preventDefault();
    const held = ev.ctrlKey || ev.metaKey;
    const notch = ev.deltaMode === 1 || (ev.deltaX === 0 && ev.wheelDeltaY !== 0 && ev.wheelDeltaY % 120 === 0);
    if (ev.timeStamp - wheelAt > 160) wheelMode = notch ? 'zoom' : 'pan';
    wheelAt = ev.timeStamp;
    wheelUntil = performance.now() + 200;
    const unit = ev.deltaMode === 1 ? 16 : 1;
    if (held || wheelMode === 'zoom') {
      const m = offCentre(ev.clientX, ev.clientY);
      zoomTo(rig.zoom * Math.exp(ev.deltaY * unit * (held ? 0.0075 : 0.0015)), spotAt(m), m);
      return;
    }
    const off = floorOffset(ev.deltaX * unit, ev.deltaY * unit, rig.goal.dist);
    rig.pan.x += off.x;
    rig.pan.z += off.z;
    frameGoal();
    userMoved();
    wake();
  }, { passive: false });
  // Un pellizco en un trackpad (los eventos propios de Safari y WKWebView; un pellizco de dedos nunca llega aquí).
  canvas.addEventListener('gesturestart', (ev) => {
    if (fingers.size) return;
    ev.preventDefault();
    const m = offCentre(ev.clientX, ev.clientY);
    magnify = { zoom: rig.zoom, spot: spotAt(m), m };
  });
  canvas.addEventListener('gesturechange', (ev) => {
    if (!magnify) return;
    ev.preventDefault();
    zoomTo(magnify.zoom / ev.scale, magnify.spot, magnify.m);
  });
  canvas.addEventListener('gestureend', () => { magnify = null; });
  canvas.style.cursor = 'grab';

  /* ---------- bucle ---------- */

  let raf = 0;
  let gentle = 0;      // el temporizador de un fotograma dibujado al ritmo más suave (ver frame)
  let last = 0;
  let awake = 0;       // fotogramas aún debidos tras el último cambio
  let running = false;
  let shadowAz = baseAz; // dónde estaba la luna cuando sus sombras se dibujaron por última vez

  function wake(frames = 2) {
    awake = Math.max(awake, frames);
    if (gentle) { clearTimeout(gentle); gentle = 0; }
    if (running && !raf) { last = performance.now(); raf = requestAnimationFrame(frame); }
  }

  function frame(now) {
    raf = 0;
    const dt = Math.min(0.05, (now - last) / 1000);
    last = now;
    let active = updateRig(dt);
    active = updateWalls(dt) || active;
    for (const unit of lights.values()) active = unit.update(dt) || active;
    for (const unit of acs.values()) active = unit.update(dt) || active;
    for (const unit of boilers.values()) if (unit.group.visible) active = unit.update(dt) || active;
    for (const unit of cameras.values()) active = unit.update(dt) || active;
    for (const unit of vacuums.values()) if (unit.group.visible) active = unit.update(dt) || active;
    // Una tele que se reproduce es ambiente, como un árbol que destella; una que aparece o desaparece es un cambio real.
    for (const unit of tvs.values()) if (unit.group.visible) active = (unit.update(dt) && !unit.animating) || active;
    for (const unit of objetos.values()) if (unit.group.visible) active = unit.update(dt) || active;
    // Los árboles que destellan y la nieve que cae mantienen el escenario dibujando, pero a un ritmo más suave que
    // un cambio real: unos 30 fotogramas por segundo, que bastan para las luces y cuestan la mitad.
    let ambient = false;
    for (const unit of lights.values()) if (unit.animating && unit.group.visible) ambient = true;
    if (christmas?.animating) {
      christmas.update(dt);
      ambient = true;
    }
    if (updateModos(dt)) ambient = true;
    for (const unit of boilers.values()) if (unit.animating && unit.group.visible) ambient = true;
    for (const unit of vacuums.values()) if (unit.animating && unit.group.visible) ambient = true;
    for (const unit of tvs.values()) if (unit.animating && unit.group.visible) ambient = true;
    if (shadowFrames > 0 || (!active && (wallsMoved || Math.abs(rig.az - shadowAz) > 1))) {
      if (shadowFrames > 0 || wallsMoved) for (const shadow of lampShadows) shadow.needsUpdate = true;
      renderer.shadowMap.needsUpdate = true;
      shadowFrames = Math.max(0, shadowFrames - 1);
      wallsMoved = false;
      shadowAz = rig.az;
      active = true;
    }
    if (active || awake > 0 || ambient) {
      composer.render(dt);
      awake = Math.max(0, awake - 1);
      if (hovered && active) onHover({ ...hovered, ...screenAnchor(hovered) });
    }
    if (running && (active || awake > 0)) raf = requestAnimationFrame(frame);
    else if (running && ambient) {
      gentle = setTimeout(() => { gentle = 0; if (running && !raf) raf = requestAnimationFrame(frame); }, 1000 / 30 - 16);
    }
  }

  let sized = '';
  function resize() {
    const r = canvas.getBoundingClientRect();
    if (!r.width || !r.height) return;
    width = r.width;
    height = r.height;
    const pr = Math.min(window.devicePixelRatio || 1, 2);
    // Mover el panel inferior solo cambia los márgenes (setInsets), no el lienzo: no se
    // reasignan los destinos de dibujo en cada fotograma del arrastre.
    const key = `${width}x${height}@${pr}`;
    if (key !== sized) {
      sized = key;
      renderer.setPixelRatio(pr);
      renderer.setSize(width, height, false);
      composer.setPixelRatio(pr);
      composer.setSize(width, height);
    }
    camera.aspect = width / height;
    // Centra el modelo entre la cabecera y el panel desplazando la ventana de proyección.
    camera.setViewOffset(width, height, 0, -(topInset - bottomInset) / 2, width, height);
    camera.updateProjectionMatrix();
    frameGoal();
    wake(3);
  }

  /* ---------- lo que ve una cámara de demostración ---------- */

  // Una cámara de demostración filma el propio modelo: la escena se dibuja desde su lente en un pequeño
  // destino fuera de pantalla, con mapeo de tonos como el escenario, y se lee de vuelta para que la página dibuje sobre él.
  const feedCam = new THREE.PerspectiveCamera(50, 16 / 9, 0.05, 40);
  const feedOutput = new OutputPass();
  const feed = { w: 0, h: 0, hdr: null, ldr: null, pixels: null };

  function feedTargets(w, h) {
    if (feed.w === w && feed.h === h) return;
    feed.hdr?.dispose();
    feed.ldr?.dispose();
    feed.w = w;
    feed.h = h;
    feed.hdr = new THREE.WebGLRenderTarget(w, h, { type: THREE.HalfFloatType });
    feed.ldr = new THREE.WebGLRenderTarget(w, h);
    feed.pixels = new Uint8Array(w * h * 4);
  }

  // Dibuja lo que ve la cámara `id` en `out` (RGBA, `w`×`h`, la fila superior primero). Su planta se muestra
  // por el momento, muestre la que muestre el escenario. Devuelve false para una cámara desconocida.
  function renderFeed(id, out, w, h) {
    const unit = cameras.get(id);
    if (!unit) return false;
    feedTargets(w, h);
    unit.lens(feedCam);
    feedCam.aspect = w / h;
    feedCam.fov = verticalFov(unit.cfg.fov, w / h);
    feedCam.updateProjectionMatrix();
    const camLevel = levelById.get(unit.cfg.level);
    const shown = new Map();
    const show = (obj, on) => { shown.set(obj, obj.visible); obj.visible = on; };
    if (camLevel !== level) {
      for (const [lid, { group }] of floors) show(group, levelById.get(lid).elevation <= camLevel.elevation);
      for (const u of [...lights.values(), ...acs.values(), ...boilers.values(), ...cameras.values(), ...vacuums.values(), ...tvs.values(), ...objetos.values()]) show(u.group, u.cfg.level === camLevel.id);
    }
    for (const u of cameras.values()) show(u.cone, false);
    const before = renderer.getRenderTarget();
    renderer.setRenderTarget(feed.hdr);
    renderer.clear();
    renderer.render(scene, feedCam);
    feedOutput.renderToScreen = false;
    feedOutput.render(renderer, feed.ldr, feed.hdr);
    renderer.readRenderTargetPixels(feed.ldr, 0, 0, w, h, feed.pixels);
    renderer.setRenderTarget(before);
    for (const [obj, visible] of shown) obj.visible = visible;
    // Las filas de WebGL van de abajo arriba.
    const row = w * 4;
    for (let y = 0; y < h; y++) out.set(feed.pixels.subarray((h - 1 - y) * row, (h - y) * row), y * row);
    return true;
  }

  const world = {
    lights,
    acs,
    boilers,
    cameras,
    vacuums,
    tvs,
    objetos,
    renderFeed,
    get debug() { return import.meta.env.DEV ? { renderer, composer, scene, camera, christmas } : null; },

    setInsets(top, bottom) { topInset = top; bottomInset = bottom; resize(); },
    resize,

    get level() { return level.id; },

    // Muestra otra planta de la casa (y las de bajo ella).
    setLevel(id) {
      const next = levelById.get(id);
      if (!next || next === level) return;
      level = next;
      showLevel();
      if (rig.focus && levelOf(rig.focus) !== level.id) rig.focus = null;
      placeMoon(rig.az);
      frameGoal();
      userMoved();
      wake(4);
      onLevel(level.id);
    },

    focus(next) {
      const on = next && levelOf(next);
      if (on && on !== level.id) world.setLevel(on);
      rig.focus = next;
      rig.zoom = next ? 1 : home.zoom;
      if (next) rig.pan.set(0, 0, 0);
      else rig.pan.copy(home.pan);
      rig.goal.az = nearestAz(next?.kind === 'ac' ? acView(acs.get(next.id).cfg) : next?.kind === 'boiler' ? acView(boilers.get(next.id).cfg) : next?.kind === 'camera' ? acView(cameras.get(next.id).cfg)
        : next?.kind === 'light' ? festiveView(lights.get(next.id)) : next?.kind === 'tv' ? tvView(tvs.get(next.id))
          : next?.kind === 'objeto' ? (objetos.get(next.id).cfg.rot || 0) : home.az, rig.goal.az);
      rig.goal.el = next?.kind === 'ac' || next?.kind === 'boiler' || next?.kind === 'objeto' ? 30 : next?.kind === 'camera' ? 36 : next?.kind === 'light' ? 24 : next?.kind === 'tv' ? 22 : home.el;
      for (const [id, unit] of cameras) unit.showCone(next?.kind === 'camera' && next.id === id);
      frameGoal();
      reportView();
      wake();
    },

    // De vuelta a la vista propia del plano, de lo que esté en foco.
    resetView() {
      home.az = baseAz;
      home.el = baseEl;
      home.zoom = 1;
      home.pan.set(0, 0, 0);
      rig.zoom = 1;
      rig.pan.set(0, 0, 0);
      const unit = rig.focus?.kind === 'ac' ? acs.get(rig.focus.id) : rig.focus?.kind === 'boiler' ? boilers.get(rig.focus.id) : rig.focus?.kind === 'camera' ? cameras.get(rig.focus.id) : null;
      rig.goal.az = nearestAz(unit ? acView(unit.cfg) : baseAz, rig.goal.az);
      rig.goal.el = rig.focus?.kind === 'ac' || rig.focus?.kind === 'boiler' ? 30 : rig.focus?.kind === 'camera' ? 36 : baseEl;
      frameGoal();
      reportView();
      wake();
    },

    // Barrido de cámara + encendido escalonado, reproducido cada vez que aparece el panel.
    // Con `fly` (acaba de cambiarse de casa) la cámara llega volando: parte lejos, alta y
    // descentrada y se acerca centrando la vivienda en menos de un segundo.
    intro({ fly = false } = {}) {
      syncAll({ instant: true });
      for (const unit of lights.values()) { unit.level = 0; unit.write(); }
      for (const unit of acs.values()) unit.power = 0;
      for (const unit of boilers.values()) unit.power = 0;
      syncAll({ stagger: true });
      for (const [id, unit] of cameras) unit.apply(store.state.cameras[id], { instant: true });
      if (fly) { world.flyHome({ fast: true }); return; }
      frameGoal();
      rig.az = rig.goal.az - 16;
      rig.el = rig.goal.el + 9;
      rig.dist = rig.goal.dist * 1.28;
      rig.target.copy(rig.goal.target);
      wake(4);
    },

    // Vuelo rápido hasta encuadrar la vivienda entera y centrada, llegando desde lejos.
    flyHome({ fast = true } = {}) {
      rig.focus = null;
      rig.zoom = 1;
      rig.pan.set(0, 0, 0);
      home.az = baseAz;
      home.el = baseEl;
      home.zoom = 1;
      home.pan.set(0, 0, 0);
      rig.goal.az = nearestAz(baseAz, rig.goal.az);
      rig.goal.el = baseEl;
      frameGoal();
      reportView();
      const calm = window.matchMedia?.('(prefers-reduced-motion: reduce)').matches;
      if (calm) {
        flyRate = 0;
        rig.az = rig.goal.az;
        rig.el = rig.goal.el;
        rig.dist = rig.goal.dist;
        rig.target.copy(rig.goal.target);
      } else {
        // Se parte lejos y descentrado respecto al encuadre final, no de donde se estuviera:
        // así cambiar de casa siempre se lee como llegar a la nueva.
        rig.az = rig.goal.az - (fast ? 30 : 16);
        rig.el = Math.min(EL_MAX, rig.goal.el + (fast ? 16 : 9));
        rig.dist = rig.goal.dist * (fast ? 2.4 : 1.28);
        rig.target.copy(rig.goal.target);
        if (fast) {
          basis(rig.goal.az, rig.goal.el);
          rig.target.addScaledVector(right, span * 0.32).addScaledVector(up, span * 0.1);
        }
        flyRate = fast ? 7.5 : 0;
      }
      wake(4);
    },

    setRunning(on) {
      running = on;
      if (on) wake(4);
      else {
        if (raf) { cancelAnimationFrame(raf); raf = 0; }
        if (gentle) { clearTimeout(gentle); gentle = 0; }
      }
    },

    dispose() {
      unsubscribe();
      running = false;
      if (gentle) clearTimeout(gentle);
      christmas?.dispose();
      festividad?.dispose();
      for (const luces of lucesCalle.values()) luces.dispose();
      if (raf) cancelAnimationFrame(raf);
      raf = 0;
      composer.dispose();
      target.dispose();
      feed.hdr?.dispose();
      feed.ldr?.dispose();
      feedOutput.dispose();
      renderer.dispose();
      renderer.forceContextLoss();
    },

    /** Envía ahora el trineo de Papá Noel sobre la casa, en modo Navidad (también viene solo de vez en cuando). */
    santa() { christmas?.santa(); wake(); },

    // Salta cada animación en marcha a su estado final (usado por pruebas y capturas).
    settle(seconds = 6) {
      for (let t = 0; t < seconds; t += 0.05) {
        updateRig(0.05);
        updateWalls(0.05);
        for (const unit of lights.values()) unit.update(0.05);
        for (const unit of acs.values()) unit.update(0.05);
        for (const unit of boilers.values()) unit.update(0.05);
        for (const unit of cameras.values()) unit.update(0.05);
        for (const unit of vacuums.values()) unit.update(0.05);
        for (const unit of tvs.values()) unit.update(0.05);
        christmas?.update(0.05);
        festividad?.update(0.05);
        updateModos(0.05);
      }
      for (const shadow of lampShadows) shadow.needsUpdate = true;
      renderer.shadowMap.needsUpdate = true;
      composer.render(0);
    },
  };

  // Mirar un aire un poco de lado muestra mejor su flujo de aire.
  const acView = (cfg) => baseAz + (WALL_SIDE[cfg.wall] ?? 0);
  // Una guirnalda se mira de frente, desde la habitación; un árbol desde donde se mira la casa.
  const festiveView = (unit) => {
    if (unit.cfg.festive?.kind !== 'garland') return home.az;
    return THREE.MathUtils.radToDeg(unit.group.rotation.y);
  };

  // Una tele se mira de frente, un poco de lado, como se sienta uno a verla.
  const tvView = (unit) => THREE.MathUtils.radToDeg(unit.group.rotation.y) + 18;

  // La planta en la que está una habitación, una lámpara o un aire.
  function levelOf(t) {
    if (t.kind === 'room') return config.rooms.find((r) => r.id === t.id)?.level;
    return (t.kind === 'ac' ? acs : t.kind === 'boiler' ? boilers : t.kind === 'camera' ? cameras : t.kind === 'vacuum' ? vacuums : t.kind === 'tv' ? tvs : t.kind === 'objeto' ? objetos : lights).get(t.id)?.cfg.level;
  }

  syncAll({ instant: true });
  resize();
  updateRig(0, true);
  return world;
}

const WALL_SIDE = { north: -14, west: 14, south: 0, east: 0 };
