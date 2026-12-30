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
