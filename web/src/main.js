import { loadRawConfig, normalize, isLinked } from './config.js';
import { createStore } from './store.js';
import { createWorld } from './three/world.js';
import { createPanel } from './ui/panel.js';
import { createAgent } from './agent/tools.js';
import { h, openMenu } from './ui/dom.js';
import { phoneLayout, sameLayout } from './ui/layout.js';
import { icon } from './ui/icons.js';
import { isNative, isPhone, isPad, post, incoming, haptic } from './bridge.js';
import { publishWidgets, runWidgetAction } from './widgets.js';
import { t } from './i18n.js';

const DEMO_PLANS = [
  { id: 'home', name: t('Demo · Apartment') },
  { id: 'studio', name: t('Demo · Studio') },
  { id: 'house', name: t('Demo · House on two floors') },
];
const STAGE_INSETS = [62, 50]; // cabecera arriba, solape del panel abajo

const app = document.getElementById('app');
if (isNative) document.documentElement.classList.add('native');
if (isPhone) document.documentElement.classList.add('ios');
if (isPad) document.documentElement.classList.add('ipad');

// ?safeTop=62&safeBottom=34 sustituye a las áreas seguras de un teléfono al mirar su diseño en un navegador.
for (const edge of ['top', 'bottom']) {
  const px = Number(new URLSearchParams(location.search).get(edge === 'top' ? 'safeTop' : 'safeBottom'));
  if (isPhone && px) document.documentElement.style.setProperty(`--safe-${edge}-preview`, `${px}px`);
}

// Altura de la barra de estado / Dynamic Island en un teléfono; 0 en cualquier otro sitio.
function safeAreaTop() {
  const probe = document.body.appendChild(h('div', { style: { position: 'fixed', paddingTop: 'var(--safe-top-preview, env(safe-area-inset-top, 0px))' } }));
  const top = parseFloat(getComputedStyle(probe).paddingTop) || 0;
  probe.remove();
  return top;
}

function fatal(title, error) {
  console.error(error);
  app.replaceChildren(h('div.fatal', h('h1', title),
    t('The floor plan could not be loaded. Fix the file and reload, or pick another plan from the menu bar icon.'),
    h('code', String(error?.message || error))));
  post('ready', { error: String(error?.message || error) });
}

async function boot() {
  let config;
  let raw;
  try {
    raw = await loadRawConfig();
    config = normalize(structuredClone(raw));
  } catch (error) {
    fatal(t('Could not open this home'), error);
    return;
  }

  const store = createStore(config);
  const linked = [...config.lights, ...config.acs, ...config.vacuums, ...config.tvs].some(isLinked);
  // Nunca inventes un estado inicial para hardware real: él informa del suyo.
  if (!store.restored && !linked) {
    // Primer arranque: empieza con algo que merezca la pena mirar.
    const first = config.scenes.find((s) => s.id === 'cozy') || config.scenes[1] || config.scenes[0];
    if (first) store.applyScene(first.id);
    if (config.acs[0]) store.setAC(config.acs[0].id, { on: true, target: 23 });
  }

  let world;
  const panel = createPanel(app, config, store, {
    onFocus: (target) => world?.focus(target),
    onMenu: (anchor, reason) => {
      if (reason === 'escape') post('close');
      else if (reason === 'agent') post('openAgent');
      else if (reason === 'home') planMenu(anchor); // tocar la casa despliega las casas, también en el iPhone
      else if (isPhone) post('openSettings'); // la sincronización y el inicio de sesión son pantallas nativas ahí
      else planMenu(anchor);
    },
  });

  try {
    world = createWorld(panel.canvas, config, store, {
      level: savedLevel(config),
      onLevel(id) {
        panel.levelShown(id);
        try { localStorage.setItem(levelKey(config), id); } catch { /* modo privado */ }
      },
      onHover: panel.showTooltip,
      onView: panel.viewMoved,
      onPick(target) {
        if (!target) return;
        if (target.kind === 'light') { haptic('light'); store.toggleLight(target.id); }
        else if (['ac', 'camera', 'vacuum', 'tv'].includes(target.kind)) panel.openSheet(target);
        else if (target.kind === 'room') panel.selectRoom(target.id);
      },
    });
  } catch (error) {
    fatal(t('3D view failed to start'), error);
    return;
  }

  panel.attach(world);

  // Un teléfono apila el escenario sobre los controles; uno ancho o plegado (iPhone Duo) puede ponerlos
  // uno junto al otro o separarlos por el pliegue (ui/layout.js). La app nativa informa de
  // el pliegue cada vez que se mueve la bisagra.
  const root = document.documentElement;
  // ?fold=455,0,40,669 sustituye al pliegue de un iPhone Duo medio plegado (x,y,ancho,alto) en un navegador.
  const [fx, fy, fw, fh] = (new URLSearchParams(location.search).get('fold') || '').split(',').map(Number);
  let fold = window.__HOUSE_BOOT__?.fold || (fh ? { x: fx, y: fy, width: fw, height: fh } : null);
  let layout = null;
  let wasWide = innerWidth >= 600;
  function applyLayout() {
    if (!isPhone) return;
    const next = phoneLayout(innerWidth, innerHeight, fold, { pad: isPad });
    const wide = innerWidth >= 600;
    // Abrir un Duo repite el barrido que el panel reproduce al aparecer.
    if (layout && wide && !wasWide) world.intro();
    wasWide = wide;
    if (sameLayout(layout, next)) return;
    const moved = layout && layout.kind !== next.kind;
    layout = next;
    root.classList.toggle('split', next.kind === 'split');
    root.classList.toggle('table', next.kind === 'table');
    for (const [name, px] of [['--split-start', next.start], ['--split-end', next.end]]) {
      if (px == null) root.style.removeProperty(name);
      else root.style.setProperty(name, `${Math.round(px)}px`);
    }
    if (moved) { panel.relayout(); applyInsets(); } else panel.refit();
  }
  incoming.setFold = (rect) => { fold = rect || null; applyLayout(); };
  window.addEventListener('resize', applyLayout);
  applyLayout();

  // En un teléfono la cabecera está más baja (barra de estado) pero más cerca del modelo; con el
  // escenario para él solo (junto a los controles, o sobre el pliegue) nada tapa su pie.
  // Los botones de planta de una casa de varias plantas van bajo el modelo: este sube para dejarlos libres.
  const floorsInset = config.levels.length > 1 ? 44 : 0;
  function applyInsets() {
    if (isPhone) world.setInsets(50 + safeAreaTop(), (layout?.kind === 'stack' ? 36 : 0) + floorsInset);
    else world.setInsets(STAGE_INSETS[0], STAGE_INSETS[1] + floorsInset);
  }
  applyInsets();
  new ResizeObserver(() => (isPhone ? applyInsets() : world.resize())).observe(panel.canvas);

  const show = () => { world.setRunning(true); world.intro(); };
  const hide = () => { world.setRunning(false); };
  incoming.shown = show;
  incoming.hidden = () => { hide(); panel.closeSheet(); if (panel.room !== 'all') panel.selectRoom('all'); };
  incoming.setNotch = (x) => panel.setNotch(x);
  if (isPhone) {
    // Deslizar desde el borde izquierdo vuelve atrás desde una hoja de dispositivo, como en todo iOS
    // (junto al escenario 3D, desde el propio borde izquierdo de la hoja).
    let edge = null;
    window.addEventListener('pointerdown', (ev) => {
      const left = layout?.kind === 'split' ? layout.end : 0;
      edge = ev.clientX >= left && ev.clientX - left < 28 ? { x: ev.clientX, y: ev.clientY } : null;
    }, true);
    window.addEventListener('pointerup', (ev) => {
      const swiped = edge && ev.clientX - edge.x > 56 && Math.abs(ev.clientY - edge.y) < 80;
      edge = null;
      if (swiped && panel.closeSheet()) haptic('light');
    }, true);
    window.addEventListener('pointercancel', () => { edge = null; }, true);
  }
  incoming.applyRemote = (update) => store.applyRemote(update);
  incoming.adopt = (state) => store.adopt(state);
  incoming.share = () => store.share();
  // Widgets y controles: lo que cambiaron mientras la app no estaba se ejecuta aquí, donde
  // llega a los dispositivos; la pulsación de un widget en una lámpara o una escena abre eso en el panel.
  incoming.widget = (actions) => {
    store.source = 'Widget';
    try {
      for (const action of [].concat(actions)) runWidgetAction(store, config, action);
    } finally {
      store.source = null;
    }
  };
  incoming.openDevice = (id) => {
    if (store.acCfg.has(id)) panel.openSheet({ kind: 'ac', id });
    else if (store.cameraCfg.has(id)) panel.openSheet({ kind: 'camera', id });
    else if (store.vacuumCfg.has(id)) panel.openSheet({ kind: 'vacuum', id });
    else if (store.tvCfg.has(id)) panel.openSheet({ kind: 'tv', id });
    else if (store.lightCfg.has(id)) panel.openSheet({ kind: 'light', id });
    else if (config.rooms.some((r) => r.id === id)) { panel.closeSheet(); panel.selectRoom(id); }
  };
  // Acceso IA: las peticiones de un asistente de IA se ejecutan aquí, donde vive el estado de cada dispositivo.
  const agent = createAgent({
    store, config, raw,
    render: (room) => renderShot(config, store, room),
    onAction: ({ client, summary }) => { if (summary) panel.toast(summary, client || t('AI')); },
  });
  incoming.agent = async (request) => {
    store.source = request.client || 'AI'; // las demás vistas dicen quién hizo el cambio
    try {
      return JSON.stringify(await agent.handle(request));
    } finally {
      store.source = null;
    }
  };
  incoming.agentLive = (live) => panel.setAgentLive(Boolean(live));
  panel.setAgentLive(Boolean(window.__HOUSE_BOOT__?.agentLive));
  // 'on', 'off' o 'needsApproval' (encendido, esperando permiso en Ajustes del Sistema).
  let openAtLogin = window.__HOUSE_BOOT__?.openAtLogin || 'off';
  incoming.openAtLogin = (state) => { openAtLogin = state; };

  store.onTimerFired = (id) => {
    const name = store.acCfg.get(id)?.name || id;
    panel.toast(t('{name} switched off: the timer ran out', { name }));
  };
  store.onDeviceError = (id, message) => {
    const name = store.lightCfg.get(id)?.name || store.acCfg.get(id)?.name || store.vacuumCfg.get(id)?.name || store.tvCfg.get(id)?.name || id;
    panel.toast(t('{name}: {message}', { name, message }));
    haptic('error');
  };
  // El bucle se pausa cada vez que la página se oculta; cualquier señal de vida lo reanuda.
  const resume = () => { if (!document.hidden) world.setRunning(true); };
  document.addEventListener('visibilitychange', () => (document.hidden ? hide() : resume()));
  for (const type of ['focus', 'pageshow', 'pointermove', 'pointerdown']) window.addEventListener(type, resume, { passive: true });

  function planMenu(anchor) {
    const current = window.__HOUSE_BOOT__?.plan ?? (new URLSearchParams(location.search).get('plan') || 'home');
    const items = DEMO_PLANS.map((p) => ({
      label: p.name,
      selected: p.id === current,
      icon: p.id === current ? icon('check', 16, 2.4) : null,
      action: () => {
        if (isNative) post('selectPlan', { plan: p.id });
        else location.search = `?plan=${p.id}`;
      },
    }));
    if (window.__HOUSE_BOOT__?.hasCustomPlan) {
      items.unshift({
        label: window.__HOUSE_BOOT__?.customPlanName || t('My home'),
        selected: current === 'custom',
        icon: current === 'custom' ? icon('check', 16, 2.4) : null,
        action: () => post('selectPlan', { plan: 'custom' }),
      });
    }
    // Las casas anteriores también se pueden recuperar desde el desplegable.
    for (const earlier of window.__HOUSE_BOOT__?.earlierHomes ?? []) {
      items.push({
        label: earlier.name,
        action: () => post('restoreEarlier', { id: earlier.id }),
      });
    }
    if (isNative && isPhone) {
      items.push('-',
        { label: t('New home…'), action: () => post('newHome') },
        { label: t('Edit home…'), action: () => post('openEditor') },
        { label: t('Settings…'), action: () => post('openSettings') });
    } else if (isNative) {
      items.push('-',
        { label: t('Edit home…'), action: () => post('openEditor') },
        { label: t('AI access…'), action: () => post('openAgent') },
        { label: t('Load floor plan…'), action: () => post('loadPlan') },
        { label: t('Reveal plan file'), action: () => post('revealPlan') },
        '-',
        {
          label: openAtLogin === 'needsApproval' ? t('Open at login — allow in Settings…') : t('Open at login'),
          icon: openAtLogin === 'on' ? icon('check', 16, 2.4) : null,
          action: () => post('setOpenAtLogin', { on: openAtLogin !== 'on' }),
        },
        { label: t('Settings…'), action: () => post('openSettings') },
        { label: t('Quit House Control'), action: () => post('quit') });
    }
    openMenu(panel.anchorMenu, anchor, items);
  }

  // ⌘, abre la ventana de Ajustes del Mac, como en toda app de Mac (el panel no tiene barra de menús propia).
  if (isNative && !isPhone) {
    window.addEventListener('keydown', (ev) => {
      if (ev.metaKey && ev.key === ',') { ev.preventDefault(); post('openSettings'); }
    });
  }

  const opened = window.__HOUSE_BOOT__?.openDevice || new URLSearchParams(location.search).get('device');
  if (store.acCfg.has(opened)) panel.openSheet({ kind: 'ac', id: opened });
  else if (store.cameraCfg.has(opened)) panel.openSheet({ kind: 'camera', id: opened });
  else if (store.vacuumCfg.has(opened)) panel.openSheet({ kind: 'vacuum', id: opened });
  else if (store.tvCfg.has(opened)) panel.openSheet({ kind: 'tv', id: opened });
  else if (store.lightCfg.has(opened)) panel.openSheet({ kind: 'light', id: opened });

  store.watching = true;
  if (!isNative) show();
  post('ready', { summary: store.summary() });
  post('timers', { timers: store.timers() });
  if (isNative) publishWidgets(config, store);
  window.__house = { store, world, panel, config }; // útil en la consola de desarrollo
}

// La planta de una casa de varias plantas que se miró por última vez, guardada por casa.
const levelKey = (config) => `house.level:${config.name}`;
function savedLevel(config) {
  try { return localStorage.getItem(levelKey(config)); } catch { return null; }
}

// Una imagen fija del modelo 3D para una IA que comprueba su propia edición: un segundo mundo fuera de pantalla
// dibujado una vez y desechado, para que la vista propia del panel quede como está.
async function renderShot(config, store, room) {
  const canvas = h('canvas', { style: { width: '100%', height: '100%', display: 'block' } });
  const holder = h('div', { style: { position: 'fixed', left: '-4000px', top: '0', width: '880px', height: '660px', pointerEvents: 'none' } }, canvas);
  document.body.append(holder);
  let shot;
  try {
    shot = createWorld(canvas, config, store, { onHover() {}, onPick() {} });
    shot.setInsets(0, 0);
    if (room) shot.focus({ kind: 'room', id: room });
    shot.settle(8);
    return canvas.toDataURL('image/jpeg', 0.86);
  } finally {
    shot?.dispose();
    holder.remove();
  }
}

const mode = window.__HOUSE_BOOT__?.mode || new URLSearchParams(location.search).get('mode') || 'panel';
if (mode === 'editor') {
  document.documentElement.classList.add('mode-editor');
  import('./editor/editor.js').then((m) => m.bootEditor(app)).catch((e) => fatal(t('Editor failed to start'), e));
} else if (mode === 'agent') {
  import('./agent/console.js').then((m) => m.bootConsole(app)).catch((e) => fatal(t('AI Access failed to start'), e));
} else if (mode === 'island') {
  document.documentElement.classList.add('mode-island');
  import('./island/island.js').then((m) => m.bootIsland(app)).catch((e) => console.error(e));
} else {
  boot();
}
