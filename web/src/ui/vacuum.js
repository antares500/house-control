// Un robot aspirador en el panel: su tarjeta (dónde está en su día, su batería, un botón para empezarlo
// o pausarlo) y su hoja (limpiar, volver a casa, encontrarlo, una habitación o unas cuantas, aspiración y agua).
import { h, openMenu } from './dom.js';
import { icon } from './icons.js';
import { t, tc, formatNumber, formatDuration } from '../i18n.js';
import { haptic } from '../bridge.js';

// t() conoce el idioma cuando este módulo se carga, así que las etiquetas se traducen una vez, aquí.
export const VACUUM_STATUS = {
  docked: tc('vacuum', 'Docked'), charging: tc('vacuum', 'Charging'), cleaning: tc('vacuum', 'Cleaning'),
  returning: tc('vacuum', 'Going home'), paused: tc('vacuum', 'Paused'), idle: tc('vacuum', 'Stopped'), error: tc('vacuum', 'Needs help'),
};
const FAN_LABEL = { quiet: tc('suction', 'Quiet'), balanced: tc('suction', 'Balanced'), turbo: tc('suction', 'Turbo'), max: tc('suction', 'Max') };
const MOP_LABEL = { off: tc('water', 'Off'), low: tc('water', 'Low'), medium: tc('water', 'Medium'), high: tc('water', 'High') };
// El color de la luz del robot en cada estado, para la tarjeta y la información emergente.
export const VACUUM_COLOR = {
  cleaning: '#4fa8ff', returning: '#4fa8ff', paused: '#ffb21f', idle: '#9aa3b5', docked: '#3ce872', charging: '#3ce872', error: '#ff3b4a',
};
const BUSY = ['cleaning', 'returning'];

const batteryIcon = (v) => (v.status === 'charging' ? 'batteryCharging' : v.battery >= 85 ? 'batteryFull' : v.battery >= 40 ? 'batteryMedium' : v.battery >= 15 ? 'batteryLow' : 'batteryWarning');

/** "Cleaning · 64%", "Docked · 100%", "Offline", o el error. */
export function vacuumStatus(v) {
  if (v.online === false) return t('Offline');
  if (v.error) return v.error;
  return `${VACUUM_STATUS[v.status] || v.status} · ${t('{percent}%', { percent: formatNumber(Math.round(v.battery)) })}`;
}

export function vacuumTile({ store, cfg, open, roomLabel }) {
  const sub = h('div.tile-sub');
  const play = h('button.mini-power.vac-play', {
    'aria-label': t('Start or pause {name}', { name: cfg.name }),
    onclick: (e) => {
      e.stopPropagation();
      haptic('medium');
      const v = store.state.vacuums[cfg.id];
      store.vacuum(cfg.id, { action: v.status === 'cleaning' ? 'pause' : 'clean' });
    },
  });
  const el = h('div.tile.vacuum', { role: 'button', tabindex: 0, 'aria-label': cfg.name, onclick: open },
    h('div.bubble', icon('vacuum', 19)),
    h('div.tile-text', h('div.tile-name', cfg.name), sub),
    play);
  el.addEventListener('keydown', (ev) => { if (ev.key === 'Enter') open(); });
  let shown = null;
  return {
    el, cfg, kind: 'vacuum',
    update() {
      const v = store.state.vacuums[cfg.id];
      el.classList.toggle('on', BUSY.includes(v.status) || v.status === 'paused');
      el.classList.toggle('alert', v.status === 'error' || Boolean(v.error));
      el.classList.toggle('offline', v.online === false);
      el.style.setProperty('--c', VACUUM_COLOR[v.status] || VACUUM_COLOR.idle);
      const where = roomLabel();
      sub.textContent = where ? `${vacuumStatus(v)} · ${where}` : vacuumStatus(v);
      const next = v.status === 'cleaning' ? 'pause' : 'play';
      if (shown !== next) { play.replaceChildren(icon(next, 15, 2.2)); shown = next; }
    },
  };
}

/** La hoja del aspirador `id`. `head` construye la cabecera de la hoja (panel.js), `clip` aloja los menús. */
export function vacuumSheet({ store, id, head, clip, toast }) {
  const cfg = store.vacuumCfg.get(id);
  const s = () => store.state.vacuums[id];
  const f = () => store.vacuumFeatures(id);
  const act = (action, extra = {}) => { haptic('medium'); store.vacuum(id, { action, ...extra }); };

  const sub = h('div.sheet-sub');
  const locate = h('button.round', { 'aria-label': t('Find the vacuum'), title: t('Find the vacuum'),
    onclick: () => { act('locate'); toast(t('{name} is beeping', { name: cfg.name })); } }, icon('locate', 19, 2));
  const battery = h('span.num');
  const batteryIco = h('span.vac-battery-icon');
  const statusText = h('div.vac-status');
  const stats = h('div.vac-stats');

  // Los tres botones grandes: limpiar (o pausar, o seguir), volver a casa, parar.
  const bigButton = (iconName, label, onclick) => {
    const ico = h('span.vac-ico', icon(iconName, 24, 1.6));
    const text = h('div.option-label', label);
    const el = h('button.option.vac-action', { onclick }, ico, text);
    return { el, set(iconNext, labelNext) { ico.replaceChildren(icon(iconNext, 24, 1.6)); text.textContent = labelNext; } };
  };
  const main = bigButton('play', t('Clean'), () => {
    const v = s();
    if (v.status === 'cleaning') act('pause');
    else act('clean', picked.size ? { rooms: [...picked] } : {});
    picked.clear();
  });
  const home = bigButton('dock', t('Go home'), () => act('dock'));
  const stop = bigButton('stop', t('Stop'), () => act('stop'));
  const actions = h('div.options.vac-actions', main.el, home.el, stop.el);

  // Habitaciones: elige una o unas cuantas, y Limpiar limpia solo esas.
  const picked = new Set();
  const roomsBox = h('div.vac-rooms');
  const roomsLabel = h('div.field-label', h('span', t('Rooms')), h('span.vac-rooms-hint'));
  let roomsKey = '';
  const drawRooms = () => {
    const rooms = f().rooms;
    const key = rooms.map((r) => r.id).join();
    if (key !== roomsKey) {
      roomsKey = key;
      roomsBox.replaceChildren(...rooms.map((r) => h('button.pill.vac-room', {
        'data-id': r.id,
        onclick: () => { haptic('light'); if (picked.has(r.id)) picked.delete(r.id); else picked.add(r.id); view.update(); },
      }, r.name)));
    }
    for (const b of roomsBox.children) b.classList.toggle('active', picked.has(b.dataset.id));
    roomsLabel.lastChild.textContent = picked.size ? t('Clean starts with these rooms only') : t('Pick rooms, or clean them all');
    roomsLabel.hidden = roomsBox.hidden = !rooms.length;
  };

  // Aspiración y agua, cada una una tarjeta con un menú.
  const option = (iconName, label, labels, values, key) => {
    const value = h('div.option-value');
    const el = h('button.option', { onclick: () => {
      el.classList.add('open');
      openMenu(clip, el, values().map((v) => ({
        label: labels[v], selected: s()[key] === v, icon: s()[key] === v ? icon('check', 16, 2.4) : null,
        action: () => { haptic('light'); store.vacuum(id, { [key]: v }); },
      })), { onClose: () => el.classList.remove('open') });
    } }, icon(iconName, 24, 1.6), h('span.corner', icon('down', 15, 2.2)), h('div.option-label', label), value);
    return { el, update() { value.textContent = labels[s()[key]] || '—'; } };
  };
  const fan = option('fan', t('Suction'), FAN_LABEL, () => f().fans, 'fan');
  const mop = option('droplet', t('Mopping'), MOP_LABEL, () => f().mops, 'mop');
  const settings = h('div.options.vac-settings', fan.el, mop.el);

  // El mapa actual en solo lectura, solo si la plataforma lo ofrece (Roborock): se
  // pide al tocar el botón y llega con la siguiente lectura; nunca se sondea.
  const MAP_COLORS = ['#4fa8ff', '#3ce872', '#ffb21f', '#ff7ab6', '#9b8cff', '#2dd4bf', '#f97316', '#a3e635', '#38bdf8', '#fb7185'];
  // Las zonas que el mapa ya trae (solo lectura): tipo de bloque Roborock,
  // color y nombre. La pared virtual (10) es una línea; el resto, polígonos.
  // La 6 es la zona que se estaba limpiando al pedir el mapa, no una
  // restricción ni una zona en vivo: el mapa se pide bajo demanda.
  const ZONE_STYLES = {
    6: { color: '#3ce872', label: t('Cleaning zone when the map was requested') },
    9: { color: '#ff3b4a', label: t('No-go zone') },
    10: { color: '#ff3b4a', label: t('Virtual wall') },
    12: { color: '#4fa8ff', label: t('No-mop zone') },
    19: { color: '#ffb21f', label: t('No-carpet zone') },
  };
  const mapLabel = h('div.field-label.vac-map-label', h('span', t('Map')));
  const mapButton = h('button.pill.vac-map-button', {
    onclick: () => { haptic('light'); store.vacuum(id, { map: true }); },
  }, t('Show the map'));
  const mapCanvas = h('canvas.vac-map', { role: 'img', 'aria-label': t('Map') });
  const mapLegend = h('div.vac-map-legend');
  const mapBox = h('div.vac-map-box', mapCanvas, mapLegend);
  let mapKey = '';
  const drawMap = () => {
    const feats = f();
    const map = feats.map;
    mapLabel.hidden = mapBox.hidden = !feats.mapAvailable;
    mapButton.hidden = !feats.mapAvailable;
    mapButton.textContent = map ? t('Update the map') : t('Show the map');
    mapCanvas.hidden = mapLegend.hidden = !map;
    if (!map) return;
    const key = JSON.stringify(map.rows) + JSON.stringify(map.zones || [])
      + JSON.stringify(map.robot || null) + JSON.stringify(map.dock || null)
      + JSON.stringify(map.areas || {}) + JSON.stringify(map.floorAreas || {})
      + JSON.stringify(map.unreadBlocks || {})
      + JSON.stringify(feats.rooms);
    if (key === mapKey) return;
    mapKey = key;
    const rows = map.rows;
    const width = Math.max(...rows.map((r) => r.length));
    mapCanvas.width = width * 4;
    mapCanvas.height = rows.length * 4;
    const ctx = mapCanvas.getContext('2d');
    ctx.clearRect(0, 0, mapCanvas.width, mapCanvas.height);
    // Suelo recorrido sin estancia: '*' sin segmentar y '+' sin clasificar
    // (grises, sin color de habitación que no consta). Sin esto, un mapa
    // sin segmentar salía en blanco.
    const FLOOR_STYLES = {
      '*': { color: '#6b7280', label: t('Unsegmented floor'), areaKey: 'unsegmented' },
      '+': { color: '#9ca3af', label: t('Unclassified floor'), areaKey: 'unclassified' },
    };
    const colorOf = (ch) => FLOOR_STYLES[ch]?.color
      || MAP_COLORS[Math.max(0, (map.segments || '').indexOf(ch)) % MAP_COLORS.length];
    rows.forEach((row, y) => {
      let x = 0;
      while (x < row.length) {
        const ch = row[x];
        let end = x + 1;
        while (end < row.length && row[end] === ch) end++;
        if (ch !== '.') { ctx.fillStyle = colorOf(ch); ctx.fillRect(x * 4, y * 4, (end - x) * 4, 4); }
        x = end;
      }
    });
    // Encima del suelo, las zonas en solo lectura: relleno translúcido
    // con borde, y la pared virtual como línea. Sin zonas, no se pinta nada.
    const zones = (map.zones || []).filter((z) => ZONE_STYLES[z.type] && z.points?.length >= 2);
    for (const zone of zones) {
      const { color } = ZONE_STYLES[zone.type];
      ctx.beginPath();
      zone.points.forEach(([x, y], i) => (i ? ctx.lineTo(x * 4, y * 4) : ctx.moveTo(x * 4, y * 4)));
      if (zone.type === 10) {
        ctx.strokeStyle = color;
        ctx.lineWidth = 2;
        ctx.stroke();
      } else {
        ctx.closePath();
        ctx.globalAlpha = 0.35;
        ctx.fillStyle = color;
        ctx.fill();
        ctx.globalAlpha = 1;
        ctx.strokeStyle = color;
        ctx.lineWidth = 1.5;
        ctx.stroke();
      }
    }
    // Robot y base tal como venían en el mapa pedido (no es una posición en
    // vivo: el mapa se pide al tocar el botón y no se sondea).
    const marker = (point, draw) => {
      if (!Array.isArray(point) || point.length < 2) return false;
      draw(point[0] * 4, point[1] * 4);
      return true;
    };
    const hasDock = marker(map.dock, (x, y) => {
      ctx.fillStyle = '#111827';
      ctx.strokeStyle = '#ffffff';
      ctx.lineWidth = 1.5;
      ctx.fillRect(x - 4, y - 4, 8, 8);
      ctx.strokeRect(x - 4, y - 4, 8, 8);
    });
    const hasRobot = marker(map.robot, (x, y) => {
      ctx.beginPath();
      ctx.arc(x, y, 5, 0, Math.PI * 2);
      ctx.fillStyle = '#ffffff';
      ctx.fill();
      ctx.strokeStyle = '#111827';
      ctx.lineWidth = 2;
      ctx.stroke();
      ctx.beginPath();
      ctx.arc(x, y, 2, 0, Math.PI * 2);
      ctx.fillStyle = '#111827';
      ctx.fill();
    });
    const names = new Map(feats.rooms.map((r) => [String(r.id), r.name]));
    const seen = [...new Set(rows.join(''))].filter((ch) => ch !== '.');
    const legendItem = (color, label) => {
      const dot = h('span.vac-map-dot');
      dot.style.background = color;
      return h('span.vac-map-room', dot, label);
    };
    const zoneTypes = [...new Set(zones.map((z) => z.type))];
    // Superficie de suelo segmentado por estancia, si el mapa la trae: es lo
    // que el robot ha segmentado, no la superficie real de la habitación.
    const roomLabel = (ch) => {
      const suelo = FLOOR_STYLES[ch];
      if (suelo) {
        const area = map.floorAreas?.[suelo.areaKey];
        return typeof area === 'number' && area > 0
          ? t('{name} · {area} m² on the map', { name: suelo.label, area: formatNumber(area, area < 10 ? 1 : 0) })
          : suelo.label;
      }
      const id = String((map.segments || '').indexOf(ch));
      const name = names.get(id) || id;
      const area = map.areas?.[id];
      return typeof area === 'number' && area > 0
        ? t('{name} · {area} m² segmented', { name, area: formatNumber(area, area < 10 ? 1 : 0) })
        : name;
    };
    // Bloques del mapa que esta versión aún no sabe interpretar
    // (camino, obstáculos, alfombras…): se anuncian con su tipo tal
    // cual, sin inventar qué son, en vez de fingir que el mapa no
    // traía nada más.
    const unread = Object.entries(map.unreadBlocks || {})
      .filter(([, n]) => typeof n === 'number' && n > 0)
      .sort(([a], [b]) => Number(a) - Number(b))
      .map(([type, n]) => (n > 1 ? `${type} (×${n})` : type));
    mapLegend.replaceChildren(
      ...seen.map((ch) => legendItem(colorOf(ch), roomLabel(ch))),
      ...(unread.length ? [legendItem('#9aa3b5',
        t('Map parts this version cannot show yet (types {types})',
          { types: unread.join(', ') }))] : []),
      ...zoneTypes.map((type) => legendItem(ZONE_STYLES[type].color, ZONE_STYLES[type].label)),
      ...(hasRobot ? [legendItem('#ffffff', t('Robot when the map was requested'))] : []),
      ...(hasDock ? [legendItem('#111827', t('Charging dock'))] : []),
    );
  };

  const nodes = [
    head(cfg.name, sub, locate),
    h('div.readout.vac-readout', h('div.big', batteryIco, battery, h('small', '%')), h('div.vac-side', statusText, stats)),
    actions,
    roomsLabel, roomsBox,
    settings,
    mapLabel, mapButton, mapBox,
  ];

  const view = {
    nodes,
    update() {
      const v = s();
      const feats = f();
      sub.replaceChildren(icon('vacuum', 14), ` ${VACUUM_STATUS[v.status] || ''}`,
        h('span.live', { style: { background: VACUUM_COLOR[v.status] || VACUUM_COLOR.idle, boxShadow: BUSY.includes(v.status) ? `0 0 8px ${VACUUM_COLOR[v.status]}` : 'none' } }));
      battery.textContent = formatNumber(Math.round(v.battery));
      batteryIco.replaceChildren(icon(batteryIcon(v), 22, 1.8));
      statusText.textContent = v.online === false ? t('Offline')
        : v.error ? (v.status === 'error' ? v.error : `${VACUUM_STATUS[v.status] || ''} · ${v.error}`)
        : VACUUM_STATUS[v.status] || '';
      statusText.classList.toggle('alert', v.status === 'error' || Boolean(v.error));
      stats.textContent = v.area || v.time
        ? t('{area} m² · {time}', { area: formatNumber(v.area, v.area < 10 ? 1 : 0), time: formatDuration(Math.max(1, Math.round(v.time))) }) : '';
      const cleaning = v.status === 'cleaning';
      main.set(cleaning ? 'pause' : 'play', cleaning ? t('Pause') : v.status === 'paused' ? t('Carry on') : picked.size ? t('Clean rooms') : t('Clean'));
      main.el.classList.toggle('active', cleaning);
      home.el.classList.toggle('active', v.status === 'returning');
      home.el.disabled = v.status === 'docked' || v.status === 'charging' || v.status === 'returning';
      stop.el.hidden = !feats.stop;
      stop.el.disabled = !BUSY.includes(v.status) && v.status !== 'paused';
      actions.style.gridTemplateColumns = `repeat(${feats.stop ? 3 : 2}, minmax(0, 1fr))`;
      locate.hidden = !feats.locate;
      fan.el.hidden = !feats.fans.length;
      mop.el.hidden = !feats.mops.length;
      settings.hidden = fan.el.hidden && mop.el.hidden;
      settings.style.gridTemplateColumns = `repeat(${(!fan.el.hidden) + (!mop.el.hidden) || 1}, minmax(0, 1fr))`;
      fan.update(); mop.update();
      drawRooms();
      drawMap();
    },
  };
  return view;
}
