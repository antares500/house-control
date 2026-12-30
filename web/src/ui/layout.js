// Dónde termina el escenario 3D y dónde empiezan los controles en la pantalla de un teléfono. Todo iPhone los
// apila; una pantalla ancha (iPhone Duo abierto, o la app con una ventana ancha) los pone uno junto al
// otro, uno en cada mitad; y un iPhone Duo medio plegado separa los dos justo por su pliegue,
// para que nada quede nunca sobre la marca del pliegue:
//   'stack'  3D arriba, controles abajo. `start` es la altura del escenario cuando la pantalla pide
//            una (el Duo plano en vertical: su pliegue); si no, lo decide el CSS.
//   'split'  3D en el lado inicial hasta `start`, controles en el lado final desde `end`.
//   'table'  medio plegado como un portátil sobre una mesa: 3D en la mitad superior hasta `start`,
//            controles en la mitad inferior desde `end`.
// `fold` es el pliegue activo tal como lo informa la app nativa (un rect en px de página), o null cuando
// la pantalla está plana o no tiene ninguno.

const SPLIT_MIN_WIDTH = 720;    // más estrecha que esto, una pantalla apaisada sigue apilando
const PANEL_MIN = 360;
const PANEL_MAX = 480;
const TALL_WIDE = 600;          // una pantalla vertical así de ancha es la interior de un Duo: apila en su pliegue

// Un iPad (`pad`) no tiene pliegue: en vertical apila como un iPhone, el modelo ocupa más
// de su altura, y la hoja de debajo puede ocupar lo que necesite (ver fitSheet en panel.js).
export function phoneLayout(width, height, fold, { pad = false } = {}) {
  if (fold && fold.width > 0 && fold.height > fold.width) {
    return { kind: 'split', start: fold.x, end: fold.x + fold.width };
  }
  if (fold && fold.height > 0) {
    return { kind: 'table', start: fold.y, end: fold.y + fold.height };
  }
  if (width >= SPLIT_MIN_WIDTH && width > height * 1.15) {
    const panel = Math.min(PANEL_MAX, Math.max(PANEL_MIN, width / 2));
    return { kind: 'split', start: width - panel, end: width - panel };
  }
  if (width >= TALL_WIDE && height > width && !pad) {
    return { kind: 'stack', start: Math.round(height / 2) };
  }
  return { kind: 'stack', start: null };
}

export const sameLayout = (a, b) => a && b && a.kind === b.kind && a.start === b.start && a.end === b.end;
