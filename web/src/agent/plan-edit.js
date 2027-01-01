// Ediciones del plano que pide una IA: operaciones pequeñas y comprobadas sobre el plano tal como está
// escrito en el disco. Nada aquí toca la página, así que corre (y se prueba) también bajo Node.
import { normalize, LIGHT_KINDS, FLOOR_KINDS, LINK_FIELDS, isLinked, levelsOf, looksLikeAddress } from '../config.js';
import { FURNITURE_TYPES, footprint } from '../three/furniture.js';

export const SCENE_ICONS = ['sun', 'sofa', 'film', 'moon', 'door', 'bed', 'tv', 'sparkles'];
export const WALLS = ['north', 'south', 'east', 'west'];
const FURNITURE_KEYS = ['type', 'pos', 'rot', 'width', 'height', 'depth', 'size', 'color', 'chairs', 'stools', 'upper', 'level'];
const LIGHT_KEYS = ['id', 'name', 'room', 'type', 'outlet', 'tree', 'garland', 'pos', 'y', 'rot', 'length', 'capabilities', 'color'];
const AC_KEYS = ['id', 'name', 'room', 'wall', 'pos', 'y', 'min', 'max'];

export class PlanEditError extends Error {}

const fail = (msg) => { throw new PlanEditError(msg); };
const isNum = (v) => typeof v === 'number' && Number.isFinite(v);
const isPoint = (p) => Array.isArray(p) && p.length === 2 && p.every(isNum);
const round = (v) => Math.round(v * 100) / 100;
const pick = (obj, keys) => Object.fromEntries(Object.entries(obj || {}).filter(([k]) => keys.includes(k)));

/** El plano como lo ve una IA: los vínculos a hardware real se sustituyen por `"linked": true`. */
export function redactPlan(raw) {
  const plan = structuredClone(raw);
  for (const list of [plan.lights || [], plan.acs || [], plan.boilers || []]) {
    for (const d of list) {
      if (LINK_FIELDS.some((k) => d[k])) {
        for (const k of LINK_FIELDS) delete d[k];
        d.linked = true;
      }
    }
  }
  return plan;
}

/** Vuelve a poner los vínculos de hardware de `old` en un plano que una IA escribió desde una copia censurada. */
export function restoreLinks(plan, old) {
  for (const key of ['lights', 'acs', 'boilers']) {
    const links = new Map((old[key] || []).map((d) => [d.id, pick(d, LINK_FIELDS)]));
    for (const d of plan[key] || []) {
      delete d.linked;
      for (const k of LINK_FIELDS) delete d[k]; // una IA no puede inventar vínculos a dispositivos; se hacen en el editor
      Object.assign(d, links.get(d.id) || {});
    }
  }
  return plan;
}

function cleanFurniture(item, where) {
  if (!item || typeof item !== 'object') fail(`${where}: un mueble debe ser un objeto`);
  if (!FURNITURE_TYPES.includes(item.type)) fail(`${where}: tipo de mueble desconocido "${item.type}". Usa uno de: ${FURNITURE_TYPES.join(', ')}`);
  if (!isPoint(item.pos)) fail(`${where}: "pos" debe ser [x, z] en metros (el centro de la pieza)`);
  const out = pick(item, FURNITURE_KEYS);
  out.pos = out.pos.map(round);
  if (out.rot != null) { if (!isNum(out.rot)) fail(`${where}: "rot" debe ser un número de grados`); out.rot = Math.round(out.rot); }
  for (const k of ['width', 'height', 'depth']) {
    if (out[k] != null && !(isNum(out[k]) && out[k] > 0.1 && out[k] < 12)) fail(`${where}: "${k}" debe ser metros entre 0.1 y 12`);
  }
  if (out.size != null && !(isPoint(out.size) && out.size.every((v) => v > 0.1 && v < 15))) fail(`${where}: "size" debe ser [ancho, profundidad] en metros`);
  if (out.color != null && !/^#[0-9a-f]{6}$/i.test(out.color)) fail(`${where}: "color" debe parecerse a "#8b93a7"`);
  for (const k of ['chairs', 'stools']) {
    if (out[k] != null && !(Number.isInteger(out[k]) && out[k] >= 0 && out[k] <= 12)) fail(`${where}: "${k}" debe ser un número entero 0–12`);
  }
  if (out.upper != null) out.upper = Boolean(out.upper);
  if (out.rot === 0) delete out.rot;
  return out;
}

// La habitación en un punto; en una casa con plantas, solo cuenta una habitación en `level` (cuando se da).
function roomAt(plan, [x, z], level) {
  const first = levelsOf(plan)[0].id;
  return (plan.rooms || []).find((r) => (level == null || (r.level ?? first) === level)
    && x >= r.rect[0] - 0.01 && x <= r.rect[0] + r.rect[2] + 0.01
    && z >= r.rect[1] - 0.01 && z <= r.rect[1] + r.rect[3] + 0.01);
}

// La planta en la que está algo: su propio "level", si no la primera planta.
const levelOf = (plan, item) => item?.level ?? levelsOf(plan)[0].id;
const sameLevel = (plan, a, b) => levelOf(plan, a) === levelOf(plan, b);

function findById(list, id, what) {
  const i = list.findIndex((d) => d.id === id);
  if (i < 0) fail(`No hay ${what} con id "${id}". Ids: ${list.map((d) => d.id).join(', ') || 'ninguno'}`);
  return i;
}

function checkRect(rect, where) {
  if (!(Array.isArray(rect) && rect.length === 4 && rect.every(isNum) && rect[2] > 0.3 && rect[3] > 0.3)) {
    fail(`${where}: "rect" debe ser [x, z, ancho, profundidad] en metros, al menos 0.3 m en cada sentido`);
  }
  return rect.map(round);
}

/**
 * Aplica `operations` a `raw` y devuelve { plan, changes, warnings }. Nada se
 * cambia cuando una operación está mal: el error dice cuál y por qué.
 *
 * Los muebles y aberturas se dirigen por su índice en el plano tal como estaba antes de esta
 * edición; las eliminaciones ocurren al final, para que los índices de una edición nunca se desplacen bajo ella.
 */
export function applyOperations(raw, operations) {
  if (!Array.isArray(operations) || !operations.length) fail('"operations" debe ser una lista no vacía');
  const plan = structuredClone(raw);
  for (const key of ['rooms', 'openings', 'furniture', 'lights', 'acs', 'boilers', 'scenes']) plan[key] = plan[key] || [];
  const originalFurniture = plan.furniture.length;
  const originalOpenings = plan.openings.length;
  const dropFurniture = new Set();
  const dropOpenings = new Set();
  const addFurniture = [];
  const changes = [];

  const furnitureIndex = (op, where) => {
    if (!Number.isInteger(op.index) || op.index < 0 || op.index >= originalFurniture) {
      fail(`${where}: "index" debe ser 0–${originalFurniture - 1} (la lista de muebles de get_floor_plan)`);
    }
    if (dropFurniture.has(op.index)) fail(`${where}: el mueble #${op.index} ya está eliminado en esta edición`);
    return op.index;
  };

  operations.forEach((op, n) => {
    const where = `Operación ${n + 1} (${op?.op})`;
    if (!op || typeof op !== 'object') fail(`La operación ${n + 1} debe ser un objeto`);
    switch (op.op) {
      case 'set_home': {
        if (op.name != null) {
          if (looksLikeAddress(op.name)) fail(`${where}: el nombre de la casa nunca es su dirección`);
          plan.name = String(op.name).slice(0, 60);
        }
        if (op.outdoorTemp != null) { if (!isNum(op.outdoorTemp)) fail(`${where}: outdoorTemp debe ser un número`); plan.outdoorTemp = op.outdoorTemp; }
        if (op.wallHeight != null) { if (!(isNum(op.wallHeight) && op.wallHeight > 1.8 && op.wallHeight < 6)) fail(`${where}: wallHeight debe ser 1.8–6 m`); plan.wallHeight = op.wallHeight; }
        if (op.camera != null) plan.camera = { ...plan.camera, ...pick(op.camera, ['azimuth', 'elevation']) };
        if (op.building != null) {
          // Planta de la vivienda en su edificio (opcional): nunca una dirección como nombre.
          const building = pick(op.building, ['floor', 'floors', 'height', 'floorHeight']);
          for (const [key, value] of Object.entries(building)) {
            if (!isNum(value) || value < 0) fail(`${where}: building.${key} debe ser un número >= 0`);
          }
          plan.building = { ...(plan.building || {}), ...building };
        }
        changes.push('ajustes de la casa');
        break;
      }
      case 'add_room': {
        if (typeof op.id !== 'string' || !/^[a-z0-9_.-]+$/i.test(op.id)) fail(`${where}: "id" debe ser una palabra corta como "despacho"`);
        if (plan.rooms.some((r) => r.id === op.id)) fail(`${where}: ya existe una habitación "${op.id}"`);
        if (op.floor != null && !FLOOR_KINDS.includes(op.floor)) fail(`${where}: "floor" debe ser uno de ${FLOOR_KINDS.join(', ')}`);
        const room = { id: op.id, name: String(op.name || op.id), rect: checkRect(op.rect, where), floor: op.floor || 'oak' };
        if (op.level != null) room.level = String(op.level);
        plan.rooms.push(room);
        changes.push(`habitación añadida ${op.name || op.id}`);
        break;
      }
      case 'add_floor':
      case 'update_floor': {
        // Una casa de varias plantas: "levels", la más baja primero. Todo sin "level" está en la primera.
        const adding = op.op === 'add_floor';
        if (typeof op.id !== 'string' || !/^[a-z0-9_.-]+$/i.test(op.id)) fail(`${where}: "id" debe ser una palabra corta como "arriba"`);
        if (!Array.isArray(plan.levels) || !plan.levels.length) {
          plan.levels = [{ id: 'ground', name: 'Planta baja' }];
          for (const key of ['rooms', 'furniture', 'openings']) for (const item of plan[key]) item.level ??= 'ground';
        }
        let floor = plan.levels.find((l) => l.id === op.id);
        if (adding && floor) fail(`${where}: ya existe una planta "${op.id}"`);
        if (!adding && !floor) fail(`${where}: no hay ninguna planta "${op.id}". Plantas: ${plan.levels.map((l) => l.id).join(', ')}`);
        if (adding) {
          floor = { id: op.id, name: String(op.name || op.id) };
          if (op.below) plan.levels.unshift(floor); else plan.levels.push(floor);
        }
        if (op.name != null) floor.name = String(op.name).slice(0, 40);
        if (op.wallHeight != null) {
          if (!(isNum(op.wallHeight) && op.wallHeight > 1.8 && op.wallHeight < 6)) fail(`${where}: wallHeight debe ser 1.8–6 m`);
          floor.wallHeight = op.wallHeight;
        }
        changes.push(`planta ${adding ? 'añadida' : 'cambiada'} ${floor.name}`);
        break;
      }
      case 'update_room': {
        const room = plan.rooms[findById(plan.rooms, op.id, 'ninguna habitación')];
        if (op.name != null) room.name = String(op.name);
        if (op.rect != null) {
          // Los muebles dentro de la habitación se mueven con ella, para que redimensionar desde el borde lejano los mantenga en su sitio.
          const rect = checkRect(op.rect, where);
          const [dx, dz] = [rect[0] - room.rect[0], rect[1] - room.rect[1]];
          if (op.moveContents !== false && (dx || dz)) {
            const inside = (p) => roomAt({ rooms: [room] }, p);
            for (const f of plan.furniture) if (sameLevel(plan, f, room) && inside(f.pos)) f.pos = [round(f.pos[0] + dx), round(f.pos[1] + dz)];
            for (const d of [...plan.lights, ...plan.acs, ...(plan.boilers || [])]) if (d.room === room.id) d.pos = [round(d.pos[0] + dx), round(d.pos[1] + dz)];
          }
          room.rect = rect;
        }
        if (op.floor != null) {
          if (!FLOOR_KINDS.includes(op.floor)) fail(`${where}: "floor" debe ser uno de ${FLOOR_KINDS.join(', ')}`);
          room.floor = op.floor;
        }
        changes.push(`habitación actualizada ${room.name}`);
        break;
      }
      case 'remove_room': {
        const i = findById(plan.rooms, op.id, 'ninguna habitación');
        const devices = [...plan.lights, ...plan.acs, ...(plan.boilers || [])].filter((d) => d.room === op.id);
        if (devices.some(isLinked)) fail(`${where}: esta habitación tiene dispositivos vinculados a hardware real; desvincúlalos primero en el editor`);
        const room = plan.rooms[i];
        plan.furniture.forEach((f, k) => { if (k < originalFurniture && sameLevel(plan, f, room) && roomAt({ rooms: [room] }, f.pos)) dropFurniture.add(k); });
        plan.lights = plan.lights.filter((d) => d.room !== op.id);
        plan.acs = plan.acs.filter((d) => d.room !== op.id);
        plan.boilers = (plan.boilers || []).filter((d) => d.room !== op.id);
        plan.rooms.splice(i, 1);
        changes.push(`habitación eliminada ${room.name}`);
        break;
      }
      case 'furnish_room': {
        // Sustituye todo lo que está en una habitación: la edición natural para "esta es una foto de mi salón".
        const room = plan.rooms[findById(plan.rooms, op.room, 'ninguna habitación')];
        if (!Array.isArray(op.items)) fail(`${where}: "items" debe ser una lista de muebles`);
        plan.furniture.forEach((f, k) => {
          if (k < originalFurniture && Array.isArray(f.pos) && sameLevel(plan, f, room) && roomAt({ rooms: [room] }, f.pos)?.id === room.id) dropFurniture.add(k);
        });
        // Las piezas nuevas se apoyan en el suelo de la habitación.
        op.items.forEach((item, k) => addFurniture.push(cleanFurniture(room.level && !item?.level ? { ...item, level: room.level } : item, `${where}, elemento ${k + 1}`)));
        changes.push(`reamueblada ${room.name} (${op.items.length} ${op.items.length === 1 ? 'pieza' : 'piezas'})`);
        break;
      }
      case 'add_furniture': {
        const items = op.items || [op.item];
        items.forEach((item, k) => addFurniture.push(cleanFurniture(item, `${where}, elemento ${k + 1}`)));
        changes.push(`añadido ${items.map((i) => i.type).join(', ')}`);
        break;
      }
      case 'update_furniture': {
        const i = furnitureIndex(op, where);
        plan.furniture[i] = cleanFurniture({ ...plan.furniture[i], ...(op.set || {}) }, where);
        changes.push(`cambiado ${plan.furniture[i].type} #${i}`);
        break;
      }
      case 'remove_furniture': {
        const i = furnitureIndex(op, where);
        dropFurniture.add(i);
        changes.push(`eliminado ${plan.furniture[i].type} #${i}`);
        break;
      }
      case 'add_opening': {
        const type = op.type || 'door';
        if (!['door', 'window', 'open'].includes(type)) fail(`${where}: "type" debe ser door, window u open`);
        if (!isPoint(op.from) || !isPoint(op.to)) fail(`${where}: "from" y "to" deben ser puntos [x, z] en una pared`);
        if (op.from[0] !== op.to[0] && op.from[1] !== op.to[1]) fail(`${where}: una abertura debe ser horizontal o vertical`);
        const o = { type, from: op.from.map(round), to: op.to.map(round) };
        if (op.level != null) o.level = String(op.level);
        if (type === 'window') { if (isNum(op.sill)) o.sill = op.sill; if (isNum(op.head)) o.head = op.head; }
        plan.openings.push(o);
        changes.push(`añadida una abertura ${type}`);
        break;
      }
      case 'remove_opening': {
        if (!Number.isInteger(op.index) || op.index < 0 || op.index >= originalOpenings) fail(`${where}: "index" debe ser 0–${originalOpenings - 1}`);
        dropOpenings.add(op.index);
        changes.push(`eliminada ${plan.openings[op.index].type} #${op.index}`);
        break;
      }
      case 'add_light':
      case 'add_ac': {
        const isLight = op.op === 'add_light';
        const list = isLight ? plan.lights : plan.acs;
        const device = pick(op, isLight ? LIGHT_KEYS : AC_KEYS);
        if (typeof device.id !== 'string' || !device.id) fail(`${where}: "id" es obligatorio, p. ej. "salon.lectura"`);
        if ([...plan.lights, ...plan.acs].some((d) => d.id === device.id)) fail(`${where}: el id "${device.id}" está ocupado`);
        if (isLight && !LIGHT_KINDS.includes(device.type)) fail(`${where}: "type" debe ser uno de ${LIGHT_KINDS.join(', ')}`);
        if (!isLight && !WALLS.includes(device.wall)) fail(`${where}: "wall" debe ser uno de ${WALLS.join(', ')}`);
        list.push(device);
        changes.push(`añadido ${isLight ? 'luz' : 'aire'} ${device.name || device.id}`);
        break;
      }
      case 'update_light':
      case 'update_ac': {
        const isLight = op.op === 'update_light';
        const list = isLight ? plan.lights : plan.acs;
        const i = findById(list, op.id, isLight ? 'ninguna luz' : 'ningún aire');
        const set = pick(op.set, (isLight ? LIGHT_KEYS : AC_KEYS).filter((k) => k !== 'id'));
        if (LINK_FIELDS.some((k) => op.set?.[k]) || op.set?.linked != null) fail(`${where}: los vínculos a dispositivos reales se hacen en el editor, no aquí`);
        Object.assign(list[i], set);
        changes.push(`cambiado ${list[i].name || list[i].id}`);
        break;
      }
      case 'remove_light':
      case 'remove_ac': {
        const isLight = op.op === 'remove_light';
        const list = isLight ? plan.lights : plan.acs;
        const i = findById(list, op.id, isLight ? 'ninguna luz' : 'ningún aire');
        if (isLinked(list[i])) fail(`${where}: "${list[i].name}" es un dispositivo real; desvincúlalo en el editor antes de eliminarlo`);
        const [gone] = list.splice(i, 1);
        for (const s of plan.scenes) delete s[isLight ? 'lights' : 'acs']?.[gone.id];
        changes.push(`eliminado ${gone.name || gone.id}`);
        break;
      }
      case 'add_scene':
      case 'update_scene': {
        const adding = op.op === 'add_scene';
        const source = adding ? op : { ...plan.scenes[findById(plan.scenes, op.id, 'ninguna escena')], ...(op.set || {}) };
        if (adding && plan.scenes.some((s) => s.id === op.id)) fail(`${where}: ya existe una escena "${op.id}"`);
        if (typeof source.id !== 'string' || !source.id) fail(`${where}: "id" es obligatorio`);
        if (source.icon != null && !SCENE_ICONS.includes(source.icon)) fail(`${where}: "icon" debe ser uno de ${SCENE_ICONS.join(', ')}`);
        const scene = { id: source.id, name: String(source.name || source.id), icon: source.icon || 'sparkles',
          lights: source.lights || {}, acs: source.acs || {} };
        for (const [id, s] of Object.entries(scene.lights)) {
          if (id !== '*' && !plan.lights.some((l) => l.id === id)) fail(`${where}: luz desconocida "${id}"`);
          if (s.brightness != null && !(s.brightness > 0 && s.brightness <= 1)) fail(`${where}: el brillo de la escena es 0–1 (0.6 = 60%)`);
        }
        for (const id of Object.keys(scene.acs)) if (id !== '*' && !plan.acs.some((a) => a.id === id)) fail(`${where}: aire desconocido "${id}"`);
        if (adding) plan.scenes.push(scene);
        else plan.scenes[plan.scenes.findIndex((s) => s.id === op.id)] = scene;
        changes.push(`escena ${adding ? 'añadida' : 'cambiada'} ${scene.name}`);
        break;
      }
      case 'remove_scene': {
        const i = findById(plan.scenes, op.id, 'ninguna escena');
        changes.push(`escena eliminada ${plan.scenes[i].name}`);
        plan.scenes.splice(i, 1);
        break;
      }
      default:
        fail(`${where}: operación desconocida. Usa una de: set_home, add_floor, update_floor, add_room, update_room, remove_room, furnish_room, `
          + 'add_furniture, update_furniture, remove_furniture, add_opening, remove_opening, add_light, update_light, '
          + 'remove_light, add_ac, update_ac, remove_ac, add_scene, update_scene, remove_scene');
    }
  });

  plan.furniture = plan.furniture.filter((_, k) => !dropFurniture.has(k)).concat(addFurniture);
  plan.openings = plan.openings.filter((_, k) => !dropOpenings.has(k));
  return { plan, changes, warnings: check(plan) };
}

/** Lanza error cuando el plano no puede dibujarse; si no, devuelve avisos suaves. */
export function check(plan) {
  try {
    normalize(structuredClone(plan));
  } catch (error) {
    fail(error.message);
  }
  const warnings = [];
  plan.furniture.forEach((f, i) => {
    if (!FURNITURE_TYPES.includes(f.type)) fail(`El mueble #${i} tiene un tipo desconocido "${f.type}"`);
    if (!roomAt(plan, f.pos, levelOf(plan, f))) warnings.push(`el mueble #${i} (${f.type}) está fuera de toda habitación de su planta`);
  });
  for (const d of [...plan.lights, ...plan.acs, ...(plan.boilers || [])]) {
    const room = plan.rooms.find((r) => r.id === d.room);
    if (room && roomAt({ rooms: [room] }, d.pos)?.id !== room.id) warnings.push(`${d.name || d.id} está fuera de su habitación "${room.name}"`);
  }
  return warnings;
}

/** Un plano que una IA escribió entero (replace_floor_plan), comprobado y con los vínculos de hardware conservados. */
export function replacePlan(old, next) {
  if (!next || typeof next !== 'object' || !Array.isArray(next.rooms)) fail('"plan" debe ser un objeto de plano con una lista "rooms"');
  const plan = restoreLinks(structuredClone(next), old);
  plan.furniture = (plan.furniture || []).map((f, i) => cleanFurniture(f, `Mueble #${i}`));
  if (old.version != null && plan.version == null) plan.version = old.version;
  const lost = [...(old.lights || []), ...(old.acs || []), ...(old.boilers || [])].filter((d) => isLinked(d)
    && ![...(plan.lights || []), ...(plan.acs || []), ...(plan.boilers || [])].some((n) => n.id === d.id));
  if (lost.length) {
    fail(`El plano nuevo deja fuera dispositivos vinculados a hardware real: ${lost.map((d) => `${d.name} (${d.id})`).join(', ')}. Consérvalos, con los mismos ids.`);
  }
  return { plan, warnings: check(plan) };
}

/** Qué es cada tipo de mueble, para la IA que lo coloca. */
export const FURNITURE_GUIDE = {
  sofa: 'sofá; opciones width, color',
  armchair: 'sillón; opción color',
  coffeeTable: 'mesa de centro baja; opción width',
  rug: 'alfombra plana; opciones size [w, d], color',
  tv: 'tele en un mueble multimedia bajo; opción width',
  sideboard: 'aparador / mueble bajo; opción width',
  diningSet: 'mesa de comedor con sillas alrededor; opciones width, chairs',
  island: 'isla de cocina con taburetes en su lado delantero; opciones width, stools',
  kitchen: 'tramo de muebles bajos de cocina con encimera, fregadero y placa; opciones width, upper (muebles altos, por defecto true)',
  fridge: 'nevera alta',
  bed: 'cama con cabecero; opciones width (colchón), color (ropa de cama)',
  nightstand: 'mesilla de noche',
  dresser: 'cómoda; opción width',
  plant: 'planta en maceta; opción height',
  vanity: 'mueble de baño con lavabo y espejo; opción width',
  bathtub: 'bañera',
  toilet: 'inodoro',
  desk: 'escritorio; opción width',
  wardrobe: 'armario; opciones width, height',
  bookshelf: 'estantería abierta con libros; opciones width, height',
  stairs: 'escalera recta hasta la planta de arriba, subiendo hacia atrás (norte con rot 0); opciones width, depth (su longitud)',
};

export function furnitureCatalog() {
  return FURNITURE_TYPES.map((type) => {
    const [w, d] = footprint({ type });
    return { type, footprint: [round(w), round(d)], about: FURNITURE_GUIDE[type] || type };
  });
}
