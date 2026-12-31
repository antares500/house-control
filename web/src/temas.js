// Apariencia: tema de interfaz (oscuro, sepia o claro), estilo de la
// casa 3D (arcilla blanca, realista, original cálido o alto
// contraste) y color de
// acento. Lo elige la persona en Ajustes; nativo lo pasa en el boot y
// avisa con setApariencia al cambiarlo. En navegador se guarda en
// localStorage. Sin elección: oscuro + realista, el diseño original.
const CLAVE = 'hc-apariencia';
const TEMAS = ['oscuro', 'sepia', 'claro'];
const ESTILOS = ['arcilla', 'realista', 'original', 'contraste'];

function saneada(a) {
  return {
    tema: TEMAS.includes(a?.tema) ? a.tema : 'oscuro',
    estiloCasa: ESTILOS.includes(a?.estiloCasa) ? a.estiloCasa : 'realista',
    acento: /^#[0-9a-f]{6}$/i.test(a?.acento || '') ? a.acento : '#3d8bff',
  };
}

let actual = (() => {
  try {
    const boot = window.__HOUSE_BOOT__?.apariencia;
    if (boot) return saneada(boot);
    return saneada(JSON.parse(localStorage.getItem(CLAVE) || 'null'));
  } catch { return saneada(null); }
})();

export function apariencia() { return actual; }
export function estiloCasa() { return actual.estiloCasa; }
export function temaInterfaz() { return actual.tema; }

export function aplicarApariencia() {
  const raiz = document.documentElement;
  raiz.dataset.tema = actual.tema;
  raiz.dataset.estiloCasa = actual.estiloCasa;
  raiz.style.setProperty('--accent', actual.acento);
}

// Cambio desde Ajustes: en vivo, sin recargar. Los materiales se
// repintan en el acto (kit.js escucha) y el fondo/luz del escenario
// también (world.js), para ver el mapa cambiar mientras se elige.
export function setApariencia(nueva) {
  actual = saneada({ ...actual, ...nueva });
  try { localStorage.setItem(CLAVE, JSON.stringify(actual)); } catch { /* sin almacenamiento */ }
  aplicarApariencia();
  window.dispatchEvent(new CustomEvent('hc-apariencia', { detail: actual }));
}
