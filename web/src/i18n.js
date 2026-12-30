// El texto de la interfaz web en el idioma de la app. El texto en inglés es la clave, como en los
// String Catalogs nativos: t('All on') lo busca en el diccionario del idioma (web/src/locales/*.json)
// y si no está usa el inglés. Los marcadores `{name}` se rellenan desde `vars`:
//   t('{count} of {total} on', { count: 2, total: 5 })
// Un texto que cambia con un número lleva sus formas: tn(n, '{n} light', '{n} lights'). El
// diccionario guarda cada forma que tiene el idioma (one, few, many, other), con la forma inglesa
// "other" como clave.
//
// Una palabra inglesa puede significar dos cosas ("Off" como estado y como posición del flujo de aire, "Fan" como
// modo y como control de velocidad del ventilador): tc(context, text) busca "context|text", así cada una
// tiene su traducción, y si no está usa el texto en inglés: tc('ac mode', 'Auto').
// Los contextos en uso: 'ac mode', 'fan speed', 'airflow', 'demo' (nombres de los planos de demostración
// incluidos, traducidos cuando se muestra uno de ellos, nunca en el plano propio de una persona).
//
// Un texto con `**…**` alrededor de una parte se dibuja con esa parte en negrita (richText en ui/dom.js);
// la traducción mantiene los marcadores alrededor de la parte correspondiente.
//
// Las claves en uso las lista tools/l10n/web-keys.mjs (web/src/locales/en.keys.json);
// `--check` informa de lo que falta en cada diccionario. Las claves son cadenas literales: nunca las construyas
// con + ni ${}; pasa los números y nombres como {placeholders}.
//
// El idioma viene de la app nativa (__HOUSE_BOOT__.lang), que sabe lo que eligió la persona;
// en un navegador lo elige ?lang=de o el idioma del propio navegador.

import ja from './locales/ja.json';
import fr from './locales/fr.json';
import es from './locales/es.json';
import de from './locales/de.json';
import it from './locales/it.json';
import el from './locales/el.json';
import tr from './locales/tr.json';
import zhHant from './locales/zh-Hant.json';
import ru from './locales/ru.json';

const DICTIONARIES = { ja, fr, es, de, it, el, tr, 'zh-Hant': zhHant, ru };
export const LANGUAGES = ['en', 'ja', 'fr', 'es', 'de', 'it', 'el', 'tr', 'zh-Hant', 'ru'];

/** Uno de LANGUAGES para una etiqueta de idioma ("de-AT" → "de", "zh-TW" → "zh-Hant"). */
export function matchLanguage(tag) {
  if (!tag) return null;
  const t = String(tag).replace('_', '-');
  if (/^zh-(Hant|TW|HK|MO)/i.test(t)) return 'zh-Hant';
  if (/^zh/i.test(t)) return null; // el chino simplificado no es uno de los nuestros
  return LANGUAGES.find((l) => t.toLowerCase() === l.toLowerCase() || t.toLowerCase().startsWith(`${l.toLowerCase()}-`)) || null;
}

function pickLanguage() {
  const boot = typeof window !== 'undefined' ? window.__HOUSE_BOOT__?.lang : null;
  if (boot) return matchLanguage(boot) || 'en';
  const query = typeof location !== 'undefined' ? new URLSearchParams(location.search).get('lang') : null;
  if (query) return matchLanguage(query) || 'en';
  for (const tag of (typeof navigator !== 'undefined' && navigator.languages) || []) {
    const found = matchLanguage(tag);
    if (found) return found;
  }
  return 'en';
}

export const lang = pickLanguage();
const dict = DICTIONARIES[lang] || {};
// La configuración regional BCP 47 para Intl (fechas, números) que acompaña a `lang`.
export const locale = lang === 'zh-Hant' ? 'zh-TW' : lang;
const plurals = new Intl.PluralRules(locale);

if (typeof document !== 'undefined') document.documentElement.lang = lang === 'zh-Hant' ? 'zh-Hant-TW' : lang;

const fill = (text, vars) => (vars ? text.replace(/\{(\w+)\}/g, (m, k) => (k in vars ? String(vars[k]) : m)) : text);

/** `text` en el idioma de la app. */
export function t(text, vars) {
  const found = dict[text];
  return fill(typeof found === 'string' && found ? found : text, vars);
}

/** `text` con el sentido de `context` ("context|text" del diccionario); si no, el `text` en inglés. */
export function tc(context, text, vars) {
  const found = dict[`${context}|${text}`];
  return fill(typeof found === 'string' && found ? found : text, vars);
}

/** La forma de `other` que va con `n` ({n} se rellena, con `vars`). */
export function tn(n, one, other, vars) {
  const all = { n: formatNumber(n), ...vars };
  const found = dict[other];
  // Un idioma sin formas de plural (japonés, chino) puede guardar una sola cadena.
  if (typeof found === 'string' && found) return fill(found, all);
  if (found && typeof found === 'object') {
    const form = found[plurals.select(n)] ?? found.other;
    if (form) return fill(form, all);
  }
  return fill(n === 1 ? one : other, all);
}

const numberFormats = new Map();
/** `n` como lo escribe el idioma ("23,5" en alemán); `digits` fija los decimales mostrados. */
export function formatNumber(n, digits) {
  let f = numberFormats.get(digits);
  if (!f) {
    f = new Intl.NumberFormat(locale, digits == null ? {} : { minimumFractionDigits: digits, maximumFractionDigits: digits });
    numberFormats.set(digits, f);
  }
  return f.format(n);
}

/** Un intervalo para una cuenta atrás: "45 min", "1 h 30 min" en el idioma de la app. */
export function formatDuration(minutes) {
  const m = Math.max(0, Math.round(minutes));
  const h = Math.floor(m / 60);
  const rest = m % 60;
  try {
    const parts = h ? { hours: h, ...(rest ? { minutes: rest } : {}) } : { minutes: m };
    // Intl.DurationFormat está en Safari 16.4+ y Chrome 129+; las vistas antiguas usan la forma simple de abajo.
    if (Intl.DurationFormat) return new Intl.DurationFormat(locale, { style: 'short' }).format(parts);
  } catch { /* sigue de largo */ }
  if (!h) return t('{n} min', { n: m });
  return rest ? t('{h} h {m} min', { h, m: rest }) : t('{h} h', { h });
}
