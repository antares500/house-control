<p align="center">
  <img src="docs/icon.png" width="112" alt="Icono de House Control">
</p>

<h1 align="center">House Control</h1>

<p align="center">
  Tu casa como un modelo 3D vivo — en la barra de menús del Mac, alrededor de su notch y en tu iPhone —<br>
  controlando sus luces, enchufes y aires acondicionados a través de Smart Life, Home Assistant, Philips Hue, Homebridge y Apple Home.
</p>

<p align="center">
  <a href="#descargar"><b>Descargar</b></a> &nbsp;·&nbsp;
  <a href="#compilar-y-ejecutar"><b>Compílalo tú</b></a> &nbsp;·&nbsp;
  <a href="#apoya-el-proyecto"><b>Apoya el proyecto</b></a>
</p>

<p align="center">
  <img src="docs/hero.png" alt="El panel, una ficha de aire acondicionado y una ficha de luz de color">
</p>

## Qué hace

- **Vive en la barra de menús.** Haz clic en el icono de la casa y cae un panel; haz clic en cualquier otro sitio y desaparece.
- **Tu plano en 3D.** Habitaciones, paredes, puertas, ventanas y muebles se construyen desde un archivo JSON. Gíralo del todo
  y muévelo: en el Mac arrastra para girar, dos dedos en el trackpad para mover, pellizca para acercar.
  Las lámparas iluminan la escena como iluminan la habitación; un aire acondicionado en marcha sopla aire visible.
- **Luces.** Toca para conmutar, arrastra sobre una tarjeta para regular, abre una luz para brillo, temperatura de blanco y color.
- **Aires acondicionados.** Encendido, temperatura objetivo, modo y velocidad del ventilador, con la temperatura de la habitación de un sensor real si tienes uno,
  y un temporizador que apaga uno solo.
- **Cámaras.** Una cámara en la pared de una habitación, con su imagen en vivo en el propio panel: tócala para pantalla completa,
  instantáneas, visión nocturna, detección de movimiento, grabación, modo privacidad y, para una cámara que gira, flechas para apuntarla.
  Cámaras de Home Assistant y Smart Life, o cualquier cámara de tu red por su propia dirección de flujo (HLS,
  MJPEG, JPEG). Una cámara no enlazada es una cámara de demostración que filma el propio modelo 3D. Ver [Cámaras](#cámaras).
- **Robots aspiradores.** Un robot y su base en el modelo 3D que recorre sus habitaciones mientras limpia y vuelve
  a casa por las puertas. Inicia, pausa, mándalo a casa, haz que pite, limpia solo las habitaciones que elijas, ajusta aspiración y
  fregado. Roborock (con tu cuenta de la app Roborock), Home Assistant (Xiaomi, Ecovacs, iRobot y el resto) y
  aspiradores Smart Life. Ver [Robots aspiradores](#robots-aspiradores).
- **Televisores.** Un televisor sobre su mueble o en la pared, su pantalla encendida en los colores de la app que tenga — rojo YouTube,
  negro y rojo Netflix — arrojando esa luz a la habitación. En el panel un mando: un panel táctil con OK, atrás,
  inicio y menú, reproducir y pausar, volumen y silencio, canales, las apps para abrir y las entradas, y escribir en la
  búsqueda del televisor. Android TV y Google TV (TCL, Xiaomi, Sony, Philips, Hisense…), Samsung, LG, Roku y Google Cast,
  emparejados directamente por Wi-Fi, más los televisores de Home Assistant y Homebridge. Ver [Televisores](#televisores).
- **Navidad.** Un árbol de Navidad o una guirnalda en un enchufe inteligente: elige su estilo, altura, agujas, bolas y adorno superior,
  luego el color de sus luces (multicolor, cálido, frío, azul…) y lo que hacen (fijo, parpadeo, persecución, fundido).
  El botón **Navidad** viste toda la casa — nieve cayendo fuera, abetos nevados y un muñeco de nieve, luces a lo largo de
  sus paredes y alrededor de sus ventanas, y de vez en cuando el trineo de Papá Noel volando por encima — y enciende cada árbol y
  guirnalda. Ver [Navidad](#navidad).
- **Escenas.** Un toque pone cada luz y aire acondicionado — «Acogedor», «Película», «Noche», o las tuyas.
- **Un editor visual.** Dibuja las habitaciones, coloca muebles, sitúa lámparas y aires acondicionados, y enlaza cada uno a un dispositivo real.
- **Tus dispositivos, vivan donde vivan.** Smart Life / Tuya, Home Assistant (y las miles de marcas que maneja),
  Philips Hue, Homebridge (y cada plugin que ejecutes en él) y Apple Home — mezclados libremente en una casa. Un enchufe inteligente
  puede verse como la lámpara que alimenta o como un enchufe en la pared. Ver [Conectar dispositivos reales](#conectar-dispositivos-reales).
- **Una isla alrededor del notch.** Apoya el puntero en el notch del MacBook y un pequeño modelo vivo de la casa cae
  de él, con escenas y cada dispositivo a un clic. Ver [La isla](#la-isla).
- **Acceso para IA.** Dale a ChatGPT, Claude o cualquier asistente de IA un enlace privado — o conéctalo por MCP — y maneja tus
  luces y aires acondicionados, y reconstruye habitaciones en el modelo 3D desde tus fotos. Servido por tu Mac; Detener lo termina.
  Ver [Acceso para IA](#acceso-para-ia).
- **Widgets y controles.** La casa en 3D en la pantalla de inicio del iPhone y el escritorio del Mac, escenas, lámparas y
  aires acondicionados a un toque, controles de pantalla bloqueada y Centro de control, y acciones rápidas en el icono de la app.
  Ver [Widgets](#widgets).
- **Una app de iPhone y iPad que no necesita Mac.** Dibuja la casa, conecta Smart Life, Home Assistant, Hue, Homebridge y Apple
  Home y enlaza los dispositivos, todo en el teléfono. Empareja un Mac después y ambos se mantienen en sincronía, edites el que edites.
  Ver [App de iPhone](#app-de-iphone).
- **Diez idiomas** en iPhone y iPad: inglés, japonés, francés, español, alemán, italiano, griego, turco,
  chino tradicional y ruso, siguiendo el dispositivo o elegidos en **Ajustes → Idioma**.
- **Funciona sin hardware.** Hasta que inicies sesión, cada dispositivo está simulado, así que puedes probarlo todo primero.

Ambas apps son una pequeña carcasa nativa en Swift (AppKit en el Mac, SwiftUI en el iPhone) alrededor de una
interfaz web con [Three.js](https://threejs.org), y comparten sus clientes de dispositivos y la sincronización como un paquete Swift.
Sin frameworks, sin Electron, sin servidor, sin cuenta propia.

## Descargar

1. Consigue `HouseControl-<version>.dmg` en [Releases](https://github.com/0xProbabillity/house-control/releases).
   Corre en macOS 13 o posterior, Apple silicon e Intel.
2. Ábrelo y arrastra **House Control** a **Aplicaciones**.
3. Abre **House Control** desde Aplicaciones. La primera vez, macOS lo detiene con *«Apple no pudo verificar…»*,
   porque la app no está firmada con un Developer ID de pago de Apple (ver [por qué](#por-qué-la-app-no-está-notarizada)).
   Permítelo una vez:
   - **macOS 15 Sequoia y posterior:** haz clic en **Listo**, abre **Ajustes del Sistema → Privacidad y seguridad**, baja
     hasta *«House Control fue bloqueada…»*, haz clic en **Abrir igualmente** y confirma con tu contraseña.
   - **macOS 13–14:** Control-clic en la app en Aplicaciones, elige **Abrir**, luego **Abrir** otra vez.
   - O, en Terminal: `xattr -dr com.apple.quarantine "/Applications/House Control.app"`
4. Busca la casa en la barra de menús — no hay icono en el Dock ni ventana. Haz clic en ella.

Lo nuevo en cada release: [CHANGELOG.md](CHANGELOG.md).

Empieza con un plano de demostración incluido, así que puedes probarlo todo antes de conectar nada. Luego:
[hazla tu casa](#hazla-tu-casa) y [conecta dispositivos reales](#conectar-dispositivos-reales).
Para que arranque con tu Mac, añádela en **Ajustes del Sistema → General → Ítems de inicio de sesión**.

### Comprueba lo que descargaste

Cada imagen de release la compila [GitHub Actions](.github/workflows/release.yml) desde el commit del tag — no en
el Mac de nadie — y viene con su SHA-256 y una atestación firmada de procedencia de compilación:

```bash
shasum -a 256 -c HouseControl-<version>.dmg.sha256
gh attestation verify HouseControl-<version>.dmg --repo 0xProbabillity/house-control
```

El segundo comando demuestra que la imagen la compiló el workflow de este repositorio, y muestra desde qué commit.
Las imágenes desde la 1.0.0 llevan atestación; la 0.1.0 se compiló cuando el repositorio aún era privado, cuando GitHub
no guarda atestaciones para cuentas gratuitas, así que de ella solo se puede comprobar el SHA-256.

### Por qué la app no está notarizada

Notarizar necesita un Developer ID de Apple, y ese certificado lleva el nombre legal de una persona dentro de cada copia de
la app. House Control se distribuye firmado ad hoc en su lugar, y se gana la confianza a la manera del código abierto: el código está todo aquí,
la release se compila en público, y puedes [compilarlo tú](#compilar-y-ejecutar) en un par de minutos.

### Quitarla

Sal de ella (clic derecho en el icono de la barra de menús → **Salir**), borra **House Control** de Aplicaciones y, para quitar también tu
plano y conexiones, `~/Library/Application Support/HouseControl/`.

## Requisitos

| | |
| --- | --- |
| macOS | 13 Ventura o posterior |
| Herramientas de línea de comandos de Xcode | Swift 5.9 o posterior — `xcode-select --install` |
| Node.js | 20.19+ o 22.12+ |
| Para la app de iPhone | Xcode 16 o posterior, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`), iOS 17+ |

## Compilar y ejecutar

```bash
git clone https://github.com/0xProbabillity/house-control.git
cd house-control
./scripts/build-app.sh
open build/HouseControl.app
```

El script compila la interfaz web con Vite, la carcasa nativa con SwiftPM, y monta un `build/HouseControl.app` firmado ad hoc.
La primera compilación descarga los paquetes npm; las siguientes tardan unos segundos.

La app se firma ad hoc. Si recompilas a menudo y usas la sincronización con iPhone, fírmala con tu propio certificado en su lugar, para que
macOS no pida el permiso de Red local tras cada compilación:
`CODESIGN_IDENTITY="Apple Development: you@example.com (ABCDE12345)" ./scripts/build-app.sh`.

Para quedártela, arrastra `build/HouseControl.app` a `/Applications`. Para que arranque con tu Mac, activa **Abrir al iniciar
sesión** en **Ajustes** (⌘, o el menú de clic derecho del icono de la barra de menús → **Ajustes…**); aparece en
**Ajustes del Sistema → General → Ítems de inicio de sesión**, donde también se puede desactivar.

No hay icono en el Dock ni ventana principal: busca la casa en la barra de menús. Su ventana de **Ajustes** (⌘, desde cualquier
ventana de House Control, o **Ajustes…** en el menú de clic derecho y el menú del engranaje del panel) tiene todo en un sitio:
Abrir al iniciar sesión y la isla, tus planos, Smart Life, Home Assistant, Hue y Apple Home, emparejamiento con iPhone,
Acceso para IA y Acerca de.

## Usarla

| Haz esto | Para conseguir esto |
| --- | --- |
| Clic en el icono de la barra de menús | Abrir o cerrar el panel |
| Clic derecho en el icono de la barra de menús | Ajustes, Editar casa, Cargar plano, Mostrar archivo del plano, Mostrar registro de dispositivos, Mostrar isla, Abrir al iniciar sesión, Emparejar teléfono, Acceso para IA, Recargar, Salir |
| `⌘,` | Ajustes |
| Clic en una lámpara en la vista 3D, o su tarjeta | Conmutarla |
| Arrastrar de lado sobre una tarjeta de luz | Regularla |
| Clic en el icono de controles de una tarjeta de luz | Brillo, temperatura de blanco, color |
| Clic en un aire acondicionado, o su tarjeta | Abrir su ficha: temperatura, modo, velocidad del ventilador |
| Clic en una habitación | Acercarla y listar solo sus dispositivos |
| Arrastrar la vista 3D / desplazar sobre ella | Girar / acercar |
| `Esc` | Atrás, luego cerrar |

El icono de la barra de menús muestra cuántas luces están encendidas y el objetivo del aire acondicionado en marcha, por ejemplo `6 · 23°`.

El botón de engranaje del panel cambia entre tu casa y los dos planos de demostración incluidos, **Apartment** y **Studio**.

## La isla

<p align="center">
  <img src="docs/island.png" width="820" alt="La isla, abierta: un modelo 3D de la casa, escenas y dispositivos">
</p>

Una pestaña negra crece desde el notch del MacBook. En una pantalla sin notch se dibuja en el centro de la barra de menús.

| Haz esto | Para conseguir esto |
| --- | --- |
| Mirarla | Cuántas luces están encendidas, y el objetivo de un aire acondicionado en marcha |
| Apoyar el puntero en ella | Se abre con un resorte: el modelo 3D, escenas, aires acondicionados y luces |
| Clic en una lámpara en el modelo, o su chip | Conmutarla; arrastra sobre un chip para regular |
| Clic en una habitación en el modelo | Acercarla |
| Alejar el puntero | Se cierra |

Cuando algo cambia en otro sitio — una escena elegida en el panel, una lámpara conmutada desde el teléfono — la isla
se asoma un momento para decir qué pasó. Nunca roba el teclado a la app en la que trabajas.
**Mostrar isla** en el menú de clic derecho del icono de la barra de menús la desactiva.

## Acceso para IA

<p align="center">
  <img src="docs/ai-access.png" width="380" alt="La ventana de Acceso para IA">
</p>

Clic derecho en el icono de la barra de menús → **Acceso para IA…** → **Iniciar Acceso para IA**, y entrega el enlace privado a un asistente:

- **Cualquier chat:** pégalo en ChatGPT, Claude, Gemini o Perplexity con tu petición — *«regula el salón al 30 %»*.
  El enlace abre una guía escrita para asistentes de IA, con un enlace de acción para todo lo que puede hacer.
- **Conectores:** añade la dirección MCP como conector personalizado en Claude o ChatGPT (o `claude mcp add` en Claude Code)
  y el asistente también puede cambiar la propia casa: *«estas son fotos de mi salón — reconstrúyelo en 3D»*.
- **Tus propios agentes:** las mismas herramientas como HTTP + JSON simple, con una descripción OpenAPI.

El Mac lo sirve todo: House Control escucha solo en `127.0.0.1` y se alcanza a través de un túnel rápido de Cloudflare que
existe mientras el Acceso para IA está activado (o en absoluto, con **Solo este Mac**). El enlace lleva una clave de 128 bits, tú eliges qué puede hacer un
asistente, cada petición aparece en vivo en la ventana, las ediciones del plano se pueden deshacer, y **Detener** — o el
temporizador de parada automática — hace desaparecer la dirección. Los IDs de dispositivo y los inicios de sesión nunca salen del Mac.

Detalles, cada herramienta y el modelo de privacidad: [docs/ai-access.md](docs/ai-access.md).

## App de iPhone

<p align="center">
  <img src="docs/iphone.png" width="820" alt="La app de iPhone: casa, un aire acondicionado, una luz de color y ajustes">
</p>

La app de iPhone es el panel hecho para un pulgar: toca una lámpara en la vista 3D o su tarjeta, arrastra sobre una tarjeta para regular,
mantén pulsada una luz para brillo y color, gira el modelo del todo con un dedo, muévelo y pellizca para acercar con dos, desliza desde el borde izquierdo para volver.

No necesita Mac. Todo se configura en el teléfono, en **Ajustes** (el botón de controles):

- **Casa nueva** empieza tu propio plano — una habitación, o la distribución Studio o Apartment para adaptar — y abre el editor.
- **Editar plano** es el editor del Mac dispuesto para un dedo: toca una habitación, lámpara o aire acondicionado para seleccionarlo, arrastra lo
  seleccionado, arrastra en cualquier otro sitio para desplazar, pellizca para acercar. Sus detalles suben en una ficha desde abajo; **Añadir**,
  **Elementos**, **3D** y **Casa** están a lo largo del borde inferior. **Guardar** conserva el plano en el teléfono (y lo envía a un
  Mac emparejado).
- **Dispositivos** lista cada lámpara y aire acondicionado del plano por habitación; toca uno y elige su dispositivo real de todo lo que tengan tus
  plataformas conectadas, o **Añadir dispositivos a una habitación** para poner varios a la vez, ya enlazados.
- **Smart Life**, **Home Assistant**, **Philips Hue**, **Homebridge** y **Apple Home** se conectan ahí mismo. Los servidores Home
  Assistant, los Hue Bridge y Homebridge en el Wi-Fi se encuentran solos.

Pruébala en el simulador:

```bash
./scripts/ios-sim.sh
```

Para ponerla en un teléfono, escribe tu equipo de desarrollador de Apple en `ios/Config/Local.xcconfig`
(`DEVELOPMENT_TEAM = ABCDE12345`), ejecuta `cd ios && xcodegen generate --spec project-smartlife.yml`, abre
`ios/HouseControl.xcodeproj` y ejecútala en tu dispositivo. `./scripts/build-ios.sh --upload` la archiva y la envía a
TestFlight; el script lista lo que necesita.

La app de iPhone viene en dos ediciones, compiladas desde el mismo código:

| Edición | Qué tiene | Compilada desde |
| --- | --- | --- |
| **App Store** | Home Assistant, Philips Hue, Homebridge, Apple Home | `ios/project.yml` · `EDITION=appstore` |
| **Smart Life** | todo lo anterior más Smart Life / Tuya, para TestFlight y tu propio teléfono | `ios/project-smartlife.yml` (el por defecto de los scripts) |

A Smart Life se llega a través del inicio de sesión que usa la integración Tuya de Home Assistant, no a través de una API que Tuya ofrezca a
las apps, así que queda fuera de la edición App Store por completo: su código vive en su propio módulo (`core/Sources/HouseSmartLife`)
que solo enlazan la edición Smart Life y la app de Mac, y `build-ios.sh` rechaza un archivo App Store que lo contenga.
Las dos ediciones son apps separadas (bundle id y App Group), así que ambas pueden estar en un teléfono.

### iPhone Duo

Cerrado, el Duo corre la app como cualquier iPhone. Ábrelo y la app se extiende por la pantalla interior, una mitad cada una,
para que el modelo 3D y los controles nunca estén uno sobre otro:

- **Abierto plano, de lado:** la casa en 3D en la mitad izquierda, escenas, habitaciones y dispositivos en la derecha. Una lámpara o
  aire acondicionado abre sus controles en la mitad derecha mientras el modelo gira hacia él en la izquierda.
- **Semiabierto como un libro:** lo mismo, partido exactamente por el pliegue. Nada queda sobre el pliegue.
- **Semiabierto como un portátil sobre una mesa:** el modelo se levanta en la mitad superior, frente a ti, y los controles reposan en la
  mitad inferior, bajo tu pulgar — un pequeño centro de la casa para el escritorio o la mesilla.
- **Abierto plano, en vertical:** el modelo sobre el pliegue, los controles debajo, tarjetas de tres en fila.
- **Abrir el teléfono** reproduce el barrido de cámara y las luces encendiéndose, como al arrancar la app.
- **El editor de planos** mantiene el plano en la mitad izquierda y los detalles de lo elegido en la derecha,
  en vez de en una ficha sobre el plano. Ajustes y las pantallas de conexión se quedan en un ancho legible.
- **Junto a otra app** la app se puede redimensionar, así que toma la forma que se le dé; más estrecha que 720 puntos, se
  apila como en cualquier iPhone.

Para probarlo, ejecuta la app en el simulador de iPhone Duo (Xcode 27.1 o posterior) y pliégalo con los botones **Closed**,
**Partially Open** y **Open** bajo el dispositivo en Device Hub:

```bash
DEVICE="iPhone Duo" ./scripts/ios-sim.sh
```

En un navegador, `?platform=ios&fold=455,0,41,669` a 951×669 hace de Duo semiabierto como un libro, y
`fold=0,455,669,41` a 669×951 de uno levantado como un portátil.

El pliegue viene de la región de división del sistema (`reservedRegions(kind: .division)`). El simulador de iPhone Duo en
Xcode 27.1 no reporta ninguna, así que donde no hay ninguna y la bisagra dice semiabierto, la app toma el pliegue como
la mitad de la pantalla ([FoldWebView.swift](ios/Sources/FoldWebView.swift)).

### Sincronización con un Mac o PC

Opcional. Empareja un Mac o un PC con Windows y tu plano — habitaciones, muebles, lámparas, escenas y los enlaces a dispositivos
reales — más las conexiones de Home Assistant, Hue y Homebridge se mantienen iguales en ambos, configures o edites primero el que sea.
[House Control para Windows](https://github.com/0xProbabillity/house-control-windows) se empareja exactamente como la app de Mac.

1. En el ordenador: clic derecho en el icono de House Control — en la barra de menús en un Mac, en la bandeja de la barra de tareas en un PC —
   → **Emparejar teléfono…** (**Emparejar iPhone…** en versiones antiguas). Aparece un código QR.
   macOS pregunta una vez si House Control puede encontrar dispositivos en tu red local: permítelo.
2. En el iPhone: **Ajustes** (el botón de controles) → **Emparejar con Mac o PC**, y apunta la cámara al código.
   O pulsa **Copiar enlace de emparejamiento** en el ordenador y pégalo en el teléfono.

[House Control para Android](https://github.com/0xProbabillity/house-control-android) se empareja con el mismo código.

Desde entonces, siempre que ambos estén en el mismo Wi-Fi y la app esté abierta, un plano guardado en uno llega al otro un
momento después. Una casa configurada primero en el teléfono va al ordenador al emparejarlos. Si ambos cambiaron el plano
estando separados, el teléfono pregunta cuál conservar. Un Home Assistant o Hue Bridge conectado, o desconectado, en cualquier lado
es el más nuevo en ambos.

Nada pasa por un servidor. El ordenador se anuncia con Bonjour (DNS-SD) y los dos hablan por TLS con una
clave precompartida que solo lleva el código QR, así que un dispositivo que nunca vio el código no se puede conectar.
**Restablecer emparejamiento…** en la ventana de emparejamiento emite una clave nueva.

### Dispositivos reales en el iPhone

En la edición Smart Life el teléfono inicia sesión en Smart Life por su cuenta: **Ajustes → Conectar Smart Life**. El código de usuario se rellena desde el
Mac si allí has iniciado sesión. El código de inicio de sesión lo tiene que escanear la app Smart Life, que está en el mismo teléfono
que tienes en la mano. Así que **Guardar código en Fotos**, luego en Smart Life toca **+ → Escanear** y abre la imagen desde su botón de
fotos. Un Mac emparejado también pone el código en su pantalla para ti, y **Compartir código** lo envía a cualquier otra pantalla.

La sesión se guarda en el llavero del iPhone y nunca sale del dispositivo.

## Widgets

<p align="center">
  <img src="docs/widgets.png" width="820" alt="Widgets de House Control: casa en 3D, escenas, clima, una luz y una habitación">
</p>

Todos los widgets están vivos: toca una lámpara, una escena o un aire acondicionado y se conmuta sin abrir la app.

- **Casa** — tu casa como un pequeño modelo 3D, cada lámpara brillando con su propio color; escenas, la franja de clima y
  lámparas tocables en los tamaños grandes (extragrande en el Mac).
- **Escenas**, **Luz** (una lámpara que eliges), **Habitación** (sus lámparas; el tamaño grande muestra la habitación sola en 3D) y
  **Clima** (el dial de un aire acondicionado con la temperatura de la habitación, encendido y − / +).
- **Pantalla bloqueada:** Estado de la casa, Luz y Clima como círculos, rectángulos y una línea en línea.
- **Controles** para el Centro de control, la pantalla bloqueada y el botón de acción (iOS 18, macOS 26): Todas las luces, una Luz,
  una Escena, un Aire acondicionado, y en el iPhone **House Control**, que abre la app.
- **Acciones rápidas:** mantén pulsado el icono de la app en el iPhone. Elige qué escenas, lámparas y aires acondicionados ofrece en
  **Ajustes → Acciones rápidas**.

En el Mac necesitan la app corriendo en la barra de menús (lleva a cabo lo que tocas); en el iPhone el widget habla
con Home Assistant, Hue, Homebridge y Smart Life él mismo, y los dispositivos Apple Home se conmutan cuando la app se abre la próxima vez. Cómo encaja
todo, y cómo compilarlo y probarlo: [docs/widgets.md](docs/widgets.md).

## Hazla tu casa

Clic derecho en el icono y elige **Editar casa…**

<p align="center">
  <img src="docs/editor.png" width="820" alt="El editor de planos">
</p>

- Arrastra habitaciones para moverlas; arrastra los puntos en las esquinas y lados de una habitación seleccionada para redimensionarla. Los bordes se ajustan a
  las habitaciones de alrededor (mantén ⌥ para que no), todo lo demás a 5 cm.
- Donde dos habitaciones se tocan, la pared entre ellas aparece sola. Las paredes frente a la cámara se recortan.
  **Partir en dos** divide una habitación y pone una puerta entre las mitades.
- Añade habitaciones, lámparas, aires acondicionados, puertas, ventanas, escaleras y muebles desde la barra bajo el plano.
  Puertas y ventanas se deslizan por las paredes y saltan a la más cercana; arrastra sus extremos para hacerlas más anchas.
- Desplaza para moverte, pellizca o ⌘-desplaza para acercar. ⌘D duplica, R gira, ⌘Z deshace.
- **Guardar y aplicar** escribe el plano y recarga el panel.

### Plantas

Una casa con más de una planta: **+ Planta** sobre el plano añade una. Una planta nueva puede copiar las habitaciones de la de
debajo, o empezar como una habitación tan grande como ella para dividir; la planta de abajo se muestra atenuada debajo, con sus
escaleras, para que las paredes alineen. Cada planta tiene su nombre y altura de techo. En el panel, botones bajo el modelo 3D
cambian de planta, y elegir una habitación o una lámpara va a su planta por sí solo. La demostración **House** es de dos plantas.
Una casa de una planta se ve y funciona exactamente como antes.

El plano es un solo archivo JSON, `~/Library/Application Support/HouseControl/plan.json`. Puedes escribirlo a mano,
exportarlo o importar el de otra persona: ver [docs/floor-plan.md](docs/floor-plan.md) para cada campo.
Los planos de demostración en [`web/public/plans`](web/public/plans) son buenos puntos de partida.

## Conectar dispositivos reales

<p align="center">
  <img src="docs/connections.png" width="820" alt="Las Conexiones del editor: Smart Life, Home Assistant, Philips Hue, Homebridge y Apple Home">
</p>

Clic derecho en el icono → **Editar casa… → Conexiones**, y conecta lo que tengas:

| Plataforma | Cómo | Detalles |
| --- | --- | --- |
| **Smart Life / Tuya** | Escanea un código QR con la app Smart Life. Sin cuenta de desarrollador de Tuya | [docs/smart-life.md](docs/smart-life.md) |
| **Home Assistant** | Se encuentra solo en tu red; pega un token de acceso de larga duración | [docs/connections.md](docs/connections.md#home-assistant) |
| **Philips Hue** | Se encuentra solo en tu red; pulsa el botón del bridge | [docs/connections.md](docs/connections.md#philips-hue) |
| **Homebridge** | Se encuentra solo en tu red; inicia sesión como en su página web | [docs/connections.md](docs/connections.md#homebridge) |
| **Roborock** | El correo de tu cuenta de la app Roborock y un código que se le envía | [docs/connections.md](docs/connections.md#roborock) |
| **Apple Home** | Permite el acceso en tu iPhone; sus dispositivos se listan en el Mac para enlazar | [docs/connections.md](docs/connections.md#apple-home) |

Luego selecciona una lámpara o un aire acondicionado en el plano, elige su dispositivo en **Dispositivo real** (las lámparas toman lo que el
dispositivo puede hacer) y pulsa **Guardar y aplicar**. Desde entonces el panel controla el dispositivo real. Los cambios hechos
en otro sitio aparecen al instante desde Home Assistant, Hue y Homebridge, y en 12 segundos desde Smart Life.

Tu iPhone recibe las conexiones de Home Assistant, Hue y Homebridge desde el Mac con el plano, y conmuta
los dispositivos Apple Home él mismo. Por qué aún no hay Google Home ni Alexa, y cómo meter dispositivos Tuya en Apple Home:
[docs/connections.md](docs/connections.md). ¿Sin hardware a mano? [`tools/lab`](tools/lab/README.md) tiene versiones
de mentira de Home Assistant, un Hue Bridge, Homebridge y un bridge HomeKit.

### Cámaras

**+ Cámara** en el editor cuelga una en la pared más cercana de una habitación; **Girar** e **Inclinar abajo** la apuntan, y el plano
muestra la cuña que ve. Hasta que se enlaza es una **cámara de demostración**: filma el modelo 3D desde donde cuelga, en
color mientras la habitación está encendida y en visión nocturna cuando está oscuro, y lista las lámparas y aires acondicionados conmutados en su habitación
en **Actividad**. Para mostrar una real, elígela en **Cámara real**:

| Fuente | Imagen | Conmuta |
| --- | --- | --- |
| **Home Assistant** (`camera.*`) | Flujo HLS en vivo cuando la cámara tiene uno; si no, sus instantáneas, refrescadas | Encendido/apagado (privacidad), detección de movimiento |
| **Smart Life / Tuya** (cámaras interiores y PTZ) | Flujo HLS en vivo desde la nube de Tuya | Privacidad, visión nocturna, movimiento, grabación, volteo, luz de estado, giro e inclinación |
| **Dirección de flujo** (cualquier cámara IP) | Una lista HLS, un flujo MJPEG o una URL de instantánea JPEG en tu red | — |

Las instantáneas van a Fotos (a través de la hoja de compartir) en el iPhone y a `~/Pictures/House Control` en el Mac.
Las cámaras de Philips Hue, Homebridge y Apple Home aún no se muestran: sus flujos no son alcanzables desde una vista web.

### Robots aspiradores

**+ Aspirador** en el editor pone la base de un robot contra la pared más cercana de una habitación. En el panel su tarjeta dice qué
está haciendo y cuánta batería tiene, con un botón para iniciarlo o pausarlo; su ficha tiene **Limpiar** (en todas partes,
o solo las habitaciones que elijas), **Ir a casa**, **Detener**, un botón que lo hace pitar, su aspiración y, para un robot que
friega, el agua. En el modelo 3D recorre carriles arriba y abajo por sus habitaciones y vuelve por las puertas.

| Fuente | Qué funciona |
| --- | --- |
| **Roborock** (la cuenta de la app Roborock; series S, Q, Qrevo, Saros) | Estado, batería, errores, iniciar / pausar / detener / base / pitido, aspiración, agua de fregado, sus propias habitaciones |
| **Home Assistant** (`vacuum.*`: Xiaomi, Roborock, Ecovacs, iRobot, Dreame…) | Estado, batería, iniciar / pausar / detener / base / pitido, aspiración; habitaciones donde Home Assistant mapea sus áreas al aspirador |
| Aspiradores robot **Smart Life / Tuya** | Estado, batería, errores, iniciar / pausar / base / pitido, aspiración, agua |

Un aspirador no enlazado es uno de demostración: limpia el modelo 3D por sí solo, agota su batería y carga.
Un aspirador real no dice dónde está en la habitación, así que el robot 3D muestra qué está haciendo, no su sitio exacto.

### Televisores

**Conexiones → Televisores** en el editor lista los televisores de tu Wi-Fi: pulsa **Emparejar** (un Android TV muestra entonces un código para
escribir; Samsung y LG piden permitir House Control en su pantalla). **+ TV** añade un televisor al plano, y un mueble de TV
que dibujaste antes se convierte en televisor real con **Convertirlo en televisor inteligente**. En el panel su tarjeta muestra qué hay puesto y el volumen,
con un botón de encendido; su ficha es un mando. Ver [Conectar dispositivos reales → Televisores](docs/connections.md#televisores).

| Fuente | Qué funciona |
| --- | --- |
| **Android TV / Google TV** (emparejar con el código en el televisor) | Encendido, volumen, silencio, la app en pantalla, todas las teclas del mando, apps, escribir; lo que se reproduce por su Chromecast |
| **Samsung** (Tizen) y **LG** (webOS) | Encendido (encender por Wake-on-LAN), volumen, silencio, teclas del mando, apps; LG también entradas y la app en pantalla |
| **Roku** | Encendido, teclas del mando, apps, entradas, la app en pantalla |
| **Google Cast** | Lo que se reproduce, volumen, silencio, reproducir y pausar |
| **Home Assistant** (`media_player.*`) y **Homebridge** / **Apple Home** (*Television* de HomeKit) | Encendido, volumen, entradas, teclas multimedia; flechas donde ofrecen un mando |
| **Emisor IR Smart Life** (un mando de televisor, decodificador o proyector añadido en Smart Life, o teclas que aprendió) | Encendido, pasos de volumen, silencio, canales y números, flechas, OK, atrás, inicio, menú, entrada; el estado es la estimación de la app |

Un televisor no enlazado es un televisor de demostración: reproduce YouTube, Netflix y el resto por sí solo.

### Navidad

**+ Árbol** y **+ Guirnalda** en el editor (o **Mostrado como → Árbol de Navidad / Guirnalda** en una lámpara) ponen un árbol en
el suelo o una guirnalda bajo el techo en la pared más cercana. Enlázalo al enchufe inteligente en el que están enchufadas sus luces,
y conmutarlo en el panel las conmuta de verdad. En el editor elige el estilo del árbol (clásico, esbelto,
frondoso, o una espiral de luces), altura y ancho, agujas (verde, pícea azul, nevado, blanco, plata, oro), bolas,
qué hay encima y los regalos debajo; una guirnalda es colgante, recta o una cortina de luces. Su tarjeta en el
panel elige el color de las bombillas y su efecto — para una tira de luces inteligente que acepta color, el
color también se le envía. El botón **Navidad** tras las escenas (mostrado mientras hay un árbol o una guirnalda, y
desde mediados de noviembre) viste la casa — nieve cayendo y posada en las paredes, abetos nevados y un muñeco de nieve alrededor,
luces a lo largo de las paredes y alrededor de las ventanas — y enciende cada árbol y guirnalda; otra vez, y todo se apaga.
Déjalo encendido un minuto o dos y Papá Noel vuela por encima en su trineo. «Enciende las luces de Navidad» también funciona por Acceso para IA.

## Privacidad

House Control habla con las plataformas que conectas — los servidores de Tuya para Smart Life, los servidores de Roborock para
Roborock, tu propio Home Assistant, tu Hue Bridge, tu Homebridge, tus televisores, Apple Home en el iPhone — y con nada más. No hay telemetría ni backend propio.
La única excepción la activas tú: [Acceso para IA](#acceso-para-ia) abre un túnel de Cloudflare a tu Mac mientras está activado.

Todo lo personal se queda en `~/Library/Application Support/HouseControl/` en tu Mac:

| Archivo | Contenido |
| --- | --- |
| `plan.json` | Tu plano, incluidos los IDs de los dispositivos que enlazaste |
| `settings.json` | Qué plano está activo |
| `smartlife.json` | Los tokens de sesión de Smart Life. Legible solo por ti (modo `600`) |
| `tuya.json` | Credenciales del proyecto Tuya Cloud, solo si usas esa opción. Modo `600` |
| `homeassistant.json` | La dirección y el token de acceso de tu Home Assistant. Modo `600` |
| `hue.json` | La dirección de tu Hue Bridge, la clave que emitió y la huella de su certificado. Modo `600` |
| `homebridge.json` | La dirección, usuario, contraseña y token de sesión de tu interfaz de Homebridge. Modo `600` |
| `tvs.json` | Los televisores que emparejaste: sus direcciones, el certificado de cliente de un Android TV, un token Samsung, una clave LG. Modo `600` |
| `homekit-devices.json` | Los dispositivos Apple Home que tu iPhone listó para el editor: nombres e ids |
| `events.log` | Comandos enviados a dispositivos reales y las respuestas de la nube. Sin tokens |
| `sync.json` | La clave que usan tus iPhone emparejados. Solo está ahí una vez que emparejaste uno. Modo `600` |
| `cloudflared.yml`, `bin/cloudflared` | Una configuración vacía para el túnel de Acceso para IA, y el conector de Cloudflare si dejas que la app lo descargue |

Ninguno de estos forma parte de este repositorio, y la compilación no los incrusta en la app.
**Cerrar sesión** en el editor borra `smartlife.json`. Borrar la carpeta restablece la app al plano de demostración.

En el iPhone el plano vive en la propia carpeta de la app, y la sesión de Smart Life, la clave de emparejamiento y las
conexiones de Home Assistant, Hue y Homebridge que compartió el Mac viven en el llavero.

## Desarrollo

```
web/      la interfaz: escena Three.js, panel, isla, editor, ventana de Acceso para IA y las herramientas de IA (Vite, módulos ES simples)
core/     lo que comparten ambas apps: almacén del plano, plataformas de dispositivos, sincronización Mac ⇄ iPhone, la pasarela de IA, y los clientes de Smart Life
          y Tuya como módulo separado (SwiftPM, con pruebas)
macos/    la carcasa de Mac: elemento de la barra de menús, ventanas de panel, isla y editor (SwiftPM)
ios/      la carcasa de iPhone: SwiftUI, generada en un proyecto Xcode por XcodeGen
scripts/  build-app.sh, build-ios.sh e ios-sim.sh compilan las apps, release-mac.sh hace el .dmg,
          make-icon.swift y make-dmg-background.swift dibujan el icono y la ventana de la imagen de disco
tools/lab Home Assistant, Hue Bridge, Homebridge y bridge HomeKit de mentira para probar sin hardware
docs/     referencia del plano, guías de conexión, capturas
```

El paquete compartido tiene pruebas unitarias, incluida la sincronización sobre una conexión TLS real:

```bash
cd core && swift test
```

Trabaja en la interfaz en un navegador con recarga en caliente — el puente nativo es un no-op ahí y todos los dispositivos están simulados:

```bash
cd web
npm install
npm run dev
```

Luego abre `http://localhost:5199/`. Añade `?plan=studio` para el segundo plano de demostración, `?mode=editor` para el editor,
`?mode=island` para la isla, `?mode=agent` para la ventana de Acceso para IA (con un enlace simulado), `?platform=ios` para la disposición de iPhone, o `?device=living.ac` para empezar en la
ficha de un dispositivo. Pon `PORT` para usar otro puerto.

Variables de entorno que entiende la app:

| Variable | Efecto |
| --- | --- |
| `HOUSE_DEV_URL=http://localhost:5199/` | Cargar la interfaz desde el servidor de desarrollo en vez del bundle |
| `HOUSE_WEB_DIR=/path/to/dist` | Cargar la interfaz desde otra carpeta |
| `HOUSE_DATA_DIR=/some/folder` | Guardar plano, sesión y registro ahí en vez de en Application Support, y no persistir el estado del panel. Útil para una pasada de prueba limpia |
| `HOUSE_OPEN_ON_LAUNCH=1` | Abrir el panel al arrancar |
| `HOUSE_OPEN_EDITOR=1` | Abrir el editor al arrancar (`connections`, `smartlife`, `homeassistant`, `hue` o `homekit` lo abre en esa pantalla) |
| `HOUSE_OPEN_DEVICE=<id>` | Empezar el panel en la ficha de esa luz o aire acondicionado |
| `HOUSE_PIN=1` | Mantener el panel abierto cuando pierde el foco |
| `HOUSE_DOCK=1` | Mostrar un icono en el Dock, para que las herramientas de automatización de interfaz puedan ver la app |
| `HOUSE_ISLAND=0` | Correr sin la isla (`1` la fuerza activada) |
| `HOUSE_ISLAND_EXPANDED=1` | Mantener la isla abierta |
| `HOUSE_OPEN_PAIRING=1` | Abrir la ventana de Emparejar teléfono al arrancar |
| `HOUSE_COMPUTER_NAME="Studio Mac"` | El nombre que ven los iPhone emparejados, en vez del propio del Mac (capturas) |
| `HOUSE_SNAPSHOT_DIR=/some/folder` | Escribir `panel.png` e `island.png` ahí unos segundos después de arrancar |
| `HOUSE_RENDER_HIDDEN=1` | Seguir dibujando con la pantalla bloqueada, para capturas desatendidas |
| `HOUSE_OPEN_AGENT=1` | Abrir la ventana de Acceso para IA al arrancar (`start` también inicia el enlace) |
| `HOUSE_AGENT_REACH=local` | Servir Acceso para IA solo en este Mac para una ejecución (`internet` para el túnel) |
| `HOUSE_AGENT_LINK_FILE=/some/file` | Escribir ahí el enlace vivo de Acceso para IA, para pruebas con script |
| `HOUSE_EVAL_DIR=/some/folder` | Comprobaciones de interfaz con script: un `panel.js` / `editor.js` / `island.js` puesto ahí corre en esa página (como cuerpo de función async) y su resultado se escribe en `<mode>.json` |

La app de iPhone entiende `HOUSE_DATA_DIR`, `HOUSE_OPEN_DEVICE`, `HOUSE_SYNC_ENDPOINT=host:port` (una instancia de prueba de Mac
sin Bonjour) y `HOUSE_SCREEN=home|settings|connections|pairing|smartlife|homeassistant|hue|devices|newhome|editor|welcome`;
`scripts/ios-sim.sh` pasa cualquier variable `HOUSE_*` al simulador.

Por ejemplo, una instancia desechable en el plano de demostración, fijada abierta:

```bash
HOUSE_DATA_DIR=/tmp/house-demo HOUSE_PIN=1 HOUSE_OPEN_ON_LAUNCH=1 build/HouseControl.app/Contents/MacOS/HouseControl
```

El binario tiene unas comprobaciones automáticas sin conexión y un diagnóstico de solo lectura:

| Comando | Imprime |
| --- | --- |
| `HouseControl --selftest-mapper` | Los comandos Tuya construidos para acciones típicas de luz y aire acondicionado |
| `HouseControl --selftest-infrared` | Las pulsaciones de tecla enviadas a un aire acondicionado por infrarrojos, contra un mando en la nube simulado |
| `HouseControl --selftest-transport` | La envoltura de petición de Smart Life para entradas fijas, para comparar con el SDK de referencia |
| `HouseControl --diagnose <device id>…` | Lo que Smart Life reporta de esos dispositivos. Solo lee; no envía nada |

### Publicar la app de Mac

Pon `MARKETING_VERSION` en `ios/Config/Base.xcconfig`, añade una sección `## <version> — <date>` a
[CHANGELOG.md](CHANGELOG.md) (se convierte en las notas de la release), haz commit, luego etiqueta y sube:

```bash
git tag v1.0.0 && git push origin v1.0.0
```

[`release.yml`](.github/workflows/release.yml) compila la app universal en un runner macOS de GitHub
(`UNSIGNED=1 ./scripts/release-mac.sh`), atesta su procedencia y abre una release en **borrador** con la imagen de disco
y su SHA-256. Compruébala, luego publica el borrador. Ejecutar el workflow a mano desde la pestaña Actions compila la misma
imagen como artifact descargable sin release.

Con un Developer ID de Apple propio, `ASC_KEY_ID=… ASC_ISSUER_ID=… ./scripts/release-mac.sh --publish` compila en su lugar una
imagen firmada y notarizada localmente; el script lista lo que necesita.

## Limitaciones

- La app de iPhone aún no está en la App Store (está en TestFlight para los probadores del autor).
- El Mac y el iPhone solo se sincronizan mientras ambos están en la misma red; no hay nube en medio.
- Las habitaciones son rectángulos alineados con los ejes. Una habitación en L son dos habitaciones.
- Los dispositivos Apple Home solo los conmuta la app de iPhone: macOS da HomeKit solo a apps de la App Store.
- A los dispositivos Smart Life se llega a través de la nube de Tuya, no por la red local, así que necesitan conexión a
  internet (Home Assistant y Hue funcionan solo con tu red).
- Las cámaras de Apple Home (y los plugins de cámara de Homebridge) aún no se muestran; las cámaras solo RTSP necesitan Home
  Assistant (u otro bridge) para convertir su flujo en HLS.
- Los aires acondicionados por infrarrojos son unidireccionales: la app muestra lo último enviado, no lo que está haciendo la unidad.

## Apoya el proyecto

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/support/banner-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="docs/support/banner-light.svg">
  <img src="docs/support/banner-light.svg" width="100%" alt="Apoya House Control">
</picture>

House Control es gratis y no tiene anuncios. Si se ganó un sitio en tu barra de menús, una propina en cripto
ayuda a que siga creciendo: más dispositivos, más plataformas, arreglos más rápidos. ¡Gracias! Una estrella, un informe de fallo o un
pull request ayudan igual.

Escanea un código con tu cartera, o copia una dirección con el botón en la esquina de su caja.

> [!IMPORTANT]
> Envía cada moneda solo por la red nombrada junto a su dirección. Las monedas enviadas por otra red pueden perderse.

<table>
  <tr>
    <td align="center" width="196">
      <img src="docs/support/qr-bitcoin.svg" width="168" alt="Código QR de la dirección Bitcoin">
    </td>
    <td>
      <img src="docs/support/bitcoin.svg" width="28" height="28" align="absmiddle" alt="">&nbsp;
      <b>Bitcoin</b>
      <br><sub>BTC · dirección SegWit nativa (bech32)</sub>

```text
bc1q07hfz95crdalcrnywjavdpc4pdvllct83as5re
```

</td>
  </tr>
  <tr>
    <td align="center" width="196">
      <img src="docs/support/qr-evm.svg" width="168" alt="Código QR de la dirección de Ethereum, Base, BNB Chain y Arbitrum">
    </td>
    <td>
      <img src="docs/support/ethereum.svg" width="28" height="28" align="absmiddle" alt="">
      <img src="docs/support/base.svg" width="28" height="28" align="absmiddle" alt="">
      <img src="docs/support/bnb.svg" width="28" height="28" align="absmiddle" alt="">
      <img src="docs/support/arbitrum.svg" width="28" height="28" align="absmiddle" alt="">&nbsp;
      <b>Ethereum · Base · BNB Chain · Arbitrum</b>
      <br><sub>Una dirección en las cuatro redes · ETH, BNB, USDT, USDC y otros tokens</sub>

```text
0x4ed3aF428e938a0CC8e60df86D714B4a7F0928F0
```

</td>
  </tr>
  <tr>
    <td align="center" width="196">
      <img src="docs/support/qr-ton.svg" width="168" alt="Código QR de la dirección TON">
    </td>
    <td>
      <img src="docs/support/ton.svg" width="28" height="28" align="absmiddle" alt="">&nbsp;
      <b>TON</b>
      <br><sub>Toncoin y USDT en TON · sin memo necesario</sub>

```text
UQBCDKDp11tBIwTon4ItzTPcQgNGcaqTM6Gn31KwSN7qWdmM
```

</td>
  </tr>
  <tr>
    <td align="center" width="196">
      <img src="docs/support/qr-tron.svg" width="168" alt="Código QR de la dirección TRON">
    </td>
    <td>
      <img src="docs/support/tron.svg" width="28" height="28" align="absmiddle" alt="">&nbsp;
      <b>TRON</b>
      <br><sub>TRX y USDT (TRC-20)</sub>

```text
TWtWLJp2Hc6242RynhU1B4Uujru3tppb3B
```

</td>
  </tr>
</table>

## Agradecimientos y aviso

El inicio de sesión de Smart Life es un port a Swift del
[`tuya-device-sharing-sdk`](https://github.com/tuya/tuya-device-sharing-sdk) de código abierto de Tuya, la biblioteca tras la integración Tuya
en Home Assistant, y se identifica ante Tuya de la misma manera. La vista 3D está construida con
[Three.js](https://threejs.org); los iconos son de [Lucide](https://lucide.dev), los logotipos de red bajo
[Apoya el proyecto](#apoya-el-proyecto) de [Web3 Icons](https://github.com/0xa3k5/web3icons) (MIT).

Este proyecto no está afiliado ni respaldado por Tuya, Smart Life o Home Assistant. Depende de una
interfaz que Tuya puede cambiar en cualquier momento. Úsalo bajo tu propio riesgo.

## Licencia

[MIT](LICENSE)
