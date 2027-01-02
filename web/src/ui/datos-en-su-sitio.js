// Datos en su sitio: el actual y el histórico de un objeto o habitación,
// enseñados sobre su hoja al seleccionarlo en el modelo 3D (panel.js).
//
// Regla de Andres: sin datos falsos. Este módulo solo pinta lo que llega
// con fecha desde una capacidad real; no genera muestras, no interpola
// huecos y no cierra intervalos que la cuenta no cerró. Sin dato válido
// devuelve null y la hoja no enseña bloque alguno.
//
// Contrato interno (lo rellena el lado nativo desde capacidades reales,
// nunca el proveedor en crudo):
//   datos = {
//     titulo: 'Puerta de entrada',               // opcional
//     actual: { texto: 'Abierta', at: 1735…, activo: true }, // opcional;
    //          at = ms epoch solo si la cuenta da la fecha; activo (bool)
    //          es el mismo estado en máquina, para el objeto 3D (hoja de
    //          la puerta, agua de la ducha, luz del sensor): sin él, el
    //          3D no finge estado alguno.
//     // Serie con fechas, como HistorySeries.samples de HouseProviders:
//     serie: { unidad: '°C', muestras: [{ at, valor }] },
//     // Cambios de estado con fecha (contacto puerta, presencia, ducha…):
//     // activo=true abre el intervalo y activo=false lo cierra.
//     eventos: [{ at, activo }],
//     // Sucesos puntuales con fecha (timbre, movimiento, persona de
//     // una cámara/mirilla): no abren ni cierran intervalo alguno.
//     sucesos: [{ at, texto }],
//     etiquetaActivo: 'Abierta', etiquetaInactivo: 'Cerrada',
//   }
// `at` admite ms epoch o fecha ISO; cualquier otra cosa se descarta.

const fechaValida = (at) => {
  const ms = typeof at === 'number' ? at
    : typeof at === 'string' ? Date.parse(at) : NaN;
  return Number.isFinite(ms) && ms > 0 ? ms : null;
};

/** Eventos de estado limpios y ordenados: sin fecha o sin booleano, fuera. */
export function normalizarEventos(eventos) {
  if (!Array.isArray(eventos)) return [];
  const limpios = [];
  for (const evento of eventos) {
    const at = fechaValida(evento?.at);
    if (at == null || typeof evento?.activo !== 'boolean') continue;
    limpios.push({ at, activo: evento.activo });
  }
  limpios.sort((a, b) => a.at - b.at);
  // Repetir el mismo estado no abre ni cierra nada: se queda el primero.
  return limpios.filter((evento, i) => i === 0
    || evento.activo !== limpios[i - 1].activo
    || evento.at === limpios[i - 1].at);
}

/**
 * Empareja apertura y cierre como inicio y fin de la misma línea.
 * Un cierre sin apertura registrada y una apertura sin cierre no se
 * inventan: el primero queda como evento suelto y la segunda como
 * intervalo con `fin: null` (sigue abierto o falta el cierre).
 */
export function emparejarIntervalos(eventos) {
  const intervalos = [];
  const sueltos = [];
  let abiertoDesde = null;
  for (const evento of normalizarEventos(eventos)) {
    if (evento.activo) {
      if (abiertoDesde == null) abiertoDesde = evento.at;
    } else if (abiertoDesde != null) {
      intervalos.push({ inicio: abiertoDesde, fin: evento.at });
      abiertoDesde = null;
    } else {
      sueltos.push(evento);
    }
  }
  if (abiertoDesde != null) intervalos.push({ inicio: abiertoDesde, fin: null });
  return { intervalos, sueltos };
}

/** Sucesos puntuales limpios y ordenados: sin fecha o sin texto, fuera. */
export function normalizarSucesos(sucesos) {
  if (!Array.isArray(sucesos)) return [];
  const limpios = [];
  const vistos = new Set();
  for (const suceso of sucesos) {
    const at = fechaValida(suceso?.at);
    const texto = typeof suceso?.texto === 'string'
      ? suceso.texto.trim() : '';
    if (at == null || !texto) continue;
    const clave = `${at}|${texto}`;
    if (vistos.has(clave)) continue;
    vistos.add(clave);
    limpios.push({ at, texto });
  }
  limpios.sort((a, b) => a.at - b.at);
  return limpios;
}

/** Muestras limpias y ordenadas: sin fecha o sin número finito, fuera. */
export function normalizarSerie(muestras) {
  if (!Array.isArray(muestras)) return [];
  const limpias = [];
  for (const muestra of muestras) {
    const at = fechaValida(muestra?.at);
    const valor = typeof muestra?.valor === 'number' ? muestra.valor : NaN;
    if (at == null || !Number.isFinite(valor)) continue;
    limpias.push({ at, valor });
  }
  limpias.sort((a, b) => a.at - b.at);
  return limpias;
}

/**
 * Geometría del gráfico de un día, en fracciones 0–1 del ancho.
 * Los intervalos que cruzan la medianoche se recortan al día para
 * dibujarlos, pero conservan su inicio/fin reales para la etiqueta.
 * Un intervalo sin cierre llega solo hasta `ahora` (o el fin del día
 * si el día ya pasó) y se marca `sinCierre`: no se finge el cierre.
 */
export function geometriaDia({ intervalos = [], sueltos = [], serie = [], sucesos = [], dia, ahora }) {
  const inicioDia = new Date(dia);
  inicioDia.setHours(0, 0, 0, 0);
  const desde = inicioDia.getTime();
  // Fin del día real: en cambio de hora el día tiene 23 o 25 h y
  // sumar 24 h fijas desplazaría todo el gráfico.
  const finDia = new Date(inicioDia);
  finDia.setDate(finDia.getDate() + 1);
  const hasta = finDia.getTime();
  const fraccion = (at) => Math.min(1, Math.max(0,
    (at - desde) / (hasta - desde)));

  const lineas = [];
  for (const intervalo of intervalos) {
    const finReal = intervalo.fin;
    const finVisible = finReal ?? Math.min(ahora ?? hasta, hasta);
    if (intervalo.inicio >= hasta || finVisible <= desde) continue;
    lineas.push({
      x1: fraccion(intervalo.inicio),
      x2: fraccion(finVisible),
      inicio: intervalo.inicio,
      fin: finReal,
      sinCierre: finReal == null,
      recortadoInicio: intervalo.inicio < desde,
      recortadoFin: finReal != null && finReal > hasta,
    });
  }
  const puntosSueltos = sueltos
    .filter((evento) => evento.at >= desde && evento.at < hasta)
    .map((evento) => ({ x: fraccion(evento.at), at: evento.at, activo: evento.activo }));

  const puntosSucesos = sucesos
    .filter((suceso) => suceso.at >= desde && suceso.at < hasta)
    .map((suceso) => ({ x: fraccion(suceso.at), at: suceso.at, texto: suceso.texto }));

  const muestrasDia = serie.filter((m) => m.at >= desde && m.at < hasta);
  let puntos = [];
  if (muestrasDia.length) {
    const valores = muestrasDia.map((m) => m.valor);
    const min = Math.min(...valores);
    const max = Math.max(...valores);
    puntos = muestrasDia.map((m) => ({
      x: fraccion(m.at),
      // Una sola muestra o una serie plana va centrada, sin escala inventada.
      y: max === min ? 0.5 : 1 - (m.valor - min) / (max - min),
      at: m.at,
      valor: m.valor,
    }));
  }
  return { desde, hasta, lineas, puntosSueltos, puntos, puntosSucesos };
}

const hora = (at) => new Date(at).toLocaleTimeString([], {
  hour: '2-digit', minute: '2-digit',
});

function elemento(tag, clase, texto) {
  const el = document.createElement(tag);
  if (clase) el.className = clase;
  if (texto != null) el.textContent = texto;
  return el;
}

function svg(tag, attrs) {
  const el = document.createElementNS('http://www.w3.org/2000/svg', tag);
  for (const [nombre, valor] of Object.entries(attrs)) el.setAttribute(nombre, valor);
  return el;
}

/**
 * Bloque «actual + hoy» para la hoja del objeto seleccionado.
 * Devuelve null si no hay ni actual ni histórico válido del día:
 * sin dato no se enseña nada (ni gráfico vacío ni relleno).
 * `textos` trae las etiquetas ya traducidas desde panel.js.
 */
export function bloqueDatosEnSuSitio(datos, textos = {}, ahora = Date.now()) {
  if (!datos || typeof datos !== 'object') return null;
  const { intervalos, sueltos } = emparejarIntervalos(datos.eventos);
  const serie = normalizarSerie(datos.serie?.muestras);
  const sucesos = normalizarSucesos(datos.sucesos);
  const geo = geometriaDia({ intervalos, sueltos, serie, sucesos, dia: ahora, ahora });
  const actualAt = fechaValida(datos.actual?.at);
  const hayActual = typeof datos.actual?.texto === 'string' && datos.actual.texto;
  const hayHistorico = geo.lineas.length > 0 || geo.puntosSueltos.length > 0
    || geo.puntos.length > 0 || geo.puntosSucesos.length > 0;
  if (!hayActual && !hayHistorico) return null;

  const bloque = elemento('div', 'datos-en-su-sitio');
  bloque.style.cssText = 'display:flex;flex-direction:column;gap:6px;margin-top:10px';
  const cabecera = elemento('div', 'field-label');
  cabecera.append(elemento('span', null, datos.titulo || textos.hoy || 'Hoy'));
  if (hayActual) {
    cabecera.append(elemento('span', null,
      actualAt ? `${datos.actual.texto} · ${hora(actualAt)}` : datos.actual.texto));
  }
  bloque.append(cabecera);
  if (!hayHistorico) {
    bloque.append(elemento('div', 'sheet-note', textos.sinHistorico || 'Sin histórico'));
    return bloque;
  }

  const ancho = 320;
  const alto = geo.puntos.length && geo.lineas.length ? 72 : 44;
  const grafico = svg('svg', {
    viewBox: `0 0 ${ancho} ${alto}`, width: '100%', height: alto,
    role: 'img', 'aria-label': textos.hoy || 'Hoy',
  });
  // Eje del día: 0 h, 6 h, 12 h, 18 h, 24 h.
  for (const h of [0, 6, 12, 18, 24]) {
    const x = (h / 24) * ancho;
    grafico.append(svg('line', {
      x1: x, x2: x, y1: 0, y2: alto - 14,
      stroke: 'currentColor', 'stroke-opacity': 0.15,
    }));
    const etiqueta = svg('text', {
      x: Math.min(ancho - 12, Math.max(0, x - 6)), y: alto - 2,
      'font-size': 9, fill: 'currentColor', 'fill-opacity': 0.6,
    });
    etiqueta.textContent = `${h} h`;
    grafico.append(etiqueta);
  }
  const yIntervalos = geo.puntos.length ? alto - 30 : (alto - 14) / 2;
  for (const linea of geo.lineas) {
    const titulo = svg('title', {});
    titulo.textContent = linea.sinCierre
      ? `${hora(linea.inicio)} – ${textos.sinCierre || 'sin cierre registrado'}`
      : `${hora(linea.inicio)} – ${hora(linea.fin)}`;
    const trazo = svg('line', {
      x1: linea.x1 * ancho, x2: Math.max(linea.x2 * ancho, linea.x1 * ancho + 2),
      y1: yIntervalos, y2: yIntervalos, stroke: 'currentColor',
      'stroke-width': 6, 'stroke-linecap': 'round',
      ...(linea.sinCierre ? { 'stroke-dasharray': '2 4' } : {}),
    });
    trazo.append(titulo);
    grafico.append(trazo);
  }
  for (const suelto of geo.puntosSueltos) {
    const titulo = svg('title', {});
    titulo.textContent = `${hora(suelto.at)} · ${
      suelto.activo ? (datos.etiquetaActivo || '') : (datos.etiquetaInactivo || '')}`;
    const punto = svg('circle', {
      cx: suelto.x * ancho, cy: yIntervalos, r: 3.5,
      fill: 'none', stroke: 'currentColor', 'stroke-width': 1.5,
    });
    punto.append(titulo);
    grafico.append(punto);
  }
  for (const suceso of geo.puntosSucesos) {
    const titulo = svg('title', {});
    titulo.textContent = `${hora(suceso.at)} · ${suceso.texto}`;
    const punto = svg('circle', {
      cx: suceso.x * ancho, cy: yIntervalos, r: 3.5,
      fill: 'currentColor',
    });
    punto.append(titulo);
    grafico.append(punto);
  }
  if (geo.puntos.length) {
    const altoSerie = geo.lineas.length ? alto - 44 : alto - 22;
    const coords = geo.puntos.map((p) => [p.x * ancho, 4 + p.y * altoSerie]);
    if (coords.length > 1) {
      // Solo une muestras reales consecutivas; ningún punto inventado.
      grafico.append(svg('polyline', {
        points: coords.map(([x, y]) => `${x},${y}`).join(' '),
        fill: 'none', stroke: 'currentColor', 'stroke-width': 1.8,
      }));
    }
    for (const [i, [x, y]] of coords.entries()) {
      const titulo = svg('title', {});
      const unidad = datos.serie?.unidad ? ` ${datos.serie.unidad}` : '';
      titulo.textContent = `${hora(geo.puntos[i].at)} · ${geo.puntos[i].valor}${unidad}`;
      const punto = svg('circle', { cx: x, cy: y, r: 2.6, fill: 'currentColor' });
      punto.append(titulo);
      grafico.append(punto);
    }
  }
  bloque.append(grafico);

  // Los intervalos de hoy en palabras: cada apertura con su cierre
  // real, y el total solo de los intervalos cerrados que constan
  // (uno sin cierre no suma un tiempo fingido).
  if (geo.lineas.length) {
    const activo = datos.etiquetaActivo || textos.activo || 'Activo';
    const inactivo = datos.etiquetaInactivo || textos.inactivo || 'Inactivo';
    let totalMin = 0;
    let hayCerrados = false;
    for (const linea of geo.lineas) {
      const minutos = linea.sinCierre ? null
        : Math.round((linea.fin - linea.inicio) / 60000);
      if (minutos != null) { totalMin += minutos; hayCerrados = true; }
      bloque.append(elemento('div', 'sheet-note', linea.sinCierre
        ? `${activo} ${hora(linea.inicio)} · ${textos.sinCierre || 'sin cierre registrado'}`
        : `${activo} ${hora(linea.inicio)} · ${inactivo} ${hora(linea.fin)}`
          + (minutos > 0 ? ` · ${minutos} min` : '')));
    }
    if (geo.lineas.length > 1 && hayCerrados && totalMin > 0) {
      bloque.append(elemento('div', 'sheet-note',
        `${geo.lineas.length} ${textos.intervalosHoy || 'intervalos hoy'}`
        + ` · ${totalMin} min ${textos.totalAbierta || 'en total'}`));
    }
  }
  // Termómetro: mínimo y máximo de hoy salen de las muestras reales
  // del día, con su unidad declarada; sin muestras no se enseña.
  if (geo.puntos.length) {
    const valores = geo.puntos.map((p) => p.valor);
    const unidad = datos.serie?.unidad ? ` ${datos.serie.unidad}` : '';
    bloque.append(elemento('div', 'sheet-note',
      `${textos.minimoHoy || 'mínimo'} ${Math.min(...valores)}${unidad}`
      + ` · ${textos.maximoHoy || 'máximo'} ${Math.max(...valores)}${unidad}`));
  }
  // Sucesos de hoy en palabras: cuántos y el último con su hora
  // real. Sin sucesos de hoy no se afirma «sin eventos»: puede
  // que la cuenta no guarde historial o aún no se haya leído.
  const sucesosHoy = geo.puntosSucesos;
  if (sucesosHoy.length) {
    const ultimo = sucesosHoy[sucesosHoy.length - 1];
    const cuantos = sucesosHoy.length === 1
      ? (textos.unSuceso || '1 evento hoy')
      : `${sucesosHoy.length} ${textos.sucesosHoy || 'eventos hoy'}`;
    bloque.append(elemento('div', 'sheet-note',
      `${cuantos} · ${ultimo.texto} ${hora(ultimo.at)}`));
  }
  return bloque;
}
