// Carga y normaliza un plano ("home.json"). Todo lo que la escena 3D y la interfaz
// saben del piso viene de este único documento, así que cambiar el archivo cambia la casa.
import { t, tc } from './i18n.js';

const LIGHT_TYPES = ['ceiling', 'pendant', 'spots', 'floor', 'table', 'strip'];
const WALLS = ['north', 'south', 'east', 'west'];

export class ConfigError extends Error {}

export const LIGHT_KINDS = LIGHT_TYPES;

// Una lámpara o un aire acondicionado es real cuando está vinculado a un dispositivo de una plataforma conectada:
// `link: { service, id }` (Home Assistant, Philips Hue, Homebridge, Apple Home) o, para Smart Life,
// `tuya: { deviceId }`. El `sensor: { service, id }` de un aire es un termómetro para su habitación.
// Una cámara puede indicar en su lugar su propia emisión: `stream: { url }` (HLS, MJPEG o una captura JPEG).
export const LINK_FIELDS = ['tuya', 'link', 'sensor', 'stream'];

export function linkOf(d) {
  if (d?.link?.service && d.link.id) return { service: d.link.service, id: d.link.id };
  if (d?.tuya?.deviceId) return { service: 'smartlife', id: d.tuya.deviceId };
  return null;
}

/** La dirección de emisión propia de una cámara, cuando la tiene (una cámara IP vinculada por su URL). */
export const streamOf = (d) => (typeof d?.stream?.url === 'string' && /^https?:\/\//i.test(d.stream.url.trim()) ? d.stream.url.trim() : null);

export const isLinked = (d) => Boolean(linkOf(d) || streamOf(d));

/** Las plataformas a las que House Control puede vincularse, en el orden en que las lista el editor. */
export const SERVICES = {
  smartlife: { name: 'Smart Life', short: 'Smart Life' },
  homeassistant: { name: 'Home Assistant', short: 'Home Assistant' },
  hue: { name: 'Philips Hue', short: 'Hue' },
  homebridge: { name: 'Homebridge', short: 'Homebridge' },
  homekit: { name: 'Apple Home', short: 'Apple Home' },
  roborock: { name: 'Roborock', short: 'Roborock' },
  tv: { name: t('TVs'), short: t('TV') },
};
export const FLOOR_KINDS = ['oak', 'walnut', 'tile', 'stone'];

// Navidad: un enchufe inteligente (o una guirnalda inteligente) puede parecer un árbol de Navidad o una
// guirnalda. Para todo lo demás ambos son lámparas —escenas, widgets, los dispositivos detrás— y las
// apps antiguas, que no conocen `tree` / `garland`, muestran el `type` de lámpara con el que se guardaron.
export const TREE_STYLES = ['classic', 'slim', 'full', 'spiral'];
export const TREE_COLORS = ['green', 'blue', 'frosted', 'white', 'silver', 'gold'];
export const TREE_ORNAMENTS = ['classic', 'silver', 'candy', 'rainbow', 'none'];
export const TREE_TOPPERS = ['star', 'snowflake', 'none'];
export const GARLAND_STYLES = ['swag', 'straight', 'curtain'];
// De qué color son las bombillas y qué hacen. Cambiarlo es cosa del panel, como el color de una
// lámpara; el plano solo dice con qué empieza un árbol o una guirnalda.
export const FESTIVE_PALETTES = ['multi', 'warm', 'cool', 'blue', 'icy', 'red', 'green', 'purple'];
export const FESTIVE_EFFECTS = ['steady', 'twinkle', 'chase', 'fade'];
// Cuánto de ancho es un árbol de cada estilo, para su altura, cuando el plano no lo dice.
const TREE_WIDTH = { classic: 0.6, slim: 0.36, full: 0.78, spiral: 0.5 };

const pick = (value, list, fallback) => (list.includes(value) ? value : fallback);

/** La temporada navideña, de mediados de noviembre al Año Nuevo viejo ortodoxo y unos días después. */
export function christmasSeason(now = new Date()) {
  const m = now.getMonth();
  const d = now.getDate();
  return (m === 10 && d >= 15) || m === 11 || (m === 0 && d <= 20);
}

// Las festividades con modo propio, además de Navidad: Reyes, Año Nuevo
// europeo, Año Nuevo chino, Carnaval y San Juan. Cada una se ofrece en su
// temporada (su botón vive tras las escenas, como el de Navidad) y viste la
// casa y su calle; fuera de temporada no estorba.
export const FESTIVIDADES = ['reyes', 'anonuevo', 'chino', 'carnaval', 'sanjuan', 'orgullo', 'ochoeme'];

// Año Nuevo chino (primer día lunar) 2025–2035; su temporada llega hasta
// la Fiesta de los Farolillos, quince días después.
const ANO_NUEVO_CHINO = {
  2025: [0, 29], 2026: [1, 17], 2027: [1, 6], 2028: [0, 26], 2029: [1, 13],
  2030: [1, 3], 2031: [0, 23], 2032: [1, 11], 2033: [0, 31], 2034: [1, 19],
  2035: [1, 8],
};

// Domingo de Pascua (computus gregoriano): el Carnaval es la semana antes
// del Miércoles de Ceniza, 46 días antes.
function pascua(ano) {
  const a = ano % 19; const b = Math.floor(ano / 100); const c = ano % 100;
  const d = Math.floor(b / 4); const e = b % 4;
  const f = Math.floor((b + 8) / 25); const g = Math.floor((b - f + 1) / 3);
  const h = (19 * a + b - d - g + 15) % 30;
  const i = Math.floor(c / 4); const k = c % 4;
  const l = (32 + 2 * e + 2 * i - h - k) % 7;
  const m = Math.floor((a + 11 * h + 22 * l) / 451);
  const mes = Math.floor((h + l - 7 * m + 114) / 31) - 1;
  const dia = ((h + l - 7 * m + 114) % 31) + 1;
  return new Date(ano, mes, dia);
}

const DIA = 86_400_000;
const entre = (now, desde, hasta) => now >= desde && now <= hasta;

/** ¿Es temporada de esta festividad? Ventanas generosas, como la navideña. */
export function temporadaFestividad(id, now = new Date()) {
  const ano = now.getFullYear();
  const m = now.getMonth();
  const d = now.getDate();
  switch (id) {
    case 'reyes': // cabalgata y mañana de Reyes, con unos días de margen
      return (m === 11 && d >= 26) || (m === 0 && d <= 7);
    case 'anonuevo':
      return (m === 11 && d >= 28) || (m === 0 && d <= 2);
    case 'chino': {
      for (const y of [ano - 1, ano, ano + 1]) {
        const fecha = ANO_NUEVO_CHINO[y];
        if (!fecha) continue;
        const inicio = new Date(y, fecha[0], fecha[1]);
        if (entre(now, new Date(inicio - 7 * DIA), new Date(+inicio + 15 * DIA))) return true;
      }
      return false;
    }
    case 'carnaval': {
      const ceniza = new Date(+pascua(ano) - 46 * DIA);
      return entre(now, new Date(+ceniza - 9 * DIA), new Date(+ceniza + 1 * DIA));
    }
    case 'sanjuan': // la noche del 23 al 24 de junio, con su semana
      return m === 5 && d >= 18 && d <= 25;
    case 'orgullo': // Orgullo LGTBIQ+: todo junio, con el 28 en el centro
      return m === 5;
    case 'ochoeme': // 8M, Día Internacional de las Mujeres
      return (m === 2 && d >= 1 && d <= 12) || (m === 1 && d >= 26);
    default:
      return false;
  }
}

/** El aspecto festivo de una lámpara, normalizado, o null para una lámpara normal. `H` es el techo de su habitación. */
function festiveOf(l, H) {
  if (l.tree && typeof l.tree === 'object') {
    const t = l.tree;
    const style = pick(t.style, TREE_STYLES, 'classic');
    const height = clampNum(t.height, 0.4, Math.max(0.6, H - 0.1), Math.min(1.8, H - 0.3));
    return {
      kind: 'tree',
      style,
      height,
      width: clampNum(t.width, 0.25, 3, Math.round(height * TREE_WIDTH[style] * 100) / 100),
      color: pick(t.color, TREE_COLORS, 'green'),
      ornaments: pick(t.ornaments, TREE_ORNAMENTS, style === 'spiral' ? 'none' : 'classic'),
      topper: pick(t.topper, TREE_TOPPERS, 'star'),
      gifts: t.gifts !== false,
      lights: pick(t.lights, FESTIVE_PALETTES, 'multi'),
      effect: pick(t.effect, FESTIVE_EFFECTS, 'twinkle'),
    };
  }
  if (l.garland && typeof l.garland === 'object') {
    const g = l.garland;
    return {
      kind: 'garland',
      style: pick(g.style, GARLAND_STYLES, 'swag'),
      // A lo largo de la pared de la que cuelga; cuánto cae en una cortina de luces.
      length: clampNum(l.length, 0.4, 20, 2.4),
      drop: clampNum(g.drop, 0.2, Math.max(0.3, H - 0.4), Math.min(1.1, H * 0.45)),
      lights: pick(g.lights, FESTIVE_PALETTES, 'warm'),
      effect: pick(g.effect, FESTIVE_EFFECTS, 'steady'),
    };
  }
  return null;
}

/** Dónde va un enchufe en `pos`: en la pared más cercana de `room`, mirando hacia dentro. `rot` gira
 *  el frente del modelo (+z) hacia la habitación; `inset` es la mitad del grosor de la pared, para que la placa
 *  toque la cara de la pared (las paredes exteriores son más gruesas que las de entre dos habitaciones). */
export function wallMount(room, rooms, [x, z]) {
  const walls = [
    { d: z - room.z, pos: [x, room.z], rot: 0, n: [0, 1] },
    { d: room.z + room.d - z, pos: [x, room.z + room.d], rot: 180, n: [0, -1] },
    { d: x - room.x, pos: [room.x, z], rot: 90, n: [1, 0] },
    { d: room.x + room.w - x, pos: [room.x + room.w, z], rot: -90, n: [-1, 0] },
  ];
  const wall = walls.reduce((a, b) => (b.d < a.d ? b : a));
  const along = wall.n[0] ? 1 : 0; // la coordenada que corre a lo largo de la pared
  const lo = along ? room.z : room.x;
  const hi = along ? room.z + room.d : room.x + room.w;
  const p = [...wall.pos];
  p[along] = Math.min(hi - 0.15, Math.max(lo + 0.15, p[along]));
  // Interior cuando otra habitación de la misma planta está justo detrás de esta pared en ese punto.
  const behind = [p[0] - wall.n[0] * 0.1, p[1] - wall.n[1] * 0.1];
  const interior = rooms.some((r) => r !== room && r.level === room.level
    && behind[0] > r.x && behind[0] < r.x + r.w && behind[1] > r.z && behind[1] < r.z + r.d);
  const inset = (interior ? 0.05 : 0.1) + 0.002;
  return { pos: [p[0] + wall.n[0] * inset, p[1] + wall.n[1] * inset], rot: wall.rot, interior, out: [-wall.n[0], -wall.n[1]] };
}

// Una casa de varias plantas las lista en "levels", de la más baja a la más alta: [{ id, name, wallHeight? }].
// Las habitaciones, los muebles y las aberturas dicen en cuál están con "level"; las lámparas y los aires, en la de
// su habitación. Sin "levels" (o sin "level" en un elemento) todo está en la primera.
export const SLAB = 0.3; // grosor del suelo entre dos plantas, en metros

export function levelsOf(raw) {
  const list = Array.isArray(raw?.levels) ? raw.levels.filter((l) => l && typeof l.id === 'string' && l.id) : [];
  return list.length ? list : [{ id: 'main', name: t('Ground floor') }];
}

// Las casas de demostración que vienen con la app (web/public/plans) están escritas en inglés. Al mostrarse en
// otro idioma, sus nombres también (tc('demo', …), claves tomadas de esos archivos por
// tools/l10n/web-keys.mjs); el plano propio de una persona ("custom") nunca se traduce.
export const DEMO_PLANS = ['home', 'studio', 'house'];

function translateDemo(raw) {
  const plan = structuredClone(raw);
  const name = (item) => { if (item && typeof item.name === 'string') item.name = tc('demo', item.name); }; // l10n-dynamic
  name(plan);
  for (const key of ['levels', 'rooms', 'lights', 'acs', 'boilers', 'cameras', 'vacuums', 'tvs', 'objetos', 'scenes']) if (Array.isArray(plan[key])) plan[key].forEach(name);
  return plan;
}

// El plano tal como está escrito en el disco (el editor trabaja con esta forma).
export async function loadRawConfig() {
  const boot = window.__HOUSE_BOOT__;
  // La app nativa entrega el plano mismo para la casa propia de la persona (y para una demostración que
  // abre el editor del iPhone); `plan` dice cuál es.
  if (boot?.config) return DEMO_PLANS.includes(boot.plan) ? translateDemo(boot.config) : boot.config;
  const plan = (boot?.plan !== 'custom' && boot?.plan) || new URLSearchParams(location.search).get('plan') || 'home';
  const res = await fetch(`./plans/${plan}.json`);
  if (!res.ok) throw new ConfigError(t('Plan "{plan}" not found (HTTP {status})', { plan, status: res.status }));
  let json;
  try {
    json = await res.json();
  } catch (e) {
    throw new ConfigError(t('Plan "{plan}" is not valid JSON: {error}', { plan, error: e.message }));
  }
  return DEMO_PLANS.includes(plan) ? translateDemo(json) : json;
}

export async function loadConfig() {
  return normalize(await loadRawConfig());
}

function need(cond, msg) {
  if (!cond) throw new ConfigError(msg);
}

const clampNum = (v, lo, hi, fallback) => (Number.isFinite(v) ? Math.min(hi, Math.max(lo, v)) : fallback);

// El nombre de la casa nunca es su dirección. Un plano puede guardar la dirección aparte
// ("address" / "direccion", también dentro de "building" o "catastro") para saber dónde está,
// pero eso no se muestra como nombre: si "name" es esa dirección —o parece una dirección
// postal española, p. ej. «Calle del Sol 12» heredada de una importación— se muestra «Mi casa»
// hasta que la persona le ponga un nombre. La dirección en sí no sale de normalize().
const ADDRESS_HEAD = /^((calle|avenida|plaza|paseo|camino|carretera|ronda|traves[ií]a|urbanizaci[oó]n|barrio|partida|pol[ií]gono)\b|(c\/|avda\.|av\.|pza\.|ctra\.|urb\.))/i;
export function looksLikeAddress(value) {
  const s = typeof value === 'string' ? value.trim() : '';
  return Boolean(s) && ADDRESS_HEAD.test(s) && /\d/.test(s);
}
const addressesOf = (raw) => [raw?.address, raw?.direccion, raw?.building?.address, raw?.building?.direccion,
  raw?.catastro?.address, raw?.catastro?.direccion]
  .filter((a) => typeof a === 'string' && a.trim()).map((a) => a.trim().toLowerCase());
export function homeDisplayName(raw) {
  const name = typeof raw?.name === 'string' ? raw.name.trim() : '';
  if (!name || looksLikeAddress(name) || addressesOf(raw).includes(name.toLowerCase())) return t('My home');
  return name;
}
/** Un nombre suelto (menú de casas) con la misma regla: una dirección no se enseña como nombre. */
export const safeHomeName = (name) => (typeof name === 'string' && name.trim() && !looksLikeAddress(name) && !/^[0-9a-f]{8}-[0-9a-f-]{27,}$/i.test(name.trim()) ? name.trim() : t('My home'));

// Dónde está la vivienda dentro de su edificio, todo opcional:
//   "building": { "floor": 4, "floors": 7, "height": 21.5, "floorHeight": 2.9, "lat": …, "lon": … }
// `floor` es la planta de la vivienda sobre la calle (0 = baja, 4 = cuarta; también se aceptan
// "dwellingFloor" / "floorNumber" / "planta" sueltos en el plano, y "buildingFloors" /
// "buildingHeight" / "alturaEdificio"). Sin estos datos la vivienda se apoya en el suelo, como
// siempre; con una planta alta el entorno 3D baja el edificio hasta la calle en vez de poner
// un suelo genérico bajo la vivienda (three/house.js). `baseElevation` es la altura de la
// losa de la vivienda sobre la calle, en metros.
export function buildingOf(raw, wallHeight = 2.6) {
  const b = raw?.building && typeof raw.building === 'object' ? raw.building : {};
  const num = (...values) => values.find((v) => Number.isFinite(v));
  const floorHeight = clampNum(num(b.floorHeight, raw?.floorHeight), 2.2, 6, wallHeight + SLAB);
  const height = clampNum(num(b.height, raw?.buildingHeight, raw?.alturaEdificio), 0, 400, null);
  const floors = Math.round(clampNum(num(b.floors, raw?.buildingFloors, raw?.plantasEdificio),
    1, 200, height ? Math.max(1, Math.round(height / floorHeight)) : null));
  const floor = Math.round(clampNum(num(b.floor, raw?.dwellingFloor, raw?.floorNumber, raw?.planta),
    0, 200, 0));
  // Con altura total pero sin planta, la vivienda sigue en la baja: la altura solo acota el edificio.
  const baseElevation = floor > 0 ? Math.min(floor * floorHeight, height ? Math.max(0, height - floorHeight) : Infinity) : 0;
  // Coordenadas de la vivienda, si el plano las trae ("building": {"lat": …, "lon": …}, o
  // "location" / "catastro" con lat/lon): con ellas la calle de una planta alta es la
  // cartografía real de Carto/OSM; sin ellas no se inventa ningún suelo (three/house.js).
  const loc = [b, raw?.location, raw?.catastro].find((o) => o && Number.isFinite(o.lat) && Number.isFinite(o.lon));
  const lat = loc && Math.abs(loc.lat) <= 85 ? loc.lat : null;
  const lon = loc && Math.abs(loc.lon) <= 180 ? loc.lon : null;
  // Cómo se ve la casa con dirección: «realista» en su edificio, a su planta sobre la
  // calle real, o «suelo» a ras de tierra como siempre. Lo elige la persona al poner
  // la dirección (building.modo / entorno.modo); sin elección, una planta alta se ve
  // en su edificio y una baja a ras de tierra, que es lo de siempre.
  const modoPedido = b.modo || raw?.entorno?.modo || raw?.modoEntorno;
  const modo = modoPedido === 'suelo' || modoPedido === 'realista'
    ? modoPedido : (floor > 0 ? 'realista' : 'suelo');
  return {
    floor, floors: floors || null, height, floorHeight, lat, lon, modo,
    // A ras de tierra la losa vuelve al suelo aunque la vivienda esté en un cuarto.
    baseElevation: modo === 'suelo' ? 0 : baseElevation,
    alturaSobreCalle: baseElevation,
  };
}

// El entorno público guardado en el plano al poner la dirección (plan["entorno"],
// Catastro.swift): calle real de CartoCiudad/OSM, parcela y edificios del Catastro
// con sus locales, vecinos y árboles, en metros desde el centro. Aquí se mapea al
// sistema del plano: el contorno del edificio se encaja sobre la caja de las
// habitaciones (modelo bruto, no topografía) y todo lo demás sigue esa misma
// transformación, así la calle y los vecinos caen donde caen respecto a la casa.
// Sin entorno o a ras de tierra no hay nada que dibujar fuera.
export function entornoOf(raw, bounds) {
  const e = raw?.entorno;
  if (!e || typeof e !== 'object') return null;
  const pts = (v) => (Array.isArray(v) ? v.filter((p) => Array.isArray(p)
    && Number.isFinite(p[0]) && Number.isFinite(p[1])).slice(0, 300) : []);
  const edificio = pts(e.edificio?.contornoMetros);
  const referencia = edificio.length >= 3 ? edificio : pts(e.parcelaMetros);
  if (referencia.length < 3 || !bounds) return null;
  const xs = referencia.map((p) => p[0]);
  const zs = referencia.map((p) => p[1]);
  const minX = Math.min(...xs); const maxX = Math.max(...xs);
  const minZ = Math.min(...zs); const maxZ = Math.max(...zs);
  const escalaX = (bounds.maxX - bounds.minX) / Math.max(1, maxX - minX);
  const escalaZ = (bounds.maxZ - bounds.minZ) / Math.max(1, maxZ - minZ);
  const escala = Math.min(escalaX, escalaZ);
  if (!Number.isFinite(escala) || escala <= 0) return null;
  const cxE = (minX + maxX) / 2; const czE = (minZ + maxZ) / 2;
  const cxP = (bounds.minX + bounds.maxX) / 2;
  const czP = (bounds.minZ + bounds.maxZ) / 2;
  const mapa = (p) => [cxP + (p[0] - cxE) * escala, czP + (p[1] - czE) * escala];
  const cerca = (p, radio = 90) => Math.hypot(p[0] - cxP, p[1] - czP) <= radio;
  const linea = (v) => pts(v).map(mapa);
  const contorno = (v) => { const c = linea(v); return c.length >= 3 ? c : null; };
  const altura = (v, plantas) => clampNum(
    Number.isFinite(v) ? v : (Number.isFinite(plantas) ? plantas * 3 : null),
    2.5, 120, 9);
  return {
    calle: typeof e.calle === 'string' ? e.calle : null,
    direccion: typeof e.direccion === 'string' ? e.direccion : null,
    referencia: typeof e.referencia === 'string' ? e.referencia : null,
    atribucion: typeof e.atribucion === 'string' ? e.atribucion : null,
    parcela: contorno(e.parcelaMetros),
    edificios: (Array.isArray(e.edificios) && e.edificios.length
      ? e.edificios : [e.edificio]).slice(0, 20).map((ed) => ({
      contorno: contorno(ed?.contornoMetros),
      altura: altura(ed?.altura, ed?.plantas),
      plantas: Number.isFinite(ed?.plantas) ? ed.plantas : null,
      uso: typeof ed?.uso === 'string' ? ed.uso : null,
    })).filter((ed) => ed.contorno),
    locales: (Array.isArray(e.locales) ? e.locales : []).slice(0, 200).map((l) => ({
      etiqueta: typeof l?.etiqueta === 'string' ? l.etiqueta : null,
      uso: typeof l?.uso === 'string' ? l.uso : null,
      planta: Number.isFinite(l?.numeroPlanta) ? l.numeroPlanta : null,
      elegido: l?.elegido === true,
    })),
    calles: (Array.isArray(e.calles) ? e.calles : []).slice(0, 40).map((c) => ({
      nombre: typeof c?.nombre === 'string' ? c.nombre : null,
      linea: linea(c?.lineaMetros).filter((p) => cerca(p, 110)),
    })).filter((c) => c.linea.length >= 2),
    vecinos: (Array.isArray(e.vecinos) ? e.vecinos : []).slice(0, 60).map((v) => ({
      contorno: contorno(v?.contornoMetros),
      altura: altura(v?.altura, v?.plantas),
      plantas: Number.isFinite(v?.plantas) ? v.plantas : null,
    })).filter((v) => v.contorno
      && v.contorno.some((p) => cerca(p))),
    arboles: pts(e.arbolesMetros).map(mapa).filter((p) => cerca(p, 80)),
  };
}

const isPoint = (p) => Array.isArray(p) && p.length === 2 && p.every(Number.isFinite);

export function normalize(raw) {
  need(raw && typeof raw === 'object', t('Plan must be a JSON object'));
  need(Array.isArray(raw.rooms) && raw.rooms.length > 0, t('Plan needs at least one room in "rooms"'));

  const ids = new Set();
  const unique = (id, missing) => {
    need(typeof id === 'string' && id, missing);
    need(!ids.has(id), t('Duplicate id "{id}"', { id }));
    ids.add(id);
  };

  const wallHeight = raw.wallHeight ?? 2.6;
  const levelIds = new Set();
  let elevation = 0;
  const levels = levelsOf(raw).map((l) => {
    need(!levelIds.has(l.id), t('Duplicate floor id "{id}"', { id: l.id }));
    levelIds.add(l.id);
    const H = Number.isFinite(l.wallHeight) && l.wallHeight > 0 ? l.wallHeight : wallHeight;
    const level = { id: l.id, name: l.name || l.id, wallHeight: H, elevation };
    elevation += H + SLAB;
    return level;
  });
  const ground = levels[0].id;
  // `unknown`: el error para un elemento en una planta que el plano no tiene, hecho desde el id de esa planta.
  const levelOf = (item, unknown) => {
    if (item.level == null) return ground;
    need(levelIds.has(item.level), unknown(item.level));
    return item.level;
  };

  const rooms = raw.rooms.map((r) => {
    unique(r.id, t('A room is missing an "id"'));
    need(Array.isArray(r.rect) && r.rect.length === 4 && r.rect.every(Number.isFinite),
      t('Room "{id}" needs "rect": [x, z, width, depth]', { id: r.id }));
    const [x, z, w, d] = r.rect;
    need(w > 0 && d > 0, t('Room "{id}" has an empty rect', { id: r.id }));
    const level = levelOf(r, (floor) => t('Room "{id}" is on unknown floor "{floor}"', { id: r.id, floor }));
    // Una estancia puede no ser un rectángulo: `polygon` trae su contorno real
    // ([x, z] en metros) — pasillo en L/T/U/Z/Y, trapecio, medio hexágono — y
    // `rect` queda como su caja envolvente para lo que aún piensa en cajas.
    const polygon = Array.isArray(r.polygon) && r.polygon.length >= 3
      && r.polygon.every((pt) => Array.isArray(pt) && pt.length === 2 && pt.every(Number.isFinite))
      ? r.polygon.map((pt) => [pt[0], pt[1]]) : null;
    return { id: r.id, name: r.name || r.id, x, z, w, d, floor: r.floor || 'oak', level, polygon };
  });
  const roomIds = new Set(rooms.map((r) => r.id));
  const roomLevel = new Map(rooms.map((r) => [r.id, r.level]));

  const openings = (raw.openings || []).map((o, i) => {
    need(isPoint(o.from) && isPoint(o.to), t('Opening #{n} needs "from" and "to" points', { n: i + 1 }));
    // Una puerta puede ir en un tabique diagonal (el brazo de un pasillo en Y);
    // las paredes poligonales la recortan igual que una alineada a los ejes.
    need(o.from[0] !== o.to[0] || o.from[1] !== o.to[1], t('Opening #{n} has no length', { n: i + 1 }));
    const level = levelOf(o, (floor) => t('Opening #{n} is on unknown floor "{floor}"', { n: i + 1, floor }));
    return { type: o.type || 'door', from: o.from, to: o.to, sill: o.sill ?? 0.85, head: o.head ?? 2.1, level };
  });

  // Un enchufe ("outlet": true) es una lámpara que parece una toma de pared: solo encendido/apagado, dibujada en
  // la pared de su habitación más cercana a donde se puso. Las apps antiguas ignoran la marca y muestran una lámpara.
  // Un árbol se apoya en el suelo donde se puso; una guirnalda cuelga de la pared más cercana, como un enchufe.
  // Los árboles de las casas de demostración ("seasonal") solo se ponen en temporada navideña.
  const lights = (raw.lights || []).filter((l) => l.seasonal !== true || christmasSeason()).map((l) => {
    unique(l.id, t('A light is missing an "id"'));
    need(roomIds.has(l.room), t('Light "{id}" refers to unknown room "{room}"', { id: l.id, room: l.room }));
    need(LIGHT_TYPES.includes(l.type), t('Light "{id}" has unknown type "{type}" (use {types})', { id: l.id, type: l.type, types: LIGHT_TYPES.join(', ') }));
    need(isPoint(l.pos), t('Light "{id}" needs "pos": [x, z]', { id: l.id }));
    const room = rooms.find((r) => r.id === l.room);
    const festive = festiveOf(l, levels.find((v) => v.id === room.level).wallHeight);
    const outlet = l.outlet === true && !festive;
    const onWall = outlet || festive?.kind === 'garland';
    return {
      ...l,
      name: l.name || l.id,
      rot: l.rot || 0,
      outlet,
      festive,
      capabilities: outlet ? [] : l.capabilities || [], // enchufes inteligentes simples: solo encendido/apagado
      level: roomLevel.get(l.room),
      ...(onWall ? { mount: wallMount(room, rooms, l.pos) } : {}),
    };
  });

  const acs = (raw.acs || []).map((a) => {
    unique(a.id, t('An AC is missing an "id"'));
    need(roomIds.has(a.room), t('AC "{id}" refers to unknown room "{room}"', { id: a.id, room: a.room }));
    need(isPoint(a.pos), t('AC "{id}" needs "pos": [x, z]', { id: a.id }));
    need(WALLS.includes(a.wall), t('AC "{id}" needs "wall": one of {walls}', { id: a.id, walls: WALLS.join(', ') }));
    return { ...a, name: a.name || a.id, y: a.y ?? 2.2, min: a.min ?? 16, max: a.max ?? 30, level: roomLevel.get(a.room) };
  });

  // Una caldera cuelga de una pared de su habitación, como un aire pero a media altura y en
  // vertical: `y` es el centro de su cuerpo. Vinculada como un aire (`link`, `tuya`); una que
  // no lo está es de demostración. `min`/`max` acotan su consigna en °C.
  const boilers = (raw.boilers || []).map((b) => {
    unique(b.id, t('A boiler is missing an "id"'));
    need(roomIds.has(b.room), t('Boiler "{id}" refers to unknown room "{room}"', { id: b.id, room: b.room }));
    need(isPoint(b.pos), t('Boiler "{id}" needs "pos": [x, z]', { id: b.id }));
    need(WALLS.includes(b.wall), t('Boiler "{id}" needs "wall": one of {walls}', { id: b.id, walls: WALLS.join(', ') }));
    return { ...b, name: b.name || b.id, y: b.y ?? 1.45, min: b.min ?? 5, max: b.max ?? 35, level: roomLevel.get(b.room) };
  });

  // Una cámara cuelga alta en una pared de su habitación, mirando hacia dentro: `aim` la gira a la izquierda (+) o
  // a la derecha (−) de mirar de frente, `tilt` es cuánto mira hacia abajo, ambos en grados. Una que
  // no está vinculada a una cámara real es una cámara de demostración: muestra el modelo 3D desde donde cuelga.
  const cameras = (raw.cameras || []).map((c) => {
    unique(c.id, t('A camera is missing an "id"'));
    need(roomIds.has(c.room), t('Camera "{id}" refers to unknown room "{room}"', { id: c.id, room: c.room }));
    need(isPoint(c.pos), t('Camera "{id}" needs "pos": [x, z]', { id: c.id }));
    need(WALLS.includes(c.wall), t('Camera "{id}" needs "wall": one of {walls}', { id: c.id, walls: WALLS.join(', ') }));
    const level = roomLevel.get(c.room);
    const H = levels.find((l) => l.id === level).wallHeight;
    return {
      ...c,
      name: c.name || c.id,
      y: Math.min(c.y ?? H - 0.25, H - 0.08),
      aim: clampNum(c.aim, -80, 80, 0),
      tilt: clampNum(c.tilt, 5, 75, 28),
      fov: clampNum(c.fov, 40, 110, 78),
      level,
    };
  });

  // Un robot aspirador vive en su base, contra una pared de su habitación; limpia las habitaciones de su
  // planta. Vinculado como una lámpara (`link`, `tuya`); uno que no lo está es de demostración y limpia solo.
  const vacuums = (raw.vacuums || []).map((v) => {
    unique(v.id, t('A vacuum is missing an "id"'));
    need(roomIds.has(v.room), t('Vacuum "{id}" refers to unknown room "{room}"', { id: v.id, room: v.room }));
    need(isPoint(v.pos), t('Vacuum "{id}" needs "pos": [x, z]', { id: v.id }));
    const room = rooms.find((r) => r.id === v.room);
    return { ...v, name: v.name || v.id, level: room.level, mount: wallMount(room, rooms, v.pos) };
  });

  // Una tele se apoya en su mueble (`stand`, por defecto) o cuelga de la pared, con `pos` y `rot`
  // colocándola como un mueble (`rot` 0 mira al sur, +z); `width` es el ancho de la pantalla en
  // metros (una pantalla de 55" mide 1,22 m). Vinculada como una lámpara; una que no lo está es una tele de demostración.
  const tvs = (raw.tvs || []).map((v) => {
    unique(v.id, t('A TV is missing an "id"'));
    need(roomIds.has(v.room), t('TV "{id}" refers to unknown room "{room}"', { id: v.id, room: v.room }));
    need(isPoint(v.pos), t('TV "{id}" needs "pos": [x, z]', { id: v.id }));
    return {
      ...v,
      name: v.name || v.id,
      rot: Number(v.rot) || 0,
      width: clampNum(v.width, 0.5, 3, 1.22),
      wall: v.wall === true,
      level: roomLevel.get(v.room),
    };
  });

  // Objetos con datos en su sitio: una puerta, una ventana, un
  // termómetro, una ducha, un sensor, un altavoz, una persiana, una
  // lavadora, un enchufe o una regleta del plano enlazados a su
  // dispositivo real (`link`/`tuya`, como el resto): la identidad de
  // su familia en el objeto 3D, sin importar la marca. Sin enlace son
  // solo el objeto 3D: no enseñan dato alguno, porque no hay capacidad
  // real detrás. En la regleta, `canales` es el número de tomas que el
  // plano declara (2–8); sin declararlo se dibuja el mínimo de una
  // regleta, dos, sin afirmar que el aparato tenga solo esas.
  // `type` es puerta|ventana|termometro|ducha|sensor|altavoz|persiana|lavadora|enchufe|regleta.
  const objetos = (raw.objetos || []).map((o) => {
    unique(o.id, t('An object is missing an "id"'));
    need(roomIds.has(o.room), t('Object "{id}" refers to unknown room "{room}"', { id: o.id, room: o.room }));
    need(['puerta', 'ventana', 'termometro', 'ducha', 'sensor', 'altavoz', 'persiana', 'lavadora', 'enchufe', 'regleta'].includes(o.type),
      t('Object "{id}" has unknown type "{type}" (use puerta, ventana, termometro, ducha, sensor, altavoz, persiana, lavadora, enchufe or regleta)', { id: o.id, type: o.type }));
    need(isPoint(o.pos), t('Object "{id}" needs "pos": [x, z]', { id: o.id }));
    const canales = o.type === 'regleta'
      ? Math.min(8, Math.max(2, Math.round(Number(o.canales)) || 2))
      : o.type === 'enchufe' ? 1 : undefined;
    // Canales que el plano declara de verdad: sin declaración el
    // dibujo usa dos, pero la identidad no afirma «2 canales».
    const canalesDeclarados = o.type === 'regleta'
      && typeof o.canales === 'number' && Number.isFinite(o.canales)
      && o.canales > 0
      ? canales : undefined;
    return { ...o, name: o.name || o.id, rot: Number(o.rot) || 0,
      ...(canales ? { canales } : {}),
      ...(canalesDeclarados ? { canalesDeclarados } : {}),
      level: roomLevel.get(o.room) };
  });

  const scenes = (raw.scenes || []).map((s) => {
    need(typeof s.id === 'string' && s.id, t('A scene is missing an "id"'));
    return { id: s.id, name: s.name || s.id, icon: s.icon || 'sun', lights: s.lights || {}, acs: s.acs || {}, tvs: s.tvs || {}, toggle: s.toggle === true };
  });

  // Un mueble de tele que el editor mantiene bajo una tele para las apps antiguas (`device` nombra la tele) lo dibuja
  // la propia tele.
  const tvIds = new Set(tvs.map((v) => v.id));
  const furniture = (raw.furniture || []).filter((f) => !(f.type === 'tv' && tvIds.has(f.device))).map((f, i) => {
    const level = levelOf(f, (floor) => t('Furniture #{n} is on unknown floor "{floor}"', { n: i + 1, floor }));
    // Las escaleras suben a la planta de arriba salvo que se diga otra cosa.
    const H = levels.find((l) => l.id === level).wallHeight;
    return f.type === 'stairs' && f.height == null ? { ...f, level, height: H + SLAB } : { ...f, level };
  });

  const box = (rs) => ({
    minX: Math.min(...rs.map((r) => r.x)),
    minZ: Math.min(...rs.map((r) => r.z)),
    maxX: Math.max(...rs.map((r) => r.x + r.w)),
    maxZ: Math.max(...rs.map((r) => r.z + r.d)),
  });
  // Una planta sin habitaciones todavía toma prestado el contorno de toda la casa.
  const all = box(rooms);
  for (const l of levels) {
    const own = rooms.filter((r) => r.level === l.id);
    l.bounds = own.length ? box(own) : all;
  }

  const building = buildingOf(raw, wallHeight);
  return {
    name: homeDisplayName(raw),
    // La dirección es dato secundario de la casa, nunca su nombre.
    direccion: typeof raw.direccion === 'string' && raw.direccion.trim()
      ? raw.direccion.trim() : null,
    building,
    // El entorno real solo se dibuja en modo realista; a ras de
    // tierra la casa se ve como siempre, sin calle ni vecinos.
    entorno: building.modo === 'realista' ? entornoOf(raw, all) : null,
    wallHeight,
    interiorWallHeight: raw.interiorWallHeight ?? 1.25,
    camera: { azimuth: raw.camera?.azimuth ?? 34, elevation: raw.camera?.elevation ?? 47 },
    outdoorTemp: raw.outdoorTemp ?? 27,
    levels,
    rooms,
    openings,
    furniture,
    lights,
    acs,
    boilers,
    cameras,
    vacuums,
    tvs,
    objetos,
    scenes,
    bounds: all,
  };
}
