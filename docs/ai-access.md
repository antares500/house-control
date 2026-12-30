# Acceso para IA

Dale a ChatGPT, Claude o cualquier otro asistente de IA un enlace privado a tu casa. Podrá ver cada habitación, encender y
regular las luces, manejar los aires acondicionados y las escenas — y cambiar el propio modelo 3D: envíale fotos de tu
salón y pídele que reconstruya la habitación, o dile que has movido el sofá.

No hay servidor de House Control ni cuenta. Tu Mac responde al asistente directamente, a través de un túnel que existe
solo mientras el Acceso para IA está activado.

<p align="center">
  <img src="ai-access.png" width="420" alt="La ventana de Acceso para IA: el enlace privado, formas de conectar un asistente, permisos y el registro de actividad en vivo">
</p>

## Empezar

1. Clic derecho en el icono de la barra de menús → **Acceso para IA…** (o el engranaje del panel → **Acceso para IA…**).
2. Pulsa **Iniciar Acceso para IA**. Unos segundos después la ventana muestra tu enlace privado.
3. Entrégaselo a un asistente — ver [Conectar un asistente](#conectar-un-asistente).

Mientras el enlace está vivo, aparecen destellos junto a la casa en la barra de menús y una insignia **IA** en el panel.
Todo lo que un asistente lee o hace aparece en el registro de **Actividad** de la ventana según ocurre, y el panel y
la isla junto al notch muestran cada cambio con destellos.

**Detener Acceso para IA** lo termina al instante. Cada inicio crea un enlace nuevo; uno antiguo nunca vuelve a funcionar.

## Cómo funciona

```
asistente ──HTTPS──▶ túnel rápido de Cloudflare ──▶ cloudflared en tu Mac ──▶ 127.0.0.1 (House Control) ──▶ tus dispositivos
```

- House Control escucha solo en la interfaz de loopback (puerto 7419, o cualquier otro libre). Nada en tu red lo ve.
- Para ser alcanzable desde los servidores de ChatGPT o Claude, el Mac abre un
  [Cloudflare Quick Tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/do-more-with-tunnels/trycloudflare/) gratuito:
  una dirección aleatoria `https://….trycloudflare.com` que existe mientras `cloudflared` corre. No hace falta cuenta de Cloudflare.
  Si `cloudflared` no está instalado (`brew install cloudflared`), la ventana ofrece descargarlo de las releases de GitHub
  de Cloudflare y solo lo conserva si lleva la firma Developer ID de Cloudflare.
- Cada dirección lleva una clave aleatoria de 128 bits: `https://….trycloudflare.com/<key>/…`. Sin la clave, todas las rutas
  responden 404.
- **Solo este Mac** se salta el túnel: el enlace es `http://127.0.0.1:7419/<key>`, para apps que corren en el Mac
  (Claude Code, Cursor, VS Code, LM Studio, scripts).

## En iPhone y iPad

Acceso IA también vive en la app de iOS (Ajustes → **Acceso IA**, y en el flujo de casa nueva), con una
diferencia honesta: iOS no puede correr `cloudflared`, así que no hay túnel ni enlace de internet. El enlace es local:

```
asistente en la misma Wi-Fi ──HTTP──▶ este iPhone (token privado en la ruta) ──▶ la página del panel
```

- Está **apagado por defecto**. Encenderlo es el consentimiento: la pantalla dice que cualquiera en esa Wi-Fi que
  tenga el enlace puede hacer lo que permitan los interruptores, iOS pide permiso de red local y el servidor solo
  escucha en la red local (nunca datos móviles) con la app en primer plano. Salir a segundo plano lo para, cada
  arranque hace un enlace nuevo y se para solo a la hora salvo que lo cambies.
- La pantalla enseña el enlace privado, la dirección MCP y el token (el token ya va dentro del enlace).
  Conecta un cliente MCP que corra en la misma red (Claude Code, Cursor…) con la dirección MCP, o pasa el
  enlace a un asistente que pueda abrir páginas en esa red.
- **Las fotos funcionan igual que en el Mac**: enséñaselas a tu asistente en su propia app y pídele que
  reconstruya la habitación; edita el plano por el enlace y comprueba su trabajo con `render_home`. House
  Control no tiene modelo propio y nunca mira las fotos.
- Un chat en la nube (ChatGPT o Claude en la web) no puede abrir una dirección de tu Wi-Fi. Para eso, usa
  Acceso IA en el Mac, cuyo túnel existe justo para eso.
- El escaneo LiDAR está también en la edición principal de iOS (casa nueva → **Escanear con LiDAR**, y en
  Ajustes): en un aparato sin LiDAR la entrada queda visible y dice qué hace falta en vez de esconderse.

## Conectar un asistente

### Cualquier chat (pega el enlace)

Pulsa **Copiar para un chat** y pégalo en ChatGPT, Claude, Gemini, Perplexity o Grok junto con lo que quieres:

> Puedes controlar mi casa con House Control. Abre este enlace privado y sigue sus instrucciones: https://….trycloudflare.com/k3Vb…
> Regula el salón al 30 % y enfría el dormitorio a 22°.

El enlace abre una guía escrita para asistentes de IA: las reglas, el estado de cada dispositivo y un **enlace de acción**
listo para cada cosa que puede hacer (`…/do/light/living.main/brightness/30`). Abrir un enlace de acción la realiza y responde
con el nuevo estado, así que incluso un asistente que solo puede navegar puede manejar la casa.

Cambiar el modelo 3D necesita más que abrir enlaces. Para eso, conecta House Control como conector:

### Claude

**Ajustes → Conectores → Añadir conector personalizado**, llámalo *House Control* y pega la **dirección MCP** de la
pestaña **Claude** (`https://….trycloudflare.com/<key>/mcp`). En un chat, actívalo desde el menú de herramientas. Adjunta fotos y pide
*«este es mi salón — reconstrúyelo en 3D»*.

### ChatGPT

**Ajustes → Apps y conectores → Avanzado → Modo desarrollador**, luego **Crear** un conector con la dirección MCP y
**Sin autenticación**. En un chat, elige el modo desarrollador y añade House Control.

### Claude Code, Cursor y otros clientes MCP

```bash
claude mcp add --transport http house-control https://….trycloudflare.com/<key>/mcp
```

```json
{ "mcpServers": { "house-control": { "url": "https://….trycloudflare.com/<key>/mcp" } } }
```

### Tu propio agente o script

Las mismas herramientas como HTTP simple con JSON:

| Petición | Hace |
| --- | --- |
| `GET  /<key>/` | La guía (Markdown), con el estado actual y todos los enlaces de acción |
| `GET  /<key>/api/tools` | Las herramientas con sus esquemas JSON |
| `POST /<key>/api/<tool>` | Ejecuta una herramienta; el cuerpo son sus argumentos. Responde `{"ok", "result", "data", "image"}` |
| `GET  /<key>/openapi.json` | OpenAPI 3.1 para lo anterior (acciones de GPT personalizados, frameworks de agentes) |
| `GET  /<key>/plan.json` | El plano |
| `GET  /<key>/do/…` | Los enlaces de acción |
| `POST /<key>/mcp` | Model Context Protocol, Streamable HTTP (respuestas JSON, sin eventos enviados por el servidor) |

```bash
curl -X POST https://….trycloudflare.com/<key>/api/set_lights -d '{"lights": ["living"], "brightness": 40}'
```

## Qué puede hacer un asistente

| Herramienta | Hace |
| --- | --- |
| `get_home` | Cada habitación con sus luces y aires acondicionados, qué puede hacer cada uno y qué está haciendo, y las escenas |
| `set_lights` | Encender, apagar, conmutar, brillo (%), temperatura de blanco (K), color — por ids, habitaciones enteras, nombres o `all` |
| `set_air_conditioners` | Encender, apagar, temperatura objetivo, modo, velocidad del ventilador, y un temporizador que lo apaga solo |
| `activate_scene` | Ejecuta una escena |
| `get_floor_plan` | El plano tras el modelo 3D, las reglas de coordenadas y el catálogo de muebles |
| `edit_floor_plan` | Una lista de operaciones aplicadas juntas: `furnish_room` (sustituir todo en una habitación — el caso de la foto), añadir / actualizar / quitar habitaciones, muebles, puertas y ventanas, luces, aires acondicionados y escenas |
| `replace_floor_plan` | Un plano completamente nuevo, p. ej. dibujado desde un boceto |
| `undo_floor_plan_edit` | Restaura el plano tal como estaba antes del último cambio |
| `render_home` | Una imagen del modelo 3D, entero o una habitación, para que el asistente compruebe su trabajo |

Las ediciones se comprueban antes de guardarse (muebles desconocidos, ids solapados, habitaciones que no cuadran se rechazan con
un motivo sobre el que el asistente puede actuar). El modelo en tu pantalla se actualiza al instante, los iPhone emparejados lo reciben, y
**Deshacer edición de la casa** en la ventana — o el propio asistente — lo revierte.

## Qué puede hacer

Los interruptores de **Qué puede hacer** surten efecto de inmediato, incluso con el enlace vivo:

- **Luces, clima y escenas** — desactivado, el enlace queda de solo lectura para los dispositivos.
- **Tu casa 3D** — desactivado, oculta las herramientas de edición.
- **Detener el enlace automáticamente** tras 1 hora, 8 horas (por defecto) o nunca.

## Privacidad y seguridad

- Cualquiera que tenga el enlace puede hacer lo que permitan los interruptores hasta que lo detengas. Trátalo como una llave de casa; la guía dice a los
  asistentes que nunca lo repitan. Ante la duda, pulsa **Enlace nuevo**.
- El proveedor del asistente (OpenAI, Anthropic…) ve lo que el asistente lee: nombres de habitaciones y dispositivos y su estado,
  y el plano. Nunca ve tu inicio de sesión de Smart Life ni los IDs de tus dispositivos reales — se sustituyen por
  `"linked": true`, y un plano que escriba el asistente los conserva como estaban. Los dispositivos enlazados a hardware real no se pueden
  quitar a través del enlace.
- Cloudflare retransmite la conexión: HTTPS del asistente a Cloudflare, un túnel cifrado de Cloudflare a tu
  Mac. Como cualquier proxy HTTPS, el borde de Cloudflare maneja el tráfico intermedio. Usa **Solo este Mac** cuando el asistente
  corre en el propio Mac.
- Del Acceso para IA no se guarda nada salvo tus tres ajustes. El enlace existe solo en memoria; un `cloudflared` que quede
  tras un cuelgue se detiene en el siguiente arranque.
- Las peticiones tienen límite de frecuencia (240 por minuto) y los cuerpos están limitados a 4 MB.

## Solución de problemas

| Síntoma | Causa |
| --- | --- |
| «Cloudflare está limitando los túneles rápidos nuevos» | Los túneles rápidos tienen límite de frecuencia por IP. Espera un minuto y empieza de nuevo |
| El asistente dice que no puede abrir el enlace | Algunos modos de chat solo abren páginas que encontraron buscando. Pega el enlace en su propia línea, pídele que lo abra, o usa un conector |
| El asistente abrió la guía pero no los enlaces de acción | Pídele que abra el enlace de esa acción — o conéctalo como conector MCP |
| Un conector dejó de funcionar | El enlace cambió: cada inicio crea uno nuevo. Pega la nueva dirección MCP en el conector |
| «El usuario está mirando un plano de demostración» | Tu casa está guardada pero se muestra una demostración; elige **Mi casa** en el menú del engranaje del panel |

Para probar, `HOUSE_OPEN_AGENT=1` abre la ventana al arrancar (`start` también lo inicia), `HOUSE_AGENT_REACH=local|internet`
sustituye el alcance guardado para una ejecución, y `HOUSE_AGENT_LINK_FILE=<ruta>` escribe el enlace vivo en un archivo.
