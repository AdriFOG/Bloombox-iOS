# Renovación celular iOS 27 — prototipo aislado

**Estado:** código fuente experimental; requiere compilar el motor original y probar en un iPhone real. No sustituye el firmador estable, no promete que Minimuxer alcance el dispositivo sin Wi-Fi y no modifica el flujo automático. No fusionar ni publicar antes de validar.

## Referencia y créditos

Inspirado en [BariStore 1.6.3](https://github.com/barismd/BariStore/tree/a1d9e609d740f50e8b0fd626e46bac3d2e658b24), copyright 2026 BariStore contributors, licencia MIT. Consultadas las fases online/local descritas en su documentación y el método de renovación. La implementación reutiliza el pipeline de SideStore bajo sus licencias originales; no incluye el motor de emparejamiento, transporte, firma o autenticación de BariStore. Si se reutiliza código MIT, conservar íntegros su aviso y licencia. Añadir crédito visible al graduar la función.

## Alcance de la primera prueba

- Rama `experiment/ios27-cellular-renewal`, desde 5.1. No main ni publicación.
- Una app nativa activa, previamente instalada y firmada por la cuenta enlazada, sin extensiones; no el host, ni una app vencida.
- Emparejamiento autorizado previo, VPN local compatible, iOS 27+, sin Wi-Fi; no cambia cuentas, pairing, certificados ni permisos.
- Preparar perfil en línea con Apple y validar certificado con el flujo existente; solo cuando el perfil es más nuevo se solicita manualmente el modo avión. No se automatizan radios ni atajos.
- Tras confirmación de usuario, exigir conexión local real con el dispositivo emparejado antes de usar el método existente para instalar el perfil. No inventar una conexión, no reintentar si falla ni recurrir a reinstalar.
- Confirmar nueva fecha publicada. En éxito, fallo o cancelación, recordar desactivar modo avión. La app no puede comprobar directamente el interruptor del sistema.
- No habilitar esta opción desde un firmador precompilado: requiere el marcador de compilación `BloomSignCellularPrototype`.

## Compilar cuando se autorice

Workflow manual `.github/workflows/build.yml` en esta rama exacta, sin flags de release. El workflow rápido con firmador reutilizado debe rechazar este cambio porque el motor se recompila; no desactivar su comprobación. El workflow de código fuente conserva el commit original de SideStore, aplica únicamente dos cambios de orquestación al pipeline y comprueba el marcador en la IPA.

## Prueba real

1. En un dispositivo propio iOS 27, instalar/renovar una app de prueba propia sin extensiones por el método normal, con emparejamiento funcional. Guardar fecha inicial.
2. Sin cambiar cuenta ni pairing, probar «Renovar con datos móviles (prueba)» usando datos móviles con Wi-Fi desactivado y VPN compatible.
3. Tras preparar el perfil, activar manualmente modo avión, confirmar y conservar la VPN. Verificar nueva fecha y que la app abre. Volver a conectar datos.
4. Repetir con cancelación, VPN desconectada, caducidad o certificado no válido y modo normal por Wi-Fi. No considerar éxitos los fallos o fechas sin cambios.
5. Solo si se confirma la ruta de dispositivo real, ampliar a extensiones, lotes y plan de renovación automática.
