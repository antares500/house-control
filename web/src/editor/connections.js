// Las "Conexiones" del editor: las plataformas de hogar inteligente a las que House Control puede vincular las
// lámparas, aires y robots aspiradores del plano (Smart Life, Home Assistant, Philips Hue, Homebridge, Roborock,
// Apple Home), las pantallas que conectan cada una, y los selectores que vinculan un elemento del plano a uno de
// sus dispositivos.
import { h } from '../ui/dom.js';
import { icon } from '../ui/icons.js';
import { isNative, call } from '../bridge.js';
import { SERVICES, linkOf, streamOf } from '../config.js';
import { t, tn, lang, locale } from '../i18n.js';

const ORDER = ['smartlife', 'homeassistant', 'hue', 'homebridge', 'roborock', 'tv', 'homekit'];
const LOOK = {
  smartlife: { icon: 'plug', tint: '#ff7a3d', blurb: t('Tuya, Smart Life and the many brands built on them') },
  homeassistant: { icon: 'homeassistant', tint: '#18bcf2', blurb: t('Everything it runs: Zigbee, Matter, Nest, Xiaomi, Sonoff…') },
  hue: { icon: 'bulb', tint: '#c38bff', blurb: t('A Hue Bridge on this network. No account needed') },
  homebridge: { icon: 'homebridge', tint: '#8f6bff', blurb: t('Every accessory its plugins bring: Govee, Xiaomi, Nest, Sonoff…') },
  roborock: { icon: 'vacuum', tint: '#3ec7a0', blurb: t('Roborock robot vacuums, through your Roborock app account') },
  tv: { icon: 'tv', tint: '#ff5a7a', blurb: t('Android TV and Google TV, Samsung, LG, Roku and Chromecast, straight over your Wi-Fi') },
  homekit: { icon: 'home', tint: '#ffb340', blurb: t('HomeKit and Matter accessories, through your iPhone') },
};
const KIND_TITLES = {
  light: t('Lights and plugs'), ac: t('Air conditioners'), boiler: t('Boilers'), camera: t('Cameras'), vacuum: t('Robot vacuums'), tv: t('TVs'), sensor: t('Temperature sensors'), contact: t('Contact sensors'), button: t('Switches and buttons'),
};
// Lo que puede hacer una lámpara, tal como lo nombra la nota tras vincular una.
const CAPABILITY_LABEL = { brightness: t('brightness'), temp: t('white temperature'), color: t('colour') };

export function createConnections({ rerender, toast, usedBy, onOpen }) {
  const boot = window.__HOUSE_BOOT__ || {};
  const state = {
    info: boot.services || {},
    devices: null,
    errors: {},
    loading: false,
    found: {},       // servicio -> servidores / Bridges descubiertos
    scanning: {},
    pairing: null,   // { host, until } mientras se espera el botón Hue
  };

  // Las plataformas que ofrece esta app: las lista el lado nativo (la edición del App Store del iPhone
  // no tiene Smart Life). Un navegador normal las muestra todas.
  const offered = () => (isNative && boot.services ? ORDER.filter((id) => id in state.info) : ORDER);
  const connected = (id) => Boolean(state.info[id]?.connected);
  const anyConnected = () => offered().some(connected);
  const devicesOf = (id) => (state.devices || []).filter((d) => d.service === id);

  async function refreshInfo() {
    if (!isNative) return;
    try { state.info = await call('services.info'); } catch { /* quédate con lo que teníamos */ }
  }

  async function load({ quiet = false } = {}) {
    if (!isNative || !anyConnected()) { state.devices = null; rerender(); return; }
    state.loading = true;
    if (!quiet) rerender();
    try {
      const r = await call('devices.all');
      state.devices = r.devices;
      state.errors = r.errors || {};
    } catch (e) {
      state.errors = { all: e.message };
    }
    state.loading = false;
    rerender();
  }

  // El Mac envía esto cuando el iPhone enlazado mandó sus dispositivos de Apple Home.
  window.house = window.house || {};
  window.house.servicesChanged = (info) => { state.info = info; load({ quiet: true }); };

  /* ---------- barra lateral ---------- */

  function sidebarRow(active, select) {
    const n = offered().filter(connected).length;
    return h(`button.row.tuya-row${active ? '.active' : ''}`, { onclick: select },
      icon('link', 15), h('span.row-name', t('Connections')),
      h(`span.pill${n ? '.on' : ''}`, n ? tn(n, '{n} connected', '{n} connected') : t('Demo mode')));
  }

  /* ---------- resumen ---------- */

  function tile(id, size = 34) {
    return h('span.svc-tile', { vars: { '--tint': LOOK[id].tint, '--size': `${size}px` } }, icon(LOOK[id].icon, Math.round(size * 0.52), 2));
  }

  function statusText(id) {
    const info = state.info[id] || {};
    if (id === 'homekit' && info.remote) {
      if (!info.connected) return t('Set up on your iPhone');
      return info.from ? tn(info.count, '{n} device from {device}', '{n} devices from {device}', { device: info.from })
        : tn(info.count, '{n} device from your iPhone', '{n} devices from your iPhone');
    }
    if (!info.connected) return t('Not connected');
    if ((id === 'homebridge' && info.expired) || (id === 'roborock' && info.needsSignIn)) return t('Sign in again');
    const count = devicesOf(id).length;
    if (id === 'tv') return tn(info.tvs?.length || 0, '{n} TV paired', '{n} TVs paired');
    const name = ['homeassistant', 'hue', 'homebridge'].includes(id) ? info.name : id === 'smartlife' ? info.account
      : id === 'roborock' ? info.nickname || info.email : '';
    return [name, state.devices ? tn(count, '{n} device', '{n} devices') : null].filter(Boolean).join(' · ') || t('Connected');
  }

  function overview() {
    if (anyConnected() && !state.devices && !state.loading) setTimeout(() => load(), 0);
    return [
      h('div.svc-cards', offered().map((id) => h('button.svc-card', { onclick: () => onOpen(id) },
        tile(id),
        h('div.svc-text', h('b', SERVICES[id].name), h('span', LOOK[id].blurb)),
        h(`span.svc-status${connected(id) ? '.on' : ''}`, connected(id) ? icon('ok', 13, 2.4) : null, statusText(id))))),
      h('p.note', t('Lamps and ACs stay simulated until you link them: pick one on the plan, then choose its device under “Real device”. One home can mix them all.')),
      isNative ? null : h('p.note.bad', t('Connecting works inside the House Control app (this is the browser preview).')),
    ];
  }

  /* ---------- piezas compartidas ---------- */

  const section = (title, ...nodes) => h('section.block', h('h3', title), nodes);

  function deviceList(id) {
    if (state.loading) return h('p.note.busy', icon('spinner', 13), t('Asking for the devices…'));
    if (state.errors[id]) return h('p.note.bad', state.errors[id]);
    const list = devicesOf(id);
    if (!state.devices) return null;
    if (!list.length) {
      return h('p.note', id === 'roborock' ? t('Connected, but no robot vacuums were found in this account.')
        : t('Connected, but no lamps, air conditioners or temperature sensors were found.'));
    }
    const used = usedBy();
    // Un sensor de contacto (capacidad «contact», p. ej. el Secure de Hue) es sensor de
    // solo lectura, no un termómetro: su grupo va aparte para no llamarlo de temperatura.
    // Igual un interruptor/botón/dial (capacidad «button», p. ej. Hue): dato en solo
    // lectura con su último evento y batería, grupo propio y fuera del termómetro.
    const esContacto = (d) => d.kind === 'sensor' && d.capabilities?.includes('contact');
    const esBoton = (d) => d.kind === 'sensor' && d.capabilities?.includes('button') && !esContacto(d);
    const groups = ['light', 'ac', 'boiler', 'camera', 'vacuum', 'tv', 'sensor', 'contact', 'button']
      .map((kind) => [kind, list.filter((d) => kind === 'contact' ? esContacto(d)
        : kind === 'button' ? esBoton(d)
        : d.kind === kind && !esContacto(d) && !esBoton(d))])
      .filter(([, l]) => l.length);
    return h('div.devices-list', groups.map(([kind, items]) => [
      h('h3', `${KIND_TITLES[kind]} · ${items.length}`),
      items.map((d) => h('div.device',
        h(`span.dot${d.online ? '.on' : ''}`, { title: d.online ? t('Online') : t('Offline') }),
        h('div', h('b', d.name), h('span', [d.room, d.detail].filter(Boolean).join(' · ') || d.id)),
        used.get(`${d.service}|${d.id}`) ? h('span.pill.on', used.get(`${d.service}|${d.id}`)) : null)),
    ]));
  }

  function connectedHeader(id, title, name, line) {
    return section(title,
      h('div.device', h('span.dot.on'), h('div', h('b', name), h('span', line))),
      h('div.fields',
        h('button.btn', { onclick: () => load() }, t('Refresh devices')),
        h('button.btn', { onclick: () => disconnect(id) }, t('Disconnect'))));
  }

  async function disconnect(id) {
    try {
      state.info = await call('service.disconnect', { service: id });
      state.devices = state.devices?.filter((d) => d.service !== id) ?? null;
      toast(t('{service} disconnected', { service: SERVICES[id].name }));
    } catch (e) { toast(e.message, true); }
    rerender();
  }

  async function scan(id) {
    if (!isNative || state.scanning[id]) return;
    state.scanning[id] = true;
    rerender();
    try {
      state.found[id] = (await call('services.discover', { service: id })).found;
    } catch { state.found[id] = []; }
    state.scanning[id] = false;
    rerender();
  }

  /* ---------- Home Assistant ---------- */

  const ha = { url: '', token: '', error: null, busy: false };

  function homeAssistant() {
    const info = state.info.homeassistant || {};
    if (info.connected) {
      if (!state.devices && !state.loading) setTimeout(() => load(), 0);
      return [connectedHeader('homeassistant', t('Server'), info.name, [info.url, info.version && t('version {version}', { version: info.version })].filter(Boolean).join(' · ')),
        deviceList('homeassistant')];
    }
    if (!state.found.homeassistant && !state.scanning.homeassistant) setTimeout(() => scan('homeassistant'), 0);
    const url = h('input', { type: 'url', spellcheck: 'false', autocorrect: 'off', placeholder: 'http://homeassistant.local:8123', value: ha.url });
    const token = h('input', { type: 'password', autocomplete: 'off', placeholder: t('Long-lived access token'), value: ha.token });
    const ready = () => isNative && !ha.busy && ha.url.trim() && ha.token.trim();
    url.addEventListener('input', () => { ha.url = url.value; button.disabled = !ready(); });
    token.addEventListener('input', () => { ha.token = token.value; button.disabled = !ready(); });
    const connect = async () => {
      ha.busy = true; ha.error = null; rerender();
      try {
        state.info = await call('homeassistant.connect', { url: ha.url, token: ha.token });
        ha.token = '';
        toast(t('Connected to {name}', { name: state.info.homeassistant?.name || 'Home Assistant' }));
        await load();
      } catch (e) { ha.error = e.message; }
      ha.busy = false;
      rerender();
    };
    const button = h('button.btn.primary.wide', { onclick: connect, disabled: !ready() }, ha.busy ? t('Connecting…') : t('Connect'));
    const found = state.found.homeassistant || [];
    return [
      section(t('On your network'),
        state.scanning.homeassistant ? h('p.note.busy', icon('spinner', 13), t('Looking for Home Assistant…'))
          : found.length ? found.map((s) => h('div.device',
            h('span.dot.on'), h('div', h('b', s.name), h('span', [s.url, s.version && t('version {version}', { version: s.version })].filter(Boolean).join(' · '))),
            h('button.btn', { onclick: () => { ha.url = s.url; rerender(); } }, ha.url === s.url ? t('Selected') : t('Use'))))
            : h('p.note', t('None found by itself. Type its address below.')),
        state.scanning.homeassistant ? null : h('button.btn.link', { onclick: () => scan('homeassistant') }, icon('radar', 13), t('Look again'))),
      section(t('Connect'),
        h('label.field', h('span', t('Address')), url),
        h('label.field', h('span', t('Access token')), token),
        h('ol.steps',
          h('li', t('In Home Assistant, open your profile (your name at the bottom left) → Security.')),
          h('li', t('Under “Long-lived access tokens” press Create token, name it “House Control”, copy it here.'))),
        button,
        ha.error ? h('p.note.bad', ha.error) : null,
        h('p.note', t('The token stays on this Mac (and goes to the iPhones you paired, over their encrypted link). Lights, switches, climate devices and temperature sensors appear here.'))),
    ];
  }

  /* ---------- Philips Hue ---------- */

  let pairTimer = 0;
  function stopPairing() { clearInterval(pairTimer); pairTimer = 0; state.pairing = null; }

  function pairHue(bridge) {
    stopPairing();
    state.pairing = { ...bridge, until: Date.now() + 60_000, error: null };
    const attempt = async () => {
      if (!state.pairing) return;
      if (Date.now() > state.pairing.until) {
        state.pairing.error = t('Nobody pressed the button in time. Try again.');
        clearInterval(pairTimer);
        rerender();
        return;
      }
      try {
        const r = await call('hue.pair', { host: bridge.host, bridgeId: bridge.bridgeId, name: bridge.name });
        if (r.waiting) { rerender(); return; }
        stopPairing();
        state.info = r;
        toast(state.info.hue?.name ? t('Paired with {name}', { name: state.info.hue.name }) : t('Paired with the Hue Bridge'));
        await load();
      } catch (e) {
        if (state.pairing) state.pairing.error = e.message;
        clearInterval(pairTimer);
      }
      rerender();
    };
    attempt();
    pairTimer = setInterval(attempt, 2000);
    rerender();
  }

  const hueManual = { host: '' };

  function hue() {
    const info = state.info.hue || {};
    if (info.connected) {
      if (!state.devices && !state.loading) setTimeout(() => load(), 0);
      return [connectedHeader('hue', t('Bridge'), info.name, [info.host, info.bridgeId].filter(Boolean).join(' · ')),
        deviceList('hue')];
    }
    if (state.pairing) {
      const left = Math.max(0, Math.ceil((state.pairing.until - Date.now()) / 1000));
      return [section(t('Pairing'),
        h('div.press',
          h('div.press-button', h('span')),
          h('div', h('b', t('Press the round button on the bridge')),
            h('span', state.pairing.error || `${state.pairing.name || state.pairing.host} · ${t('waiting {seconds} s', { seconds: left })}`))),
        h('div.fields',
          state.pairing.error ? h('button.btn', { onclick: () => pairHue(state.pairing) }, t('Try again')) : null,
          h('button.btn', { onclick: () => { stopPairing(); rerender(); } }, t('Cancel'))),
        h('p.note', t('The big button on top of the Hue Bridge lets one app in for 30 seconds. House Control keeps the key it gets, on this Mac.')))];
    }
    if (!state.found.hue && !state.scanning.hue) setTimeout(() => scan('hue'), 0);
    const found = state.found.hue || [];
    const host = h('input', { type: 'text', spellcheck: 'false', autocorrect: 'off', placeholder: t('e.g. {example}', { example: '192.168.1.20' }), value: hueManual.host });
    const pairButton = h('button.btn.wide', { onclick: () => pairHue({ host: hueManual.host.trim(), name: 'Hue Bridge' }), disabled: !isNative || !hueManual.host.trim() }, t('Pair'));
    host.addEventListener('input', () => { hueManual.host = host.value; pairButton.disabled = !isNative || !host.value.trim(); });
    return [
      section(t('On your network'),
        state.scanning.hue ? h('p.note.busy', icon('spinner', 13), t('Looking for Hue Bridges…'))
          : found.length ? found.map((b) => h('div.device',
            h('span.dot.on'), h('div', h('b', b.name), h('span', [b.host, b.bridgeId].filter(Boolean).join(' · '))),
            h('button.btn.primary', { onclick: () => pairHue(b), disabled: !isNative }, t('Pair'))))
            : h('p.note', t('No bridge found by itself. Type its address below (the Hue app shows it under Settings → My Hue system).')),
        state.scanning.hue ? null : h('button.btn.link', { onclick: () => scan('hue') }, icon('radar', 13), t('Look again'))),
      section(t('Or by address'),
        h('label.field', h('span', t('Bridge address')), host),
        pairButton),
    ];
  }

  /* ---------- Homebridge ---------- */

  const hb = { url: '', username: '', password: '', code: '', needsCode: false, signIn: true, error: null, busy: false };

  function homebridge() {
    const info = state.info.homebridge || {};
    if (info.connected && !info.expired) {
      if (!state.devices && !state.loading) setTimeout(() => load(), 0);
      return [connectedHeader('homebridge', t('Server'), info.name,
        [info.url, info.version && t('version {version}', { version: info.version }), info.user && t('signed in as {user}', { user: info.user })].filter(Boolean).join(' · ')),
      deviceList('homebridge')];
    }
    if (info.expired && !hb.url) { hb.url = info.url || ''; hb.username = info.user || ''; }
    if (!state.found.homebridge && !state.scanning.homebridge) setTimeout(() => scan('homebridge'), 0);
    const field = (attrs, key) => {
      const input = h('input', { ...attrs, value: hb[key] });
      input.addEventListener('input', () => { hb[key] = input.value; button.disabled = !ready(); });
      return input;
    };
    const url = field({ type: 'url', spellcheck: 'false', autocorrect: 'off', placeholder: 'http://homebridge.local:8581' }, 'url');
    const user = field({ type: 'text', spellcheck: 'false', autocorrect: 'off', autocomplete: 'username', placeholder: 'admin' }, 'username');
    const password = field({ type: 'password', autocomplete: 'current-password' }, 'password');
    const code = field({ type: 'text', inputmode: 'numeric', autocomplete: 'one-time-code', maxlength: 6, placeholder: '123456' }, 'code');
    const ready = () => isNative && !hb.busy && hb.url.trim()
      && (!hb.signIn || (hb.username.trim() && hb.password)) && (!hb.needsCode || hb.code.trim().length >= 6);
    const connect = async () => {
      hb.busy = true; hb.error = null; rerender();
      try {
        const r = await call('homebridge.connect', { url: hb.url, username: hb.username, password: hb.password, code: hb.needsCode ? hb.code : '' });
        if (r.needsCode) {
          hb.needsCode = true;
          hb.error = hb.code ? t('That code did not work. Enter the current one.') : null;
          hb.code = '';
        } else {
          state.info = r;
          Object.assign(hb, { password: '', code: '', needsCode: false });
          toast(t('Connected to {name}', { name: state.info.homebridge?.name || 'Homebridge' }));
          await load();
        }
      } catch (e) { hb.error = e.message; }
      hb.busy = false;
      rerender();
    };
    const button = h('button.btn.primary.wide', { onclick: connect, disabled: !ready() }, hb.busy ? t('Connecting…') : t('Connect'));
    const found = state.found.homebridge || [];
    const pick = (s) => { hb.url = s.url; hb.signIn = s.signIn !== false; rerender(); };
    return [
      info.expired ? h('p.note.bad', t('Homebridge ended the session and asks for a two-factor code. Sign in again to keep controlling its devices.')) : null,
      section(t('On your network'),
        state.scanning.homebridge ? h('p.note.busy', icon('spinner', 13), t('Looking for Homebridge…'))
          : found.length ? found.map((s) => h('div.device',
            h('span.dot.on'), h('div', h('b', s.name), h('span', [s.url, s.version && t('version {version}', { version: s.version })].filter(Boolean).join(' · '))),
            h('button.btn', { onclick: () => pick(s) }, hb.url === s.url ? t('Selected') : t('Use'))))
            : h('p.note', t('None found by itself. Type its address below.')),
        state.scanning.homebridge ? null : h('button.btn.link', { onclick: () => scan('homebridge') }, icon('radar', 13), t('Look again'))),
      section(t('Connect'),
        h('label.field', h('span', t('Address')), url),
        hb.signIn ? [
          h('label.field', h('span', t('User name')), user),
          h('label.field', h('span', t('Password')), password),
        ] : h('p.note', t('This Homebridge has no sign-in: nothing else to enter.')),
        hb.needsCode ? h('label.field', h('span', t('Two-factor code')), code) : null,
        button,
        hb.error ? h('p.note.bad', hb.error) : null,
        h('ol.steps',
          h('li', t('Use the address and the sign-in of Homebridge’s web page (port 8581 unless you changed it).')),
          h('li', t('Turn on accessory control if it is off: Settings → Startup & Environment → “Enable UI Accessory Control (-I)”, then restart Homebridge.'))),
        h('p.note', t('The sign-in stays on this Mac (and goes to the iPhones you paired, over their encrypted link), so House Control can sign in again when Homebridge’s session runs out. Lamps, plugs, switches, air conditioners, thermostats and thermometers appear here.'))),
    ];
  }

  /* ---------- Roborock ---------- */

  // Inicio de sesión por correo: Roborock envía un código por correo, que inicia sesión. `sent` es el correo al que fue el código.
  const rr = { email: '', code: '', sent: '', error: null, busy: false };

  function roborock() {
    const info = state.info.roborock || {};
    if (info.connected && !info.needsSignIn) {
      if (!state.devices && !state.loading) setTimeout(() => load(), 0);
      return [connectedHeader('roborock', t('Account'), info.nickname || info.email || 'Roborock',
        [info.nickname && info.email, info.region && t('region {region}', { region: info.region })].filter(Boolean).join(' · ')),
      info.error ? h('p.note.bad', info.error) : null,
      deviceList('roborock')];
    }
    if (info.needsSignIn && !rr.email) rr.email = info.email || '';
    const email = h('input', { type: 'email', spellcheck: 'false', autocorrect: 'off', autocomplete: 'username', autocapitalize: 'off', placeholder: 'you@example.com', value: rr.email });
    const code = h('input', { type: 'text', inputmode: 'numeric', autocomplete: 'one-time-code', maxlength: 6, placeholder: '123456', value: rr.code });
    const canSend = () => isNative && !rr.busy && rr.email.trim().includes('@');
    const canConnect = () => canSend() && rr.sent === rr.email.trim() && rr.code.trim().length >= 6;
    email.addEventListener('input', () => { rr.email = email.value; send.disabled = !canSend(); connectButton.disabled = !canConnect(); });
    code.addEventListener('input', () => { rr.code = code.value; connectButton.disabled = !canConnect(); });
    const sendCode = async () => {
      rr.busy = true; rr.error = null; rerender();
      try {
        await call('roborock.requestCode', { email: rr.email.trim() });
        rr.sent = rr.email.trim();
        rr.code = '';
      } catch (e) { rr.error = e.message; }
      rr.busy = false;
      rerender();
    };
    const connect = async () => {
      rr.busy = true; rr.error = null; rerender();
      try {
        state.info = await call('roborock.connect', { email: rr.email.trim(), code: rr.code.trim() });
        Object.assign(rr, { code: '', sent: '' });
        const account = state.info.roborock || {};
        toast(t('Connected to {name}', { name: account.nickname || account.email || 'Roborock' }));
        await load();
      } catch (e) { rr.error = e.message; }
      rr.busy = false;
      rerender();
    };
    const waiting = rr.sent && rr.sent === rr.email.trim();
    const send = h(`button.btn.wide${waiting ? '' : '.primary'}`, { onclick: sendCode, disabled: !canSend() },
      rr.busy && !waiting ? t('Sending…') : waiting ? t('Send a new code') : t('Send code'));
    const connectButton = h('button.btn.primary.wide', { onclick: connect, disabled: !canConnect() }, rr.busy && waiting ? t('Connecting…') : t('Connect'));
    return [
      info.needsSignIn ? h('p.note.bad', t('Roborock ended the session. Sign in again to keep controlling your robots.')) : null,
      section(t('Sign in'),
        h('label.field', h('span', t('Email')), email),
        send,
        waiting ? [
          h('p.note', t('Roborock emailed a code to {email}. It can take a minute; look in the spam folder too.', { email: rr.sent })),
          h('label.field', h('span', t('Code')), code),
          connectButton,
        ] : null,
        rr.error ? h('p.note.bad', rr.error) : null,
        info.needsSignIn ? h('div.fields', h('button.btn', { onclick: () => disconnect('roborock') }, t('Disconnect'))) : null,
        h('ol.steps',
          h('li', t('Type the email of the account you use in the Roborock app. Roborock emails you a code: no password needed.')),
          h('li', t('Type the code here and press Connect.'))),
        h('p.note', t('Accounts made in Mi Home or Xiaomi Home cannot sign in here.')),
        h('p.note', t('The session stays on this Mac (and goes to the iPhones you paired, over their encrypted link). Robot vacuums of the S, Q and Qrevo lines appear here; newer models (Q10, the new Q7, Dyad, Zeo) are listed but cannot be controlled yet.'))),
    ];
  }

  /* ---------- teles ---------- */

  // Enlace: una tele encontrada en la red (o escrita) se enlaza con una pulsación. Una Android TV muestra entonces
  // un código para escribir aquí; Samsung y LG preguntan en su pantalla si permitir House Control.
  const tvp = { host: '', kind: '', code: '', busy: false, error: null, asking: null };
  const TV_KINDS = { androidtv: 'Android TV', cast: 'Google Cast', samsung: 'Samsung', lg: 'LG webOS', roku: 'Roku' };

  async function tvCall(name, args, { quiet = false } = {}) {
    tvp.busy = true;
    tvp.error = null;
    if (!quiet) rerender();
    try {
      state.info = await call(name, args);
      return true;
    } catch (e) {
      tvp.error = e.message;
      return false;
    } finally {
      tvp.busy = false;
      rerender();
    }
  }

  async function pairTV(found) {
    tvp.pairingHost = found.host;
    tvp.asking = found.kind === 'samsung' || found.kind === 'lg' ? found : null;
    const ok = await tvCall('tv.pair', {
      kind: found.kind || '', host: found.host, port: found.port ?? null, name: found.name || '', model: found.model || '',
      maker: found.maker || '', castHost: found.castHost || '',
    });
    tvp.asking = null;
    if (ok && !state.info.tv?.pairing) {
      toast(t('{name} is paired', { name: found.name || found.host }));
      await load();
      scan('tv');
    }
  }

  async function finishTV() {
    const ok = await tvCall('tv.code', { code: tvp.code.trim() });
    if (ok) {
      tvp.code = '';
      toast(t('TV paired'));
      await load();
      scan('tv');
    }
  }

  function tvs() {
    const info = state.info.tv || {};
    const paired = info.tvs || [];
    if (!state.found.tv && !state.scanning.tv) setTimeout(() => scan('tv'), 0);
    if (paired.length && !state.devices && !state.loading) setTimeout(() => load(), 0);
    const nodes = [];
    if (info.pairing) {
      const code = h('input.tv-code', { type: 'text', inputmode: 'text', autocomplete: 'one-time-code', autocapitalize: 'characters', spellcheck: 'false',
        maxlength: 6, placeholder: 'A1B2C3', value: tvp.code });
      const go = h('button.btn.primary.wide', { onclick: finishTV, disabled: tvp.busy || tvp.code.trim().length !== 6 }, tvp.busy ? t('Pairing…') : t('Pair'));
      code.addEventListener('input', () => { tvp.code = code.value.toUpperCase().replace(/[^0-9A-F]/g, ''); code.value = tvp.code; go.disabled = tvp.busy || tvp.code.length !== 6; });
      code.addEventListener('keydown', (ev) => { if (ev.key === 'Enter' && tvp.code.length === 6) finishTV(); });
      setTimeout(() => code.focus(), 0);
      nodes.push(section(t('Type the code on {name}', { name: info.pairing.name || t('the TV') }),
        h('p.note', t('The TV shows six letters and digits. Type them here.')),
        h('label.field', h('span', t('Code')), code), go,
        tvp.error ? h('p.note.bad', tvp.error) : null,
        h('div.fields', h('button.btn', { onclick: () => tvCall('tv.cancel', {}) }, t('Cancel')))));
      return nodes;
    }
    if (paired.length) {
      nodes.push(section(t('Paired TVs'), paired.map((tv) => h('div.device',
        h(`span.dot${tv.error ? '' : '.on'}`, { title: tv.error || t('Online') }),
        h('div', h('b', tv.name), h('span', [TV_KINDS[tv.kind] || tv.kind, [tv.maker, tv.model].filter(Boolean).join(' '), tv.host, tv.error].filter(Boolean).join(' · '))),
        usedBy().get(`tv|${tv.id}`) ? h('span.pill.on', usedBy().get(`tv|${tv.id}`)) : null,
        h('button.btn', { onclick: () => tvCall('tv.remove', { id: tv.id }).then(() => load()), title: t('Forget this TV') }, t('Forget'))))));
    }
    const found = (state.found.tv || []).filter((f) => !f.paired);
    nodes.push(section(t('On this network'),
      state.scanning.tv ? h('p.note.busy', icon('spinner', 13), t('Looking for TVs…'))
        : found.length ? found.map((f) => h('div.device',
          h('span.dot.on'),
          h('div', h('b', f.name || f.host), h('span', [TV_KINDS[f.kind] || f.kind, [f.maker, f.model].filter(Boolean).join(' '), f.host].filter(Boolean).join(' · '))),
          h('button.btn.primary', { onclick: () => pairTV(f), disabled: tvp.busy || !isNative }, tvp.busy && tvp.pairingHost === f.host ? t('Pairing…') : t('Pair'))))
          : h('p.note', paired.length ? t('No other TVs found.') : t('No TVs found. Switch the TV on, check it is on this Wi-Fi, or type its address below.')),
      state.scanning.tv ? null : h('button.btn.link', { onclick: () => scan('tv') }, icon('radar', 13), t('Look again')),
      tvp.asking ? h('p.note.busy', icon('spinner', 13), t('Allow House Control on the TV’s screen with its remote.')) : null,
      tvp.error ? h('p.note.bad', tvp.error) : null));
    const host = h('input', { type: 'text', placeholder: '192.168.1.40', value: tvp.host, spellcheck: 'false', autocapitalize: 'off', autocorrect: 'off' });
    const kind = h('select', h('option', { value: '' }, t('Find out by itself')), Object.entries(TV_KINDS).map(([id, name]) => h('option', { value: id }, name)));
    kind.value = tvp.kind;
    const add = h('button.btn.wide', { onclick: () => { tvp.host = host.value.trim(); tvp.kind = kind.value; pairTV({ host: tvp.host, kind: tvp.kind }); }, disabled: tvp.busy || !isNative }, t('Pair by address'));
    host.addEventListener('input', () => { tvp.host = host.value; });
    nodes.push(section(t('By its address'),
      h('label.field', h('span', t('Address')), host),
      h('label.field', h('span', t('Kind')), kind),
      add,
      h('ol.steps',
        h('li', t('Android TV and Google TV (TCL, Xiaomi, Sony, Philips, Hisense, Chromecast with Google TV): the TV shows a code to type here.')),
        h('li', t('Samsung and LG: the TV asks to allow House Control. Say yes with its remote.')),
        h('li', t('Roku and Google Cast need nothing more. Cast shows what plays and sets the volume, but has no arrow keys.'))),
      h('p.note', t('What pairing gives stays on this device and goes to the devices you paired with it, over their encrypted link. TVs from Home Assistant and Homebridge are listed under those connections.'))));
    if (paired.length) nodes.push(deviceList('tv'));
    return nodes;
  }

  /* ---------- Apple Home ---------- */

  function homeKit() {
    const info = state.info.homekit || {};
    const nodes = [];
    if (info.connected) {
      if (!state.devices && !state.loading) setTimeout(() => load(), 0);
      const when = info.updated ? new Date(info.updated * 1000).toLocaleString(lang === 'en' ? [] : locale, { dateStyle: 'medium', timeStyle: 'short' }) : '';
      nodes.push(section(t('From your iPhone'),
        h('div.device', h('span.dot.on'), h('div', h('b', info.from || 'iPhone'),
          h('span', `${tn(info.count, '{n} device', '{n} devices')} · ${t('sent {time}', { time: when })}`))),
        h('div.fields', h('button.btn', { onclick: () => disconnect('homekit') }, t('Forget this list')))),
      deviceList('homekit'));
    }
    nodes.push(section(info.connected ? t('How it works') : t('Set it up on your iPhone'),
      h('ol.steps',
        h('li', t('Pair your iPhone with this Mac: right-click the menu bar icon → Pair Phone….')),
        h('li', t('On the iPhone: House Control → Settings → Apple Home → Connect, and allow access to your Home data.')),
        h('li', t('Its lamps, air conditioners and thermometers appear here. Link them like any other device.'))),
      h('p.note', t('Apple lets only iPhone, iPad and App Store apps use HomeKit, so the iPhone app switches these devices. On the Mac they show what you set, but stay simulated.'))));
    return nodes;
  }

  /* ---------- pantalla de detalle ---------- */

  function detail(id, smartLifePanel) {
    if (id === 'smartlife') return smartLifePanel();
    if (id === 'homeassistant') return homeAssistant();
    if (id === 'hue') return hue();
    if (id === 'homebridge') return homebridge();
    if (id === 'roborock') return roborock();
    if (id === 'tv') return tvs();
    return homeKit();
  }

  /* ---------- vincular una lámpara o un aire ---------- */

  function optionLabel(d) {
    const name = d.room ? `${d.name} — ${d.room}` : d.name;
    return d.online ? name : t('{device} (offline)', { device: name });
  }

  function picker(kind, current, include = () => true) {
    const select = h('select');
    select.append(h('option', { value: '' }, kind === 'sensor' ? t('None — estimated') : kind === 'camera' ? t('Not linked — demo camera') : kind === 'tv' ? t('Not linked — demo TV') : t('Not linked — simulated')));
    let found = false;
    for (const id of offered()) {
      const list = devicesOf(id).filter((d) => (d.kind === kind || d.also?.includes(kind)) && include(d));
      if (!list.length) continue;
      select.append(h('optgroup', { label: SERVICES[id].name }, list.map((d) => {
        const value = `${d.service}|${d.id}`;
        if (value === current) found = true;
        return h('option', { value }, optionLabel(d));
      })));
    }
    if (current && !found) {
      const [service, id] = current.split('|');
      select.append(h('option', { value: current }, t('{service}: {id} (not found now)', { service: SERVICES[service]?.short || service, id })));
    }
    select.value = current;
    return select;
  }

  const find = (value) => (state.devices || []).find((d) => `${d.service}|${d.id}` === value);

  /** La sección "Dispositivo real" de una lámpara, un aire, una cámara o un robot aspirador. `changed(note)` informa del cambio. */
  function deviceSection(item, kind, { snapshot, changed }) {
    const link = linkOf(item);
    const current = link ? `${link.service}|${link.id}` : '';
    if (!anyConnected()) {
      return section(t('Real device'),
        h('p.note', kind === 'tv' ? t('A demo TV. Pair your TV under Connections → TVs, or connect Smart Life (for an IR remote), Home Assistant or Homebridge to control the real one.')
          : kind === 'vacuum' ? t('Simulated. Connect Roborock, Home Assistant or Smart Life to control the real robot.')
          : kind === 'boiler' ? t('Simulated. Connect your boiler account (4HEAT) or Home Assistant to control the real boiler.')
          : t('Simulated. Connect Smart Life, Home Assistant, Philips Hue, Homebridge or Apple Home to control the real one.')),
        h('button.btn.wide', { onclick: () => onOpen(null) }, icon('link', 14), t('Open Connections')));
    }
    if (!state.devices && !state.loading) setTimeout(() => load({ quiet: true }), 0);
    const select = picker(kind, current);
    select.addEventListener('change', () => {
      snapshot();
      const value = select.value;
      delete item.link;
      if (value) delete item.stream;
      if (item.tuya) {
        for (const key of ['deviceId', 'sceneSwitch', 'keys', 'homeId']) delete item.tuya[key];
        if (!Object.keys(item.tuya).length) delete item.tuya;
      }
      const device = find(value);
      if (value) {
        const [service, id] = value.split('|');
        if (service === 'smartlife') item.tuya = { ...(item.tuya || {}), deviceId: id };
        else item.link = { service, id };
        // Los sensores Smart Life solo funcionan junto a un aire Smart Life.
        if (service !== 'smartlife' && item.tuya) delete item.tuya;
      }
      let note = null;
      if (device && kind === 'light' && device.capabilities) {
        // Un enchufe declarado por su plataforma (arquetipo «plug» de Hue o familia
        // enchufe/regleta de un proveedor directo) se muestra como enchufe y solo
        // enciende/apaga, se llame como se llame: su identidad en el objeto 3D es
        // la de enchufe, no la de lámpara. Un objeto creado a mano como enchufe
        // conserva esa identidad aunque se enlace a otra cosa.
        if (device.outlet === true) item.outlet = true;
        item.capabilities = device.outlet === true ? [] : [...device.capabilities];
        note = device.outlet === true
          ? t('Matched: an outlet — on/off only, shown as an outlet on the plan')
          : device.capabilities.length
            ? t('Matched what it can do: {capabilities}', { capabilities: device.capabilities.map((c) => CAPABILITY_LABEL[c] || c).join(', ') })
            : t('Matched: an on/off switch');
      }
      if (device && (kind === 'ac' || kind === 'boiler') && device.min != null) { item.min = Math.round(device.min); item.max = Math.round(device.max); }
      changed(note);
    });
    const device = find(current);
    const info = device ? [SERVICES[device.service].name, device.detail, device.room].filter(Boolean).join(' · ')
      : current && state.devices ? t('This device was not found in its platform right now.')
        : state.loading ? t('Loading your devices…') : '';
    const offline = device && !device.online;
    return section(t('Real device'),
      h('label.field', h('span', t('Device')), select),
      info ? h(`p.note${offline ? '.bad' : ''}`, offline ? `${info} · ${t('offline')}` : info) : null,
      item.tuya?.sceneSwitch ? h('p.note', t('On/off sends the linked Smart Life Tap-to-Run IR commands. Power state is estimated.')) : null,
      device?.service === 'homekit' && state.info.homekit?.remote ? h('p.note', t('Switched from your iPhone; simulated on this Mac.')) : null,
      Object.keys(state.errors).length ? h('p.note.bad', Object.entries(state.errors).map(([s, e]) => `${SERVICES[s]?.name || s}: ${e}`).join(' · ')) : null);
  }

  // Las teclas que puede tener un mando de tele IR, en el orden en que las lista su sección.
  const IR_KEYS = [
    ['power', t('Power')], ['powerOn', t('Turn on')], ['powerOff', t('Turn off')],
    ['volumeUp', t('Louder')], ['volumeDown', t('Quieter')], ['mute', t('Mute')],
    ['channelUp', t('Channel up')], ['channelDown', t('Channel down')],
    ['up', t('Up')], ['down', t('Down')], ['left', t('Left')], ['right', t('Right')], ['ok', t('OK')],
    ['back', t('Back')], ['home', t('Home screen')], ['menu', t('Menu')], ['input', t('Input')],
    ['playpause', t('Play or pause')], ['info', t('Info')], ['settings', t('Settings')],
  ];
  const sceneState = { list: null, loading: false, error: null };

  async function loadScenes() {
    if (sceneState.loading || !isNative) return;
    sceneState.loading = true;
    try {
      sceneState.list = (await call('smartlife.scenes')).scenes || [];
      sceneState.error = null;
    } catch (e) {
      sceneState.error = e.message;
    }
    sceneState.loading = false;
    rerender();
  }

  /**
   * Las teclas de una tele IR aprendidas por el emisor: cada una es un Tap-to-Run de Smart Life que la envía.
   * Necesario para un mando aprendido (DIY); para un mando de la biblioteca añade las teclas que le faltan.
   */
  function irKeysSection(item, { snapshot, changed }) {
    const deviceId = item.tuya?.deviceId;
    if (!deviceId) return null;
    const device = find(`smartlife|${deviceId}`);
    const learned = device ? device.category === 'infrared_diy' : Boolean(item.tuya.keys);
    if (!device?.infrared && !item.tuya.keys) return null;
    if (!sceneState.list && !sceneState.error && !sceneState.loading) setTimeout(loadScenes, 0);
    const keys = item.tuya.keys || {};
    // Primero las escenas que mueven este mando, luego el resto de las de la cuenta.
    const scenes = [...(sceneState.list || [])].sort((a, b) =>
      Number((b.devices || []).includes(deviceId)) - Number((a.devices || []).includes(deviceId)) || a.name.localeCompare(b.name, locale));
    const own = scenes.filter((sc) => (sc.devices || []).includes(deviceId));
    const others = scenes.filter((sc) => !(sc.devices || []).includes(deviceId));
    const sceneSelect = (key) => {
      const select = h('select');
      select.append(h('option', { value: '' }, learned ? t('Not linked') : t('From the remote')));
      const option = (sc) => h('option', { value: sc.id }, sc.name);
      if (own.length) select.append(h('optgroup', { label: t('Sends with this remote') }, own.map(option)));
      if (others.length) select.append(h('optgroup', { label: own.length ? t('Other Tap-to-Run') : t('Tap-to-Run') }, others.map(option)));
      if (keys[key] && !scenes.some((sc) => sc.id === keys[key])) select.append(h('option', { value: keys[key] }, t('{id} (not found now)', { id: keys[key] })));
      select.value = keys[key] || '';
      select.addEventListener('change', () => {
        snapshot();
        const next = { ...(item.tuya.keys || {}) };
        const scene = scenes.find((sc) => sc.id === select.value);
        if (select.value) next[key] = select.value; else delete next[key];
        if (Object.keys(next).length) item.tuya.keys = next; else delete item.tuya.keys;
        if (scene) item.tuya.homeId = scene.homeId;
        if (!item.tuya.keys) delete item.tuya.homeId;
        changed();
      });
      return select;
    };
    const linked = Object.keys(keys).length;
    const rows = IR_KEYS.map(([key, label]) => h('label.field', h('span', label), sceneSelect(key)));
    const intro = learned
      ? t('A remote whose keys the IR blaster learned. In Smart Life, make a Tap-to-Run for each key that sends it, then pick them here.')
      : t('A remote from Smart Life’s library: its keys work as they are. A key it lacks can be learned and sent by a Tap-to-Run.');
    const body = [h('p.note', intro)];
    if (sceneState.error) body.push(h('p.note.bad', sceneState.error), h('button.btn.wide', { onclick: () => { sceneState.error = null; loadScenes(); } }, t('Try again')));
    else if (!sceneState.list) body.push(h('p.note', t('Loading your Tap-to-Run scenes…')));
    else if (!scenes.length) body.push(h('p.note', t('No Tap-to-Run scenes in Smart Life yet.')));
    if (sceneState.list && scenes.length) {
      // Un mando de biblioteca mantiene la lista plegada: rara vez necesita ninguna.
      body.push(learned || linked ? h('div.fields', rows)
        : h('details.advanced.ir-keys', h('summary', t('Learned keys')), h('div.fields', rows)));
    }
    body.push(h('p.note', t('IR goes one way: the TV never says whether it is on, so the panel shows its best guess.')));
    return section(learned ? t('Learned keys') : t('Infrared remote'), ...body);
  }

  /** La sección "Cámara real" de una cámara: una cámara de una plataforma conectada, o su propia dirección de emisión. */
  function cameraSection(item, hooks) {
    const own = streamOf(item) || item.stream?.url || '';
    const url = h('input', { type: 'url', placeholder: 'http://192.168.1.20/stream.m3u8', value: own, spellcheck: 'false', autocapitalize: 'off', autocorrect: 'off' });
    const kind = h('select',
      h('option', { value: '' }, t('Recognise by the address')),
      h('option', { value: 'hls' }, t('HLS video (.m3u8)')),
      h('option', { value: 'mjpeg' }, t('MJPEG stream')),
      h('option', { value: 'jpeg' }, t('Still picture, refreshed')));
    kind.value = item.stream?.kind || '';
    const apply = () => {
      hooks.snapshot();
      const value = url.value.trim();
      if (!value) delete item.stream;
      else {
        item.stream = { url: value, ...(kind.value ? { kind: kind.value } : {}) };
        delete item.link;
        if (item.tuya) delete item.tuya;
      }
      hooks.changed(value && !/^https?:\/\//i.test(value) ? t('A stream address starts with http:// or https://') : null);
    };
    url.addEventListener('change', apply);
    kind.addEventListener('change', apply);
    const platform = anyConnected() ? deviceSection(item, 'camera', hooks) : section(t('Real camera'),
      h('p.note', t('A demo camera: it films the 3D model. Connect Home Assistant or Smart Life to show a real camera, or enter its stream address below.')),
      h('button.btn.wide', { onclick: () => onOpen(null) }, icon('link', 14), t('Open Connections')));
    return [platform, section(t('Stream address'),
      h('label.field', h('span', t('Address')), url),
      h('label.field', h('span', t('Kind')), kind),
      h('p.note', t('For a camera on your network that serves its own picture: an HLS playlist, an MJPEG stream or a JPEG snapshot. The address may carry the camera’s user name and password.')))];
  }

  /** El termómetro de un aire: el sensor de cualquier plataforma (uno Smart Life solo junto a un aire Smart Life). */
  function sensorSection(item, { snapshot, changed }) {
    const link = linkOf(item);
    const current = item.sensor?.id ? `${item.sensor.service}|${item.sensor.id}`
      : item.tuya?.sensorId ? `smartlife|${item.tuya.sensorId}` : '';
    // Un sensor de contacto ni un interruptor miden la habitación: fuera del termómetro.
    const select = picker('sensor', current, (d) => !d.capabilities?.includes('contact')
      && !d.capabilities?.includes('button')
      && (d.service !== 'smartlife' || link?.service === 'smartlife'));
    select.addEventListener('change', () => {
      snapshot();
      delete item.sensor;
      if (item.tuya) delete item.tuya.sensorId;
      const [service, id] = select.value ? select.value.split('|') : [];
      if (service === 'smartlife') item.tuya = { ...(item.tuya || {}), sensorId: id };
      else if (service) item.sensor = { service, id };
      changed();
    });
    return section(t('Room temperature'),
      h('label.field', h('span', t('Thermometer')), select),
      h('p.note', t('A temperature sensor in the same room. Without one, the AC’s own reading is used, or the temperature is estimated.')));
  }

  /** "id → nombre del elemento del plano" para cada dispositivo que vincula el plano, para marcarlos en las listas. */
  function usedMap(doc) {
    const out = new Map();
    for (const d of [...doc.lights, ...doc.acs, ...(doc.boilers || []), ...(doc.cameras || []), ...(doc.vacuums || []), ...(doc.tvs || [])]) {
      const l = linkOf(d);
      if (l) out.set(`${l.service}|${l.id}`, d.name || d.id);
      if (d.sensor?.id) out.set(`${d.sensor.service}|${d.sensor.id}`, t('{name} · room', { name: d.name || d.id }));
      if (d.tuya?.sensorId) out.set(`smartlife|${d.tuya.sensorId}`, t('{name} · room', { name: d.name || d.id }));
    }
    return out;
  }

  return {
    state, load, refreshInfo, sidebarRow, overview, detail, tile, deviceSection, irKeysSection, sensorSection, cameraSection, usedMap,
    connected, stopPairing,
    title: (id) => SERVICES[id]?.name,
    blurb: (id) => LOOK[id]?.blurb,
  };
}
