# El archivo del plano

Una casa es un documento JSON. La escena 3D, el panel y el editor se construyen desde él, así que cambiar el
archivo cambia la casa.

- Tu plano: `~/Library/Application Support/HouseControl/plan.json`
- Demostraciones incluidas: [`web/public/plans/home.json`](../web/public/plans/home.json),
  [`studio.json`](../web/public/plans/studio.json) y, en dos plantas, [`house.json`](../web/public/plans/house.json)

Rara vez necesitas escribirlo a mano — **Editar casa…** lo hace por ti — pero es simple, estable y fácil de
generar o versionar. Carga un archivo con **Cargar plano…** en el menú de clic derecho del icono de la barra de menús, o con
**Importar…** en el editor.

<p align="center">
  <img src="studio.png" width="300" alt="El plano de demostración Studio">
</p>

## Coordenadas

Todo está en metros, visto desde arriba: `x` crece hacia la derecha (este), `z` crece hacia abajo (sur).
Las alturas (`y`, `sill`, `head`) son metros sobre el suelo. Los ángulos son grados.

## Un ejemplo pequeño completo

```jsonc
{
  "name": "Home",
  "wallHeight": 2.6,
  "interiorWallHeight": 1.25,
  "outdoorTemp": 29,
  "camera": { "azimuth": 34, "elevation": 47 },

  "rooms": [
    { "id": "living", "name": "Living", "rect": [0, 0, 6.4, 4.6], "floor": "oak" },
    { "id": "bath",   "name": "Bathroom", "rect": [6.4, 0, 2.2, 3.6], "floor": "tile" }
  ],

  "openings": [
    { "type": "door",   "from": [6.4, 1.0], "to": [6.4, 1.9] },
    { "type": "window", "from": [0, 1.0],   "to": [0, 2.6], "sill": 0.85, "head": 2.1 }
  ],

  "furniture": [
    { "type": "sofa", "pos": [3.9, 2.4], "rot": -90, "width": 2.5, "color": "#8b93a7" },
    { "type": "rug",  "pos": [2.6, 2.4], "size": [2.4, 1.6] }
  ],

  "lights": [
    { "id": "living.main", "name": "Ceiling", "room": "living", "type": "ceiling", "pos": [2.9, 2.3],
      "capabilities": ["brightness", "temp"] },
    { "id": "living.floor", "name": "Floor lamp", "room": "living", "type": "floor", "pos": [5.8, 0.6] },
    { "id": "living.tv", "name": "TV backlight", "room": "living", "type": "strip", "pos": [0.13, 2.3],
      "y": 1.05, "rot": 90, "length": 1.5, "capabilities": ["brightness", "color"], "color": "#7b5cff" }
  ],

  "acs": [
    { "id": "living.ac", "name": "Living AC", "room": "living", "wall": "west", "pos": [0, 0.8], "y": 2.2 }
  ],

  "scenes": [
    { "id": "movie", "name": "Movie", "icon": "film",
      "lights": { "*": { "on": false }, "living.tv": { "on": true, "brightness": 0.9, "color": "#6a4cff" } },
      "acs": { "*": { "target": 23 } } }
  ]
}
```

## Nivel superior

| Campo | Por defecto | Significado |
| --- | --- | --- |
| `name` | `"Home"` | Se muestra en la cabecera del panel |
| `wallHeight` | `2.6` | Altura de las paredes exteriores |
| `interiorWallHeight` | `1.25` | Cuánto se dibuja de las paredes interiores, para que no oculten las habitaciones |
| `outdoorTemp` | `27` | Se usa para estimar la temperatura de la habitación de un aire acondicionado sin sensor |
| `camera.azimuth`, `camera.elevation` | `34`, `47` | Vista por defecto. Las paredes frente a la cámara se recortan, así que el acimut decide qué lado está abierto |
| `levels` | una planta | Las plantas de una casa con varias, la más baja primero. Ver [Plantas](#levels-plantas) |

## `levels`: plantas

Una casa de una planta no necesita nada aquí. Una con varias lista sus plantas, la más baja primero:

```jsonc
"levels": [
  { "id": "ground", "name": "Ground floor" },
  { "id": "upper",  "name": "First floor", "wallHeight": 2.5 }
]
```

| Campo | Significado |
| --- | --- |
| `id` | Único. Habitaciones, muebles y aberturas se refieren a él con `"level"` |
| `name` | Se muestra en los botones de planta del panel y el editor |
| `wallHeight` | Opcional: la altura de pared propia de esta planta (si no, el `wallHeight` de la casa) |

Cada habitación, mueble y abertura dice entonces en qué planta está con `"level": "<id>"`; sin él, está
en la primera. Las lámparas y los aires acondicionados están en la planta de su habitación. Todas las plantas comparten una rejilla, así que una habitación arriba en
`[0, 0, 4, 3]` queda justo sobre la habitación en `[0, 0, 4, 3]` de abajo. Cada planta se apoya en la de debajo
(sus paredes más una losa de 30 cm); la vista 3D muestra una planta cada vez, con las de debajo, y el editor
dibuja la planta inferior atenuada para que paredes y escaleras alineen. Las escaleras son un mueble en la planta inferior
(`"type": "stairs"`).

## `rooms`

| Campo | Significado |
| --- | --- |
| `id` | Único. Las luces y los aires acondicionados se refieren a él |
| `name` | Se muestra en el filtro de habitaciones |
| `rect` | `[x, z, width, depth]` |
| `floor` | `oak`, `walnut`, `tile` or `stone` |
| `level` | La planta en la que está, en una casa con [varias](#levels-plantas) |

Las habitaciones son rectángulos. Donde dos se tocan, aparece una pared interior por sí sola; haz una habitación en L con dos.

## `openings`

Un hueco en una pared, dado por sus dos extremos sobre esa pared. Debe ser horizontal o vertical.

| Campo | Significado |
| --- | --- |
| `type` | `door`, `window`, u `open` (un paso sin puerta, o un trozo de pared ausente) |
| `from`, `to` | Extremos `[x, z]` |
| `sill`, `head` | Parte inferior y superior de una ventana. Por defecto `0.85` y `2.1` |
| `level` | Su planta, en una casa con [varias](#levels-plantas) |

## `furniture`

Solo decoración. Cada pieza tiene `type`, `pos` (`[x, z]` de su centro), un `rot` opcional y, en una casa con
[varias plantas](#levels-plantas), su `level`.

| `type` | Opciones extra |
| --- | --- |
| `sofa` | `width`, `color` |
| `armchair` | `color` |
| `coffeeTable` | `width` |
| `rug` | `size` (`[width, depth]`), `color` |
| `tv`, `sideboard`, `dresser`, `desk`, `vanity` | `width` |
| `diningSet` | `width`, `chairs` |
| `island` | `width`, `stools` |
| `kitchen` | `width`, `upper` (muebles altos, `true` por defecto) |
| `bed` | `width`, `color` |
| `wardrobe`, `bookshelf` | `width`, `height` |
| `plant` | `height` |
| `stairs` | `width`, `depth` (su longitud), `height` (hasta la planta de arriba por defecto). Suben alejándose del frente |
| `fridge`, `nightstand`, `bathtub`, `toilet` | — |

## `lights`

| Campo | Significado |
| --- | --- |
| `id` | Único |
| `name` | Se muestra en la tarjeta |
| `room` | El `id` de su habitación |
| `type` | `ceiling`, `pendant`, `spots`, `floor`, `table` or `strip` |
| `pos` | `[x, z]` |
| `y` | Altura, si la por defecto del tipo no encaja |
| `rot` | Rotación, para tiras y focos |
| `length` | Longitud de una `strip` |
| `capabilities` | Cualquiera de `brightness`, `temp`, `color`. Omítelo para un enchufe inteligente simple que solo conmuta |
| `outlet` | `true` lo muestra como enchufe (una toma en la pared más cercana de su habitación, solo encendido/apagado) en vez de lámpara. Las apps anteriores a 1.7 lo ignoran y muestran el `type` |
| `tree` | Lo muestra como un árbol de Navidad donde está `pos` — ver abajo. Ponle `"type": "floor"`, que es lo que muestran en su lugar las apps anteriores a 1.9 |
| `garland` | Lo muestra como una guirnalda en la pared más cercana de su habitación, de `length` metros — ver abajo. Ponle `"type": "strip"` |
| `color` | Color inicial de una luz de color |
| `link`, `tuya` | Enlace a un dispositivo real (`"service"`: `homeassistant`, `hue`, `homebridge`, `homekit`) — ver abajo |

### Árboles de Navidad y guirnaldas

Un árbol o una guirnalda es una lámpara para todo lo demás — escenas, widgets, el enchufe inteligente (o la tira de luces inteligente)
al que está enlazado. Su aspecto está en el plano; el color de sus bombillas y lo que hacen se cambian en su tarjeta en el
panel, como el color de una lámpara, y empiezan como dice el plano.

| Campo de `tree` | Significado |
| --- | --- |
| `style` | `classic`, `slim`, `full` o `spiral` (un cono de luces en un alambre). Por defecto `classic` |
| `height` | Metros, de `0.4` hasta justo bajo el techo. Por defecto `1.8` |
| `width` | Metros de ancho en la base. Por defecto: según el estilo y la altura |
| `color` | Las agujas: `green`, `blue` (pícea azul), `frosted`, `white`, `silver` o `gold` |
| `ornaments` | `classic` (rojo y dorado), `silver` (plata y azul), `candy`, `rainbow` o `none` |
| `topper` | `star`, `snowflake` or `none` |
| `gifts` | `false` para que no haya regalos debajo |
| `lights` | `multi`, `warm`, `cool`, `blue`, `icy`, `red`, `green` or `purple` |
| `effect` | `steady`, `twinkle`, `chase` or `fade` |

| Campo de `garland` | Significado |
| --- | --- |
| `style` | `swag` (colgando entre ganchos), `straight` o `curtain` (hilos colgando) |
| `drop` | Cuánto cuelga una cortina, en metros |
| `lights`, `effect` | Como en un árbol. Por defecto `warm`, `steady` |

```jsonc
{ "id": "living.tree", "name": "Christmas tree", "room": "living", "type": "floor", "pos": [5.5, 4.3],
  "tree": { "style": "classic", "height": 1.9, "lights": "multi", "effect": "twinkle" },
  "link": { "service": "homeassistant", "id": "switch.tree_plug" } }
```

Una luz con `"seasonal": true` solo se pone desde mediados de noviembre hasta el 20 de enero (los árboles de las casas de demostración).

## `vacuums`

Un robot aspirador y su base. Limpia las habitaciones de su planta y se mueve entre ellas por las puertas y pasos
abiertos. Las apps anteriores a 1.9 ignoran `vacuums`.

| Campo | Significado |
| --- | --- |
| `id`, `name` | Como en las luces |
| `room` | La habitación en la que está su base |
| `pos` | `[x, z]` de la base; se apoya en la pared más cercana de la habitación |
| `link`, `tuya` | Enlace a un aspirador real (`"service"`: `roborock`, `homeassistant`); uno no enlazado es un aspirador de demostración que limpia el modelo 3D |

## `tvs`

Un televisor sobre su mueble o en la pared. Las apps anteriores a 1.10 ignoran `tvs`; para ellas el editor también mantiene un mueble de TV simple
en `furniture` (con `"device"` nombrando el televisor) bajo cada televisor apoyado.

| Campo | Significado |
| --- | --- |
| `id`, `name` | Como en las luces |
| `room` | La habitación en la que está |
| `pos` | `[x, z]` de su centro |
| `rot` | Hacia dónde mira la pantalla, en grados, como los muebles: `0` mira al sur (+z) |
| `width` | El ancho de la pantalla en metros (por defecto `1.22`, una pantalla de 55 pulgadas; 65 pulgadas son `1.43`) |
| `wall` | `true` para un televisor en la pared en vez de sobre un mueble |
| `link` | Enlace a un televisor real (`"service"`: `tv`, `homeassistant`, `homebridge`, `homekit`); uno no enlazado es un televisor de demostración que reproduce solo |
| `tuya` | En vez de `link`, un mando IR de un emisor Smart Life: `{"deviceId": "<remote>"}`, más, para teclas aprendidas `"homeId"` and `"keys": {"power": "<Tap-to-Run scene id>", "volumeUp": "…"}` (nombres de tecla como los del mando: `power`, `powerOn`, `powerOff`, `volumeUp`, `volumeDown`, `mute`, `channelUp`, `channelDown`, `up`, `down`, `left`, `right`, `ok`, `back`, `home`, `menu`, `input`, `playpause`, `info`, `settings`) |

Una escena también puede conmutar televisores: `"tvs": { "living.screen": { "on": true, "volume": 20 }, "*": { "on": false } }`.

## `acs`

| Campo | Significado |
| --- | --- |
| `id`, `name`, `room` | Como en las luces |
| `wall` | La pared de la que cuelga: `north`, `south`, `east` o `west` |
| `pos` | `[x, z]`, en esa pared |
| `y` | Altura. Por defecto `2.2` |
| `min`, `max` | Rango de la temperatura objetivo. Por defecto `16` y `30` |
| `link`, `tuya` | Enlace a un dispositivo real — ver abajo |
| `sensor` | Un termómetro para la habitación — ver abajo |

## `scenes`

| Campo | Significado |
| --- | --- |
| `id`, `name` | Id único y la etiqueta del botón |
| `icon` | `sun`, `sofa`, `film`, `moon`, `door`, `table`, `bed`, `tv` or `sparkles` |
| `lights` | Id de luz → qué poner: `on`, `brightness` (0–1), `temp` (2200–6500 K), `color` (`#rrggbb`) |
| `acs` | Id de aire acondicionado → qué poner: `on`, `target`, `mode` (`cool`, `heat`, `dry`, `fan`, `auto`), `fan` (`auto`, `low`, `medium`, `high`, `turbo`) |

En ambos mapas la clave `"*"` se aplica a todos los dispositivos, y la entrada propia de un dispositivo la sustituye.

## Enlazar dispositivos reales

Una luz o un aire acondicionado se vuelve real cuando se enlaza a un dispositivo de una plataforma conectada. El editor rellena el enlace
cuando eliges un dispositivo en **Dispositivo real**; a mano se ve así:

```jsonc
// Home Assistant (un id de entidad), Philips Hue (el id de luz del bridge), Apple Home (el id de servicio de HomeKit)
{ "id": "living.floor", "name": "Floor lamp", "room": "living", "type": "floor", "pos": [5.8, 0.6],
  "link": { "service": "homeassistant", "id": "light.floor_lamp" } }

// Un aire acondicionado con un termómetro de cualquier plataforma para su temperatura de habitación
{ "id": "living.ac", "name": "Living AC", "room": "living", "wall": "west", "pos": [0, 0.8],
  "link": { "service": "homeassistant", "id": "climate.living_room" },
  "sensor": { "service": "hue", "id": "<id del termómetro de un sensor de movimiento Hue>" } }

// Smart Life mantiene su propio objeto
{ "id": "bed.ac", "name": "Bedroom AC", "room": "bedroom", "wall": "north", "pos": [2, 0],
  "tuya": { "deviceId": "<id de dispositivo>", "sensorId": "<id de un sensor de temperatura Smart Life en la habitación>" } }
```

| Campo | Significado |
| --- | --- |
| `link.service` | `homeassistant`, `hue` or `homekit` |
| `link.id` | El dispositivo en esa plataforma |
| `sensor` | Solo aires acondicionados, opcional: `{ "service", "id" }` de un sensor de temperatura cuya lectura se muestra como temperatura de la habitación. Un aire simulado también puede tener uno |
| `tuya.deviceId` | El dispositivo Smart Life |
| `tuya.sensorId` | Solo aires enlazados a Smart Life, opcional: un sensor de temperatura Smart Life |
| `tuya.codes.switch` | Opcional: el punto de datos que conmuta el dispositivo, cuando no es el habitual — p. ej. `"switch_2"` para el segundo canal de un interruptor doble |

Los dispositivos sin enlace siguen simulados, así que un plano puede mezclar reales e imaginarios, y una casa puede mezclar
plataformas: lámparas Hue, un aire acondicionado de Home Assistant y un enchufe Smart Life lado a lado.

Los IDs de dispositivo identifican tu hardware. Quita los objetos `link`, `sensor` y `tuya` antes de compartir un plano.

## Errores

Un plano que no cuadra — una habitación desconocida, un id duplicado, una abertura no alineada con los ejes — no se
dibuja a medias: el panel dice qué está mal y dónde, y el editor muestra lo mismo en su barra de estado.
