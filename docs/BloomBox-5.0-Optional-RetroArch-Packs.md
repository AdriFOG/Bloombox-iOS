# BloomBox 5.0 — núcleos opcionales de RetroArch

Alcance inicial: ocho sistemas, siete perfiles. Se prepara un core por
IPA invitada; no es un mecanismo para cargar bibliotecas descargadas dentro
de una app ya instalada. La IPA principal de BloomBox no incluye estos cores.

| Sistema | Perfil | Core iOS arm64 |
| --- | --- | --- |
| RPG Maker 2000/2003 | `easyrpg` | EasyRPG |
| Nintendo DS | `nds` | melonDS DS |
| SNES | `snes` | bsnes |
| NES | `nes` | FCEUmm |
| Game Boy Advance | `gba` | mGBA |
| Game Boy y Game Boy Color | `gb-gbc` | Gambatte |
| Nintendo 64 | `n64` | Mupen64Plus-Next |

Los siete figuran como candidatos en el [buildbot iOS arm64 de Libretro](https://buildbot.libretro.com/nightly/apple/ios-arm64/latest/).
El listado de upstream no demuestra firma, compatibilidad o procedencia
de una descarga específica. No se usa la Nightly completa como paquete nuevo.
Se aplica el proceso documentado de [empaquetado y firma de iOS](https://docs.libretro.com/development/retroarch/compilation/ios/).

## Antes de compilar

1. Fijar la revisión de RetroArch, la del core y sus dependencias con
   procedencia y SHA-256 revisados. No tomar una huella recién calculada
   como prueba de origen. Conservar las licencias y el código fuente
   correspondiente de lo que se distribuya. No incluir ROMs, BIOS, partidas
   ni licencias comerciales de terceros.
2. Usar un checkout limpio por perfil. Preparar **solo** el core seleccionado:
   ```sh
   python3 Scripts/retroarch_core_packs.py list
   python3 Scripts/retroarch_core_packs.py stage easyrpg /ruta/easyrpg_libretro.dylib \
     --sha256 "$SHA256_REVISADO" --retroarch /ruta/al/checkout
   ```
   El script trabaja sin red, no abre ni altera una IPA firmada y no cambia
   permisos del dispositivo. Bloquea un digest incorrecto, un destino ocupado
   y un binario que no sea una biblioteca arm64 para iOS de dispositivo.
3. Compilar y firmar normalmente en Xcode. Verificar el IPA final, su identidad,
   su firma, el inventario (solo el core elegido) y su huella. La herramienta
   existente `Tests/emulator-hub/preflight.py` cubre la integridad y la firma
   esperada en Mac; el resultado no sustituye una prueba en iPhone.
4. Validar EasyRPG primero con contenido autorizado: iniciar desde GameBox,
   volver a Inicio, cambiar de app, reanudar y recuperar una partida. Validar
   exportación, reinstalación y restauración de datos antes de prometer que
   pasan automáticamente de la Nightly al paquete nuevo. No usar el mismo
   identificador si eso reemplazaría la Nightly de prueba.
5. Probar DS y N64 por separado, incluida la ruta sin JIT y los mandos. No
   activar JIT por defecto ni asumir que los juegos son compatibles.

**Estado:** perfiles y preparación verificables localmente. No hay IPAs
opcionales listas ni descarga en la app. Se conserva el flujo de RetroArch
Nightly actual hasta que el primer paquete e integración se prueben en iPhone.
