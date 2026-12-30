"""Sustituye a la integración Bluetooth de Home Assistant en el lab de House Control.

Ejecutado como proceso normal en macOS, Home Assistant muere en cuanto toca
Bluetooth (no tiene permiso de Bluetooth), y el lab no tiene dispositivos Bluetooth de todos modos.
"""


async def async_setup(hass, config):
    return True
