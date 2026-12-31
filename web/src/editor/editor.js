// Editor de la casa (una ventana en el Mac, pantalla completa en el iPhone): un plano desde arriba en el que puedes arrastrar
// cosas, un inspector para el elemento seleccionado, una vista previa 3D en directo y los vínculos a
// dispositivos reales. En un teléfono las mismas piezas se disponen para un dedo: el plano llena la
// pantalla, el inspector es una hoja desde abajo, pellizcar amplía y arrastrar desplaza.
import './editor.css';
import {
  normalize, loadRawConfig, LIGHT_KINDS, FLOOR_KINDS, isLinked, levelsOf, homeDisplayName,
  TREE_STYLES, TREE_COLORS, TREE_ORNAMENTS, TREE_TOPPERS, GARLAND_STYLES, FESTIVE_PALETTES, FESTIVE_EFFECTS,
} from '../config.js';
import { createWorld } from '../three/world.js';
import { FURNITURE_TYPES, footprint } from '../three/furniture.js';
import { h, clamp } from '../ui/dom.js';
import { icon } from '../ui/icons.js';
import { isNative, isPhone, platform, call, post, haptic, incoming } from '../bridge.js';
import { createConnections } from './connections.js';
import { t, tc, tn, formatNumber } from '../i18n.js';

const SVG = 'http://www.w3.org/2000/svg';
const sv = (tag, attrs = {}, ...kids) => {
  const el = document.createElementNS(SVG, tag);
  for (const [k, v] of Object.entries(attrs)) if (v != null) el.setAttribute(k, v);
  el.append(...kids.filter((k) => k != null));
  return el;
};

const KEYS = { room: 'rooms', light: 'lights', ac: 'acs', boiler: 'boilers', camera: 'cameras', vacuum: 'vacuums', tv: 'tvs', furniture: 'furniture', opening: 'openings', scene: 'scenes' };
const TITLES = { room: t('Rooms'), light: t('Lights'), ac: t('Air conditioners'), boiler: t('Boilers'), camera: t('Cameras'), vacuum: t('Robot vacuums'), tv: t('TVs'), furniture: t('Furniture'), opening: t('Doors & windows'), scene: t('Scenes') };
const ADD_TITLES = { room: t('Add a room'), light: t('Add a lamp'), ac: t('Add an air conditioner'), boiler: t('Add a boiler'), camera: t('Add a camera'), vacuum: t('Add a robot vacuum'), tv: t('Add a TV'), furniture: t('Add furniture'), opening: t('Add a door'), scene: t('Add a scene') };
const FLOOR_FILL = { oak: '#4a3d2e', walnut: '#3c2f28', tile: '#39424b', stone: '#30353c' };
const WALLS = ['north', 'east', 'south', 'west'];
// Nombres que recibe una planta nueva (escritos en el plano, en el idioma de la persona que la añade).
const LEVEL_NAMES = [t('Ground floor'), t('First floor'), t('Second floor'), t('Third floor'), t('Fourth floor'), t('Fifth floor')];
const HANDLES = { nw: [0, 0], n: [0.5, 0], ne: [1, 0], e: [1, 0.5], se: [1, 1], s: [0.5, 1], sw: [0, 1], w: [0, 0.5] };
const MIN_ROOM = 0.6; // metros, en cualquier sentido
const SCENE_ICONS = ['sun', 'sofa', 'film', 'moon', 'door', 'table', 'bed', 'tv', 'power', 'sparkles'];
const REGIONS = [
  ['eu', t('Central Europe')], ['eu-w', t('Western Europe')], ['us', t('Western America')], ['us-e', t('Eastern America')],
  ['cn', t('China')], ['in', t('India')], ['sg', t('Singapore')],
];
// Cómo se llaman en pantalla las palabras propias del plano (tipos de luminaria, paredes, suelos…); el plano
// mismo mantiene los ids en inglés.
const LIGHT_LABEL = { ceiling: t('Ceiling light'), pendant: t('Pendant'), spots: t('Spots'), floor: t('Floor lamp'), table: t('Table lamp'), strip: t('Light strip') };
const WALL_LABEL = { north: t('North wall'), east: t('East wall'), south: t('South wall'), west: t('West wall') };
const FLOOR_LABEL = { oak: t('Oak'), walnut: t('Walnut'), tile: t('Tiles'), stone: t('Stone') };
const OPENING_LABEL = { door: t('Door'), open: t('Open passage'), window: t('Window') };
const FURNITURE_LABEL = {
  rug: t('Rug'), sofa: t('Sofa'), armchair: t('Armchair'), coffeeTable: t('Coffee table'), tv: t('TV'), sideboard: t('Sideboard'),
  diningSet: t('Dining table'), island: t('Kitchen island'), kitchen: t('Kitchen units'), fridge: t('Fridge'), bed: t('Bed'),
  nightstand: t('Nightstand'), dresser: t('Dresser'), plant: t('Plant'), vanity: t('Vanity'), bathtub: t('Bathtub'), toilet: t('Toilet'),
  desk: t('Desk'), wardrobe: t('Wardrobe'), bookshelf: t('Bookshelf'), stairs: t('Stairs'),
};
const ICON_LABEL = {
  sun: tc('icon', 'Sun'), sofa: tc('icon', 'Sofa'), film: tc('icon', 'Film'), moon: tc('icon', 'Moon'), door: tc('icon', 'Door'),
  table: tc('icon', 'Table'), bed: tc('icon', 'Bed'), tv: tc('icon', 'TV'), power: tc('icon', 'Power'), sparkles: tc('icon', 'Sparkles'),
};
// Árboles de Navidad y guirnaldas.
const TREE_STYLE_LABEL = { classic: tc('tree', 'Classic'), slim: tc('tree', 'Slim'), full: tc('tree', 'Full'), spiral: tc('tree', 'Spiral of lights') };
const TREE_COLOR_LABEL = { green: tc('tree', 'Green'), blue: tc('tree', 'Blue spruce'), frosted: tc('tree', 'Snowy'), white: tc('tree', 'White'), silver: tc('tree', 'Silver'), gold: tc('tree', 'Gold') };
const ORNAMENT_LABEL = { classic: tc('baubles', 'Red and gold'), silver: tc('baubles', 'Silver and blue'), candy: tc('baubles', 'Candy cane'), rainbow: tc('baubles', 'Rainbow'), none: tc('baubles', 'None') };
const TOPPER_LABEL = { star: tc('topper', 'Star'), snowflake: tc('topper', 'Snowflake'), none: tc('topper', 'None') };
const GARLAND_STYLE_LABEL = { swag: tc('garland', 'Draped'), straight: tc('garland', 'Straight'), curtain: tc('garland', 'Curtain') };
const PALETTE_LABEL = {
  multi: tc('lights', 'Multicolour'), warm: tc('lights', 'Warm white'), cool: tc('lights', 'Cool white'), blue: tc('lights', 'Blue'),
  icy: tc('lights', 'Icy'), red: tc('lights', 'Red'), green: tc('lights', 'Green'), purple: tc('lights', 'Purple'),
};
const EFFECT_LABEL = { steady: tc('lights', 'Steady'), twinkle: tc('lights', 'Twinkle'), chase: tc('lights', 'Chase'), fade: tc('lights', 'Fade') };
const label = (map, key) => map[key] || key;
const labelled = (keys, map) => keys.map((k) => [k, label(map, k)]);

const round = (v, step = 0.05) => Math.round(v / step) * step;
const fix = (v) => Math.round(v * 1000) / 1000;
const slug = (s) => String(s).toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '') || 'item';

// Una tele en un mueble deja también un mueble de tele simple en los muebles del plano (`device` la nombra), para que
// las apps que no conocen teles sigan mostrándolo. El editor trabaja sin ellos y los vuelve a poner
// cada vez que entrega el plano (withCabinets).
function prepareDoc(doc) {
  for (const key of Object.values(KEYS)) doc[key] ||= [];
  const tvIds = new Set(doc.tvs.map((v) => v.id));
  doc.furniture = doc.furniture.filter((f) => !(f.type === 'tv' && f.device && tvIds.has(f.device)));
  return doc;
}

function withCabinets(doc) {
  const out = structuredClone(doc);
  const level = (roomId) => out.rooms.find((r) => r.id === roomId)?.level;
  for (const v of out.tvs || []) {
    if (v.wall || !Array.isArray(v.pos)) continue;
    const cabinet = { type: 'tv', pos: [...v.pos], rot: v.rot || 0, width: Math.round(((v.width || 1.22) / 0.84) * 100) / 100, device: v.id };
    if (level(v.room)) cabinet.level = level(v.room);
    out.furniture.push(cabinet);
  }
  return out;
}

export async function bootEditor(root) {
  let doc = prepareDoc(structuredClone(await loadRawConfig()));

  // "connections", "service:smartlife|homeassistant|hue|homekit": dónde se abre el editor
  // (HOUSE_OPEN_EDITOR, o la ventana de Ajustes del Mac a través de incoming.openSection);
  // "light:<id>", "vacuum:<id>"…: ese dispositivo, seleccionado (el "Cambiar el aspecto" del panel).
  const sectionSel = (at) => {
    if (at === 'connections') return { kind: 'connections' };
    if (at.startsWith('service:')) return { kind: 'service', service: at.slice(8) };
    if (at === 'tuya') return { kind: 'service', service: 'smartlife' };
    const [kind, id] = at.split(':');
    const index = KEYS[kind] && id ? (doc[KEYS[kind]] || []).findIndex((x) => x.id === id) : -1;
    return index >= 0 ? { kind, index } : { kind: 'home' };
  };
  let sel = sectionSel(window.__HOUSE_BOOT__?.section || new URLSearchParams(location.search).get('section') || '');
  // "Cambios sin guardar": el plano difiere del último cargado o guardado (`saved`, como JSON), así que
  // deshacer hasta él borra la marca y rehacer la vuelve a poner. Se pone a través de setDirty().
  let dirty = false;
  let saved = '';
  let world = null;
  let phone = null; // el diseño y gestos del iPhone, preparados por buildPhoneLayout()
  let previewLights = true;
  let level = levelsOf(doc)[0].id; // la planta que se edita
  let view = null; // la parte del plano en muestra, una caja en metros, o null para encajar la planta
  const undo = [];
  const redo = [];
  const tuya = {
    info: window.__HOUSE_BOOT__?.tuya || { configured: false, accessId: '', region: 'eu' },
    account: window.__HOUSE_BOOT__?.smartLife || { connected: false, userCode: '', account: '' },
    devices: null, busy: false, error: null, qr: null,
    get linked() { return this.account.connected || this.info.configured; },
  };
  const links = createConnections({
    rerender: () => {
      renderSidebar();
      if (['connections', 'service', 'light', 'ac', 'boiler', 'camera'].includes(sel.kind)) renderInspector();
    },
    toast,
    usedBy: () => links.usedMap(doc),
    // En el iPhone las pantallas de conexión son nativas, mostradas sobre el editor.
    onOpen: (service) => (isPhone && service ? post('openConnection', { service })
      : select(service ? { kind: 'service', service } : { kind: 'connections' })),
  });
  // Smart Life inició o cerró sesión en su propia pantalla: el resumen y los selectores lo siguen.
  const smartLifeChanged = () => links.refreshInfo().then(() => links.load({ quiet: true }));

  /* ---------- diseño ---------- */

  const nameInput = h('input.title-input', { value: homeDisplayName(doc), spellcheck: 'false', 'aria-label': t('Home name') });
  nameInput.addEventListener('input', () => { snapshot('name'); doc.name = nameInput.value; touch({ inspector: sel.kind === 'home' }); });
  const status = h('div.status');
  const saveBtn = h('button.btn.primary', { onclick: save }, icon('check', 15, 2.4), t('Save & apply'));
  const hint = h('div.hint', t('Tap to select · drag what is selected · pinch to zoom'));
  const levelBar = h('div.levels', { role: 'tablist', 'aria-label': t('Floors') });
  // Una planta vacía dice cómo empezarla.
  const emptyCard = h('div.empty-card');
  const toastEl = h('div.toast');

  const sidebar = h('aside.side');
  const plan = sv('svg', { class: 'plan', tabindex: 0 });
  const inspector = h('div.inspector');
  const previewHost = h('div.preview');
  const previewToggle = h('button.chip', { onclick: () => { previewLights = !previewLights; schedulePreview(0); } });

  if (isPhone) buildPhoneLayout();
  else root.replaceChildren(h('div.editor',
    h('header.bar',
      h('div.bar-title', icon('home', 17), nameInput),
      h('div.bar-actions',
        h('button.btn', { title: t('Undo (⌘Z)'), onclick: () => stepHistory(undo, redo) }, t('Undo')),
        h('button.btn', { title: t('Redo (⇧⌘Z)'), onclick: () => stepHistory(redo, undo) }, t('Redo')),
        h('button.btn', { onclick: importPlan }, t('Import…')),
        h('button.btn', { onclick: exportPlan }, t('Export…')),
        saveBtn)),
    sidebar,
    h('main.canvas', plan, levelBar, emptyCard, addBar(), zoomBar()),
    h('aside.right', h('div.preview-wrap', previewHost, previewToggle), inspector),
    h('footer.foot', status),
    toastEl));

  /* ---------- historial ---------- */

  let lastSnapshotKey = null;
  function snapshot(key = null) {
    if (key && key === lastSnapshotKey) return; // fusiona un arrastre o una ráfaga de escritura en un paso
    lastSnapshotKey = key;
    undo.push(JSON.stringify(doc));
    if (undo.length > 100) undo.shift();
    redo.length = 0;
  }

  function stepHistory(from, to) {
    if (!from.length) return;
    to.push(JSON.stringify(doc));
    doc = JSON.parse(from.pop());
    lastSnapshotKey = null;
    checkLevel();
    if (sel.index != null && !doc[KEYS[sel.kind]]?.[sel.index]) sel = { kind: 'home' };
    if (sel.kind === 'level' && !levelList().some((l) => l.id === sel.id)) sel = { kind: 'home' };
    nameInput.value = homeDisplayName(doc);
    touch();
  }

  // Se avisa a la carcasa del Mac, para que cerrar la ventana o salir pueda preguntar por los cambios sin guardar.
  function setDirty(next) {
    if (next === dirty) return;
    dirty = next;
    if (platform === 'macos') post('editorDirty', { dirty });
  }

  function touch({ inspector: redrawInspector = true } = {}) {
    setDirty(JSON.stringify(doc) !== saved);
    renderSidebar();
    renderPlan();
    if (redrawInspector) renderInspector();
    validate();
    schedulePreview();
  }

  function select(next) {
    // Algo en otra planta (elegido en la lista o en las reglas de una escena): esa planta sube.
    const item = next.index != null ? doc[KEYS[next.kind]]?.[next.index] : null;
    const on = item && levelOf(next.kind, item);
    if (on && on !== level) { level = on; view = null; world?.setLevel(level); }
    sel = next;
    lastSnapshotKey = null;
    renderSidebar();
    renderPlan();
    renderInspector();
    if (isPhone) phone.selected(next);
  }

  function toast(text, bad = false) {
    toastEl.textContent = text;
    toastEl.className = `toast show${bad ? ' bad' : ''}`;
    clearTimeout(toast.timer);
    toast.timer = setTimeout(() => { toastEl.className = 'toast'; }, 2600);
  }

  /* ---------- plantas ---------- */

  const levelList = () => levelsOf(doc);
  const firstLevel = () => levelList()[0].id;
  const levelName = (id) => levelList().find((l) => l.id === id)?.name || id;
  const roomLevel = (id) => doc.rooms.find((r) => r.id === id)?.level ?? firstLevel();
  const levelRooms = (id = level) => doc.rooms.filter((r) => (r.level ?? firstLevel()) === id);
  // La planta en la que está un elemento; null para una escena, que es para toda la casa.
  function levelOf(kind, item) {
    if (kind === 'light' || kind === 'ac' || kind === 'boiler' || kind === 'camera' || kind === 'vacuum' || kind === 'tv') return roomLevel(item.room);
    if (kind === 'room' || kind === 'furniture' || kind === 'opening') return item.level ?? firstLevel();
    return null;
  }
  const here = (kind, item) => { const l = levelOf(kind, item); return l == null || l === level; };
  // Las cosas nuevas en una casa con plantas dicen en cuál están.
  const stamp = (item) => (Array.isArray(doc.levels) && doc.levels.length ? { ...item, level } : item);
  // La planta justo bajo la que se edita, dibujada tenue para alinear cosas con ella.
  function below(id = level) {
    const list = levelList();
    const i = list.findIndex((l) => l.id === id);
    return i > 0 ? list[i - 1] : null;
  }
  const outline = (rooms) => rooms.length && {
    minX: Math.min(...rooms.map((r) => r.rect[0])), minZ: Math.min(...rooms.map((r) => r.rect[1])),
    maxX: Math.max(...rooms.map((r) => r.rect[0] + r.rect[2])), maxZ: Math.max(...rooms.map((r) => r.rect[1] + r.rect[3])),
  };

  function checkLevel() {
    if (!levelList().some((l) => l.id === level)) level = firstLevel();
  }

  function setLevel(id) {
    if (id === level || !levelList().some((l) => l.id === id)) return;
    level = id;
    view = null;
    const item = sel.index != null ? doc[KEYS[sel.kind]]?.[sel.index] : null;
    if (item && !here(sel.kind, item)) sel = { kind: 'home' };
    if (sel.kind === 'level') sel = { kind: 'level', id };
    lastSnapshotKey = null;
    renderSidebar();
    renderPlan();
    renderInspector();
    world?.setLevel(level);
    haptic('tick');
  }

  // Antes de que las plantas cambien, todo dice en cuál está (sin "levels" en el
  // plano, o "level" en un elemento, está en la primera planta, y la primera puede estar a punto de cambiar).
  function pinLevels() {
    const first = firstLevel();
    for (const key of ['rooms', 'furniture', 'openings']) for (const item of doc[key]) item.level ??= first;
  }

  // De vuelta a una casa de una planta: el plano parece como si nunca hubiera tenido plantas.
  function unpinLevels() {
    delete doc.levels;
    for (const key of ['rooms', 'furniture', 'openings']) for (const item of doc[key]) delete item.level;
    level = firstLevel();
  }

  function addLevel(where = 'above') {
    snapshot();
    if (!Array.isArray(doc.levels) || !doc.levels.length) {
      const name = levelList()[0].name;
      doc.levels = [{ id: 'ground', name }];
      level = 'ground';
    }
    pinLevels();
    const ids = new Set(doc.levels.map((l) => l.id));
    let n = doc.levels.length + 1;
    while (ids.has(`floor${n}`)) n++;
    const id = `floor${n}`;
    const name = where === 'below' ? t('Basement') : LEVEL_NAMES[doc.levels.length] || t('Floor {n}', { n: doc.levels.length + 1 });
    doc.levels.splice(where === 'below' ? 0 : doc.levels.length, 0, { id, name });
    level = id;
    view = null;
    sel = { kind: 'level', id };
    world?.dispose();
    world = null;
    touch();
    toast(t('{name} added', { name }));
  }

  function removeLevel(id) {
    if (levelList().length < 2) return;
    snapshot();
    pinLevels();
    const gone = new Set(levelRooms(id).map((r) => r.id));
    dropRooms(gone);
    doc.furniture = doc.furniture.filter((f) => f.level !== id);
    doc.openings = doc.openings.filter((o) => o.level !== id);
    const name = levelName(id);
    doc.levels = doc.levels.filter((l) => l.id !== id);
    if (doc.levels.length === 1) unpinLevels();
    checkLevel();
    sel = { kind: 'home' };
    view = null;
    touch();
    toast(isPhone ? t('{name} removed · Undo brings it back', { name }) : t('{name} removed · ⌘Z brings it back', { name }));
  }

  function moveLevel(id, step) {
    pinLevels();
    const list = doc.levels;
    const i = list.findIndex((l) => l.id === id);
    const j = i + step;
    if (i < 0 || j < 0 || j >= list.length) return;
    snapshot();
    [list[i], list[j]] = [list[j], list[i]];
    touch();
  }

  // Una abertura en una pared que solo tiene una habitación de la planta (una pared exterior).
  function outside(o, rooms) {
    const mid = [(o.from[0] + o.to[0]) / 2, (o.from[1] + o.to[1]) / 2];
    const on = (r) => {
      const [x, z, w, d] = r.rect;
      const inX = mid[0] >= x - 1e-3 && mid[0] <= x + w + 1e-3;
      const inZ = mid[1] >= z - 1e-3 && mid[1] <= z + d + 1e-3;
      return inX && inZ && (Math.abs(mid[0] - x) < 1e-3 || Math.abs(mid[0] - x - w) < 1e-3
        || Math.abs(mid[1] - z) < 1e-3 || Math.abs(mid[1] - z - d) < 1e-3);
    };
    return rooms.filter(on).length < 2;
  }

  // Las habitaciones de la planta de abajo, copiadas arriba: las mismas paredes, ventanas y puertas interiores.
  function copyRoomsFromBelow(id = level) {
    const from = below(id);
    if (!from) return;
    snapshot();
    pinLevels();
    const rooms = levelRooms(from.id);
    for (const r of rooms) {
      doc.rooms.push({ id: uniqueId(`${r.id}.${id}`.replace(/[^a-z0-9.]+/gi, '')), name: r.name, rect: [...r.rect], floor: r.floor, level: id });
    }
    for (const o of doc.openings.filter((x) => x.level === from.id)) {
      if (o.type === 'door' && outside(o, rooms)) continue; // la puerta de entrada se queda abajo
      doc.openings.push({ ...structuredClone(o), level: id });
    }
    view = null;
    touch();
    toast(tn(rooms.length, '{n} room copied from {floor}', '{n} rooms copied from {floor}', { floor: from.name }));
  }

  // Una habitación tan grande como la planta de abajo (o toda la casa), para dividirla.
  function fillLevel(id = level) {
    snapshot();
    pinLevels();
    const b = outline(below(id) ? levelRooms(below(id).id) : doc.rooms) || { minX: 0, minZ: 0, maxX: 6, maxZ: 4 };
    doc.rooms.push({
      id: uniqueId('room'), name: t('New room'), rect: [b.minX, b.minZ, fix(b.maxX - b.minX), fix(b.maxZ - b.minZ)], floor: 'oak',
      ...(Array.isArray(doc.levels) ? { level: id } : {}),
    });
    sel = { kind: 'room', index: doc.rooms.length - 1 };
    view = null;
    touch();
  }

  function renderLevels() {
    const list = levelList();
    levelBar.replaceChildren(
      ...list.map((l) => h(`button.level-tab${l.id === level ? '.active' : ''}`, {
        role: 'tab', 'aria-selected': String(l.id === level),
        title: l.id === level ? t('{floor} · click for its settings', { floor: l.name }) : t('Edit {floor}', { floor: l.name }),
        onclick: () => { if (l.id === level) select({ kind: 'level', id: l.id }); else setLevel(l.id); },
      }, l.name, h('span.n', levelRooms(l.id).length))),
      h('button.level-add', { title: t('Add a floor'), 'aria-label': t('Add a floor'), onclick: () => addLevel() }, icon('plus', 14, 2.4), isPhone ? null : t('Floor')));
    levelBar.querySelector('.active')?.scrollIntoView?.({ block: 'nearest', inline: 'nearest' });

    const empty = !levelRooms().length;
    emptyCard.hidden = !empty;
    if (empty) {
      const under = below();
      emptyCard.replaceChildren(h('b', t('{floor} is empty', { floor: levelName(level) })),
        h('p', under ? t('Copy the rooms of {floor}, or start with one room as big as it and divide it up.', { floor: under.name }) : t('Add a room to start.')),
        h('div.empty-actions',
          under ? h('button.btn.primary', { onclick: () => copyRoomsFromBelow() }, icon('copy', 14, 2.2), t('Copy {floor}', { floor: under.name })) : null,
          h('button.btn', { onclick: () => fillLevel() }, icon('room', 14, 2.2), under ? t('One big room') : t('Add a room'))));
    }
  }

  /* ---------- vista: qué parte del plano se muestra ---------- */

  function bounds() {
    const b = outline(levelRooms()) || outline(below() ? levelRooms(below().id) : []) || outline(doc.rooms);
    return b || { minX: 0, minZ: 0, maxX: 6, maxZ: 4 };
  }

  // La planta encajada en la caja del plano, libre de las barras sobre ella.
  function fitBox() {
    const b = bounds();
    const rect = plan.getBoundingClientRect();
    const W = rect.width || 390;
    const H = rect.height || 600;
    // En un teléfono los lados se mantienen libres del gesto de volver del sistema, para poder agarrar los tiradores de ahí.
    const pad = isPhone ? { top: 64, side: 34, bottom: 24 } : { top: 64, side: 56, bottom: 84 };
    const scale = Math.max(1, Math.min((W - pad.side * 2) / (b.maxX - b.minX), (H - pad.top - pad.bottom) / (b.maxZ - b.minZ)));
    const w = W / scale;
    const hh = H / scale;
    const midY = pad.top + (H - pad.top - pad.bottom) / 2;
    return { x: (b.minX + b.maxX) / 2 - w / 2, y: (b.minZ + b.maxZ) / 2 - midY / scale, w, h: hh };
  }

  const box = () => view || fitBox();

  function applyView() {
    if (view) {
      // La caja del plano cambió de forma (subió una hoja, se redimensionó la ventana): mantén el centro y el zoom.
      const rect = plan.getBoundingClientRect();
      const hh = rect.width ? view.w * rect.height / rect.width : view.h;
      view = { ...view, y: view.y + (view.h - hh) / 2, h: hh };
    }
    const v = box();
    plan.setAttribute('viewBox', `${v.x} ${v.y} ${v.w} ${v.h}`);
  }
  new ResizeObserver(() => applyView()).observe(plan);

  // Amplía por `factor` (más de 1 es más cerca) manteniendo donde está el punto del plano bajo (cx, cy).
  function zoomAt(factor, cx, cy) {
    const rect = plan.getBoundingClientRect();
    const v = box();
    const fit = fitBox();
    const w = clamp(v.w / factor, 1.6, Math.max(fit.w * 3, 30));
    const hh = w * rect.height / rect.width;
    const fx = (cx - rect.left) / rect.width;
    const fy = (cy - rect.top) / rect.height;
    view = { x: v.x + fx * v.w - fx * w, y: v.y + fy * v.h - fy * hh, w, h: hh };
    applyView();
  }
  function zoomBy(factor) {
    const rect = plan.getBoundingClientRect();
    zoomAt(factor, rect.left + rect.width / 2, rect.top + rect.height / 2);
  }
  // Muestra otra vez toda la planta.
  function reveal() { view = null; applyView(); }

  // Cuántos metros son unos píxeles de pantalla: el ajuste llega hasta ahí.
  const pixels = (px) => px / (plan.getScreenCTM()?.a || 60);

  function zoomBar() {
    return h('div.zoom',
      h('button', { title: t('Zoom in (⌘+ or pinch)'), 'aria-label': t('Zoom in'), onclick: () => zoomBy(1.35) }, icon('zoomIn', 16, 2)),
      h('button', { title: t('Zoom out'), 'aria-label': t('Zoom out'), onclick: () => zoomBy(1 / 1.35) }, icon('zoomOut', 16, 2)),
      h('button', { title: t('Show the whole floor (⌘0)'), 'aria-label': t('Show the whole floor'), onclick: reveal }, icon('fit', 16, 2)));
  }

  // Lo que se puede añadir, para la barra bajo el plano (Mac) y la hoja Añadir (teléfono):
  // [clave, icono, etiqueta, ejecutar, la información emergente del botón].
  function addable() {
    return [
      ['room', 'room', t('Room'), () => add('room'), t('Add a room')],
      ['light', 'bulb', t('Lamp'), () => add('light'), t('Add a lamp')],
      ['outlet', 'plug', t('Outlet'), () => add('light', { outlet: true }), t('Add an outlet')],
      ['tree', 'tree', t('Tree'), () => add('light', { festive: 'tree' }), t('Add a Christmas tree')],
      ['garland', 'garland', t('Garland'), () => add('light', { festive: 'garland' }), t('Add a garland')],
      ['ac', 'ac', t('Air conditioner'), () => add('ac'), t('Add an air conditioner')],
      ['boiler', 'boiler', t('Boiler'), () => add('boiler'), t('Add a boiler')],
      ['camera', 'cctv', t('Camera'), () => add('camera'), t('Add a camera')],
      ['vacuum', 'vacuum', t('Vacuum'), () => add('vacuum'), t('Add a robot vacuum')],
      ['tv', 'tv', t('TV'), () => add('tv'), t('Add a TV')],
      ['door', 'opening', t('Door'), () => add('opening', { type: 'door' }), t('Add a door')],
      ['window', 'window', t('Window'), () => add('opening', { type: 'window' }), t('Add a window')],
      ['stairs', 'stairs', t('Stairs'), () => add('furniture', { type: 'stairs' }), t('Add stairs')],
      ['furniture', 'furniture', t('Furniture'), () => add('furniture'), t('Add furniture')],
    ];
  }

  function addBar() {
    return h('div.add-bar', addable().map(([key, name, text, run, title]) => h('button', {
      title, 'data-add': key, onclick: () => { run(); },
    }, icon(name, 18, 1.9), h('span', key === 'ac' ? t('AC') : text))));
  }

  /* ---------- validación + vista previa ---------- */

  let valid = null;
  function validate() {
    try {
      valid = normalize(structuredClone(doc));
      const linked = [...doc.lights, ...doc.acs, ...doc.boilers, ...doc.cameras, ...doc.vacuums, ...doc.tvs].filter(isLinked).length;
      status.className = 'status';
      const parts = [
        levelList().length > 1 ? tn(levelList().length, '{n} floor', '{n} floors') : null,
        tn(doc.rooms.length, '{n} room', '{n} rooms'),
        tn(doc.lights.length, '{n} light', '{n} lights'),
        tn(doc.acs.length, '{n} AC', '{n} ACs'),
        doc.boilers.length ? tn(doc.boilers.length, '{n} boiler', '{n} boilers') : null,
        doc.cameras.length ? tn(doc.cameras.length, '{n} camera', '{n} cameras') : null,
        doc.vacuums.length ? tn(doc.vacuums.length, '{n} vacuum', '{n} vacuums') : null,
        doc.tvs.length ? tn(doc.tvs.length, '{n} TV', '{n} TVs') : null,
        tn(linked, '{n} linked to real devices', '{n} linked to real devices'),
      ].filter(Boolean);
      status.replaceChildren(h('span.ok', '●'), ` ${parts.join(' · ')}`, dirty ? h('span.dirty', ` · ${t('unsaved changes')}`) : '');
    } catch (e) {
      valid = null;
      status.className = 'status bad';
      status.textContent = `⚠ ${e.message}`;
    }
    saveBtn.disabled = !valid;
    if (isPhone) phone.refresh();
  }

  function previewStore(cfg) {
    const state = { lights: {}, acs: {}, boilers: {}, cameras: {}, vacuums: {}, tvs: {}, festive: false };
    for (const v of cfg.tvs || []) state.tvs[v.id] = { on: previewLights, app: null, playing: null, online: true };
    for (const l of cfg.lights) {
      state.lights[l.id] = { on: previewLights, brightness: 0.85, temp: 3200, color: l.color || null, palette: l.festive?.lights, effect: l.festive?.effect };
    }
    for (const v of cfg.vacuums) state.vacuums[v.id] = { status: 'docked', battery: 100, mop: 'off', job: null, online: true };
    for (const a of cfg.acs) state.acs[a.id] = { on: previewLights, mode: 'cool', fan: 'auto', swing: 'swing', sleep: false, target: 23 };
    for (const b of cfg.boilers || []) state.boilers[b.id] = { on: previewLights, target: 21, alarm: false, online: true };
    for (const c of cfg.cameras) state.cameras[c.id] = { on: true, record: false, led: true, online: true, pan: 0, tiltBy: 0 };
    return { state, on: () => () => {}, isDemoVacuum: () => true };
  }

  let previewTimer = 0;
  function schedulePreview(delay = 350) {
    clearTimeout(previewTimer);
    previewTimer = setTimeout(buildPreview, delay);
  }

  function buildPreview() {
    previewToggle.replaceChildren(icon(previewLights ? 'bright' : 'moon', 14), previewLights ? t('Lights on') : t('Lights off'));
    if (!valid) return;
    if (isPhone && !phone.show3D) { world?.dispose(); world = null; previewHost.replaceChildren(); return; }
    world?.dispose();
    world = null;
    const canvas = h('canvas');
    previewHost.replaceChildren(canvas);
    try {
      world = createWorld(canvas, valid, previewStore(valid), {
        level,
        onHover() {},
        onPick(target) {
          if (!target) return;
          const index = doc[KEYS[target.kind]].findIndex((x) => x.id === target.id);
          if (index >= 0) select({ kind: target.kind, index });
        },
      });
      world.setInsets(isPhone ? 20 : 6, isPhone ? 20 : 6);
      world.setRunning(true);
      const w = world;
      new ResizeObserver(() => { if (world === w) w.resize(); }).observe(canvas);
    } catch (e) {
      previewHost.replaceChildren(h('div.preview-error', String(e.message || e)));
    }
  }

  /* ---------- barra lateral ---------- */

  function rowLabel(kind, item) {
    if (kind === 'room') return [item.name || item.id, t('{width} × {depth} m', { width: formatNumber(fix(item.rect[2])), depth: formatNumber(fix(item.rect[3])) })];
    if (kind === 'light') {
      const look = item.tree ? t('Christmas tree') : item.garland ? t('Garland') : item.outlet ? t('Outlet') : label(LIGHT_LABEL, item.type);
      return [item.name || item.id, `${roomName(item.room)} · ${look}`];
    }
    if (kind === 'ac' || kind === 'boiler' || kind === 'camera') return [item.name || item.id, `${roomName(item.room)} · ${label(WALL_LABEL, item.wall)}`];
    if (kind === 'vacuum' || kind === 'tv') return [item.name || item.id, `${roomName(item.room)} · ${isLinked(item) ? t('Linked') : t('Demo')}`];
    if (kind === 'furniture') return [label(FURNITURE_LABEL, item.type), roomName(roomAt(item.pos)?.id) || '—'];
    if (kind === 'opening' && !item.to) return [label(OPENING_LABEL, item.type || 'door'), ''];
    if (kind === 'opening') return [label(OPENING_LABEL, item.type || 'door'), t('{length} m', { length: formatNumber(fix(Math.hypot(item.to[0] - item.from[0], item.to[1] - item.from[1]))) })];
    const rules = Object.keys(item.lights || {}).length;
    return [item.name || item.id, tn(rules, '{n} rule', '{n} rules')];
  }

  const roomName = (id) => doc.rooms.find((r) => r.id === id)?.name || id || '';
  const roomAt = ([x, z]) => levelRooms().find((r) => {
    if (Array.isArray(r.polygon) && r.polygon.length >= 3) {
      let inside = false;
      r.polygon.forEach(([x1, z1], i) => {
        const [x2, z2] = r.polygon[(i + 1) % r.polygon.length];
        if ((z1 > z) !== (z2 > z) && x < ((x2 - x1) * (z - z1)) / (z2 - z1) + x1) inside = !inside;
      });
      return inside;
    }
    return x >= r.rect[0] && x <= r.rect[0] + r.rect[2] && z >= r.rect[1] && z <= r.rect[1] + r.rect[3];
  });

  function renderSidebar() {
    const nodes = [h(`button.row.home-row${sel.kind === 'home' ? '.active' : ''}`, { onclick: () => select({ kind: 'home' }) },
      icon('home', 15), h('span.row-name', t('Home settings'))),
    links.sidebarRow(sel.kind === 'connections' || sel.kind === 'service', () => select({ kind: 'connections' }))];
    const list = levelList();
    nodes.push(h('div.group', h('span', t('Floors')), h('span.n', list.length),
      h('button.add', { title: t('Add a floor'), 'aria-label': t('Add a floor'), onclick: () => addLevel() }, icon('plus', 14, 2.4))));
    for (const l of [...list].reverse()) {
      const active = sel.kind === 'level' && sel.id === l.id;
      nodes.push(h(`div.row.level-row${active ? '.active' : ''}${l.id === level ? '.current' : ''}`, {
        role: 'button', tabindex: 0, onclick: () => { setLevel(l.id); select({ kind: 'level', id: l.id }); },
      }, icon('layers', 14, 2), h('span.row-name', l.name), h('span.row-sub', tn(levelRooms(l.id).length, '{n} room', '{n} rooms')),
      list.length > 1 ? h('button.del', { title: t('Remove this floor'), 'aria-label': t('Remove {name}', { name: l.name }), onclick: (e) => { e.stopPropagation(); removeLevel(l.id); } }, icon('close', 13, 2.4)) : null));
    }
    for (const kind of Object.keys(KEYS)) {
      const items = doc[KEYS[kind]];
      const shown = items.filter((item) => here(kind, item)).length;
      nodes.push(h('div.group',
        h('span', `${TITLES[kind]}`), h('span.n', shown),
        h('button.add', { title: ADD_TITLES[kind], 'aria-label': ADD_TITLES[kind], onclick: () => add(kind) }, icon('plus', 14, 2.4))));
      items.forEach((item, index) => {
        if (!here(kind, item)) return;
        const [name, sub] = rowLabel(kind, item);
        const active = sel.kind === kind && sel.index === index;
        nodes.push(h(`div.row${active ? '.active' : ''}`, { role: 'button', tabindex: 0, onclick: () => select({ kind, index }) },
          h('span.row-name', name),
          isLinked(item) ? h('span.linked', { title: t('Linked to a real device') }, icon('link', 12, 2.2)) : null,
          h('span.row-sub', sub),
          h('button.del', { title: t('Remove'), 'aria-label': t('Remove {name}', { name }), onclick: (e) => { e.stopPropagation(); remove(kind, index); } }, icon('close', 13, 2.4))));
      });
    }
    const top = sidebar.scrollTop;
    sidebar.replaceChildren(...nodes);
    sidebar.scrollTop = top;
  }

  function uniqueId(base) {
    const ids = new Set([...doc.rooms, ...doc.lights, ...doc.acs, ...doc.boilers, ...doc.cameras, ...doc.vacuums, ...doc.tvs, ...doc.scenes].map((x) => x.id));
    if (!ids.has(base)) return base;
    for (let i = 2; ; i++) if (!ids.has(`${base}${i}`)) return `${base}${i}`;
  }

  function add(kind, { type, outlet = false, festive = null, from = null } = {}) {
    // En una planta vacía la primera habitación es tan grande como la planta de abajo, lista para dividirse.
    if (kind === 'room' && !levelRooms().length && below()) { fillLevel(); return; }
    snapshot();
    const rooms = levelRooms();
    const picked = sel.index != null ? doc[KEYS[sel.kind]]?.[sel.index] : null;
    const room = (sel.kind === 'room' && picked) || (picked?.room && rooms.find((r) => r.id === picked.room)) || rooms[0];
    const center = room ? [fix(room.rect[0] + room.rect[2] / 2), fix(room.rect[1] + room.rect[3] / 2)] : [1, 1];
    const list = doc[KEYS[kind]];
    if (kind === 'room') {
      const maxX = Math.max(0, ...rooms.map((r) => r.rect[0] + r.rect[2]));
      const minZ = Math.min(...rooms.map((r) => r.rect[1]), 0);
      list.push(stamp({ id: uniqueId('room'), name: t('New room'), rect: [fix(maxX), fix(rooms.length ? minZ : 0), 3, 3], floor: 'oak' }));
    } else if (kind === 'light') {
      if (!room) return toast(t('Add a room first'), true);
      if (festive === 'tree') {
        // En una esquina de la habitación, lejos del centro por donde camina la gente. Las apps antiguas la muestran como lámpara de pie.
        const [x, z, w, d] = room.rect;
        list.push({ id: uniqueId(`${room.id}.tree`), name: t('Christmas tree'), room: room.id, type: 'floor',
          pos: [fix(x + w - 0.75), fix(z + d - 0.75)], capabilities: [],
          tree: { style: 'classic', height: 1.8, color: 'green', ornaments: 'classic', topper: 'star', lights: 'multi', effect: 'twinkle' } });
      } else if (festive === 'garland') {
        // A lo largo de la pared norte de la habitación, bajo el techo. Las apps antiguas la muestran como tira de luz.
        const [x, z, w] = room.rect;
        list.push({ id: uniqueId(`${room.id}.garland`), name: t('Garland'), room: room.id, type: 'strip',
          pos: [fix(x + w / 2), fix(z + 0.15)], length: fix(Math.min(3, Math.max(0.8, w - 0.6))), capabilities: [],
          garland: { style: 'swag', lights: 'warm', effect: 'steady' } });
      } else if (outlet) {
        // En la pared norte de la habitación, lejos de los enchufes que ya hay ahí.
        const [x, z, w] = room.rect;
        const taken = doc.lights.filter((l) => l.outlet && l.room === room.id).length;
        const along = fix(x + Math.min(w - 0.3, 0.6 + taken * 0.5));
        list.push({ id: uniqueId(`${room.id}.outlet`), name: t('New outlet'), room: room.id, type: 'table', outlet: true, pos: [along, fix(z + 0.15)], capabilities: [] });
      } else {
        list.push({ id: uniqueId(`${room.id}.light`), name: t('New light'), room: room.id, type: 'ceiling', pos: freeSpot(room, center), capabilities: [] });
      }
    } else if (kind === 'ac') {
      if (!room) return toast(t('Add a room first'), true);
      list.push({ id: uniqueId(`${room.id}.ac`), name: t('{room} AC', { room: room.name }), room: room.id, wall: 'north', pos: [center[0], room.rect[1]], y: 2.2 });
    } else if (kind === 'boiler') {
      if (!room) return toast(t('Add a room first'), true);
      // En la pared norte de la habitación, a media altura: una caldera de demostración hasta que se vincula.
      list.push({ id: uniqueId(`${room.id}.boiler`), name: t('Boiler'), room: room.id, wall: 'north', pos: [center[0], room.rect[1]], y: 1.45 });
    } else if (kind === 'camera') {
      if (!room) return toast(t('Add a room first'), true);
      // En una esquina de la pared norte, mirando a través de la habitación: una cámara de demostración hasta que se vincula.
      const [x, z, w] = room.rect;
      const right = doc.cameras.some((c) => c.room === room.id && c.pos[0] > x + w / 2);
      list.push({ id: uniqueId(`${room.id}.camera`), name: t('{room} camera', { room: room.name || room.id }), room: room.id, wall: 'north',
        pos: [fix(right ? x + 0.35 : x + w - 0.35), z], aim: right ? 38 : -38, tilt: 30 });
    } else if (kind === 'vacuum') {
      if (!room) return toast(t('Add a room first'), true);
      // Su base contra la pared norte de la habitación, cerca de una esquina: un aspirador de demostración hasta que se vincula.
      const [x, z, w] = room.rect;
      list.push({ id: uniqueId(`${room.id}.vacuum`), name: t('Robot vacuum'), room: room.id, pos: [fix(x + Math.min(w / 2, 0.8)), fix(z + 0.15)] });
    } else if (kind === 'tv') {
      const home = (from && roomAt(from.pos)) || room;
      if (!home) return toast(t('Add a room first'), true);
      // Una tele de mueble hecha inteligente mantiene su sitio; una nueva se apoya contra la pared oeste de la habitación.
      const [x, z, , d] = home.rect;
      list.push({ id: uniqueId(`${home.id}.tv`), name: t('TV'), room: home.id,
        pos: from ? [...from.pos] : [fix(x + 0.32), fix(z + d / 2)], rot: from ? from.rot || 0 : 90,
        width: from ? fix((from.width || 1.7) * 0.84) : 1.22 });
    } else if (kind === 'furniture') {
      list.push(stamp(type === 'stairs' ? { type, pos: center, rot: 0, width: 1, depth: 2.8 } : { type: type || 'sofa', pos: center, rot: 0 }));
    } else if (kind === 'opening') {
      if (!room) return toast(t('Add a room first'), true);
      // Una puerta en la pared cercana (sur); una ventana en la lejana (norte), donde la muestra el modelo 3D.
      const half = type === 'window' ? 0.6 : 0.45;
      const z = type === 'window' ? room.rect[1] : room.rect[1] + room.rect[3];
      list.push(stamp({ type: type || 'door', from: [fix(center[0] - half), fix(z)], to: [fix(center[0] + half), fix(z)] }));
    } else if (kind === 'scene') {
      list.push({ id: uniqueId('scene'), name: t('New scene'), icon: 'sparkles', lights: { '*': { on: false } } });
    }
    sel = { kind, index: list.length - 1 };
    if (view && !inView(list[list.length - 1])) view = null;
    touch();
    if (isPhone) phone.selected(sel);
  }

  // Si el centro de un elemento está en la parte del plano en muestra.
  function inView(item) {
    const p = item.pos || item.from || (item.rect && [item.rect[0] + item.rect[2] / 2, item.rect[1] + item.rect[3] / 2]);
    if (!p || !view) return true;
    return p[0] > view.x && p[0] < view.x + view.w && p[1] > view.y && p[1] < view.y + view.h;
  }

  // Una copia de lo seleccionado, junto a ello. Una lámpara o aire copiado no está vinculado al mismo dispositivo.
  function duplicate() {
    const kind = sel.kind;
    const item = sel.index != null ? doc[KEYS[kind]]?.[sel.index] : null;
    if (!item) return;
    snapshot();
    const copy = structuredClone(item);
    if (kind === 'room') {
      copy.id = uniqueId(item.id);
      copy.name = `${item.name || item.id} 2`;
      copy.rect[0] = fix(item.rect[0] + item.rect[2]);
    } else if (kind === 'light' || kind === 'ac' || kind === 'boiler' || kind === 'camera' || kind === 'vacuum' || kind === 'tv') {
      copy.id = uniqueId(item.id);
      for (const key of ['tuya', 'link', 'sensor', 'stream']) delete copy[key];
      if (kind === 'ac' || kind === 'boiler' || kind === 'camera') {
        const along = item.wall === 'north' || item.wall === 'south' ? 0 : 1;
        copy.pos[along] = fix(copy.pos[along] + 1.1);
      } else copy.pos = [fix(item.pos[0] + 0.5), fix(item.pos[1])];
    } else if (kind === 'furniture') {
      copy.pos = [fix(item.pos[0] + 0.4), fix(item.pos[1] + 0.4)];
    } else if (kind === 'opening') {
      const alongX = item.from[1] === item.to[1];
      const len = Math.abs(alongX ? item.to[0] - item.from[0] : item.to[1] - item.from[1]) + 0.3;
      const k = alongX ? 0 : 1;
      copy.from[k] = fix(copy.from[k] + len);
      copy.to[k] = fix(copy.to[k] + len);
    } else if (kind === 'scene') {
      copy.id = uniqueId(item.id);
      copy.name = t('{name} copy', { name: item.name || item.id });
    }
    doc[KEYS[kind]].push(copy);
    sel = { kind, index: doc[KEYS[kind]].length - 1 };
    touch();
    toast(t('Duplicated'));
  }

  // Gira un mueble o una lámpara un cuarto (o, con `step`, un poco).
  function rotate(step = 90) {
    const item = sel.index != null ? doc[KEYS[sel.kind]]?.[sel.index] : null;
    if (!item || !['furniture', 'light', 'tv'].includes(sel.kind)) return;
    snapshot(`rotate${sel.kind}${sel.index}`);
    item.rot = (((item.rot || 0) + step) % 360 + 540) % 360 - 180;
    touch();
  }

  // Divide una habitación por su lado más largo, con una puerta entre las dos mitades.
  function splitRoom(index) {
    const room = doc.rooms[index];
    if (!room) return;
    const [x, z, w, d] = room.rect;
    if (Math.max(w, d) < MIN_ROOM * 2) { toast(t('Too small to split'), true); return; }
    snapshot();
    const across = w >= d;
    const cut = round((across ? w : d) / 2, 0.05);
    const next = structuredClone(room);
    next.id = uniqueId(room.id);
    next.name = `${room.name || room.id} 2`;
    if (across) {
      room.rect = [x, z, fix(cut), d];
      next.rect = [fix(x + cut), z, fix(w - cut), d];
    } else {
      room.rect = [x, z, w, fix(cut)];
      next.rect = [x, fix(z + cut), w, fix(d - cut)];
    }
    doc.rooms.push(next);
    const inNext = ([px, pz]) => px >= next.rect[0] && px <= next.rect[0] + next.rect[2] && pz >= next.rect[1] && pz <= next.rect[1] + next.rect[3];
    for (const dev of [...doc.lights, ...doc.acs, ...doc.boilers, ...doc.cameras, ...doc.vacuums, ...doc.tvs]) if (dev.room === room.id && inNext(dev.pos)) dev.room = next.id;
    const mid = across ? [fix(x + cut), fix(z + d / 2)] : [fix(x + w / 2), fix(z + cut)];
    const door = across ? { from: [mid[0], fix(mid[1] - 0.45)], to: [mid[0], fix(mid[1] + 0.45)] } : { from: [fix(mid[0] - 0.45), mid[1]], to: [fix(mid[0] + 0.45), mid[1]] };
    doc.openings.push(stamp({ type: 'door', ...door, ...(room.level ? { level: room.level } : {}) }));
    sel = { kind: 'room', index: doc.rooms.length - 1 };
    touch();
    toast(t('Split in two, with a door between'));
  }

  // Mueve una habitación, y lo que está en ella, a otra planta.
  function moveRoomToLevel(index, id) {
    const room = doc.rooms[index];
    if (!room || id === (room.level ?? firstLevel())) return;
    pinLevels();
    const [x, z, w, d] = room.rect;
    const inside = ([px, pz]) => px >= x - 1e-6 && px <= x + w + 1e-6 && pz >= z - 1e-6 && pz <= z + d + 1e-6;
    for (const f of doc.furniture) if (f.level === room.level && Array.isArray(f.pos) && inside(f.pos)) f.level = id;
    for (const o of doc.openings) if (o.level === room.level && inside(o.from) && inside(o.to)) o.level = id;
    room.level = id;
    level = id;
    view = null;
    world?.setLevel(id);
  }

  // El centro de la habitación, o el lugar más cercano a su alrededor en el que no esté ninguna otra lámpara.
  function freeSpot(room, center) {
    const [x, z, w, d] = room.rect;
    const taken = (p) => doc.lights.some((l) => here('light', l) && Math.hypot(l.pos[0] - p[0], l.pos[1] - p[1]) < 0.45);
    for (let ring = 0; ring < 4; ring++) {
      for (let k = 0; k < Math.max(1, ring * 6); k++) {
        const a = (k / Math.max(1, ring * 6)) * Math.PI * 2;
        const p = [fix(round(center[0] + Math.cos(a) * ring * 0.6)), fix(round(center[1] + Math.sin(a) * ring * 0.6))];
        if (p[0] > x + 0.2 && p[0] < x + w - 0.2 && p[1] > z + 0.2 && p[1] < z + d - 0.2 && !taken(p)) return p;
      }
    }
    return center;
  }

  function remove(kind, index) {
    snapshot();
    const [gone] = doc[KEYS[kind]].splice(index, 1);
    if (kind === 'room') dropRooms(new Set([gone.id]));
    else if (kind === 'light' || kind === 'ac') forgetDevices();
    sel = { kind: 'home' };
    touch();
  }

  // Los dispositivos no pueden sobrevivir a su habitación.
  function dropRooms(ids) {
    doc.rooms = doc.rooms.filter((r) => !ids.has(r.id));
    doc.lights = doc.lights.filter((l) => !ids.has(l.room));
    doc.acs = doc.acs.filter((a) => !ids.has(a.room));
    doc.boilers = doc.boilers.filter((b) => !ids.has(b.room));
    doc.cameras = doc.cameras.filter((c) => !ids.has(c.room));
    doc.vacuums = doc.vacuums.filter((v) => !ids.has(v.room));
    doc.tvs = doc.tvs.filter((v) => !ids.has(v.room));
    forgetDevices();
  }

  // Las escenas sueltan los dispositivos que ya no están.
  function forgetDevices() {
    const ids = new Set([...doc.lights, ...doc.acs].map((d) => d.id));
    for (const sc of doc.scenes) {
      for (const map of [sc.lights, sc.acs]) for (const id of Object.keys(map || {})) if (id !== '*' && !ids.has(id)) delete map[id];
    }
  }

  /* ---------- plano (SVG) ---------- */

  const isSel = (kind, index) => sel.kind === kind && sel.index === index;
  const svText = (attrs, value) => sv('text', attrs, document.createTextNode(value));

  // Un tramo de escaleras en el plano: sus peldaños, y una flecha hacia arriba desde donde subes.
  function stairsMarks(w, d, cls) {
    const steps = Math.max(3, Math.round(d / 0.28));
    const marks = [];
    for (let i = 1; i < steps; i++) {
      const y = -d / 2 + (d * i) / steps;
      marks.push(sv('line', { x1: -w / 2, x2: w / 2, y1: y, y2: y, class: `${cls}-step` }));
    }
    marks.push(sv('path', { d: `M0 ${d / 2 - 0.25}V${-d / 2 + 0.3}M-0.16 ${-d / 2 + 0.5}L0 ${-d / 2 + 0.3}L0.16 ${-d / 2 + 0.5}`, class: `${cls}-arrow` }));
    return marks;
  }

  function renderPlan() {
    applyView();
    renderLevels();
    // Los dedos son más grandes que un puntero de ratón: en un teléfono las cosas pequeñas tienen un objetivo más ancho.
    const big = isPhone;
    const kids = [
      sv('defs', {}, sv('pattern', { id: 'grid', width: 1, height: 1, patternUnits: 'userSpaceOnUse' },
        sv('path', { d: 'M1 0H0V1', fill: 'none', stroke: 'rgba(255,255,255,0.07)', 'stroke-width': 0.015 }),
        sv('path', { d: 'M0.5 0V1M0 0.5H1', fill: 'none', stroke: 'rgba(255,255,255,0.03)', 'stroke-width': 0.01 }))),
      sv('rect', { x: -500, y: -500, width: 1000, height: 1000, fill: 'url(#grid)', 'data-kind': 'none' }),
    ];

    // La planta de abajo, tenue, para alinear las paredes (y las escaleras que suben) con ella.
    const under = below();
    const ghostStairs = sv('g', { class: 'p-ghost' });
    if (under) {
      const ghost = sv('g', { class: 'p-ghost' });
      for (const r of levelRooms(under.id)) {
        const [x, z, w, d] = r.rect;
        ghost.append(sv('rect', { x, y: z, width: w, height: d }), svText({ x: x + w / 2, y: z + d / 2, class: 'p-ghost-label' }, r.name || r.id));
      }
      kids.push(ghost);
      // Las escaleras que suben desde abajo se muestran sobre las habitaciones de esta planta: ahí va el rellano.
      for (const f of doc.furniture) {
        if (f.type !== 'stairs' || (f.level ?? firstLevel()) !== under.id || !Array.isArray(f.pos)) continue;
        const [w, d] = footprint(f);
        ghostStairs.append(sv('g', { transform: `translate(${f.pos[0]} ${f.pos[1]}) rotate(${-(f.rot || 0)})` },
          sv('rect', { x: -w / 2, y: -d / 2, width: w, height: d, class: 'p-ghost-stairs' }), ...stairsMarks(w, d, 'p-ghost')));
      }
    }

    doc.rooms.forEach((r, i) => {
      if (!here('room', r)) return;
      const [x, z, w, d] = r.rect;
      // Una estancia poligonal (pasillo en L/T/U/Z/Y, trapecio, medio
      // hexágono) se dibuja por su contorno, no por su caja envolvente.
      const shape = Array.isArray(r.polygon) && r.polygon.length >= 3
        ? sv('path', {
          d: `${r.polygon.map(([px, pz], k) => `${k ? 'L' : 'M'}${px} ${pz}`).join('')}Z`,
          fill: FLOOR_FILL[r.floor] || FLOOR_FILL.oak,
        })
        : sv('rect', { x, y: z, width: w, height: d, fill: FLOOR_FILL[r.floor] || FLOOR_FILL.oak });
      kids.push(sv('g', { class: `p-room${isSel('room', i) ? ' sel' : ''}`, 'data-kind': 'room', 'data-index': i },
        shape,
        svText({ x: x + w / 2, y: z + d / 2 - 0.02, class: 'p-label' }, r.name || r.id),
        svText({ x: x + w / 2, y: z + d / 2 + 0.3, class: 'p-dim' }, `${fix(w)} × ${fix(d)}`)));
    });

    kids.push(ghostStairs);

    doc.furniture.forEach((f, i) => {
      if (!Array.isArray(f.pos) || !here('furniture', f)) return;
      const [w, d] = footprint(f);
      const stairs = f.type === 'stairs';
      kids.push(sv('g', {
        class: `p-furn${stairs ? ' stairs' : ''}${isSel('furniture', i) ? ' sel' : ''}`, 'data-kind': 'furniture', 'data-index': i,
        transform: `translate(${f.pos[0]} ${f.pos[1]}) rotate(${-(f.rot || 0)})`,
      },
        sv('rect', { x: -w / 2, y: -d / 2, width: w, height: d, rx: stairs ? 0.02 : 0.06 }),
        ...(stairs ? stairsMarks(w, d, 'p-stairs')
          // una marca señala el frente de la pieza
          : [sv('path', { d: `M${-w / 4} ${d / 2}H${w / 4}`, class: 'front' })])));
    });

    doc.openings.forEach((o, i) => {
      if (!here('opening', o)) return;
      if (big) kids.push(sv('line', { class: 'p-hit', 'data-kind': 'opening', 'data-index': i, x1: o.from[0], y1: o.from[1], x2: o.to[0], y2: o.to[1] }));
      kids.push(sv('line', {
        class: `p-open ${o.type || 'door'}${isSel('opening', i) ? ' sel' : ''}`, 'data-kind': 'opening', 'data-index': i,
        x1: o.from[0], y1: o.from[1], x2: o.to[0], y2: o.to[1],
      }));
    });

    doc.acs.forEach((a, i) => {
      if (!here('ac', a)) return;
      const rot = { north: 0, east: 90, south: 180, west: 270 }[a.wall] || 0;
      kids.push(sv('g', {
        class: `p-ac${isSel('ac', i) ? ' sel' : ''}`, 'data-kind': 'ac', 'data-index': i,
        transform: `translate(${a.pos[0]} ${a.pos[1]}) rotate(${rot})`,
      }, big ? sv('rect', { x: -0.62, y: -0.12, width: 1.24, height: 0.74, class: 'hit' }) : null,
        sv('rect', { x: -0.47, y: 0.08, width: 0.94, height: 0.24, rx: 0.07 }),
        sv('path', { d: 'M-0.3 0.42v0.22M0 0.42v0.3M0.3 0.42v0.22', class: 'flow' })));
    });

    // Una caldera desde arriba: su cuerpo vertical contra la pared, la mirilla
    // redonda y los tubos saliendo hacia la habitación.
    doc.boilers.forEach((b, i) => {
      if (!here('boiler', b)) return;
      const rot = { north: 0, east: 90, south: 180, west: 270 }[b.wall] || 0;
      kids.push(sv('g', {
        class: `p-boiler${isSel('boiler', i) ? ' sel' : ''}${isLinked(b) ? ' linked' : ''}`, 'data-kind': 'boiler', 'data-index': i,
        transform: `translate(${b.pos[0]} ${b.pos[1]}) rotate(${rot})`,
      }, big ? sv('rect', { x: -0.45, y: -0.12, width: 0.9, height: 0.85, class: 'hit' }) : null,
        sv('rect', { x: -0.22, y: 0.08, width: 0.44, height: 0.34, rx: 0.08, class: 'body' }),
        sv('circle', { cx: 0, cy: 0.25, r: 0.075, class: 'flame' }),
        sv('path', { d: 'M-0.13 0.42v0.18M0 0.42v0.18M0.13 0.42v0.18', class: 'pipes' })));
    });

    // Una cámara: un cuerpo pequeño en su pared y una cuña para donde mira.
    doc.cameras.forEach((c, i) => {
      if (!here('camera', c)) return;
      const rot = ({ north: 0, east: 90, south: 180, west: 270 }[c.wall] || 0) - (c.aim || 0);
      const half = ((c.fov ?? 78) / 2) * (Math.PI / 180);
      const reach = 1.25;
      const wx = Math.sin(half) * reach;
      const wz = Math.cos(half) * reach;
      kids.push(sv('g', {
        class: `p-cam${isSel('camera', i) ? ' sel' : ''}${isLinked(c) ? ' linked' : ''}`, 'data-kind': 'camera', 'data-index': i,
        transform: `translate(${c.pos[0]} ${c.pos[1]}) rotate(${rot})`,
      }, big ? sv('circle', { r: 0.55, cy: 0.2, class: 'hit' }) : null,
        sv('path', { d: `M0 0.12L${-wx} ${0.12 + wz}A${reach} ${reach} 0 0 0 ${wx} ${0.12 + wz}Z`, class: 'wedge' }),
        sv('rect', { x: -0.13, y: 0.02, width: 0.26, height: 0.2, rx: 0.06 }),
        sv('circle', { cx: 0, cy: 0.22, r: 0.05, class: 'lens' })));
    });

    // Una tele desde arriba: su mueble (o un panel fino en la pared) y el borde delantero de la pantalla.
    doc.tvs.forEach((v, i) => {
      if (!here('tv', v)) return;
      const w = v.wall ? (v.width || 1.22) : (v.width || 1.22) / 0.84;
      const d = v.wall ? 0.12 : 0.4;
      kids.push(sv('g', {
        class: `p-tv${v.wall ? ' wall' : ''}${isSel('tv', i) ? ' sel' : ''}${isLinked(v) ? ' linked' : ''}`, 'data-kind': 'tv', 'data-index': i,
        transform: `translate(${v.pos[0]} ${v.pos[1]}) rotate(${-(v.rot || 0)})`,
      }, big ? sv('rect', { x: -w / 2 - 0.15, y: -0.45, width: w + 0.3, height: 0.9, class: 'hit' }) : null,
        sv('rect', { x: -w / 2, y: -d / 2, width: w, height: d, rx: 0.05, class: 'body' }),
        sv('path', { d: `M${-(v.width || 1.22) / 2} ${d / 2 - 0.03}H${(v.width || 1.22) / 2}`, class: 'screen' })));
    });

    // Un robot aspirador: su base (un cuadrado) con el robot delante de ella.
    doc.vacuums.forEach((v, i) => {
      if (!here('vacuum', v)) return;
      kids.push(sv('g', {
        class: `p-vac${isSel('vacuum', i) ? ' sel' : ''}${isLinked(v) ? ' linked' : ''}`, 'data-kind': 'vacuum', 'data-index': i,
        transform: `translate(${v.pos[0]} ${v.pos[1]})`,
      }, big ? sv('circle', { r: 0.55, class: 'hit' }) : null,
        sv('circle', { r: 0.24, class: 'body' }), sv('circle', { cy: -0.07, r: 0.07, class: 'turret' })));
    });

    doc.lights.forEach((l, i) => {
      if (!here('light', l)) return;
      const g = sv('g', {
        class: `p-light ${l.tree ? 'tree' : l.garland ? 'garland' : l.outlet ? 'outlet' : l.type}${isSel('light', i) ? ' sel' : ''}${isLinked(l) ? ' linked' : ''}`, 'data-kind': 'light', 'data-index': i,
        transform: `translate(${l.pos[0]} ${l.pos[1]}) rotate(${-(l.rot || 0)})`,
      });
      if (big) g.append(sv('circle', { r: 0.58, class: 'hit' }));
      if (l.tree) {
        // Un árbol desde arriba: su copa redonda, una estrella de ramas y la sombra de su altura.
        const r = Math.max(0.2, (l.tree.width ?? (l.tree.height ?? 1.8) * 0.6) / 2);
        const spokes = Array.from({ length: 8 }, (_, k) => { const a = (k * Math.PI) / 4; return `M0 0L${(Math.cos(a) * r * 0.85).toFixed(3)} ${(Math.sin(a) * r * 0.85).toFixed(3)}`; }).join('');
        g.append(sv('circle', { r, class: 'crown' }), sv('path', { d: spokes, class: 'branches' }), sv('circle', { r: 0.07, class: 'star' }));
      } else if (l.garland) {
        // A lo largo de la pared de la que cuelga: puntos en una línea, girados para correr a lo largo de esa pared.
        const room = doc.rooms.find((r) => r.id === l.room);
        let along = true;
        if (room) {
          const [x, z, w, d] = room.rect;
          const dx = Math.min(l.pos[0] - x, x + w - l.pos[0]);
          const dz = Math.min(l.pos[1] - z, z + d - l.pos[1]);
          along = dz <= dx;
        }
        const len = l.length || 2.4;
        const dots = [];
        for (let k = 0; k <= Math.round(len / 0.25); k++) dots.push(sv('circle', { cx: -len / 2 + k * 0.25, cy: 0, r: 0.05, class: 'bulb' }));
        const line = sv('g', { transform: along ? '' : 'rotate(90)' }, sv('rect', { x: -len / 2, y: -0.06, width: len, height: 0.12, rx: 0.06, class: 'wire' }), ...dots);
        g.setAttribute('transform', `translate(${l.pos[0]} ${l.pos[1]})`);
        g.append(line);
      } else if (l.outlet) {
        g.append(sv('circle', { r: 0.34, class: 'halo' }), sv('rect', { x: -0.17, y: -0.17, width: 0.34, height: 0.34, rx: 0.07 }),
          sv('circle', { cx: -0.065, cy: 0, r: 0.035, class: 'pin' }), sv('circle', { cx: 0.065, cy: 0, r: 0.035, class: 'pin' }));
      } else if (l.type === 'strip') {
        const len = l.length || 1;
        g.append(sv('rect', { x: -len / 2, y: -0.07, width: len, height: 0.14, rx: 0.07 }));
      } else {
        g.append(sv('circle', { r: 0.34, class: 'halo' }), sv('circle', { r: l.type === 'table' ? 0.13 : 0.19 }));
      }
      kids.push(g);
    });

    // Tiradores de lo seleccionado, dimensionados en píxeles de pantalla para que sigan fáciles de agarrar a cualquier zoom.
    const r = pixels(big ? 9 : 5.5);
    const reach = pixels(big ? 22 : 9);
    const room = sel.kind === 'room' && doc.rooms[sel.index];
    if (room && here('room', room)) {
      const [x, z, w, d] = room.rect;
      for (const [name, [fx, fz]] of Object.entries(HANDLES)) {
        const cx = x + w * fx;
        const cz = z + d * fz;
        const attrs = { 'data-kind': 'resize', 'data-index': sel.index, 'data-handle': name };
        kids.push(sv('circle', { cx, cy: cz, r: reach, class: `hit grab ${name}`, ...attrs }),
          sv('circle', { cx, cy: cz, r: name.length === 2 ? r : r * 0.8, class: `p-handle ${name}`, ...attrs }));
      }
    }
    const open = sel.kind === 'opening' && doc.openings[sel.index];
    if (open && here('opening', open)) {
      const alongX = open.from[1] === open.to[1];
      for (const end of ['from', 'to']) {
        const [cx, cz] = open[end];
        const attrs = { 'data-kind': 'oend', 'data-index': sel.index, 'data-handle': end };
        kids.push(sv('circle', { cx, cy: cz, r: reach, class: `hit grab ${alongX ? 'e' : 's'}`, ...attrs }),
          sv('circle', { cx, cy: cz, r: r * 0.85, class: `p-handle ${alongX ? 'e' : 's'}`, ...attrs }));
      }
    }

    // Líneas a las que se ha ajustado algo que se arrastra.
    for (const g of drag?.guides || []) {
      kids.push(g.axis === 'x'
        ? sv('line', { x1: g.c, x2: g.c, y1: -500, y2: 500, class: 'p-guide' })
        : sv('line', { x1: -500, x2: 500, y1: g.c, y2: g.c, class: 'p-guide' }));
    }
    plan.replaceChildren(...kids);
  }

  function planPoint(ev) {
    const pt = plan.createSVGPoint();
    pt.x = ev.clientX;
    pt.y = ev.clientY;
    const p = pt.matrixTransform(plan.getScreenCTM().inverse());
    return [p.x, p.y];
  }

  // Pone un aire (o una cámara) en la pared más cercana de la habitación bajo (o más cercana a) el puntero,
  // a `margin` metros de las esquinas.
  function snapAC(ac, [x, z], margin = 0.6) {
    const room = roomAt([x, z]) || doc.rooms.find((r) => r.id === ac.room);
    if (!room) return;
    const [rx, rz, rw, rd] = room.rect;
    const options = [
      ['north', Math.abs(z - rz)], ['south', Math.abs(z - (rz + rd))],
      ['west', Math.abs(x - rx)], ['east', Math.abs(x - (rx + rw))],
    ].sort((p, q) => p[1] - q[1]);
    const wall = options[0][0];
    ac.room = room.id;
    ac.wall = wall;
    const cx = fix(clamp(round(x), rx + margin, rx + rw - margin));
    const cz = fix(clamp(round(z), rz + margin, rz + rd - margin));
    ac.pos = wall === 'north' ? [cx, rz] : wall === 'south' ? [cx, fix(rz + rd)] : wall === 'west' ? [rx, cz] : [fix(rx + rw), cz];
  }

  // Cada borde de habitación de esta planta: una pared que corre a lo largo de `axis` en `c`, de `a` a `b`.
  function walls() {
    const out = [];
    for (const r of levelRooms()) {
      const [x, z, w, d] = r.rect;
      out.push({ axis: 'x', c: z, a: x, b: x + w }, { axis: 'x', c: z + d, a: x, b: x + w },
        { axis: 'z', c: x, a: z, b: z + d }, { axis: 'z', c: x + w, a: z, b: z + d });
    }
    return out;
  }

  // Pone una puerta o ventana de longitud `len` en la pared más cercana al punto, centrada ahí.
  function placeOpening(o, [px, pz], len) {
    let best = null;
    for (const wall of walls()) {
      if (wall.b - wall.a < len - 1e-6) continue;
      const along = wall.axis === 'x' ? px : pz;
      const across = wall.axis === 'x' ? pz : px;
      const t = clamp(along, wall.a + len / 2, wall.b - len / 2);
      const dist = Math.hypot(along - t, across - wall.c);
      if (!best || dist < best.dist) best = { wall, t, dist };
    }
    if (!best) return;
    const { wall } = best;
    const t = clamp(round(best.t), wall.a + len / 2, wall.b - len / 2);
    const [a, b] = [fix(t - len / 2), fix(t + len / 2)];
    const c = fix(wall.c);
    if (wall.axis === 'x') { o.from = [a, c]; o.to = [b, c]; } else { o.from = [c, a]; o.to = [c, b]; }
  }

  // Los bordes de habitación (en esta planta, y la de bajo ella) a los que un borde en movimiento puede ajustarse.
  function edgeLines(skip) {
    const xs = [];
    const zs = [];
    const rooms = [...levelRooms(), ...(below() ? levelRooms(below().id) : [])];
    for (const r of rooms) {
      if (r === skip) continue;
      xs.push(r.rect[0], r.rect[0] + r.rect[2]);
      zs.push(r.rect[1], r.rect[1] + r.rect[3]);
    }
    return { xs, zs };
  }

  // La línea más cercana a cualquiera de `values` al alcance: cuánto moverse para sentarse en ella, y dónde está.
  function snapTo(values, lines) {
    let best = null;
    const reach = pixels(9);
    for (const v of values) for (const c of lines) {
      const d = c - v;
      if (Math.abs(d) <= reach && (!best || Math.abs(d) < Math.abs(best.d))) best = { d, c };
    }
    return best;
  }

  let drag = null;
  let pan = null; // arrastrando el propio plano (Mac)
  plan.addEventListener('pointerdown', (ev) => {
    if (isPhone) return;
    plan.focus({ preventScroll: true });
    const el = ev.target.closest('[data-kind]');
    const kind = el?.dataset.kind;
    plan.setPointerCapture(ev.pointerId);
    // El plano vacío, el botón central o la barra espaciadora pulsada: el plano se mueve.
    if (!kind || kind === 'none' || ev.button === 1 || spaceHeld) {
      pan = { x: ev.clientX, y: ev.clientY, v0: box(), moved: false, empty: !kind || kind === 'none' };
      plan.classList.add('panning');
      return;
    }
    startDrag(kind, Number(el.dataset.index), ev, el.dataset.handle);
  });

  // Recoge un elemento (o un tirador de uno) bajo el puntero.
  function startDrag(kind, index, ev, handle) {
    const start = planPoint(ev);
    if (kind === 'resize') {
      drag = {
        kind, index, start, handle, rect: [...doc.rooms[index].rect],
        polygon: Array.isArray(doc.rooms[index].polygon)
          ? doc.rooms[index].polygon.map((pt) => [...pt]) : null,
      };
      return;
    }
    if (kind === 'oend') {
      const o = doc.openings[index];
      drag = { kind, index, start, handle, from: [...o.from], to: [...o.to] };
      return;
    }
    if (!isSel(kind, index)) select({ kind, index });
    const item = doc[KEYS[kind]][index];
    drag = { kind, index, start, moved: false };
    if (kind === 'room') {
      const [x, z, w, d] = item.rect;
      const inside = ([px, pz]) => px >= x - 1e-6 && px <= x + w + 1e-6 && pz >= z - 1e-6 && pz <= z + d + 1e-6;
      drag.rect = [...item.rect];
      drag.polygon = Array.isArray(item.polygon) ? item.polygon.map((pt) => [...pt]) : null;
      // Todo lo que está en la habitación viaja con ella.
      drag.riders = [
        ...doc.lights.filter((l) => l.room === item.id).map((o) => ({ o, pos: [...o.pos] })),
        ...doc.acs.filter((a) => a.room === item.id).map((o) => ({ o, pos: [...o.pos] })),
        ...doc.boilers.filter((b) => b.room === item.id).map((o) => ({ o, pos: [...o.pos] })),
        ...doc.cameras.filter((c) => c.room === item.id).map((o) => ({ o, pos: [...o.pos] })),
        ...doc.vacuums.filter((v) => v.room === item.id).map((o) => ({ o, pos: [...o.pos] })),
        ...doc.tvs.filter((v) => v.room === item.id).map((o) => ({ o, pos: [...o.pos] })),
        ...doc.furniture.filter((f) => Array.isArray(f.pos) && here('furniture', f) && inside(f.pos)).map((o) => ({ o, pos: [...o.pos] })),
      ];
      drag.openings = doc.openings.filter((o) => here('opening', o) && inside(o.from) && inside(o.to)).map((o) => ({ o, from: [...o.from], to: [...o.to] }));
      drag.lines = edgeLines(item);
    } else if (kind === 'opening') {
      drag.from = [...item.from];
      drag.to = [...item.to];
    } else {
      drag.pos = [...item.pos];
    }
  }

  plan.addEventListener('pointermove', (ev) => {
    if (isPhone) return;
    if (pan) {
      const dx = ev.clientX - pan.x;
      const dy = ev.clientY - pan.y;
      if (!pan.moved && Math.hypot(dx, dy) < 4) return;
      pan.moved = true;
      const rect = plan.getBoundingClientRect();
      view = { ...pan.v0, x: pan.v0.x - dx * pan.v0.w / rect.width, y: pan.v0.y - dy * pan.v0.h / rect.height };
      applyView();
      return;
    }
    moveDrag(ev);
  });

  function moveDrag(ev) {
    if (!drag) return;
    const [px, pz] = planPoint(ev);
    const dx = round(px - drag.start[0]);
    const dz = round(pz - drag.start[1]);
    if (!drag.moved && !dx && !dz) return;
    if (!drag.moved) { drag.moved = true; snapshot(); haptic('tick'); }
    const free = ev.altKey; // ⌥ pulsado: sin ajuste a otras habitaciones
    drag.guides = [];

    if (drag.kind === 'resize') {
      const item = doc.rooms[drag.index];
      const [x, z, w, d] = drag.rect;
      const lines = edgeLines(item);
      let [x0, z0, x1, z1] = [x, z, x + w, z + d];
      const hd = drag.handle;
      const edge = (v, list, axis) => {
        const s = !free && snapTo([v], list);
        if (s) { drag.guides.push({ axis, c: s.c }); return s.c; }
        return round(v);
      };
      if (hd.includes('w')) x0 = Math.min(edge(x + px - drag.start[0], lines.xs, 'x'), x1 - MIN_ROOM);
      if (hd.includes('e')) x1 = Math.max(edge(x + w + px - drag.start[0], lines.xs, 'x'), x0 + MIN_ROOM);
      if (hd.includes('n')) z0 = Math.min(edge(z + pz - drag.start[1], lines.zs, 'z'), z1 - MIN_ROOM);
      if (hd.includes('s')) z1 = Math.max(edge(z + d + pz - drag.start[1], lines.zs, 'z'), z0 + MIN_ROOM);
      item.rect = [fix(x0), fix(z0), fix(x1 - x0), fix(z1 - z0)];
      if (drag.polygon) {
        // El contorno se escala con su caja: la forma se conserva.
        item.polygon = drag.polygon.map(([px, pz]) => [
          fix(x0 + ((px - x) / w) * (x1 - x0)),
          fix(z0 + ((pz - z) / d) * (z1 - z0)),
        ]);
      }
    } else if (drag.kind === 'oend') {
      const o = doc.openings[drag.index];
      const alongX = drag.from[1] === drag.to[1];
      const k = alongX ? 0 : 1;
      const other = drag.handle === 'from' ? drag.to : drag.from;
      const moved = round(drag[drag.handle][k] + (k ? pz - drag.start[1] : px - drag.start[0]));
      const sign = Math.sign(drag[drag.handle][k] - other[k]) || 1;
      const end = [...drag[drag.handle]];
      end[k] = fix(sign > 0 ? Math.max(moved, other[k] + 0.4) : Math.min(moved, other[k] - 0.4));
      o[drag.handle] = end;
    } else if (drag.kind === 'room') {
      const item = doc.rooms[drag.index];
      let mx = round(px - drag.start[0]);
      let mz = round(pz - drag.start[1]);
      const [x, z, w, d] = drag.rect;
      if (!free) {
        const sx = snapTo([x + mx, x + w + mx], drag.lines.xs);
        const sz = snapTo([z + mz, z + d + mz], drag.lines.zs);
        if (sx) { mx = fix(mx + sx.d); drag.guides.push({ axis: 'x', c: sx.c }); }
        if (sz) { mz = fix(mz + sz.d); drag.guides.push({ axis: 'z', c: sz.c }); }
      }
      item.rect[0] = fix(x + mx);
      item.rect[1] = fix(z + mz);
      if (drag.polygon) item.polygon = drag.polygon.map(([px, pz]) => [fix(px + mx), fix(pz + mz)]);
      for (const r of drag.riders) r.o.pos = [fix(r.pos[0] + mx), fix(r.pos[1] + mz)];
      for (const r of drag.openings) {
        r.o.from = [fix(r.from[0] + mx), fix(r.from[1] + mz)];
        r.o.to = [fix(r.to[0] + mx), fix(r.to[1] + mz)];
      }
    } else if (drag.kind === 'opening') {
      const item = doc.openings[drag.index];
      const len = Math.hypot(drag.to[0] - drag.from[0], drag.to[1] - drag.from[1]);
      const mid = [(drag.from[0] + drag.to[0]) / 2 + px - drag.start[0], (drag.from[1] + drag.to[1]) / 2 + pz - drag.start[1]];
      if (free) {
        item.from = [fix(drag.from[0] + dx), fix(drag.from[1] + dz)];
        item.to = [fix(drag.to[0] + dx), fix(drag.to[1] + dz)];
      } else placeOpening(item, mid, len); // las puertas y ventanas se deslizan a lo largo de las paredes, y saltan a la más cercana
    } else if (drag.kind === 'ac') {
      snapAC(doc.acs[drag.index], [px, pz]);
    } else if (drag.kind === 'boiler') {
      snapAC(doc.boilers[drag.index], [px, pz], 0.35);
    } else if (drag.kind === 'camera') {
      snapAC(doc.cameras[drag.index], [px, pz], 0.3);
    } else {
      const item = doc[KEYS[drag.kind]][drag.index];
      item.pos = [fix(drag.pos[0] + dx), fix(drag.pos[1] + dz)];
      if (drag.kind === 'light' || drag.kind === 'vacuum' || drag.kind === 'tv') {
        const room = roomAt(item.pos);
        if (room) item.room = room.id;
      }
    }
    touch();
  }

  const endDrag = () => {
    const guides = drag?.guides?.length;
    drag = null;
    lastSnapshotKey = null;
    if (guides) renderPlan();
  };
  const endPointer = (ev) => {
    if (isPhone) return;
    if (pan) {
      if (!pan.moved && pan.empty && ev.type === 'pointerup') select({ kind: 'home' });
      pan = null;
      plan.classList.remove('panning');
    }
    endDrag();
  };
  plan.addEventListener('pointerup', endPointer);
  plan.addEventListener('pointercancel', endPointer);

  // Dos dedos en un trackpad desplazan el plano; un pellizco (o ⌘ / Ctrl y la rueda) amplía.
  plan.addEventListener('wheel', (ev) => {
    ev.preventDefault();
    if (ev.ctrlKey || ev.metaKey) {
      zoomAt(Math.exp(-ev.deltaY * (ev.deltaMode === 1 ? 0.05 : 0.0075)), ev.clientX, ev.clientY);
      return;
    }
    const rect = plan.getBoundingClientRect();
    const v = box();
    const k = ev.deltaMode === 1 ? 16 : 1;
    view = { ...v, x: v.x + ev.deltaX * k * v.w / rect.width, y: v.y + ev.deltaY * k * v.h / rect.height };
    applyView();
  }, { passive: false });
  let spaceHeld = false;
  window.addEventListener('keyup', (ev) => { if (ev.code === 'Space') { spaceHeld = false; plan.classList.remove('can-pan'); } });

  /* ---------- inspector ---------- */

  // Una entrada etiquetada ligada a un getter/setter; las ediciones redibujan todo menos el propio formulario.
  function bind(label, input, { get, set, parse = (v) => v, event = 'input' }) {
    const v = get();
    if (input.type === 'checkbox') input.checked = Boolean(v);
    else input.value = v ?? '';
    input.addEventListener(event, () => {
      const raw = input.type === 'checkbox' ? input.checked : input.value;
      const next = parse(raw);
      if (next === undefined) return;
      snapshot(label + sel.kind + sel.index);
      set(next);
      // Los selectores y casillas pueden cambiar qué campos existen; escribir debe mantener su foco.
      touch({ inspector: event === 'change' });
    });
    return h('label.field', h('span', label), input);
  }

  const number = (step = 0.05) => h('input', { type: 'number', step, inputmode: 'decimal' });
  const parseNum = (v) => (v === '' || Number.isNaN(Number(v)) ? undefined : Number(v));
  const text = () => h('input', { type: 'text', spellcheck: 'false' });
  const choice = (options) => h('select', options.map((o) => (Array.isArray(o) ? h('option', { value: o[0] }, o[1]) : h('option', { value: o }, o))));

  const prop = (obj, key, fallback) => ({ get: () => obj[key] ?? fallback, set: (v) => { obj[key] = v; } });
  const at = (obj, key, i) => ({ get: () => obj[key][i], set: (v) => { obj[key][i] = v; } });
  const optional = (obj, key) => ({
    get: () => obj[key] ?? '',
    set: (v) => { if (v === '' || v == null) delete obj[key]; else obj[key] = v; },
  });
  const optNum = (v) => (v === '' ? '' : Number.isNaN(Number(v)) ? undefined : Number(v));

  const row = (...fields) => h('div.fields', fields);
  const section = (title, ...nodes) => h('section.block', h('h3', title), nodes);
  // Un botón que pregunta una vez más antes de hacer algo grande.
  function confirmButton(label, run) {
    const b = h('button.btn.wide.danger', {
      onclick: () => {
        if (b.dataset.armed) { run(); return; }
        b.dataset.armed = '1';
        b.textContent = t('Tap again to remove');
        haptic('medium');
        setTimeout(() => { delete b.dataset.armed; b.textContent = label; }, 3000);
      },
    }, label);
    return b;
  }

  // Vincular a un dispositivo real: links.deviceSection / links.sensorSection (connections.js).
  const linkHooks = { snapshot: () => snapshot(), changed: (note) => { touch(); if (note) toast(note); } };

  function renderInspector() {
    const kind = sel.kind;
    const item = sel.index != null ? doc[KEYS[kind]]?.[sel.index] : null;
    const nodes = [];
    const head = (title, sub) => nodes.push(isPhone
      ? h('div.insp-head', h('div.insp-titles', h('h2', title), sub ? h('span', sub) : null), phone.headActions())
      : h('div.insp-head', h('h2', title), sub ? h('span', sub) : null));

    if (kind === 'home') {
      head(t('Home'), t('Global settings of this plan'));
      doc.camera ||= { azimuth: 34, elevation: 47 };
      if (isPhone) nodes.push(section(t('Real devices'), links.sidebarRow(false, () => select({ kind: 'connections' }))));
      // Dónde está la vivienda en su edificio (opcional): con una planta alta el entorno 3D
      // baja la fachada hasta la calle en vez de apoyar la vivienda en un suelo genérico.
      const buildingField = (key) => ({
        get: () => doc.building?.[key] ?? '',
        set: (v) => {
          doc.building = { ...(doc.building || {}) };
          if (v === '' || v == null) delete doc.building[key]; else doc.building[key] = v;
          if (!Object.keys(doc.building).length) delete doc.building;
        },
      });
      nodes.push(section(t('Building'),
        row(bind(t('Wall height, m'), number(0.1), { ...prop(doc, 'wallHeight', 2.6), parse: parseNum }),
          bind(t('Inner walls shown, m'), number(0.05), { ...prop(doc, 'interiorWallHeight', 1.25), parse: parseNum })),
        row(bind(t('Dwelling floor (0 = ground)'), number(1), { ...buildingField('floor'), parse: optNum }),
          bind(t('Building floors'), number(1), { ...buildingField('floors'), parse: optNum })),
        row(bind(t('Building height, m'), number(0.1), { ...buildingField('height'), parse: optNum }),
          bind(t('Floor height, m'), number(0.1), { ...buildingField('floorHeight'), parse: optNum })),
        h('p.note', t('Optional. On an upper floor the 3D view drops the building facade to the street instead of resting the home on generic ground.')),
        bind(t('Outdoor temperature, °C'), number(1), { ...prop(doc, 'outdoorTemp', 27), parse: parseNum })),
      section(t('Default camera'),
        row(bind(t('Azimuth, °'), number(1), { ...prop(doc.camera, 'azimuth', 34), parse: parseNum }),
          bind(t('Elevation, °'), number(1), { ...prop(doc.camera, 'elevation', 47), parse: parseNum })),
        h('p.note', t('Walls facing the camera are cut away, so the azimuth decides which side of the home is open.'))),
      isPhone ? null : section(t('Shortcuts'),
        h('dl.keys',
          h('dt', t('Scroll · ⌘ scroll or pinch')), h('dd', t('Move around · zoom')),
          h('dt', t('Drag the empty plan · Space-drag')), h('dd', t('Move around')),
          h('dt', '⌘D · R · ⇧R'), h('dd', t('Duplicate · turn 90° · turn 15°')),
          h('dt', t('Arrows · ⇧ arrows')), h('dd', t('Nudge 5 cm · 50 cm')),
          h('dt', t('⌥ while dragging')), h('dd', t('No snapping')),
          h('dt', t('Page Up · Page Down')), h('dd', t('Floor above · below')),
          h('dt', '⌘0 · Esc · ⌫'), h('dd', t('Whole floor · deselect · remove')))),
      section(t('How it works'),
        h('p.note', isPhone
          ? t('Tap anything on the plan, or find it under Items, to edit it. “Save” keeps the plan on this iPhone and sends it to your paired computer. Coordinates are metres: x grows to the right (east), z grows downwards (south).')
          : t('Pick anything on the plan or in the list to edit it. “Save & apply” writes the plan to disk and reloads the menu bar panel. Coordinates are metres: x grows to the right (east), z grows downwards (south).'))));
    } else if (kind === 'level') {
      const l = levelList().find((x) => x.id === sel.id) || levelList().find((x) => x.id === level);
      const list = levelList();
      const i = list.indexOf(l);
      const rooms = levelRooms(l.id);
      const under = below(l.id);
      head(l.name, `${tn(rooms.length, '{n} room', '{n} rooms')} · ${t('floor {n} of {total}', { n: i + 1, total: list.length })}`);
      const own = Array.isArray(doc.levels) ? doc.levels.find((x) => x.id === l.id) : null;
      // Una casa sin "levels" los recibe en cuanto su única planta se nombra o recibe una altura.
      const editable = () => {
        if (!Array.isArray(doc.levels) || !doc.levels.length) {
          doc.levels = [{ id: 'ground', name: l.name }];
          level = 'ground';
          sel = { kind: 'level', id: 'ground' };
        }
        return doc.levels.find((x) => x.id === sel.id);
      };
      nodes.push(section(t('Floor'),
        bind(t('Name'), text(), { get: () => l.name, set: (v) => { editable().name = v; } }),
        bind(t('Ceiling height, m'), number(0.1), {
          get: () => own?.wallHeight ?? '',
          set: (v) => { const x = editable(); if (v === '') delete x.wallHeight; else x.wallHeight = v; },
          parse: optNum,
        }),
        h('p.note', t('Empty: the home’s wall height ({height} m). Floors stack in this order; the 3D view shows one floor at a time, with the floors under it.', { height: formatNumber(doc.wallHeight ?? 2.6) }))),
      section(t('Arrange'),
        h('div.fields',
          h('button.btn', { disabled: i === list.length - 1, onclick: () => moveLevel(l.id, 1) }, icon('stairs', 14, 2.2), t('Move up')),
          h('button.btn', { disabled: i === 0, onclick: () => moveLevel(l.id, -1) }, icon('down', 14, 2.2), t('Move down'))),
        h('div.fields',
          h('button.btn', { onclick: () => addLevel('above') }, icon('plus', 14, 2.2), t('Floor above')),
          i === 0 ? h('button.btn', { onclick: () => addLevel('below') }, icon('plus', 14, 2.2), t('Basement')) : null),
        under && !rooms.length ? h('button.btn.primary.wide', { onclick: () => copyRoomsFromBelow(l.id) }, icon('copy', 14, 2.2), t('Copy the rooms of {floor}', { floor: under.name })) : null,
        under ? h('p.note', t('{floor} shows faintly under this floor, with its stairs, so walls and stairs line up.', { floor: under.name })) : null),
      list.length > 1 ? section(t('Remove'),
        confirmButton(t('Remove {name}', { name: l.name }), () => removeLevel(l.id)),
        h('p.note', tn(rooms.length, 'Takes its {n} room with its lamps, ACs, furniture, doors and windows.', 'Takes its {n} rooms with their lamps, ACs, furniture, doors and windows.'))) : null);
    } else if (kind === 'connections') {
      head(t('Connections'), t('Where your real lamps and air conditioners live'));
      if (isPhone) nodes.push(h('button.back-link', { onclick: () => select({ kind: 'home' }) }, icon('back', 14, 2.2), t('Home')));
      nodes.push(...links.overview());
    } else if (kind === 'service') {
      nodes.push(h('button.back-link', { onclick: () => { links.stopPairing(); select({ kind: 'connections' }); } }, icon('back', 14, 2.2), t('Connections')));
      nodes.push(h('div.insp-head.svc-head', links.tile(sel.service, 40),
        h('div', h('h2', links.title(sel.service)), h('span', links.blurb(sel.service)))));
      nodes.push(...[links.detail(sel.service, tuyaPanel)].flat());
    } else if (!item) {
      head(t('Nothing selected'));
      if (isPhone) nodes.push(h('p.note', t('Tap a room, a lamp or anything else on the plan.')));
    } else if (kind === 'room') {
      head(item.name || item.id, t('id: {id}', { id: item.id }));
      const list = levelList();
      nodes.push(section(t('Room'),
        bind(t('Name'), text(), prop(item, 'name', '')),
        row(bind(t('Flooring'), choice(labelled(FLOOR_KINDS, FLOOR_LABEL)), { ...prop(item, 'floor', 'oak'), event: 'change' }),
          list.length > 1 ? bind(t('On floor'), choice(list.map((l) => [l.id, l.name])), {
            get: () => item.level ?? firstLevel(), set: (v) => moveRoomToLevel(sel.index, v), event: 'change',
          }) : null),
        h('div.fields',
          h('button.btn', { onclick: () => splitRoom(sel.index) }, icon('split', 14, 2.2), t('Split in two')),
          h('button.btn', { onclick: duplicate }, icon('duplicate', 14, 2.2), t('Duplicate')))),
      section(t('Position & size, m'),
        row(bind('X', number(0.1), { ...at(item, 'rect', 0), parse: parseNum }), bind('Z', number(0.1), { ...at(item, 'rect', 1), parse: parseNum })),
        row(bind(t('Width'), number(0.1), { ...at(item, 'rect', 2), parse: parseNum }), bind(t('Depth'), number(0.1), { ...at(item, 'rect', 3), parse: parseNum })),
        h('p.note', isPhone ? t('Drag the dots on its corners and sides to resize it. Rooms that share an edge get an interior wall there; add a door or an “open” gap to connect them.')
          : t('Drag the dots on its corners and sides to resize it; edges snap to other rooms (hold ⌥ not to). Rooms that share an edge get an interior wall there; add a door or an “open” gap to connect them.'))));
    } else if (kind === 'light') {
      head(item.name || item.id, t('id: {id}', { id: item.id }));
      item.capabilities ||= [];
      const cap = (name) => ({
        get: () => item.capabilities.includes(name),
        set: (on) => { item.capabilities = item.capabilities.filter((c) => c !== name); if (on) item.capabilities.push(name); },
      });
      // Una lámpara o un enchufe: el mismo dispositivo para el panel, mostrado como uno u otro.
      // Una lámpara, un enchufe, un árbol de Navidad o una guirnalda: el mismo dispositivo para el panel, mostrado como
      // uno u otro. El tipo de lámpara se mantiene para las apps antiguas, que muestran un árbol como lámpara de pie.
      const look = {
        get: () => (item.tree ? 'tree' : item.garland ? 'garland' : item.outlet ? 'outlet' : 'lamp'),
        set: (v) => {
          if (v !== 'tree') delete item.tree;
          if (v !== 'garland') delete item.garland;
          if (v === 'outlet') item.outlet = true; else delete item.outlet;
          if (v === 'tree' && !item.tree) { item.tree = { style: 'classic', height: 1.8, lights: 'multi', effect: 'twinkle' }; item.type = 'floor'; }
          if (v === 'garland' && !item.garland) { item.garland = { style: 'swag', lights: 'warm', effect: 'steady' }; item.type = 'strip'; item.length ??= 2.4; }
        },
      };
      const showAs = bind(t('Shown as'), choice([['lamp', t('Lamp')], ['outlet', t('Outlet')], ['tree', t('Christmas tree')], ['garland', t('Garland')]]), { ...look, event: 'change' });
      // Un campo de los ajustes propios del árbol o la guirnalda (`obj` es item.tree o item.garland).
      const sub = (obj, key, fallback) => ({ get: () => obj[key] ?? fallback, set: (v) => { obj[key] = v; } });
      const optSub = (obj, key) => ({ get: () => obj[key] ?? '', set: (v) => { if (v === '' || v == null) delete obj[key]; else obj[key] = v; } });
      if (item.tree) {
        const tr = item.tree;
        nodes.push(section(t('Christmas tree'),
          bind(t('Name'), text(), prop(item, 'name', '')),
          row(bind(t('Room'), choice(doc.rooms.map((r) => [r.id, r.name || r.id])), { ...prop(item, 'room'), event: 'change' }), showAs)),
        section(t('Look'),
          row(bind(t('Style'), choice(labelled(TREE_STYLES, TREE_STYLE_LABEL)), { ...sub(tr, 'style', 'classic'), event: 'change' }),
            tr.style === 'spiral' ? null : bind(t('Needles'), choice(labelled(TREE_COLORS, TREE_COLOR_LABEL)), { ...sub(tr, 'color', 'green'), event: 'change' })),
          row(bind(t('Height, m'), number(0.1), { ...sub(tr, 'height', 1.8), parse: parseNum }),
            bind(t('Width, m (auto if empty)'), number(0.1), { ...optSub(tr, 'width'), parse: optNum })),
          row(tr.style === 'spiral' ? null : bind(t('Baubles'), choice(labelled(TREE_ORNAMENTS, ORNAMENT_LABEL)), { ...sub(tr, 'ornaments', 'classic'), event: 'change' }),
            bind(t('On top'), choice(labelled(TREE_TOPPERS, TOPPER_LABEL)), { ...sub(tr, 'topper', 'star'), event: 'change' })),
          bind(t('Presents under the tree'), h('input', { type: 'checkbox' }), {
            get: () => tr.gifts !== false, set: (v) => { if (v) delete tr.gifts; else tr.gifts = false; }, event: 'change',
          })),
        section(t('Lights'),
          row(bind(t('Colour'), choice(labelled(FESTIVE_PALETTES, PALETTE_LABEL)), { ...sub(tr, 'lights', 'multi'), event: 'change' }),
            bind(t('Effect'), choice(labelled(FESTIVE_EFFECTS, EFFECT_LABEL)), { ...sub(tr, 'effect', 'twinkle'), event: 'change' })),
          h('p.note', t('What the lights start with. Change them any time in the tree’s card in the panel. Link the tree to the smart plug its lights are plugged into to switch them for real.'))),
        section(t('Position, m'),
          row(bind('X', number(), { ...at(item, 'pos', 0), parse: parseNum }), bind('Z', number(), { ...at(item, 'pos', 1), parse: parseNum })),
          bind(t('Rotation, °'), number(15), { ...prop(item, 'rot', 0), parse: parseNum })),
        links.deviceSection(item, 'light', linkHooks));
      } else if (item.garland) {
        const gl = item.garland;
        nodes.push(section(t('Garland'),
          bind(t('Name'), text(), prop(item, 'name', '')),
          row(bind(t('Room'), choice(doc.rooms.map((r) => [r.id, r.name || r.id])), { ...prop(item, 'room'), event: 'change' }), showAs)),
        section(t('Look'),
          row(bind(t('Style'), choice(labelled(GARLAND_STYLES, GARLAND_STYLE_LABEL)), { ...sub(gl, 'style', 'swag'), event: 'change' }),
            bind(t('Length, m'), number(0.1), { ...prop(item, 'length', 2.4), parse: parseNum })),
          gl.style === 'curtain' ? bind(t('Drop, m (auto if empty)'), number(0.1), { ...optSub(gl, 'drop'), parse: optNum }) : null,
          bind(t('Height (auto if empty)'), number(), { ...optional(item, 'y'), parse: optNum }),
          h('p.note', t('A garland hangs under the ceiling on the wall of its room nearest to where you put it.'))),
        section(t('Lights'),
          row(bind(t('Colour'), choice(labelled(FESTIVE_PALETTES, PALETTE_LABEL)), { ...sub(gl, 'lights', 'warm'), event: 'change' }),
            bind(t('Effect'), choice(labelled(FESTIVE_EFFECTS, EFFECT_LABEL)), { ...sub(gl, 'effect', 'steady'), event: 'change' }))),
        section(t('Position, m'),
          row(bind('X', number(), { ...at(item, 'pos', 0), parse: parseNum }), bind('Z', number(), { ...at(item, 'pos', 1), parse: parseNum }))),
        links.deviceSection(item, 'light', linkHooks));
      } else if (item.outlet) {
        nodes.push(section(t('Outlet'),
          bind(t('Name'), text(), prop(item, 'name', '')),
          row(bind(t('Room'), choice(doc.rooms.map((r) => [r.id, r.name || r.id])), { ...prop(item, 'room'), event: 'change' }), showAs),
          h('p.note', t('An outlet switches on and off. It sits on the wall of its room nearest to where you put it; choose Lamp to show a lamp plugged into it as a lamp.'))),
        section(t('Position, m'),
          row(bind('X', number(), { ...at(item, 'pos', 0), parse: parseNum }), bind('Z', number(), { ...at(item, 'pos', 1), parse: parseNum }))),
        links.deviceSection(item, 'light', linkHooks));
      } else nodes.push(section(t('Light'),
        bind(t('Name'), text(), prop(item, 'name', '')),
        row(bind(t('Room'), choice(doc.rooms.map((r) => [r.id, r.name || r.id])), { ...prop(item, 'room'), event: 'change' }),
          bind(t('Fixture'), choice(labelled(LIGHT_KINDS, LIGHT_LABEL)), { ...prop(item, 'type'), event: 'change' })),
        showAs),
      section(t('Position, m'),
        row(bind('X', number(), { ...at(item, 'pos', 0), parse: parseNum }), bind('Z', number(), { ...at(item, 'pos', 1), parse: parseNum })),
        row(bind(t('Height (auto if empty)'), number(), { ...optional(item, 'y'), parse: optNum }),
          bind(t('Rotation, °'), number(15), { ...prop(item, 'rot', 0), parse: parseNum })),
        item.type === 'strip' ? bind(t('Strip length, m'), number(0.1), { ...prop(item, 'length', 1), parse: parseNum }) : null),
      section(t('What it can do'),
        h('div.checks',
          bind(t('Dimming'), h('input', { type: 'checkbox' }), { ...cap('brightness'), event: 'change' }),
          bind(t('White temperature'), h('input', { type: 'checkbox' }), { ...cap('temp'), event: 'change' }),
          bind(t('Colour'), h('input', { type: 'checkbox' }), { ...cap('color'), event: 'change' })),
        h('p.note', t('Leave all three off for a lamp on a plain smart plug: it is then a simple on/off switch.'))),
      links.deviceSection(item, 'light', linkHooks));
    } else if (kind === 'ac') {
      head(item.name || item.id, t('id: {id}', { id: item.id }));
      nodes.push(section(t('Air conditioner'),
        bind(t('Name'), text(), prop(item, 'name', '')),
        row(bind(t('Room'), choice(doc.rooms.map((r) => [r.id, r.name || r.id])), { ...prop(item, 'room'), event: 'change' }),
          bind(t('Mounted on wall'), choice(labelled(WALLS, WALL_LABEL)), { ...prop(item, 'wall', 'north'), event: 'change' }))),
      section(t('Position, m'),
        row(bind('X', number(), { ...at(item, 'pos', 0), parse: parseNum }), bind('Z', number(), { ...at(item, 'pos', 1), parse: parseNum })),
        row(bind(t('Height'), number(), { ...prop(item, 'y', 2.2), parse: parseNum }),
          bind(t('Min / max °C'), text(), {
            get: () => `${item.min ?? 16}-${item.max ?? 30}`,
            set: ([a, b]) => { item.min = a; item.max = b; },
            parse: (v) => { const m = /^(\d+)\s*-\s*(\d+)$/.exec(v.trim()); return m && +m[1] < +m[2] ? [+m[1], +m[2]] : undefined; },
          })),
        h('p.note', t('Dragging the unit on the plan snaps it to the nearest wall of its room.'))),
      links.deviceSection(item, 'ac', linkHooks),
      links.sensorSection(item, linkHooks));
    } else if (kind === 'boiler') {
      head(item.name || item.id, t('id: {id}', { id: item.id }));
      nodes.push(section(t('Boiler'),
        bind(t('Name'), text(), prop(item, 'name', '')),
        row(bind(t('Room'), choice(doc.rooms.map((r) => [r.id, r.name || r.id])), { ...prop(item, 'room'), event: 'change' }),
          bind(t('Mounted on wall'), choice(labelled(WALLS, WALL_LABEL)), { ...prop(item, 'wall', 'north'), event: 'change' }))),
      section(t('Position, m'),
        row(bind('X', number(), { ...at(item, 'pos', 0), parse: parseNum }), bind('Z', number(), { ...at(item, 'pos', 1), parse: parseNum })),
        row(bind(t('Height'), number(), { ...prop(item, 'y', 1.45), parse: parseNum }),
          bind(t('Min / max °C'), text(), {
            get: () => `${item.min ?? 5}-${item.max ?? 35}`,
            set: ([a, b]) => { item.min = a; item.max = b; },
            parse: (v) => { const m = /^(\d+)\s*-\s*(\d+)$/.exec(v.trim()); return m && +m[1] < +m[2] ? [+m[1], +m[2]] : undefined; },
          })),
        h('p.note', t('Dragging the boiler on the plan snaps it to the nearest wall of its room. Switching it on always asks first.'))),
      links.deviceSection(item, 'boiler', linkHooks));
    } else if (kind === 'camera') {
      head(item.name || item.id, t('id: {id}', { id: item.id }));
      nodes.push(section(t('Camera'),
        bind(t('Name'), text(), prop(item, 'name', '')),
        row(bind(t('Room'), choice(doc.rooms.map((r) => [r.id, r.name || r.id])), { ...prop(item, 'room'), event: 'change' }),
          bind(t('Mounted on wall'), choice(labelled(WALLS, WALL_LABEL)), { ...prop(item, 'wall', 'north'), event: 'change' }))),
      section(t('Position, m'),
        row(bind('X', number(), { ...at(item, 'pos', 0), parse: parseNum }), bind('Z', number(), { ...at(item, 'pos', 1), parse: parseNum })),
        row(bind(t('Height (auto if empty)'), number(), { ...optional(item, 'y'), parse: optNum }),
          bind(t('Angle of view, °'), number(5), { ...prop(item, 'fov', 78), parse: parseNum })),
        row(bind(t('Turn, °'), number(5), { ...prop(item, 'aim', 0), parse: parseNum }),
          bind(t('Tilt down, °'), number(5), { ...prop(item, 'tilt', 28), parse: parseNum })),
        h('p.note', t('Dragging the camera on the plan snaps it to the nearest wall of its room. Turn it left (+) or right (−) to aim it where you want.'))),
      links.cameraSection(item, linkHooks));
    } else if (kind === 'vacuum') {
      head(item.name || item.id, t('id: {id}', { id: item.id }));
      nodes.push(section(t('Robot vacuum'),
        bind(t('Name'), text(), prop(item, 'name', '')),
        bind(t('Dock in room'), choice(doc.rooms.map((r) => [r.id, r.name || r.id])), { ...prop(item, 'room'), event: 'change' }),
        h('p.note', t('Put the dot where its dock stands: it snaps to the nearest wall of its room. It cleans the rooms of its floor and drives through the doors between them.'))),
      section(t('Position, m'),
        row(bind('X', number(), { ...at(item, 'pos', 0), parse: parseNum }), bind('Z', number(), { ...at(item, 'pos', 1), parse: parseNum }))),
      links.deviceSection(item, 'vacuum', linkHooks));
    } else if (kind === 'tv') {
      head(item.name || item.id, t('id: {id}', { id: item.id }));
      nodes.push(section(t('TV'),
        bind(t('Name'), text(), prop(item, 'name', '')),
        bind(t('Room'), choice(doc.rooms.map((r) => [r.id, r.name || r.id])), { ...prop(item, 'room'), event: 'change' }),
        bind(t('Stands'), choice([['stand', t('On a TV cabinet')], ['wall', t('On the wall')]]),
          { get: () => (item.wall ? 'wall' : 'stand'), set: (v) => { if (v === 'wall') item.wall = true; else delete item.wall; }, event: 'change' }),
        row(bind(t('Screen width, m'), number(0.05), { ...prop(item, 'width', 1.22), parse: parseNum }),
          bind(t('Rotation, °'), number(15), { ...prop(item, 'rot', 0), parse: parseNum })),
        h('p.note', t('A 55-inch screen is 1.22 m wide, a 65-inch one 1.43 m. The short line on the plan is its screen; rotation 0° faces south.'))),
      section(t('Position, m'),
        row(bind('X', number(), { ...at(item, 'pos', 0), parse: parseNum }), bind('Z', number(), { ...at(item, 'pos', 1), parse: parseNum })),
        h('div.fields', h('button.btn', { onclick: () => rotate(90) }, icon('rotateCw', 14, 2.2), t('Turn 90°')))),
      links.deviceSection(item, 'tv', linkHooks), links.irKeysSection(item, linkHooks));
    } else if (kind === 'furniture') {
      const stairs = item.type === 'stairs';
      head(label(FURNITURE_LABEL, item.type), stairs ? t('Up to the floor above') : t('Decoration only'));
      if (item.type === 'tv') {
        nodes.push(section(t('A real TV?'),
          h('p.note', t('Make it a TV you can switch on, turn up and change the channel of from the panel: a demo one, or your real TV once it is linked.')),
          h('button.btn.wide.primary', { onclick: () => {
            snapshot();
            const from = doc.furniture.splice(sel.index, 1)[0];
            sel = { kind: 'home' };
            add('tv', { from });
          } }, icon('tv', 14), t('Make it a smart TV'))));
      }
      nodes.push(section(t('Furniture'),
        bind(t('Type'), choice(labelled(FURNITURE_TYPES, FURNITURE_LABEL)), { ...prop(item, 'type'), event: 'change' }),
        row(bind('X', number(), { ...at(item, 'pos', 0), parse: parseNum }), bind('Z', number(), { ...at(item, 'pos', 1), parse: parseNum })),
        row(bind(t('Rotation, °'), number(15), { ...prop(item, 'rot', 0), parse: parseNum }),
          bind(t('Width, m'), number(0.1), { ...optional(item, 'width'), parse: optNum })),
        stairs ? bind(t('Length, m'), number(0.1), { ...optional(item, 'depth'), parse: optNum }) : bind(t('Colour (hex, optional)'), text(), optional(item, 'color')),
        h('div.fields',
          h('button.btn', { onclick: () => rotate(90) }, icon('rotateCw', 14, 2.2), t('Turn 90°')),
          h('button.btn', { onclick: duplicate }, icon('duplicate', 14, 2.2), t('Duplicate'))),
        h('p.note', stairs ? t('Stairs climb in the direction of the arrow and reach the floor above; the floor above shows them faintly, to line its landing up.')
          : t('The short line on the plan marks the front. Rotation 0° faces south (towards the bottom of the plan).'))));
    } else if (kind === 'opening') {
      head(label(OPENING_LABEL, item.type || 'door'), t('A gap or a window in a wall'));
      nodes.push(section(t('Opening'),
        bind(t('Type'), choice(labelled(['door', 'open', 'window'], OPENING_LABEL)), { ...prop(item, 'type', 'door'), event: 'change' }),
        row(bind(t('From X'), number(), { ...at(item, 'from', 0), parse: parseNum }), bind(t('From Z'), number(), { ...at(item, 'from', 1), parse: parseNum })),
        row(bind(t('To X'), number(), { ...at(item, 'to', 0), parse: parseNum }), bind(t('To Z'), number(), { ...at(item, 'to', 1), parse: parseNum })),
        item.type === 'window' ? row(bind(t('Sill, m'), number(), { ...prop(item, 'sill', 0.85), parse: parseNum }),
          bind(t('Head, m'), number(), { ...prop(item, 'head', 2.1), parse: parseNum })) : null,
        h('p.note', `${isPhone
          ? t('Drag it along a wall. To turn it, drag it onto a wall that runs the other way: it snaps to that wall and turns with it. Drag the dots at its ends to make it wider.')
          : t('Drag it along a wall. To turn it, drag it onto a wall that runs the other way: it snaps to that wall and turns with it (hold ⌥ not to snap). Drag the dots at its ends to make it wider.')} ${
          t('Windows only show on the far walls; the walls facing the camera are cut away.')}`)));
    } else if (kind === 'scene') {
      head(item.name || item.id, t('id: {id}', { id: item.id }));
      item.lights ||= {};
      const rule = (id) => ({
        get: () => (item.lights[id]?.on === true ? 'on' : item.lights[id]?.on === false ? 'off' : ''),
        set: (v) => {
          if (v === '') delete item.lights[id];
          else item.lights[id] = { ...(item.lights[id] || {}), on: v === 'on' };
        },
      });
      const tri = () => choice([['', t('Leave as is')], ['on', t('On')], ['off', t('Off')]]);
      nodes.push(section(t('Scene'),
        row(bind(t('Name'), text(), prop(item, 'name', '')), bind(t('Icon'), choice(labelled(SCENE_ICONS, ICON_LABEL)), { ...prop(item, 'icon', 'sun'), event: 'change' })),
        bind(t('On/off button'), h('input', { type: 'checkbox' }), {
          get: () => item.toggle === true,
          set: (v) => { if (v) item.toggle = true; else delete item.toggle; },
          event: 'change',
        }),
        h('p.note', item.toggle
          ? t('A tap turns on the lights set to On; the next tap, while any of them is on, turns them off again.')
          : t('Tick it for a room button: one tap on, the next tap off.'))),
      section(t('Lights'),
        bind(t('All lights (default)'), tri(), { ...rule('*'), event: 'change' }),
        doc.lights.map((l) => bind(`${l.name} · ${roomName(l.room)}`, tri(), { ...rule(l.id), event: 'change' })),
        h('p.note', t('Brightness, temperature and colour per light are kept from the plan file; edit them there for fine control.'))),
      section(t('Air conditioners'),
        bind(t('All ACs'), choice([['', t('Leave as is')], ['off', t('Turn off')], ['on', t('Turn on')]]), {
          get: () => (item.acs?.['*']?.on === true ? 'on' : item.acs?.['*']?.on === false ? 'off' : ''),
          set: (v) => { item.acs ||= {}; if (v === '') delete item.acs['*']; else item.acs['*'] = { on: v === 'on' }; },
          event: 'change',
        })));
    }
    const key = `${sel.kind}:${sel.index ?? sel.service ?? sel.id ?? ''}`;
    const same = key === inspector.dataset.key;
    const top = same ? inspector.scrollTop : 0;
    // Un refresco de la misma pantalla (dispositivos que llegan) mantiene el campo en el que se escribe.
    const fields = () => [...inspector.querySelectorAll('input, select, textarea')];
    const focused = same ? fields().indexOf(document.activeElement) : -1;
    const caret = focused >= 0 ? [document.activeElement.selectionStart, document.activeElement.selectionEnd] : null;
    inspector.dataset.key = key;
    inspector.replaceChildren(...nodes.flat(2).filter(Boolean));
    inspector.scrollTop = top;
    if (focused >= 0) {
      const el = fields()[focused];
      el?.focus();
      try { if (caret?.[0] != null) el.setSelectionRange(caret[0], caret[1]); } catch { /* no es un campo de texto */ }
    }
  }

  /* ---------- Smart Life ---------- */

  let loginTimer = 0;
  function stopLoginPolling() { clearInterval(loginTimer); loginTimer = 0; }

  async function fetchDevices() {
    tuya.busy = true; tuya.error = null;
    if (sel.kind === 'service') renderInspector();
    try {
      tuya.devices = (await call('tuya.devices')).devices;
    } catch (e) {
      tuya.error = e.message;
      tuya.devices = null;
    }
    tuya.busy = false;
    renderSidebar();
    if (sel.kind === 'service') renderInspector();
  }

  function deviceList() {
    if (tuya.busy) return h('p.note', t('Talking to Smart Life…'));
    if (tuya.error) return h('p.note.bad', tuya.error);
    if (!tuya.devices) return null;
    if (!tuya.devices.length) return h('p.note.bad', t('Connected, but this account has no devices yet.'));
    const used = new Map([...doc.lights, ...doc.acs].filter((d) => d.tuya?.deviceId).map((d) => [d.tuya.deviceId, d.name]));
    return h('div.devices-list', h('h3', tn(tuya.devices.length, '{n} device in your account', '{n} devices in your account')), tuya.devices.map((d) => h('div.device',
      h(`span.dot${d.online ? '.on' : ''}`),
      h('div', h('b', d.name), h('span', `${d.product || d.category || t('device')} · ${d.codes.join(', ') || t('no functions reported')}`)),
      used.has(d.id) ? h('span.pill.on', used.get(d.id)) : null)));
  }

  function tuyaPanel() {
    const nodes = [];
    if (!isNative) nodes.push(h('p.note.bad', t('Connecting works inside the House Control app (this is the browser preview).')));

    // Smart Life dejó de aceptar el inicio de sesión guardado: nada llega a los dispositivos hasta un nuevo
    // inicio de sesión QR, que mantiene el plano y sus vínculos (el código de usuario ya está rellenado).
    const expired = tuya.account.connected && tuya.account.expired;
    if (expired) {
      nodes.push(h('div.notice.bad',
        icon('alert', 18, 2.2),
        h('div', h('b', t('Sign-in expired')),
          h('span', t('Smart Life no longer accepts this Mac’s sign-in, so lights and air conditioners can’t be switched. Show a new QR code and scan it with the Smart Life app; your floor plan and links stay as they are.')))));
    }
    if (tuya.account.connected && !expired) {
      nodes.push(section(t('Smart Life account'),
        h('div.device', h('span.dot.on'), h('div', h('b', tuya.account.account || t('Signed in')), h('span', t('User Code {code}', { code: tuya.account.userCode })))),
        h('div.fields',
          h('button.btn', { onclick: fetchDevices }, t('Refresh devices')),
          h('button.btn', { onclick: async () => {
            stopLoginPolling();
            tuya.account = await call('smartlife.signOut');
            tuya.devices = null; tuya.qr = null;
            renderSidebar(); renderInspector();
            smartLifeChanged();
          } }, t('Sign out'))),
        h('p.note', t('Pick a lamp or an AC on the plan, choose its device under “Smart Life device”, then press “Save & apply”.'))),
      deviceList());
      if (!tuya.devices && !tuya.busy && !tuya.error && isNative) setTimeout(fetchDevices, 0);
    } else {
      const codeInput = text();
      codeInput.value = tuya.account.userCode || '';
      codeInput.placeholder = t('e.g. {example}', { example: 'aB12cD3' });
      const message = h('p.note');
      const qrBox = h('div.qr');
      const start = async () => {
        stopLoginPolling();
        message.className = 'note';
        message.textContent = t('Requesting a login code…');
        qrBox.replaceChildren();
        try {
          const userCode = codeInput.value.trim();
          const { token, qr } = await call('smartlife.begin', { userCode });
          qrBox.replaceChildren(h('img', { src: qr, alt: t('Smart Life login QR code'), width: 220, height: 220 }));
          message.textContent = t('Scan this code with the Smart Life app (the scan icon on the Home tab) and confirm the login. Waiting…');
          let tries = 0;
          loginTimer = setInterval(async () => {
            if (++tries > 90) { stopLoginPolling(); message.className = 'note bad'; message.textContent = t('The code expired. Press “Show QR code” again.'); return; }
            const r = await call('smartlife.poll', { token, userCode }).catch(() => null);
            if (!r?.connected) return;
            stopLoginPolling();
            tuya.account = r.info;
            renderSidebar();
            renderInspector();
            smartLifeChanged();
          }, 2000);
        } catch (e) {
          message.className = 'note bad';
          message.textContent = e.message;
        }
      };
      nodes.push(section(t('Sign in with the Smart Life app'),
        h('ol.steps',
          h('li', t('In the Smart Life app open Me → ⚙ Settings → Account and Security and copy the User Code at the bottom.')),
          h('li', t('Type it here and press “Show QR code”.')),
          h('li', t('Scan the code with the Smart Life app and confirm.'))),
        h('label.field', h('span', t('User Code')), codeInput),
        h('button.btn.primary.wide', { onclick: start, disabled: !isNative }, t('Show QR code')),
        qrBox, message,
        h('p.note', t('Free and needs no Tuya developer account: this is the same sign-in the Home Assistant integration uses. The session is stored only on this Mac.'))));
    }

    // La vía del proyecto de desarrollador sigue disponible para quienes ya tienen uno.
    const idInput = text();
    idInput.value = tuya.info.accessId || '';
    idInput.placeholder = t('Access ID / Client ID');
    const secretInput = h('input', { type: 'password', autocomplete: 'off' });
    secretInput.placeholder = tuya.info.hasSecret ? `•••••••• ${t('(saved — leave empty to keep)')}` : t('Access Secret / Client Secret');
    const region = choice(REGIONS.map(([id, label]) => [id, `${label} (${id})`]));
    region.value = tuya.info.region || 'eu';
    const saveCloud = async () => {
      try {
        tuya.info = await call('tuya.save', { accessId: idInput.value, accessSecret: secretInput.value, region: region.value });
        renderSidebar();
        smartLifeChanged();
        if (tuya.info.configured) await fetchDevices(); else renderInspector();
      } catch (e) { toast(e.message, true); }
    };
    nodes.push(h('details.advanced', h('summary', t('Advanced: Tuya Cloud project instead')),
      h('p.note', t('Only if you already have a project on platform.tuya.com with your app account linked. The QR sign-in above takes priority when both are set.')),
      h('label.field', h('span', t('Access ID')), idInput),
      h('label.field', h('span', t('Access Secret')), secretInput),
      h('label.field', h('span', t('Data center')), region),
      h('button.btn.wide', { onclick: saveCloud, disabled: !isNative }, t('Save & fetch devices')),
      tuya.account.connected && !expired ? null : deviceList()));
    return nodes;
  }

  /* ---------- acciones de archivo ---------- */

  async function save() {
    if (!valid) return;
    if (!isNative) {
      download();
      toast(t('Browser preview: the plan was downloaded instead of applied'));
      return;
    }
    try {
      const sent = JSON.stringify(doc);
      await call('savePlan', { config: withCabinets(doc) });
      saved = sent;
      setDirty(JSON.stringify(doc) !== saved);
      validate();
      haptic('success');
      toast(isPhone ? t('Saved') : t('Saved — the menu bar panel now shows this home'));
    } catch (e) {
      toast(e.message, true);
    }
  }

  function download() {
    const a = h('a', { href: URL.createObjectURL(new Blob([JSON.stringify(withCabinets(doc), null, 2)], { type: 'application/json' })), download: `${slug(homeDisplayName(doc))}.json` });
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  }

  async function exportPlan() {
    if (!isNative) { download(); return; }
    try {
      const r = await call('exportPlan', { config: withCabinets(doc) });
      if (r.ok) toast(t('Plan exported'));
    } catch (e) { toast(e.message, true); }
  }

  async function importPlan() {
    const load = (json) => {
      try {
        normalize(structuredClone(json));
      } catch (e) {
        toast(t('Not a valid plan: {error}', { error: e.message }), true);
        return;
      }
      snapshot();
      doc = prepareDoc(json);
      nameInput.value = homeDisplayName(doc);
      sel = { kind: 'home' };
      checkLevel();
      view = null;
      touch();
      toast(t('Plan imported — review it and press “Save & apply”'));
    };
    if (isNative) {
      try {
        const r = await call('importPlan');
        if (r.config) load(r.config);
      } catch (e) { toast(e.message, true); }
      return;
    }
    const input = h('input', { type: 'file', accept: 'application/json,.json' });
    input.addEventListener('change', async () => {
      try { load(JSON.parse(await input.files[0].text())); } catch (e) { toast(t('Could not read the file: {error}', { error: e.message }), true); }
    });
    input.click();
  }

  /* ---------- teclado ---------- */

  window.addEventListener('keydown', (ev) => {
    const typing = /^(INPUT|SELECT|TEXTAREA)$/.test(document.activeElement?.tagName || '');
    const cmd = ev.metaKey || ev.ctrlKey;
    const key = ev.key.toLowerCase();
    if (cmd && key === 'z' && !typing) {
      ev.preventDefault();
      if (ev.shiftKey) stepHistory(redo, undo); else stepHistory(undo, redo);
    } else if (cmd && key === 's') {
      ev.preventDefault();
      save();
    } else if (typing) {
      // el campo recibe la tecla
    } else if (cmd && key === 'd') {
      ev.preventDefault();
      duplicate();
    } else if (cmd && (key === '0' || key === '=' || key === '+' || key === '-')) {
      ev.preventDefault();
      if (key === '0') reveal(); else zoomBy(key === '-' ? 1 / 1.35 : 1.35);
    } else if (ev.code === 'Space' && !isPhone) {
      ev.preventDefault();
      spaceHeld = true;
      plan.classList.add('can-pan');
    } else if (ev.key === 'Escape') {
      if (sel.kind !== 'home') select({ kind: 'home' });
    } else if (key === 'r' && !cmd) {
      rotate(ev.shiftKey ? 15 : 90);
    } else if (ev.key === 'PageUp' || ev.key === 'PageDown') {
      ev.preventDefault();
      const list = levelList();
      const next = list[list.findIndex((l) => l.id === level) + (ev.key === 'PageUp' ? 1 : -1)];
      if (next) setLevel(next.id);
    } else if ((ev.key === 'Backspace' || ev.key === 'Delete') && sel.index != null) {
      ev.preventDefault();
      remove(sel.kind, sel.index);
    } else if (ev.key.startsWith('Arrow') && sel.index != null) {
      const item = doc[KEYS[sel.kind]][sel.index];
      const targets = item.from ? [item.from, item.to] : [item.pos || item.rect].filter(Boolean);
      if (!targets.length) return;
      ev.preventDefault();
      const stepSize = ev.shiftKey ? 0.5 : 0.05;
      snapshot(`nudge${sel.kind}${sel.index}`);
      for (const target of targets) {
        if (ev.key === 'ArrowLeft') target[0] = fix(target[0] - stepSize);
        if (ev.key === 'ArrowRight') target[0] = fix(target[0] + stepSize);
        if (ev.key === 'ArrowUp') target[1] = fix(target[1] - stepSize);
        if (ev.key === 'ArrowDown') target[1] = fix(target[1] + stepSize);
      }
      touch();
    }
  });

  /* ---------- iPhone ---------- */

  // El plano llena la pantalla; una barra arriba (cerrar, nombre, deshacer, guardar), herramientas abajo
  // (añadir, elementos, 3D, casa) y el inspector como hoja que sube cuando se elige algo.
  function buildPhoneLayout() {
    const canvas = h('main.canvas');
    const sheet = h('section.p-sheet', { 'aria-label': t('Details') });
    const grip = h('div.p-grip', { role: 'button', tabindex: 0, 'aria-label': t('Resize details'), 'aria-expanded': 'false' }, h('span'));
    const scrim = h('div.p-scrim');
    const listSheet = h('section.p-modal', { 'aria-label': t('Items') });
    const addSheet = h('section.p-modal.p-add', { 'aria-label': t('Add') });
    const confirmSheet = h('section.p-modal.p-confirm', { 'aria-label': t('Unsaved changes') });
    const undoBtn = h('button.p-icon', { 'aria-label': t('Undo'), onclick: () => { stepHistory(undo, redo); haptic('light'); } }, icon('undo', 19, 2.1));
    const redoBtn = h('button.p-icon', { 'aria-label': t('Redo'), onclick: () => { stepHistory(redo, undo); haptic('light'); } }, icon('redo', 19, 2.1));
    const doneBtn = h('button.p-save', { onclick: () => (dirty ? save() : close()) });
    const issue = h('div.p-issue');
    const fitBtn = h('button.p-float', { 'aria-label': t('Show the whole floor'), onclick: () => { reveal(); haptic('light'); } }, icon('fit', 18, 2));
    const tool = (name, text, onclick) => h('button.p-tool', { onclick }, icon(name, 22, 1.9), h('span', text));
    const view3d = tool('box', t('3D'), () => setShow3D(!ui.show3D));
    const tools = h('nav.p-tools',
      tool('plus', t('Add'), () => openModal(addSheet)),
      tool('list', t('Items'), () => openModal(listSheet)),
      view3d,
      tool('home', t('Home'), () => { select({ kind: 'home' }); setSheet('full'); }));

    nameInput.setAttribute('enterkeyhint', 'done');
    nameInput.addEventListener('keydown', (ev) => { if (ev.key === 'Enter') nameInput.blur(); });
    sidebar.classList.add('p-list');
    listSheet.append(h('div.p-modal-head', h('b', t('Items')), h('button.p-text', { onclick: closeModals }, t('Done'))), sidebar);
    const addables = [
      ...addable(),
      ['level', 'layers', t('Floor'), () => addLevel()],
      ['scene', 'sparkles', t('Scene'), () => add('scene')],
    ];
    addSheet.append(h('div.p-modal-head', h('b', t('Add to the plan')), h('button.p-text', { onclick: closeModals }, t('Cancel'))),
      h('div.p-add-grid', addables.map(([, name, text, run]) => h('button.p-add-item', {
        onclick: () => { closeModals(); run(); haptic('light'); if (sel.kind !== 'level') setSheet('peek'); else setSheet('full'); },
      }, icon(name, 24, 1.8), h('span', text)))));
    confirmSheet.append(h('div.p-modal-head', h('b', t('Unsaved changes'))),
      h('p.note', t('Save them before closing? Saved plans reach your paired computer too.')),
      h('div.p-confirm-actions',
        h('button.btn.primary.wide', { onclick: async () => { closeModals(); await save(); if (!dirty) close(); } }, t('Save and close')),
        h('button.btn.wide.danger', { onclick: () => { closeModals(); setDirty(false); close(); } }, t('Discard changes')),
        h('button.btn.wide', { onclick: closeModals }, t('Keep editing'))));

    sheet.append(grip, inspector);
    canvas.append(plan, levelBar, emptyCard, h('div.p-preview', previewHost, previewToggle), issue, fitBtn, hint);
    const shell = h('div.editor.phone',
      h('header.p-bar', h('button.p-icon', { 'aria-label': t('Close'), onclick: requestClose }, icon('close', 20, 2.2)),
        nameInput, undoBtn, redoBtn, doneBtn),
      canvas, tools, scrim, sheet, listSheet, addSheet, confirmSheet, toastEl);
    root.replaceChildren(shell);

    /* hoja: cerrada, asomada (la parte inferior de la pantalla) o completa */
    function setSheet(next) {
      ui.sheet = next;
      sheet.dataset.state = next;
      grip.setAttribute('aria-expanded', String(next === 'full'));
      shell.dataset.sheet = next;
      sheet.style.height = '';
      document.activeElement?.blur?.();
    }
    let gripDrag = null;
    // Acoplados junto al plano en una pantalla ancha (editor.css), los detalles no tienen altura que arrastrar.
    const docked = matchMedia('(min-width: 720px) and (min-aspect-ratio: 23/20)');
    const startGrip = (ev) => {
      if (docked.matches || ev.target.closest('button, input, select, textarea, a')) return;
      gripDrag = { y: ev.clientY, h: sheet.getBoundingClientRect().height, id: ev.pointerId, moved: false };
    };
    grip.addEventListener('pointerdown', startGrip);
    // Sin arrastrar también se puede: Enter o Espacio alternan como el toque, y las flechas suben o bajan la hoja.
    grip.addEventListener('keydown', (ev) => {
      if (ev.key === 'Enter' || ev.key === ' ') { ev.preventDefault(); setSheet(ui.sheet === 'full' ? 'peek' : 'full'); grip.focus(); }
      else if (ev.key === 'ArrowUp') { ev.preventDefault(); setSheet('full'); grip.focus(); }
      else if (ev.key === 'ArrowDown') { ev.preventDefault(); setSheet('peek'); grip.focus(); }
    });
    inspector.addEventListener('pointerdown', (ev) => { if (ev.target.closest('.insp-head')) startGrip(ev); });
    window.addEventListener('pointermove', (ev) => {
      if (!gripDrag || ev.pointerId !== gripDrag.id) return;
      const dy = ev.clientY - gripDrag.y;
      if (!gripDrag.moved && Math.abs(dy) < 6) return;
      gripDrag.moved = true;
      sheet.classList.add('dragging');
      sheet.style.height = `${Math.max(80, gripDrag.h - dy)}px`;
    });
    const endGrip = (ev) => {
      if (!gripDrag || ev.pointerId !== gripDrag.id) return;
      const { moved, h: from } = gripDrag;
      gripDrag = null;
      sheet.classList.remove('dragging');
      if (!moved) { if (ev.target.closest('.p-grip')) setSheet(ui.sheet === 'full' ? 'peek' : 'full'); return; }
      const now = sheet.getBoundingClientRect().height;
      const screen = window.innerHeight;
      if (now < Math.min(from, screen * 0.42) * 0.7) closeSheet();
      else setSheet(now > screen * 0.62 ? 'full' : 'peek');
    };
    window.addEventListener('pointerup', endGrip);
    window.addEventListener('pointercancel', endGrip);

    function closeSheet() {
      setSheet('closed');
      if (sel.kind !== 'home') { sel = { kind: 'home' }; renderSidebar(); renderPlan(); renderInspector(); }
    }

    function openModal(el) {
      closeModals();
      if (el === listSheet) renderSidebar();
      el.classList.add('open');
      scrim.classList.add('open');
      haptic('light');
    }
    function closeModals() {
      for (const el of [listSheet, addSheet, confirmSheet]) el.classList.remove('open');
      scrim.classList.remove('open');
    }
    scrim.addEventListener('click', closeModals);

    function requestClose() {
      if (dirty) openModal(confirmSheet); else close();
    }
    function close() { post('close'); }

    function setShow3D(on) {
      ui.show3D = on;
      canvas.classList.toggle('show-3d', on);
      view3d.replaceChildren(icon(on ? 'map' : 'box', 22, 1.9), h('span', on ? t('Plan') : t('3D')));
      schedulePreview(0);
      haptic('light');
    }

    // Un dedo en lo seleccionado lo arrastra; en cualquier otro sitio desplaza, y una pulsación elige.
    // Dos dedos pellizcan para ampliar.
    const fingers = new Map();
    let gesture = null;
    const spread = () => { const [a, b] = [...fingers.values()]; return Math.hypot(a.x - b.x, a.y - b.y); };
    const middle = () => { const [a, b] = [...fingers.values()]; return { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 }; };

    plan.addEventListener('pointerdown', (ev) => {
      // Un primer dedo empieza de nuevo: un gesto que el sistema se llevó (un deslizamiento de volver) nunca terminó aquí.
      if (ev.isPrimary && (fingers.size || gesture)) {
        fingers.clear();
        gesture = null;
        if (drag) endDrag();
      }
      plan.setPointerCapture(ev.pointerId);
      fingers.set(ev.pointerId, { x: ev.clientX, y: ev.clientY });
      if (fingers.size === 2) {
        if (drag) endDrag();
        const rect = plan.getBoundingClientRect();
        const v = box();
        const mid = middle();
        gesture = { type: 'pinch', d0: spread(), v0: v, at: { x: v.x + (mid.x - rect.left) * v.w / rect.width, y: v.y + (mid.y - rect.top) * v.h / rect.height } };
        return;
      }
      if (fingers.size > 2) return;
      const el = ev.target.closest('[data-kind]');
      const kind = el?.dataset.kind;
      const index = Number(el?.dataset.index);
      // Una habitación seleccionada se agarra en cualquier sitio dentro de ella, incluso sobre sus muebles y lámparas.
      const room = sel.kind === 'room' && doc.rooms[sel.index];
      const [px, pz] = planPoint(ev);
      const inRoom = room && px >= room.rect[0] && px <= room.rect[0] + room.rect[2] && pz >= room.rect[1] && pz <= room.rect[1] + room.rect[3];
      const handle = kind === 'resize' || kind === 'oend';
      if (handle || (kind && kind !== 'none' && isSel(kind, index)) || (inRoom && kind !== 'light' && kind !== 'ac')) {
        const what = handle || isSel(kind, index) ? [kind, index] : ['room', sel.index];
        // La vista se queda quieta mientras algo se arrastra más allá del borde del plano.
        if (!view) view = fitBox();
        startDrag(what[0], what[1], ev, el?.dataset.handle);
        gesture = { type: 'drag' };
        return;
      }
      gesture = { type: 'pan', x: ev.clientX, y: ev.clientY, v0: box(), moved: false, kind, index };
    });

    plan.addEventListener('pointermove', (ev) => {
      if (!fingers.has(ev.pointerId)) return;
      fingers.set(ev.pointerId, { x: ev.clientX, y: ev.clientY });
      if (!gesture) return;
      if (gesture.type === 'drag') { moveDrag(ev); return; }
      const rect = plan.getBoundingClientRect();
      if (gesture.type === 'pinch' && fingers.size === 2) {
        const fit = fitBox();
        const w = clamp(gesture.v0.w * gesture.d0 / Math.max(1, spread()), 1.6, Math.max(fit.w * 2.5, 24));
        const hh = w * rect.height / rect.width;
        const mid = middle();
        view = { x: gesture.at.x - (mid.x - rect.left) * w / rect.width, y: gesture.at.y - (mid.y - rect.top) * hh / rect.height, w, h: hh };
        applyView();
      } else if (gesture.type === 'pan') {
        const dx = ev.clientX - gesture.x;
        const dy = ev.clientY - gesture.y;
        if (!gesture.moved && Math.hypot(dx, dy) < 8) return;
        gesture.moved = true;
        const v = gesture.v0;
        view = { ...v, x: v.x - dx * v.w / rect.width, y: v.y - dy * v.h / rect.height };
        applyView();
      }
    });

    const lift = (ev) => {
      if (!fingers.delete(ev.pointerId)) return;
      if (!gesture) return;
      if (gesture.type === 'drag') {
        // Una pulsación en lo ya seleccionado (recién añadido, por ejemplo) trae sus detalles.
        const tapped = ev.type === 'pointerup' && drag && !drag.moved && drag.kind !== 'resize' && drag.kind !== 'oend';
        endDrag();
        gesture = null;
        if (tapped && ui.sheet === 'closed') { haptic('light'); setSheet('peek'); }
        return;
      }
      if (gesture.type === 'pinch') {
        // Un dedo se queda abajo: sigue desplazando desde aquí.
        const [rest] = [...fingers.values()];
        gesture = rest ? { type: 'pan', x: rest.x, y: rest.y, v0: box(), moved: true } : null;
        return;
      }
      if (gesture.type === 'pan' && !gesture.moved && ev.type === 'pointerup') {
        const { kind, index } = gesture;
        if (kind && kind !== 'none' && kind !== 'resize' && kind !== 'oend') { haptic('light'); select({ kind, index }); }
        else if (ui.sheet !== 'closed') closeSheet();
      }
      gesture = null;
    };
    plan.addEventListener('pointerup', lift);
    plan.addEventListener('pointercancel', lift);

    const ui = {
      sheet: 'closed',
      show3D: false,
      // Se eligió algo (en el plano, en la lista, en 3D): suben sus detalles.
      selected(next) {
        closeModals();
        if (next.kind === 'connections' || next.kind === 'service' || next.kind === 'level') setSheet('full');
        else if (next.kind !== 'home' && ui.sheet === 'closed') setSheet('peek');
      },
      headActions() {
        const nodes = [];
        if (sel.kind === 'furniture' || (sel.kind === 'light' && doc.lights[sel.index]?.type === 'strip')) {
          nodes.push(h('button.p-icon', { 'aria-label': t('Turn 90°'), onclick: () => { haptic('light'); rotate(90); } }, icon('rotateCw', 18, 2)));
        }
        if (sel.index != null) {
          nodes.push(h('button.p-icon', { 'aria-label': t('Duplicate'), onclick: () => { haptic('light'); duplicate(); } }, icon('duplicate', 18, 2)));
          nodes.push(h('button.p-icon.danger', {
            'aria-label': t('Remove'), onclick: () => { haptic('medium'); remove(sel.kind, sel.index); setSheet('closed'); },
          }, icon('trash', 18, 2)));
        }
        nodes.push(h('button.p-icon', { 'aria-label': t('Close details'), onclick: closeSheet }, icon('down', 20, 2.2)));
        return h('div.p-head-actions', nodes);
      },
      refresh() {
        doneBtn.textContent = dirty ? t('Save') : t('Done');
        doneBtn.classList.toggle('primary', dirty);
        doneBtn.disabled = dirty && !valid;
        undoBtn.disabled = !undo.length;
        redoBtn.disabled = !redo.length;
        issue.textContent = valid ? '' : status.textContent;
        issue.classList.toggle('show', !valid);
      },
    };
    setSheet(sel.kind === 'connections' || sel.kind === 'service' ? 'full' : 'closed');
    phone = ui;
  }

  renderSidebar();
  renderPlan();
  renderInspector();
  validate();
  saved = JSON.stringify(doc);
  dirty = false;
  validate();
  schedulePreview(0);
  incoming.openSection = (at) => select(sectionSel(at));
  // El inicio de sesión de Smart Life del Mac caducó, o funciona otra vez tras un nuevo inicio de sesión.
  incoming.smartLifeChanged = (account) => {
    tuya.account = account;
    renderSidebar();
    if (sel.kind === 'service') renderInspector();
  };
  // Un plano guardado en el otro dispositivo (el Mac, o el iPhone enlazado) mientras este editor está abierto.
  incoming.planArrived = (config, from) => {
    if (dirty) {
      toast(from ? t('{device} saved a newer plan. Saving here replaces it.', { device: from })
        : t('Your other device saved a newer plan. Saving here replaces it.'), true);
      return;
    }
    doc = prepareDoc(structuredClone(config));
    nameInput.value = homeDisplayName(doc);
    checkLevel();
    if (sel.index != null && !doc[KEYS[sel.kind]]?.[sel.index]) sel = { kind: 'home' };
    if (sel.kind === 'level' && !levelList().some((l) => l.id === sel.id)) sel = { kind: 'home' };
    saved = JSON.stringify(doc);
    touch();
    toast(from ? t('Updated from {device}', { device: from }) : t('Updated from your other device'));
  };

  // El "Guardar" del Mac en su alerta de cambios sin guardar: lo mismo que «Guardar y aplicar»; true una vez guardado.
  incoming.saveForClose = async () => {
    if (!valid) toast(status.textContent, true);
    await save();
    return !dirty;
  };

  window.__editor = { get doc() { return doc; }, select, tuya, links, phone };
  post('ready');
}
