// Puente fino con la carcasa nativa (la app de la barra de menús de macOS o la del iPhone). En un
// navegador normal cada llamada no hace nada, así que el mismo paquete corre también con `vite dev`.
import { t } from './i18n.js';

const handler = window.webkit?.messageHandlers?.house;

export const isNative = Boolean(handler);

// 'ios' dentro de la app del iPhone (o con ?platform=ios en un navegador, para trabajar ese diseño).
export const platform = window.__HOUSE_BOOT__?.platform
  || new URLSearchParams(location.search).get('platform') || (handler ? 'macos' : 'web');
export const isPhone = platform === 'ios';
// 'pad' en un iPad (o ?idiom=pad en un navegador): el mismo diseño táctil, con más espacio.
export const isPad = isPhone && (window.__HOUSE_BOOT__?.device || new URLSearchParams(location.search).get('idiom')) === 'pad';

export function post(type, payload = {}) {
  handler?.postMessage({ type, ...payload });
}

// Una pulsación que se nota, solo en el iPhone: 'tick' para un paso de un deslizador, 'light' /
// 'medium' para un interruptor o una escena, 'error' cuando un dispositivo rechaza un cambio.
export function haptic(kind = 'light') {
  if (isPhone) post('haptic', { kind });
}

// Los puntos de entrada nativo -> JS los engancha aquí main.js.
export const incoming = (window.house = window.house || {});

// Petición/respuesta sobre el canal de mensajes de un solo sentido.
let nextId = 1;
const pending = new Map();

export function call(type, payload = {}) {
  if (!handler) return Promise.reject(new Error(t('Only available inside the app')));
  return new Promise((resolve, reject) => {
    const id = nextId++;
    pending.set(id, { resolve, reject });
    handler.postMessage({ type, callId: id, ...payload });
  });
}

incoming.reply = (id, result) => {
  const p = pending.get(id);
  if (!p) return;
  pending.delete(id);
  if (result && result.error) p.reject(Object.assign(new Error(result.error), { detail: result }));
  else p.resolve(result);
};
