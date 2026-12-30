#!/usr/bin/env node
// Las claves de traducción de la interfaz web (web/src/i18n.js): cada t('…'), tc('contexto', '…') y
// tn(n, '…one', '…other') en web/src, más los nombres de los planos de demostración incluidos (mostrados con
// tc('demo', name)), escritos en web/src/locales/en.keys.json para los traductores.
//
//   node tools/l10n/web-keys.mjs          extrae y escribe en.keys.json
//   node tools/l10n/web-keys.mjs --check  además avisa, por idioma, de las claves que le faltan a su
//                                          diccionario, las que ya no se usan y los marcadores que
//                                          no coinciden ({name} en la clave pero no en el texto)
//
// Sale con 1 cuando una llamada no es un literal simple (una variable, `${}` en un template literal, una
// cadena pegada con +) o, con --check, cuando un diccionario no está completo y limpio. Una llamada
// pensada para tomar una clave calculada (los nombres de demostración) lleva un comentario `l10n-dynamic`.
// agent/tools.js y agent/plan-edit.js hablan con asistentes de IA y se quedan en inglés: no se escanean.

import { readFileSync, writeFileSync, readdirSync, statSync } from 'node:fs';
import { join, relative, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const SRC = join(ROOT, 'web', 'src');
const PLANS = join(ROOT, 'web', 'public', 'plans');
const LOCALES = join(SRC, 'locales');
const OUT = join(LOCALES, 'en.keys.json');
const LANGUAGES = ['ja', 'fr', 'es', 'de', 'it', 'el', 'tr', 'zh-Hant', 'ru'];
const SKIP = new Set(['agent/tools.js', 'agent/plan-edit.js']);

// Lo que un traductor no puede saber solo por el inglés.
const NOTES = {
  'Off': 'Estado de una lámpara o un aire acondicionado (apagado). La posición del flujo de aire es "airflow|Off".',
  'On': 'Estado de una lámpara o un aire acondicionado (encendido); también una regla de escena ("turn it on").',
  'airflow|Off': 'Posición de la lama del aire acondicionado: fija, sin oscilar. No es el estado de encendido.',
  'airflow|Swing': 'Posición de la lama del aire acondicionado: barriendo arriba y abajo.',
  'ac mode|Fan': 'Modo del aire acondicionado: solo ventilador, sin enfriar ni calentar.',
  'ac mode|Auto': 'Modo del aire acondicionado: elige enfriar o calentar por sí solo.',
  'ac mode|Dry': 'Modo del aire acondicionado: deshumidificando.',
  'fan speed|Auto': 'Velocidad del ventilador del aire acondicionado elegida por la unidad.',
  'fan speed|Fan': 'Etiqueta corta (iPhone) del control de velocidad del ventilador; "Fan speed" en pantallas más anchas.',
  'Floor': 'Una planta del edificio (planta baja, primera planta), no el suelo.',
  'Floors': 'Plantas del edificio.',
  'All': 'Filtro de habitaciones: todas las habitaciones de la casa.',
  'Home': 'La casa de la persona (también el nombre por defecto de un plano nuevo).',
  'Idle': 'Un aire acondicionado encendido pero sin funcionar ahora mismo (su termostato está satisfecho).',
  'AC': 'Abreviatura de aire acondicionado.',
  '{n} of {total} on': 'Lámparas encendidas, de todas las de la habitación o la casa.',
  '**{n} of {total}** lights on': 'Mantén los marcadores ** alrededor de la parte dibujada en negrita.',
  '**No** lights on': 'Keep the ** markers around the part drawn in bold.',
  'Room {temp}°': 'La temperatura medida en la habitación.',
  'Room **{temp}°C**': 'La temperatura medida en la habitación. Mantén los marcadores **.',
  '{mode} {temp}°': 'Modo del aire acondicionado y temperatura de consigna, p. ej. "Cool 23°".',
  '{name}: {message}': 'El nombre de un dispositivo y el error que reportó.',
  'Spots': 'Focos de techo (un tipo de luminaria).',
  'Sleep': 'Modo sueño del aire acondicionado.',
  'Eco Mode': 'Modo de ahorro de energía del aire acondicionado.',
  'Live': 'El enlace de AI Access está en marcha.',
  'now': 'Hora de una entrada de actividad: ahora mismo.',
  'X': 'Eje de coordenadas.',
  'Head, m': 'Dintel de ventana: la altura de la parte superior de la ventana, en metros.',
  'Sill, m': 'Altura del alféizar de la ventana, en metros.',
  'Use': 'Botón: usar esta dirección de servidor.',
  'Pair': 'Botón: emparejar con este Hue Bridge.',
  '{name} copy': 'Nombre de una escena duplicada.',
  '{room} AC': 'Nombre por defecto de un aire acondicionado nuevo en una habitación.',
  '3D': 'Botón que muestra la vista 3D.',
  'Plan': 'Botón que muestra el plano 2D.',
};
const NOTE_PREFIX = [
  ['demo|', 'Nombre en una casa de demostración incluida (habitación, lámpara, aire acondicionado, escena, planta o la propia casa).'],
  ['icon|', 'Nombre de un icono que puede tener una escena.'],
];

/* ---------- un pequeño tokenizador de JavaScript: cadenas, templates, regex y comentarios ---------- */

function tokenize(src) {
  const tokens = [];
  let i = 0;
  let line = 1;
  const push = (type, value, start, startLine, extra = {}) => tokens.push({ type, value, start, line: startLine, ...extra });
  const regexAllowed = () => {
    const prev = tokens[tokens.length - 1];
    if (!prev) return true;
    if (prev.type === 'punct') return !/^[)\]}]$/.test(prev.value);
    return prev.type === 'ident' && /^(return|typeof|case|of|in|instanceof|new|delete|void|throw|else|do|yield|await)$/.test(prev.value);
  };
  const readString = (quote) => {
    let out = '';
    i++;
    while (i < src.length && src[i] !== quote) {
      if (src[i] === '\\') {
        const c = src[i + 1];
        const map = { n: '\n', t: '\t', r: '\r', '0': '\0', b: '\b', f: '\f', v: '\v' };
        if (c === 'u') {
          const m = /^\{([0-9a-f]+)\}|^([0-9a-f]{4})/i.exec(src.slice(i + 2));
          out += String.fromCodePoint(parseInt(m[1] || m[2], 16));
          i += 2 + m[0].length;
          continue;
        }
        if (c === 'x') { out += String.fromCharCode(parseInt(src.slice(i + 2, i + 4), 16)); i += 4; continue; }
        if (c === '\n') { line++; i += 2; continue; }
        out += map[c] ?? c;
        i += 2;
        continue;
      }
      if (src[i] === '\n') line++;
      out += src[i++];
    }
    i++;
    return out;
  };
  // Template literals: el texto hasta el ` de cierre o el siguiente `${`. Lo que hay dentro de `${…}` se
  // tokeniza como cualquier otro código (una llamada t() ahí también es una clave); `templates` guarda los
  // tokens de template cuyo `${` está abierto, con la profundidad de las llaves de dentro.
  const templates = [];
  const readTemplatePart = (tok) => {
    while (i < src.length && src[i] !== '`') {
      if (src[i] === '\\') { tok.value += src[i + 1] === '`' ? '`' : src[i + 1] === 'n' ? '\n' : src[i + 1]; i += 2; continue; }
      if (src[i] === '$' && src[i + 1] === '{') {
        tok.interpolated = true;
        tok.value += '${…}';
        i += 2;
        templates.push({ tok, depth: 0 });
        return;
      }
      if (src[i] === '\n') line++;
      tok.value += src[i++];
    }
    i++; // el ` de cierre
  };

  while (i < src.length) {
    const c = src[i];
    const start = i;
    const startLine = line;
    if (c === '\n') { line++; i++; continue; }
    if (/\s/.test(c)) { i++; continue; }
    if (c === '/' && src[i + 1] === '/') {
      const end = src.indexOf('\n', i);
      push('comment', src.slice(i, end < 0 ? src.length : end), start, startLine);
      i = end < 0 ? src.length : end;
      continue;
    }
    if (c === '/' && src[i + 1] === '*') {
      const end = src.indexOf('*/', i + 2);
      const text = src.slice(i, end + 2);
      line += (text.match(/\n/g) || []).length;
      i = end + 2;
      continue;
    }
    if (c === '\'' || c === '"') { const value = readString(c); push('string', value, start, startLine); continue; }
    if (c === '`') {
      push('template', '', start, startLine, { interpolated: false });
      i++;
      readTemplatePart(tokens[tokens.length - 1]);
      continue;
    }
    if (templates.length && (c === '{' || c === '}')) {
      const open = templates[templates.length - 1];
      if (c === '}' && !open.depth) { templates.pop(); i++; readTemplatePart(open.tok); continue; }
      open.depth += c === '{' ? 1 : -1;
    }
    if (c === '/' && regexAllowed()) {
      i++;
      let inClass = false;
      while (i < src.length) {
        const r = src[i];
        if (r === '\\') { i += 2; continue; }
        if (r === '[') inClass = true;
        else if (r === ']') inClass = false;
        else if (r === '/' && !inClass) break;
        else if (r === '\n') break;
        i++;
      }
      i++;
      while (/[a-z]/i.test(src[i] || '')) i++;
      push('regex', src.slice(start, i), start, startLine);
      continue;
    }
    if (/[A-Za-z_$]/.test(c)) {
      while (/[\w$]/.test(src[i] || '')) i++;
      push('ident', src.slice(start, i), start, startLine);
      continue;
    }
    if (/\d/.test(c)) {
      while (/[\w.]/.test(src[i] || '')) i++;
      push('number', src.slice(start, i), start, startLine);
      continue;
    }
    // Los operadores de varios caracteres solo importan para "?." y "=>"; un carácter cada uno basta.
    if (c === '?' && src[i + 1] === '.') { push('punct', '?.', start, startLine); i += 2; continue; }
    push('punct', c, start, startLine);
    i++;
  }
  return tokens;
}

/* ---------- las llamadas ---------- */

const keys = new Map(); // clave -> entrada
const problems = [];
const lineHas = (src, line, text) => (src.split('\n')[line - 1] || '').includes(text);

function addKey(key, entry) {
  const had = keys.get(key);
  if (!had) { keys.set(key, entry); return; }
  if (entry.plural && had.plural && had.one !== entry.one) {
    problems.push(`${entry.at}: "${key}" tiene el singular "${entry.one}" aquí pero "${had.one}" en ${had.at}`);
  }
  if (Boolean(entry.plural) !== Boolean(had.plural)) {
    problems.push(`${entry.at}: "${key}" se usa con tn() y sin él (primero en ${had.at}); dale a uno de ellos otras palabras`);
  }
}

function scanFile(file) {
  const rel = relative(SRC, file).split('\\').join('/');
  const where = (tok) => `web/src/${rel}:${tok.line}`;
  const src = readFileSync(file, 'utf8');
  const tokens = tokenize(src).filter((tok) => tok.type !== 'comment');
  // Un argumento literal: una cadena, o un template sin ${}. Cualquier otra cosa se avisa.
  const literal = (k, fn) => {
    const tok = tokens[k];
    const next = tokens[k + 1];
    if (!tok) return null;
    const dynamic = lineHas(src, tok.line, 'l10n-dynamic');
    if (tok.type === 'template' && tok.interpolated) {
      if (!dynamic) problems.push(`${where(tok)}: ${fn}() con \${} en un template literal — usa un {placeholder} en su lugar`);
      return null;
    }
    if (tok.type !== 'string' && tok.type !== 'template') {
      if (!dynamic) problems.push(`${where(tok)}: ${fn}() llamado con algo no literal (${tok.value}…) — las claves deben ser cadenas literales`);
      return null;
    }
    if (next?.type === 'punct' && next.value === '+') {
      problems.push(`${where(tok)}: ${fn}() con una cadena pegada con + — usa un solo literal con {placeholders}`);
      return null;
    }
    return tok.value;
  };
  // Índice del token tras la siguiente coma de nivel superior desde k (el primer argumento de tn).
  const afterArg = (k) => {
    let depth = 0;
    for (; k < tokens.length; k++) {
      const v = tokens[k].type === 'punct' ? tokens[k].value : null;
      if (v === '(' || v === '[' || v === '{') depth++;
      else if (v === ')' || v === ']' || v === '}') { if (!depth) return -1; depth--; }
      else if (v === ',' && !depth) return k + 1;
    }
    return -1;
  };
  const comma = (k) => tokens[k]?.type === 'punct' && tokens[k].value === ',';

  for (let k = 0; k < tokens.length - 1; k++) {
    const tok = tokens[k];
    if (tok.type !== 'ident' || !['t', 'tc', 'tn'].includes(tok.value)) continue;
    if (!(tokens[k + 1].type === 'punct' && tokens[k + 1].value === '(')) continue;
    const prev = tokens[k - 1];
    if (prev && ((prev.type === 'punct' && (prev.value === '.' || prev.value === '?.')) || (prev.type === 'ident' && prev.value === 'function'))) continue;
    const fn = tok.value;
    const at = where(tok);
    if (fn === 't') {
      const text = literal(k + 2, fn);
      if (text != null) addKey(text, { key: text, at });
    } else if (fn === 'tc') {
      const context = literal(k + 2, fn);
      if (context == null) continue;
      if (!comma(k + 3)) { problems.push(`${at}: tc() necesita (context, text)`); continue; }
      const text = literal(k + 4, fn);
      if (text != null) addKey(`${context}|${text}`, { key: `${context}|${text}`, at, context, text });
    } else {
      const j = afterArg(k + 2);
      if (j < 0) { problems.push(`${at}: tn() necesita (n, one, other)`); continue; }
      const one = literal(j, fn);
      if (one == null) continue;
      if (!comma(j + 1)) { problems.push(`${at}: tn() necesita (n, one, other)`); continue; }
      const other = literal(j + 2, fn);
      if (other != null) addKey(other, { key: other, at, plural: true, one });
    }
  }
}

function walk(dir) {
  for (const name of readdirSync(dir).sort()) {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) { if (name !== 'locales') walk(path); continue; }
    if (!name.endsWith('.js')) continue;
    if (SKIP.has(relative(SRC, path).split('\\').join('/'))) continue;
    scanFile(path);
  }
}

// Las casas de demostración incluidas: sus nombres pasan por tc('demo', name) (translateDemo en config.js).
function scanPlans() {
  for (const name of readdirSync(PLANS).filter((n) => n.endsWith('.json')).sort()) {
    const plan = JSON.parse(readFileSync(join(PLANS, name), 'utf8'));
    const at = `web/public/plans/${name}`;
    const names = [plan.name, ...['levels', 'rooms', 'lights', 'acs', 'cameras', 'vacuums', 'tvs', 'scenes'].flatMap((key) => (plan[key] || []).map((x) => x?.name))];
    for (const text of names) if (typeof text === 'string' && text) addKey(`demo|${text}`, { key: `demo|${text}`, at, context: 'demo', text });
  }
}

walk(SRC);
scanPlans();

const placeholders = (s) => [...String(s).matchAll(/\{(\w+)\}/g)].map((m) => m[1]).sort();
const entries = [...keys.values()].sort((a, b) => a.key.localeCompare(b.key, 'en')).map((e) => {
  const out = { key: e.key, at: e.at };
  if (e.plural) { out.plural = true; out.one = e.one; }
  if (e.context) { out.context = e.context; out.text = e.text; }
  const vars = placeholders(e.plural ? `${e.key} ${e.one}` : e.text ?? e.key).filter((v, i, a) => a.indexOf(v) === i);
  if (vars.length) out.placeholders = vars;
  const note = NOTES[e.key] || NOTE_PREFIX.find(([p]) => e.key.startsWith(p))?.[1];
  if (note) out.note = note;
  return out;
});
writeFileSync(OUT, `${JSON.stringify(entries, null, 2)}\n`);

const plural = entries.filter((e) => e.plural).length;
const contexts = [...new Set(entries.filter((e) => e.context).map((e) => e.context))];
console.log(`${entries.length} claves (${plural} en plural, ${entries.filter((e) => e.context).length} con contexto: ${contexts.join(', ')}) → ${relative(ROOT, OUT)}`);
for (const p of problems) console.error(`  ✗ ${p}`);

let failed = problems.length > 0;

if (process.argv.includes('--check')) {
  const known = new Map(entries.map((e) => [e.key, e]));
  for (const lang of LANGUAGES) {
    let dict;
    try { dict = JSON.parse(readFileSync(join(LOCALES, `${lang}.json`), 'utf8')); } catch (e) {
      console.error(`${lang}: no se puede leer ${lang}.json (${e.message})`);
      failed = true;
      continue;
    }
    const missing = [];
    const bad = [];
    for (const e of entries) {
      const value = dict[e.key];
      const forms = value && typeof value === 'object' ? Object.values(value) : [value];
      if (value == null || value === '' || (typeof value === 'object' && !value.other)) { missing.push(e.key); continue; }
      const want = (e.placeholders || []).filter((v) => !(e.plural && v === 'n')).join();
      for (const form of forms) {
        if (typeof form !== 'string') { bad.push(`${e.key}: no es texto`); continue; }
        const got = placeholders(form).filter((v, i, a) => a.indexOf(v) === i && !(e.plural && v === 'n')).join();
        if (got !== want) bad.push(`"${e.key}": marcadores {${got}} en vez de {${want}} en "${form}"`);
        if (/\*\*/.test(e.key) !== /\*\*/.test(form)) bad.push(`"${e.key}": faltan los marcadores ** de negrita en "${form}"`);
      }
    }
    const stale = Object.keys(dict).filter((k) => !known.has(k));
    const done = entries.length - missing.length;
    console.log(`${lang.padEnd(8)} ${done}/${entries.length} traducidas${missing.length ? `, ${missing.length} ausentes` : ''}${stale.length ? `, ${stale.length} obsoletas` : ''}${bad.length ? `, ${bad.length} incorrectas` : ''}`);
    const show = (label, list) => {
      if (!list.length) return;
      console.log(`  ${label}:`);
      for (const k of list.slice(0, 40)) console.log(`    ${k}`);
      if (list.length > 40) console.log(`    … y ${list.length - 40} más`);
    };
    if (process.argv.includes('--verbose') || missing.length <= 40) show('ausentes', missing);
    show('obsoletas (ya no se usan)', stale);
    show('incorrectas', bad);
    if (missing.length || stale.length || bad.length) failed = true;
  }
}

process.exit(failed ? 1 : 0);
