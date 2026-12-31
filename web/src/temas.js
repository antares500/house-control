// Apariencia: tema de interfaz (oscuro, sepia o claro), estilo de la
// casa 3D (arcilla blanca, realista o alto contraste) y color de
// acento. Lo elige la persona en Ajustes; nativo lo pasa en el boot y
// avisa con setApariencia al cambiarlo. En navegador se guarda en
// localStorage. Sin elección: oscuro + realista, el diseño original.
const CLAVE = 'hc-apariencia';
const TEMAS = ['oscuro', 'sepia', 'claro'];
const ESTILOS = ['arcilla', 'realista', 'contraste'];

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

// Cambio desde Ajustes: se guarda y se recarga la página, porque los
// materiales 3D se crean una vez al construir la casa. El estado de
// dispositivos se restaura al volver (store persistido / adopt).
export function setApariencia(nueva) {
  actual = saneada({ ...actual, ...nueva });
  try { localStorage.setItem(CLAVE, JSON.stringify(actual)); } catch { /* sin almacenamiento */ }
  aplicarApariencia();
  location.reload();
}
