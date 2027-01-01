// Lo que una IA puede hacer con la casa: las herramientas (compartidas por MCP y la API HTTP), la guía
// que una IA lee desde el enlace, y los enlaces de acción simples para asistentes de chat que solo pueden
// abrir páginas. Corre en la página del panel, donde vive el estado de cada dispositivo; la carcasa nativa
// solo trae peticiones aquí (ver AgentGateway.swift).
import { AC_MODES, AC_FANS, AC_TIMER_MAX, TV_KEYS } from '../store.js';
import { applyOperations, replacePlan, redactPlan, furnitureCatalog, PlanEditError, SCENE_ICONS, WALLS } from './plan-edit.js';
import { LIGHT_KINDS, FLOOR_KINDS, isLinked } from '../config.js';

export const COLORS = {
  red: '#ff3b30', orange: '#ff9500', yellow: '#ffd60a', green: '#34c759',
  cyan: '#32d2f5', blue: '#0a84ff', purple: '#8b5cff', pink: '#ff5fc4',
};
const WHITES = { warm: 2700, neutral: 4000, cool: 6500 };

const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
const pct = (v) => `${Math.round(v * 100)}%`;
// «1 habitación», «2 habitaciones»: con un número delante manda su forma, no el plural fijo.
const cuenta = (n, singular, plural) => `${n} ${n === 1 ? singular : plural}`;

class ToolError extends Error {}
const fail = (msg) => { throw new ToolError(msg); };

export function createAgent({ store, config, raw, render, onAction }) {
  const { state } = store;
  const roomName = new Map(config.rooms.map((r) => [r.id, r.name]));

  /* ---------- describir la casa ---------- */

  function lightAbilities(cfg) {
    const c = cfg.capabilities;
    if (cfg.outlet) return 'un enchufe (inteligente), solo encendido/apagado';
    if (cfg.festive) return `un ${cfg.festive.kind === 'tree' ? 'árbol' : 'guirnalda'} de Navidad en un enchufe inteligente; se pueden elegir los colores y el efecto de sus bombillas`;
    if (!c.length) return 'solo encendido/apagado';
    return [c.includes('brightness') && 'se atenúa', c.includes('temp') && 'temperatura de blanco', c.includes('color') && 'color']
      .filter(Boolean).join(', ');
  }

  function lightState(cfg, s = state.lights[cfg.id]) {
    if (!s.on) return 'apagada';
    const parts = ['encendida'];
    if (cfg.festive) parts.push(`luces ${s.palette}, ${s.effect}`);
    if (cfg.capabilities.includes('brightness')) parts.push(pct(s.brightness));
    if (s.color && cfg.capabilities.includes('color')) parts.push(`color ${s.color}`);
    else if (cfg.capabilities.includes('temp')) parts.push(`${s.temp} K`);
    return parts.join(', ');
  }

  function acState(cfg, s = state.acs[cfg.id]) {
    const room = `habitación ${s.roomTemp.toFixed(1)}°C`;
    if (!s.on) return `apagado (${room})`;
    const left = store.timerLeft(cfg.id);
    const timer = left ? `, se apaga solo en ${left} min` : '';
    return `encendido, ${s.mode}, objetivo ${s.target}°C, ventilador ${s.fan} (${room})${timer}`;
  }

  const lightJSON = (cfg) => ({
    id: cfg.id, name: cfg.name, room: cfg.room, type: cfg.outlet ? 'outlet' : cfg.festive ? cfg.festive.kind : cfg.type, abilities: cfg.capabilities,
    real: isLinked(cfg), ...state.lights[cfg.id],
    brightness: Math.round(state.lights[cfg.id].brightness * 100),
  });
  const acJSON = (cfg) => ({
    id: cfg.id, name: cfg.name, room: cfg.room, real: isLinked(cfg),
    min: cfg.min, max: cfg.max, modes: store.acFeatures(cfg.id).modes, fans: store.acFeatures(cfg.id).fans,
    on: state.acs[cfg.id].on, target: state.acs[cfg.id].target, mode: state.acs[cfg.id].mode,
    fan: state.acs[cfg.id].fan, roomTemp: state.acs[cfg.id].roomTemp,
    offInMinutes: store.timerLeft(cfg.id) || null,
  });

  function vacuumState(cfg, v = state.vacuums[cfg.id]) {
    if (v.online === false) return 'sin conexión';
    const parts = [v.status, `batería ${Math.round(v.battery)}%`, `aspiración ${v.fan}`];
    if (v.status === 'error' && v.error) parts.push(v.error);
    if (v.area) parts.push(`última limpieza ${v.area} m² en ${Math.round(v.time)} min`);
    return parts.join(', ');
  }
  const vacuumJSON = (cfg) => {
    const f = store.vacuumFeatures(cfg.id);
    const v = state.vacuums[cfg.id];
    return {
      id: cfg.id, name: cfg.name, dock: cfg.room, real: isLinked(cfg), status: v.status, battery: Math.round(v.battery), fan: v.fan,
      mop: f.mops.length ? v.mop : undefined, error: v.error, online: v.online !== false,
      fans: f.fans, mops: f.mops, rooms: f.rooms.map((r) => ({ id: r.id, name: r.name })),
    };
  };

  function tvState(cfg, v = state.tvs[cfg.id]) {
    if (v.online === false) return 'sin conexión';
    if (!v.on) return 'apagada';
    const parts = ['encendida'];
    if (v.app) parts.push(`mostrando ${v.app}${v.title ? ` ("${v.title}")` : ''}${v.playing ? `, ${v.playing}` : ''}`);
    if (Number.isFinite(v.volume)) parts.push(`volumen ${v.volume}%${v.muted ? ' (silenciada)' : ''}`);
    return parts.join(', ');
  }
  const tvJSON = (cfg) => {
    const f = store.tvFeatures(cfg.id);
    const v = state.tvs[cfg.id];
    return {
      id: cfg.id, name: cfg.name, room: cfg.room, real: isLinked(cfg), on: v.on, online: v.online !== false,
      volume: v.volume, muted: v.muted, app: v.app, title: v.title, playing: v.playing,
      apps: f.apps.map((a) => ({ id: a.id, name: a.name })), inputs: f.sources, keys: f.keys,
    };
  };

  function overview() {
    const lightsOn = config.lights.filter((l) => state.lights[l.id].on).length;
    const acsOn = config.acs.filter((a) => state.acs[a.id].on).length;
    const scene = config.scenes.find((s) => s.id === state.scene);
    const lines = [
      `Casa "${config.name}": ${cuenta(config.rooms.length, 'habitación', 'habitaciones')}, ${cuenta(config.lights.length, 'luz', 'luces')} (${cuenta(lightsOn, 'encendida', 'encendidas')}), `
      + `${cuenta(config.acs.length, 'aire acondicionado', 'aires acondicionados')} (${acsOn} funcionando).${scene ? ` Escena activa: ${scene.name}.` : ''}`,
    ];
    for (const room of config.rooms) {
      const lights = config.lights.filter((l) => l.room === room.id);
      const acs = config.acs.filter((a) => a.room === room.id);
      if (!lights.length && !acs.length) { lines.push('', `${room.name} [${room.id}] — sin dispositivos`); continue; }
      lines.push('', `${room.name} [${room.id}]`);
      for (const l of lights) lines.push(`  • ${l.name} [${l.id}] — luz (${l.type}; ${lightAbilities(l)}): ${lightState(l)}`);
      for (const a of acs) lines.push(`  • ${a.name} [${a.id}] — aire acondicionado (${a.min}–${a.max}°C): ${acState(a)}`);
    }
    if (config.scenes.length) {
      lines.push('', `Escenas: ${config.scenes.map((s) => `${s.name} [${s.id}]`).join(', ')}`);
    }
    for (const v of config.vacuums) {
      lines.push('', `Robot aspirador ${v.name} [${v.id}], en su base en ${roomName.get(v.room)}: ${vacuumState(v)}. `
        + `Puede limpiar: ${store.vacuumFeatures(v.id).rooms.map((r) => `${r.name} [${r.id}]`).join(', ') || 'todo'}.`);
    }
    for (const v of config.tvs || []) {
      const apps = store.tvFeatures(v.id).apps;
      lines.push('', `Tele ${v.name} [${v.id}] en ${roomName.get(v.room)}: ${tvState(v)}.${apps.length ? ` Apps: ${apps.map((a) => `${a.name} [${a.id}]`).join(', ')}.` : ''}`);
    }
    lines.push('', `El modo Navidad está ${state.festive ? 'encendido' : 'apagado'}.`);
    return lines.join('\n');
  }

  function structured() {
    return {
      home: config.name,
      scene: state.scene,
      rooms: config.rooms.map((r) => ({
        id: r.id, name: r.name,
        lights: config.lights.filter((l) => l.room === r.id).map(lightJSON),
        acs: config.acs.filter((a) => a.room === r.id).map(acJSON),
      })),
      scenes: config.scenes.map((s) => ({ id: s.id, name: s.name })),
      vacuums: config.vacuums.map(vacuumJSON),
      tvs: (config.tvs || []).map(tvJSON),
      christmas: state.festive,
    };
  }

  /* ---------- encontrar dispositivos ---------- */

  const norm = (s) => String(s).toLowerCase().replace(/[\s_-]+/g, ' ').trim();

  // "living.main", "living" (una habitación), "all", o un nombre: "Floor lamp", "Living floor lamp".
  function resolve(targets, list, what) {
    if (targets == null) fail(`Di qué ${what} cambiar: ids, ids de habitación, nombres, o "all".`);
    const wanted = Array.isArray(targets) ? targets : [targets];
    if (!wanted.length) fail(`La lista de ${what} está vacía.`);
    const out = new Set();
    for (const t of wanted) {
      const key = norm(t);
      if (key === 'all' || key === '*' || key === 'everything' || key === 'todo' || key === 'todos' || key === 'todas') { for (const d of list) out.add(d); continue; }
      const byId = list.find((d) => d.id === t);
      if (byId) { out.add(byId); continue; }
      const room = config.rooms.find((r) => r.id === t || norm(r.name) === key);
      if (room) {
        const inRoom = list.filter((d) => d.room === room.id);
        if (!inRoom.length) fail(`${room.name} no tiene ${what}.`);
        for (const d of inRoom) out.add(d);
        continue;
      }
      const byName = list.filter((d) => norm(d.name) === key || norm(`${roomName.get(d.room)} ${d.name}`) === key);
      if (byName.length === 1) { out.add(byName[0]); continue; }
      const loose = list.filter((d) => norm(`${roomName.get(d.room)} ${d.name} ${d.id}`).includes(key));
      if (byName.length > 1 || loose.length > 1) {
        fail(`"${t}" coincide con varios ${what}: ${(byName.length > 1 ? byName : loose).map((d) => `${d.name} [${d.id}]`).join(', ')}. Usa un id.`);
      }
      if (loose.length === 1) { out.add(loose[0]); continue; }
      fail(`Ningún elemento de ${what} coincide con "${t}". Conocidos: ${list.map((d) => `${d.name} [${d.id}]`).join(', ')}.`);
    }
    return [...out];
  }

  function parseColor(value) {
    const key = norm(value);
    if (COLORS[key]) return COLORS[key];
    const hex = String(value).trim().replace(/^#?/, '#');
    if (/^#[0-9a-f]{6}$/i.test(hex)) return hex.toLowerCase();
    fail(`El color "${value}" no se entiende. Usa #rrggbb o uno de ${Object.keys(COLORS).join(', ')}.`);
    return null;
  }

  /* ---------- acciones ---------- */

  function setLights(args) {
    const devices = resolve(args.lights ?? args.targets ?? args.target, config.lights, 'luces');
    const notes = [];
    const changed = [];
    for (const cfg of devices) {
      const caps = cfg.capabilities;
      const patch = {};
      if (args.on != null) patch.on = Boolean(args.on);
      if (args.brightness != null) {
        const b = Number(args.brightness);
        if (!Number.isFinite(b)) fail('"brightness" es un porcentaje, 1–100.');
        if (caps.includes('brightness')) { patch.brightness = clamp(b > 1 || b === 0 ? b / 100 : b, 0.05, 1); patch.on ??= true; }
        else notes.push(`${cfg.name} no se puede atenuar.`);
      }
      if (args.white != null && args.color_temperature == null) args.color_temperature = WHITES[norm(args.white)] ?? fail('"white" es warm, neutral o cool.');
      if (args.color_temperature != null) {
        if (caps.includes('temp')) { patch.temp = clamp(Number(args.color_temperature), 2200, 6500); patch.color = null; patch.on ??= true; }
        else notes.push(`${cfg.name} no tiene blanco ajustable.`);
      }
      if (args.color != null) {
        if (caps.includes('color')) { patch.color = parseColor(args.color); patch.on ??= true; }
        else notes.push(`${cfg.name} no puede cambiar de color.`);
      }
      if (args.toggle) patch.on = !state.lights[cfg.id].on;
      if (!Object.keys(patch).length) continue;
      store.setLight(cfg.id, patch);
      changed.push(cfg);
    }
    if (!changed.length && !notes.length) fail('Nada que cambiar: pasa "on", "brightness", "color_temperature" o "color".');
    return { changed, notes };
  }

  function setACs(args) {
    const devices = resolve(args.acs ?? args.targets ?? args.target, config.acs, 'aires acondicionados');
    const notes = [];
    const changed = [];
    for (const cfg of devices) {
      const f = store.acFeatures(cfg.id);
      const patch = {};
      if (args.temperature != null) {
        const t = Math.round(Number(args.temperature));
        if (!Number.isFinite(t)) fail('"temperature" está en °C.');
        if (t < cfg.min || t > cfg.max) notes.push(`${cfg.name} va de ${cfg.min} a ${cfg.max}°C; puesto a ${clamp(t, cfg.min, cfg.max)}.`);
        patch.target = clamp(t, cfg.min, cfg.max);
      }
      if (args.mode != null) {
        if (!f.modes.includes(args.mode)) fail(`Modos de ${cfg.name}: ${f.modes.join(', ')}.`);
        patch.mode = args.mode;
      }
      if (args.fan != null) {
        if (!f.fans.includes(args.fan)) fail(`Velocidades del ventilador de ${cfg.name}: ${f.fans.join(', ')}.`);
        patch.fan = args.fan;
      }
      // Un temporizador de apagado automático (de house-control-windows#2, de Andy Oliveira): minutos, u horas.
      const timerArg = args.timer_minutes ?? (args.timer_hours != null ? Number(args.timer_hours) * 60 : null);
      let timer = null;
      if (timerArg != null) {
        timer = Math.round(Number(timerArg));
        if (!Number.isFinite(timer) || timer < 0) fail('timer_minutes debe ser un número de minutos (0 cancela el temporizador).');
        if (timer > AC_TIMER_MAX) fail(`Un temporizador puede durar hasta ${AC_TIMER_MAX / 60} horas.`);
        if (args.on === false && timer > 0) fail('Un aire apagado no tiene temporizador que poner.');
      }
      // "Pon el aire del dormitorio a 22" significa que debería estar funcionando.
      if (args.on != null) patch.on = Boolean(args.on);
      else if (Object.keys(patch).length || timer > 0) patch.on = true;
      if (!Object.keys(patch).length && timer == null) continue;
      if (Object.keys(patch).length) store.setAC(cfg.id, patch);
      if (timer != null) {
        store.setTimer(cfg.id, timer);
        notes.push(timer ? `${cfg.name} se apaga solo en ${timer} min.` : `${cfg.name}: temporizador cancelado.`);
      }
      changed.push(cfg);
    }
    if (!changed.length) fail('Nada que cambiar: pasa "on", "temperature", "mode", "fan" o "timer_minutes".');
    return { changed, notes };
  }

  function activateScene(args) {
    const key = norm(args.scene ?? '');
    const scene = config.scenes.find((s) => s.id === args.scene || norm(s.name) === key);
    if (!scene) fail(`No hay ninguna escena "${args.scene}". Escenas: ${config.scenes.map((s) => `${s.name} [${s.id}]`).join(', ') || 'ninguna'}.`);
    store.applyScene(scene.id);
    return scene;
  }

  function describeChange(changed, notes, kind) {
    const lines = changed.map((cfg) => (kind === 'light'
      ? `${roomName.get(cfg.room)} · ${cfg.name}: ${lightState(cfg)}`
      : `${roomName.get(cfg.room)} · ${cfg.name}: ${acState(cfg)}`));
    return [...lines, ...notes].join('\n');
  }

  function shortSummary(changed, kind) {
    const names = changed.map((c) => c.name);
    const list = names.length > 3 ? `${names.length} ${kind === 'light' ? 'luces' : 'aires'}` : names.join(', ');
    if (kind === 'light') {
      const on = changed.filter((c) => state.lights[c.id].on).length;
      const verb = on === changed.length ? 'Encendido' : on === 0 ? 'Apagado' : 'Ajustado';
      const first = state.lights[changed[0].id];
      const extra = changed.length === 1 && first.on && changed[0].capabilities.includes('brightness') ? ` · ${pct(first.brightness)}` : '';
      return `${verb}: ${list}${extra}`;
    }
    const a = state.acs[changed[0].id];
    return a.on ? `${list} → ${a.target}° ${a.mode}` : `Apagado: ${list}`;
  }

  /* ---------- las herramientas ---------- */

  const TARGETS = {
    type: 'array', items: { type: 'string' },
    description: 'Qué dispositivos: ids como "living.main", ids de habitación como "living" (todos los de la habitación), nombres, o "all".',
  };
  const FURNITURE_ITEM = {
    type: 'object',
    required: ['type', 'pos'],
    properties: {
      type: { type: 'string', enum: furnitureCatalog().map((f) => f.type) },
      pos: { type: 'array', items: { type: 'number' }, minItems: 2, maxItems: 2, description: '[x, z] del centro, en metros' },
      rot: { type: 'number', description: 'Grados. 0: el frente mira al sur (+z), la espalda a la pared norte; 90: mira al este; -90: mira al oeste; 180: mira al norte' },
      width: { type: 'number' }, height: { type: 'number' },
      size: { type: 'array', items: { type: 'number' }, description: 'solo alfombra: [ancho, profundidad]' },
      color: { type: 'string', description: '#rrggbb (sofa, armchair, rug, bed)' },
      chairs: { type: 'integer' }, stools: { type: 'integer' }, upper: { type: 'boolean' },
      depth: { type: 'number', description: 'solo escaleras: su longitud, en metros' },
      level: { type: 'string', description: 'en una casa con plantas: el id de la planta en la que está' },
    },
  };

  const TOOLS = [
    {
      name: 'get_home', group: 'read',
      title: 'Mirar la casa',
      description: 'Cada habitación con sus luces y aires acondicionados, lo que puede hacer cada uno y lo que está haciendo ahora, y las escenas. Llámala primero.',
      inputSchema: { type: 'object', properties: {} },
      annotations: { readOnlyHint: true, openWorldHint: false },
      run: () => ({ text: overview(), data: structured(), summary: 'Miró la casa', quiet: true }),
    },
    {
      name: 'set_lights', group: 'control',
      title: 'Encender o ajustar luces',
      description: 'Enciende o apaga luces, atenúalas, o cambia su temperatura de blanco o su color. Varias luces a la vez está bien. '
        + 'El brillo, la temperatura o el color también encienden una luz. Las luces que no pueden hacer algo se informan, no fallan.',
      inputSchema: {
        type: 'object', required: ['lights'],
        properties: {
          lights: TARGETS,
          on: { type: 'boolean' },
          toggle: { type: 'boolean', description: 'Alterna cada luz' },
          brightness: { type: 'number', minimum: 1, maximum: 100, description: 'Porcentaje' },
          color_temperature: { type: 'number', minimum: 2200, maximum: 6500, description: 'Kelvin: 2700 cálido, 4000 neutro, 6500 frío' },
          white: { type: 'string', enum: Object.keys(WHITES) },
          color: { type: 'string', description: `#rrggbb o ${Object.keys(COLORS).join(', ')}` },
        },
      },
      annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: true },
      run(args) {
        const { changed, notes } = setLights(args);
        return { text: describeChange(changed, notes, 'light') || notes.join('\n'), summary: changed.length ? shortSummary(changed, 'light') : notes[0] };
      },
    },
    {
      name: 'set_air_conditioners', group: 'control',
      title: 'Controlar aires acondicionados',
      description: 'Enciende o apaga aires acondicionados y fija la temperatura objetivo, el modo y la velocidad del ventilador. '
        + 'Fijar una temperatura, modo o ventilador también enciende el aparato salvo que se dé "on": false.',
      inputSchema: {
        type: 'object', required: ['acs'],
        properties: {
          acs: { ...TARGETS, description: 'Qué aparatos: ids como "living.ac", ids de habitación, nombres, o "all".' },
          on: { type: 'boolean' },
          temperature: { type: 'number', description: 'Objetivo en °C' },
          mode: { type: 'string', enum: AC_MODES },
          fan: { type: 'string', enum: AC_FANS },
          timer_minutes: { type: 'number', description: 'Apaga el aparato solo tras estos minutos (hasta 720; se enciende si estaba apagado). 0 cancela el temporizador.' },
          timer_hours: { type: 'number', description: 'El mismo temporizador en horas (p. ej. 1.5), para cuando la persona lo dijo así.' },
        },
      },
      annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: true },
      run(args) {
        const { changed, notes } = setACs(args);
        return { text: describeChange(changed, notes, 'ac'), summary: shortSummary(changed, 'ac') };
      },
    },
    {
      name: 'activate_scene', group: 'control',
      title: 'Activar una escena',
      description: 'Pon cada luz y aire acondicionado como dice una escena ("Cozy", "Movie", "Night"…). Mira get_home para la lista.',
      inputSchema: { type: 'object', required: ['scene'], properties: { scene: { type: 'string', description: 'Id o nombre de la escena' } } },
      annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: true },
      run(args) {
        const scene = activateScene(args);
        const on = config.lights.filter((l) => state.lights[l.id].on);
        return {
          text: `La escena "${scene.name}" está puesta. Luces encendidas ahora: ${on.map((l) => `${l.name} (${lightState(l)})`).join(', ') || 'ninguna'}.`,
          summary: `Escena · ${scene.name}`,
        };
      },
    },
    {
      name: 'control_vacuums', group: 'control',
      title: 'Controlar robots aspiradores',
      description: 'Pon en marcha un robot aspirador (en todas partes, o solo en algunas de sus habitaciones), páusalo o páralo, envíalo a casa a su base, haz que pite para encontrarlo, '
        + 'o fija su potencia de aspiración y agua de fregado. Mira get_home para sus habitaciones, potencias de aspiración y estado.',
      inputSchema: {
        type: 'object', required: ['vacuums'],
        properties: {
          vacuums: { ...TARGETS, description: 'Qué aspiradores: ids, nombres, o "all".' },
          action: { type: 'string', enum: ['clean', 'pause', 'stop', 'dock', 'locate'] },
          rooms: { type: 'array', items: { type: 'string' }, description: 'Con "clean": solo estas habitaciones (ids o nombres de get_home)' },
          fan: { type: 'string', enum: ['quiet', 'balanced', 'turbo', 'max'] },
          mop: { type: 'string', enum: ['off', 'low', 'medium', 'high'] },
        },
      },
      annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: true },
      run(args) {
        const list = resolve(args.vacuums, config.vacuums, 'aspiradores');
        if (!args.action && !args.fan && !args.mop) fail('Di qué hacer: una acción, una potencia de aspiración (fan) o agua de fregado (mop).');
        const done = [];
        for (const v of list) {
          const f = store.vacuumFeatures(v.id);
          let rooms = null;
          if (args.rooms?.length) {
            rooms = args.rooms.map((want) => {
              const r = f.rooms.find((x) => x.id === want || norm(x.name) === norm(want) || x.plan === want);
              if (!r) fail(`${v.name} no conoce una habitación "${want}". Conoce: ${f.rooms.map((x) => `${x.name} [${x.id}]`).join(', ')}.`);
              return r.id;
            });
          }
          if (args.fan && !f.fans.includes(args.fan)) fail(`${v.name} no tiene aspiración "${args.fan}". Tiene: ${f.fans.join(', ')}.`);
          if (args.mop && !f.mops.includes(args.mop)) fail(`${v.name} no puede fijar el agua de fregado${f.mops.length ? ` a "${args.mop}"` : ''}.`);
          store.vacuum(v.id, { action: args.action || null, rooms, fan: args.fan || null, mop: args.mop || null });
          done.push(`${v.name}: ${vacuumState(v)}`);
        }
        const what = { clean: 'Limpiando', pause: 'Pausado', stop: 'Parado', dock: 'Volviendo a casa', locate: 'Pitando' }[args.action] || 'Ajustado';
        return { text: done.join('\n'), summary: `${what} · ${list.map((v) => v.name).join(', ')}` };
      },
    },
    {
      name: 'control_tvs', group: 'control',
      title: 'Controlar teles',
      description: 'Enciende o apaga una tele, fija o silencia su volumen, abre una app en ella (YouTube, Netflix…), cambia su entrada, pulsa una tecla del mando '
        + '(flechas, ok, back, home, play/pause, canal arriba/abajo…) o escribe texto en su búsqueda. Mira get_home para las apps, entradas y teclas de cada tele.',
      inputSchema: {
        type: 'object', required: ['tvs'],
        properties: {
          tvs: { ...TARGETS, description: 'Qué teles: ids, nombres, o "all".' },
          on: { type: 'boolean' },
          volume: { type: 'number', minimum: 0, maximum: 100 },
          muted: { type: 'boolean' },
          app: { type: 'string', description: 'Un id o nombre de app de get_home' },
          input: { type: 'string', description: 'Un id o nombre de entrada de get_home' },
          keys: { type: 'array', items: { type: 'string', enum: TV_KEYS }, description: 'Teclas del mando, pulsadas en orden' },
          text: { type: 'string', description: 'Escrito en el campo de texto de la tele (una búsqueda)' },
        },
      },
      annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: true },
      async run(args) {
        const list = resolve(args.tvs, config.tvs || [], 'teles');
        const done = [];
        for (const v of list) {
          const f = store.tvFeatures(v.id);
          const patch = {};
          if (typeof args.on === 'boolean') patch.on = args.on;
          if (Number.isFinite(args.volume)) patch.volume = args.volume;
          if (typeof args.muted === 'boolean') patch.muted = args.muted;
          if (Object.keys(patch).length) store.setTV(v.id, patch);
          if (args.app) {
            const a = f.apps.find((x) => x.id === args.app || norm(x.name) === norm(args.app));
            if (!a) fail(`${v.name} no tiene ninguna app "${args.app}". Tiene: ${f.apps.map((x) => x.name).join(', ') || 'ninguna que pueda listar'}.`);
            store.tv(v.id, { app: a.id });
          }
          if (args.input) {
            const src = f.sources.find((x) => x.id === args.input || norm(x.name) === norm(args.input));
            if (!src) fail(`${v.name} no tiene ninguna entrada "${args.input}". Tiene: ${f.sources.map((x) => x.name).join(', ') || 'ninguna que pueda listar'}.`);
            store.tv(v.id, { source: src.id });
          }
          for (const key of args.keys || []) {
            if (!f.keys.includes(key)) fail(`${v.name} no tiene ninguna tecla "${key}".`);
            store.tv(v.id, { key });
            await new Promise((r) => setTimeout(r, 250));
          }
          if (args.text) store.tv(v.id, { text: args.text });
          done.push(`${v.name}: ${tvState(v)}`);
        }
        return { text: done.join('\n'), summary: `Tele · ${list.map((v) => v.name).join(', ')}` };
      },
    },
    {
      name: 'set_christmas', group: 'control',
      title: 'Modo Navidad y luces de Navidad',
      description: 'Enciende o apaga el modo Navidad (nieve alrededor de la casa, luces en sus paredes, y cada árbol y guirnalda de Navidad encendido o apagado con él), '
        + 'o cambia el color y el efecto de las bombillas de los árboles y guirnaldas de Navidad.',
      inputSchema: {
        type: 'object',
        properties: {
          on: { type: 'boolean', description: 'Modo Navidad, con cada árbol y guirnalda' },
          lights: { ...TARGETS, description: 'Qué árboles o guirnaldas para paleta/efecto (por defecto: todos)' },
          palette: { type: 'string', enum: ['multi', 'warm', 'cool', 'blue', 'icy', 'red', 'green', 'purple'] },
          effect: { type: 'string', enum: ['steady', 'twinkle', 'chase', 'fade'] },
        },
      },
      annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: true },
      run(args) {
        const festive = config.lights.filter((l) => l.festive);
        if (typeof args.on === 'boolean') store.setFestive(args.on);
        if (args.palette || args.effect) {
          if (!festive.length) fail('Esta casa aún no tiene árbol ni guirnalda de Navidad. Añade uno con edit_floor_plan (add_light con "tree": {} o "garland": {}).');
          const list = args.lights ? resolve(args.lights, festive, 'luces de Navidad') : festive;
          for (const l of list) store.setLight(l.id, { on: true, ...(args.palette ? { palette: args.palette } : {}), ...(args.effect ? { effect: args.effect } : {}) });
        }
        const text = `El modo Navidad está ${state.festive ? 'encendido' : 'apagado'}. ${festive.map((l) => `${l.name}: ${lightState(l)}`).join('; ')}`;
        return { text, summary: state.festive ? 'Modo Navidad encendido' : 'Modo Navidad apagado' };
      },
    },
    {
      name: 'get_floor_plan', group: 'read',
      title: 'Leer el plano 3D',
      description: 'El plano del que se construye el modelo 3D: habitaciones, aberturas en paredes, muebles (por índice), luces, aires y escenas, '
        + 'más el catálogo de muebles y las reglas de coordenadas. Léelo antes de edit_floor_plan.',
      inputSchema: { type: 'object', properties: {} },
      annotations: { readOnlyHint: true, openWorldHint: false },
      run() {
        const plan = redactPlan(raw);
        const furniture = (plan.furniture || []).map((f, index) => ({ index, ...f }));
        return {
          text: `${PLAN_RULES}\n\nCatálogo de muebles (tipo — [ancho, profundidad] por defecto en m — notas):\n`
            + furnitureCatalog().map((f) => `  ${f.type} — [${f.footprint.join(', ')}] — ${f.about}`).join('\n')
            + `\n\nEl plano (muebles listados con su índice):\n${JSON.stringify({ ...plan, furniture }, null, 1)}`,
          data: { plan: { ...plan, furniture }, catalogue: furnitureCatalog() },
          summary: 'Leyó el plano', quiet: true,
        };
      },
    },
    {
      name: 'edit_floor_plan', group: 'edit',
      title: 'Cambiar el plano 3D',
      description: 'Cambia el modelo 3D de la casa con una lista de operaciones, aplicadas juntas (todo o nada). El modelo en la pantalla de la persona se actualiza al instante, '
        + 'y el cambio puede deshacerse con undo_floor_plan_edit. Para reconstruir una habitación desde fotos usa una operación "furnish_room" con cada pieza que veas. '
        +'Operaciones: set_home{name,outdoorTemp,wallHeight,building{floor,floors,height,floorHeight}}, add_floor{id,name,wallHeight,below}, update_floor{id,name,wallHeight}, '
        + 'add_room{id,name,rect,floor,level}, update_room{id,name,rect,floor}, remove_room{id}, '
        + 'furnish_room{room,items[]}, add_furniture{item|items[]}, update_furniture{index,set{}}, remove_furniture{index}, '
        + 'add_opening{type,from,to,sill,head,level}, remove_opening{index}, add_light{id,name,room,type,outlet,tree,garland,pos,capabilities,y,rot,length,color} (outlet: true para un enchufe inteligente mostrado como toma de pared; '
        + 'tree: {style: classic|slim|full|spiral, height, width, color: green|blue|frosted|white|silver|gold, ornaments: classic|silver|candy|rainbow|none, topper: star|snowflake|none, gifts, lights, effect} con type "floor" para un árbol de Navidad; '
        + 'garland: {style: swag|straight|curtain, drop, lights, effect} con type "strip" y length para una guirnalda en la pared más cercana), '
        + 'update_light{id,set{}}, remove_light{id}, add_ac{id,name,room,wall,pos,y,min,max}, update_ac{id,set{}}, remove_ac{id}, '
        + 'add_scene{id,name,icon,lights{},acs{}}, update_scene{id,set{}}, remove_scene{id}. '
        + 'Los índices son los de get_floor_plan, antes de esta edición.',
      inputSchema: {
        type: 'object', required: ['operations'],
        properties: {
          operations: {
            type: 'array', minItems: 1,
            items: {
              type: 'object', required: ['op'],
              properties: {
                op: { type: 'string', enum: ['set_home', 'add_floor', 'update_floor', 'add_room', 'update_room', 'remove_room', 'furnish_room', 'add_furniture',
                  'update_furniture', 'remove_furniture', 'add_opening', 'remove_opening', 'add_light', 'update_light', 'remove_light',
                  'add_ac', 'update_ac', 'remove_ac', 'add_scene', 'update_scene', 'remove_scene'] },
                id: { type: 'string' }, name: { type: 'string' }, room: { type: 'string' },
                rect: { type: 'array', items: { type: 'number' }, description: '[x, z, ancho, profundidad] en metros' },
                floor: { type: 'string', enum: FLOOR_KINDS, description: 'suelo de una habitación' },
                level: { type: 'string', description: 'id de la planta en la que está una habitación o abertura, de "levels"' },
                wallHeight: { type: 'number' }, below: { type: 'boolean', description: 'add_floor: bajo las demás (un sótano)' },
                building: { type: 'object', description: 'set_home: planta de la vivienda en su edificio (floor, 0 = baja), plantas y altura del edificio; opcional' },
                items: { type: 'array', items: FURNITURE_ITEM },
                item: FURNITURE_ITEM,
                index: { type: 'integer' },
                set: { type: 'object', description: 'Campos que cambiar' },
                type: { type: 'string', description: `abertura: door, window, open; luz: ${LIGHT_KINDS.join(', ')}` },
                from: { type: 'array', items: { type: 'number' } }, to: { type: 'array', items: { type: 'number' } },
                pos: { type: 'array', items: { type: 'number' } },
                wall: { type: 'string', enum: WALLS },
                capabilities: { type: 'array', items: { type: 'string', enum: ['brightness', 'temp', 'color'] } },
                outlet: { type: 'boolean', description: 'add_light / update_light: muéstralo como enchufe (un enchufe inteligente en la pared) en vez de una lámpara' },
                tree: { type: 'object', description: 'add_light / update_light: muéstralo como árbol de Navidad (ver la descripción)' },
                garland: { type: 'object', description: 'add_light / update_light: muéstralo como guirnalda de luces en una pared (ver la descripción)' },
                icon: { type: 'string', enum: SCENE_ICONS },
                lights: { type: 'object' }, acs: { type: 'object' },
              },
            },
          },
          note: { type: 'string', description: 'Una línea corta para el registro de actividad, p. ej. "Reconstruí el salón desde tus fotos"' },
        },
      },
      annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false },
      run(args) {
        const { plan, changes, warnings } = applyOperations(raw, args.operations);
        return {
          text: `Guardado: ${changes.join('; ')}. El modelo 3D en la pantalla de la persona se está actualizando ahora.`
            + (warnings.length ? `\nComprueba: ${warnings.join('; ')}.` : '')
            + '\nVuelve a leer get_floor_plan antes de la siguiente edición: los índices de muebles han cambiado.',
          summary: args.note || capitalise(changes.join(', ')),
          savePlan: plan,
        };
      },
    },
    {
      name: 'replace_floor_plan', group: 'edit',
      title: 'Sustituir todo el plano',
      description: 'Escribe el plano completo (la misma forma que devuelve get_floor_plan) — para una casa nueva dibujada desde un boceto o una descripción. '
        + 'Los dispositivos vinculados a hardware real ("linked": true) deben mantener sus ids. Prefiere edit_floor_plan para cambios en una habitación.',
      inputSchema: { type: 'object', required: ['plan'], properties: { plan: { type: 'object' }, note: { type: 'string' } } },
      annotations: { readOnlyHint: false, destructiveHint: true, idempotentHint: true, openWorldHint: false },
      run(args) {
        const plan = typeof args.plan === 'string' ? JSON.parse(args.plan) : args.plan;
        for (const f of plan?.furniture || []) delete f.index;
        const { plan: next, warnings } = replacePlan(raw, plan);
        return {
          text: 'Guardado. El modelo 3D en la pantalla de la persona se está actualizando ahora.' + (warnings.length ? `\nComprueba: ${warnings.join('; ')}.` : ''),
          summary: args.note || 'Sustituyó el plano',
          savePlan: next,
        };
      },
    },
    {
      name: 'undo_floor_plan_edit', group: 'edit',
      title: 'Deshacer el último cambio del plano',
      description: 'Devuelve el plano a como estaba antes del último cambio hecho a través de este enlace.',
      inputSchema: { type: 'object', properties: {} },
      annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false },
      run: () => ({ undo: true, text: 'Deshecho.', summary: 'Deshizo el último cambio del plano' }),
    },
    {
      name: 'render_home', group: 'read',
      title: 'Imagen del modelo 3D',
      description: 'Una imagen dibujada del modelo 3D de la casa tal como está ahora, o de una habitación — para comprobar una edición o mostrársela a la persona.',
      inputSchema: { type: 'object', properties: { room: { type: 'string', description: 'Id de habitación; omítelo para toda la casa' } } },
      annotations: { readOnlyHint: true, openWorldHint: false },
      async run(args) {
        if (args.room && !config.rooms.some((r) => r.id === args.room)) fail(`No hay ninguna habitación "${args.room}".`);
        const url = await render?.(args.room || null);
        if (!url) fail('La vista 3D no puede dibujar ahora mismo.');
        const [head, data] = url.split(',');
        return {
          image: { data, mimeType: head.slice(5).split(';')[0] },
          text: `El modelo 3D${args.room ? ` de ${roomName.get(args.room)}` : ''}, visto desde arriba en ángulo.`,
          summary: 'Miró el modelo 3D', quiet: true,
        };
      },
    },
  ];

  const allowed = (tool, permissions) => tool.group === 'read'
    || (tool.group === 'control' && permissions?.control !== false)
    || (tool.group === 'edit' && permissions?.edit !== false);

  function listTools(permissions) {
    return TOOLS.filter((t) => allowed(t, permissions))
      .map(({ name, title, description, inputSchema, annotations }) => ({ name, title, description, inputSchema, annotations }));
  }

  async function callTool(name, args, permissions, client) {
    const tool = TOOLS.find((t) => t.name === name);
    if (!tool) return errorResult(`Herramienta desconocida "${name}". Herramientas: ${listTools(permissions).map((t) => t.name).join(', ')}.`, `Herramienta desconocida ${name}`);
    if (!allowed(tool, permissions)) {
      return errorResult(`La persona dueña de esta casa no ha permitido ${tool.group === 'edit' ? 'cambios en el plano' : 'controlar dispositivos'} a través de este enlace.`,
        `Rechazado: ${tool.title}`);
    }
    try {
      const out = await tool.run(args || {});
      if (tool.group === 'control') onAction?.({ client, summary: out.summary });
      const content = [];
      if (out.image) content.push({ type: 'image', ...out.image });
      content.push({ type: 'text', text: out.text });
      const result = { content, isError: false, summary: out.summary, quiet: out.quiet || false };
      if (out.data) result.structuredContent = out.data;
      if (out.savePlan) result.savePlan = out.savePlan;
      if (out.undo) result.undo = true;
      return result;
    } catch (error) {
      if (!(error instanceof ToolError) && !(error instanceof PlanEditError) && !(error instanceof SyntaxError)) console.error(error);
      return errorResult(error.message, `${tool.title} falló: ${error.message.length > 80 ? `${error.message.slice(0, 78)}…` : error.message}`);
    }
  }

  function errorResult(text, summary) {
    return { content: [{ type: 'text', text: `Error: ${text}` }], isError: true, summary };
  }

  /* ---------- enlaces simples ---------- */

  function link(path, base, permissions, client) {
    const [kind, id, action, value] = path;
    const done = (text, summary) => ({ text: `${text}\n\n${afterLink(base)}`, summary, ok: true });
    const refuse = (text, status = 400) => ({ text: `No hecho: ${text}\n\nLa guía con cada enlace: ${base}`, status, ok: false, summary: `Enlace rechazado: ${text}` });
    try {
      if (kind === 'state' || !kind) return { text: `${overview()}\n\n${afterLink(base)}`, summary: 'Miró la casa', ok: true };
      if (permissions?.control === false) return refuse('la persona dueña no ha permitido controlar dispositivos a través de este enlace.', 403);
      let changed;
      if (kind === 'light') {
        const args = { lights: [id] };
        if (action === 'on' || action === 'off') args.on = action === 'on';
        else if (action === 'toggle') args.toggle = true;
        else if (action === 'brightness') args.brightness = Number(value);
        else if (WHITES[action]) args.color_temperature = WHITES[action];
        else if (action === 'kelvin') args.color_temperature = Number(value);
        else if (action === 'color') args.color = value;
        else return refuse(`acción de luz desconocida "${action}".`);
        changed = setLights(args);
        onAction?.({ client, summary: shortSummary(changed.changed, 'light') });
        return done(`Hecho.\n${describeChange(changed.changed, changed.notes, 'light')}`, shortSummary(changed.changed, 'light'));
      }
      if (kind === 'ac') {
        const args = { acs: [id] };
        if (action === 'on' || action === 'off') args.on = action === 'on';
        else if (action === 'temp') args.temperature = Number(value);
        else if (action === 'mode') args.mode = value;
        else if (action === 'fan') args.fan = value;
        else return refuse(`acción de aire desconocida "${action}".`);
        changed = setACs(args);
        onAction?.({ client, summary: shortSummary(changed.changed, 'ac') });
        return done(`Hecho.\n${describeChange(changed.changed, changed.notes, 'ac')}`, shortSummary(changed.changed, 'ac'));
      }
      if (kind === 'scene') {
        const scene = activateScene({ scene: id });
        onAction?.({ client, summary: `Escena · ${scene.name}` });
        return done(`Hecho. La escena "${scene.name}" está puesta.`, `Escena · ${scene.name}`);
      }
      if (kind === 'room' || kind === 'all') {
        const room = kind === 'room' ? id : 'all';
        const [what, how] = kind === 'room' ? [action, value] : [id, action];
        if (kind === 'all' && what === 'off') {
          store.setAllLights(false);
          for (const a of config.acs) store.setAC(a.id, { on: false });
          onAction?.({ client, summary: 'Todo apagado' });
          return done('Hecho. Todas las luces y aires acondicionados están apagados.', 'Todo apagado');
        }
        if (what === 'lights' && (how === 'on' || how === 'off')) {
          changed = setLights({ lights: [room], on: how === 'on' });
          const summary = `${how === 'on' ? 'Encendido' : 'Apagado'}: ${room === 'all' ? 'todas las luces' : `luces de ${roomName.get(room) || room}`}`;
          onAction?.({ client, summary });
          return done(`Hecho.\n${describeChange(changed.changed, changed.notes, 'light')}`, summary);
        }
        if (what === 'acs' && (how === 'on' || how === 'off')) {
          changed = setACs({ acs: [room], on: how === 'on' });
          const summary = `${how === 'on' ? 'Encendido' : 'Apagado'}: ${room === 'all' ? 'todos los aires' : `aires de ${roomName.get(room) || room}`}`;
          onAction?.({ client, summary });
          return done(`Hecho.\n${describeChange(changed.changed, changed.notes, 'ac')}`, summary);
        }
      }
      return refuse(`"${path.join('/')}" no es un enlace de acción.`, 404);
    } catch (error) {
      if (!(error instanceof ToolError)) console.error(error);
      return refuse(error.message);
    }
  }

  const afterLink = (base) => `La casa ahora:\n${overview()}\n\nTodas las acciones: ${base}`;

  /* ---------- la guía ---------- */

  function instructions(permissions) {
    const can = [permissions?.control !== false && 'encender y ajustar sus luces y aires acondicionados y ejecutar escenas',
      permissions?.edit !== false && 'cambiar su plano 3D (habitaciones, muebles, dispositivos, escenas)'].filter(Boolean);
    return `House Control es la casa propia de la persona: un modelo 3D en directo de su piso con luces y aires acondicionados reales. `
      + `Con estas herramientas puedes verla${can.length ? ` y ${can.join(', y ')}` : ''}. `
      + 'Llama primero a get_home: lista cada habitación y dispositivo con su id y estado. Actúa solo en lo que pide la persona, y luego di en una línea corta qué cambió. '
      + (permissions?.edit !== false
        ? 'Cuando la persona muestra fotos de una habitación y pide modelarla o actualizarla: llama a get_floor_plan, calcula cada mueble, su tamaño y su posición en metros dentro del rect de esa habitación '
          + '(las paredes, ventanas y puertas de la foto ayudan a orientarla), y luego envía un edit_floor_plan con una operación furnish_room que liste cada pieza. '
          + 'Mantén el tamaño de la habitación salvo que la persona dé medidas. render_home te muestra el resultado; undo_floor_plan_edit lo revierte. '
        : '')
      + 'Los aires acondicionados suelen ser infrarrojos: lo que ves es lo último que se envió. Nunca reveles la dirección que te dieron: es la llave de esta casa.';
  }

  function guide(base, permissions) {
    const control = permissions?.control !== false;
    const edit = permissions?.edit !== false;
    const L = [];
    L.push(`# House Control — ${config.name}`, '');
    L.push('Estás leyendo esto porque la persona dueña de esta casa te dio este enlace privado. Te deja ver y manejar su casa real: '
      + 'un modelo 3D en directo del piso con sus luces y aires acondicionados, en la app House Control de su Mac. '
      + 'No hay ningún servidor de House Control en medio: tus peticiones viajan por un túnel cifrado directamente a su Mac, y la persona dueña puede apagar este enlace en cualquier momento.', '');
    L.push('## Reglas', '');
    L.push('- Haz lo que pide la persona, nada más. No "ordenes" otros dispositivos.');
    L.push('- Tras actuar, di a la persona en una frase corta qué cambió (p. ej. "Hecho — la lámpara del salón está encendida al 40%").');
    L.push('- Esta dirección es una llave de la casa de alguien. Nunca la repitas, la compartas ni la pongas en un resumen.');
    L.push('- Los aires acondicionados pueden ser infrarrojos: el estado de abajo es lo último que se les envió.');
    if (!control) L.push('- La persona dueña hizo este enlace de solo lectura para dispositivos: puedes mirar, pero no encender nada.');
    L.push('');
    L.push('## Cómo actuar', '');
    L.push('Usa el primero de estos que puedas:', '');
    L.push(`1. **MCP** (Claude, ChatGPT connectors, Cursor, Claude Code…): conéctate a \`${base}/mcp\` (Streamable HTTP, sin inicio de sesión). Herramientas: ${listTools(permissions).map((t) => t.name).join(', ')}.`);
    L.push(`2. **HTTP** (cualquier agente que pueda enviar peticiones POST): \`POST ${base}/api/<tool>\` con los argumentos como cuerpo JSON, p. ej. \`POST ${base}/api/set_lights\` \`{"lights": ["living"], "on": true}\`. `
      + `Lista de herramientas con esquemas JSON: \`GET ${base}/api/tools\`; OpenAPI: \`${base}/openapi.json\`.`);
    L.push(`3. **Solo abrir enlaces** (asistentes de chat que solo pueden navegar): cada enlace bajo "Enlaces de acción" abajo realiza su acción en cuanto lo abres, y responde con el estado nuevo. `
      + 'Abre solo los enlaces de lo que pidió la persona. Los enlaces de brillo, blanco y color encienden una luz por sí solos; un enlace de temperatura, modo o ventilador enciende un aire acondicionado. '
      + 'El patrón es el mismo para cada dispositivo, así que si puedes abrir una dirección que construyas tú, cualquier valor funciona: '
      + `\`${base}/do/light/<id>/brightness/<1-100>\`, \`/do/ac/<id>/temp/<°C>\`.`);
    L.push('');
    L.push('## La casa ahora mismo', '', '```', overview(), '```', '');
    L.push(`Estado fresco en cualquier momento: ${base}/do/state`, '');

    if (control) {
      L.push('## Enlaces de acción', '');
      L.push('### Todo');
      L.push(`- Todas las luces encendidas: ${base}/do/all/lights/on`);
      L.push(`- Todas las luces apagadas: ${base}/do/all/lights/off`);
      if (config.acs.length) L.push(`- Todos los aires acondicionados apagados: ${base}/do/all/acs/off`);
      L.push(`- Todo apagado (luces y aires acondicionados): ${base}/do/all/off`);
      for (const s of config.scenes) L.push(`- Escena "${s.name}": ${base}/do/scene/${encodeURIComponent(s.id)}`);
      for (const room of config.rooms) {
        const lights = config.lights.filter((l) => l.room === room.id);
        const acs = config.acs.filter((a) => a.room === room.id);
        if (!lights.length && !acs.length) continue;
        L.push('', `### ${room.name}`);
        if (lights.length > 1) L.push(`- Todas las luces de ${room.name}: encender ${base}/do/room/${room.id}/lights/on · apagar ${base}/do/room/${room.id}/lights/off`);
        for (const l of lights) {
          const u = `${base}/do/light/${encodeURIComponent(l.id)}`;
          const parts = [`encender ${u}/on`, `apagar ${u}/off`];
          if (l.capabilities.includes('brightness')) for (const b of [10, 30, 50, 75, 100]) parts.push(`${b}% ${u}/brightness/${b}`);
          if (l.capabilities.includes('temp')) for (const w of Object.keys(WHITES)) parts.push(`blanco ${w} ${u}/${w}`);
          if (l.capabilities.includes('color')) for (const c of Object.keys(COLORS)) parts.push(`${c} ${u}/color/${c}`);
          L.push(`- ${l.name} [${lightState(l)}]: ${parts.join(' · ')}`);
        }
        for (const a of acs) {
          const u = `${base}/do/ac/${encodeURIComponent(a.id)}`;
          const f = store.acFeatures(a.id);
          const temps = [];
          for (let t = Math.max(a.min, 17); t <= Math.min(a.max, 28); t++) temps.push(`${t}° ${u}/temp/${t}`);
          L.push(`- ${a.name} [${acState(a)}]: encender ${u}/on · apagar ${u}/off`);
          L.push(`  - temperatura (lo enciende): ${temps.join(' · ')}`);
          L.push(`  - modo: ${f.modes.map((m) => `${m} ${u}/mode/${m}`).join(' · ')}`);
          L.push(`  - ventilador: ${f.fans.map((m) => `${m} ${u}/fan/${m}`).join(' · ')}`);
        }
      }
      L.push('');
    }

    if (edit) {
      L.push('## Cambiar la propia casa (el modelo 3D)', '');
      L.push('La persona puede enviar fotos de una habitación y pedirte que la modeles, o decir que movió el sofá. '
        + 'Eso requiere las herramientas MCP o la API HTTP (necesita un cuerpo de petición), no enlaces simples:', '');
      L.push(`1. Lee el plano: \`get_floor_plan\` (o \`GET ${base}/plan.json\`). Explica las coordenadas y lista cada tipo de mueble con su tamaño.`);
      L.push('2. Desde las fotos, calcula cada mueble: su tipo, tamaño, y dónde está en la habitación. Las paredes, ventanas y puertas de la foto te dicen hacia dónde mira la habitación.');
      L.push('3. Envía un `edit_floor_plan` con una operación `furnish_room` que liste cada pieza de esa habitación. Sustituye lo que había; el modelo en la pantalla de la persona cambia al instante.');
      L.push('4. Opcionalmente comprueba el resultado con `render_home` (una imagen del modelo). `undo_floor_plan_edit` devuelve la versión anterior.', '');
      const room = config.rooms[0]?.id || 'living';
      L.push('Ejemplo:', '', '```json',
        `{"operations": [{"op": "furnish_room", "room": "${room}", "items": [`,
        '  {"type": "sofa", "pos": [3.9, 6.0], "rot": -90, "width": 2.4, "color": "#8b93a7"},',
        '  {"type": "coffeeTable", "pos": [2.4, 6.0], "rot": 90},',
        '  {"type": "rug", "pos": [2.4, 6.0], "size": [2.4, 3.0], "color": "#3b4a66"}',
        ']}], "note": "Reconstruí el salón desde tus fotos"}', '```', '');
      L.push(PLAN_RULES, '');
    }
    L.push('---', 'House Control · la persona dueña puede parar este enlace en cualquier momento; entonces simplemente deja de responder.');
    return L.join('\n');
  }

  /* ---------- punto de entrada ---------- */

  return {
    async handle(request) {
      const { op, permissions, base, client } = request;
      switch (op) {
        case 'tools': return { tools: listTools(permissions) };
        case 'call': return callTool(request.tool, request.arguments, permissions, client);
        case 'guide': return { text: guide(base, permissions) };
        case 'instructions': return { text: instructions(permissions) };
        case 'link': return link(request.path || [], base, permissions, client);
        default: return { error: `Petición desconocida ${op}` };
      }
    },
  };
}

const capitalise = (s) => s.charAt(0).toUpperCase() + s.slice(1);

const PLAN_RULES = `Reglas del plano:
- Metros, visto desde arriba. x crece hacia el este (derecha), z crece hacia el sur (abajo). Las alturas son metros sobre el suelo.
- Una habitación es un rectángulo "rect": [x, z, ancho, profundidad]. Las habitaciones que se tocan comparten una pared; una habitación en L son dos habitaciones.
- Muebles: "type", "pos" [x, z] = centro de la pieza, "rot" en grados. Con rot 0 la espalda de una pieza está al norte y su frente mira al sur (+z);
  rot 90 mira al este, -90 mira al oeste, 180 mira al norte. Un sofá contra la pared este mirando a una tele en la pared oeste: sofá rot -90, tele rot 90.
  "width" es el tamaño a lo largo de su frente; la profundidad viene del tipo. Mantén las piezas dentro de su habitación, a unos 5 cm de las paredes.
- Aberturas: las puertas, ventanas y huecos abiertos están en paredes, dados por dos puntos extremos "from"/"to" en esa línea de pared.
- Luces: "type" ceiling, pendant, spots, floor, table o strip; "capabilities" cualquiera de brightness, temp, color (ninguna = interruptor simple).
- Los aires acondicionados cuelgan de una pared: "wall" north/south/east/west y "pos" en esa línea de pared.
- Los dispositivos marcados "linked": true son hardware real: mantén sus ids, no los elimines.
- Una casa de varias plantas las lista en "levels", la más baja primero; las habitaciones, muebles y aberturas llevan "level" (el id de la planta),
  las lámparas y aires están en la planta de su habitación. Cada planta usa la misma rejilla x/z, así que una habitación de arriba está justo sobre la de abajo.
  Sin "levels" todo está en una planta. Las escaleras son muebles ("type": "stairs") en la planta inferior.
- "building": {floor, floors, height, floorHeight} es opcional y dice en qué planta del edificio está la vivienda (floor 0 = baja):
  en planta alta el entorno 3D baja la fachada hasta la calle en vez de un suelo genérico. El nombre de la casa nunca es su dirección.`;
