import { post, call, isNative } from './bridge.js';
import { t } from './i18n.js';

const STORAGE_KEY = 'house-control:state:v1';

export const AC_MODES = ['cool', 'heat', 'dry', 'fan', 'auto'];
export const AC_FANS = ['auto', 'low', 'medium', 'high', 'turbo'];
export const AC_SWINGS = ['swing', 'l1', 'l2', 'l3', 'l4', 'l5', 'off'];

const clamp = (v, a, b) => Math.min(b, Math.max(a, v));

// Las bombillas de un árbol o una guirnalda: cada paleta son los colores que toman sus bombillas por turnos.
export const PALETTE_COLORS = {
  multi: ['#ff3045', '#ffb21f', '#2fd85c', '#2f7bff', '#ff4fd2'],
  warm: ['#ffb056', '#ffc078', '#ffa645'],
  cool: ['#eef3ff', '#dfe8ff'],
  blue: ['#2f6dff', '#4f86ff'],
  icy: ['#eaf4ff', '#5aa8ff'],
  red: ['#ff2b3a', '#ff4250'],
  green: ['#22df5e', '#3ce872'],
  purple: ['#9d4dff', '#b56bff'],
};
// Lo que se envía para cada paleta a una guirnalda inteligente que acepta un color (o un blanco).
// Una multicolor se deja como está: un solo color no puede decir "todos los colores".
const PALETTE_DEVICE = {
  warm: { temp: 2700, color: '#ffb056' }, cool: { temp: 5600, color: '#eef3ff' }, blue: { color: '#2f6dff' },
  icy: { color: '#9fd0ff' }, red: { color: '#ff2b3a' }, green: { color: '#22df5e' }, purple: { color: '#9d4dff' },
};
const FESTIVE_FIELDS = ['palette', 'effect'];

function defaultLight(cfg) {
  const s = { on: false, brightness: 0.8, temp: 3000, color: cfg.color || null };
  if (cfg.festive) { s.palette = cfg.festive.lights; s.effect = cfg.festive.effect; }
  return s;
}

// Un robot aspirador: dónde está en su día (`status`, VacuumVocabulary en DeviceService.swift),
// su batería, aspiración (`fan`) y agua (`mop`), y la limpieza en curso o la última:
// `area` m² y `time` minutos. `job` es la limpieza que este panel empezó o vigila: qué habitaciones
// (ids de habitación del plano), cuántos segundos lleva y desde cuándo funciona, para que
// cada vista de la casa (y el reloj propio de un aspirador de demostración) ponga el robot en el mismo sitio.
export const VACUUM_FANS = ['quiet', 'balanced', 'turbo', 'max'];
// Cuánto tarda un aspirador de demostración en `rooms` (ids de habitación del plano), en segundos: unos segundos por m², una
// versión ágil del ritmo de un robot real, para que una limpieza de demostración acabe en unos minutos. El robot 3D
// recorre sus carriles a la velocidad que los termina en ese tiempo.
export function vacuumJobLength(config, rooms) {
  const area = rooms.map((id) => config.rooms.find((r) => r.id === id)).filter(Boolean).reduce((a, r) => a + r.w * r.d, 0);
  return Math.max(20, area * 4.2);
}
export const VACUUM_MOPS = ['off', 'low', 'medium', 'high'];
function defaultVacuum() {
  return { status: 'docked', battery: 100, fan: 'balanced', mop: 'off', area: 0, time: 0, error: null, online: true, job: null };
}

// Una tele: `on`, `volume` 0…100 y `muted`, lo que hay en pantalla (`app` su nombre, `appId` el
// id de la plataforma para ella), la entrada en uso (`source`, un id de sus funciones), `playing`
// ("playing", "paused", "idle" o null cuando no se sabe) y `title`. Una tele de demostración se reproduce sola.
export const TV_KEYS = [
  'up', 'down', 'left', 'right', 'ok', 'back', 'home', 'menu', 'info', 'guide', 'settings', 'input',
  'playpause', 'play', 'pause', 'stop', 'next', 'previous', 'rewind', 'forward',
  'volumeUp', 'volumeDown', 'mute', 'channelUp', 'channelDown', 'power',
  '0', '1', '2', '3', '4', '5', '6', '7', '8', '9',
];
const TV_BASIC_KEYS = ['up', 'down', 'left', 'right', 'ok', 'back', 'home', 'menu', 'playpause', 'volumeUp', 'volumeDown', 'mute'];
const TV_PLAYING = ['playing', 'paused', 'idle'];
// Lo que tiene una tele de demostración, y lo que reproduce en cada app.
export const DEMO_TV_APPS = [
  { id: 'youtube', name: 'YouTube' }, { id: 'netflix', name: 'Netflix' }, { id: 'prime', name: 'Prime Video' },
  { id: 'disney', name: 'Disney+' }, { id: 'spotify', name: 'Spotify' }, { id: 'live', name: t('Live TV') },
];
const DEMO_TV_SOURCES = [{ id: 'hdmi1', name: 'HDMI 1' }, { id: 'hdmi2', name: 'HDMI 2' }, { id: 'antenna', name: t('Antenna') }];
const DEMO_TV_TITLES = {
  youtube: [t('Northern lights over Lofoten — 4K'), t('How a snowflake forms'), t('Lo-fi beats to relax to')],
  netflix: ['The Crown', 'Our Planet', 'Stranger Things'],
  prime: ['The Grand Tour', 'Reacher'],
  disney: ['The Mandalorian', 'Frozen'],
  spotify: [t('Winter playlist'), t('Jazz for a quiet evening')],
  live: [t('News at nine'), t('Evening football'), t('Weather')],
};
function defaultTV() {
  return { on: false, volume: 18, muted: false, app: null, appId: null, source: null, playing: null, title: null, online: true };
}

function defaultAC(cfg, outdoor) {
  return {
    on: false, target: 24, mode: 'cool', fan: 'auto', swing: 'swing',
    sleep: false, eco: false, roomTemp: Math.min(outdoor - 2, 27),
    // Encendido pero sin funcionar ahora mismo (un termostato real lo dice); nunca se envía a un dispositivo.
    idle: false,
    // Cuándo lo apaga el temporizador de apagado automático (ms desde 1970), o null. Se guarda aquí, nunca se envía
    // a un dispositivo: lo ejecuta el reloj propio del panel (ver `timers` abajo).
    timerEnd: null,
  };
}

// Una caldera: `on`, su consigna `target` en °C, la temperatura que mide
// (`roomTemp`, o null si no la dice), su nivel de potencia (`power`, 0…5 en
// una 4HEAT, o null) y si informa de una alarma. Encenderla pide confirmación
// expresa en la interfaz; aquí solo se guarda y se envía lo ya confirmado.
function defaultBoiler() {
  return { on: false, target: 21, roomTemp: null, power: null, alarm: false, online: true };
}

// Una cámara: `on` en false es modo privado (la lente está tapada / la cámara está apagada); `night` es
// su visión nocturna (auto, on u off); `motion`, `record`, `flip` y `led` son sus interruptores.
// `tracking` y `battery` solo constan si la cuenta los declara (null sin dato). `leido` dice si una
// cámara vinculada ya informó de algo: antes de eso sus valores por defecto no se enseñan como
// «en directo/grabando». `pan` y `tiltBy` son hacia dónde se ha girado una cámara de demostración
// (una real se gira sola y no lo informa). Nada de esto se envía para una cámara de demostración:
// se dibuja desde el modelo.
export const CAMERA_NIGHT = ['auto', 'on', 'off'];
export const CAMERA_PTZ = ['up', 'down', 'left', 'right'];
const CAMERA_FIELDS = ['on', 'night', 'motion', 'record', 'flip', 'led'];
function defaultCamera() {
  return { on: true, night: 'auto', motion: true, record: true, flip: false, led: true, online: true, pan: 0, tiltBy: 0, tracking: null, battery: null, leido: false };
}
// Lo que puede hacer una cámara de demostración: todo. Una real informa de lo suyo (applyRemote).
const DEMO_CAMERA = { privacy: true, night: true, motion: true, record: true, flip: true, led: true, ptz: true, snapshot: true };
const NO_CAMERA_FEATURES = { privacy: false, night: false, motion: false, record: false, flip: false, led: false, ptz: false, snapshot: false };
const MAX_EVENTS = 30;

// Las opciones del temporizador de apagado automático en minutos, y cuánto puede tardar un temporizador en dispararse tras estar la app
// fuera (dormida o cerrada): un aire encendido otra vez a mano desde entonces es mejor dejarlo en paz.
export const AC_TIMER_STEPS = [30, 60, 120, 180, 240, 360, 480];
export const AC_TIMER_MAX = 12 * 60;
const TIMER_GRACE = 6 * 3600 * 1000;

// `timers`: esta vista ejecuta los temporizadores de apagado automático de los aires. Solo una vista de una casa puede (el panel; la
// isla del Mac comparte su estado y apagaría el aire por segunda vez).
export function createStore(config, { timers = true } = {}) {
  const listeners = new Set();
  const lightCfg = new Map(config.lights.map((l) => [l.id, l]));
  const acCfg = new Map(config.acs.map((a) => [a.id, a]));
  const cameraCfg = new Map((config.cameras || []).map((c) => [c.id, c]));
  const vacuumCfg = new Map((config.vacuums || []).map((v) => [v.id, v]));
  const tvCfg = new Map((config.tvs || []).map((v) => [v.id, v]));
  const boilerCfg = new Map((config.boilers || []).map((b) => [b.id, b]));
  const objetoCfg = new Map((config.objetos || []).map((o) => [o.id, o]));

  // `festive`: modo Navidad — nieve alrededor de la casa, sus paredes iluminadas, los árboles y guirnaldas encendidos.
  // `modos`: los demás modos de ambiente — niebla (combinable) y una festividad cada vez
  // (Reyes, Año Nuevo europeo o chino, Carnaval, San Juan), que viste casa y calle.
  const state = { lights: {}, acs: {}, boilers: {}, cameras: {}, vacuums: {}, tvs: {}, objetos: {}, scene: null, festive: false,
    modos: { niebla: false, festividad: null } };
  for (const l of config.lights) state.lights[l.id] = defaultLight(l);
  for (const a of config.acs) state.acs[a.id] = defaultAC(a, config.outdoorTemp);
  for (const c of cameraCfg.values()) state.cameras[c.id] = defaultCamera();
  for (const v of vacuumCfg.values()) state.vacuums[v.id] = defaultVacuum();
  for (const v of tvCfg.values()) state.tvs[v.id] = defaultTV();
  for (const b of boilerCfg.values()) state.boilers[b.id] = defaultBoiler();
  // Un objeto (puerta/ducha/sensor) no tiene estado propio que inventar:
  // solo si su dispositivo está en línea, cuando la cuenta lo dice.
  for (const o of objetoCfg.values()) state.objetos[o.id] = { online: null };
  // Lo que puede hacer cada tele real: sus teclas, apps y entradas.
  const tvFeatures = {};
  // El blanco que cada luz real declara (tempMin/tempMax en kelvin, p. ej. el mirek_schema
  // de una Hue); sin declaración se usa el rango de siempre, 2200–6500 K.
  const lightFeatures = {};
  // Lo que puede hacer cada aspirador real y qué habitaciones conoce (sus propios ids y nombres).
  const vacuumFeatures = {};
  // Lo que puede hacer cada aire real, según informa el lado nativo. Un aire simulado puede hacerlo todo.
  const features = {};
  // Lo mismo para las cámaras; una cámara vinculada por su propia dirección de emisión no tiene ninguno de los interruptores.
  const cameraFeatures = {};
  // Lo que cada cámara vio hace poco (movimiento), lo más nuevo primero: { at, text }.
  const events = {};
  // Datos en su sitio por id de plano, tal como los manda el lado nativo
  // en applyRemote (`datos`): actual e histórico con fecha de una
  // capacidad real. En memoria solo: guardarlos haría pasar el histórico
  // de ayer por el de hoy al reabrir.
  const datosPorId = {};
  for (const c of cameraCfg.values()) events[c.id] = [];

  let restored = false;
  try {
    const saved = JSON.parse(localStorage.getItem(STORAGE_KEY) || 'null');
    if (saved && saved.home === config.name) {
      for (const [id, s] of Object.entries(saved.lights || {})) if (state.lights[id]) Object.assign(state.lights[id], s);
      for (const [id, s] of Object.entries(saved.acs || {})) if (state.acs[id]) Object.assign(state.acs[id], s);
      for (const [id, f] of Object.entries(saved.features || {})) if (state.acs[id]) features[id] = f;
      for (const [id, s] of Object.entries(saved.cameras || {})) if (state.cameras[id]) {
        Object.assign(state.cameras[id], s);
        // Lo guardado es de la sesión anterior: una cámara vinculada
        // aún no ha informado en esta y no se enseña como en directo.
        const cfg = cameraCfg.get(id);
        if (cfg?.link?.id || cfg?.tuya?.deviceId) state.cameras[id].leido = false;
      }
      for (const [id, f] of Object.entries(saved.cameraFeatures || {})) if (state.cameras[id]) cameraFeatures[id] = f;
      for (const [id, s] of Object.entries(saved.vacuums || {})) if (state.vacuums[id]) Object.assign(state.vacuums[id], s);
      for (const [id, f] of Object.entries(saved.vacuumFeatures || {})) if (state.vacuums[id]) vacuumFeatures[id] = f;
      for (const [id, s] of Object.entries(saved.tvs || {})) if (state.tvs[id]) Object.assign(state.tvs[id], s);
      for (const [id, s] of Object.entries(saved.boilers || {})) if (state.boilers[id]) Object.assign(state.boilers[id], s);
      for (const [id, f] of Object.entries(saved.tvFeatures || {})) if (state.tvs[id]) tvFeatures[id] = f;
      for (const [id, f] of Object.entries(saved.lightFeatures || {})) if (state.lights[id]) lightFeatures[id] = f;
      state.festive = saved.festive === true;
      if (saved.modos && typeof saved.modos === 'object') {
        state.modos.niebla = saved.modos.niebla === true;
        state.modos.festividad = typeof saved.modos.festividad === 'string' ? saved.modos.festividad : null;
      }
      for (const [id, list] of Object.entries(saved.events || {})) if (events[id] && Array.isArray(list)) events[id] = list.slice(0, MAX_EVENTS);
      state.scene = saved.scene || null;
      restored = true;
    }
  } catch { /* almacenamiento no disponible: empieza desde los valores por defecto */ }

  let saveTimer = 0;
  function persist() {
    clearTimeout(saveTimer);
    saveTimer = setTimeout(() => {
      try {
        localStorage.setItem(STORAGE_KEY, JSON.stringify({ home: config.name, ...state, features, cameraFeatures, vacuumFeatures, tvFeatures, lightFeatures, events }));
      } catch { /* ignóralo */ }
    }, 200);
  }

  function emit(change) {
    for (const fn of listeners) fn(change);
    if (change.type !== 'tick') {
      persist();
      post('summary', summary());
      // La carcasa nativa pasa esto a sus demás vistas de la misma casa (el panel
      // y la isla ejecutan cada uno su propio store), que lo adoptan sin reenviarlo.
      if (!change.adopted) post('state', { ...shared(), source: change.source ?? store.source ?? null });
      // La app del iPhone programa un recordatorio para cada temporizador en marcha: no puede funcionar estando fuera.
      if (timers) {
        const list = store.timers();
        const key = list.map((x) => `${x.id}@${x.end}`).join();
        if (key !== postedTimers) { postedTimers = key; post('timers', { timers: list }); }
      }
    }
  }
  let postedTimers = '';

  // Un comando por dispositivo está en curso cada vez. Lo que cambie mientras tanto se fusiona
  // en un único seguimiento, para que arrastrar un deslizador cueste un par de peticiones (o pulsaciones de teclas
  // infrarrojas) en vez de docenas. Un cambio que el dispositivo rechaza se deshace.
  const COOL_DOWN = { light: 300, ac: 900, boiler: 900, camera: 600, vacuum: 800, tv: 400 };
  // Lo que se dice a las demás vistas de esta casa (y adoptan).
  const shared = () => ({ lights: state.lights, acs: state.acs, boilers: state.boilers, cameras: state.cameras, vacuums: state.vacuums, tvs: state.tvs, objetos: state.objetos, datos: datosPorId, scene: state.scene, festive: state.festive, modos: state.modos });
  const outbox = new Map();

  const slotOf = (kind, id) => ({ light: state.lights, camera: state.cameras, vacuum: state.vacuums, tv: state.tvs, boiler: state.boilers }[kind] || state.acs)[id];

  function transmit(kind, id, patch) {
    if (!isNative) return Promise.resolve();
    const current = slotOf(kind, id);
    const sent = call('command', { kind, id, patch, state: { ...current } });
    // Nunca dejes que una respuesta perdida bloquee el dispositivo para siempre.
    return Promise.race([sent, new Promise((resolve) => setTimeout(resolve, 20000))]);
  }

  function dispatch(kind, id, patch, before) {
    const slot = outbox.get(id);
    if (slot) {
      slot.pending = { ...slot.pending, ...patch };
      slot.before = { ...before, ...slot.before }; // el valor más antiguo es al que hay que volver
      return;
    }
    const entry = { pending: null, before: null };
    outbox.set(id, entry);
    run(kind, id, patch, before, entry);
  }

  function run(kind, id, patch, before, entry) {
    const started = performance.now();
    transmit(kind, id, patch)
      .catch((error) => rollback(kind, id, patch, before, entry, error))
      .then(() => setTimeout(() => {
        if (!entry.pending) { outbox.delete(id); return; }
        const [next, prior] = [entry.pending, entry.before];
        entry.pending = entry.before = null;
        run(kind, id, next, prior, entry);
      }, Math.max(0, COOL_DOWN[kind] - (performance.now() - started))));
  }

  function rollback(kind, id, patch, before, entry, error) {
    const current = slotOf(kind, id);
    let any = false;
    for (const key of error.detail?.failed || Object.keys(patch)) {
      if (!(key in patch)) continue;
      // Cambiado otra vez mientras tanto: ese seguimiento vuelve ahora al último valor bueno.
      if (entry.pending && key in entry.pending) { entry.before[key] = before[key]; continue; }
      if (current[key] !== patch[key]) continue; // un dispositivo real informó de algo más nuevo
      current[key] = before[key];
      any = true;
    }
    if (any) emit({ type: kind, id, reverted: true });
    store.onDeviceError?.(id, error.message);
  }

  function sanitizeLight(id, patch, remote) {
    const cfg = lightCfg.get(id);
    const caps = cfg.capabilities;
    const out = {};
    if ('on' in patch) out.on = Boolean(patch.on);
    if ('brightness' in patch && caps.includes('brightness')) out.brightness = clamp(patch.brightness, 0.05, 1);
    if ('temp' in patch && caps.includes('temp')) {
      const blanco = lightFeatures[id] || {};
      out.temp = clamp(patch.temp, blanco.tempMin ?? 2200, blanco.tempMax ?? 6500); out.color = null;
    }
    if ('color' in patch && caps.includes('color')) out.color = patch.color;
    if (cfg.festive) {
      if (PALETTE_COLORS[patch.palette]) out.palette = patch.palette;
      if (['steady', 'twinkle', 'chase', 'fade'].includes(patch.effect)) out.effect = patch.effect;
    // Una guirnalda inteligente muestra de verdad la paleta elegida aquí, donde puede.
      const real = !remote && 'palette' in out && !('color' in patch) && PALETTE_DEVICE[out.palette];
      if (real && caps.includes('color')) out.color = real.color;
      else if (real && caps.includes('temp') && real.temp) { out.temp = real.temp; out.color = null; }
    }
    return out;
  }

  function writeLight(id, patch, { remote = false } = {}) {
    const cur = state.lights[id];
    if (!cur) return false;
    const clean = sanitizeLight(id, patch, remote);
    // Solo merece la pena enviar al dispositivo lo que realmente cambió.
    const diff = Object.fromEntries(Object.entries(clean).filter(([k, v]) => cur[k] !== v));
    // El encendido IR aprendido es una estimación. Los comandos explícitos de habitación/escena deben llegar
    // al emisor aunque un mando de mano haya cambiado la lámpara real mientras tanto.
    if (!remote && lightCfg.get(id).tuya?.sceneSwitch && 'on' in clean) diff.on = clean.on;
    if (!Object.keys(diff).length) return false;
    const before = Object.fromEntries(Object.keys(diff).map((k) => [k, cur[k]]));
    Object.assign(cur, clean);
    // Una paleta y un efecto son para que los muestre este panel; el dispositivo solo oye el color que fijan.
    const sendable = Object.fromEntries(Object.entries(diff).filter(([k]) => !FESTIVE_FIELDS.includes(k)));
    if (!remote && Object.keys(sendable).length) dispatch('light', id, sendable, before);
    return true;
  }

  function writeAC(id, patch, { remote = false } = {}) {
    const cur = state.acs[id];
    const cfg = acCfg.get(id);
    if (!cur) return false;
    const clean = { ...patch };
    if ('target' in clean) clean.target = clamp(Math.round(clean.target), cfg.min, cfg.max);
    // Encendido aquí: funcionando hasta que el termostato diga otra cosa en la siguiente consulta.
    if (!remote && clean.on === true && !cur.on) clean.idle = false;
    // Apagado, haya pasado como haya pasado, termina el temporizador.
    if (clean.on === false || (!('on' in clean) && !cur.on && clean.timerEnd)) clean.timerEnd = null;
    if (clean.timerEnd != null) clean.timerEnd = Number(clean.timerEnd) || null;
    const diff = Object.fromEntries(Object.entries(clean).filter(([k, v]) => cur[k] !== v));
    if (!Object.keys(diff).length) return false;
    const before = Object.fromEntries(Object.keys(diff).map((k) => [k, cur[k]]));
    Object.assign(cur, clean);
    const { roomTemp, idle, timerEnd, ...sendable } = diff;
    if (!remote && Object.keys(sendable).length) dispatch('ac', id, sendable, before);
    return true;
  }

  // Solo se dice qué hacer a una caldera vinculada a una plataforma; una de
  // demostración se enciende y se apaga en el propio panel.
  const boilerCommands = (id) => Boolean(boilerCfg.get(id)?.link?.id || boilerCfg.get(id)?.tuya?.deviceId);

  function writeBoiler(id, patch, { remote = false } = {}) {
    const cur = state.boilers[id];
    const cfg = boilerCfg.get(id);
    if (!cur) return false;
    const clean = {};
    if ('on' in patch) clean.on = Boolean(patch.on);
    if (Number.isFinite(patch.target)) clean.target = clamp(Math.round(patch.target), cfg.min, cfg.max);
    if ('roomTemp' in patch) clean.roomTemp = Number.isFinite(patch.roomTemp) ? patch.roomTemp : null;
    if ('power' in patch) clean.power = Number.isFinite(patch.power) ? clamp(patch.power, 0, 5) : null;
    if ('alarm' in patch) clean.alarm = Boolean(patch.alarm);
    if ('online' in patch) clean.online = Boolean(patch.online);
    const diff = Object.fromEntries(Object.entries(clean).filter(([k, v]) => cur[k] !== v));
    if (!Object.keys(diff).length) return false;
    const before = Object.fromEntries(Object.keys(diff).map((k) => [k, cur[k]]));
    Object.assign(cur, diff);
    // Al dispositivo solo van encendido y consigna; el resto es lo que él informa.
    const sendable = Object.fromEntries(Object.entries(diff).filter(([k]) => k === 'on' || k === 'target'));
    if (!remote && boilerCommands(id) && Object.keys(sendable).length) dispatch('boiler', id, sendable, before);
    return true;
  }

  // Solo se avisa de un cambio a una cámara vinculada a una plataforma (Home Assistant, Smart Life).
  const cameraCommands = (id) => Boolean(cameraCfg.get(id)?.link?.id || cameraCfg.get(id)?.tuya?.deviceId);

  function writeCamera(id, patch, { remote = false } = {}) {
    const cur = state.cameras[id];
    if (!cur) return false;
    const clean = {};
    for (const key of ['on', 'motion', 'record', 'flip', 'led', 'online']) if (key in patch) clean[key] = Boolean(patch[key]);
    if ('night' in patch && CAMERA_NIGHT.includes(patch.night)) {
      // Solo los modos que la cuenta declara (nightModes): a una
      // cámara de solo encendida/apagada no se le ofrece «auto»
      // ni se le finge ese estado en el panel. Sin declaración
      // (demostración o aún sin leer) vale el vocabulario común.
      const modos = cameraFeatures[id]?.nightModes;
      if (!cameraCommands(id) || !Array.isArray(modos) || !modos.length
        || modos.includes(patch.night)) clean.night = patch.night;
    }
    if ('tracking' in patch) clean.tracking = typeof patch.tracking === 'boolean' ? patch.tracking : null;
    // Batería fuera de 0…100 no se recorta a un nivel fingido:
    // queda sin dato hasta que la cuenta dé un nivel válido.
    if ('battery' in patch) clean.battery = Number.isFinite(patch.battery)
      && patch.battery >= 0 && patch.battery <= 100
      ? patch.battery : null;
    // Informó la plataforma (o la persona la tocó en demostración):
    // a partir de aquí su estado ya consta, no es el de por defecto.
    if (Object.keys(clean).length) clean.leido = true;
    if ('pan' in patch) clean.pan = clamp(Number(patch.pan) || 0, -60, 60);
    if ('tiltBy' in patch) clean.tiltBy = clamp(Number(patch.tiltBy) || 0, -20, 30);
    const diff = Object.fromEntries(Object.entries(clean).filter(([k, v]) => cur[k] !== v));
    if (!Object.keys(diff).length) return false;
    const before = Object.fromEntries(Object.keys(diff).map((k) => [k, cur[k]]));
    Object.assign(cur, clean);
    const sendable = Object.fromEntries(Object.entries(diff).filter(([k]) => CAMERA_FIELDS.includes(k)));
    if (!remote && cameraCommands(id) && Object.keys(sendable).length) dispatch('camera', id, sendable, before);
    return true;
  }

  // Solo se dice qué hacer a un aspirador vinculado a una plataforma; uno de demostración funciona con el reloj del panel.
  const vacuumCommands = (id) => Boolean(vacuumCfg.get(id)?.link?.id || vacuumCfg.get(id)?.tuya?.deviceId);
  const VACUUM_STATUSES = ['docked', 'charging', 'cleaning', 'returning', 'paused', 'idle', 'error'];

  function writeVacuum(id, patch, { remote = false } = {}) {
    const cur = state.vacuums[id];
    if (!cur) return false;
    const clean = {};
    if (VACUUM_STATUSES.includes(patch.status)) clean.status = patch.status;
    // Guardado con una décima, para que la batería de un aspirador de demostración baje un poco cada segundo; se muestra entera.
    if (Number.isFinite(patch.battery)) clean.battery = clamp(Math.round(patch.battery * 10) / 10, 0, 100);
    if (VACUUM_FANS.includes(patch.fan)) clean.fan = patch.fan;
    if (VACUUM_MOPS.includes(patch.mop)) clean.mop = patch.mop;
    if (Number.isFinite(patch.area)) clean.area = Math.max(0, Math.round(patch.area * 10) / 10);
    if (Number.isFinite(patch.time)) clean.time = Math.max(0, Math.round(patch.time));
    if ('error' in patch) clean.error = patch.error ? String(patch.error) : null;
    if ('online' in patch) clean.online = Boolean(patch.online);
    if ('job' in patch) clean.job = patch.job ? { ...patch.job } : null;
    const diff = Object.fromEntries(Object.entries(clean).filter(([k, v]) => JSON.stringify(cur[k]) !== JSON.stringify(v)));
    if (!Object.keys(diff).length) return false;
    // Un aspirador real que empieza o deja de limpiar solo: su robot se pone en marcha, o se queda quieto.
    if (remote && 'status' in diff && !('job' in diff)) Object.assign(diff, followJob(id, cur, diff.status));
    Object.assign(cur, diff);
    return true;
  }

  // Solo se avisa a una tele vinculada a una plataforma; una tele de demostración funciona con el reloj propio del panel.
  const tvCommands = (id) => Boolean(tvCfg.get(id)?.link?.id || tvCfg.get(id)?.tuya?.deviceId);
  const TV_SENT = ['on', 'volume', 'muted'];

  function writeTV(id, patch, { remote = false } = {}) {
    const cur = state.tvs[id];
    if (!cur) return false;
    const clean = {};
    for (const key of ['on', 'muted', 'online']) if (key in patch) clean[key] = Boolean(patch[key]);
    if (Number.isFinite(patch.volume)) clean.volume = clamp(Math.round(patch.volume), 0, 100);
    for (const key of ['app', 'appId', 'source', 'title']) if (key in patch) clean[key] = patch[key] == null || patch[key] === '' ? null : String(patch[key]);
    if ('playing' in patch) clean.playing = TV_PLAYING.includes(patch.playing) ? patch.playing : null;
    const diff = Object.fromEntries(Object.entries(clean).filter(([k, v]) => cur[k] !== v));
    if (!Object.keys(diff).length) return false;
    const before = Object.fromEntries(Object.keys(diff).map((k) => [k, cur[k]]));
    Object.assign(cur, diff);
    const sendable = Object.fromEntries(Object.entries(diff).filter(([k]) => TV_SENT.includes(k)));
    if (!remote && tvCommands(id) && Object.keys(sendable).length) dispatch('tv', id, sendable, before);
    return true;
  }

  // Una tele de demostración: lo que muestra tras una tecla, una app o una entrada, calculado aquí.
  function demoTV(id, { key = null, app = null, source = null }) {
    const v = state.tvs[id];
    const pickTitle = (appId) => { const list = DEMO_TV_TITLES[appId] || []; return list[Math.floor(Math.random() * list.length)] || null; };
    const nameOf = (appId) => DEMO_TV_APPS.find((a) => a.id === appId)?.name || appId;
    if (app) return { on: true, appId: app, app: nameOf(app), source: null, title: pickTitle(app), playing: 'playing' };
    if (source) return { on: true, source, appId: null, app: DEMO_TV_SOURCES.find((s) => s.id === source)?.name || source, title: null, playing: null };
    if (!v.on && key !== 'power') return {};
    switch (key) {
      case 'power': return v.on ? { on: false } : { on: true };
      case 'home': return { appId: null, app: null, source: null, title: null, playing: null };
      case 'back': return v.appId && v.playing !== 'playing' ? { appId: null, app: null, title: null, playing: null } : {};
      case 'playpause': return v.playing ? { playing: v.playing === 'playing' ? 'paused' : 'playing' } : {};
      case 'play': return v.playing ? { playing: 'playing' } : {};
      case 'pause': return v.playing ? { playing: 'paused' } : {};
      case 'stop': return v.playing ? { playing: 'idle' } : {};
      case 'next': case 'previous': return v.appId ? { title: pickTitle(v.appId), playing: 'playing' } : {};
      case 'volumeUp': return { volume: v.volume + 2, muted: false };
      case 'volumeDown': return { volume: v.volume - 2, muted: false };
      case 'mute': return { muted: !v.muted };
      case 'channelUp': case 'channelDown': return { appId: 'live', app: nameOf('live'), source: null, title: pickTitle('live'), playing: 'playing' };
      case 'ok': return v.appId && !v.playing ? { playing: 'playing', title: pickTitle(v.appId) } : {};
      default: return {};
    }
  }

  // Las habitaciones de la planta de un aspirador, la más cercana a su base primero: lo que significa "limpiar todo".
  function vacuumRooms(id) {
    const cfg = vacuumCfg.get(id);
    const home = config.rooms.find((r) => r.id === cfg.room);
    const mid = (r) => [r.x + r.w / 2, r.z + r.d / 2];
    const [hx, hz] = mid(home);
    return config.rooms.filter((r) => r.level === cfg.level)
      .sort((a, b) => Math.hypot(mid(a)[0] - hx, mid(a)[1] - hz) - Math.hypot(mid(b)[0] - hx, mid(b)[1] - hz))
      .map((r) => r.id);
  }

  // Cómo se mueve ahora el robot de un trabajo: funcionando (`since` puesto) o quieto donde se paró.
  function followJob(id, cur, status) {
    const now = Date.now();
    const job = cur.job || { rooms: vacuumRooms(id), done: 0, since: null };
    const done = job.since ? job.done + (now - job.since) / 1000 : job.done;
    if (status === 'cleaning') return { job: { ...job, done, since: now, phase: 'clean' } };
    if (status === 'returning') return { job: { ...job, done, since: now, phase: 'return', from: done } };
    if (status === 'paused' || status === 'idle' || status === 'error') return { job: { ...job, done, since: null } };
    return { job: null }; // en la base o cargando: en casa otra vez
  }

  // El día de un aspirador de demostración: limpia lo que tardan sus habitaciones (vacuumJobLength), vuelve a casa
  // y se carga.
  const jobLength = (rooms) => vacuumJobLength(config, rooms);
  function tickVacuums() {
    const now = Date.now();
    for (const [id, v] of Object.entries(state.vacuums)) {
      if (vacuumCommands(id)) continue;
      const job = v.job;
      if (v.status === 'cleaning' && job?.since) {
        const done = job.done + (now - job.since) / 1000;
        const length = jobLength(job.rooms);
        const fanCost = { quiet: 0.7, balanced: 1, turbo: 1.4, max: 1.8 }[v.fan] || 1;
        const patch = {
          battery: v.battery - 0.15 * fanCost, // más o menos un % cada 7 s en balanced
          time: Math.round(done / 60 * 10) / 10,
          area: Math.min(1, done / length) * job.rooms.reduce((a, rid) => { const r = config.rooms.find((x) => x.id === rid); return a + (r ? r.w * r.d : 0); }, 0),
        };
        if (done >= length || patch.battery <= 15) Object.assign(patch, { status: 'returning', job: { ...job, done, since: now, phase: 'return', from: done } });
        writeVacuum(id, patch);
      } else if (v.status === 'returning' && job?.since && (now - job.since) / 1000 >= returnTime(id, job)) {
        writeVacuum(id, { status: v.battery < 100 ? 'charging' : 'docked', job: null });
      } else if (v.status === 'charging') {
        writeVacuum(id, v.battery >= 99 ? { battery: 100, status: 'docked' } : { battery: v.battery + 1 });
      } else continue;
      emit({ type: 'vacuum', id, tick: true });
    }
  }
  // La vista 3D sabe cuánto tiene que conducir el robot hasta casa; hasta que lo diga, una estimación.
  const returnTimes = {};
  const returnTime = (id) => returnTimes[id] ?? 12;

  // Una cámara de demostración "ve" lo que cambia en su habitación: una lámpara o un aire encendido ahí es movimiento.
  function noticeMotion(kind, id) {
    const cfg = kind === 'light' ? lightCfg.get(id) : kind === 'boiler' ? boilerCfg.get(id) : acCfg.get(id);
    // Solo una vez que el panel está en marcha (main.js): no la escena propia del primer arranque, no la isla.
    if (!cfg || !store.watching) return;
    for (const cam of cameraCfg.values()) {
      const s = state.cameras[cam.id];
      if (cam.room !== cfg.room || cameraCommands(cam.id) || cam.stream?.url || !s.on || !s.motion) continue;
      store.addEvent(cam.id, { kind, device: cfg.name, on: kind === 'light' ? state.lights[id].on : kind === 'boiler' ? state.boilers[id].on : state.acs[id].on });
    }
  }

  // Los dispositivos que enciende una escena: los nombrados, o todos cuando "*" los enciende.
  function sceneTargets(scene, kind = 'lights') {
    const rules = scene[kind] || {};
    const all = Object.keys(kind === 'lights' ? state.lights : state.acs);
    return all.filter((id) => (rules[id]?.on ?? rules['*']?.on) === true);
  }

  function summary() {
    const lights = Object.values(state.lights);
    const acs = Object.entries(state.acs).filter(([, a]) => a.on);
    return {
      lightsOn: lights.filter((l) => l.on).length,
      lightsTotal: lights.length,
      acOn: acs.length,
      acTarget: acs.length ? acs[0][1].target : null,
      acMode: acs.length ? acs[0][1].mode : null,
      tvsOn: Object.values(state.tvs).filter((v) => v.on).length,
      boilersOn: Object.values(state.boilers).filter((b) => b.on).length,
    };
  }

  const store = {
    state,
    config,
    restored,
    lightCfg,
    acCfg,
    cameraCfg,
    vacuumCfg,
    boilerCfg,
    summary,
    /** Lo pone la interfaz: se llama con (id del dispositivo, mensaje) cuando un dispositivo real rechaza un cambio. */
    onDeviceError: null,
    /** Quién está cambiando cosas ahora mismo cuando no es la persona en esta pantalla ("ChatGPT"…). */
    source: null,
    /** Se pone una vez que el panel ha arrancado: desde entonces una cámara de demostración nota lo que cambia en su habitación. */
    watching: false,

    /** El blanco que esta luz declara, en kelvin; sin declaración, el rango de siempre. */
    lightFeatures(id) {
      const f = lightFeatures[id] || {};
      const min = Number(f.tempMin), max = Number(f.tempMax);
      return min > 0 && max > min ? { tempMin: min, tempMax: max } : { tempMin: 2200, tempMax: 6500 };
    },

    /** Lo que el panel puede ofrecer para este aire: modos, velocidades del ventilador y los extras opcionales. */
    acFeatures(id) {
      return features[id] || { modes: AC_MODES, fans: AC_FANS, sleep: true, eco: true, swing: true };
    },

    /** Lo que el panel puede ofrecer para esta cámara. Una cámara de demostración puede hacerlo todo. */
    cameraFeatures(id) {
      const cfg = cameraCfg.get(id);
      if (!cfg) return NO_CAMERA_FEATURES;
      // Hasta que la plataforma haya dicho lo que puede hacer, a una cámara vinculada se le piden imágenes fijas.
      if (cameraCommands(id)) return { ...NO_CAMERA_FEATURES, snapshot: true, ...(cameraFeatures[id] || {}) };
      if (cfg.stream?.url) return { ...NO_CAMERA_FEATURES, snapshot: true };
      return DEMO_CAMERA;
    },

    /**
     * Datos en su sitio de un objeto del plano: actual e histórico con
     * fecha, tal como los manda el lado nativo dentro de las funciones
     * declaradas de ese objeto (`datos`, ver ui/datos-en-su-sitio.js).
     * Solo existe si una capacidad real lo informó: un objeto de
     * demostración o sin histórico devuelve null y no se enseña nada.
     * La caldera aún no tiene bolsa de funciones: también null.
     */
    datosEnSuSitio(target) {
      const directos = datosPorId[target?.id];
      const bolsas = {
        light: lightFeatures, ac: features, camera: cameraFeatures,
        vacuum: vacuumFeatures, tv: tvFeatures,
      };
      const datos = directos && typeof directos === 'object'
        ? directos
        : bolsas[target?.kind]?.[target.id]?.datos;
      if (!datos || typeof datos !== 'object') return null;
      // Una TV por infrarrojos no informa: su actual es la
      // estimación de la app y viaja etiquetada como tal, aunque
      // el lado nativo no lo repita en cada dato.
      if (target?.kind === 'tv' && tvFeatures[target.id]?.estimated === true
        && datos.actual && datos.actual.estimado !== true) {
        return { ...datos, actual: { ...datos.actual, estimado: true } };
      }
      return datos;
    },

    /**
     * Identidad declarada de cualquier supercomponente (termómetro,
     * puerta, persiana, TV, clima…): nombre en su cuenta, tipo,
     * marca, habitación y casa, desde sus datos en su sitio o su
     * bolsa de funciones. Solo texto no vacío; null sin declaración,
     * sin identidad inventada desde el plano.
     */
    identidadEnSuSitio(target) {
      const bolsas = {
        light: lightFeatures, ac: features, camera: cameraFeatures,
        vacuum: vacuumFeatures, tv: tvFeatures,
      };
      const identidad = store.datosEnSuSitio(target)?.identidad
        ?? bolsas[target?.kind]?.[target.id]?.identity;
      if (!identidad || typeof identidad !== 'object') return null;
      const limpia = {};
      for (const clave of ['nombre', 'name', 'tipo', 'marca', 'brand',
        'habitacion', 'room', 'casa', 'home']) {
        const valor = identidad[clave];
        if (typeof valor === 'string' && valor.trim()) {
          const destino = { name: 'nombre', brand: 'marca',
            room: 'habitacion', home: 'casa' }[clave] || clave;
          if (!limpia[destino]) limpia[destino] = valor.trim();
        }
      }
      return Object.keys(limpia).length ? limpia : null;
    },

    /**
     * De dónde sale la temperatura de habitación de un clima:
     * 'sensor' (termómetro enlazado), 'dispositivo' (la informa el
     * propio aparato vinculado), 'estimada' (simulación de la app,
     * sin sensor ni aparato real) o 'sinDato' (no consta número).
     * La interfaz etiqueta la estimada y dice «sin dato» en vez de
     * enseñar un número supuesto como si fuera medido.
     */
    roomTempOrigen(id) {
      const cfg = acCfg.get(id);
      const s = state.acs[id];
      if (!cfg || !s || !Number.isFinite(s.roomTemp)) return 'sinDato';
      if (cfg.sensor?.id || cfg.tuya?.sensorId) return 'sensor';
      if (cfg.link?.id || cfg.tuya?.deviceId) return 'dispositivo';
      return 'estimada';
    },

    objetoCfg,

    /**
     * Identidad declarada de una cámara vinculada (nombre en su
     * cuenta, marca, habitación y casa), o null. Solo texto no
     * vacío: su objeto 3D conserva quién es aunque el plano la
     * llame de otra manera, sin pintar valores crudos.
     */
    cameraIdentity(id) {
      const identidad = cameraFeatures[id]?.identity;
      if (!identidad || typeof identidad !== 'object') return null;
      const limpia = {};
      for (const clave of ['name', 'brand', 'room', 'home']) {
        const valor = identidad[clave];
        if (typeof valor === 'string' && valor.trim()) limpia[clave] = valor.trim();
      }
      return Object.keys(limpia).length ? limpia : null;
    },

    /** True para una cámara que no está vinculada a nada: filma el modelo 3D. */
    isDemoCamera(id) {
      const cfg = cameraCfg.get(id);
      return Boolean(cfg) && !cameraCommands(id) && !cfg.stream?.url;
    },

    setCamera(id, patch) {
      if (writeCamera(id, patch)) emit({ type: 'camera', id });
    },

    /** Gira una cámara que puede girar e inclinarse un paso en `direction` (CAMERA_PTZ). */
    ptz(id, direction) {
      if (!CAMERA_PTZ.includes(direction) || !state.cameras[id]) return;
      if (cameraCommands(id)) {
        // Solo por el eje declarado: sin PTZ declarado no se envía
        // un giro que la marca rechazaría (la hoja ya no lo ofrece,
        // esto cubre atajos y estado viejo guardado).
        const f = store.cameraFeatures(id);
        if (!f.ptz) return;
        if (direction === 'left' || direction === 'right') { if (f.ptzPan === false) return; }
        if (direction === 'up' || direction === 'down') { if (f.ptzTilt === false) return; }
        if (isNative) call('command', { kind: 'camera', id, patch: { ptz: direction }, state: { ...state.cameras[id] } })
          .catch((error) => store.onDeviceError?.(id, error.message));
        return;
      }
      const s = state.cameras[id];
      const step = { left: [8, 0], right: [-8, 0], up: [0, -5], down: [0, 5] }[direction];
      store.setCamera(id, { pan: s.pan + step[0], tiltBy: s.tiltBy + step[1] });
    },

    /** Movimiento y otras cosas que notó una cámara, lo más nuevo primero. */
    events(id) { return events[id] || []; },
    addEvent(id, event) {
      if (!events[id]) return;
      events[id].unshift({ at: Date.now(), ...event });
      events[id].length = Math.min(events[id].length, MAX_EVENTS);
      emit({ type: 'event', id });
    },
    clearEvents(id) {
      if (!events[id]?.length) return;
      events[id] = [];
      emit({ type: 'event', id });
    },

    on(fn) { listeners.add(fn); return () => listeners.delete(fn); },

    /* ---------- Navidad ---------- */

    /** Los árboles y guirnaldas de la casa. */
    festiveLights() { return config.lights.filter((l) => l.festive).map((l) => l.id); },

    /** Modo Navidad: `on` viste la casa y, con `devices`, enciende también sus árboles y guirnaldas. */
    setFestive(on, { devices = true } = {}) {
      let any = false;
      if (state.festive !== Boolean(on)) { state.festive = Boolean(on); any = true; }
      if (devices) for (const id of store.festiveLights()) any = writeLight(id, { on: Boolean(on) }) || any;
      if (any) { state.scene = null; emit({ type: 'bulk', festive: true }); }
    },

    /* ---------- Modos de ambiente ---------- */

    /** Niebla sobre la casa y su calle; se combina con cualquier festividad. */
    setNiebla(on) {
      if (state.modos.niebla === Boolean(on)) return;
      state.modos.niebla = Boolean(on);
      emit({ type: 'bulk', modos: true });
    },

    /** Una festividad cada vez (o ninguna): Reyes, Año Nuevo, chino, Carnaval, San Juan. */
    setFestividad(id) {
      const nueva = typeof id === 'string' && id ? id : null;
      if (state.modos.festividad === nueva) return;
      state.modos.festividad = nueva;
      emit({ type: 'bulk', modos: true });
    },

    /* ---------- Teles ---------- */

    tvCfg,

    /** Lo que el panel puede ofrecer para esta tele. Una tele de demostración puede hacerlo todo. */
    tvFeatures(id) {
      if (!tvCfg.has(id)) return { power: false, volume: 'none', mute: false, keys: [], apps: [], sources: [], text: false };
      if (!tvCommands(id)) return { power: true, volume: 'level', mute: true, keys: TV_KEYS, apps: DEMO_TV_APPS, sources: DEMO_TV_SOURCES, text: false };
      const f = tvFeatures[id] || {};
      return {
        power: f.power ?? true,
        volume: ['level', 'steps', 'none'].includes(f.volume) ? f.volume : 'steps',
        mute: f.mute ?? true,
        keys: Array.isArray(f.keys) ? f.keys.filter((k) => TV_KEYS.includes(k)) : TV_BASIC_KEYS,
        apps: Array.isArray(f.apps) ? f.apps.filter((a) => a && a.id).map((a) => ({ id: String(a.id), name: a.name || String(a.id) })) : [],
        sources: Array.isArray(f.sources) ? f.sources.filter((a) => a && a.id != null).map((a) => ({ id: String(a.id), name: a.name || String(a.id) })) : [],
        text: f.text === true,
        // Un mando infrarrojo: no vuelve nada, el estado mostrado es una estimación.
        estimated: f.estimated === true,
      };
    },

    isDemoTV(id) { return tvCfg.has(id) && !tvCommands(id); },

    /** Encendido, volumen y silencio: ajustes, fusionados mientras uno va de camino como los de una lámpara. */
    setTV(id, patch) {
      const v = state.tvs[id];
      if (!v) return;
      const p = { ...patch };
      // Una tele de demostración encendida vuelve a lo que estaba mostrando, o a YouTube.
      if (!tvCommands(id) && p.on === true && !v.on && !v.app) Object.assign(p, demoTV(id, { app: 'youtube' }));
      if ('volume' in p && p.volume > 0 && v.muted) p.muted = false;
      if (writeTV(id, p)) { state.scene = null; emit({ type: 'tv', id }); }
    },

    /**
     * Envía a una tele una `key` (TV_KEYS), abre una `app` (un id de tvFeatures().apps), cambia a una
     * entrada (`source`) o escribe `text`. Son acciones: cada una sale tal cual.
     */
    tv(id, { key = null, app = null, source = null, text = null } = {}) {
      const v = state.tvs[id];
      if (!v) return;
      if (key && !TV_KEYS.includes(key)) return;
      if (!tvCommands(id)) {
        const patch = demoTV(id, { key, app, source });
        if (writeTV(id, patch)) emit({ type: 'tv', id, key });
        else if (key) emit({ type: 'tv', id, key });
        return;
      }
      const send = {};
      if (key) send.key = key;
      if (app) send.app = app;
      if (source != null) send.source = String(source);
      if (text) send.text = String(text);
      if (!Object.keys(send).length) return;
      // Lo que la tele informará de todos modos, mostrado al instante.
      const guess = {};
      if (key === 'power') guess.on = !v.on;
      if (key === 'mute') guess.muted = !v.muted;
      if (key === 'playpause' && v.playing) guess.playing = v.playing === 'playing' ? 'paused' : 'playing';
      if (app) { const a = store.tvFeatures(id).apps.find((x) => x.id === app); Object.assign(guess, { on: true, appId: app, app: a?.name || app, title: null }); }
      if (source != null) guess.source = String(source);
      const before = Object.fromEntries(Object.keys(guess).map((k) => [k, v[k]]));
      if (writeTV(id, guess, { remote: true })) emit({ type: 'tv', id, key });
      else if (key) emit({ type: 'tv', id, key });
      if (isNative) {
        call('command', { kind: 'tv', id, patch: send, state: { ...v } }).catch((error) => {
          if (writeTV(id, before, { remote: true })) emit({ type: 'tv', id, reverted: true });
          store.onDeviceError?.(id, error.message);
        });
      }
    },

    /* ---------- robots aspiradores ---------- */

    /** Lo que el panel puede ofrecer para este aspirador. Uno de demostración puede hacerlo todo, en las habitaciones del plano. */
    vacuumFeatures(id) {
      const cfg = vacuumCfg.get(id);
      if (!cfg) return { fans: [], mops: [], locate: false, stop: false, rooms: [] };
      const planRooms = vacuumRooms(id).map((rid) => ({ id: rid, name: config.rooms.find((r) => r.id === rid)?.name || rid, plan: rid }));
      if (!vacuumCommands(id)) return { fans: VACUUM_FANS, mops: VACUUM_MOPS, locate: true, stop: true, rooms: planRooms, mapAvailable: false, map: null };
      const f = vacuumFeatures[id] || {};
      // Las habitaciones propias de un aspirador real, emparejadas con las del plano por nombre donde coinciden, para que el robot
      // en la vista 3D conduzca a la correcta.
      const byName = new Map(config.rooms.filter((r) => r.level === cfg.level).map((r) => [r.name.trim().toLowerCase(), r.id]));
      return {
        fans: f.fans ?? VACUUM_FANS,
        mops: f.mops ?? [],
        locate: f.locate ?? true,
        stop: f.stop ?? true,
        rooms: (f.rooms || []).map((r) => ({ id: String(r.id), name: r.name || String(r.id), plan: byName.get(String(r.name || '').trim().toLowerCase()) || null })),
        // Mapa en solo lectura (Roborock): se pide al abrirlo, no en cada sondeo.
        mapAvailable: Boolean(f.mapAvailable),
        map: f.map && Array.isArray(f.map.rows) ? f.map : null,
      };
    },

    isDemoVacuum(id) { return vacuumCfg.has(id) && !vacuumCommands(id); },

    /** La vista 3D midió cuánto tarda el robot en conducir a casa desde donde está. */
    setReturnTime(id, seconds) { if (Number.isFinite(seconds)) returnTimes[id] = Math.max(2, seconds); },

    /**
     * Dice a un aspirador que limpie (`clean`: todas sus habitaciones, o `rooms`: ids de vacuumFeatures().rooms),
     * pause (`pause`), pare (`stop`), vuelva a casa (`dock`) o pite (`locate`); `fan` / `mop` solos cambian su potencia.
     */
    vacuum(id, { action = null, rooms = null, fan = null, mop = null, map = false } = {}) {
      const v = state.vacuums[id];
      if (!v) return;
      const now = Date.now();
      const patch = {};
      const send = {};
      if (fan && VACUUM_FANS.includes(fan)) { patch.fan = fan; send.fan = fan; }
      if (mop && VACUUM_MOPS.includes(mop)) { patch.mop = mop; send.mop = mop; }
      if (action) send.action = action;
      if (map) send.map = true; // pedir el mapa actual; no cambia nada en el robot
      const feature = store.vacuumFeatures(id);
      if (action === 'clean') {
        const picked = rooms?.length ? feature.rooms.filter((r) => rooms.includes(r.id)) : null;
        if (picked) send.rooms = picked.map((r) => r.id);
        const planRooms = picked ? picked.map((r) => r.plan).filter(Boolean) : vacuumRooms(id);
        // Pausado en mitad de una limpieza: sigue con ella.
        const resume = v.status === 'paused' && v.job && !rooms?.length;
        const job = resume ? { ...v.job, since: now, phase: 'clean' }
          : { rooms: planRooms.length ? planRooms : vacuumRooms(id), done: 0, since: now, phase: 'clean' };
        Object.assign(patch, { status: 'cleaning', error: null, job }, resume ? {} : { area: 0, time: 0 });
      } else if (action === 'pause' || action === 'stop') {
        const done = v.job?.since ? v.job.done + (now - v.job.since) / 1000 : v.job?.done ?? 0;
        Object.assign(patch, { status: action === 'pause' ? 'paused' : 'idle', job: v.job ? { ...v.job, done, since: null } : null });
      } else if (action === 'dock') {
        if (v.status !== 'docked' && v.status !== 'charging') {
          const done = v.job?.since ? v.job.done + (now - v.job.since) / 1000 : v.job?.done ?? 0;
          const job = v.job || { rooms: [], done: 0 };
          Object.assign(patch, { status: 'returning', job: { ...job, done, since: now, phase: 'return', from: done } });
        }
      } else if (action === 'locate') {
        emit({ type: 'vacuum', id, locate: true });
      }
      const before = Object.fromEntries(Object.keys(patch).map((k) => [k, v[k]]));
      if (writeVacuum(id, patch)) emit({ type: 'vacuum', id });
      if (vacuumCommands(id) && Object.keys(send).length) {
        // Los comandos del aspirador son acciones, no ajustes: cada uno sale tal cual.
        if (isNative) {
          call('command', { kind: 'vacuum', id, patch: send, state: { ...v } }).catch((error) => {
            if (writeVacuum(id, before, { remote: true })) emit({ type: 'vacuum', id, reverted: true });
            store.onDeviceError?.(id, error.message);
          });
        }
      }
    },

    setLight(id, patch) {
      if (writeLight(id, patch)) { state.scene = null; emit({ type: 'light', id }); noticeMotion('light', id); }
    },
    toggleLight(id) { store.setLight(id, { on: !state.lights[id].on }); },

    setAllLights(on) {
      let any = false;
      for (const id of Object.keys(state.lights)) any = writeLight(id, { on }) || any;
      if (any) { state.scene = null; emit({ type: 'bulk' }); }
    },

    isDemoBoiler(id) { return boilerCfg.has(id) && !boilerCommands(id); },

    /** Encendido y consigna de una caldera. Encender ya viene confirmado de la interfaz. */
    setBoiler(id, patch) {
      const wasOn = state.boilers[id]?.on;
      if (writeBoiler(id, patch)) { emit({ type: 'boiler', id }); if (state.boilers[id].on !== wasOn) noticeMotion('boiler', id); }
    },

    setAC(id, patch) {
      const wasOn = state.acs[id]?.on;
      if (writeAC(id, patch)) { emit({ type: 'ac', id }); if (state.acs[id].on !== wasOn) noticeMotion('ac', id); }
    },

    /** Minutos hasta que el temporizador de este aire lo apague (redondeado hacia arriba), o 0 sin ninguno. */
    timerLeft(id, now = Date.now()) {
      const a = state.acs[id];
      if (!a?.on || !a.timerEnd || a.timerEnd <= now) return 0;
      return Math.ceil((a.timerEnd - now) / 60000);
    },

    /** Apaga este aire en `minutes` (se enciende si estaba apagado); 0 cancela el temporizador. */
    setTimer(id, minutes) {
      const m = clamp(Math.round(Number(minutes) || 0), 0, AC_TIMER_MAX);
      if (!m) { store.setAC(id, { timerEnd: null }); return; }
      store.setAC(id, { on: true, timerEnd: Date.now() + m * 60000 });
    },

    /** Cada temporizador en marcha, para el lado nativo (un iPhone avisa a la persona cuando uno se agota). */
    timers() {
      return Object.entries(state.acs)
        .filter(([, a]) => a.on && a.timerEnd)
        .map(([id, a]) => ({ id, name: acCfg.get(id)?.name || id, end: a.timerEnd, state: { ...a, on: false } }));
    },

    /** True mientras una escena está en vigor: una escena de encendido/apagado mientras alguna lámpara que enciende esté encendida. */
    sceneActive(sceneId) {
      const scene = config.scenes.find((s) => s.id === sceneId);
      if (!scene?.toggle) return state.scene === sceneId;
      return sceneTargets(scene).some((id) => state.lights[id]?.on);
    },

    applyScene(sceneId) {
      const scene = config.scenes.find((s) => s.id === sceneId);
      if (!scene) return;
      // Una escena de encendido/apagado ("Living room") por segunda vez apaga otra vez sus lámparas (y aires).
      if (scene.toggle && store.sceneActive(sceneId)) {
        for (const id of sceneTargets(scene)) writeLight(id, { on: false });
        for (const id of sceneTargets(scene, 'acs')) writeAC(id, { on: false });
        if (state.scene === sceneId) state.scene = null;
        emit({ type: 'bulk' });
        return;
      }
      for (const id of Object.keys(state.lights)) {
        const patch = { ...(scene.lights['*'] || {}), ...(scene.lights[id] || {}) };
        // Una escena que fija una temperatura de blanco no debe ser anulada por un color viejo.
        if (!('color' in patch) && 'temp' in patch) patch.color = null;
        writeLight(id, patch);
      }
      for (const id of Object.keys(state.acs)) {
        const patch = { ...(scene.acs['*'] || {}), ...(scene.acs[id] || {}) };
        if (Object.keys(patch).length) writeAC(id, patch);
      }
      // Una escena puede encender o apagar teles y fijar su volumen; una que nombra una app la abre.
      for (const id of Object.keys(state.tvs)) {
        const { app, ...patch } = { ...(scene.tvs?.['*'] || {}), ...(scene.tvs?.[id] || {}) };
        if (!tvCommands(id) && patch.on === true && !state.tvs[id].on && !app) Object.assign(patch, demoTV(id, { app: 'youtube' }));
        if (Object.keys(patch).length) writeTV(id, patch);
        if (app && (patch.on !== false)) setTimeout(() => store.tv(id, { app }), tvCommands(id) && patch.on ? 4000 : 0);
      }
      state.scene = sceneId;
      emit({ type: 'bulk', scene: sceneId });
    },

    /** Informa del estado otra vez, para una vista que acaba de arrancar. */
    share() { post('state', shared()); },

    // El estado de otra vista de esta casa (ver emit). Nada va a los dispositivos:
    // la vista donde se hizo el cambio ya lo ha enviado.
    adopt(other) {
      let any = false;
      for (const [id, s] of Object.entries(other.lights || {})) any = writeLight(id, s, { remote: true }) || any;
      for (const [id, s] of Object.entries(other.acs || {})) any = writeAC(id, s, { remote: true }) || any;
      for (const [id, s] of Object.entries(other.boilers || {})) any = writeBoiler(id, s, { remote: true }) || any;
      for (const [id, s] of Object.entries(other.cameras || {})) any = writeCamera(id, s, { remote: true }) || any;
      for (const [id, s] of Object.entries(other.tvs || {})) any = writeTV(id, s, { remote: true }) || any;
      // Los aspiradores de otra vista se copian tal cual, trabajo incluido (writeVacuum reiniciaría un trabajo).
      for (const [id, s] of Object.entries(other.vacuums || {})) {
        if (state.vacuums[id] && JSON.stringify(state.vacuums[id]) !== JSON.stringify(s)) { Object.assign(state.vacuums[id], s); any = true; }
      }
      if (typeof other.festive === 'boolean' && other.festive !== state.festive) { state.festive = other.festive; any = true; }
      if (other.modos && typeof other.modos === 'object') {
        const niebla = other.modos.niebla === true;
        const festividad = typeof other.modos.festividad === 'string' ? other.modos.festividad : null;
        if (niebla !== state.modos.niebla || festividad !== state.modos.festividad) {
          state.modos = { niebla, festividad };
          any = true;
        }
      }
      for (const [id, s] of Object.entries(other.objetos || {})) {
        if (state.objetos[id] && state.objetos[id].online !== (s?.online ?? null)) {
          state.objetos[id].online = s?.online ?? null; any = true;
        }
      }
      if (other.datos && typeof other.datos === 'object'
        && JSON.stringify(datosPorId) !== JSON.stringify(other.datos)) {
        for (const id of Object.keys(datosPorId)) delete datosPorId[id];
        Object.assign(datosPorId, other.datos);
        any = true;
      }
      const scene = other.scene ?? null;
      if (scene !== state.scene) { state.scene = scene; any = true; }
      if (any) emit({ type: 'bulk', remote: true, adopted: true, source: other.source || null });
    },

    // Estado informado por dispositivos reales (proveedor nativo). Nunca se devuelve como comando.
    applyRemote(update) {
      let any = false;
      // Primero el blanco declarado: el estado que llega en la misma actualización ya se
      // limita a él, no al rango anterior.
      for (const [id, f] of Object.entries(update.lightFeatures || {})) {
        if (!state.lights[id] || JSON.stringify(lightFeatures[id]) === JSON.stringify(f)) continue;
        lightFeatures[id] = f;
        any = true;
      }
      for (const [id, patch] of Object.entries(update.lights || {})) any = writeLight(id, patch, { remote: true }) || any;
      for (const [id, patch] of Object.entries(update.acs || {})) any = writeAC(id, patch, { remote: true }) || any;
      for (const [id, patch] of Object.entries(update.boilers || {})) any = writeBoiler(id, patch, { remote: true }) || any;
      for (const [id, patch] of Object.entries(update.cameras || {})) any = writeCamera(id, patch, { remote: true }) || any;
      for (const [id, patch] of Object.entries(update.vacuums || {})) any = writeVacuum(id, patch, { remote: true }) || any;
      for (const [id, patch] of Object.entries(update.tvs || {})) {
        // Una tele apagada o fuera de alcance no muestra nada: lo último que reprodujo es historia.
        const p = patch.on === false || patch.online === false ? { app: null, appId: null, title: null, playing: null, ...patch } : patch;
        any = writeTV(id, p, { remote: true }) || any;
      }
      for (const [id, f] of Object.entries(update.tvFeatures || {})) {
        if (!state.tvs[id] || JSON.stringify(tvFeatures[id]) === JSON.stringify(f)) continue;
        tvFeatures[id] = f;
        any = true;
      }
      for (const [id, f] of Object.entries(update.vacuumFeatures || {})) {
        if (!state.vacuums[id] || JSON.stringify(vacuumFeatures[id]) === JSON.stringify(f)) continue;
        vacuumFeatures[id] = f;
        any = true;
      }
      for (const [id, f] of Object.entries(update.cameraFeatures || {})) {
        if (!state.cameras[id] || JSON.stringify(cameraFeatures[id]) === JSON.stringify(f)) continue;
        cameraFeatures[id] = f;
        any = true;
      }
      for (const [id, f] of Object.entries(update.features || {})) {
        if (!state.acs[id] || JSON.stringify(features[id]) === JSON.stringify(f)) continue;
        features[id] = f;
        any = true;
      }
      // Objetos puerta/ducha/sensor: solo en línea o no, si la cuenta lo dice.
      for (const [id, patch] of Object.entries(update.objetos || {})) {
        if (!state.objetos[id]) continue;
        const online = typeof patch?.online === 'boolean' ? patch.online : null;
        if (state.objetos[id].online !== online) { state.objetos[id].online = online; any = true; }
      }
      // Datos en su sitio de cualquier objeto del plano (puerta, ducha,
      // sensor, y también luz/aire/cámara si su capacidad los da): el
      // lado nativo los construye desde capacidades unificadas, nunca
      // desde el proveedor en crudo. Sin datos, se retira el bloque:
      // un histórico viejo no se queda enseñado como si fuera de hoy.
      for (const [id, datos] of Object.entries(update.datos || {})) {
        const limpio = datos && typeof datos === 'object' ? datos : null;
        if (JSON.stringify(datosPorId[id] ?? null) === JSON.stringify(limpio)) continue;
        if (limpio) datosPorId[id] = limpio; else delete datosPorId[id];
        any = true;
      }
      if (any) emit({ type: 'bulk', remote: true });
    },
  };

  // Los temporizadores de apagado automático, comprobados cada segundo. Un temporizador que se agotó mientras la app estaba fuera
  // se dispara en cuanto vuelve (hasta TIMER_GRACE tarde). El panel muestra minutos, así que solo
  // se le avisa cuando pasa un minuto.
  let shownMinutes = '';
  if (timers) setInterval(() => {
    const now = Date.now();
    for (const [id, a] of Object.entries(state.acs)) {
      if (!a.timerEnd || a.timerEnd > now) continue;
      if (a.on && now - a.timerEnd < TIMER_GRACE) {
        const before = store.source;
        store.source = 'Timer';
        try { store.setAC(id, { on: false }); } finally { store.source = before; }
        store.onTimerFired?.(id);
      } else {
        store.setAC(id, { timerEnd: null });
      }
    }
    const minutes = Object.keys(state.acs).map((id) => store.timerLeft(id, now)).join();
    if (minutes !== shownMinutes) {
      shownMinutes = minutes;
      for (const fn of listeners) fn({ type: 'tick' });
    }
  }, 1000);

  // La batería, el reloj y el camino a casa de un aspirador de demostración, una vez por segundo (solo la vista que ejecuta temporizadores:
  // la isla adopta lo que decide el panel).
  if (timers && vacuumCfg.size) setInterval(tickVacuums, 1000);

  // Sin sensores reales la temperatura de la habitación se simula: deriva hacia el
  // punto de consigna mientras un aire funciona y de vuelta hacia el ambiente exterior cuando está apagado.
  setInterval(() => {
    let any = false;
    for (const [id, a] of Object.entries(state.acs)) {
      const cfg = acCfg.get(id);
      if (cfg.tuya?.sensorId || cfg.sensor?.id || cfg.link?.id) continue; // un sensor o aparato real informa de esta habitación
      const ambient = Math.min(config.outdoorTemp - 2, 27);
      const goal = a.on && a.mode !== 'fan' ? a.target : ambient;
      const step = a.on ? 0.2 : 0.1;
      const next = Math.abs(goal - a.roomTemp) <= step ? goal : a.roomTemp + Math.sign(goal - a.roomTemp) * step;
      if (next !== a.roomTemp) { a.roomTemp = Math.round(next * 10) / 10; any = true; }
    }
    if (any) { for (const fn of listeners) fn({ type: 'tick' }); persist(); }
  }, 3000);

  return store;
}
