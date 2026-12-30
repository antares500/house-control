# Catálogo de ramas de producto

Mapa de cobertura, no lista cerrada de modelos. Al conectar una cuenta se lee
su listado real y cada dispositivo se reconoce por rama y capacidades
declaradas; lo desconocido entra como genérico seguro, nunca se descarta.
Estado: **cubierto** = mapeador semántico en código; **parcial** = entra y se
controla lo declarado, falta capa específica; **pendiente** = exige cuenta
real o protocolo aún no integrado. Sin compilar en Xcode todavía.

## Aqara (10 ramas)
Reconocimiento: `deviceTypesList` + endpoint + `functionCode` + `traitCode`.
| Rama | Capacidades | Estado |
|---|---|---|
| Hub, panel, mando IR | hijos, brillo/volumen, envío IR sin estado real | parcial |
| Iluminación | encendido, brillo, temperatura, color | cubierto |
| Interruptores, enchufes, relés, válvulas | canales por endpoint, potencia/energía | cubierto |
| Cortinas, persianas, garaje | posición %, inclinación | parcial |
| Clima y calefacción | termostato, AC, suelo radiante, aerotermia, ventilación | parcial |
| Sensores ambientales y seguridad | temperatura, humedad, presencia, contacto, fuga, humo/gas | cubierto |
| Botones y mandos | eventos pulsación/giro/gesto | parcial |
| Cerraduras y acceso | estado, eventos; credenciales fuera | parcial |
| Cámaras, videoportero, media | estado/control por traits; vídeo no oficial | parcial |
| Electrodomésticos y energía Matter | programa/estado, EV, batería, solar | parcial |

## Xiaomi Mi Home (10)
Reconocimiento: URN MIoT `device:<rama>` + servicios/propiedades `siid/piid`.
| Rama | Capacidades | Estado |
|---|---|---|
| Luz, interruptor, enchufe | luz completa, canales, energía | cubierto |
| Cortina, ventana, tendedero | posición %, parar | parcial |
| Clima, ventilación, aire | AC, termostato, ventilador, purificador, humedad | parcial |
| Sensores, botones, gateway | sensores y eventos; BLE/IR no por vía oficial | parcial |
| Cámara, videoportero, cerradura | controles MIoT; vídeo P2P pendiente | parcial |
| Robot aspirador/friegona | modos, batería; mapa cifrado pendiente | parcial |
| Lavado, frío, agua, hogar | programa, compartimentos, termo, purificador | parcial |
| Cocina y pequeño electrodoméstico | estado, consigna, inicio con confirmación | parcial |
| TV, proyector, altavoz, IR | volumen, entrada, reproducción | parcial |
| Mascotas, plantas, salud | alimentar, sensores, medidas | parcial |

## Tuya / Smart Life (11)
Reconocimiento: `category` + DP declarados en functions/status.
| Rama | Capacidades | Estado |
|---|---|---|
| Iluminación (`dj` y afines) | brillo, temperatura, color, escenas | parcial |
| Interruptores, enchufes, regletas (`kg/cz/pc`) | canales, energía escalada | parcial |
| Clima y calefacción (`kt/wk/qn`) | consigna, modo, ventilador | parcial |
| Aire y ambiente (`fs/kj/jsq/cs`) | ventilador, purificador, humedad | parcial |
| Persianas, puertas, garaje, riego (`cl/mc/ggq`) | posición, abrir/cerrar, válvula | parcial |
| Sensores y medición | temperatura, humedad, presencia, fuga, humo, CO2, cuadro eléctrico | parcial |
| Cámaras, alarma, sirena (`sp/sgbj/mal`) | detección, privacidad, foco; vídeo HLS | parcial |
| Cerraduras y acceso (`ms/videolock`) | estado; credenciales fuera | pendiente |
| Robot aspirador (`sd`) | limpiar, base, succión; mapa fuera | parcial |
| Electrodomésticos, cocina, mascotas | programa, fases, ración | parcial |
| Mandos IR y subdispositivos (`ykq`) | emisión sin estado real, hijos de pasarela | parcial |

## Tapo / TP-Link (11)
Reconocimiento: `deviceType` + familia de modelo + componentes/hijos.
| Rama | Capacidades | Estado |
|---|---|---|
| Enchufes y regletas (`SMART.TAPOPLUG`) | tomas hijo, energía, horarios | cubierto |
| Iluminación (`SMART.TAPOBULB`) | brillo, color, temperatura, efectos | cubierto |
| Interruptores, dimmers, botones (`SMART.TAPOSWITCH`) | canales, regulación, eventos | parcial |
| Hubs, sirena, chime, IR (`SMART.TAPOHUB`) | hijos, sirena, IR aprendido | parcial |
| Sensores de hub | movimiento, presencia, contacto, fuga, clima | pendiente cuenta real |
| Termostato y válvula TRV | consigna, modo, antihielo | parcial |
| Cámaras (`SMART.IPCAMERA`) | detección, PTZ, foco; directo relay pendiente | parcial |
| Timbres y campanas | evento, vídeo, chime | parcial |
| Cerraduras (`DL*`) | estado; credenciales fuera | pendiente |
| Robot aspirador (`SMART.TAPOROBOVAC`) | limpieza, base, zonas | parcial |
| Kasa heredada/compatible | enchufes, interruptores, hub, TRV | parcial |

## SmartThings (12)
Reconocimiento: categoría + capabilities por componente.
| Rama | Capacidades | Estado |
|---|---|---|
| Iluminación, interruptores, enchufes | brillo, color, energía | cubierto |
| Sensores y botones | contacto, movimiento, presencia, humo, clima | cubierto |
| Cerraduras, puertas, persianas, válvulas | cierre, posición, válvula | cubierto |
| Clima principal | AC, termostato, aerotermia/ACS Samsung | parcial |
| Ventilación y aire | ventilador, purificador, calidad aire | parcial |
| Cocina | frigo, horno, lavavajillas, campana | parcial |
| Lavandería y cuidado ropa | programa, progreso, fin estimado | parcial |
| Robot aspirador | estado y control básico | parcial |
| TV y audio | volumen, fuente, reproducción | parcial |
| Cámara, timbre, seguridad | movimiento/sonido; vídeo hueco | parcial |
| Hub, escenas, infraestructura | escenas de ubicación | cubierto |
| Energía y otros | medidores, cargador EV, solar, batería | parcial |

## Ring (9)
Reconocimiento: colección de cuenta + `kind`/`deviceType`/`categoryId`.
| Rama | Capacidades | Estado |
|---|---|---|
| Videoportero | eventos, instantánea, historial, intercom | cubierto sin directo |
| Cámara stickup/spotlight/floodlight | luz, sirena, movimiento | cubierto sin directo |
| Cámara ONVIF de terceros | cámara integrada | pendiente |
| Chime | volumen, prueba | cubierto |
| Intercom | llamada, apertura portal | cubierto |
| Alarm: base, teclado, sensores | armado, contacto, humo/CO, fuga | pendiente |
| Smart Lighting | luces y sensores con bridge | pendiente |
| Z-Wave de terceros vía Alarm | cerradura, termostato, interruptor | pendiente |
| Garaje y acceso de terceros | estado/apertura | pendiente |

## Roborock (7)
Reconocimiento: categoría + protocolo `pv` + traits de robot/base.
| Rama | Capacidades | Estado |
|---|---|---|
| Robot V1 (`pv=1.0`) | limpieza, mapa, habitaciones, base | parcial |
| Robot B01 Q7/Q10 | limpieza por nube | pendiente |
| Húmeda/seca Dyad (`pv=A01`) | telemetría, batería, filtro | parcial |
| Lavadora-secadora Zeo (`pv=A01`) | ciclo, tiempo restante | parcial |
| Base multifunción | subcapacidad del robot, no dispositivo | parcial |
| Cortacésped robótico | app propia | pendiente |
| Aspiradora escoba | sin cuenta conectada | no integrada |

## 4HEAT / TiEmme (3)
Reconocimiento: filemap del modelo (`syevo`/`2ways`); sin filemap, solo lectura.
| Rama | Capacidades | Estado |
|---|---|---|
| Estufa pellet de aire | encendido confirmado, consigna, potencia 1-5/Auto | cubierto |
| Termoestufa/caldera hydro, ACS/buffer | consigna agua/ambiente, presión, temperaturas | parcial |
| Quemador/combi multifuel | modo/combustible si el filemap lo declara | pendiente cuenta real |

## Ariston NET (8)
Reconocimiento: familia de planta `sys`/`wheType`; zonas y tanques son hijos.
| Rama | Capacidades | Estado |
|---|---|---|
| GALEVO caldera gas | modo planta, zonas, ACS, presión, consumo | cubierto |
| GALEVO aerotermia e híbrida | zonas frío/calor, ACS, estado bomba | parcial |
| BSB (Elco/Remocon) | zonas, ACS | parcial |
| VELIS termo eléctrico/híbrido | modo, consigna/duchas, Eco, Boost | cubierto |
| VELIS Slp termo bomba de calor | ACS, antilegionela, antihielo | parcial |
| Zonas calefacción/refrigeración | hijos `planta+zona`, consigna, modo | cubierto |
| Tanques ACS/inercia | capacidad de planta, no planta propia | parcial |
| Aire acondicionado split (Midea) | clima por protocolo aparte | pendiente |

Total: 81 ramas. Huecos reales: vídeo en directo Ring/Tapo/Xiaomi/Aqara,
credenciales de cerraduras, mapas de robot, Alarm/Smart Lighting Ring,
listado automático 4HEAT y verificación con cuentas reales en todas.

---

## Cuántos dispositivos puede haber de cada tipo (conteos, 2026-12-30)

Respuesta corta: las 81 ramas no son 81 modelos. Detrás de cada rama puede
haber desde 1 modelo (4HEAT, Ariston) hasta miles o millones de referencias
(Tuya, Xiaomi, SmartThings de terceros). Por eso el reconocimiento es por
rama/capacidad declarada y no por lista de modelos: una lista cerrada
quedaría vieja en semanas en las plataformas abiertas.

Cómo leer esta sección:

- **CONTADO**: cifra leída en una fuente pública el 2026-12-30, con URL.
  Contado no significa total mundial: una tienda regional cuenta solo su
  región y una página de categorías cuenta tipos, no modelos.
- **ESTIMACIÓN**: orden de magnitud deducido de las categorías contadas y de
  cómo vende cada marca (variantes por país, color, capacidad, potencia).
  No es una cifra exacta y no debe citarse como tal.
- Ninguna de las nueve marcas publica un «total de modelos vigentes en todo
  el mundo» comparable. Quien dé una cifra exacta única por marca, inventa.

### Tabla resumen por marca

| Marca | Ramas aquí | CONTADO (fuente y fecha) | ESTIMACIÓN de modelos/tipos reales |
|---|---|---|---|
| Aqara | 10 | 49 productos en la tienda oficial UE (2026-12-30); 2.200+ SKU en 50+ categorías y 340+ modelos en 15 categorías Apple Home a 2025-12-31 (cifras de Aqara citadas por terceros) | Tienda regional: decenas. Catálogo histórico/global con variantes: miles de SKU; por rama, de unidades (clima) a decenas/cientos de SKU (sensores, interruptores/luces) |
| Xiaomi Mi Home | 10 | Sin conteo oficial de modelos. Tipos MIoT nombrados en listas públicas: 32 tipos en una integración y 40+ en otra (2026-12-30). 1.079 millones de dispositivos conectados a fin de 2025 (resultados Xiaomi citados por terceros) | Decenas de tipos MIoT (`device:<rama>`); modelos: miles (Xiaomi + Mijia + ecosistema, por región). Por rama: decenas a cientos de modelos |
| Tuya / Smart Life | 11 | 103 categorías estándar contadas en la tabla oficial del Standard Instruction Set (2026-12-30). Plataforma: 3.000+ categorías de producto (Tuya, a 2026-06-30) y 1,2 millones de SKU / 3.200+ categorías (20-F FY2025 citado por terceros) | Tipos con código `category`: cientos. Modelos/SKU de terceros: cientos de miles a millones. Por rama: miles de SKU en luz/enchufe/interruptor; cientos en nichos |
| Tapo / TP-Link | 11 | Sin total oficial. 91 modelos en un catálogo de distribuidor revisado contra Tapo Vietnam el 2026-12-23 (cámaras 27, robot 21 con accesorios, luz 12, hubs/sensores 11, interruptores/enchufes 11, timbres/cerraduras 9). En Tapo España, 39 cámaras compatibles con H200 | Vigentes por región: del orden de 80–120 modelos. Rama mayor: cámaras (decenas); resto: unidades a una docena por rama. Kasa heredada suma otra docena larga |
| SmartThings | 12 | 142 categorías de dispositivo contadas en la documentación oficial de Device Profiles (2026-12-30); 138 capabilities cubiertas por su Test Suite (blog oficial, actualizado 2026-12-01) | Tipos/categorías: ~140. Capabilities: ~140. Modelos: Samsung decenas/cientos por rama de electrodoméstico; con terceros Matter/Zigbee/Z-Wave, miles y sin techo publicable |
| Ring | 9 | Sin total oficial. 71 dispositivos en un listado de terceros actualizado el 2026-12-18. Familias oficiales: videoporteros, cámaras, Alarm, Smart Lighting, accesorios | Vigentes: decenas (del orden de 50–80 referencias con generaciones). Por rama: videoporteros/cámaras una docena aprox. cada una; Alarm/Smart Lighting una decena de piezas cada una; terceros Z-Wave/garaje: cientos posibles, no de Ring |
| Roborock | 7 | 24 fichas de robot aspirador contadas en la tienda global oficial (2026-12-30, incluye series); cortacésped: 3 modelos RockMow/RockNeo anunciados en IFA 2025 | Vigentes: del orden de 30–50 modelos entre robot (decenas), húmeda/seca F25/Dyad, escoba H60, Zeo y cortacésped (3). Históricos por región: más |
| 4HEAT / TiEmme | 3 | Sin catálogo público contable: 4HEAT es módulo Wi-Fi + app de TiEmme para placas de estufas/calderas de muchos fabricantes; en código, 2 familias de filemap (`syevo`, `2ways`) | Tipos: 3 ramas. Placas/filemaps: pocas familias. Modelos de estufa/caldera compatibles de terceros: decenas a cientos; no los vende TiEmme, así que no hay lista que contar |
| Ariston NET | 8 | Sin total oficial de modelos conectados. Catálogo-tarifa España 2026 por secciones (termos, calderas, aerotermia ACS, Nimbus, aire). Gama Velis: 3 modelos (Pro, Pro Wi-Fi, Tech Dry Wi-Fi) en 50/80/100 l según Ariston | Conectados vigentes por país: decenas de modelos/familias; con potencias y capacidades, cientos de referencias. Por rama: unidades a una docena de familias |

### Por rama: orden de magnitud (ESTIMACIÓN salvo donde dice CONTADO)

Aqara (10 ramas). CONTADO tienda UE: 49 productos en total, así que por rama
en una tienda regional hay unidades o una docena. Global/histórico: sensores
e interruptores/luces son las ramas grandes (decenas de modelos, cientos de
SKU con variantes); hubs, cámaras/videoportero y cerraduras, una docena larga
de modelos cada una; cortinas, clima y electrodomésticos/energía, unidades a
una docena. Botones/mandos: unidades.

Xiaomi Mi Home (10). Tipos MIoT por rama: la rama «clima, ventilación, aire»
y «cocina/pequeño electrodoméstico» agrupan cada una media docena larga de
tipos (AC, ventilador, purificador, humidificador…; arrocera, freidora,
hervidor…); el resto, 2–5 tipos por rama. Modelos por tipo: decenas en
luz/enchufe/cámara/robot, unidades-decenas en nichos (mascotas, plantas,
salud). Total: miles de modelos; contarlos por tienda no sirve porque el
ecosistema vende por región y marca blanca.

Tuya / Smart Life (11). CONTADO: 103 categorías estándar; repartidas, luz
tiene 9 códigos, interruptores/enchufes 8, sensores/seguridad unos 19,
cerraduras/acceso 10, electrodomésticos/cocina/mascotas unos 30, clima/aire
unos 12, persianas/puertas/riego 4, cámara/alarma 3, robot 1 (`sd`), mandos
1 (`ykq`) más pasarelas. Pero la plataforma declara 3.000+ categorías: las
103 son solo las estándar documentadas. Modelos por categoría: miles en
`dj/kg/cz`, cientos en sensores y clima, decenas en nichos. Total SKU:
orden de millón.

Tapo / TP-Link (11). Con el conteo de distribuidor como ancla (91 modelos,
2026-12-23): cámaras decenas (27 allí; 39 compatibles con H200 en España),
robot una docena larga sin accesorios, luz una docena, enchufes/regletas e
interruptores/botones una docena entre ambos, hubs/sensores una docena,
timbres/cerraduras unidades a una docena, termostato/TRV unidades, Kasa
heredada otra docena larga. Por región varía: EE. UU. tiene cerraduras y
modelos que España no.

SmartThings (12). CONTADO: 142 categorías y 138 capabilities; las 12 ramas
agrupan esas 142 (cocina y sensores son las que más categorías juntan;
hub/escenas, la que menos). Modelos: no contables con terceros; solo
Samsung ya pone decenas de referencias por rama de electrodoméstico con
capacidades/potencias. La unidad de trabajo aquí no es el modelo: es la
capability (138) por componente.

Ring (9). Decenas de referencias vigentes. Videoportero y cámara: una
docena aprox. cada rama contando generaciones; chime e intercom: unidades;
Alarm: base/teclado y media docena larga de sensores; Smart Lighting: media
docena larga de luces/sensores/bridge; ONVIF, Z-Wave y garaje de terceros:
el techo lo ponen los terceros, no Ring (cientos de modelos posibles, solo
entra lo que la cuenta declare).

Roborock (7). Robot: decenas de modelos vigentes entre series S/Q/Qrevo/
Saros (24 fichas contadas en tienda global, varias son series con
variantes). Base multifunción: no es modelo, es subcapacidad. Húmeda/seca
Dyad/F25 y escoba H60: unidades a media docena. Zeo: unidades (One, X).
Cortacésped: 3 CONTADO en anuncio IFA 2025.

4HEAT / TiEmme (3). Estufa de aire: la rama grande en modelos de terceros
compatibles (decenas-cientos entre fabricantes que montan placa TiEmme);
hydro/ACS: menos; quemador/combi multifuel: nicho. Para la app el número
que importa no es el de estufas: es el de filemaps/placas (2 familias
conocidas en código); cada filemap nuevo puede cubrir muchos modelos.

Ariston NET (8). Por país, decenas de familias conectadas. GALEVO caldera y
aerotermia/híbrida: media docena larga de familias cada una (Alteas, Genus,
Clas, Nimbus…), multiplicadas por potencias. VELIS: 3 modelos CONTADO por
Ariston, por 3 capacidades. VELIS Slp/Nuos/Lydos Hybrid: unidades de
familias. Zonas y tanques: no son modelos, son hijos de planta. Split
(Midea): otra docena de referencias si entra. BSB (Elco/Remocon): depende
del mercado.

### Fuentes (consultadas el 2026-12-30)

- Aqara tienda UE, «49 products»: https://eu.aqara.com/collections/all-products
- Aqara 2.200+ SKU / 50+ categorías / 340+ modelos Apple Home a 2025-12-31
  (tercero citando a Aqara): https://aqaramalaysia.com/en/about/ y
  https://www.cali-light.com/en/news/26866
- Xiaomi MIoT-Spec-V2, URN y tipos (ejemplos oficiales):
  https://home.miot-spec.com/en/spec?type=urn:miot-spec-v2:device:television:0000A010:xiaomi-mih1:1
  Listas de tipos en integraciones públicas:
  https://github.com/merdok/homebridge-miot
  Dispositivos conectados Xiaomi (tercero citando resultados 2025):
  https://ejetselection.com/blog/xiaomi-business-model
- Tuya, 103 categorías estándar contadas en la tabla oficial:
  https://developer.tuya.com/en/docs/iot/standarddescription?id=K9i5ql6waswzq
  Tuya 3.000+ categorías: https://www.tuya.com/about y
  https://www.tuya.com/news-details/Kg426zgw0rqpw
  SKU/categorías 20-F (tercero): https://screwstreet.com/stock/TUYA/about
- Tapo, 91 modelos por familia (distribuidor, revisado 2026-12-23):
  https://www.8matter.com/en/collections/thuong-hieu-tp-link-tapo
  Tapo España, 39 cámaras compatibles con H200:
  https://www.tapo.com/es/tapo-h200-product-list
  Familias Tapo (TP-Link): https://www.tp-link.com/en/exhibition/ifa/product-list/
- SmartThings, 142 categorías contadas:
  https://developer.smartthings.com/docs/devices/device-profiles
  SmartThings, 138 capabilities (blog oficial, 2026-12-01):
  https://blog.smartthings.com/developers/introducing-the-wwst-test-suite-simplifying-development-testing-for-the-smartthings-platform/
- Ring, familias oficiales: https://ring.com/press y
  https://shop.ring.com/products/
  Ring, 71 dispositivos (tercero, 2026-12-18):
  https://smarthomelineup.com/brands/ring
- Roborock, 24 fichas de robot contadas:
  https://global.roborock.com/pages/robot-vacuums
  Roborock Dyad/Zeo (oficial):
  https://newsroom.roborock.com/us/news/roborock-announces-three-new-vacuums-and-expansion-into-new-product-category-at-ifa-berlin-trade-fair-2023
  Cortacésped RockMow/RockNeo, 3 modelos IFA 2025:
  https://www.clubitc.eu/2025/09/05/roborock-is-rocking-life-inside-and-out-at-ifa-2025-with-first-launch-of-rockmow-and-rockneo-lawnmower-series/
- 4HEAT/TiEmme, app y módulo (sin catálogo de modelos):
  http://mwm.ai/es/apps/4heat/1193541312
- Ariston, catálogo-tarifa España 2026 por secciones:
  https://www.isopartner.es/sites/es/files/2026-07/catalogo-tarifa-ariston-2026.pdf
  Ariston Velis, 3 modelos:
  https://www.ariston.com/es-es/the-comfort-way/noticias/nueva-gama-velis-el-rey-de-los-termos-planos
  Ariston termos/calentadores:
  https://www.ariston.com/es-es/productos/termos-y-calentadores

## Huecos del mapeador contra este catálogo (verificado en código, 2026-12-30)

Verificación: `MapeadorFunciones.swift`, `Capacidades.swift`,
`CapacidadesAmpliadas.swift` y mapeadores por marca en
`core/Sources/HouseProviders/` (Tuya vive en `HouseSmartLife/TuyaProveedor.swift`
y Roborock en `HouseCore/RoborockService.swift`, fuera de HouseProviders).
Sin compilar ni cuenta real: es lectura de código.

Hecho estructural: `Capability` tiene 18 casos semánticos (power, brightness,
colorTemperature, color, energy, temperature, humidity, battery, camera,
thermostat, lock, cover, fan, appliance, climateCircuit, cameraControl,
doorViewer, presence) más sensor/sensorHistory/energyHistory y genéricos.
No existe capacidad semántica de: robot aspirador, media/TV/audio,
alarma/sirena/armado, botón/evento, válvula/riego/garaje, escena,
cargador EV/solar/batería de casa, humidificador/purificador como tal,
ni contacto/fuga/humo/gas como alarma. Todo eso, cuando entra, entra como
genericBool/genericNumber/genericEnum/genericText o unknown: se ve y a
veces se puede tocar, pero sin pantalla ni semántica propias.

### Huecos ordenados por impacto

1. **Robot aspirador sin capacidad propia (Tuya `sd`, Xiaomi, Tapo,
   SmartThings, Roborock).** No hay caso `vacuum` en `Capability` ni acción
   de limpieza/base/mapa en `DeviceAction`. En Tuya/Xiaomi/Tapo/SmartThings
   el robot cae a power/genéricos; Roborock va por servicio aparte en
   HouseCore y solo controla `pv=1.0` (A01/B01 se listan, no se controlan;
   Dyad/Zeo/cortacésped/escoba no entran como dispositivos del proveedor).
   Falta: capacidad robot (estado, batería, succión, agua, base, mapa/
   habitaciones) y acciones start/pause/dock/zonas.
2. **Tapo pierde campos si algo ya mapeó.** En `Tapo.swift` el volcado
   genérico de solo lectura solo ocurre si `capabilities.isEmpty`. Un
   dispositivo con `device_on` pero con cerradura, TRV, robot, sirena,
   sensor de contacto/movimiento/fuga, timbre o IR no reconocidos pierde
   esos campos en silencio. Faltan mapeos por campo para lock, cover,
   thermostat/TRV, siren/chime, sensores T100/T110/T300, robot y doorbell,
   y volcado genérico de lo no mapeado siempre, no solo si está vacío.
3. **Xiaomi: solo 10 nombres MIoT semánticos.** `Xiaomi.swift` mapea `on`,
   `brightness`, `color-temperature`, `temperature`, `relative-humidity`/
   `humidity`, `battery-level`/`battery`, `remaining-time`/`left-time`,
   `door-state`/`door-open`, `occupancy`/`presence`/`human-presence`,
   `electric-power`/`power-consumption`. Sin semántica: color, posición de
   cortina, cerradura, consigna/modo de termostato y AC, velocidad de
   ventilador, cámara, robot, TV/altavoz (volumen/entrada), purificador,
   mascotas. Las acciones MIoT entran como genericText escribible: riesgo
   de ofrecer acciones sin confirmar (inicio de cocción/lavado). Sin spec,
   todo el dispositivo es un único `unknown` «sin especificación».
4. **SmartThings: ~35 capabilities nombradas de 138.** El resto cae a
   genérico de solo lectura (sin definición no se inventa comando: correcto
   en seguridad, hueco en cobertura). Concretos sin semántica: robotCleaner,
   valve/garageDoor, alarm/siren, button, illuminance, airQuality (CO2/
   PM/VOC), EV charger/solar/battery, media (audioVolume/audioMute y modos
   AC/ventilador quedan genericNumber/genericEnum), motion/contact/water/
   smoke/CO como genericBool en vez de presencia/alarma. `healthCheck`,
   `refresh`, `configuration`, `ocf`, `execute`, `custom.error` quedan
   `unknown` a propósito.
5. **Tuya: 17 categorías con nombre de 103 estándar (y 3.000+ de
   plataforma).** `TuyaProveedor.swift` nombra cz/kg/pc, dj/dd/fwd/xdd,
   sp/dghsxj/sp_wnq/spxj/ipc, sd, wsdcg, kt/ktkzq/infrared_ac, cl, ms, mcs,
   pir, ywbj, rqbj, sj. El resto entra sin nombre de rama; el control
   depende de que los DP coincidan con el mapeador común (unas 80 claves:
   switch/switch_N, bright/temp/colour, energía, temp_set/mode, humedad,
   batería, cámara básica, lock, percent_control, fan, sensores PM/CO2/VOC,
   appliance, PTZ, presence, doorbell). DP fuera de esa lista (child_lock,
   relay_status, work_mode, fan_speed_enum, consignas de humedad, riego
   ggq, garaje ckmkzq, sirena sgbj, alarma mal, mascotas cwwsq/cwysj,
   cocina bh/kfj/kqzg, medidor zndb/dlq, TV ds) caen a genérico; RAW/fault
   a unknown de solo lectura.
6. **Aqara: 16 traitCode semánticos; seguridad como genericBool.**
   `Aqara.swift` mapea OnOff, CurrentLevel, ColorTemperature,
   Current/TargetTemperature, ThermostatMode, humedad, batería, energía
   (potencia/tensión/corriente/total), LockState, posición de cortina y
   cámara básica. ContactSensorState, Occupancy, MotionDetected, LeakState,
   SmokeDetected, CODetected y Reachable quedan genericBool (no presence/
   alarma). Sin semántica: color, inclinación de persiana, válvula, botón/
   gesto/cubo, AC/ventilación, EV/batería/solar, credenciales de cerradura,
   vídeo. El resto de traits cae a genérico por tipo.
7. **Ring: solo 3 familias de vídeo + chime + intercom.** `Ring.swift`
   reconoce doorbots, authorized_doorbots, stickup_cams, chimes y other;
   sirena, volumen, chime interior y movimiento quedan genéricos. Alarm
   (base/teclado/sensores/armado), Smart Lighting con bridge, Z-Wave de
   terceros, garaje/acceso y ONVIF no tienen mapeo: si la cuenta los lista,
   entran como unknown/genérico sin control. Vídeo en directo pendiente.
8. **Ariston: familia desconocida = solo lectura; split fuera.**
   Familias GALEVO/BSB/VELIS y wheType 1–8 mapeados; `sys` nuevo o wheType
   nuevo cae a `unknownDevice` genérico de solo lectura. Aire acondicionado
   split (Midea) pendiente de protocolo aparte. Solar, tanque/inercia y
   parte de aerotermia/híbrida quedan genéricos dentro de planta.
9. **4HEAT: 5 papeles semánticos; sin filemap, unknown.** Roles `power`,
   `setpoint`, `powerLevel`, `temperature`, `alarm`; presión, ACS/buffer,
   crono, combustible/modo multifuel y demás registros quedan
   genéricos/«sin mapear». Familia distinta de `syevo`/`2ways` o sin
   filemap confirmado: solo lectura. El hueco no es de modelos: es de
   filemaps por placa.
10. **Transversales del mapeador común.** `mode` solo es termostato si hay
    consigna; si no, genérico. `temperature` nunca alimenta el termostato
    (solo temp_current/va_temperature). Canales solo `switch_N` (no
    `switch_led_N` ni relés con otro prefijo). Color solo como texto
    colour_data (sin HSV estructurado). Cámara sin foco/sirena/detecciones
    tipadas fuera de cameraControl. Sin capacidad de escena, IR sin estado,
    botón/evento con historial, ni credenciales: esas ramas del catálogo
    (mandos IR, botones, escenas SmartThings, cerraduras) quedan parciales
    por diseño, no por olvido.

Lo que sí cubre bien el mapeador, para no perderlo de vista: luz completa,
canales, energía con escala, termostato básico, humedad/temperatura,
batería, cerradura básica, cortina por %, ventilador básico, cámara básica
+ PTZ/presets/seguimiento/intercom, electrodoméstico con
programa/fase/restante/puerta/compartimentos, presencia, mirilla, sensores
de medida e históricos de energía/sensor cuando la marca los declara.
