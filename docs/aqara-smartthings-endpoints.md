# Aqara y SmartThings: endpoints, firma y login con la cuenta

Estudio del 2026-12-30 para que conectar pida como mucho lo que pide la app
oficial de cada marca. Método: documentación oficial y proyectos abiertos
con licencia revisada. No hizo falta bajar APK/IPA ni abrir Ghidra: los
endpoints ya están documentados en abierto, y lo único que un análisis del
binario añadiría es la identidad secreta con la que firma la app oficial,
que no se extrae ni se publica. Sin cuenta real no se afirma login
verificado; las pruebas son con transporte falso.

## Aqara

### Puerta oficial (la que usa House Control)

Base por región, Europa `https://open-ger.aqara.com`; China, EE. UU., Corea,
Rusia y Singapur tienen la suya. Toda petición a la Open API va firmada:

- Cabeceras `Appid`, `Keyid`, `Nonce`, `Time` y `Sign`, más `Accesstoken`
  cuando hay sesión.
- `Sign` = MD5 de las cabeceras ordenadas (`Accesstoken`, `Appid`, `Keyid`,
  `Nonce`, `Time`) con la `appKey` pegada al final, todo en minúsculas.
- Sin identidad registrada (`appId`/`keyId`/`appKey`) el servidor rechaza
  incluso el primer paso: la firma depende de esa identidad, no del usuario.

| Paso | Endpoint | Firma |
| --- | --- | --- |
| Código a la cuenta | `POST /v3.0/open/api`, intent `config.auth.getAuthCode` | Identidad, sin token |
| Código → sesión | intent `config.auth.getToken` | Identidad, sin token |
| Renovar | intent `config.auth.refreshToken` | Identidad, sin token |
| Entrar con usuario y contraseña | `GET /v3.0/open/authorize?client_id=…&response_type=code&redirect_uri=…&state=…` (página oficial de Aqara) | Solo `client_id` |
| Código OAuth → sesión | `POST /v3.0/open/access_token` (`grant_type=authorization_code`) | `client_id` + `client_secret` (= `appKey`) |
| Listado | intent `query.device.info` paginado | Identidad + token |
| Definiciones/traits | `spec.query.specdevice.config`, `spec.query.qlinkmodel.config`, `spec.query.trait` | Identidad + token |
| Control | `spec.write.trait` | Identidad + token |

La vía «entrar con mi cuenta Aqara» ya está implementada sobre esa tabla:
la persona entra con usuario y contraseña en la página oficial de Aqara
(la contraseña no pasa por House Control), vuelve con un `code` y la sesión
resultante alimenta el mismo listado y control por traits. La identidad
entra inyectada (`AqaraAppIdentity`, fuera del repositorio, como Tapo y
Xiaomi): hoy es el proyecto propio de la persona; si hay acuerdo con Aqara
será la de House Control y la pantalla dejará de pedir claves sin tocar el
flujo. La URI de redirección debe ser la registrada en ese proyecto
(`housecontrol://aqara` por defecto).

### Puerta privada de la app oficial

Proyectos abiertos confirman login correo+contraseña contra los dominios
RPC regionales de la app (`rpc-ger.aqara.com` en Europa y equivalentes),
listado y valores, pero firmando con la identidad global incrustada en la
app oficial. Sin esa identidad el servidor responde firma inválida, y el
token privado no sirve en la Open API de traits: habría que reimplementar
listado, estado y control sobre la API privada entera. Esa identidad es un
secreto de Aqara: no va en el repositorio ni se extrae de su binario.

## SmartThings

Base única `https://api.smartthings.com/v1`. No hay login usuario/contraseña
contra la API: la cuenta Samsung entra en la página oficial de autorización
y todo lo demás va con token OAuth.

| Paso | Endpoint | Firma |
| --- | --- | --- |
| Entrar con la cuenta Samsung | `GET /oauth/authorize?client_id=…&response_type=code&redirect_uri=…&scope=…&state=…` | Solo `client_id` |
| Código → sesión | `POST /oauth/token` (`grant_type=authorization_code`) | Basic `clientId:clientSecret` |
| Renovar | `POST /oauth/token` (`grant_type=refresh_token`) | Basic `clientId:clientSecret` |
| Listado | `GET /devices` paginado con `_links` | Bearer |
| Estado | `GET /devices/{id}/status` por componente/capacidad | Bearer |
| Control | `POST /devices/{id}/commands` (responde `ACCEPTED`) | Bearer |
| Escenas | `GET /scenes`, `POST /scenes/{id}/execute` | Bearer |

La identidad entra inyectada (`SmartThingsAppIdentity`, fuera del
repositorio): hoy es la aplicación de acceso propia de la persona; con
acuerdo con Samsung sería la de House Control y conectar sería solo entrar
con la cuenta Samsung, que es lo que ya hace el flujo actual una vez hay
identidad. La puerta privada de las apps Samsung (flujos tipo
`sasdk://` capturando la redirección) pide más que la oficial y depende de
la identidad de cliente de Samsung: descartada. Los tokens personales
caducan a las 24 horas desde finales de 2024, así que tampoco sirven como
vía estable. Aviso vigente: plan de API de pago desde diciembre de 2026 y
disponibilidad por país por reverificar.

## Qué haría falta para cero claves visibles

Acuerdo de socio con Aqara y Samsung con identidad propia de House Control
inyectada en tiempo de compilación fuera del repositorio. El código ya está
preparado para eso en ambas marcas; mientras tanto, la identidad es del
proyecto de cada persona y se guarda en el llavero, dicho claro en pantalla.
