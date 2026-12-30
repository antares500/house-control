# Historial de cambios

Qué cambió en cada release de House Control. La app de Mac está en
[Releases](https://github.com/0xProbabillity/house-control/releases); la app de iPhone está en la App Store y TestFlight.

## 1.10.0 — 2026-12-01

### Televisores

- **Un televisor en el modelo 3D**, sobre su mueble o en la pared. Encendido, su pantalla muestra la app en los colores de esa app
  — rojo YouTube, negro y rojo Netflix, una pantalla de inicio de mosaicos — moviéndose mientras algo se reproduce, y arroja
  su luz a la habitación.
- **En el panel** una tarjeta dice qué hay puesto y a qué volumen, con un botón de encendido. Su ficha es un mando: un panel táctil
  (toca los bordes o el centro, o desliza; mantén una flecha para repetirla), atrás, inicio, menú, reproducir y pausar, rebobinar y
  avance rápido, el volumen con silencio, canales, las apps para abrir, las entradas, y escribir en la búsqueda del televisor.
- **Conexiones → Televisores** encuentra los televisores de tu Wi-Fi y los empareja, sin cuenta:
  - **Android TV y Google TV** — TCL, Xiaomi Mi TV y TV Stick, Sony, Philips, Hisense, Chromecast con Google
    TV y el resto: escribe el código que muestra el televisor. Encendido, volumen, silencio, la app en pantalla, todas las teclas del mando, apps
    y escribir; con su Chromecast, el título de lo que se reproduce.
  - **Samsung** (Tizen) y **LG** (webOS): permite House Control en el televisor una vez. Encendido (encender por Wake-on-LAN),
    volumen, teclas y apps; en LG también las entradas y la app en pantalla.
  - **Roku** y **Google Cast**, sin nada que confirmar.
  - Los televisores emparejados viajan a los iPhone y Mac que emparejaste, como las demás conexiones.
- Los reproductores multimedia de **Home Assistant** y los televisores de **Homebridge** / **Apple Home** también son televisores.
- **Televisores sin red, a través de un emisor IR Smart Life.** Un mando de televisor, decodificador, TV box o proyector que
  añadiste en Smart Life (de su biblioteca de marcas) es un televisor en House Control: encendido, volumen, silencio, canales y el
  teclado de número de canal, flechas y OK, atrás, inicio, menú, entrada, info. Para un mando cuyas teclas aprendió el emisor,
  enlaza cada tecla a un Tap-to-Run de Smart Life que la envíe (el editor los lista); las teclas aprendidas también completan lo que le falta a un
  mando de biblioteca. El infrarrojo va en una dirección, así que encendido/apagado y el volumen son la estimación de la app, y el mando lo dice.
- **+ TV** en el editor añade uno; un mueble de TV que dibujaste antes se convierte en televisor real con **Convertirlo en televisor inteligente**.
  Las apps antiguas siguen viendo el mueble.
- **Televisores de demostración.** Cada casa de demostración tiene uno que reproduce solo, y la escena *Película* lo enciende. Las escenas pueden
  encender y apagar televisores y poner su volumen. Acceso para IA puede conmutar televisores, poner su volumen, abrir apps y pulsar teclas.

## 1.9.2 — 2026-11-27

### Modo Navidad, más ligero

- **Sin tirones en los teléfonos.** Lo que está fuera — el suelo nevado, los árboles, el muñeco de nieve y Papá Noel — lo iluminan solo la
  luna y el cielo, así que ya no calcula cada lámpara de la casa para cada píxel de nieve, y los árboles
  y el muñeco de nieve se dibujan de una vez. El modo Navidad ahora añade alrededor de una décima a cada fotograma en vez de casi la mitad,
  y ya no se atasca cuando los árboles terminan de crecer.

## 1.9.1 — 2026-11-27

### Modo Navidad, más acogedor

- **La nieve cae de verdad ahora**, pasando las paredes y posándose en sus partes superiores, sobre un suelo nevado que destella. Con
  **Reducir movimiento** activado sigue cayendo, más despacio y recta hacia abajo (antes se quedaba quieta en el aire), y las
  luces se quedan fijas.
- **Abetos nevados** alrededor de la casa, unos pocos encendidos, y **un muñeco de nieve**: salen de la nieve cuando
  se activa el modo Navidad. Las luces a lo largo de las paredes son más grandes y brillantes.
- **De vez en cuando Papá Noel vuela por encima** en su trineo, cuatro renos delante (la nariz de Rudolph brillando), dejando chispas:
  unos segundos después de activar el modo Navidad, luego cada minuto o dos.
- En una casa de varias plantas la nieve, el jardín y Papá Noel siguen la planta mostrada.

## 1.9.0 — 2026-11-26

### Robots aspiradores

- **Un robot aspirador en el modelo 3D**, en su base contra una pared. Mientras limpia recorre carriles arriba y abajo por sus
  habitaciones, la más cercana primero, por las puertas entre ellas; luego va a casa y carga. Su luz muestra qué está
  haciendo (azul limpiando, ámbar pausado, verde en la base, rojo cuando necesita ayuda).
- **En el panel** una tarjeta dice qué está haciendo y cuánta batería queda, con un botón para iniciarlo o pausarlo.
  Su ficha: **Limpiar** (en todas partes, o solo las habitaciones que elijas), **Pausar** / **Seguir**, **Ir a casa**, **Detener**,
  un botón que lo hace pitar, potencia de aspiración y agua de fregado, y el área y tiempo de su limpieza.
- **Roborock**: una conexión nueva. Inicia sesión con el correo de tu cuenta de la app Roborock y el código que se le envía;
  los aspiradores de las series S, Q, Qrevo y Saros aparecen con sus propias habitaciones. La sesión viaja a los iPhone emparejados.
- **Aspiradores de Home Assistant** (`vacuum.*`: Xiaomi, Roborock, Ecovacs, iRobot, Dreame y el resto) y **robots aspiradores Smart Life
  / Tuya**.
- **Aspiradores de demostración.** Uno no enlazado limpia el modelo 3D por sí solo. Cada casa de demostración tiene uno; **+ Aspirador** en
  el editor añade más. Acceso para IA puede iniciar, pausar y mandar a casa un aspirador.

### Navidad

- **Árboles de Navidad y guirnaldas.** Un enchufe inteligente (o una tira de luces inteligente) puede **Mostrarse como** un árbol de Navidad
  o una guirnalda, o añadirse con **+ Árbol** y **+ Guirnalda**. Un árbol viene en cuatro estilos (clásico, esbelto, frondoso, una
  espiral de luces), cualquier altura y ancho, seis colores de aguja (verde, pícea azul, nevado, blanco, plata, oro),
  bolas en cinco conjuntos, una estrella o un copo de nieve encima y regalos debajo. Una guirnalda es colgante, recta o una
  cortina de luces bajo el techo.
- **Sus luces en el panel**: ocho colores (multicolor, blanco cálido, blanco frío, azul, helado, rojo, verde, morado) y
  cuatro efectos (fijo, parpadeo, persecución, fundido), reproducidos por cada bombilla en el modelo 3D. A una tira de luces inteligente que
  acepta color también se le envía.
- **El botón Navidad** tras las escenas viste la casa: nieve cayendo alrededor, un suelo nevado, luces a lo largo de
  las partes superiores de sus paredes y alrededor de sus ventanas — y enciende cada árbol y guirnalda, y los apaga otra vez.
- Las casas de demostración ponen un árbol para la temporada. Acceso para IA puede conmutar el modo Navidad y cambiar las luces.
- En los diez idiomas.

## 1.8.0 — 2026-11-25 (TestFlight, solo equipo)

### Cámaras

- **Cámaras en el panel.** Una tarjeta de cámara muestra su imagen en vivo junto a su nombre, su habitación y lo último que vio
  («Movimiento · hace 2 min»). Su ficha reproduce la cámara en vivo, con pantalla completa (doble clic o el botón), una
  instantánea (a Fotos a través de la hoja de compartir en el iPhone, a `~/Pictures/House Control` en el Mac), flechas para
  una cámara que gira e inclina, y sus interruptores: visión nocturna (auto, activada, desactivada), detección de movimiento, grabación, voltear
  imagen, luz de estado, y modo privacidad en el botón de encendido.
- **En el modelo 3D** una cámara cuelga en su pared con una luz de estado (roja mientras graba); ábrela y el
  modelo muestra el cono de lo que ve. En modo privacidad esconde su lente.
- **Cámaras de Home Assistant** (`camera.*`): el flujo en vivo cuando la cámara tiene uno; si no, sus instantáneas;
  encendido/apagado y detección de movimiento. **Cámaras Smart Life / Tuya**: el flujo en vivo desde la nube de Tuya, privacidad, visión
  nocturna, movimiento, grabación, volteo, luz de estado y giro/inclinación. **Cualquier cámara IP** por su propia dirección: una lista
  HLS, un flujo MJPEG o una instantánea JPEG.
- **Cámaras de demostración.** Una cámara no enlazada filma el modelo 3D desde donde cuelga — en visión nocturna cuando su
  habitación está oscura — y se da cuenta de las lámparas y aires acondicionados conmutados en su habitación. Cada casa de demostración tiene una; **+ Cámara** en el
  editor añade más, con **Girar**, **Inclinar abajo** y **Ángulo de visión** para apuntarla y una cuña en el plano.
- En los diez idiomas.

## 1.7.0 — 2026-11-24 (TestFlight, solo equipo)

### Homebridge, y enchufes que se ven como tomas

- **Homebridge.** Una quinta forma de conectar dispositivos reales: **Conexiones → Homebridge** inicia sesión en la interfaz de Homebridge en
  tu red (encontrada sola, o por su dirección) con el usuario y la contraseña de su página web, y cada
  lámpara, enchufe, interruptor, aire acondicionado, termostato y termómetro que traen sus plugins se puede enlazar — Govee, Xiaomi,
  Nest, Sonoff, TP-Link y cientos más, sin pasar por Apple Home, y también en el Mac. Los cambios hechos
  en otro sitio aparecen al instante; las sesiones que se agotan se renuevan solas (a las cuentas con dos pasos se les pide
  iniciar sesión de nuevo). La conexión viaja entre un Mac y sus iPhone como las de Home Assistant y Hue. En el
  iPhone está en **Ajustes → Homebridge**. Si Homebridge no permite controlar accesorios, House Control
  dice dónde activarlo. Ver [docs/connections.md](docs/connections.md#homebridge).
- **Enchufes.** Una lámpara puede **Mostrarse como** un enchufe: un icono de toma en el panel, los widgets y la isla, un enchufe
  en la pared más cercana en el modelo 3D cuyo anillo brilla verde mientras está encendido, y solo encendido/apagado. **+ Enchufe** en el
  editor añade uno. Las lámparas en enchufes inteligentes siguen viéndose como lámparas (ya no se convierten en icono de enchufe porque
  solo se encienden y apagan). Los dispositivos nombrados como una toma («Kettle plug», «Розетка») se convierten en enchufes al añadirlos a una
  habitación. Los asistentes de IA también conocen los enchufes (`outlet` en `edit_floor_plan`).
- **Lab:** `tools/lab/homebridge.sh` ejecuta un Homebridge real con dispositivos de mentira para probar sin hardware.

## 1.6.1 — 2026-11-20 (TestFlight, solo equipo)

### Arreglos de una pasada de prueba en cada tamaño de pantalla

- **Una luz de color en un iPhone de lado.** La ficha de la luz ahora encaja junto al modelo, así que no hay nada
  que desplazar y un deslizamiento pensado para desplazar ya no puede cambiar el color de la lámpara. Donde una ficha aún tiene que desplazarse
  (los iPhone más pequeños), un deslizamiento arriba o abajo que empieza en un control deslizante o el campo de color lo desplaza; de lado, o un
  toque, pone el valor.
- **Mac: la ficha del aire acondicionado se abría con tarjetas vacías.** Modo, velocidad del ventilador, sueño y flujo de aire mostraban sus
  iconos solo hasta que otra cosa cambiaba, y el nombre de una tarjeta podía quedar medio dibujado tras cerrar una ficha. Ambos
  venían de la 1.6.0 y están arreglados.
- **Mac: el editor pregunta antes de tirar ediciones.** Cerrar su ventana o salir con cambios sin guardar ahora
  ofrece Guardar, Descartar o Cancelar, y deshacerlo todo limpia «cambios sin guardar» otra vez.

## 1.6.0 — 2026-11-19 (TestFlight, solo equipo)

### iPad, diez idiomas y un aire acondicionado que se apaga solo

- **iPad.** House Control corre en el iPad a tamaño completo, en cualquier orientación: en vertical el modelo se sienta sobre los controles
  con cuatro tarjetas por fila, de lado se sientan lado a lado. Split View y Slide Over también funcionan. El iPhone ahora
  también se puede girar de lado.
- **Diez idiomas.** La app, sus widgets y botones del Centro de control hablan inglés, japonés, francés, español,
  alemán, italiano, griego, turco, chino tradicional y ruso, y siguen el idioma del iPhone. Elige otro
  en **Ajustes → Idioma**. Las casas de demostración también están traducidas; tu propia casa conserva sus nombres.
- **Temporizador de apagado automático para aires acondicionados.** En la ficha de un aire acondicionado, **Temporizador** lo apaga solo tras 30 minutos a
  8 horas; la tarjeta cuenta atrás. En el Mac corre en la barra de menús; en el iPhone llega una notificación cuando se
  agota, y su botón **Apagar** apaga el aire acondicionado sin abrir la app (abrir la app también lo hace).
  Los asistentes de IA también pueden ponerlo (`timer_minutes` en `set_air_conditioners`). Gracias a Andy Oliveira por la idea
  y la primera versión (house-control-windows#2).
- **Las luces de color encajan en la pantalla** ([#25](https://github.com/0xProbabillity/house-control/issues/25)): en la mayoría de los
  iPhone las muestras de color quedaban cortadas bajo los controles de una luz de color. El modelo 3D ahora hace sitio para la
  ficha, y en una pantalla pequeña la ficha se desplaza.
- **Mac: inicio de sesión de Smart Life caducado.** Cuando Smart Life deja de aceptar el inicio de sesión del Mac, Ajustes dice
  **Sesión caducada**, el menú del icono de la barra de menús ofrece **Sesión de Smart Life caducada — Reconectar…**, y la
  página de Smart Life del editor muestra un inicio de sesión QR nuevo con el código de usuario relleno.

## 1.5.3 — 2026-11-17 (TestFlight, solo equipo)

### Smart Life ya no se atasca en «sign invalid»

- Cuando Smart Life rechazaba el inicio de sesión del iPhone (**sign invalid, código -9999999**), cada comando de luz fallaba desde
  entonces. Ahora la app primero recoge un inicio de sesión que los widgets o botones del Centro de control renovaron mientras tanto, o lo renueva
  ella misma, y lo intenta de nuevo.
- La app y sus widgets ya no renuevan el inicio de sesión a la vez (eso podía dejar a uno con un
  inicio de sesión que Smart Life ya había sustituido), y los comandos enviados juntos esperan una renovación en vez de competir con ella.
- Si Smart Life realmente ha tirado el inicio de sesión, el error lo dice, y **Ajustes → Smart Life** muestra
  **Sesión caducada** con **Reconectar Smart Life**: el inicio de sesión QR se abre con tu código de usuario relleno, y el
  plano y sus enlaces se quedan como están.

## 1.5.2 — 2026-11-13

### Arreglos de comentarios de TestFlight

- **iPhone Duo:** los botones de arriba (Guardar en el editor, los botones arriba a la derecha del panel) ya no se sientan bajo
  la barra de estado en la esquina superior de la pantalla, en la pantalla exterior y la interior por igual. La app pregunta al sistema qué
  esquinas están cubiertas y mantiene sus botones lejos de ellas.
- **La app de iPhone en un Mac** ya no se cierra cuando se abre una ficha (la pantalla de bienvenida, Ajustes, Casa nueva y las
  conexiones del editor).
- El editor dice cómo girar una puerta o una ventana: arrástrala sobre una pared que corra en la otra dirección.

## 1.5.1 — en TestFlight (beta, solo probadores del equipo)

### Botones de habitación, y una casa que no se puede perder

- **Escenas encendido/apagado.** Marca **Botón encendido/apagado** en una escena en el editor y se convierte en un botón de habitación: un toque enciende sus
  luces, el siguiente toque (mientras alguna esté encendida) las apaga. Se muestra encendido mientras sus luces están encendidas, en el
  panel, la isla y los widgets.
- **Casas anteriores.** Antes de que un escaneo, un archivo, el editor o un Mac o teléfono emparejado sustituya la casa, la que hay se
  conserva. **Ajustes → Casa → Casas anteriores** en el iPhone y **Casas anteriores** en el menú del Mac traen una de vuelta,
  en ambos dispositivos.
- Guardar un escaneo en lugar de tu casa ahora dice que la antigua se conserva, y dónde.
- **Luces IR aprendidas** (una tecla de mando DIY de Smart Life) conmutan a través de sus escenas Tap-to-Run ON y OFF de Smart Life,
  así que ya no fallan con el error 2008 en el iPhone.

## 1.5.0 — en TestFlight

### Escanea tu casa con LiDAR

- **Camina por la casa con la cámara LiDAR del iPhone** y House Control la dibuja: habitaciones, paredes, puertas,
  ventanas y muebles, escuadrados y alineados entre sí, listos en 3D. En modelos iPhone Pro, desde
  **Casa nueva** o **Ajustes → Escanear con LiDAR**.
- **Una habitación cada vez.** Toca **Siguiente habitación** en la puerta; cada habitación aterriza en el mismo plano. Una habitación en L
  se convierte en dos habitaciones abiertas entre sí, y dos habitaciones escaneadas por separado se encuentran en el centro de la pared entre ellas.
- **Fija tus lámparas y aires acondicionados sobre la marcha.** Apunta el círculo a uno y toca +: un pin se queda en él mientras
  caminas, y una lista a media altura junto a la cámara ofrece los dispositivos coincidentes de Smart Life, Home Assistant, Hue y
  Apple Home, o «enlazar después». Una lámpara en el techo se convierte en lámpara de techo, una a la altura del hombro en lámpara de pie; un
  aire acondicionado va en su pared.
- **Míralo antes de guardarlo:** el plano desde arriba, habitaciones para renombrar, pines para quitar, y si se convierte en la
  casa o en otra planta de la casa que tienes. **Guardar y afinar** abre el editor en él.
- El teléfono mantiene la pantalla despierta mientras escanea, y termina el escaneo él mismo si se calienta demasiado.

## 1.4.0 — en TestFlight

### Llega a todo en el modelo 3D

- **Gira la casa del todo** con un dedo, e inclínala desde casi a nivel del suelo hasta recta hacia abajo.
  Las paredes exteriores de tu lado se hunden fuera del camino según avanzas, sea el lado que sea.
- **Dos dedos mueven la casa** arriba, abajo, izquierda y derecha, y pellizcan para acercar, más cerca que antes. Lo que hay bajo tus
  dedos se queda bajo ellos.
- **En el Mac:** arrastra para girar. Dos dedos en el trackpad mueven la casa y un pellizco acerca; con un ratón la rueda
  acerca, y el botón derecho o central o arrastrar con Shift la mueve.
- **Un botón restaura la vista.** Aparece junto al modelo solo mientras la vista ha cambiado.
- Tu vista se queda donde la dejaste: una habitación se encuadra desde tu ángulo, y salir de una habitación o un dispositivo vuelve a ella.
- Las sombras se redibujan cuando el modelo deja de moverse, así que girarlo no da tirones.

## 1.3.0 — en TestFlight

### Casas de varias plantas

- **Plantas.** Una casa puede tener tantas plantas como necesite, cada una con su nombre y altura de techo (un sótano
  también). El modelo 3D muestra una planta cada vez, apoyada en las plantas de debajo; botones bajo el modelo cambian de
  planta, y elegir una habitación, una lámpara o un aire acondicionado va a su planta por sí solo. El panel lista dispositivos planta a planta,
  empezando por la mostrada, y recuerda qué planta miraste por última vez.
- **Escaleras**, como un mueble que sube a la planta de arriba.
- Una demostración nueva, **House**, en dos plantas, en el menú de planos, los Ajustes del iPhone y **Casa nueva**.
- Los widgets dibujan la planta con más lámparas encendidas. La pantalla de Dispositivos del teléfono nombra la planta de cada habitación.
- Acceso para IA puede leer y construir casas de varias plantas (`add_floor`, `"level"` en habitaciones, muebles y aberturas).
- Una casa de una planta se ve y funciona como antes; su archivo de plano no cambia.

### El editor de planos

- **Pestañas de planta sobre el plano**, con **+ Planta**. Una planta nueva copia las habitaciones de la de abajo (sus ventanas y
  puertas interiores también), o empieza como una habitación tan grande como ella; la planta de abajo se muestra atenuada bajo la que se edita,
  con sus escaleras, para que paredes y descansillos alineen. Los ajustes de una planta: nombre, altura de techo, orden, quitar.
- **Redimensiona una habitación desde cualquier esquina o lado**, no solo la esquina inferior derecha. Los bordes se ajustan a las paredes de las
  habitaciones de alrededor (y de la planta de abajo), con una línea guía; mantén ⌥ para que no.
- **Puertas y ventanas se deslizan por las paredes** y saltan a la más cercana; arrastra los puntos en sus extremos para hacerlas
  más anchas. Una ventana nueva va en una pared lejana, donde el modelo 3D la muestra.
- **Partir en dos** divide una habitación, mueve sus lámparas y aires acondicionados a la mitad en la que están y pone una puerta entre ellas.
- **Duplicar** (⌘D) y **girar** (R, ⇧R) en el Mac; botones para ambos en el teléfono.
- **Acercar y moverse en el Mac:** desplazar, pellizcar o ⌘-desplazar, arrastrar el plano vacío o mantener Espacio; botones de
  zoom y ⌘0 para ver la planta entera.
- **Una barra de añadir bajo el plano** (Mac): habitación, lámpara, aire acondicionado, puerta, ventana, escaleras, muebles. En el teléfono, **Añadir** tiene
  también ventanas, escaleras y plantas.
- Una lista de atajos bajo los ajustes de Casa.
- **Arreglado:** en vistas web basadas en Chrome (Android) el editor no llenaba su ventana.
- **Arreglado (teléfono):** una ficha deslizándose fuera aún podía capturar un toque.

## 1.2.0 — 2026-10-28

### iPhone

- **iPhone Duo.** Abierto, la app llena la pantalla interior (no una columna del tamaño de un teléfono en su centro): la casa en 3D en una mitad, escenas, habitaciones y
  dispositivos en la otra. Semiabierto como un libro se parte exactamente por el pliegue; levantado como un portátil, el modelo
  está en la mitad superior y los controles en la inferior. En vertical y plano, las tarjetas van de tres en fila. Abrir
  el teléfono reproduce el barrido de cámara y las luces encendiéndose. Ver [iPhone Duo](README.md#iphone-duo).
- **El editor de planos en una pantalla ancha** mantiene el plano a la izquierda y los detalles de lo elegido a la
  derecha; **Añadir** y **Elementos** se abren como tarjetas en el centro.
- **Ajustes, conexiones y la pantalla de bienvenida** mantienen un ancho legible en una pantalla ancha. En una pantalla corta (la
  exterior del Duo) la pantalla de bienvenida se aprieta, y se desplaza donde ni eso encaja.

## 1.1.0 — 2026-10-22

### iPhone

- **Arreglado: la app se cerraba al primer toque en iOS 17.** Hacía su vista web antes de tener ventana; ahora la hace
  cuando aparece en pantalla por primera vez.
- **Editor del teléfono:** un toque en lo ya seleccionado trae sus detalles.
- **House Control en el Centro de control:** un botón que abre la app, para el Centro de control, la pantalla bloqueada y el
  botón de acción (iOS 18). Se abre en la casa en 3D y, hecho ancho, dice cómo está la casa («6 encendidas · AC 23°»); tócalo
  mientras editas el Centro de control para que abra el editor de planos o los ajustes en su lugar. **Abrir House Control** está
  también en Atajos.

### Mac

- **Ventana de Ajustes** (⌘,): General (Abrir al iniciar sesión, la isla), Casa (planos, el editor, archivos de plano),
  Conexiones (Smart Life, Home Assistant, Hue y Apple Home, cada uno a un clic de su configuración), iPhone (emparejamiento
  y quién está conectado), Acceso para IA y Acerca de. Está también en el menú de clic derecho del icono de la barra de menús y el menú
  del engranaje del panel ([#6](https://github.com/0xProbabillity/house-control/issues/6)).
- **Abrir al iniciar sesión**, en el menú de clic derecho del icono de la barra de menús y en el menú del engranaje del panel: House Control arranca con
  tu Mac. Es la entrada de la app en Ajustes del Sistema → General → Ítems de inicio de sesión, así que también se puede desactivar ahí.
  Ejecutada desde la imagen de disco, la app pide primero ser movida a Aplicaciones; movida allí después, el ítem de inicio la sigue.

### 3D

- **Los planos con muchas lámparas ya no se dibujan en negro.** Cada lámpara que proyecta sombra le cuesta a la vista 3D una unidad de textura,
  y una casa real con más de unas 15 lámparas se quedaba sin ellas. Hasta 8 lámparas conservan su sombra ahora (una por
  habitación primero, luces de techo y colgantes antes que el resto); todas siguen iluminando su habitación. Gracias,
  [@wzpan](https://github.com/wzpan) ([#13](https://github.com/0xProbabillity/house-control/pull/13)).
- **Un aire acondicionado o calefactor bajo en la pared sopla a lo largo del suelo** en vez de a través de él. Gracias,
  [@sidun-av](https://github.com/sidun-av) ([#10](https://github.com/0xProbabillity/house-control/pull/10)).

### Home Assistant

- **Un termostato encendido pero sin funcionar se muestra en reposo.** Cuando la habitación ya está bastante caliente (o fría), Home
  Assistant reporta `hvac_action: idle`; la unidad 3D deja entonces de soplar aire y su tarjeta y chip de la isla se contornean
  con «En reposo» en vez de encenderse como si calentara. Gracias, [@sidun-av](https://github.com/sidun-av)
  ([#14](https://github.com/0xProbabillity/house-control/pull/14)).

## 1.0.0 — 2026-10-15

### Widgets, controles y acciones rápidas

- **Widgets** para la pantalla de inicio, pantalla bloqueada y StandBy del iPhone, y para el escritorio del Mac: Casa en 3D,
  Escenas, Luz, Habitación, Clima y Estado de la casa.
- **Controles del Centro de control** en el iPhone: Todas las luces, una Luz, una Escena y un Aire acondicionado.
- **Acciones rápidas** en el icono de la app del iPhone, elegidas en Ajustes.
- Todos los widgets están vivos: toca una lámpara, una escena o un aire acondicionado y se conmuta sin abrir la app. En el Mac la app en
  la barra de menús lo lleva a cabo; en el iPhone el widget habla con Home Assistant, Hue y Smart Life él mismo.
  Ver [docs/widgets.md](https://github.com/0xProbabillity/house-control/blob/main/docs/widgets.md).

### Una app de iPhone que no necesita Mac

- **Editor de planos en el teléfono:** el editor del Mac dispuesto para un dedo — toca para seleccionar, arrastra lo seleccionado,
  desplaza, pellizca para acercar, detalles en una ficha desde abajo. **Casa nueva** empieza desde una habitación o una distribución de demostración.
- **Pantallas de Home Assistant y Philips Hue** en el teléfono; los servidores y bridges en el Wi-Fi se encuentran solos.
- **Dispositivos:** enlaza cada lámpara y aire acondicionado a un dispositivo real desde una lista buscable, o añade varios dispositivos a una habitación
  ya enlazados.
- **Smart Life en un solo teléfono:** guarda el código de inicio de sesión en Fotos y escanéalo desde la app Smart Life.
- **Sincronización en ambas direcciones.** Un Mac emparejado es opcional. Los planos editados en cualquier lado llegan al otro, y también las conexiones de Home Assistant
  y Hue (gana la más nueva, incluida una desconexión). Si ambos cambiaron el plano estando separados, el teléfono
  pregunta cuál conservar.

### Dos ediciones de iPhone

- **Edición App Store:** Home Assistant, Philips Hue y Apple Home.
- **Edición Smart Life:** todo eso más Smart Life / Tuya, para TestFlight y tu propio teléfono.
- Smart Life vive ahora en su propio módulo (`HouseSmartLife`), enlazado solo por la app de Mac y la edición Smart Life.
  Las dos ediciones son apps separadas y pueden estar en un teléfono.

### También

- Enlaces de **Acerca de** (sitio web, política de privacidad, soporte, código fuente) en el iPhone y en el menú del Mac.
- El editor solo ofrece las plataformas que tiene la app.
- Un manifiesto de privacidad para los widgets.
- Desde esta release, cada imagen de disco de Mac lleva una atestación de procedencia de compilación:
  `gh attestation verify HouseControl-1.0.0.dmg --repo 0xProbabillity/house-control`
  ([#5](https://github.com/0xProbabillity/house-control/issues/5)).

### Arreglado

- El iPhone nunca encontraba Hue Bridges ni servidores Home Assistant en la red: iOS solo explora los tipos Bonjour que una
  app declara, y esos dos faltaban.
- Los widgets podían saltar atrás a un estado más antiguo cuando la app arrancaba con toques de widget aún en cola.

## 0.1.0 — 2026-10-14

La primera release pública: la casa como modelo 3D vivo en la barra de menús del Mac y en el iPhone, la isla bajo el
notch, el editor de planos, Acceso para IA, y Smart Life, Home Assistant, Philips Hue y Apple Home.

Esta imagen se compiló cuando el repositorio aún era privado, así que no tiene atestación de procedencia de compilación — solo se puede comprobar su
SHA-256.
