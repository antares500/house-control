# House Control — Matriz de paridad de características por familia entre marcas

> Fecha de recopilación: 2026-12-30. Método: documentación oficial e integraciones abiertas con licencia revisada; sin APK/IPA porque lo abierto bastó para la matriz.
> Marcas: Aqara, Tuya/Smart Life, Tapo (TP-Link), Xiaomi Mi Home/Xiaomi Home, Ring, Samsung SmartThings, 4HEAT (TiEmme), Ariston NET y Roborock.
> Familias: cámara, mirilla/timbre, altavoz, enchufe/regleta, luz, interruptor, aspirador, cerradura, persiana, clima, caldera, electrodoméstico, sensor, TV, ventilador y concentrador.

## Método, alcance y cómo leerla

- **Método pedido:** documentación oficial, ayuda/fichas de apps oficiales, Home Assistant e integraciones abiertas con licencia revisada. **Sin APK/IPA en esta tarea** («lo abierto primero»), sin secretos, sin cuentas reales.
- Una marca puede exponer una función **solo en algunos modelos, regiones, firmwares o planes de suscripción**. Por eso la matriz no afirma «toda la marca lo tiene»: afirma que consta en la oferta/documentación oficial localizada.
- **Leyenda**
  - `●` = consta en app/cuenta/nube oficial en al menos una gama representativa.
  - `◐` = consta parcial: depende de modelo, suscripción, concentrador, tercero compatible o función reducida.
  - `no consta` = no se encontró evidencia suficiente en las fuentes abiertas revisadas; **no equivale a «no existe»**.
  - `n/a` = la familia no forma parte de la oferta principal localizada de esa marca; si aparece vía terceros compatibles se marca `◐` y se explica.
- **Tuya/Smart Life y SmartThings son plataformas**: muchas funciones dependen del fabricante del dispositivo que usa la plataforma. En Tuya, «consta» significa que la categoría/DP típico existe en el ecosistema, no que todo producto Tuya lo exponga. En SmartThings igual con «Works with SmartThings»/Matter.
- **4HEAT y Ariston NET son verticales de calefacción**: casi todo lo demás es `n/a`. **Roborock es vertical de limpieza** (y lavadora-secadora en su app). **Ring es vertical de seguridad/puerta**.
- Las URLs son las devueltas por la búsqueda y copiadas literalmente; se agrupan al final de cada familia y en la bibliografía. Cuando una afirmación procede de Home Assistant se indica como vía abierta, no como función nativa de la app oficial.

## Licencias abiertas revisadas

| Proyecto | Licencia citada | Uso en esta matriz | Fuente |
|---|---|---|---|
| Home Assistant Core e integraciones del core | **Apache License 2.0** | Referencia de qué entidades expone cada marca vía integración abierta; no prueba paridad de la app oficial | https://contributors.home-assistant.io/start/licensing/ · https://github.com/home-assistant/core |
| Documentación de Home Assistant | **CC BY-NC-SA 4.0** | Solo lectura/cita; no reutilizar texto comercialmente sin revisar | https://contributors.home-assistant.io/start/licensing/ |
| hass-xiaomi-miot | Apache-2.0 según índice abierto revisado | Indicio de cobertura Xiaomi amplia vía MIoT-spec | https://opensourcedex.com/tags/home-assistant |
| tuya-local / LocalTuya | MIT según índice abierto revisado | Indicio de control local Tuya en enchufes/luces/clima/persianas | https://opensourcedex.com/tags/home-assistant |
| XiaomiGateway3 | MIT según índice abierto revisado | Indicio de control local de pasarelas Xiaomi/Aqara | https://opensourcedex.com/tags/home-assistant |
| python-miio | **GPL-3.0** según índice abierto revisado | Ojo copyleft si se reutiliza código; aquí solo se cita como evidencia | https://opensourcedex.com/tags/home-assistant |

> Regla práctica: Apache-2.0/MIT permiten reutilizar con avisos; GPL-3.0 obliga a revisar copyleft antes de copiar código. Esta matriz no copia código de ninguno.

## Resumen ejecutivo: huecos frente a un perfil unificado

Un perfil unificado razonable pediría, por familia, estado en vivo, control básico, programación, historial/energía cuando aplique, avisos, y —en cámara/timbre— vídeo en directo, intercomunicador, grabaciones y eventos. Los huecos principales son:

1. **Vídeo es el hueco mayor.** Solo Tapo documenta claramente RTSP/ONVIF local en cámaras con cable; Aqara documenta RTSP en algún modelo y Matter/HomeKit en otros. En Tuya, Xiaomi, Ring y SmartThings el formato nativo expuesto al usuario es, en fuentes abiertas, **no consta** (HLS/WebRTC/P2P/MPEG-TS no se publican como contrato para terceros). Ring/SmartThings dependen de nube; sin suscripción Ring no hay historial. El intercomunicador bidireccional consta en casi todas las cámaras, pero su transporte no consta.
2. **Grabación desigual:** SD+cloud en Aqara/Tapo/Tuya (según modelo), cloud con prueba/plan en Xiaomi/Ring, 24 h cloud en la SmartThings Cam clásica, y modelos sin grabación útil si no hay tarjeta/plan. Un perfil unificado debe modelar `sin grabación / SD / cloud / NAS-NVR` como capacidad, no asumirla.
3. **PTZ no es universal:** consta en Aqara/Tuya/Tapo/Xiaomi con rangos distintos; Ring/SmartThings clásicos son fijos. Presets, límites exactos, seguimiento y «volver a posición» constan de forma irregular: **no consta** un contrato común de presets en la mayoría.
4. **Energía en enchufe/luz:** Tapo y Aqara la documentan bien; en Tuya/Xiaomi depende de modelo; Ring/4HEAT/Ariston/Roborock no son la vía. Temporizador/cuenta atrás consta en Tapo y plataformas, pero la semántica (cuenta atrás, auto-off, horario, amanecer/atardecer) varía.
5. **Luz:** brillo/color/temperatura/escenas constan en Aqara/Tuya/Tapo/Xiaomi/SmartThings; **música/reactivo al sonido** solo consta de forma dispersa y suele ser de terceros: marcar `no consta` salvo evidencia por modelo.
6. **Aspirador:** Roborock y Xiaomi son los más completos (mapa, habitaciones, zonas, succión, fregado, base). Tuya/SmartThings exponen robot aspirador como categoría, pero mapa/habitaciones/base constan mucho menos. Aqara/Tapo/Ring/4HEAT/Ariston: `n/a` o `no consta`.
7. **Cerradura:** huella/PIN/tarjeta/auto-bloqueo constan en Aqara/Xiaomi/Tuya; en SmartThings vía cerraduras compatibles; Tapo/Ring/Roborock/4HEAT/Ariston `n/a` en oferta principal. Códigos temporales y registro de accesos dependen de concentrador/plan.
8. **Clima/caldera no son intercambiables:** Ariston NET y 4HEAT dan consigna, modos, programación, ACS/consumo o estado de combustión, pero no el modelo genérico de aire acondicionado (frío/calor/ventilación/oscilación). Tuya/Xiaomi/SmartThings cubren clima genérico; Aqara/Tapo lo hacen vía controlador IR/termostato compatible según gama.
9. **Altavoz/TV:** SmartThings y Xiaomi tienen oferta real; Tuya lo trata como categoría/IR; Aqara/Tapo/Ring solo tienen chime/altavoz de cámara o concentrador, no altavoz musical con multiroom. Multiroom consta en SmartThings (Group/Stereo Play en gamas concretas) y **no consta** como paridad general en el resto.
10. **Concentrador:** Aqara, Tapo, Xiaomi, SmartThings y Tuya tienen concentrador/pasarela con alcances distintos (Zigbee/Thread/Matter/Sub-1G/Bluetooth). Ring tiene base de alarma/chime, no concentrador generalista. 4HEAT tiene módulo Wi-Fi de caldera, no concentrador domótico.

---

## 1. Cámara

**Características nativas típicas y variantes:** directo; intercomunicador sin audio / solo escuchar / bidireccional (pulsar para hablar o dúplex); grabación sin grabación / microSD / cloud / NAS-NVR, continua o por eventos; PTZ sin PTZ / pan / tilt / zoom digital u óptico, límites en grados, presets, seguimiento, patrulla; nocturno sin / IR auto / IR on / IR off / color con foco / starlight; detecciones movimiento/persona/mascota/vehículo/paquete/cara/sonido/llanto/zonas; sirena; luz/foco; privacidad (apagar lente/micrófono); formato de vídeo HLS/WebRTC/P2P/MPEG-TS/RTSP/ONVIF.

| Característica | Aqara | Tuya/Smart Life | Tapo | Xiaomi | Ring | SmartThings | 4HEAT | Ariston NET | Roborock |
|---|---|---|---|---|---|---|---|---|---|
| Directo en app | ● | ● | ● | ● | ● | ● | n/a | n/a | ◐ vista remota en robots con cámara |
| Intercom bidireccional | ● | ● | ● | ● | ● | ● | n/a | n/a | no consta |
| Solo escuchar / mute micrófono | ◐ | ◐ | ◐ | ◐ | ◐ | no consta | n/a | n/a | no consta |
| Grabación microSD | ● | ● | ● | ◐ según modelo | no consta | no consta | n/a | n/a | n/a |
| Grabación cloud | ● plan/HomeGuardian | ● suscripción | ● Tapo Care | ◐ prueba/plan según modelo | ● Ring Protect | ● 24 h en Cam clásica | n/a | n/a | n/a |
| Sin grabación si no hay SD/plan | ◐ | ◐ | ◐ | ● | ● sin Protect no hay historial | ◐ | n/a | n/a | n/a |
| NAS/NVR | ● NAS en gamas | no consta | ● RTSP/ONVIF a NAS/NVR | no consta | no consta | no consta | n/a | n/a | n/a |
| PTZ pan/tilt | ● p. ej. 360° | ● p. ej. 350°/110° | ● p. ej. 360°/113° | ● p. ej. 360°/101° | no consta | no consta | n/a | n/a | n/a |
| Zoom óptico/dual lente | ● dual lente en G350 | no consta | ● dual lente en gamas | no consta | no consta | no consta | n/a | n/a | n/a |
| Presets PTZ configurables | no consta | no consta | ◐ posiciones según modelo | no consta | n/a | n/a | n/a | n/a | n/a |
| Seguimiento automático | ● persona/mascota | ● humano | ● | ● humano/mascota | no consta | no consta | n/a | n/a | n/a |
| Nocturno IR auto | ● | ● | ● auto-switch | ● 940 nm | ● | ● | n/a | n/a | n/a |
| Nocturno color/foco | ● spotlight en G100 | ◐ según modelo | ● starlight/focos | ● color en exteriores | ● color en gamas | no consta | n/a | n/a | n/a |
| Forzar nocturno on/off | no consta | no consta | ◐ según modelo | no consta | no consta | no consta | n/a | n/a | n/a |
| Detección persona | ● | ● | ● | ● | ● plan | ● persona/mascota/vehículo | n/a | n/a | ◐ obstáculos/mascota en robot |
| Mascota/vehículo/paquete/cara | ● cara/mascota; paquete en cloud | ◐ | ● persona/mascota/vehículo | ● mascota | ● paquete/persona con plan | ◐ | n/a | n/a | ◐ |
| Sonido/llanto | ● sonidos | no consta | ● llanto en gamas | ● llanto/ruido | no consta | no consta | n/a | n/a | n/a |
| Zonas de actividad | ◐ | ● área/sensibilidad | ◐ | no consta | ● zonas | ● zonas | n/a | n/a | n/a |
| Sirena | no consta | ● en gamas | ● alarma sonora | no consta | ● 105–110 dB en gamas | no consta | n/a | n/a | n/a |
| Luz/foco controlable | ● en G100 | ◐ | ● focos | no consta | ● floodlight/spotlight | no consta | n/a | n/a | n/a |
| Formato RTSP/ONVIF | ● RTSP en G100 | ◐ ONVIF en algún OEM | ● RTSP+ONVIF Profile S con cable | no consta | no consta | no consta | n/a | n/a | no consta |
| Formato HLS/WebRTC/P2P/MPEG-TS público | no consta | no consta | no consta | no consta | no consta | no consta | n/a | n/a | no consta |
| Matter/HomeKit vídeo | ● Matter/HomeKit Secure Video en gamas | no consta | ◐ según modelo | ◐ Alexa/Google | no consta | ◐ ecosistema | n/a | n/a | n/a |

**Notas:** Tapo limita RTSP/ONVIF sobre todo a cámaras con cable, exige cuenta de cámara local y ONVIF Profile S no incluye intercom bidireccional. Ring vía Home Assistant expone `live_view`, `last_recording` con Protect, eventos, sirena, luz y volúmenes; eso es vía abierta, no contrato nativo Ring. En Aqara, G350 presume Matter/doble lente/PTZ y G100 RTSP; no extrapolar a toda Aqara.

Fuentes: https://www.aqara.com/en/product/camera-hub-g350 · https://eu.aqara.com/en-eu/products/aqara-camera-g100 · https://solution.tuya.com/cms/solution/2715b8b7ebbd43c69d13 · https://www.tp-link.com/sg/home-networking/cloud-camera/tapo-c202/ · https://tapo.com/za/faqs/how-to-view-tapo-camera-on-pc-nas-or-nvr-using-rtsponvif · https://tapo.com/za/faqs/tapo-camera-onvif-and-rtsp-common-questions-answered · https://www.mi.com/uk/product/xiaomi-smart-camera-c401/ · https://ring.com/products/floodlight-cam-wired-plus-2-pack/white?utm_source=bing&utm_medium=search-cpc&utm_campaign=evergreen-na-2024&utm_content=general-shopping-na-general-na&utm_term=brandexact&msclkid=a2c53d0c0a0a13be31d05b94d57e257a · https://news.samsung.com/us/smartthings-cam-smart-camera-wifi-smart-plug-bulb/ · https://rc.home-assistant.io/integrations/ring

## 2. Mirilla / timbre

**Variantes:** pulsador y evento de llamada; vídeo directo e intercom; mirilla con pantalla interior; detección de permanencia/movimiento; grabación SD/cloud/sin grabación; chime interior; respuestas rápidas; apertura de cerradura asociada; batería/cableado; nocturno.

| Característica | Aqara | Tuya/Smart Life | Tapo | Xiaomi | Ring | SmartThings | 4HEAT | Ariston NET | Roborock |
|---|---|---|---|---|---|---|---|---|---|
| Timbre con vídeo e intercom | ● Doorbell G4/G410 | ◐ categoría/OEM | ● D230 y gamas | ◐ doorbell según región | ● | ◐ vía compatibles/Ring | n/a | n/a | n/a |
| Mirilla con pantalla interior | no consta | ◐ OEM | no consta | ◐ en cerraduras con mirilla | no consta | no consta | n/a | n/a | n/a |
| Evento de pulsación | ● | ◐ | ● | ◐ | ● | ◐ | n/a | n/a | n/a |
| Detección persona/permanencia | ● cara en gamas | ◐ | ● | ◐ | ● con plan | ◐ | n/a | n/a | n/a |
| Grabación SD/local | ● local en gamas hub | ◐ | ◐ hub/SD según modelo | no consta | no consta | no consta | n/a | n/a | n/a |
| Grabación cloud | ● | ◐ | ● Tapo Care | ◐ | ● Protect | ◐ | n/a | n/a | n/a |
| Chime interior | ◐ hub como chime | no consta | ● hub con chime en gamas | no consta | ● Chime | ◐ | n/a | n/a | n/a |
| Respuestas rápidas pregrabadas | no consta | no consta | no consta | no consta | ● Quick Replies | no consta | n/a | n/a | n/a |
| Abrir cerradura desde timbre | ◐ automatización con cerradura Aqara | ◐ | no consta | ◐ | no consta | ◐ rutinas | n/a | n/a | n/a |
| RTSP en timbre | no consta | no consta | ◐ solo modelos cableados concretos | no consta | no consta | no consta | n/a | n/a | n/a |

Fuentes: https://eu.aqara.com/en-eu/blogs/news/what-are-smart-home-controllers · https://ring.com/au/en/products/video-doorbell-v2-spotlight-cam-plus-qrbp-bundle · https://tapo.com/za/faqs/tapo-camera-onvif-and-rtsp-common-questions-answered · https://developer.tuya.com/en/docs/iot-device-dev/Matter_Product_Feature_List?id=Kd2wjfpuhgmrw · https://rc.home-assistant.io/integrations/ring

## 3. Altavoz

**Variantes:** volumen, mute, play/pausa, pista/fuente, asistente de voz, multiroom/grupo/estéreo, anuncios/TTS, entrada Bluetooth/AUX, ecualizador. Distinguir altavoz musical de chime/altavoz de cámara/concentrador.

| Característica | Aqara | Tuya/Smart Life | Tapo | Xiaomi | Ring | SmartThings | 4HEAT | Ariston NET | Roborock |
|---|---|---|---|---|---|---|---|---|---|
| Altavoz musical propio | no consta | ◐ categoría Speaker/IR | no consta | ● Smart Speaker | no consta | ● soundbar/Music Frame/Studio | n/a | n/a | n/a |
| Volumen/mute | ◐ hub/chime | ◐ | ◐ cámara/hub | ● | ◐ chime/timbre | ● | n/a | n/a | ◐ tonos del robot |
| Play/pausa/fuente | no consta | ◐ IR/categoría | no consta | ● | no consta | ● fuente en gamas | n/a | n/a | n/a |
| Multiroom/grupo/estéreo | no consta | no consta | no consta | no consta | no consta | ● Group/Stereo Play en Music Studio | n/a | n/a | n/a |
| Asistente de voz | ◐ vía Siri/Alexa/Google | ◐ | ◐ vía Alexa/Google | ● según región | ◐ vía Alexa/Echo | ● Bixby/Alexa/Google según gama | n/a | ◐ Alexa/Google para caldera | ◐ vía asistentes |
| Anuncios/TTS propios | no consta | no consta | no consta | no consta | ◐ anuncios en Echo | no consta | n/a | n/a | no consta |

Fuentes: https://www.samsung.com/au/support/smartthings/ · https://developer.tuya.com/en/docs/iot-device-dev/Matter_Product_Feature_List?id=Kd2wjfpuhgmrw · https://developer.tuya.com/en/docs/iot-device-dev/production-solution-description?id=Kb97srif6kpi2

## 4. Enchufe / regleta

**Variantes:** on/off por toma, energía instantánea/acumulada/coste, temporizador, cuenta atrás, auto-off, horario, modo ausente, estado tras corte de luz, protección sobrecarga, USB.

| Característica | Aqara | Tuya/Smart Life | Tapo | Xiaomi | Ring | SmartThings | 4HEAT | Ariston NET | Roborock |
|---|---|---|---|---|---|---|---|---|---|
| On/off remoto | ● | ● | ● | ● | n/a | ● | n/a | n/a | n/a |
| Regleta multitoma independiente | no consta | ● power strip categoría | ◐ regletas Tapo según región | ◐ | n/a | ◐ compatibles | n/a | n/a | n/a |
| Energía W/kWh | ● | ◐ según modelo | ● P110 | ◐ según modelo | n/a | ◐ según enchufe/energía | n/a | n/a | n/a |
| Coste estimado | no consta | no consta | ● tarifa en app | no consta | n/a | ◐ panel energía | n/a | n/a | n/a |
| Horario | ● | ● | ● | ● | n/a | ● rutinas | n/a | n/a | n/a |
| Cuenta atrás / temporizador | no consta | ● típico plataforma | ● countdown/auto-off | ◐ | n/a | ◐ rutinas | n/a | n/a | n/a |
| Modo ausente/aleatorio | no consta | ◐ | ● Away Mode | ◐ | n/a | ◐ rutinas | n/a | n/a | n/a |
| Estado tras corte | no consta | ◐ | no consta | no consta | n/a | no consta | n/a | n/a | n/a |
| Protección sobrecarga | no consta | ◐ | ● en P110 | no consta | n/a | no consta | n/a | n/a | n/a |

Fuentes: https://eu.aqara.com/en-eu/blogs/news/what-are-smart-home-controllers · https://test.tapo.com/za/product/smart-plug/tapo-p110/ · https://developer.tuya.com/en/docs/iot/Home-assistant-tuya-intergration?id=Kb0eqjig0utdd · https://news.samsung.com/us/smartthings-cam-smart-camera-wifi-smart-plug-bulb/

## 5. Luz

**Variantes:** on/off, brillo, temperatura de color, RGB, escenas/efectos, música/reactivo, horario/amanecer-atardecer, modo ausente, energía, estado tras corte, agrupación.

| Característica | Aqara | Tuya/Smart Life | Tapo | Xiaomi | Ring | SmartThings | 4HEAT | Ariston NET | Roborock |
|---|---|---|---|---|---|---|---|---|---|
| On/off y brillo | ● | ● | ● | ● | ◐ luz de cámara | ● | n/a | n/a | n/a |
| Temperatura de color | ● en gamas | ● | ● 2500–6500 K en gamas | ● | n/a | ● | n/a | n/a | n/a |
| Color RGB | ◐ según gama | ● | ● millones de colores | ● | n/a | ◐ según bombilla | n/a | n/a | n/a |
| Escenas/efectos | ● automatizaciones | ● | ● escenas | ● | no consta | ● rutinas/escenas | n/a | n/a | n/a |
| Música/reactivo al sonido | no consta | ◐ según producto | no consta | no consta | n/a | no consta | n/a | n/a | n/a |
| Horario/amanecer-atardecer | ● | ● | ● | ● | ◐ horario luz cámara | ● | n/a | n/a | n/a |
| Energía de la luz | no consta | ◐ | ● en gamas | no consta | n/a | ◐ | n/a | n/a | n/a |
| Tira LED/ambiente | ◐ | ● strip/ambient categorías | ● | ● | n/a | ◐ compatibles | n/a | n/a | n/a |

Fuentes: https://test.tapo.com/za/product/smart-plug/tapo-p110/ · https://tplink.com.az/en/product/tapo-l535e/ · https://developer.tuya.com/en/docs/iot/Home-assistant-tuya-intergration?id=Kb0eqjig0utdd · https://news.samsung.com/us/smartthings-cam-smart-camera-wifi-smart-plug-bulb/

## 6. Interruptor

**Variantes:** pared con/sin neutro, inalámbrico/botón, relé, dimmer, escenas por pulsación corta/larga/doble, estado, energía, horario/cuenta atrás, desacoplar relé.

| Característica | Aqara | Tuya/Smart Life | Tapo | Xiaomi | Ring | SmartThings | 4HEAT | Ariston NET | Roborock |
|---|---|---|---|---|---|---|---|---|---|
| Interruptor de pared | ● | ● | ● S210 y gamas | ● | n/a | ◐ compatibles | n/a | n/a | n/a |
| Sin neutro | ◐ según modelo/región | ◐ | ● en S210 citado | ◐ | n/a | ◐ | n/a | n/a | n/a |
| Botón inalámbrico/escena | ● Mini Switch | ● | ● botón S200B vía hub | ● | n/a | ◐ compatibles | n/a | n/a | n/a |
| Dimmer | ◐ | ● dimmer categorías | ◐ según gama | ◐ | n/a | ◐ compatibles | n/a | n/a | n/a |
| Pulsación corta/larga/doble | ● típico Aqara | ◐ | ◐ | ◐ | n/a | ◐ | n/a | n/a | n/a |
| Relé/módulo empotrable | ● en gamas | ● | no consta | ◐ | n/a | ◐ compatibles | n/a | n/a | n/a |
| Energía en interruptor | no consta | ◐ | no consta | no consta | n/a | no consta | n/a | n/a | n/a |
| Cuenta atrás/horario | ● automatizaciones | ● | ● plug/switch según FAQ Tapo | ● | n/a | ● rutinas | n/a | n/a | n/a |

Fuentes: https://eu.aqara.com/en-eu/blogs/news/what-are-smart-home-controllers · https://test.tapo.com/za/product/smart-plug/tapo-p110/ · https://developer.tuya.com/en/docs/iot/Home-assistant-tuya-intergration?id=Kb0eqjig0utdd

## 7. Aspirador

**Variantes:** iniciar/pausar/volver a base, mapa 2D/3D y multipiso, habitaciones, zonas/no-go/paredes virtuales, succión, fregado/caudal, rutinas/programación, base vaciado/lavado/secado/rellenado, consumibles, cámara/vista remota, historial.

| Característica | Aqara | Tuya/Smart Life | Tapo | Xiaomi | Ring | SmartThings | 4HEAT | Ariston NET | Roborock |
|---|---|---|---|---|---|---|---|---|---|
| Robot aspirador propio/plataforma | n/a | ● categoría robot vacuum | ◐ Tapo robot según región, no consta en fuentes revisadas | ● | n/a | ● Samsung/compatibles | n/a | n/a | ● |
| Mapa y trayectoria | n/a | no consta | no consta | ● | n/a | ◐ | n/a | n/a | ● mapa y ruta en tiempo real |
| Habitaciones/zonas/puntual | n/a | no consta | no consta | ● | n/a | ◐ | n/a | n/a | ● habitación/zona/programada/puntual |
| No-go/paredes virtuales | n/a | no consta | no consta | ● | n/a | no consta | n/a | n/a | ● |
| Succión ajustable | n/a | ◐ | no consta | ● | n/a | ◐ | n/a | n/a | ● potencia de succión |
| Fregado/caudal de agua | n/a | ◐ | no consta | ● según modelo | n/a | ◐ | n/a | n/a | ● caudal/frecuencia/ruta |
| Base vaciado/lavado/secado | n/a | no consta | no consta | ◐ según modelo | n/a | ◐ | n/a | n/a | ● dock multifunción en gamas |
| Programación/rutinas | n/a | ● típico | no consta | ● | n/a | ● rutinas | n/a | n/a | ● rutinas un toque |
| Vista remota/cámara | n/a | no consta | no consta | ◐ según modelo | n/a | no consta | n/a | n/a | ◐ modelos concretos |
| Consumibles/mantenimiento | n/a | no consta | no consta | ● | n/a | ◐ | n/a | n/a | ◐ |

Fuentes: https://play.google.com/store/apps/details?id=com.roborock.smart&pli=1 · https://apps.apple.com/us/app/roborock/id1462875428 · https://ca.roborock.com/pages/roborock-qrevo-s · https://developer.tuya.com/en/docs/iot/Home-assistant-tuya-intergration?id=Kb0eqjig0utdd

## 8. Cerradura

**Variantes:** huella, PIN, tarjeta/NFC, llave mecánica, app/Bluetooth, reconocimiento facial/vena, códigos temporales/periódicos, auto-bloqueo, registro de accesos, alertas manipulación, modo paso/no molestar, batería.

| Característica | Aqara | Tuya/Smart Life | Tapo | Xiaomi | Ring | SmartThings | 4HEAT | Ariston NET | Roborock |
|---|---|---|---|---|---|---|---|---|---|
| Cerradura propia/plataforma | ● U100/U200 | ● categoría lock | n/a | ● | n/a | ◐ compatibles Yale/Schlage etc. | n/a | n/a | n/a |
| Huella | ● | ● en gamas | n/a | ● | n/a | ◐ según cerradura | n/a | n/a | n/a |
| PIN | ● | ● | n/a | ● | n/a | ◐ | n/a | n/a | n/a |
| Tarjeta/NFC/Home Key | ● card/Apple Home Key en gamas | ◐ | n/a | ● NFC en gamas | n/a | ◐ | n/a | n/a | n/a |
| Códigos temporales | ● temporales/periódicos en U200 | ◐ | n/a | ● temporal | n/a | ◐ | n/a | n/a | n/a |
| Auto-bloqueo | ● | ◐ | n/a | ● al cerrar | n/a | ◐ | n/a | n/a | n/a |
| Registro/alertas | ● activity log | ◐ | n/a | ● avisos con gateway | n/a | ◐ | n/a | n/a | n/a |
| Facial/vena/mirilla integrada | no consta | ◐ OEM | n/a | ◐ gamas China concretas | n/a | no consta | n/a | n/a | n/a |
| Apertura remota en app | ◐ Bluetooth/Thread/hub | ◐ | n/a | ◐ Bluetooth/HomeKit/gateway | n/a | ◐ | n/a | n/a | n/a |

Fuentes: https://eu.aqara.com/en-eu/blogs/news/what-are-smart-home-controllers · https://www.mi.com/global/product/xiaomi-automatic-smart-door-lock/ · https://developer.tuya.com/en/docs/iot-device-dev/Matter_Product_Feature_List?id=Kd2wjfpuhgmrw

## 9. Persiana

**Variantes:** abrir/cerrar/parar, posición %, inclinación de lamas, calibración/límites, horario/amanecer, sensor de luz, agrupación, batería/solar, motor de cortina frente a persiana enrollable.

| Característica | Aqara | Tuya/Smart Life | Tapo | Xiaomi | Ring | SmartThings | 4HEAT | Ariston NET | Roborock |
|---|---|---|---|---|---|---|---|---|---|
| Motor cortina/persiana | ● Curtain Motor/Driver E1 | ● curtain motor/switch/robot | no consta | ◐ según región | n/a | ◐ compatibles/Matter window covering | n/a | n/a | n/a |
| Abrir/cerrar/parar | ● | ● | no consta | ◐ | n/a | ◐ | n/a | n/a | n/a |
| Posición % | ● típico | ● típico plataforma | no consta | ◐ | n/a | ◐ | n/a | n/a | n/a |
| Inclinación lamas | no consta | ◐ según producto | no consta | no consta | n/a | ◐ | n/a | n/a | n/a |
| Horario/amanecer | ● | ● | no consta | ◐ | n/a | ● rutinas | n/a | n/a | n/a |
| Sensor de luz integrado | ● Driver E1 citado | ◐ | no consta | no consta | n/a | ◐ sensor externo | n/a | n/a | n/a |
| Calibración/límites en app | no consta | ◐ | no consta | no consta | n/a | no consta | n/a | n/a | n/a |

Fuentes: https://eu.aqara.com/en-eu/blogs/news/what-are-smart-home-controllers · https://developer.tuya.com/en/docs/iot/Home-assistant-tuya-intergration?id=Kb0eqjig0utdd · https://developer.tuya.com/en/docs/iot-device-dev/Matter_Product_Feature_List?id=Kd2wjfpuhgmrw

## 10. Clima

**Variantes:** aire acondicionado, termostato, calefacción, purificador/humidificador/deshumidificador; consigna, temperatura/humedad actual, modos frío/calor/auto/ventilación/des humidificación, velocidad ventilador, oscilación, eco/sueño, programación, geofencing, energía.

| Característica | Aqara | Tuya/Smart Life | Tapo | Xiaomi | Ring | SmartThings | 4HEAT | Ariston NET | Roborock |
|---|---|---|---|---|---|---|---|---|---|
| Termostato | ● en gamas | ● thermostat | ◐ sensor/termostato según región | ◐ | n/a | ● compatibles/Samsung | ◐ termostato de caldera/estufa | ● termostato inteligente | n/a |
| Aire acondicionado nativo | ◐ controlador AC | ● categoría AC | ◐ controlador IR según gama | ● AC Mijia según región | n/a | ● Samsung AC | n/a | ● AC Ariston en NET | n/a |
| Consigna y actual | ● | ● | ◐ | ● | n/a | ● | ● temperatura real/consigna | ● | n/a |
| Modos frío/calor/auto/ventilar | ◐ vía controlador | ● según producto | ◐ IR | ● | n/a | ● | ◐ solo calor/combustión | ◐ calefacción/AC según producto | n/a |
| Velocidad/oscilación AC | no consta | ◐ | ◐ IR | ● | n/a | ● | n/a | no consta | n/a |
| Programación | ● automatizaciones | ● | ◐ | ● | n/a | ● rutinas | ● Chrono diario/semanal/fin de semana | ● programación inteligente | n/a |
| Geofencing/presencia | ◐ automatizaciones | ◐ | no consta | ◐ | ◐ modos hogar/ausente de cámara | ● rutinas presencia | no consta | ● geofencing calefacción | n/a |
| Purificador/humidificador | no consta | ● categorías | no consta | ● | n/a | ◐ Samsung/compatibles | n/a | n/a | n/a |
| Energía/consumo clima | no consta | ◐ | no consta | ◐ | n/a | ● panel energía Samsung | no consta | ● informes kWh/€ | n/a |

Fuentes: https://www.ariston.com/es-es/smart-home/ariston-net · http://www.tiemmeelettronica.com/en/shop/ · https://developer.tuya.com/en/docs/iot/Home-assistant-tuya-intergration?id=Kb0eqjig0utdd · https://www.samsung.com/au/support/smartthings/

## 11. Caldera

**Variantes:** encendido/apagado o encendido de combustión, consigna calefacción, ACS, modos verano/invierno/eco/boost, programación, presión, temperaturas de humos/impulsión/retorno, potencia, estado/bloqueo/errores, consumo, asistencia remota, pellet/nivel.

| Característica | Aqara | Tuya/Smart Life | Tapo | Xiaomi | Ring | SmartThings | 4HEAT | Ariston NET | Roborock |
|---|---|---|---|---|---|---|---|---|---|
| Caldera/estufa propia | n/a | ◐ water heater/heating categorías | n/a | ◐ calentador según región | n/a | ◐ termostato compatible, no caldera Samsung | ● biomasa/pellet TiEmme | ● caldera/calentador Ariston | n/a |
| Encender/apagar remoto | n/a | ◐ | n/a | ◐ | n/a | ◐ | ● ignición/extinción | ● on/off | n/a |
| Consigna calefacción | n/a | ◐ | n/a | ◐ | n/a | ◐ termostato | ● | ● | n/a |
| ACS / agua caliente | n/a | ◐ water heater | n/a | ◐ | n/a | no consta | ◐ según generador | ● ACS y termo | n/a |
| Modos verano/invierno/eco/boost | n/a | no consta | n/a | no consta | n/a | no consta | ◐ modos de combustión | ● modos; Boost en termo citado | n/a |
| Programación | n/a | ● típico | n/a | ◐ | n/a | ● rutinas | ● Chrono | ● inteligente/semanal según producto | n/a |
| Estado/bloqueo/errores | n/a | no consta | n/a | no consta | n/a | no consta | ● estado on/off/bloqueo | ● notificaciones de error | n/a |
| Temperaturas técnicas humos/caldera | n/a | no consta | n/a | no consta | n/a | no consta | ● humos/caldera según manuales | no consta | n/a |
| Potencia de combustión | n/a | no consta | n/a | no consta | n/a | no consta | ◐ según manual/modelo | no consta | n/a |
| Consumo/informes | n/a | ◐ | n/a | no consta | n/a | ◐ energía | no consta consumo pellet en app | ● consumo e informes | n/a |
| Asistencia/diagnóstico remoto | n/a | no consta | n/a | no consta | n/a | no consta | ◐ soporte fabricante según gama | ● Active Care/servicio técnico | n/a |
| Desbloqueo remoto | n/a | no consta | n/a | no consta | n/a | no consta | ● desbloquear generador citado | no consta | n/a |

**Hueco clave:** un perfil «caldera» unificado no puede ser solo termostato: 4HEAT expone combustión/estado técnico y Ariston ACS/consumo/asistencia. Presión del circuito en app: **no consta** en fuentes abiertas revisadas para ambas.

Fuentes: http://www.tiemmeelettronica.com/en/shop/ · https://thermasis.com/wp-content/uploads/2023/08/Cortina_S_X_manual_Ver.05.pdf · https://www.ariston.com/es-es/smart-home/ariston-net · https://www.ariston.com/es-es/faqs/esto-es-lo-que-puedes-hacer-con-ariston-net

## 12. Electrodoméstico

**Variantes:** lavadora/secadora, lavavajillas, horno, nevera, microondas, cafetera/hervidor, termo; programa/ciclo, inicio/pausa, tiempo restante, avisos fin/error, temperatura, consumo, consumibles, control remoto seguro (bloqueo infantil/puerta).

| Característica | Aqara | Tuya/Smart Life | Tapo | Xiaomi | Ring | SmartThings | 4HEAT | Ariston NET | Roborock |
|---|---|---|---|---|---|---|---|---|---|
| Electrodoméstico mayor propio | n/a | ◐ categorías refrigerador/lavandería en Matter | n/a | ● nevera/lavadora según región | n/a | ● Samsung nevera/lavadora/horno etc. | n/a | ◐ termo/calentador | ◐ lavadora-secadora en app |
| Programa/ciclo y arranque remoto | n/a | ◐ | n/a | ● | n/a | ● crear ciclo lavadora e iniciar | n/a | ◐ programación termo | ● >20 programas lavado/secado citados |
| Estado/tiempo restante | n/a | ◐ | n/a | ● | n/a | ● | n/a | ◐ | ● progreso lavado |
| Avisos fin/error | n/a | ◐ | n/a | ● | n/a | ● | n/a | ● errores termo/caldera | ◐ |
| Consumo energía | n/a | ◐ | n/a | ◐ | n/a | ● panel energía | n/a | ● | no consta |
| Nevera temperatura/puerta | n/a | ◐ | n/a | ● según región | n/a | ● Family Hub/gamas | n/a | n/a | n/a |
| Pequeño electrodoméstico | ◐ vía enchufe | ● hervidor etc. categorías | ◐ vía enchufe | ● | n/a | ◐ vía enchufe/rutinas | n/a | n/a | ◐ aspirador húmedo/seco |

Fuentes: https://www.samsung.com/au/support/smartthings/ · https://play.google.com/store/apps/details?id=com.roborock.smart&pli=1 · https://developer.tuya.com/en/docs/iot-device-dev/Matter_Product_Feature_List?id=Kd2wjfpuhgmrw · https://www.ariston.com/es-es/smart-home/ariston-net

## 13. Sensor

**Variantes:** movimiento/presencia, contacto puerta/ventana, temperatura/humedad, luz, agua/fuga, humo/CO/gas, vibración, calidad aire, batería, historial/gráficas, sensibilidad, avisos y automatizaciones.

| Característica | Aqara | Tuya/Smart Life | Tapo | Xiaomi | Ring | SmartThings | 4HEAT | Ariston NET | Roborock |
|---|---|---|---|---|---|---|---|---|---|
| Movimiento/presencia | ● | ● PIR/ocupación | ● T100 vía hub | ● | ● en cámara/alarma | ● | n/a | n/a | ◐ sensores del robot |
| Contacto puerta/ventana | ● | ● | ● T110 vía hub | ● | ● alarma | ● multipropósito | n/a | n/a | n/a |
| Temperatura/humedad | ● | ● | ● T310/T315 vía hub | ● | no consta | ● | ◐ temperaturas caldera | ◐ sonda exterior según sistema | n/a |
| Luz/ambient | ● en gamas | ● | ◐ | ● | ◐ | ◐ | n/a | n/a | n/a |
| Agua/fuga | ● | ● | ● T300 | ● | ◐ alarma | ● fuga | n/a | n/a | n/a |
| Humo/CO/gas | ● humo/gas en catálogo | ● humo/CO categorías | no consta | ◐ según región | ● alarma humo/CO en gamas | ◐ compatibles | n/a | n/a | n/a |
| Vibración/orientación | ● vibración | ◐ | no consta | ◐ | no consta | ● multipropósito vibración/orientación | n/a | n/a | n/a |
| Calidad aire | ◐ | ● ambiental | no consta | ● purificador/sensor | n/a | ◐ | n/a | n/a | n/a |
| Batería e historial | ● | ● | ● | ● | ● batería | ● | n/a | n/a | ◐ batería robot |
| Sensibilidad configurable | ◐ | ● en cámara/sensor según producto | ◐ | ◐ | ● zonas/sensibilidad movimiento | ◐ | n/a | n/a | n/a |

Fuentes: https://eu.aqara.com/en-eu/blogs/news/what-are-smart-home-controllers · https://www.tp-link.com/ph/blog/2517/ · https://developer.tuya.com/en/docs/iot/Home-assistant-tuya-intergration?id=Kb0eqjig0utdd · https://news.samsung.com/us/smartthings-cam-smart-camera-wifi-smart-plug-bulb/

## 14. TV

**Variantes:** encendido, volumen/mute, canal, fuente/HDMI, apps, navegación mando, teclado/voz, imagen/sonido, temporizador apagado, Wake-on-LAN, concentrador domótico integrado.

| Característica | Aqara | Tuya/Smart Life | Tapo | Xiaomi | Ring | SmartThings | 4HEAT | Ariston NET | Roborock |
|---|---|---|---|---|---|---|---|---|---|
| TV propia/control nativo | n/a | ◐ categoría TV/IR | ◐ controlador IR según gama | ● Xiaomi TV | ◐ ver en Echo/Fire TV, no TV propia | ● Samsung TV | n/a | n/a | n/a |
| Encendido/apagado | n/a | ◐ IR | ◐ IR | ● | n/a | ● encender desde app en gamas | n/a | n/a | n/a |
| Volumen/mute/canal | n/a | ◐ IR | ◐ IR | ● | n/a | ● volumen/canal | n/a | n/a | n/a |
| Fuente/HDMI y apps | n/a | no consta | no consta | ● | n/a | ● cambiar fuentes | n/a | n/a | n/a |
| Mando navegación completo | n/a | ◐ mando virtual IR | ◐ | ● | n/a | ● mando móvil | n/a | n/a | n/a |
| TV como concentrador | n/a | no consta | n/a | ◐ enlace hogar según gama | n/a | ● hub en TV/gamas Samsung | n/a | n/a | n/a |
| Wake-on-LAN documentado | no consta | no consta | no consta | no consta | n/a | no consta | n/a | n/a | n/a |

Fuentes: https://www.samsung.com/au/support/smartthings/ · https://www.samsung.com/au/support/tv-audio-video/control-your-tv-using-the-smartthings-app/?srsltid=AY6E961dKBDm7pzOlYz_cY-Mt_mvYZLeJHBcttuCJXnICfVLddCpa9ri · https://developer.tuya.com/en/docs/iot-device-dev/production-solution-description?id=Kb97srif6kpi2

## 15. Ventilador

**Variantes:** on/off, velocidad (niveles o %), modo natural/sueño, oscilación horizontal/vertical y ángulo, temporizador, ionizador/luz, batería, bloqueo infantil.

| Característica | Aqara | Tuya/Smart Life | Tapo | Xiaomi | Ring | SmartThings | 4HEAT | Ariston NET | Roborock |
|---|---|---|---|---|---|---|---|---|---|
| Ventilador propio/plataforma | n/a | ● fan/fan switch | ◐ vía enchufe/IR | ● Smart Standing Fan | n/a | ◐ compatibles/legacy IR | ◐ ventilación de estufa, no ventilador domótico | n/a | n/a |
| Velocidad ajustable | n/a | ● | ◐ | ● 100 niveles en gamas | n/a | ◐ subir/bajar legacy | no consta | n/a | n/a |
| Modo natural/sueño | n/a | ◐ | no consta | ● natural/estándar/sueño según modelo | n/a | no consta | n/a | n/a | n/a |
| Oscilación y ángulo | n/a | ◐ | no consta | ● 30–140° según modelo | n/a | no consta | n/a | n/a | n/a |
| Temporizador/programación | n/a | ● | ◐ enchufe | ● hasta 7×24 h citado | n/a | ● rutinas | ◐ Chrono estufa | n/a | n/a |
| Bloqueo infantil | n/a | no consta | no consta | ● en gamas | n/a | no consta | no consta | n/a | n/a |

Fuentes: https://www.mi.com/global/product/mi-smart-standing-fan-pro/ · https://www.mi.com/za/product/xiaomi-smart-standing-fan-2-pro/ · https://developer.tuya.com/en/docs/iot/Home-assistant-tuya-intergration?id=Kb0eqjig0utdd · https://www.samsung.com/za/support/tv-audio-video/how-to-use-smartthings-on-your-tv/

## 16. Concentrador

**Variantes:** protocolos Zigbee/Thread/Matter/Bluetooth/Sub-1G/Z-Wave, automatizaciones locales, puente a HomeKit/Alexa/Google/SmartThings, chime/altavoz, almacenamiento local de cámaras, IR, número de dispositivos, funcionamiento sin internet.

| Característica | Aqara | Tuya/Smart Life | Tapo | Xiaomi | Ring | SmartThings | 4HEAT | Ariston NET | Roborock |
|---|---|---|---|---|---|---|---|---|---|
| Concentrador/pasarela propia | ● Hub M3/cámara-hub | ● gateway/panel categorías | ● H100/H200 | ● gateway multimodo | ◐ base alarma/chime | ● hub/TV/nevera como hub en gamas | ◐ módulo Wi-Fi caldera | ◐ termostato/módulo NET | ◐ base del robot, no concentrador |
| Zigbee | ● | ● | no consta Sub-1G propio | ● | no consta | ● | n/a | n/a | n/a |
| Thread/Matter | ● Matter/Thread en M3 | ● Matter tipos citados | ◐ Matter en dispositivos, hub no consta | ◐ según gama | no consta | ● Matter | n/a | n/a | n/a |
| Bluetooth gateway | ◐ | ● | ◐ setup Bluetooth | ● | no consta | ◐ | n/a | n/a | n/a |
| Z-Wave | no consta | no consta | no consta | no consta | ◐ alarma según región, no consta en fuentes revisadas | ◐ hub según región | n/a | n/a | n/a |
| Automatizaciones locales sin Wi-Fi | ● citado en M3 | ◐ depende gateway | ◐ control local LAN citado en enchufe | ◐ | no consta | ◐ rutinas locales según hub | no consta | no consta | n/a |
| Puente a ecosistemas | ● HomeKit/Alexa/Google/SmartThings/HA en gamas | ◐ Alexa/Google | ◐ Alexa/Google | ◐ Alexa/Google/HomeKit selecto | ◐ Alexa | ● Alexa/Google/Bixby | no consta | ◐ Alexa/Google | ◐ Alexa/Google en robots |
| Almacenamiento cámaras en hub | ◐ cámara-hub/SD/NAS | no consta | ● H200 cámaras compatibles | no consta | no consta | no consta | n/a | n/a | n/a |
| Chime/altavoz del hub | ● en gamas | ◐ panel | ● H200 chime | ◐ gateway con altavoz según gama | ● Chime | ◐ TV/altavoz | n/a | n/a | n/a |
| IR integrado | ◐ controlador AC/IR según gama | ● IR categorías | ◐ H110 citado por terceros, no consta oficial revisado | ◐ altavoz IR según gama | n/a | ◐ legacy IR en TV | n/a | n/a | n/a |
| Límite dispositivos documentado | no consta | no consta | ● 64 sensores/botones + 4 cámaras en H200 citado | no consta | no consta | no consta | n/a | n/a | n/a |

Fuentes: https://eu.aqara.com/en-eu/blogs/news/what-are-smart-home-controllers · https://www.tp-link.com/ph/blog/2517/ · https://developer.tuya.com/en/docs/iot-device-dev/Matter_Product_Feature_List?id=Kd2wjfpuhgmrw · https://www.samsung.com/za/support/tv-audio-video/how-to-use-smartthings-on-your-tv/

---

## Perfil unificado sugerido y huecos por marca

| Marca | Fortalezas para paridad | Huecos principales frente a perfil unificado |
|---|---|---|
| Aqara | Cámara/PTZ, cerradura, persiana, sensores, concentrador Matter/Zigbee, enchufe con energía | Altavoz musical/TV/ventilador/aspirador/electrodoméstico `n/a`; presets PTZ y formato vídeo general `no consta`; sirena cámara `no consta` |
| Tuya/Smart Life | Amplitud de categorías: luz, enchufe, interruptor, persiana, clima, ventilador, sensor, cámara, cerradura | Paridad depende del OEM; mapa aspirador, presets, formato vídeo, multiroom y energía no garantizados; «consta categoría» ≠ «consta en tu dispositivo» |
| Tapo | Cámara RTSP/ONVIF, enchufe energía/cuenta atrás, luz color, sensores vía hub, timbre | Cerradura/persiana/altavoz/TV `n/a` o `no consta`; RTSP no en batería y sin intercom por ONVIF; aspirador `no consta` en fuentes revisadas |
| Xiaomi | Cámara PTZ, cerradura, ventilador, TV, clima, aspirador, sensores, altavoz | Formato vídeo/RTSP `no consta`; grabación cloud/SD varía; oferta muy regional (China vs global); multiroom `no consta` |
| Ring | Timbre/cámara, zonas, sirena/luz, respuestas rápidas, eventos | Sin SD/RTSP/PTZ local que conste; historial tras Protect; resto de familias `n/a`; dependencia cloud |
| SmartThings | TV, electrodoméstico, altavoz/multiroom en gamas, clima, rutinas, concentrador, compatibles | Cámara propia clásica limitada; muchas funciones son de terceros compatibles; cerradura/persiana/sensor dependen de marca compatible |
| 4HEAT | Caldera/estufa biomasa: ignición, consigna, Chrono, estado/bloqueo, temperaturas técnicas | Todo lo demás `n/a`; consumo pellet/presión `no consta`; sin ecosistema domótico general |
| Ariston NET | Caldera/termo/AC: consigna, ACS, programación, geofencing, consumo, errores/asistencia | Todo lo demás `n/a`; temperaturas técnicas/presión `no consta`; no es clima genérico completo |
| Roborock | Aspirador completo: mapa, habitaciones, zonas, succión, fregado, base, rutinas; lavadora-secadora en app | Resto `n/a`; intercom/cámara solo vista remota en modelos; no es plataforma domótica general |

## Qué debería modelar House Control como capacidad, no como supuesto

- Cámara: `intercom: ninguno|escuchar|bidireccional`, `grabación: ninguna|sd|cloud|nas`, `ptz: ejes+límites+presets?`, `nocturno: ninguno|ir-auto|ir-on|ir-off|color-foco`, `detecciones[]`, `sirena`, `luz`, `transporte: rtsp|onvif|matter|homekit|cloud-no-consta|hls|webrtc|p2p|mpeg-ts` con valor explícito `no consta` cuando la fuente no lo publique.
- Enchufe/luz/interruptor: energía instantánea/acumulada, cuenta atrás frente a horario frente a auto-off, estado tras corte.
- Aspirador: mapa/habitaciones/no-go/succión/fregado/base como capacidades separadas; Tuya/SmartThings no deben heredar la ficha Roborock.
- Cerradura: métodos de apertura, códigos temporales, auto-bloqueo y registro por separado; apertura remota no implica huella/PIN gestionables desde la nube.
- Caldera/clima: separar `termostato`, `aire acondicionado`, `caldera gas`, `estufa pellet` y `termo ACS`; consigna común, resto específico.
- Altavoz/TV: volumen/mute no implica reproducción ni multiroom; IR no implica estado real (sin feedback).
- Concentrador: protocolos y automatización local como capacidad; un chime/base de alarma/módulo de caldera no es concentrador generalista.

## Bibliografía de fuentes usadas

- Aqara: https://www.aqara.com/en/product/camera-hub-g350 · https://eu.aqara.com/products/camera-hub-g350 · https://eu.aqara.com/en-eu/products/aqara-camera-g100 · https://eu.aqara.com/en-eu/blogs/news/what-are-smart-home-controllers
- Tuya: https://solution.tuya.com/cms/solution/2715b8b7ebbd43c69d13 · https://developer.tuya.com/en/docs/iot-device-dev/Matter_Product_Feature_List?id=Kd2wjfpuhgmrw · https://developer.tuya.com/en/docs/iot/Home-assistant-tuya-intergration?id=Kb0eqjig0utdd · https://developer.tuya.com/en/docs/iot-device-dev/production-solution-description?id=Kb97srif6kpi2
- Tapo: https://www.tp-link.com/sg/home-networking/cloud-camera/tapo-c202/ · https://ca.store.tapo.com/products/tapo-c200 · https://test.tapo.com/za/product/smart-plug/tapo-p110/ · https://tapo.com/za/faqs/how-to-view-tapo-camera-on-pc-nas-or-nvr-using-rtsponvif · https://tapo.com/za/faqs/tapo-camera-onvif-and-rtsp-common-questions-answered · https://www.tp-link.com/ph/blog/2517/
- Xiaomi: https://www.mi.com/uk/product/xiaomi-smart-camera-c401/ · https://www.mi.com/global/product/mi-camera-2k-magnetic-mount/ · https://www.mi.com/global/product/xiaomi-automatic-smart-door-lock/ · https://www.mi.com/global/product/mi-smart-standing-fan-pro/ · https://www.mi.com/za/product/xiaomi-smart-standing-fan-2-pro/
- Ring: https://ring.com/au/en/products/video-doorbell-v2-spotlight-cam-plus-qrbp-bundle · https://rc.home-assistant.io/integrations/ring
- SmartThings: https://news.samsung.com/us/smartthings-cam-smart-camera-wifi-smart-plug-bulb/ · https://www.samsung.com/au/support/smartthings/ · https://www.samsung.com/za/support/tv-audio-video/how-to-use-smartthings-on-your-tv/
- 4HEAT: http://www.tiemmeelettronica.com/en/shop/ · https://thermasis.com/wp-content/uploads/2023/08/Cortina_S_X_manual_Ver.05.pdf
- Ariston NET: https://www.ariston.com/es-es/smart-home/ariston-net · https://www.ariston.com/es-es/faqs/esto-es-lo-que-puedes-hacer-con-ariston-net
- Roborock: https://play.google.com/store/apps/details?id=com.roborock.smart&pli=1 · https://apps.apple.com/us/app/roborock/id1462875428 · https://ca.roborock.com/pages/roborock-qrevo-s
- Abierto/licencias: https://contributors.home-assistant.io/start/licensing/ · https://github.com/home-assistant/core · https://opensourcedex.com/tags/home-assistant

## Limitaciones

- No se usaron cuentas reales ni APK/IPA; por tanto, funciones que solo se ven tras iniciar sesión quedan como `no consta` si la documentación pública no las prueba.
- La oferta cambia por región y modelo. Antes de implementar una familia conviene fijar 2–3 modelos concretos por marca y repetir la comprobación contra su ficha/manual.
- Home Assistant prueba exposición vía integración abierta, no paridad nativa ni permiso del fabricante para reutilizar su nube.
