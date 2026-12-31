# Cámaras PTZ: Xiaomi y Tuya

## Xiaomi
- MIoT declara el motor: propiedad `ptz-camera` (bool, solo lectura),
  acción `ptz-calibrate`, `human-tracking`/`motion-tracking`,
  `night-shot` (0/1/2), `motion-detection`. Todo eso entra en el
  supercomponente de cámara, multirregión (cada cámara en su región).
- El movimiento en sí NO es MIoT: va por la sesión de vídeo MISS/P2P
  (CS2/TUTK/MTP), opcode `0x112`, payload `{"operation":N}` con
  1 izquierda, 2 derecha, 3 arriba, 4 abajo; un toque = un paso.
  Verificado por la comunidad en chuangmi.camera.026c02/046a01.
  Sin la sesión P2P integrada, el botón devuelve error explícito.
- Directo: si el modelo declara acción `start-hls-stream`
  (camera-stream-for-google-home/alexa) se pide HLS por la nube de su
  región; el resto es P2P cifrado pendiente.
- Claves de sesión MISS: `miss_get_vendor` con Curve25519 por región.

## Tuya
- `ptz_control` enum 0-7 (8 direcciones con diagonales), `ptz_stop`,
  `ptz_calibration`, `cruise_switch`, `motion_tracking`,
  `zoom_control`/`zoom_stop` si los declara, presets por
  `ptz_preset`/`preset_position`/`cruise_point`.
- Todo por la nube con la cuenta; mismos botones del supercomponente.

Sin cuenta real de Andres ninguna de las dos está verificada en vivo.
