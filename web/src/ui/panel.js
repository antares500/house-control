// El panel de control que vive en la ventana emergente de la barra de menús: cabecera, escenas, habitaciones,
// tarjetas de dispositivos y las hojas de detalle de una luz o un aire acondicionado.
import * as THREE from 'three';
import { h, clamp, createSlider, createColorPad, openMenu, richText } from './dom.js';
import { icon } from './icons.js';
import { lightColor } from '../three/lights.js';

// El resplandor de un enchufe encendido: lo que está enchufado no tiene color propio.
const OUTLET_ON = '#62f0a2';
import { MODE_COLORS } from '../three/ac.js';
import { AC_SWINGS, AC_TIMER_STEPS, PALETTE_COLORS } from '../store.js';
import { FESTIVE_PALETTES, FESTIVE_EFFECTS, isLinked } from '../config.js';
import { t, tc, tn, formatDuration, formatNumber } from '../i18n.js';
import { haptic, isPhone, isNative, post } from '../bridge.js';
import { createCameraFeeds, cameraSheet, cameraTile } from './camera.js';
import { christmasSeason, FESTIVIDADES, temporadaFestividad } from '../config.js';
import { vacuumTile, vacuumSheet, vacuumStatus, VACUUM_COLOR } from './vacuum.js';
import { boilerTile, boilerSheet, boilerStatus, BOILER_COLOR } from './boiler.js';
import { tvTile, tvSheet, tvStatus, tvColor } from './tv.js';
import { bloqueDatosEnSuSitio, hayDatosEnSuSitio } from './datos-en-su-sitio.js';

// t() conoce el idioma cuando este módulo se carga, así que las etiquetas se traducen una vez, aquí.
const MODE_LABEL = { cool: tc('ac mode', 'Cool'), heat: tc('ac mode', 'Heat'), dry: tc('ac mode', 'Dry'), fan: tc('ac mode', 'Fan'), auto: tc('ac mode', 'Auto') };
const FAN_LABEL = { auto: tc('fan speed', 'Auto'), low: tc('fan speed', 'Low'), medium: tc('fan speed', 'Medium'), high: tc('fan speed', 'High'), turbo: tc('fan speed', 'Turbo') };
// L1–L5 son las posiciones de las lamas tal como las nombra el mando de un aire: no se traducen.
const SWING_LABEL = { swing: tc('airflow', 'Swing'), l1: 'L1', l2: 'L2', l3: 'L3', l4: 'L4', l5: 'L5', off: tc('airflow', 'Off') };
// Los colores de las bombillas y lo que hacen, tal como los nombran las hojas del árbol y la guirnalda.
const PALETTE_LABEL = {
  multi: tc('lights', 'Multicolour'), warm: tc('lights', 'Warm white'), cool: tc('lights', 'Cool white'), blue: tc('lights', 'Blue'),
  icy: tc('lights', 'Icy'), red: tc('lights', 'Red'), green: tc('lights', 'Green'), purple: tc('lights', 'Purple'),
};
const EFFECT_LABEL = { steady: tc('lights', 'Steady'), twinkle: tc('lights', 'Twinkle'), chase: tc('lights', 'Chase'), fade: tc('lights', 'Fade') };
const EFFECT_ICON = { steady: 'bulb', twinkle: 'sparkles', chase: 'waves', fade: 'moon' };
/** Una paleta como muestra: sus colores uno junto al otro. */
export const paletteCss = (palette) => {
  const c = PALETTE_COLORS[palette] || PALETTE_COLORS.warm;
  return c.length === 1 ? c[0] : `linear-gradient(90deg, ${c.map((x, i) => `${x} ${(i / c.length) * 100}% ${((i + 1) / c.length) * 100}%`).join(', ')})`;
};
const festiveIcon = (cfg) => (cfg.festive?.kind === 'tree' ? 'tree' : 'garland');
const SWATCHES = ['#ff5a4f', '#ff9a3c', '#ffd84a', '#5fe08a', '#42d6e8', '#4f8dff', '#8b5cff', '#ff5fc4'];

const TEMP_GRADIENT = 'linear-gradient(90deg, #2f7df6 0%, #58b4f5 34%, #f3e2c0 62%, #f6a54a 82%, #f0762c 100%)';
const DIM_GRADIENT = 'linear-gradient(90deg, #4a4f5e 0%, #b9a98c 45%, #ffe2b0 100%)';
const KELVIN_GRADIENT = 'linear-gradient(90deg, #ff9438 0%, #ffbd7a 30%, #ffe2c2 62%, #dfe9ff 100%)';

const NAVY = new THREE.Color('#17274f');
const tmp = new THREE.Color();
const css = (c) => `#${c.getHexString()}`;

function lightStatus(cfg, s) {
  if (!s.on) return t('Off');
  if (cfg.festive) return EFFECT_LABEL[s.effect] || t('On');
  return cfg.capabilities.includes('brightness') ? t('{percent}%', { percent: formatNumber(Math.round(s.brightness * 100)) }) : t('On');
}

// Identidad declarada en una línea (nombre en su cuenta, tipo,
// marca, habitación, casa), sin repetir el nombre del plano; ''
// sin declaración: no se inventa identidad alguna.
function identidadTexto(store, target, nombrePlano) {
  const identidad = store.identidadEnSuSitio?.(target);
  if (!identidad) return '';
  return [identidad.nombre, identidad.tipo, identidad.marca,
    identidad.habitacion, identidad.casa]
    .filter((parte, indice, todas) => parte && parte !== nombrePlano
      && todas.indexOf(parte) === indice).join(' · ');
}

// Temperatura de habitación de un clima en palabras: el número solo
// si consta, etiquetado «estimada» si lo simula la app y «sin dato»
// si no consta número alguno.
function roomTempTexto(store, id, decimales) {
  const origen = store.roomTempOrigen?.(id) ?? 'sinDato';
  if (origen === 'sinDato') return t('No data');
  const temp = formatNumber(store.state.acs[id].roomTemp, decimales);
  return origen === 'estimada'
    ? t('Room {temp}° (estimated)', { temp })
    : t('Room {temp}°', { temp });
}

function acTemperatureColor(target, cfg) {
  const f = clamp((target - cfg.min) / (cfg.max - cfg.min), 0, 1);
  return tmp.set('#1c4fc0').lerp(new THREE.Color('#8a3d12'), f).clone();
}

export function createPanel(root, config, store, { onFocus, onMenu, onDock = () => {} }) {
  const { state } = store;
  const ui = { room: 'all', sheet: null, level: config.levels[0].id };
  let world = null;
  const roomName = new Map(config.rooms.map((r) => [r.id, r.name]));
  // Identidad del enchufe/regleta del plano, sea de la marca que
  // sea: tipo y, en la regleta, canales que el plano declara
  // (sin declarar, config.js dibuja dos sin afirmar que sean
  // todos; aquí solo se nombran si el plano los declaró).
  const identidadObjeto = (cfg) => {
    if (cfg.type === 'enchufe') return t('Outlet');
    if (cfg.type !== 'regleta') return null;
    return Number.isFinite(cfg.canalesDeclarados)
      ? `${t('Power strip')} · ${cfg.canalesDeclarados}`
      : t('Power strip');
  };
  const roomLevel = new Map(config.rooms.map((r) => [r.id, r.level]));
  const multiLevel = config.levels.length > 1;

  /* ---------- esqueleto ---------- */

  const canvas = h('canvas', { tabindex: -1 });
  const tooltip = h('div.tooltip');
  const homeSub = h('div.home-sub');
  // El nombre de la casa es un desplegable visible en la cabecera —pastilla de cristal con su
  // cheurón, no solo texto—: tocarlo abre el menú para cambiar de casa. El nombre es el de la
  // casa, nunca su dirección (config.js lo garantiza al normalizar el plano).
  const home = h('button.home', {
    title: t('Change home'), 'aria-label': `${config.name} · ${t('Change home')}`,
    'aria-haspopup': 'menu', 'aria-expanded': 'false',
    onclick: () => onMenu(home, 'home'),
  }, h('div.home-badge', icon('home', 17)),
    h('div.home-text', h('div.home-name', config.name), homeSub),
    h('span.home-chevron', icon('down', 14, 2.4)));
  const power = h('button.round.power', { title: t('Everything on / off'), 'aria-label': t('Toggle everything'), onclick: toggleEverything }, icon('power', 21, 2.2));
  // Se muestra mientras un asistente de IA tiene un enlace a esta casa (Acceso IA en el Mac).
  const aiBadge = h('button.ai-badge', { hidden: true, title: t('An AI assistant has access — click to manage'), 'aria-label': t('AI access'),
    onclick: () => onMenu(aiBadge, 'agent') }, icon('sparkles', 13, 2.2), h('span', t('AI')));

  const scenes = h('div.scenes');
  const rooms = h('div.rooms');
  const listTitle = h('span.title');
  const grid = h('div.grid');
  const listHead = h('div.list-head', listTitle,
    h('button.pill', { onclick: () => bulk(true) }, t('All on')),
    h('button.pill', { onclick: () => bulk(false) }, t('All off')));
  const devices = h('div.devices', grid);
  const panel = h('section.panel', scenes, rooms, listHead, devices);
  const sheet = h('section.sheet.hidden');
  sheet.inert = true;
  const toastEl = h('div.panel-toast');

  // Hoja inferior flotante deslizable, como la de Apple Maps: flota sobre el modelo 3D a
  // pantalla completa y sin selección nace colapsada de verdad —el asa y una sola fila
  // compacta (las escenas en pastillas; sin escenas, las habitaciones)—, con el modelo
  // visible alrededor y debajo. Habitaciones y lista de dispositivos solo existen dentro
  // de la hoja desplegada: en el vistazo no hay zona de desplazamiento alguna. Se despliega
  // al arrastrar o tocar el asa, o al seleccionar una habitación u objeto, y se colapsa al
  // soltar la selección. El asa arrastra a cualquier altura y al soltar se asienta en el
  // detente cercano (vistazo / medio / grande) o se queda donde se dejó si no hay ninguno.
  const grabber = h('div.dock-grabber', {
    role: 'slider', tabindex: 0, 'aria-label': t('Resize panel'),
    'aria-valuemin': '0', 'aria-valuemax': '100', 'aria-valuenow': '0',
  });
  const dock = h('div.dock.peek', grabber, panel, sheet); // nace colapsada: ni un fotograma desplegada

  // Una casa de varias plantas: un botón por planta bajo el modelo 3D, la más baja primero.
  const floorButtons = new Map();
  const floors = h('div.floors', { role: 'group', 'aria-label': t('Floors'), hidden: !multiLevel },
    config.levels.map((l) => {
      const count = h('span.count.zero', '0');
      const b = h('button.floor', { 'aria-label': l.name, onclick: () => { haptic('tick'); showLevel(l.id); } }, h('span', l.name), count);
      floorButtons.set(l.id, { b, count });
      return b;
    }));

  // Volver de donde se haya movido la cámara; solo está mientras está en otro sitio.
  const viewReset = h('button.view-reset', {
    title: t('Reset view'),
    'aria-label': t('Reset view'),
    onclick: () => { haptic('tick'); world?.resetView(); },
  }, icon('fit', 15, 2));

  // Atribución de la calle cartográfica bajo una vivienda en planta alta (three/house.js):
  // solo está si el plano trae coordenadas y la hoja no la tapa (sigue al panel, como las plantas).
  const mapCredit = config.building?.lat != null && config.building?.baseElevation > 0
    ? h('div.map-credit', '© OpenStreetMap © CARTO') : null;

  const topBar = h('header.top', home, aiBadge, power);
  const clip = h('div.card-clip',
    h('div.stage', canvas, floors, viewReset),
    h('div.tint'),
    topBar,
    tooltip, dock, mapCredit, toastEl);
  const card = h('div.card.booting', h('div.notch'), clip);
  root.replaceChildren(card);

  /* ---------- panel flotante (dock) ---------- */

  const GRABBER_H = 34;
  const PEEK_H = 102; // asa (34) + tarjeta de modo cuadrada (58) + aire inferior (10): colapsado de verdad
  let dockH = 0;          // altura actual en px (0 = aún sin medir)
  let dockMode = 'peek';  // peek | medium | large | sheet | custom
  const splitLayout = () => document.documentElement.classList.contains('split');

  // Alturas del panel para la tarjeta de ahora: el vistazo es fijo (asa + una fila), el
  // máximo deja libre la cabecera —y, en un Duo, el pliegue—.
  function dockLimits() {
    const cardH = card.clientHeight || innerHeight;
    const html = document.documentElement;
    const dockBottom = dock.offsetHeight ? cardH - dock.offsetTop - dock.offsetHeight : 10;
    let max = cardH - (topBar.offsetTop + topBar.offsetHeight + 14) - dockBottom;
    const foldStart = parseFloat(html.style.getPropertyValue('--split-start'));
    const foldEnd = parseFloat(html.style.getPropertyValue('--split-end'));
    if (html.classList.contains('table') && foldEnd) max = cardH - foldEnd - dockBottom - 14;
    else if (!splitLayout() && foldStart) max = Math.min(max, cardH - foldStart - dockBottom - 8);
    const peek = Math.min(max, PEEK_H);
    const medium = clamp(Math.round(cardH * 0.54), peek + 120, max);
    return { peek, medium, large: max, max };
  }

  function setDock(height, mode = 'custom') {
    if (splitLayout()) { dockMode = mode; return; } // junto al modelo el panel llena su lado
    const { peek, max } = dockLimits();
    dockH = Math.round(clamp(height, peek, max));
    dockMode = mode;
    card.style.setProperty('--dock-h', `${dockH}px`);
    const collapsed = dockH <= peek + 4;
    dock.classList.toggle('peek', collapsed);
    // Lo que el vistazo no enseña tampoco se alcanza con el teclado ni con VoiceOver.
    // Las habitaciones solo se quedan alcanzables si son ellas la fila del vistazo.
    rooms.inert = collapsed && !dock.classList.contains('peek-rooms');
    listHead.inert = collapsed;
    devices.inert = collapsed;
    if (ui.sheet) sheet.inert = collapsed;
    grabber.setAttribute('aria-valuenow', String(Math.round(((dockH - peek) / Math.max(1, max - peek)) * 100)));
    onDock(dockH);
  }
  const dockTo = (mode) => setDock(dockLimits()[mode], mode);
  // Desplegar sin encoger lo que la persona ya dejó más alto a mano.
  const dockAtLeast = (mode) => { if (dockH < dockLimits()[mode]) dockTo(mode); };

  // Arrastrar el asa: altura libre mientras se mueve; al soltar, un gesto rápido salta al
  // detente siguiente en su dirección, uno lento se asienta en el detente cercano y, si no
  // hay ninguno cerca, el panel se queda a la altura elegida.
  let dockDrag = null;
  const startDockDrag = (ev, toggle = false) => {
    if (splitLayout() || (ev.pointerType === 'mouse' && ev.button !== 0)) return;
    dockDrag = { id: ev.pointerId, y: ev.clientY, h: dockH, moved: false, toggle, samples: [{ y: ev.clientY, t: ev.timeStamp }] };
    card.classList.add('dock-dragging');
  };
  grabber.addEventListener('pointerdown', (ev) => startDockDrag(ev, true));
  panel.addEventListener('pointerdown', (ev) => {
    if (dock.classList.contains('peek') && !ev.target.closest('button')) startDockDrag(ev, true);
  });
  // La fila visible también arrastra la hoja (en el vistazo, las acciones rápidas; ya
  // desplegada, las habitaciones): un toque sigue tocando su botón, un arrastre vertical
  // mueve la hoja y el clic que lo sigue se traga para no accionar nada al soltar.
  scenes.addEventListener('pointerdown', (ev) => startDockDrag(ev));
  rooms.addEventListener('pointerdown', (ev) => startDockDrag(ev));
  let swallowClick = false;
  dock.addEventListener('click', (ev) => {
    if (!swallowClick) return;
    swallowClick = false;
    ev.preventDefault();
    ev.stopPropagation();
  }, true);
  // Como en Mapas, también se arrastra desde la cabecera de la lista o de la hoja abierta.
  listHead.addEventListener('pointerdown', (ev) => { if (!ev.target.closest('button')) startDockDrag(ev); });
  sheet.addEventListener('pointerdown', (ev) => {
    if (ev.target.closest('.sheet-head') && !ev.target.closest('button')) startDockDrag(ev);
  });
  window.addEventListener('pointermove', (ev) => {
    if (!dockDrag || ev.pointerId !== dockDrag.id) return;
    const dy = dockDrag.y - ev.clientY;
    if (Math.abs(dy) > 4) dockDrag.moved = true;
    dockDrag.samples.push({ y: ev.clientY, t: ev.timeStamp });
    if (dockDrag.samples.length > 6) dockDrag.samples.shift();
    if (dockDrag.moved) setDock(dockDrag.h + dy, 'custom');
  });
  const endDockDrag = (ev) => {
    if (!dockDrag || ev.pointerId !== dockDrag.id) return;
    const drag = dockDrag;
    dockDrag = null;
    card.classList.remove('dock-dragging');
    if (drag.moved) { swallowClick = true; setTimeout(() => { swallowClick = false; }, 350); }
    if (!drag.moved) { // un toque en el asa alterna vistazo / medio, como en Mapas
      if (drag.toggle) {
        haptic('tick');
        dockTo(dockH <= dockLimits().peek + 4 ? 'medium' : 'peek');
      }
      return;
    }
    drag.samples.push({ y: ev.clientY, t: ev.timeStamp });
    const first = drag.samples[0];
    const last = drag.samples[drag.samples.length - 1];
    const velocity = (first.y - last.y) / Math.max(1, last.t - first.t); // px/ms, + = hacia arriba
    const { peek, medium, large } = dockLimits();
    const detents = [['peek', peek], ['medium', medium], ['large', large]];
    if (Math.abs(velocity) > 0.45) {
      const next = velocity > 0
        ? detents.find(([, h]) => h > dockH + 8) || detents[2]
        : [...detents].reverse().find(([, h]) => h < dockH - 8) || detents[0];
      haptic('tick');
      setDock(next[1], next[0]);
      return;
    }
    const near = detents.find(([, h]) => Math.abs(h - dockH) < 52);
    if (near) setDock(near[1], near[0]);
  };
  window.addEventListener('pointerup', endDockDrag);
  window.addEventListener('pointercancel', endDockDrag);
  // Hacer scroll dentro del panel va cambiando la hoja, como en Mapas: scroll hacia
  // arriba despliega un detente (vistazo → medio → grande) antes de desplazar la lista;
  // con la lista arriba del todo, scroll hacia abajo colapsa un detente. Con una hoja de
  // objeto abierta, lo mismo entre su cabecera en el vistazo y su altura completa.
  let wheelAt = 0;
  dock.addEventListener('wheel', (ev) => {
    if (splitLayout() || Math.abs(ev.deltaY) < 4) return;
    const now = performance.now();
    if (now - wheelAt < 380) { if (dockH < dockLimits().large - 4 && ev.deltaY > 0) ev.preventDefault(); return; }
    const { peek, medium, large } = dockLimits();
    if (ev.deltaY > 0 && dockH < large - 4) {
      ev.preventDefault();
      wheelAt = now;
      haptic('tick');
      if (ui.sheet) fitSheet(); else dockTo(dockH < medium - 4 ? 'medium' : 'large');
    } else if (ev.deltaY < 0 && dockH > peek + 4
      && (ui.sheet ? sheet.scrollTop <= 0 : devices.scrollTop <= 0)) {
      ev.preventDefault();
      wheelAt = now;
      haptic('tick');
      dockTo(dockH > medium + 4 ? 'medium' : 'peek');
    }
  }, { passive: false });
  // Con el dedo, lo mismo tirando de la lista: hacia abajo desde arriba colapsa un
  // detente; hacia arriba, si la lista no tiene más que desplazar, despliega al grande.
  let listTouch = null;
  devices.addEventListener('touchstart', (ev) => {
    listTouch = { y: ev.touches[0].clientY, top: devices.scrollTop };
  }, { passive: true });
  devices.addEventListener('touchmove', (ev) => {
    if (!listTouch || splitLayout() || ui.sheet) return;
    const dy = ev.touches[0].clientY - listTouch.y;
    const { peek, medium, large } = dockLimits();
    if (dy > 72 && listTouch.top <= 0 && devices.scrollTop <= 0 && dockH > peek + 4) {
      listTouch = null;
      haptic('tick');
      dockTo(dockH > medium + 4 ? 'medium' : 'peek');
    } else if (dy < -72 && dockH < large - 4
      && devices.scrollHeight <= devices.clientHeight + 2) {
      listTouch = null;
      haptic('tick');
      dockTo('large');
    }
  }, { passive: true });
  devices.addEventListener('touchend', () => { listTouch = null; }, { passive: true });

  grabber.addEventListener('keydown', (ev) => {
    const { peek, medium, large } = dockLimits();
    const step = { ArrowUp: 48, ArrowDown: -48, PageUp: 160, PageDown: -160 }[ev.key];
    if (step) { ev.preventDefault(); setDock(dockH + step, 'custom'); }
    else if (ev.key === 'Home') { ev.preventDefault(); setDock(peek, 'peek'); }
    else if (ev.key === 'End') { ev.preventDefault(); setDock(large, 'large'); }
    else if (ev.key === 'Enter' || ev.key === ' ') { ev.preventDefault(); dockTo(dockH <= peek + 4 ? 'medium' : 'peek'); }
    else if (ev.key === 'm') setDock(medium, 'medium');
  });
  // La tarjeta cambia de tamaño (girar el teléfono, plegar un Duo): los detentes se
  // recalculan y una altura a mano se recorta a lo que ahora cabe.
  new ResizeObserver(() => {
    if (!dockH || splitLayout()) return;
    if (dockMode === 'custom') setDock(dockH, 'custom');
    else if (dockMode === 'sheet') fitSheet();
    else dockTo(dockMode);
  }).observe(card);

  /* ---------- escenas ---------- */

  const sceneButtons = new Map();
  for (const s of config.scenes) {
    const b = h('button.scene', { onclick: () => { haptic('medium'); store.applyScene(s.id); } }, icon(s.icon, 19), h('span', s.name));
    sceneButtons.set(s.id, b);
    scenes.append(b);
  }
  // Navidad: un botón propio tras las escenas, mientras la casa tenga un árbol o una guirnalda o
  // sea la temporada. Viste la casa (nieve, luces en las paredes) y enciende sus árboles.
  const festiveIds = store.festiveLights();
  const christmas = festiveIds.length || christmasSeason()
    ? h('button.scene.festive', {
      'aria-label': t('Christmas mode'),
      onclick: () => { haptic('medium'); store.setFestive(!state.festive); },
    }, icon('tree', 19), h('span', t('Christmas')))
    : null;
  if (christmas) scenes.append(christmas);
  // Modos de ambiente tras las escenas: niebla siempre, y cada festividad
  // en su temporada (Reyes, Año Nuevo europeo y chino, Carnaval, San Juan,
  // Orgullo, 8M). Una festividad cada vez; la niebla se combina con ella.
  // Las claves van literales en t() para que el extractor de tools/l10n las recoja;
  // con t(nombre) no las veía y el comprobador las daba por obsoletas.
  const FESTIVIDAD_BOTON = {
    reyes: ['star', t('Three Kings'), t('Three Kings mode')],
    anonuevo: ['sparkles', t('New Year'), t('New Year mode')],
    chino: ['lantern', t('Chinese New Year'), t('Chinese New Year mode')],
    carnaval: ['mask', t('Carnival'), t('Carnival mode')],
    sanjuan: ['heat', t('Midsummer'), t('Midsummer mode')],
    orgullo: ['rainbow', t('Pride'), t('Pride mode')],
    ochoeme: ['ribbon', t('8M'), t('8M mode')],
  };
  const nieblaBoton = h('button.scene.modo', {
    'aria-label': t('Fog mode'),
    onclick: () => { haptic('medium'); store.setNiebla(!state.modos?.niebla); },
  }, icon('fog', 19), h('span', t('Fog')));
  scenes.append(nieblaBoton);
  const festividadBotones = new Map();
  for (const id of FESTIVIDADES) {
    if (!temporadaFestividad(id) && state.modos?.festividad !== id) continue;
    const [icono, nombre, aria] = FESTIVIDAD_BOTON[id];
    const boton = h('button.scene.modo', {
      'aria-label': aria,
      onclick: () => {
        haptic('medium');
        store.setFestividad(state.modos?.festividad === id ? null : id);
      },
    }, icon(icono, 19), h('span', nombre));
    festividadBotones.set(id, boton);
    scenes.append(boton);
  }
  if (!config.scenes.length && !christmas) {
    scenes.style.display = 'none';
    dock.classList.add('peek-rooms'); // sin escenas, la fila del vistazo son las habitaciones
  }

  /* ---------- habitaciones ---------- */

  const roomButtons = new Map();
  for (const r of [{ id: 'all', name: t('All') }, ...config.rooms]) {
    const count = h('span.count.zero', '0');
    const b = h('button.room', { onclick: () => { haptic('tick'); selectRoom(r.id); } }, r.name, count);
    roomButtons.set(r.id, { b, count });
    rooms.append(b);
  }

  function selectRoom(id) {
    if (ui.room === id) id = 'all';
    ui.room = id;
    layoutTiles();
    update();
    // Seleccionar una habitación despliega el panel; soltarla lo vuelve a colapsar.
    if (id === 'all') { if (!ui.sheet) dockTo('peek'); } else dockAtLeast('medium');
    roomButtons.get(id).b.scrollIntoView({ behavior: 'smooth', inline: 'center', block: 'nearest' });
    onFocus(id === 'all' ? null : { kind: 'room', id });
  }

  // Al desplazar la lista, el nombre de habitación se pega arriba
  // (sticky en CSS); la que está pegada ilumina su botón en la fila
  // horizontal y se muestra en el mapa, sin filtrar la lista.
  let habitacionPegada = null;
  devices.addEventListener('scroll', () => {
    if (ui.room !== 'all') return;
    const limite = devices.getBoundingClientRect().top + 4;
    let actual = null;
    for (const etiqueta of grid.querySelectorAll('.group-label[data-room]')) {
      if (etiqueta.getBoundingClientRect().top <= limite) actual = etiqueta.dataset.room;
    }
    if (actual === habitacionPegada) return;
    habitacionPegada = actual;
    for (const [id, { b }] of roomButtons) b.classList.toggle('pegada', id === actual);
    if (actual) {
      roomButtons.get(actual)?.b.scrollIntoView({ behavior: 'smooth', inline: 'center', block: 'nearest' });
      onFocus({ kind: 'room', id: actual });
    }
  }, { passive: true });

  // El modelo muestra otra planta; una habitación de otra se suelta.
  function showLevel(id) {
    if (ui.room !== 'all' && roomLevel.get(ui.room) !== id) { ui.room = 'all'; layoutTiles(); }
    world?.setLevel(id);
    levelShown(id);
  }

  function levelShown(id) {
    if (ui.level === id) return;
    ui.level = id;
    if (multiLevel && ui.room === 'all') layoutTiles();
    update();
  }

  function inScope(cfg) {
    return ui.room === 'all' || cfg.room === ui.room;
  }

  function bulk(on) {
    haptic('medium');
    if (ui.room === 'all') { store.setAllLights(on); return; }
    for (const l of config.lights) if (l.room === ui.room) store.setLight(l.id, { on });
  }

  function toggleEverything() {
    haptic('heavy');
    const anyOn = Object.values(state.lights).some((l) => l.on) || Object.values(state.acs).some((a) => a.on);
    if (anyOn) {
      store.setAllLights(false);
      for (const id of Object.keys(state.acs)) store.setAC(id, { on: false });
    } else {
      store.setAllLights(true);
    }
  }

  /* ---------- tarjetas ---------- */

  const tiles = new Map();

  function lightTile(cfg) {
    const dimmable = cfg.capabilities.includes('brightness');
    const hasSheet = cfg.capabilities.length > 0 || Boolean(cfg.festive);
    const sub = h('div.tile-sub');
    // Un teléfono no tiene sitio para el botón: tocar y mantener la tarjeta abre la hoja ahí.
    const more = hasSheet && !isPhone
      ? h('button.tile-more', { 'aria-label': t('{name} settings', { name: cfg.name }), onclick: (e) => { e.stopPropagation(); openSheet({ kind: 'light', id: cfg.id }); } }, icon('sliders', 15))
      : null;
    const el = h(`div.tile${dimmable ? '.dimmable' : ''}${cfg.festive ? '.festive' : ''}`, { role: 'button', tabindex: 0, 'aria-label': cfg.name },
      h('div.bubble', icon(cfg.outlet ? 'plug' : cfg.festive ? festiveIcon(cfg) : cfg.type, 19)),
      h('div.tile-text', h('div.tile-name', cfg.name), sub),
      more,
      h('div.tile-level'));

    // Pulsar alterna; arrastrar de lado atenúa (al estilo HomeKit).
    let gesture = null;
    el.addEventListener('pointerdown', (ev) => {
      if (ev.target.closest('.tile-more') || ev.button !== 0) return;
      el.setPointerCapture(ev.pointerId);
      const s = state.lights[cfg.id];
      gesture = { x: ev.clientX, y: ev.clientY, start: s.on ? s.brightness : 0, moved: false, step: null };
      el.classList.add('pressed');
      if (isPhone && hasSheet) {
        gesture.hold = setTimeout(() => {
          if (!gesture || gesture.moved) return;
          gesture = null;
          el.classList.remove('pressed');
          haptic('medium');
          openSheet({ kind: 'light', id: cfg.id });
        }, 420);
      }
    });
    el.addEventListener('pointermove', (ev) => {
      if (!gesture) return;
      const dx = ev.clientX - gesture.x;
      if (Math.hypot(dx, ev.clientY - gesture.y) > 8) clearTimeout(gesture.hold);
      // Un movimiento casi vertical es la lista desplazándose, no una atenuación.
      if (!gesture.moved && dimmable && Math.abs(dx) > 6 && Math.abs(dx) > Math.abs(ev.clientY - gesture.y)) {
        gesture.moved = true;
        el.classList.add('dragging');
      }
      if (gesture.moved) {
        const b = clamp(gesture.start + dx / el.clientWidth, 0, 1);
        const step = Math.round(b * 20);
        if (step !== gesture.step) { if (gesture.step !== null) haptic('tick'); gesture.step = step; }
        store.setLight(cfg.id, b < 0.04 ? { on: false } : { on: true, brightness: b });
      }
    });
    const finish = (ev) => {
      if (!gesture) return;
      const tapped = !gesture.moved && ev.type === 'pointerup';
      clearTimeout(gesture.hold);
      gesture = null;
      el.classList.remove('pressed', 'dragging');
      if (tapped) toggleLight(cfg.id);
    };
    el.addEventListener('pointerup', finish);
    el.addEventListener('pointercancel', finish);
    el.addEventListener('keydown', (ev) => {
      if (ev.key === ' ' || ev.key === 'Enter') { ev.preventDefault(); toggleLight(cfg.id); }
    });

    return {
      el, cfg, kind: 'light',
      update() {
        const s = state.lights[cfg.id];
        el.classList.toggle('on', s.on);
        el.style.setProperty('--c', cfg.outlet ? OUTLET_ON : cfg.festive ? (PALETTE_COLORS[s.palette] || PALETTE_COLORS.warm)[0] : css(lightColor(s, tmp)));
        if (cfg.festive) el.style.setProperty('--festive', paletteCss(s.palette));
        el.style.setProperty('--level', s.on ? String(s.brightness) : '0');
        // En un teléfono el encabezado de grupo sobre la tarjeta ya nombra la habitación.
        sub.textContent = ui.room === 'all' && !isPhone ? `${lightStatus(cfg, s)} · ${roomName.get(cfg.room)}` : lightStatus(cfg, s);
      },
    };
  }

  function acTile(cfg) {
    const sub = h('div.tile-sub');
    const value = h('div.value');
    const bubble = h('div.bubble');
    const step = (d) => (e) => {
      e.stopPropagation();
      haptic('tick');
      const s = state.acs[cfg.id];
      store.setAC(cfg.id, { on: true, target: s.target + d });
    };
    const el = h('div.tile.ac', { role: 'button', tabindex: 0, 'aria-label': cfg.name, onclick: () => openSheet({ kind: 'ac', id: cfg.id }) },
      bubble,
      h('div.tile-text', h('div.tile-name', cfg.name), sub),
      h('div.stepper',
        h('button', { 'aria-label': t('Cooler'), onclick: step(-1) }, icon('minus', 15, 2.2)),
        value,
        h('button', { 'aria-label': t('Warmer'), onclick: step(1) }, icon('plus', 15, 2.2))),
      h('button.mini-power', { 'aria-label': t('{name} power', { name: cfg.name }), onclick: (e) => { e.stopPropagation(); haptic('medium'); store.setAC(cfg.id, { on: !state.acs[cfg.id].on }); } }, icon('power', 16, 2.2)));
    el.addEventListener('keydown', (ev) => { if (ev.key === 'Enter') openSheet({ kind: 'ac', id: cfg.id }); });
    let shownMode = null;
    return {
      el, cfg, kind: 'ac',
      update() {
        const s = state.acs[cfg.id];
        el.classList.toggle('on', s.on);
        el.classList.toggle('idle', s.on && s.idle);
        el.style.setProperty('--c', MODE_COLORS[s.mode]);
        if (shownMode !== s.mode) { bubble.replaceChildren(icon(s.mode, 19)); shownMode = s.mode; }
        value.textContent = `${s.target}°`;
        const left = store.timerLeft(cfg.id);
        const status = !s.on ? t('Off') : s.idle ? t('Idle') : MODE_LABEL[s.mode];
        // Un temporizador en marcha ocupa el lugar de la temperatura de la habitación: es lo que importa hasta entonces.
        if (left) sub.replaceChildren(`${status} · `, icon('timer', 11, 2.4), formatDuration(left));
        else sub.textContent = `${status} · ${roomTempTexto(store, cfg.id, isPhone ? 0 : 1)}`;
        el.classList.toggle('timed', Boolean(left));
      },
    };
  }

  const feeds = createCameraFeeds(store, () => world);
  for (const cfg of config.acs) tiles.set(cfg.id, acTile(cfg));
  for (const cfg of config.boilers || []) {
    tiles.set(cfg.id, boilerTile({
      store, cfg,
      open: () => openSheet({ kind: 'boiler', id: cfg.id }),
      roomLabel: () => (ui.room === 'all' && !isPhone ? roomName.get(cfg.room) : ''),
    }));
  }
  for (const cfg of config.cameras) {
    tiles.set(cfg.id, cameraTile({
      store, feeds, cfg,
      open: () => openSheet({ kind: 'camera', id: cfg.id }),
      // En un teléfono el encabezado de grupo sobre la tarjeta ya nombra la habitación.
      roomLabel: () => (ui.room === 'all' && !isPhone ? roomName.get(cfg.room) : ''),
    }));
  }
  for (const cfg of config.vacuums || []) {
    tiles.set(cfg.id, vacuumTile({
      store, cfg,
      open: () => openSheet({ kind: 'vacuum', id: cfg.id }),
      roomLabel: () => (ui.room === 'all' && !isPhone ? roomName.get(cfg.room) : ''),
    }));
  }
  for (const cfg of config.tvs || []) {
    tiles.set(cfg.id, tvTile({
      store, cfg,
      open: () => openSheet({ kind: 'tv', id: cfg.id }),
      roomLabel: () => (ui.room === 'all' && !isPhone ? roomName.get(cfg.room) : ''),
    }));
  }
  for (const cfg of config.lights) tiles.set(cfg.id, lightTile(cfg));
  // Puerta, ventana, termómetro, ducha, sensor, altavoz, persiana,
  // lavadora, enchufe y regleta: su tarjeta enseña el actual solo si
  // su dispositivo lo
  // informó (abierta/cerrada, la medida del termómetro…); sin dato,
  // solo el nombre y la habitación. Iconos ya existentes en el panel:
  // no se inventan nombres nuevos.
  const OBJETO_ICONO = {
    puerta: 'door', ventana: 'door', termometro: 'radar',
    ducha: 'droplet', sensor: 'radar', altavoz: 'speaker',
    persiana: 'blinds', lavadora: 'washer',
    enchufe: 'plug', regleta: 'plug',
  };
  const OBJETO_TIPO = {
    puerta: t('Door'), ventana: t('Window'),
    termometro: t('Thermometer'), ducha: t('Shower'),
    sensor: t('Sensor'), altavoz: t('Speaker'),
    persiana: t('Blinds'), lavadora: t('Washer'),
    enchufe: t('Outlet'), regleta: t('Power strip'),
  };
  for (const cfg of config.objetos || []) {
    const sub = h('div.tile-sub');
    const identidad = identidadObjeto(cfg);
    const el = h('div.tile', {
      role: 'button', tabindex: 0,
      'aria-label': identidad
        ? `${cfg.name} · ${identidad}`
        : `${cfg.name} · ${OBJETO_TIPO[cfg.type] || cfg.type}`,
      onclick: () => openSheet({ kind: 'objeto', id: cfg.id }),
    }, h('div.bubble', icon(OBJETO_ICONO[cfg.type] || 'radar', 19)),
      h('div.tile-text', h('div.tile-name', cfg.name), sub));
    el.addEventListener('keydown', (ev) => {
      if (ev.key === 'Enter') openSheet({ kind: 'objeto', id: cfg.id });
    });
    tiles.set(cfg.id, {
      el, cfg, kind: 'objeto',
      update() {
        const datos = store.datosEnSuSitio({ kind: 'objeto', id: cfg.id });
        const actual = datos?.actual?.texto;
        // Sin conexión no se marca encendido/abierto: es la
        // última lectura, y la tarjeta lo dice.
        const sinConexion = datos?.online === false;
        el.classList.toggle('on',
          datos?.actual?.activo === true && !sinConexion);
        // Solo dato real o «sin dato»: sin actual no se rellena
        // con la habitación como si fuera un estado (solo va
        // como contexto tras la identidad); la estimación va
        // etiquetada y sin conexión es la última lectura.
        const estimado = datos?.actual?.estimado === true;
        const sinActual = [identidad || OBJETO_TIPO[cfg.type],
          isLinked(cfg) ? t('No data') : null,
          ui.room === 'all' && !isPhone ? roomName.get(cfg.room) : null,
        ].filter(Boolean).join(' · ');
        sub.textContent = actual
          ? [sinConexion ? t('Offline') : null, actual,
            estimado ? t('estimated') : null].filter(Boolean).join(' · ')
          : sinActual;
      },
    });
  }

  function toggleLight(id) {
    haptic('light');
    world?.lights.get(id)?.bump();
    store.toggleLight(id);
  }

  function layoutTiles() {
    const nodes = [];
    let i = 0;
    const add = (tile) => { tile.el.style.setProperty('--i', i++); nodes.push(tile.el); };
    // En varias plantas la que se muestra va primero, cada una bajo su propio encabezado.
    const levels = [...config.levels].sort((a, b) => (b.id === ui.level) - (a.id === ui.level));
    for (const level of levels) {
      const before = nodes.length;
      for (const room of config.rooms) {
        if (room.level !== level.id || (ui.room !== 'all' && room.id !== ui.room)) continue;
        const devices = [...tiles.values()].filter((t) => t.cfg.room === room.id);
        if (!devices.length) continue;
        if (ui.room === 'all') { const etiqueta = h('div.group-label', room.name); etiqueta.dataset.room = room.id; nodes.push(etiqueta); }
        devices.filter((t) => t.kind === 'ac').forEach(add);
        devices.filter((t) => t.kind === 'boiler').forEach(add);
        devices.filter((t) => t.kind === 'camera').forEach(add);
        devices.filter((t) => t.kind === 'tv').forEach(add);
        devices.filter((t) => t.kind === 'vacuum').forEach(add);
        devices.filter((t) => t.kind === 'light').forEach(add);
        devices.filter((t) => t.kind === 'objeto').forEach(add);
      }
      if (multiLevel && ui.room === 'all' && nodes.length > before) nodes.splice(before, 0, h('div.level-label', level.name));
    }
    if (!nodes.length) nodes.push(h('div.group-label', t('No devices in this room yet')));
    else if (isPhone && config.lights.some((l) => l.capabilities.length && inScope(l))) {
      nodes.push(h('div.grid-hint', t('Touch and hold a light for brightness and colour')));
    }
    grid.replaceChildren(...nodes);
    grid.parentElement.scrollTop = 0;
    habitacionPegada = null;
  }

  /* ---------- hojas ---------- */

  let sheetView = null;
  let datosNodo = null;

  // Hoja de una puerta, ventana, termómetro, ducha o sensor: nombre y
  // habitación, y debajo el
  // bloque de datos en su sitio que openSheet añade si hay dato real.
  // Sin enlace o sin dato se dice tal cual, sin rellenar con un estado.
  function objetoSheet(id) {
    const cfg = store.objetoCfg.get(id);
    // Identidad del tipo en su hoja (enchufe/regleta con sus
    // canales declarados; termómetro, puerta, persiana…), sea
    // de la marca que sea, más la identidad declarada por su
    // cuenta si consta (nombre, marca, habitación de origen).
    const tipo = identidadObjeto(cfg) || OBJETO_TIPO[cfg.type] || null;
    const sub = h('div.sheet-sub',
      [roomName.get(cfg.room), tipo].filter(Boolean).join(' · '));
    const nota = h('div.sheet-note');
    return {
      nodes: [sheetHead(cfg.name, sub), nota],
      update() {
        const target = { kind: 'objeto', id };
        const datos = store.datosEnSuSitio(target);
        const identidad = identidadTexto(store, target, cfg.name);
        sub.textContent = [roomName.get(cfg.room), tipo, identidad]
          .filter(Boolean).join(' · ');
        // Una bolsa de datos vacía o solo futura no es un dato:
        // la nota dice «sin dato» (o sin conexión, si consta)
        // en vez de callar.
        const hay = hayDatosEnSuSitio(datos);
        nota.textContent = hay ? ''
          : datos?.online === false
            ? `${t('Offline')} · ${t('No data yet')}`
            : isLinked(cfg) ? t('No data from its device yet')
              : t('Not linked to a device yet');
        nota.hidden = hay;
      },
    };
  }

  function openSheet(target) {
    sheetView?.dispose?.();
    ui.sheet = target;
    sheetView = target.kind === 'ac' ? acSheet(target.id)
      : target.kind === 'boiler' ? boilerSheet({ store, id: target.id, head: sheetHead, roomName: roomName.get(store.boilerCfg.get(target.id).room) })
      : target.kind === 'tv' ? tvSheet({ store, id: target.id, head: sheetHead, toast: (text) => api.toast(text) })
      : target.kind === 'vacuum' ? vacuumSheet({ store, id: target.id, head: sheetHead, clip, toast: (text) => api.toast(text) })
      : target.kind === 'camera' ? cameraSheet({ store, feeds, id: target.id, head: sheetHead, clip, roomName: roomName.get(store.cameraCfg.get(target.id).room), toast: (text) => api.toast(text) })
        : target.kind === 'objeto' ? objetoSheet(target.id)
          : store.lightCfg.get(target.id)?.festive ? festiveSheet(target.id) : lightSheet(target.id);
    sheet.classList.toggle('camera', target.kind === 'camera');
    sheet.classList.toggle('tv', target.kind === 'tv');
    sheet.replaceChildren(...sheetView.nodes);
    // Datos en su sitio: al seleccionar el objeto en 3D (o en la lista),
    // su actual e histórico de hoy viven en su hoja. Solo si una
    // capacidad real los informó con fecha; sin dato, ningún bloque.
    datosNodo = bloqueDatosEnSuSitio(store.datosEnSuSitio(target), textosDatos());
    if (datosNodo) sheet.append(datosNodo);
    sheetView.start?.();
    sheet.scrollTop = 0;
    panel.classList.add('hidden');
    sheet.classList.remove('hidden');
    panel.inert = true;
    sheet.inert = false;
    card.classList.add('detail');
    hideTooltip();
    update();
    fitSheet();
    onFocus(target.kind === 'ac' || target.kind === 'boiler' || target.kind === 'camera' || target.kind === 'vacuum' || target.kind === 'tv' || target.kind === 'objeto' || store.lightCfg.get(target.id)?.festive ? target : { kind: 'room', id: store.lightCfg.get(target.id).room });
  }

  const textosDatos = () => ({
    hoy: t('Today'),
    sinHistorico: t('No history yet'),
    sinCierre: t('no closing recorded'),
    activo: t('On'),
    inactivo: t('Off'),
    unSuceso: t('1 event today'),
    sucesosHoy: t('events today'),
    intervalosHoy: t('Openings today'),
    totalAbierta: t('open in total'),
    minimoHoy: t('low'),
    maximoHoy: t('high'),
    sinApertura: t('no opening recorded'),
    yaAbierta: t('already open at the start of the day'),
    ultimaMuestra: t('last reading'),
    sinConexion: t('Offline'),
    estimado: t('estimated'),
    sinDato: t('no data'),
    unaApertura: t('1 opening today'),
    ahora: t('now'),
  });

  // Si llegan datos nuevos con la hoja abierta (el sondeo nativo), el
  // bloque se repinta en su sitio; si dejan de llegar, se retira.
  function refrescarDatos() {
    if (!ui.sheet) return;
    const nuevo = bloqueDatosEnSuSitio(store.datosEnSuSitio(ui.sheet), textosDatos());
    if (datosNodo && nuevo) datosNodo.replaceWith(nuevo);
    else if (nuevo) sheet.append(nuevo);
    else datosNodo?.remove();
    datosNodo = nuevo;
  }

  function closeSheet() {
    if (!ui.sheet) return false;
    ui.sheet = null;
    datosNodo = null;
    sheetView?.dispose?.();
    sheetView = null;
    sheet.classList.add('hidden');
    panel.classList.remove('hidden');
    panel.inert = false;
    sheet.inert = true;
    card.classList.remove('detail');
    // Sin objeto seleccionado el panel vuelve a su sitio: medio si queda una habitación, vistazo si no.
    if (ui.room === 'all') dockTo('peek'); else dockTo('medium');
    onFocus(ui.room === 'all' ? null : { kind: 'room', id: ui.room });
    update();
    return true;
  }

  // Seleccionar un objeto despliega el panel hasta la altura propia de su hoja (al menos el
  // detente medio), sin pasar del máximo: lo que aún no quepa se desplaza dentro de la hoja.
  function fitSheet() {
    if (ui.sheet && !splitLayout()) {
      const { bottom, height } = sheet.style;
      sheet.style.bottom = 'auto';
      sheet.style.height = 'auto';
      const natural = sheet.offsetHeight + GRABBER_H;
      sheet.style.bottom = bottom;
      sheet.style.height = height;
      setDock(Math.max(dockLimits().medium, natural), 'sheet');
    }
    markMore();
  }
    // `scrolls`: un deslizamiento hacia arriba o abajo en sus deslizadores y panel de color la desplaza (style.css, dom.js).
  const markMore = () => {
    sheet.classList.toggle('more', sheet.scrollHeight - sheet.scrollTop - sheet.clientHeight > 2);
    sheet.classList.toggle('scrolls', isPhone && sheet.scrollHeight > sheet.clientHeight + 2);
  };
  sheet.addEventListener('scroll', markMore, { passive: true });
  new ResizeObserver(markMore).observe(sheet);
  window.addEventListener('resize', () => { if (ui.sheet) fitSheet(); });

  function sheetHead(name, sub, powerBtn) {
    return h('div.sheet-head',
      h('button.round', { 'aria-label': t('Back'), onclick: closeSheet }, icon('back', 19, 2.2)),
      h('div.sheet-title', h('div.sheet-name', name), sub),
      powerBtn);
  }

  function bigNumber(unit) {
    const num = h('span.num');
    const el = h('div.big', num, h('small', unit));
    let shown = null;
    return {
      el,
      set(value, off) {
        el.classList.toggle('off', off);
        if (value === shown) return;
        if (shown !== null) {
          num.classList.remove('tick-up', 'tick-down');
          void num.offsetWidth;
          num.classList.add(value > shown ? 'tick-up' : 'tick-down');
        }
        num.textContent = value;
        shown = value;
      },
    };
  }

  function acSheet(id) {
    const cfg = store.acCfg.get(id);
    const s = () => state.acs[id];
    const set = (patch) => store.setAC(id, patch);
    const sub = h('div.sheet-sub');
    const powerBtn = h('button.round.power', { 'aria-label': t('Power'), onclick: () => { haptic('medium'); set({ on: !s().on }); } }, icon('power', 21, 2.2));
    const big = bigNumber('°C');
    const eco = h('button.toggle-chip', { onclick: () => { haptic('light'); set({ eco: !s().eco }); } }, icon('leaf', 17), t('Eco Mode'), h('span.switch'));
    // El temporizador de apagado automático: una elección de cuánto, o el tiempo que queda y una forma de cancelarlo.
    const timerValue = h('span.timer-value');
    const timer = h('button.toggle-chip.timer-chip', {
      'aria-haspopup': 'menu',
      onclick: () => {
        haptic('light');
        const left = store.timerLeft(id);
        const items = AC_TIMER_STEPS.map((m) => ({ label: formatDuration(m), action: () => { haptic('light'); store.setTimer(id, m); } }));
        if (left) items.push('-', { label: t('Cancel timer'), action: () => { haptic('light'); store.setTimer(id, 0); } });
        timer.classList.add('open');
        openMenu(clip, timer, items, { title: t('Switch off in'), onClose: () => timer.classList.remove('open') });
      },
    }, icon('timer', 17), timerValue);
    const chips = h('div.chips', eco, timer);
    const slider = createSlider({
      min: cfg.min, max: cfg.max, value: s().target, gradient: TEMP_GRADIENT,
      labels: [`${cfg.min}°`, `${cfg.max}°`],
      onInput: (v) => set({ on: true, target: v }),
    });

    const features = () => store.acFeatures(id);
    const option = (key, label, labels, values, iconName) => {
      const value = h('div.option-value');
      let holder = h('span');
      const el = h('button.option', { onclick: () => {
        el.classList.add('open');
        openMenu(clip, el, values().map((v) => ({
          label: labels[v], selected: s()[key] === v, icon: s()[key] === v ? icon('check', 16, 2.4) : null,
          action: () => { haptic('light'); set(key === 'mode' ? { on: true, mode: v } : { [key]: v }); },
        })), { onClose: () => el.classList.remove('open') });
      } }, holder, h('span.corner', icon('down', 15, 2.2)), h('div.option-label', label), value);
      let shown = null;
      return {
        el,
        update() {
          value.textContent = labels[s()[key]];
          const ic = iconName || s().mode;
          if (shown !== ic) {
            const next = icon(ic, 24, 1.6);
            holder.replaceWith(next);
            holder = next;
            shown = ic;
          }
        },
      };
    };

    const mode = option('mode', t('Mode'), MODE_LABEL, () => features().modes, null);
    const fan = option('fan', isPhone ? tc('fan speed', 'Fan') : t('Fan speed'), FAN_LABEL, () => features().fans, 'fan');
    const swing = option('swing', t('Airflow'), SWING_LABEL, () => AC_SWINGS, 'wind');
    const sleepValue = h('div.option-value');
    const sleep = h('button.option', { onclick: () => { haptic('light'); set({ sleep: !s().sleep }); } },
      icon('moon', 24, 1.6), h('span.corner.dot'), h('div.option-label', t('Sleep')), sleepValue);
    const options = h('div.options', mode.el, fan.el, sleep, swing.el);

    return {
      nodes: [
        sheetHead(cfg.name, sub, powerBtn),
        h('div.readout', big.el, chips),
        h('div.slider-row',
          h('button.round', { 'aria-label': t('Cooler'), onclick: () => { haptic('tick'); set({ on: true, target: s().target - 1 }); } }, icon('minus', 18, 2.2)),
          slider.el,
          h('button.round', { 'aria-label': t('Warmer'), onclick: () => { haptic('tick'); set({ on: true, target: s().target + 1 }); } }, icon('plus', 18, 2.2))),
        options,
      ],
      update() {
        const a = s();
        // Un aire real solo muestra los controles para los que tiene función.
        const f = features();
        const shown = [[mode.el, f.modes.length > 0], [fan.el, f.fans.length > 0], [sleep, f.sleep], [swing.el, f.swing]];
        for (const [el, on] of shown) el.hidden = !on;
        eco.hidden = !f.eco;
        const left = store.timerLeft(id);
        timer.classList.toggle('on', Boolean(left));
        timerValue.textContent = left ? t('Off in {time}', { time: formatDuration(left) }) : t('Timer');
        timer.setAttribute('aria-label', left ? t('Timer: off in {time}', { time: formatDuration(left) }) : t('Auto-off timer'));
        options.style.gridTemplateColumns = `repeat(${shown.filter(([, on]) => on).length || 1}, minmax(0, 1fr))`;
        powerBtn.classList.toggle('on', a.on);
        const origenTemp = store.roomTempOrigen?.(id) ?? 'sinDato';
        const textoTemp = origenTemp === 'sinDato' ? t('No data')
          : origenTemp === 'estimada'
            ? t('Room **{temp}°C** (estimated)',
              { temp: formatNumber(a.roomTemp, 1) })
            : t('Room **{temp}°C**', { temp: formatNumber(a.roomTemp, 1) });
        const identidadClima = identidadTexto(store, { kind: 'ac', id }, cfg.name);
        sub.replaceChildren(icon('thermo', 14), ...richText(textoTemp),
          ...(identidadClima ? [` · ${identidadClima}`] : []),
          h('span.live', { style: { background: a.on ? MODE_COLORS[a.mode] : 'rgba(255,255,255,.25)', boxShadow: a.on && !a.idle ? `0 0 8px ${MODE_COLORS[a.mode]}` : 'none' } }));
        big.set(a.target, !a.on);
        slider.set(a.target);
        eco.classList.toggle('on', a.eco);
        mode.update(); fan.update(); swing.update();
        sleep.classList.toggle('active', a.sleep);
        sleepValue.textContent = a.sleep ? t('On') : t('Off');
        // Un valor demasiado largo para su tarjeta (los nombres de modo de algunos idiomas) baja un tamaño.
        for (const v of options.querySelectorAll('.option-value, .option-label')) {
          v.classList.remove('tight');
          if (v.scrollWidth > v.clientWidth + 1) v.classList.add('tight');
        }
      },
    };
  }

  function lightSheet(id) {
    const cfg = store.lightCfg.get(id);
    const s = () => state.lights[id];
    const set = (patch) => store.setLight(id, patch);
    const caps = cfg.capabilities;
    const sub = h('div.sheet-sub');
    const powerBtn = h('button.round.power', { 'aria-label': t('Power'), onclick: () => toggleLight(id) }, icon('power', 21, 2.2));
    const big = bigNumber('%');
    // Un enchufe no tiene porcentaje: enseñar 100 %/0 % sería un dato inventado. Su
    // estado real (encendido/apagado) ya va en el subtítulo de la hoja.
    const nodes = cfg.outlet ? [sheetHead(cfg.name, sub, powerBtn)]
      : [sheetHead(cfg.name, sub, powerBtn), h('div.readout', big.el)];
    const sliders = {};

    if (caps.includes('brightness')) {
      sliders.brightness = createSlider({
        min: 5, max: 100, value: Math.round(s().brightness * 100), gradient: DIM_GRADIENT, detent: 5,
        onInput: (v) => set({ on: true, brightness: v / 100 }),
      });
      nodes.push(h('div.slider-row',
        h('button.round', { 'aria-label': t('Dimmer'), onclick: () => { haptic('tick'); set({ on: true, brightness: s().brightness - 0.1 }); } }, icon('dim', 18)),
        sliders.brightness.el,
        h('button.round', { 'aria-label': t('Brighter'), onclick: () => { haptic('tick'); set({ on: true, brightness: s().brightness + 0.1 }); } }, icon('bright', 18))));
    }
    let kelvinLabel = null;
    if (caps.includes('temp')) {
      kelvinLabel = h('span');
      // El deslizador va del blanco más cálido al más frío que esta lámpara declara
      // (tempMin/tempMax); sin declaración, el rango de siempre.
      const blanco = store.lightFeatures(id);
      sliders.temp = createSlider({
        min: blanco.tempMin, max: blanco.tempMax, step: 100, value: s().temp, gradient: KELVIN_GRADIENT, compact: true, detent: 500,
        onInput: (v) => set({ on: true, temp: v }),
      });
      nodes.push(h('div.field-label', h('span', t('Colour temperature')), kelvinLabel), h('div.slider-row', sliders.temp.el));
    }
    let swatches = [];
    let pad = null;
    let colorLabel = null;
    if (caps.includes('color')) {
      colorLabel = h('span');
      pad = createColorPad({ value: s().color, onInput: (c) => set({ on: true, color: c }) });
      swatches = SWATCHES.map((c) => h('button.swatch', { 'aria-label': t('Colour {hex}', { hex: c }), vars: { '--sw': c }, onclick: () => { haptic('light'); set({ on: true, color: c }); } }));
      nodes.push(h('div.field-label', h('span', t('Colour')), colorLabel), pad.el, h('div.swatches', swatches));
    } else if (cfg.outlet) {
      // Un enchufe solo enciende y apaga: nada de atenuar ni de lámpara.
      nodes.push(h('div.sheet-note', icon('plug', 20), `${roomName.get(cfg.room)} · ${t('Outlet')}`));
    } else {
      nodes.push(h('div.sheet-note', icon(cfg.type, 20),
        isPhone
          ? t('{room} · drag across a light tile to dim it, or tap the lamp in the 3D view to toggle.', { room: roomName.get(cfg.room) })
          : t('{room} · drag across a light tile to dim it, or click the lamp in the 3D view to toggle.', { room: roomName.get(cfg.room) })));
    }

    return {
      nodes,
      update() {
        const l = s();
        powerBtn.classList.toggle('on', l.on);
        sub.replaceChildren(roomName.get(cfg.room), ' · ', h('b', l.on ? t('On') : t('Off')));
        if (!cfg.outlet) big.set(caps.includes('brightness') ? Math.round(l.brightness * 100) : l.on ? 100 : 0, !l.on);
        sliders.brightness?.set(Math.round(l.brightness * 100));
        sliders.temp?.set(l.temp);
        if (kelvinLabel) kelvinLabel.textContent = l.color ? '—' : `${l.temp} K`;
        swatches.forEach((el, i) => el.classList.toggle('selected', l.color?.toLowerCase() === SWATCHES[i]));
        pad?.set(l.color);
        if (colorLabel) colorLabel.textContent = l.color ? l.color.toUpperCase() : t('White');
      },
    };
  }

  // Un árbol de Navidad o una guirnalda: el color de sus bombillas y lo que hacen, su brillo cuando
  // se atenúa, y un camino al editor para el resto de su aspecto (estilo, altura, adornos).
  function festiveSheet(id) {
    const cfg = store.lightCfg.get(id);
    const s = () => state.lights[id];
    const set = (patch) => store.setLight(id, patch);
    const tree = cfg.festive.kind === 'tree';
    const sub = h('div.sheet-sub');
    const powerBtn = h('button.round.power', { 'aria-label': t('Power'), onclick: () => toggleLight(id) }, icon('power', 21, 2.2));
    const paletteLabel = h('span');
    const palettes = FESTIVE_PALETTES.map((p) => h('button.swatch.bulbs', {
      'aria-label': PALETTE_LABEL[p], title: PALETTE_LABEL[p], vars: { '--sw': paletteCss(p), '--glow': PALETTE_COLORS[p][0] },
      onclick: () => { haptic('light'); set({ on: true, palette: p }); },
    }));
    const effects = FESTIVE_EFFECTS.map((e) => h('button.option.effect', {
      'aria-label': EFFECT_LABEL[e],
      onclick: () => { haptic('light'); set({ on: true, effect: e }); },
    }, icon(EFFECT_ICON[e], 24, 1.6), h('span.corner.dot'), h('div.option-label', EFFECT_LABEL[e])));
    const nodes = [sheetHead(cfg.name, sub, powerBtn),
      h('div.field-label', h('span', t('Lights')), paletteLabel), h('div.swatches.palettes', palettes),
      h('div.field-label', h('span', t('Effect'))), h('div.options.effects', effects)];
    let slider = null;
    if (cfg.capabilities.includes('brightness')) {
      slider = createSlider({
        min: 5, max: 100, value: Math.round(s().brightness * 100), gradient: DIM_GRADIENT, detent: 5,
        onInput: (v) => set({ on: true, brightness: v / 100 }),
      });
      nodes.push(h('div.field-label', h('span', t('Brightness'))), h('div.slider-row', slider.el));
    }
    const look = tree ? t('Style, height, colour, baubles and topper are set in the editor.') : t('Style and length are set in the editor.');
    nodes.push(h('div.sheet-note.festive-note', icon(festiveIcon(cfg), 20), h('span', look),
      isNative ? h('button.pill', { onclick: () => post('openEditor', { section: `light:${id}` }) }, icon('edit', 13, 2.2), t('Change the look')) : null));
    return {
      nodes,
      update() {
        const l = s();
        powerBtn.classList.toggle('on', l.on);
        sub.replaceChildren(roomName.get(cfg.room), ' · ', h('b', l.on ? EFFECT_LABEL[l.effect] : t('Off')));
        paletteLabel.textContent = PALETTE_LABEL[l.palette] || '';
        palettes.forEach((el, i) => el.classList.toggle('selected', FESTIVE_PALETTES[i] === l.palette));
        effects.forEach((el, i) => el.classList.toggle('active', FESTIVE_EFFECTS[i] === l.effect));
        slider?.set(Math.round(l.brightness * 100));
      },
    };
  }

  /* ---------- información emergente ---------- */

  function hideTooltip() { tooltip.classList.remove('show'); }

  function showTooltip(hit) {
    if (!hit) { hideTooltip(); return; }
    let name;
    let status;
    let on;
    let color;
    if (hit.kind === 'tv') {
      const s = state.tvs[hit.id];
      name = store.tvCfg.get(hit.id).name;
      // TV por infrarrojos: el estado es estimación de la app y se
      // etiqueta; la identidad declarada acompaña sin repetir el
      // nombre del plano.
      const identidadTV = identidadTexto(store, hit, name);
      status = [identidadTV, tvStatus(s),
        store.tvFeatures(hit.id).estimated ? t('estimated') : null]
        .filter(Boolean).join(' · ');
      on = s.on; color = tvColor(s);
    } else if (hit.kind === 'vacuum') {
      const cfg = store.vacuumCfg.get(hit.id);
      const s = state.vacuums[hit.id];
      name = cfg.name; status = vacuumStatus(s); on = ['cleaning', 'returning'].includes(s.status); color = VACUUM_COLOR[s.status] || VACUUM_COLOR.idle;
    } else if (hit.kind === 'boiler') {
      const cfg = store.boilerCfg.get(hit.id);
      const s = state.boilers[hit.id];
      name = cfg.name; status = boilerStatus(s); on = s.on; color = s.alarm ? '#ff3b4a' : BOILER_COLOR;
    } else if (hit.kind === 'camera') {
      const cfg = store.cameraCfg.get(hit.id);
      const s = state.cameras[hit.id];
      // Identidad en su sitio: nombre del plano y, si la cuenta lo
      // declara, marca y habitación de origen; el estado solo si
      // ya se leyó (sin leer no es «en directo» por defecto) y
      // sin conexión manda sobre cualquier estado guardado.
      const identidad = store.cameraIdentity?.(hit.id);
      const datos = store.datosEnSuSitio(hit);
      name = cfg.name;
      // Identidad preservada: nombre en su cuenta (si el plano la
      // llama de otra manera), marca, habitación y casa, sin
      // repetir lo que ya dice el nombre del plano.
      const origen = [identidad?.name, identidad?.brand,
        identidad?.room, identidad?.home]
        .filter((parte, indice, todas) => parte && parte !== cfg.name
          && todas.indexOf(parte) === indice).join(' · ');
      const estado = s.online === false ? t('Camera offline')
        : !s.leido && !store.isDemoCamera(hit.id) ? t('No data yet')
          : datos?.actual?.texto
            || (s.on ? (s.record ? t('Recording') : tc('camera', 'Live')) : t('Privacy mode'));
      const extras = [];
      if (s.leido && s.tracking === true) extras.push(t('Tracking'));
      if (s.leido && Number.isFinite(s.battery)
        && s.battery >= 0 && s.battery <= 100) {
        extras.push(t('Battery {level}%', { level: Math.round(s.battery) }));
      }
      status = [origen, estado, ...extras].filter(Boolean).join(' · ');
      on = s.online !== false && s.leido && s.on;
      color = s.online === false || !s.leido && !store.isDemoCamera(hit.id) ? '#8a93a7'
        : s.record && s.on ? '#ff4157' : '#4fa8ff';
    } else if (hit.kind === 'objeto') {
      const cfg = store.objetoCfg.get(hit.id);
      const datos = store.datosEnSuSitio(hit);
      name = cfg.name;
      // Al acercarse: identidad del tipo y declarada, y el
      // actual si consta (etiquetado si es estimación, «sin
      // conexión» si es la última lectura y sin marcar
      // encendido/abierto); enlazado sin actual es «sin dato»,
      // no la habitación disfrazada de estado.
      const identidad = identidadObjeto(cfg) || OBJETO_TIPO[cfg.type];
      const identidadDeclarada = identidadTexto(store, hit, cfg.name);
      const sinConexion = datos?.online === false;
      const actual = typeof datos?.actual?.texto === 'string'
        && datos.actual.texto ? datos.actual.texto : null;
      const estadoObjeto = actual
        ? [sinConexion ? t('Offline') : null, actual,
          datos.actual.estimado === true ? t('estimated') : null]
          .filter(Boolean).join(' · ')
        : isLinked(cfg) ? t('No data') : null;
      status = [identidad, identidadDeclarada, estadoObjeto]
        .filter(Boolean).join(' · ');
      on = !sinConexion && datos?.actual?.activo === true;
      // El enchufe encendido va en su verde, como en su hoja;
      // el ámbar es de puerta/sensor abierto o activo.
      color = on
        ? (cfg.type === 'enchufe' || cfg.type === 'regleta'
          ? OUTLET_ON : '#f5a623')
        : '#8a93a7';
    } else if (hit.kind === 'light') {
      const cfg = store.lightCfg.get(hit.id);
      const s = state.lights[hit.id];
      name = cfg.name;
      // Un enchufe como luz conserva su identidad en el 3D.
      status = cfg.outlet
        ? `${t('Outlet')} · ${lightStatus(cfg, s)}`
        : lightStatus(cfg, s);
      on = s.on;
      color = cfg.outlet ? OUTLET_ON : cfg.festive ? (PALETTE_COLORS[s.palette] || PALETTE_COLORS.warm)[0] : css(lightColor(s, tmp));
    } else {
      const cfg = store.acCfg.get(hit.id);
      const s = state.acs[hit.id];
      name = cfg.name;
      const identidadAC = identidadTexto(store, hit, cfg.name);
      status = [identidadAC,
        s.on ? t('{mode} {temp}°', { mode: s.idle ? t('Idle') : MODE_LABEL[s.mode], temp: s.target }) : t('Off'),
        roomTempTexto(store, hit.id, 0)].filter(Boolean).join(' · ');
      on = s.on && !s.idle; color = MODE_COLORS[s.mode];
    }
    tooltip.replaceChildren(h('i.dot'), name, h('span', status));
    tooltip.classList.toggle('on', on);
    tooltip.style.setProperty('--dot', color);
    tooltip.style.left = `${clamp(hit.x, 70, card.clientWidth - 70)}px`;
    tooltip.style.top = `${Math.max(64, hit.y)}px`;
    tooltip.classList.add('show');
  }

  /* ---------- estado derivado ---------- */

  function mood() {
    if (ui.sheet?.kind === 'camera' || ui.sheet?.kind === 'vacuum' || ui.sheet?.kind === 'tv') return NAVY.clone().multiplyScalar(0.7);
    if (ui.sheet?.kind === 'boiler') {
      const b = state.boilers[ui.sheet.id];
      return b.on ? new THREE.Color(BOILER_COLOR).multiplyScalar(0.38) : NAVY.clone().multiplyScalar(0.8);
    }
    if (ui.sheet?.kind === 'ac') {
      const a = state.acs[ui.sheet.id];
      if (!a.on) return NAVY.clone().multiplyScalar(0.8);
      if (a.mode === 'cool' || a.mode === 'heat' || a.mode === 'auto') return acTemperatureColor(a.target, store.acCfg.get(ui.sheet.id));
      return new THREE.Color(MODE_COLORS[a.mode]).multiplyScalar(0.38);
    }
    const sum = new THREE.Color(0, 0, 0);
    let weight = 0;
    for (const cfg of config.lights) {
      const s = state.lights[cfg.id];
      if (!s.on || cfg.outlet) continue; // un enchufe no ilumina la habitación
      const w = (cfg.capabilities.includes('brightness') ? s.brightness : 1) * (cfg.festive ? 0.6 : 1);
      if (cfg.festive) tmp.set((PALETTE_COLORS[s.palette] || PALETTE_COLORS.warm)[0]); else lightColor(s, tmp);
      sum.r += tmp.r * w; sum.g += tmp.g * w; sum.b += tmp.b * w;
      weight += w;
    }
    if (!weight) return NAVY.clone();
    sum.multiplyScalar(0.42 / weight);
    return NAVY.clone().lerp(sum, clamp(weight / 3.5, 0.25, 0.8));
  }

  function update() {
    const lights = Object.values(state.lights);
    const onCount = lights.filter((l) => l.on).length;
    const acsOn = Object.values(state.acs).filter((a) => a.on);
    const boilersOn = Object.values(state.boilers || {}).filter((b) => b.on);
    const anyOn = onCount > 0 || acsOn.length > 0 || boilersOn.length > 0;

    homeSub.replaceChildren(
      h('span.live', { style: anyOn ? {} : { background: 'rgba(255,255,255,.25)', boxShadow: 'none' } }),
      ...richText(onCount ? tn(onCount, '**{n} of {total}** lights on', '**{n} of {total}** lights on', { total: lights.length }) : t('**No** lights on')),
      acsOn.length ? ` · ${t('AC {temp}°', { temp: acsOn[0].target })}` : '',
      boilersOn.length ? ` · ${t('Boiler {temp}°', { temp: boilersOn[0].target })}` : '');
    power.classList.toggle('on', anyOn);

    for (const [id, b] of sceneButtons) b.classList.toggle('active', store.sceneActive(id));
    if (christmas) { christmas.classList.toggle('active', state.festive); christmas.setAttribute('aria-pressed', String(state.festive)); }
    card.classList.toggle('festive', state.festive);
    nieblaBoton.classList.toggle('active', state.modos?.niebla === true);
    nieblaBoton.setAttribute('aria-pressed', String(state.modos?.niebla === true));
    for (const [id, boton] of festividadBotones) {
      const activa = state.modos?.festividad === id;
      boton.classList.toggle('active', activa);
      boton.setAttribute('aria-pressed', String(activa));
    }

    for (const [id, { b, count }] of roomButtons) {
      b.classList.toggle('active', ui.room === id);
      const n = config.lights.filter((l) => (id === 'all' || l.room === id) && state.lights[l.id].on).length;
      count.textContent = n;
      count.classList.toggle('zero', n === 0 || id === 'all');
    }
    for (const [id, { b, count }] of floorButtons) {
      b.classList.toggle('active', ui.level === id);
      b.setAttribute('aria-pressed', String(ui.level === id));
      const n = config.lights.filter((l) => l.level === id && state.lights[l.id].on).length;
      count.textContent = n;
      count.classList.toggle('zero', n === 0);
    }

    const scoped = config.lights.filter(inScope);
    const scopedOn = scoped.filter((l) => state.lights[l.id].on).length;
    listTitle.replaceChildren(h('b', ui.room === 'all' ? t('Whole home') : roomName.get(ui.room)),
      ` · ${tn(scopedOn, '{n} of {total} on', '{n} of {total} on', { total: scoped.length })}`);

    for (const tile of tiles.values()) tile.update();
    sheetView?.update();
    const m = css(mood());
    card.style.setProperty('--mood', m);
  }

  store.on((change) => { update(); if (change.remote) refrescarDatos(); });
  window.addEventListener('keydown', (ev) => {
    if (ev.key !== 'Escape') return;
    if (sheetView?.back?.()) return;
    if (closeSheet()) return;
    if (dockMode !== 'peek' && !splitLayout()) { dockTo('peek'); return; }
    onMenu(null, 'escape');
  });

  layoutTiles();
  update();
  dockTo('peek'); // sin selección, el panel nace colapsado sobre el modelo

  const api = {
    canvas,
    card,
    attach(w) { world = w; card.classList.remove('booting'); levelShown(w.level); },
    /** El modelo fue a otra planta por su cuenta (se eligió una habitación o un dispositivo de ella). */
    levelShown,
    viewMoved(moved) { viewReset.classList.toggle('show', moved); },
    showTooltip,
    openSheet,
    closeSheet,
    selectRoom,
    toggleLight,
    get room() { return ui.room; },
    get dockHeight() { return dockH; },
    /** Un objeto tocado en el modelo (una lámpara) despliega el panel hasta el detente medio. */
    reveal() { dockAtLeast('medium'); },
    /** Colapsa el panel a su vistazo (al ocultarse la vista, sin selección que lo mantenga). */
    collapse() { if (!ui.sheet && ui.room === 'all') dockTo('peek'); },
    /** El desplegable de casas de la cabecera se abrió o se cerró: el cheurón lo refleja. */
    setHomeOpen(open) { home.setAttribute('aria-expanded', String(Boolean(open))); },
    setNotch(x) { card.style.setProperty('--notch-x', `${x}px`); },
    setAgentLive(live) { aiBadge.hidden = !live; },
    /** Cambió dónde empiezan los controles: el panel se recorta a su sitio y una hoja abierta vuelve a ocupar lo que necesita. */
    refit() {
      if (ui.sheet) fitSheet();
      else if (dockMode === 'custom') setDock(dockH, 'custom');
      else dockTo(dockMode);
    },
    /** El escenario y los controles se movieron (un Duo se plegó o se abrió): los controles se asientan en su sitio. */
    relayout() {
      api.refit();
      card.classList.remove('relayout');
      void card.offsetWidth; // reinicia la animación
      card.classList.add('relayout');
      clearTimeout(card.relayoutTimer);
      card.relayoutTimer = setTimeout(() => card.classList.remove('relayout'), 600);
    },
    /** `ai`: algo que hizo un asistente de IA (quién, qué), en vez de un error. */
    toast(text, ai = null) {
      toastEl.replaceChildren(...(ai ? [h('span.toast-ai', icon('sparkles', 13, 2.2), ai), h('span', text)] : [text]));
      toastEl.classList.toggle('ai', Boolean(ai));
      toastEl.classList.add('show');
      clearTimeout(toastEl.timer);
      toastEl.timer = setTimeout(() => toastEl.classList.remove('show'), 3200);
    },
    anchorMenu: clip,
  };
  return api;
}
