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
//     serie: { titulo: 'Temperatura', unidad: '°C',
//              muestras: [{ at, valor }] },
//     // Un termómetro puede declarar temperatura y humedad a la
//     // vez: `series` lleva todas y manda sobre `serie`.
//     series: [{ titulo, unidad, muestras }],
//     online: false, // solo si consta sin conexión: el actual es
//                    // la última lectura, no el estado de ahora
//     // Cambios de estado con fecha (contacto puerta, presencia, ducha…):
//     // activo=true abre el intervalo y activo=false lo cierra.
//     eventos: [{ at, activo }],
//     // Sucesos puntuales con fecha (timbre, movimiento, persona de
//     // una cámara/mirilla): no abren ni cierran intervalo alguno.
//     sucesos: [{ at, texto }],
//     etiquetaActivo: 'Abierta', etiquetaInactivo: 'Cerrada',
//     // Identidad declarada del aparato (nombre en su cuenta, tipo,
//     // marca, habitación, casa): se enseña tal cual, sin repetir el
//     // título; sin identidad no se inventa ninguna.
//     identidad: { nombre, tipo, marca, habitacion, casa },
//     // Estimación etiquetada: `actual.estimado`, `eventos[].estimado`
//     // o `series[].estimada` en true pintan el dato como estimación
//     // (trazo discontinuo y la palabra «estimado»), nunca como real.
//     // Capacidad declarada pero aún sin valor: `declarado: true`
//     // enseña «sin dato» en vez de ocultar el bloque.
//     declarado: true,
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
    limpios.push({ at, activo: evento.activo,
      estimado: evento.estimado === true });
  }
  limpios.sort((a, b) => a.at - b.at);
  // Dos estados con la misma fecha no son un intervalo de cero
  // segundos: manda el último que la cuenta dio.
  const porFecha = [];
  for (const evento of limpios) {
    if (porFecha.length && porFecha[porFecha.length - 1].at === evento.at) {
      porFecha[porFecha.length - 1] = evento;
    } else porFecha.push(evento);
  }
  // Repetir el mismo estado no abre ni cierra nada: se queda el primero.
  return porFecha.filter((evento, i) => i === 0
    || evento.activo !== porFecha[i - 1].activo);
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
  let aperturaEstimada = false;
  for (const evento of normalizarEventos(eventos)) {
    if (evento.activo) {
      if (abiertoDesde == null) {
        abiertoDesde = evento.at;
        aperturaEstimada = evento.estimado === true;
      }
    } else if (abiertoDesde != null) {
      // Estimado si cualquiera de los dos extremos lo es: la
      // duración de un extremo estimado no es un dato real.
      intervalos.push({ inicio: abiertoDesde, fin: evento.at,
        estimado: aperturaEstimada || evento.estimado === true });
      abiertoDesde = null;
      aperturaEstimada = false;
    } else {
      sueltos.push(evento);
    }
  }
  if (abiertoDesde != null) {
    intervalos.push({ inicio: abiertoDesde, fin: null,
      estimado: aperturaEstimada });
  }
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
  // Dos valores con la misma fecha: manda el último que la
  // cuenta dio, no una vertical entre ambos.
  const porFecha = [];
  for (const muestra of limpias) {
    if (porFecha.length && porFecha[porFecha.length - 1].at === muestra.at) {
      porFecha[porFecha.length - 1] = muestra;
    } else porFecha.push(muestra);
  }
  return porFecha;
}

/**
 * Tramos de la serie que se pueden unir con una línea. Un hueco
 * largo entre muestras (sensor sin conexión, cuenta que no
 * guardó) no se interpola: la línea se corta y quedan los puntos
 * reales. Hueco es más de una hora y más de cuatro veces el
 * intervalo típico de la propia serie.
 */
export function segmentosSerie(puntos) {
  if (!Array.isArray(puntos) || puntos.length < 2) {
    return puntos?.length ? [puntos] : [];
  }
  const huecos = [];
  for (let i = 1; i < puntos.length; i++) {
    huecos.push(puntos[i].at - puntos[i - 1].at);
  }
  const ordenados = [...huecos].sort((a, b) => a - b);
  const tipico = ordenados[Math.floor(ordenados.length / 2)];
  const limite = Math.max(3600000, tipico * 4);
  const segmentos = [[puntos[0]]];
  for (let i = 1; i < puntos.length; i++) {
    if (puntos[i].at - puntos[i - 1].at > limite) segmentos.push([]);
    segmentos[segmentos.length - 1].push(puntos[i]);
  }
  return segmentos;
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
      // Parte del intervalo que cae en este día, para que el
      // total de hoy no sume horas de ayer.
      visibleDesde: Math.max(intervalo.inicio, desde),
      visibleHasta: Math.min(finVisible, hasta),
      estimado: intervalo.estimado === true,
      carril: 0,
    });
  }
  // Carriles: dos intervalos que se solapan en el día no se pisan
  // en la misma línea (uno taparía al otro); cada uno baja al
  // primer carril libre a su hora, como en un calendario.
  const finCarril = [];
  for (const linea of [...lineas].sort((a, b) => a.visibleDesde - b.visibleDesde)) {
    let carril = finCarril.findIndex((fin) => fin <= linea.visibleDesde);
    if (carril < 0) { carril = finCarril.length; finCarril.push(0); }
    linea.carril = carril;
    finCarril[carril] = linea.visibleHasta;
  }
  const carriles = Math.max(1, finCarril.length);
  const puntosSueltos = sueltos
    .filter((evento) => evento.at >= desde && evento.at < hasta)
    .map((evento) => ({ x: fraccion(evento.at), at: evento.at,
      activo: evento.activo, estimado: evento.estimado === true }));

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
  return { desde, hasta, lineas, carriles, puntosSueltos, puntos, puntosSucesos };
}

const hora = (at) => new Date(at).toLocaleTimeString([], {
  hour: '2-digit', minute: '2-digit',
});

/** Hora si es de hoy; fecha y hora si es de otro día. Una lectura
 * de ayer no se disfraza de hoy enseñando solo su hora. */
const fechaHora = (at, ahora) => {
  const fecha = new Date(at);
  const hoy = new Date(ahora);
  const mismoDia = fecha.getFullYear() === hoy.getFullYear()
    && fecha.getMonth() === hoy.getMonth()
    && fecha.getDate() === hoy.getDate();
  return mismoDia ? hora(at) : fecha.toLocaleString([], {
    day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit',
  });
};

/** Duración real en s/min/h, sin redondear a minutos un
 * intervalo de segundos ni fingir precisión que no consta. */
export function textoDuracion(ms) {
  const totalSegundos = Math.round(ms / 1000);
  const horas = Math.floor(totalSegundos / 3600);
  const minutos = Math.floor((totalSegundos % 3600) / 60);
  const segundos = totalSegundos % 60;
  const partes = [];
  if (horas) partes.push(`${horas} h`);
  if (minutos) partes.push(`${minutos} min`);
  if (segundos && partes.length < 2) partes.push(`${segundos} s`);
  return partes.length ? partes.join(' ') : '0 s';
}

const formatoValor = (valor) => new Intl.NumberFormat([], {
  maximumFractionDigits: 2,
}).format(valor);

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

/** Identidad declarada, limpia y sin repetir el título ni entre sí. */
export function identidadDeclarada(datos, titulo) {
  const identidad = datos?.identidad;
  if (!identidad || typeof identidad !== 'object') return [];
  const partes = [];
  for (const clave of ['nombre', 'tipo', 'marca', 'habitacion', 'casa']) {
    const valor = identidad[clave];
    if (typeof valor !== 'string' || !valor.trim()) continue;
    const texto = valor.trim();
    if (texto === titulo || partes.includes(texto)) continue;
    partes.push(texto);
  }
  return partes;
}

/**
 * Bloque «sin dato»: capacidad declarada o aparato enlazado sin
 * valor que conste. Se dice tal cual, con su identidad si consta,
 * sin gráfico vacío ni estado relleno.
 */
export function bloqueSinDato(datos, textos = {}) {
  const bloque = elemento('div', 'datos-en-su-sitio');
  bloque.style.cssText = 'display:flex;flex-direction:column;gap:6px;margin-top:10px';
  const cabecera = elemento('div', 'field-label');
  cabecera.append(elemento('span', null,
    datos?.titulo || textos.hoy || 'Hoy'));
  cabecera.append(elemento('span', null, textos.sinDato || 'sin dato'));
  bloque.append(cabecera);
  const identidad = identidadDeclarada(datos, datos?.titulo);
  if (identidad.length) {
    bloque.append(elemento('div', 'sheet-note', identidad.join(' · ')));
  }
  return bloque;
}

/**
 * Si el bloque enseñaría algo: actual con texto o histórico
 * válido de hoy. La hoja lo usa para decir «sin dato» cuando
 * llega una bolsa de datos vacía o solo con fechas futuras,
 * en vez de quedarse en silencio como si hubiera dato.
 */
export function hayDatosEnSuSitio(datos, ahora = Date.now()) {
  if (!datos || typeof datos !== 'object') return false;
  if (typeof datos.actual?.texto === 'string' && datos.actual.texto) {
    return true;
  }
  const noFuturo = (lista) => lista.filter((item) => item.at <= ahora);
  const { intervalos, sueltos } = emparejarIntervalos(
    noFuturo(normalizarEventos(datos.eventos)));
  const sucesos = noFuturo(normalizarSucesos(datos.sucesos));
  const geo = geometriaDia({ intervalos, sueltos, sucesos, dia: ahora, ahora });
  if (geo.lineas.length || geo.puntosSueltos.length
    || geo.puntosSucesos.length) return true;
  const seriesCrudas = Array.isArray(datos.series) && datos.series.length
    ? datos.series : (datos.serie ? [datos.serie] : []);
  return seriesCrudas.some((serie) => geometriaDia({
    serie: noFuturo(normalizarSerie(serie?.muestras)), dia: ahora, ahora,
  }).puntos.length > 0);
}

/**
 * Bloque «actual + hoy» para la hoja del objeto seleccionado.
 * Devuelve null si no hay ni actual ni histórico válido del día:
 * sin dato no se enseña nada (ni gráfico vacío ni relleno).
 * `textos` trae las etiquetas ya traducidas desde panel.js.
 */
export function bloqueDatosEnSuSitio(datos, textos = {}, ahora = Date.now()) {
  if (!datos || typeof datos !== 'object') return null;
  // Nada fechado en el futuro se pinta como de hoy: una muestra
  // o un evento con fecha posterior a ahora no consta todavía.
  const noFuturo = (lista) => lista.filter((item) => item.at <= ahora);
  const { intervalos, sueltos } = emparejarIntervalos(
    noFuturo(normalizarEventos(datos.eventos)));
  const seriesCrudas = Array.isArray(datos.series) && datos.series.length
    ? datos.series : (datos.serie ? [datos.serie] : []);
  const series = seriesCrudas.map((serie) => ({
    titulo: typeof serie?.titulo === 'string' ? serie.titulo : '',
    unidad: typeof serie?.unidad === 'string' ? serie.unidad : '',
    estimada: serie?.estimada === true,
    geo: geometriaDia({
      serie: noFuturo(normalizarSerie(serie?.muestras)),
      dia: ahora, ahora,
    }),
  })).filter((serie) => serie.geo.puntos.length > 0);
  const sucesos = noFuturo(normalizarSucesos(datos.sucesos));
  const geo = geometriaDia({ intervalos, sueltos, sucesos, dia: ahora, ahora });
  const actualAtCrudo = fechaValida(datos.actual?.at);
  const actualAt = actualAtCrudo != null && actualAtCrudo <= ahora
    ? actualAtCrudo : null;
  const hayActual = typeof datos.actual?.texto === 'string' && datos.actual.texto;
  const hayHistorico = geo.lineas.length > 0 || geo.puntosSueltos.length > 0
    || series.length > 0 || geo.puntosSucesos.length > 0;
  if (!hayActual && !hayHistorico) {
    // Declarado pero sin valor: «sin dato», no silencio. Sin
    // declaración ni identidad, ningún bloque (como hasta ahora).
    return datos.declarado === true
      || identidadDeclarada(datos, datos.titulo).length
      ? bloqueSinDato(datos, textos) : null;
  }

  const bloque = elemento('div', 'datos-en-su-sitio');
  bloque.style.cssText = 'display:flex;flex-direction:column;gap:6px;margin-top:10px';
  const cabecera = elemento('div', 'field-label');
  cabecera.append(elemento('span', null, datos.titulo || textos.hoy || 'Hoy'));
  if (hayActual) {
    // Sin conexión es la última lectura, no el estado de ahora.
    const prefijo = datos.online === false
      ? `${textos.sinConexion || 'Sin conexión'} · ` : '';
    const estimado = datos.actual.estimado === true
      ? ` · ${textos.estimado || 'estimado'}` : '';
    cabecera.append(elemento('span', null, prefijo + (actualAt
      ? `${datos.actual.texto} · ${fechaHora(actualAt, ahora)}`
      : datos.actual.texto) + estimado));
  } else if (datos.declarado === true) {
    cabecera.append(elemento('span', null, textos.sinDato || 'sin dato'));
  }
  bloque.append(cabecera);
  const identidad = identidadDeclarada(datos, datos.titulo);
  if (identidad.length) {
    bloque.append(elemento('div', 'sheet-note', identidad.join(' · ')));
  }
  if (!hayHistorico) {
    bloque.append(elemento('div', 'sheet-note', textos.sinHistorico || 'Sin histórico'));
    return bloque;
  }

  const ancho = 320;
  // Una banda por magnitud (temperatura, humedad) y otra para
  // los intervalos: mezclarlas en una sola escala fingiría una
  // relación que los datos no dicen.
  const hayIntervalos = geo.lineas.length > 0
    || geo.puntosSueltos.length > 0 || geo.puntosSucesos.length > 0;
  const altoIntervalos = hayIntervalos ? 12 + geo.carriles * 12 : 0;
  const alto = 14 + series.length * 38 + altoIntervalos;
  const grafico = svg('svg', {
    viewBox: `0 0 ${ancho} ${alto}`, width: '100%', height: alto,
    role: 'img', 'aria-label': textos.hoy || 'Hoy',
  });
  // Eje del día en hora de reloj: en cambio de hora el día tiene
  // 23 o 25 h y las 12 h no caen a mitad del ancho.
  for (const h of [0, 6, 12, 18, 24]) {
    const marca = new Date(geo.desde);
    if (h === 24) marca.setTime(geo.hasta);
    else marca.setHours(h, 0, 0, 0);
    const x = ((marca.getTime() - geo.desde)
      / (geo.hasta - geo.desde)) * ancho;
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
  // Marca de «ahora»: el gráfico es de hoy y lo que queda a su
  // derecha aún no ha pasado; sin ella un intervalo sin cierre
  // parece llegar al fin del día.
  if (ahora >= geo.desde && ahora < geo.hasta) {
    const xAhora = ((ahora - geo.desde) / (geo.hasta - geo.desde)) * ancho;
    grafico.append(svg('line', {
      x1: xAhora, x2: xAhora, y1: 0, y2: alto - 14,
      stroke: 'currentColor', 'stroke-opacity': 0.45,
      'stroke-dasharray': '1 3',
    }));
    const etiquetaAhora = svg('text', {
      x: Math.min(ancho - 30, Math.max(0, xAhora - 12)), y: 9,
      'font-size': 9, fill: 'currentColor', 'fill-opacity': 0.75,
    });
    etiquetaAhora.textContent = textos.ahora || 'ahora';
    grafico.append(etiquetaAhora);
  }
  const yIntervalos = series.length * 38 + 12;
  for (const linea of geo.lineas) {
    const titulo = svg('title', {});
    const duracionTitulo = !linea.sinCierre
      && linea.visibleHasta > linea.visibleDesde
      ? ` · ${textoDuracion(linea.visibleHasta - linea.visibleDesde)}` : '';
    const estimadoTitulo = linea.estimado
      ? ` · ${textos.estimado || 'estimado'}` : '';
    titulo.textContent = (linea.sinCierre
      ? `${fechaHora(linea.inicio, ahora)} – ${textos.sinCierre || 'sin cierre registrado'}`
      : `${fechaHora(linea.inicio, ahora)} – ${fechaHora(linea.fin, ahora)}`)
      + duracionTitulo + estimadoTitulo;
    const yLinea = yIntervalos + linea.carril * 12;
    const trazo = svg('line', {
      x1: linea.x1 * ancho, x2: Math.max(linea.x2 * ancho, linea.x1 * ancho + 2),
      y1: yLinea, y2: yLinea, stroke: 'currentColor',
      'stroke-width': 6, 'stroke-linecap': 'round',
      ...(linea.estimado ? { 'stroke-opacity': 0.55 } : {}),
      ...(linea.sinCierre || linea.estimado
        ? { 'stroke-dasharray': '2 4' } : {}),
    });
    trazo.append(titulo);
    grafico.append(trazo);
  }
  for (const suelto of geo.puntosSueltos) {
    const titulo = svg('title', {});
    titulo.textContent = `${hora(suelto.at)} · ${
      suelto.activo ? (datos.etiquetaActivo || '') : (datos.etiquetaInactivo || '')}`
      + (suelto.estimado ? ` · ${textos.estimado || 'estimado'}` : '');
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
  series.forEach((serie, indice) => {
    const arriba = indice * 38;
    if (serie.titulo) {
      const etiqueta = svg('text', {
        x: 0, y: arriba + 9, 'font-size': 9, fill: 'currentColor',
        'fill-opacity': 0.6,
      });
      etiqueta.textContent = (serie.unidad
        ? `${serie.titulo} (${serie.unidad})` : serie.titulo)
        + (serie.estimada ? ` · ${textos.estimado || 'estimado'}` : '');
      grafico.append(etiqueta);
    }
    const coord = (p) => [p.x * ancho, arriba + 14 + p.y * 20];
    // Solo une muestras reales sin un hueco largo entre ellas;
    // ningún punto inventado ni interpolación del hueco.
    for (const segmento of segmentosSerie(serie.geo.puntos)) {
      if (segmento.length < 2) continue;
      grafico.append(svg('polyline', {
        points: segmento.map((p) => coord(p).join(',')).join(' '),
        fill: 'none', stroke: 'currentColor', 'stroke-width': 1.8,
        ...(serie.estimada
          ? { 'stroke-dasharray': '3 3', 'stroke-opacity': 0.6 } : {}),
      }));
    }
    for (const p of serie.geo.puntos) {
      const [x, y] = coord(p);
      const titulo = svg('title', {});
      const unidad = serie.unidad ? ` ${serie.unidad}` : '';
      titulo.textContent = `${hora(p.at)} · ${formatoValor(p.valor)}${unidad}`;
      const punto = svg('circle', { cx: x, cy: y, r: 2.6, fill: 'currentColor' });
      punto.append(titulo);
      grafico.append(punto);
    }
  });
  bloque.append(grafico);

  // Los intervalos de hoy en palabras: cada apertura con su cierre
  // real, y el total solo de los intervalos cerrados que constan
  // (uno sin cierre no suma un tiempo fingido).
  if (geo.lineas.length || geo.puntosSueltos.length) {
    const activo = datos.etiquetaActivo || textos.activo || 'Activo';
    const inactivo = datos.etiquetaInactivo || textos.inactivo || 'Inactivo';
    let totalMs = 0;
    let hayCerrados = false;
    let aperturasHoy = 0;
    for (const linea of geo.lineas) {
      if (linea.inicio >= geo.desde) aperturasHoy += 1;
      // La duración que se suma a hoy es la parte de hoy; una
      // apertura de anoche no suma sus horas de ayer al total.
      const duracionMs = linea.sinCierre ? null
        : linea.visibleHasta - linea.visibleDesde;
      if (duracionMs != null) { totalMs += duracionMs; hayCerrados = true; }
      const yaAbierta = linea.recortadoInicio
        ? ` · ${textos.yaAbierta || 'ya abierta al empezar el día'}` : '';
      bloque.append(elemento('div', 'sheet-note', (linea.sinCierre
        ? `${activo} ${fechaHora(linea.inicio, ahora)}`
          + ` · ${textos.sinCierre || 'sin cierre registrado'}${yaAbierta}`
        : `${activo} ${fechaHora(linea.inicio, ahora)}`
          + ` · ${inactivo} ${fechaHora(linea.fin, ahora)}`
          + (duracionMs > 0 ? ` · ${textoDuracion(duracionMs)}` : '')
          + yaAbierta)
        + (linea.estimado ? ` · ${textos.estimado || 'estimado'}` : '')));
    }
    // Un cierre sin apertura registrada se dice tal cual, no se
    // queda solo como un punto sin explicar en el gráfico.
    for (const suelto of geo.puntosSueltos) {
      bloque.append(elemento('div', 'sheet-note',
        `${suelto.activo ? activo : inactivo} ${hora(suelto.at)}`
        + ` · ${textos.sinApertura || 'sin apertura registrada'}`
        + (suelto.estimado ? ` · ${textos.estimado || 'estimado'}` : '')));
    }
    if (hayCerrados && totalMs > 0) {
      // Sin aperturas empezadas hoy (venía abierta de anoche) no
      // se dice «0 aperturas»: solo el total de hoy que consta.
      const aperturas = aperturasHoy === 0 ? ''
        : aperturasHoy === 1
          ? `${textos.unaApertura || '1 apertura hoy'} · `
          : `${aperturasHoy} ${textos.intervalosHoy || 'aperturas hoy'} · `;
      bloque.append(elemento('div', 'sheet-note',
        `${aperturas}${textoDuracion(totalMs)}`
        + ` ${textos.totalAbierta || 'en total'}`));
    }
  }
  // Termómetro: mínimo, máximo y última muestra de hoy salen de
  // las muestras reales del día, cada extremo con su hora y su
  // unidad declarada; sin muestras no se enseña.
  for (const serie of series) {
    const puntos = serie.geo.puntos;
    const minimo = puntos.reduce((a, b) => (b.valor < a.valor ? b : a));
    const maximo = puntos.reduce((a, b) => (b.valor > a.valor ? b : a));
    const ultima = puntos[puntos.length - 1];
    const unidad = serie.unidad ? ` ${serie.unidad}` : '';
    const prefijo = (serie.titulo ? `${serie.titulo} · ` : '')
      + (serie.estimada ? `${textos.estimado || 'estimado'} · ` : '');
    bloque.append(elemento('div', 'sheet-note',
      prefijo
      + `${textos.minimoHoy || 'mínimo'} ${formatoValor(minimo.valor)}${unidad}`
      + ` (${hora(minimo.at)})`
      + ` · ${textos.maximoHoy || 'máximo'} ${formatoValor(maximo.valor)}${unidad}`
      + ` (${hora(maximo.at)})`
      + ` · ${textos.ultimaMuestra || 'última'} `
      + `${formatoValor(ultima.valor)}${unidad} (${hora(ultima.at)})`));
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
