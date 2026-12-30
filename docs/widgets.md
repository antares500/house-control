# Widgets, controles y acciones rápidas

House Control pone la casa en la pantalla de inicio, la pantalla bloqueada y el Centro de control del iPhone, y en el
escritorio y el Centro de control del Mac. Todos los widgets están vivos: toca una lámpara, una escena o un aire
acondicionado y se conmuta sin abrir la app.

## Qué hay

| Widget | Tamaños | Qué hace |
| --- | --- | --- |
| **Casa** | pequeño, mediano, grande · extragrande en el Mac | La casa como un pequeño modelo 3D, cada lámpara brillando en el suelo de su habitación con su propio color, los aires acondicionados soplando en sus paredes. El mediano añade escenas y el botón de encendido; el grande añade la franja de clima y convierte cada lámpara del modelo en un botón; el extragrande del Mac añade habitaciones. |
| **Escenas** | pequeño, mediano | Cuatro escenas como botones grandes; la activa está encendida. |
| **Luz** | pequeño · pantalla bloqueada (círculo) | Una lámpara que eliges, con su color y brillo. Toca para conmutar. |
| **Habitación** | mediano, grande | Todas las lámparas de una habitación. El grande muestra la habitación sola en 3D, su aire acondicionado y **Todo encendido / Todo apagado**. |
| **Clima** | pequeño, mediano · pantalla bloqueada (círculo, rectángulo) | La consigna de un aire acondicionado en un dial con la temperatura de la habitación, encendido y − / +. |
| **Estado de la casa** | pantalla bloqueada (círculo, rectángulo, en línea) | Lámparas encendidas, el aire acondicionado, la escena activa. |

Controles (iOS 18 y macOS 26): **Todas las luces** (conmutador), **Luz** (conmutador, elige la lámpara), **Escena** (botón, elige la
escena) y **Aire acondicionado** (conmutador, elige el aire). En el iPhone van al Centro de control, a la pantalla
bloqueada y al botón de acción; en el Mac, al Centro de control y a la barra de menús. El iPhone también tiene
**House Control** (botón): abre la app en la casa, el editor de planos o los ajustes, y muestra cómo está la casa
cuando se hace ancho («6 encendidas · AC 23°»).

Acciones rápidas (iPhone): mantén pulsado el icono de la app para hasta cuatro de tus escenas, lámparas y aires acondicionados.
Elígelas en **Ajustes → Acciones rápidas**: añade con **+**, arrastra para reordenar, desliza para quitar. Cada casa tiene su propio conjunto;
hasta que elijas, el icono ofrece tres escenas y **Apagar todas las luces**.

Los widgets siguen los aspectos del sistema: color completo, la pantalla de inicio tintada y transparente, StandBy y la pantalla bloqueada
(el modelo se convierte en un dibujo de líneas con las lámparas encendidas destacadas).

## Cómo funciona

```
página del panel (web/src/widgets.js) ──"widgets"──▶ app ──▶ App Group: Widgets/home.json ──▶ los widgets se redibujan
                                                  ▲
toque en widget ─▶ AppIntent ─▶ HomeSnapshot.apply ─▶ home.json (al instante) + actions.json ──notificación Darwin──┘
```

- La página del panel publica una **instantánea** tras cada cambio: habitaciones, lámparas, aires acondicionados, huellas de muebles y escenas con
  su estado (`HomeSnapshot` en `core/Sources/HouseCore/HomeSnapshot.swift`). La app la guarda en el contenedor del App Group
  (`SharedHome.swift`) y recarga los widgets, como mucho un par de veces por segundo.
- Un toque ejecuta un App Intent en la extensión de widgets (`widgets/Sources/Intents.swift`). Aplica el cambio a la
  instantánea con las mismas reglas que el almacén del panel (escenas, límites, «una temperatura blanca elimina el color») para que el
  widget se redibuje con el resultado al instante, y encola la acción.
- **Mac:** la app corre en la barra de menús, toma la cola en milisegundos (una notificación Darwin la despierta) y ejecuta
  cada acción a través del panel — el mismo camino que un clic allí, así que llega a Smart Life, Home Assistant, Hue y
  la isla. El widget espera a eso y se redibuja con el resultado real.
- **iPhone:** la app normalmente no está en marcha. La extensión envía el cambio ella misma a Home Assistant, Hue y
  Smart Life, con las conexiones que la app guarda en el grupo de llavero que comparte con sus widgets (la sesión de Smart Life
  se relee cuando el otro proceso la refrescó). A Apple Home no se puede llegar desde un widget: esas acciones
  esperan en la cola y la app las lleva a cabo al abrirse. La app muestra entonces lo que hicieron los widgets.
- Una acción que la app aún tiene que llevar a cabo se descarta a los diez minutos (nadie espera que una lámpara se conmute una hora
  después), y una acción solo se ejecuta para la casa en la que se creó.
- Los archivos se leen y escriben bajo un único `flock`, para que la app y un widget nunca vean la mitad del trabajo del otro.

## Código

| Dónde | Qué |
| --- | --- |
| `core/Sources/HouseCore/HomeSnapshot.swift` | La instantánea, `HomeAction`, las reglas de escenas y conmutación (probadas en `WidgetTests.swift`) |
| `core/Sources/HouseCore/SharedHome.swift` | Archivos del App Group, la cola de acciones, el bloqueo, notificaciones Darwin |
| `core/Sources/HouseCore/WidgetBridge.swift` | El lado de la app: guarda instantáneas, pasa las acciones encoladas al panel |
| `web/src/widgets.js` | Construye la instantánea en la página del panel y ejecuta las acciones encoladas (`house.widget`) |
| `widgets/Sources/` | Widgets, controles, intents y el modelo isométrico (`HouseModel.swift`), compartidos por iPhone y Mac |
| `widgets/Sources/OpenApp.swift` | El intent que abre la app en una pantalla; también compilado en la app de iPhone, donde se ejecuta |
| `widgets/project.yml` | La extensión de widgets del Mac (compilada e incrustada por `scripts/build-app.sh`) |
| `ios/project.yml` | La extensión de widgets del iPhone (target `HouseWidgets`) |
| `ios/Sources/QuickActions.swift` | Las acciones rápidas del icono y su editor |

## Compilar y probar

- **Simulador de iPhone:** `./scripts/ios-sim.sh`, luego mantén pulsada la pantalla de inicio → **Editar** → **Añadir widget** →
  House Control. El script firma la compilación del simulador con tu certificado Apple Development si lo hay:
  el simulador solo ofrece lámparas, habitaciones y aires acondicionados para elegir en una app firmada con equipo.
- **Mac:** `CODESIGN_IDENTITY="Apple Development: …" ./scripts/build-app.sh`, abre la app, luego clic derecho en el
  escritorio → **Editar widgets…** → House Control. `SKIP_WIDGETS=1` compila la app sin ellos.
- **Imágenes fijas de cada widget**, sin WidgetKit: `cd widgets && swift run render-widgets` (escribe PNG desde
  `Resources/sample-home.json`; pasa una instantánea para dibujar otra casa, `--size mac` para los tamaños de escritorio).
  `node widgets/make-sample.mjs` regenera la muestra desde el apartamento de demostración.

## Firma y el App Group

- iPhone: `group.io.github.0xprobabillity.HouseControl` más el grupo de llavero
  `$(AppIdentifierPrefix)io.github.0xprobabillity.HouseControl`. La firma automática registra ambos para tu equipo.
- Mac: `<TEAM>.io.github.0xprobabillity.HouseControl`, con el equipo de firma como prefijo para no necesitar perfil de
  aprovisionamiento; `build-app.sh` lee el equipo del certificado. La extensión de widgets está en sandbox (WidgetKit lo exige),
  la app no.
- Una compilación firmada ad hoc (la imagen de disco de la release) no tiene equipo: el grupo es entonces el
  `io.github.0xprobabillity.HouseControl` a secas. La app puede escribirlo; si macOS deja que una extensión de widgets
  ad hoc y en sandbox lo lea aún no se ha probado. Si los widgets muestran ahí el apartamento de demostración, compila la app con tu propio
  certificado Apple Development (gratuito).
