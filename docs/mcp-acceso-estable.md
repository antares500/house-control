# MCP desde la IA del móvil: acceso estable

Pedido de Andres (2027-01-02): los usuarios usan el MCP con la IA de
su móvil; el prompt de conexión, configuración y acceso debe ser más
estable, mantenerse más tiempo y que el usuario decida cuándo se
recicla.

## Qué hay hoy (verificado contra el código)

- MCP existe: `POST /<token>/mcp` (Streamable HTTP, respuestas JSON),
  guía en `GET /<token>/`, herramientas en `/<token>/api/tools` y
  OpenAPI en `/<token>/openapi.json` (`AgentGateway`).
- El token se genera nuevo al crear la pasarela y al arrancar
  (`AgentGateway.makeToken()`), así que cada inicio cambia el enlace
  y rompe el conector ya configurado en la IA del móvil. La propia
  guía lo admite: «cada inicio crea uno nuevo».
- En iPhone el acceso se apaga solo por defecto a la hora
  (`agent.autoStop`, defecto «1h»); en Mac la dirección pública del
  túnel también cambia en cada inicio.

## Diseño fijado

1. **Token persistente**: se crea una vez, se guarda en el llavero
   (nunca en el repo ni en claro en ajustes) y se reutiliza en cada
   arranque. El enlace y la dirección MCP no cambian entre inicios.
2. **Reciclado solo del usuario**: botón «Reciclar acceso» en la
   pantalla Acceso IA, con confirmación que avisa de que habrá que
   pegar la nueva dirección en la IA del móvil. Sin caducidad
   silenciosa ni rotación automática; la parada automática queda
   como opción del usuario, con defecto «nunca».
3. **Prompt/guía versionados y reciclados solo por el usuario**: la
   guía y las instrucciones MCP llevan versión
   (`house-control-mcp/1`) y solo cambian de forma compatible hacia
   atrás dentro de la versión. Aclaración de Andres: se reciclan el
   prompt y el acceso, y ambos solo cuando el usuario lo decida;
   nada de reciclado automático de ninguno de los dos. Una versión
   nueva del prompt se ofrece en la pantalla y no sustituye a la
   que el usuario ya pegó en su IA hasta que él la recicle.
4. **Compatibilidad**: las rutas actuales (`/<token>/mcp`,
   `/api/tools`, `/openapi.json`) se mantienen; lo nuevo se añade,
   no se renombra.
5. Sin pedir al usuario más que la app oficial: encender, copiar la
   dirección una vez en su IA y reciclar solo cuando él quiera.

## Implementación pendiente (siguiente versión útil completa)

- Guardar/cargar el token en el almacén seguro al crear la pasarela
  (iOS y Mac), en vez de generarlo en cada arranque.
- Botón de reciclado con confirmación y aviso de reconfigurar.
- Defecto de parada automática a «nunca» en iPhone.
- Versión en la guía y en la respuesta de inicialización MCP.
- Dirección pública estable en Mac cuando haya túnel con nombre;
  mientras sea efímera, decirlo en pantalla sin fingir estabilidad.

## Aclaración de Andres: la IA no encuentra la red

«La IA no encuentra la red y no se conecta a la app, entiendo que
porque no permite conexiones entrantes en la app» (2027-01-02).

Diagnóstico: hoy el MCP de iOS escucha en la red local
(`LoopbackHTTPServer` + dirección Wi-Fi) y exige que la IA esté en la
misma red y que la app siga en primer plano; en segundo plano iOS
suspende la app y no acepta entrantes de forma fiable, así que la IA
del móvil no descubre ni alcanza el servidor. En Mac sí hay túnel
saliente (Cloudflare), pero con dirección efímera por inicio.

Solución fijada, vía principal saliente:

1. **Conexión saliente desde la app** hacia un relay/túnel estable:
   la app marca hacia fuera y mantiene el canal; la IA del móvil se
   conecta a la dirección estable del relay, sin entrantes al
   teléfono y sin depender de la Wi-Fi ni del primer plano para
   descubrirla. La red local queda como alternativa secundaria.
2. **Prompt y acceso estables y de larga duración**: la dirección
   MCP y el prompt de conexión/configuración no cambian entre
   inicios; el usuario decide cuándo reciclar prompt y acceso, nada
   automático (ver arriba).
3. **Estado visible en la app**: conectado, esperando o reciclado
   por el usuario, con la dirección vigente y desde cuándo; si el
   canal saliente cae, se reconecta solo sin cambiar la dirección
   ni el prompt.
4. Sin secretos en chat ni repo y sin pedir al usuario más que la
   app oficial: encender el acceso y pegar la dirección una vez en
   su IA.
