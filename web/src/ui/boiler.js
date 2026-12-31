// Una caldera en el panel: su tarjeta (estado, consigna y encendido con
// confirmación) y su hoja (consigna con deslizador y el mismo encendido).
// Encender una caldera es una acción sensible —como en la app nativa con
// 4HEAT—: el primer toque arma el botón y el segundo confirma; apagar es
// directo, sin preguntar.
import { h, createSlider } from './dom.js';
import { icon } from './icons.js';
import { t, formatNumber } from '../i18n.js';
import { haptic } from '../bridge.js';
import { BOILER_COLOR } from '../three/boiler.js';

export { BOILER_COLOR };

/** «Calentando · 21°», «Apagada», «Sin conexión» o la alarma. */
export function boilerStatus(s) {
  if (s.online === false) return t('Offline');
  if (s.alarm) return t('Alarm — check the boiler');
  return s.on ? t('Heating · {temp}°', { temp: formatNumber(s.target) }) : t('Off');
}

// El botón de encendido con confirmación en dos toques. `render` repinta su
// aspecto según el estado y si está armado esperando la confirmación.
function powerButton(store, cfg, { className, size }) {
  let armed = false;
  let timer = 0;
  const el = h(`button.${className}`, {
    'aria-label': t('{name} power', { name: cfg.name }),
    onclick: (e) => {
      e.stopPropagation();
      const s = store.state.boilers[cfg.id];
      if (s.on) {
        armed = false;
        clearTimeout(timer);
        haptic('medium');
        store.setBoiler(cfg.id, { on: false });
        return;
      }
      if (!armed) {
        // Primer toque: pregunta, no enciende.
        armed = true;
        haptic('medium');
        el.classList.add('armed');
        el.title = t('Tap again to switch the boiler on');
        el.setAttribute('aria-label', t('Switch {name} on? Tap again to confirm', { name: cfg.name }));
        timer = setTimeout(() => { armed = false; el.classList.remove('armed'); el.title = ''; }, 4000);
        return;
      }
      armed = false;
      clearTimeout(timer);
      el.classList.remove('armed');
      el.title = '';
      haptic('medium');
      store.setBoiler(cfg.id, { on: true });
    },
  }, icon('power', size, 2.2));
  return {
    el,
    update() {
      const s = store.state.boilers[cfg.id];
      el.classList.toggle('on', s.on);
      if (s.on && armed) { armed = false; el.classList.remove('armed'); }
    },
  };
}

export function boilerTile({ store, cfg, open, roomLabel }) {
  const sub = h('div.tile-sub');
  const value = h('div.value');
  const power = powerButton(store, cfg, { className: 'mini-power', size: 16 });
  // Subir o bajar la consigna no enciende la caldera por sí solo: encender
  // sigue pidiendo su confirmación expresa.
  const step = (d) => (e) => {
    e.stopPropagation();
    haptic('tick');
    store.setBoiler(cfg.id, { target: store.state.boilers[cfg.id].target + d });
  };
  const el = h('div.tile.boiler', { role: 'button', tabindex: 0, 'aria-label': cfg.name, onclick: open },
    h('div.bubble', icon('boiler', 19)),
    h('div.tile-text', h('div.tile-name', cfg.name), sub),
    h('div.stepper',
      h('button', { 'aria-label': t('Cooler'), onclick: step(-1) }, icon('minus', 15, 2.2)),
      value,
      h('button', { 'aria-label': t('Warmer'), onclick: step(1) }, icon('plus', 15, 2.2))),
    power.el);
  el.addEventListener('keydown', (ev) => { if (ev.key === 'Enter') open(); });
  return {
    el, cfg, kind: 'boiler',
    update() {
      const s = store.state.boilers[cfg.id];
      el.classList.toggle('on', s.on);
      el.classList.toggle('alert', s.alarm === true);
      el.classList.toggle('offline', s.online === false);
      el.style.setProperty('--c', s.alarm ? '#ff3b4a' : BOILER_COLOR);
      value.textContent = `${formatNumber(s.target)}°`;
      const where = roomLabel();
      sub.textContent = where ? `${boilerStatus(s)} · ${where}` : boilerStatus(s);
      power.update();
    },
  };
}

/** La hoja de la caldera `id`. `head` construye la cabecera de la hoja (panel.js). */
export function boilerSheet({ store, id, head, roomName }) {
  const cfg = store.boilerCfg.get(id);
  const s = () => store.state.boilers[id];
  const sub = h('div.sheet-sub');
  const power = powerButton(store, cfg, { className: 'round power', size: 21 });
  const big = h('span.num');
  const note = h('div.sheet-note');
  const slider = createSlider({
    min: cfg.min, max: cfg.max, value: s().target,
    gradient: 'linear-gradient(90deg, #58b4f5 0%, #f3e2c0 45%, #f6a54a 75%, #f0762c 100%)',
    labels: [`${cfg.min}°`, `${cfg.max}°`],
    // Mover la consigna no enciende: solo fija a cuánto calentará.
    onInput: (v) => store.setBoiler(id, { target: v }),
  });
  const nodes = [
    head(cfg.name, sub, power.el),
    h('div.readout', h('div.big', big, h('small', '°C'))),
    h('div.slider-row',
      h('button.round', { 'aria-label': t('Cooler'), onclick: () => { haptic('tick'); store.setBoiler(id, { target: s().target - 1 }); } }, icon('minus', 18, 2.2)),
      slider.el,
      h('button.round', { 'aria-label': t('Warmer'), onclick: () => { haptic('tick'); store.setBoiler(id, { target: s().target + 1 }); } }, icon('plus', 18, 2.2))),
    note,
  ];
  return {
    nodes,
    update() {
      const v = s();
      power.update();
      big.textContent = formatNumber(v.target);
      big.parentElement.classList.toggle('off', !v.on);
      slider.set(v.target);
      sub.replaceChildren(icon('boiler', 14), ` ${roomName} · `, h('b', boilerStatus(v)),
        h('span.live', { style: { background: v.alarm ? '#ff3b4a' : v.on ? BOILER_COLOR : 'rgba(255,255,255,.25)', boxShadow: v.on || v.alarm ? `0 0 8px ${v.alarm ? '#ff3b4a' : BOILER_COLOR}` : 'none' } }));
      note.replaceChildren(icon(v.alarm ? 'alert' : 'heat', 20),
        h('span', v.alarm ? t('The boiler reports an alarm. Check it before switching it on again.')
          : v.on ? t('Heating to {temp}°C. Tap power to switch it off.', { temp: formatNumber(v.target) })
            : t('Off. Switching a boiler on asks first: tap power twice to confirm.')));
    },
  };
}
