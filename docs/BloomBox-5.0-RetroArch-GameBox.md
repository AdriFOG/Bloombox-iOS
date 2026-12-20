# BloomBox 5.0 · Diagnóstico de RetroArch en GameBox

Base: `5f2e64f467469b7f186a49e3fa9a92c0ef21bd94`, rama existente `feature/bloombox-5.0`.

## Qué prueba esta versión

Adri confirmó que la Nightly de RetroArch abre como invitada en su iPhone y que una partida reaparece al reabrir el motor. Esta versión **no confirma todavía el callback en ese iPhone**. GameBox añade **Diagnóstico de RetroArch** en su menú y ajustes. Solo admite una invitada visible y desbloqueada con ID `com.libretro.RetroArchiOS11` y el esquema `retroarch`. Si hay ambigüedad entre instalaciones elegibles, no abre ninguna. No instala RetroArch, descarga paquetes, solicita credenciales, modifica JIT, copia juegos, guarda el reporte ni toca partidas. Abrir RetroArch manualmente usa el mismo perfil/contenedor que el arranque normal.

La recepción pasa primero por la navegación de BloomBox, que sólo reenvía una respuesta con sesión vigente del perfil activo. La lista vuelve a comprobar también el contenedor y la instalación. La consulta requiere pulsar **Consultar biblioteca de este perfil**. Se usa una sesión de 60 s ligada al perfil, contenedor, copia instalada y esquema receptor. Si se cambia de perfil o se vuelve desde GameBox a Inicio, se cancela. La respuesta válida pide **Ver diagnóstico** antes de revelar nombres y no inicia ningún juego. El protocolo no autentica al remitente ni devuelve un nonce; el estado de la solicitud no es prueba de autoría. Si la build no responde, al regresar al diagnóstico verás el tiempo límite y podrás abrir el motor manualmente. Una respuesta vacía no demuestra que no existan juegos.

## Contrato y límite del arranque

- En [ui_cocoatouch.m](https://github.com/libretro/RetroArch/blob/085f445006df450f6e941209b8ef436613673707/ui/drivers/ui_cocoatouch.m#L1487-L1547), `retroarch://library?scheme=<host>` responde `<host>://retroarch?games=<base64url JSON>`, compilado tras `HAVE_RETROARCH_PLAYLIST_MANAGER`.
- En [RetroArchPlaylistManager.m](https://github.com/libretro/RetroArch/blob/085f445006df450f6e941209b8ef436613673707/ui/drivers/cocoa/RetroArchPlaylistManager.m#L121-L274), la respuesta es un array con `titleId` (basename), `titleName`, `filename`, `gameId` (playlist:índice), `developer` y `version` vacíos, y `system`/`coreName` cuando existen. No contiene rutas, `corePath`, ni indicador de lista completa. La enumeración tiene un límite por playlist y puede omitir playlists que no cargan. No se verificó que el binario Nightly probado por Adri corresponda exactamente a ese commit.
- En [cocoa_common.m](https://github.com/libretro/RetroArch/blob/085f445006df450f6e941209b8ef436613673707/ui/drivers/cocoa/cocoa_common.m#L2400-L2448), `retroarch://game/<filename>` usa la primera coincidencia global y, sin datos suficientes, intenta autodetectar contenido. El identificador `gameId` no es un parámetro de ese resolver ni es estable al editar una playlist. Dos juegos pueden compartir `RPG_RT.ldb`, y un ZIP también puede presentar un basename interno repetido. Un único resultado observado tampoco prueba unicidad al arrancar.

Esta pantalla muestra colisiones conservadoras contando todos los resultados recibidos, incluso de otro núcleo, y etiqueta candidatos a EasyRPG por núcleo o por `RPG_RT.ldb`. No genera enlaces para lanzar juegos. Una ruta futura robusta sería un identificador opaco estable resuelto por RetroArch sin fallback: que la respuesta lo incluya y que el arranque revalide el juego y núcleo inequívocos. Si no se modifica upstream, habría que demostrar un flujo de documento elegido explícitamente por el usuario dentro del contenedor administrado, resolver a la ruta canónica de ese mismo archivo sin seguir escapes y verificar un núcleo EasyRPG fijo firmado junto a ese paquete. El comando `topshelf` de upstream con rutas no garantiza por sí solo que lo anterior se cumpla, y aquí no se usa.

## Verificación

- Ejecutar `swiftc LiveContainerSwiftUI/Views/BloomBox/BloomBoxRetroArchLibrary.swift Tests/emulator-hub/retroarch-library/main.swift -o /tmp/bb-retroarch-tests && /tmp/bb-retroarch-tests`.
- Con la IPA de pruebas, no desinstalar RetroArch ni borrar su contenedor. Entrar a GameBox → menú → Diagnóstico de RetroArch y consultar. Si hay respuesta, tocar **Ver diagnóstico**. Con dos juegos legales en playlists diferentes que usen `RPG_RT.ldb`, ambos deben aparecer marcados como repetidos, sin botón de lanzamiento. Si la respuesta no llega, volver antes del plazo para ver **Esperando** o esperar 60 s para ver el aviso. **Abrir RetroArch** debe permitir elegir el juego en el motor con la partida anterior intacta.
- Probar un cambio de perfil o cancelar antes de que llegue una respuesta: la consulta anterior no debe aceptarse. Cobertura local de forma de URL/payload, scopes y colisiones; el mantenedor probó la entrega y la interfaz en iPhone.

## Seguimiento en iPhone

La Nightly 1.20261216.1609 (Git `91eeb2e8f`) recibió la consulta y registró que preparó el regreso. El usuario volvió manualmente a BloomBox y GameBox seguía esperando. [El código de esa compilación](https://github.com/libretro/RetroArch/blob/91eeb2e8f/ui/drivers/ui_cocoatouch.m#L1388-L1430) registra ese mensaje antes de llamar a iOS; no verifica que la llamada llegue al host.

El host ahora reconoce la respuesta directa y el formato existente `open-url` de una sola capa para su propio esquema. No ejecuta el enlace envuelto: solo admite respuestas de la biblioteca, conserva la comprobación de perfil/contenedor y caducidad, y pasa ambas formas por el mismo decodificador. La consola registra únicamente etapa y transporte, sin URL, nombres ni rutas. Una respuesta vacía válida también muestra **Respuesta recibida**. Si el host no recibe ningún enlace, este cambio no puede recuperar la biblioteca: hay que validar el retorno en iPhone.

### Biblioteca local multicore

GameBox y los launchers que ya muestran fichas locales ahora indexan también
archivos descomprimidos dentro de `ROMs` (sin depender del nombre de la carpeta):

| Sistema | Archivo detectado | Core integrado en RetroArch |
| --- | --- | --- |
| RPG Maker 2000/2003 | `RPG_RT.ldb` junto a `RPG_RT.lmt` | EasyRPG |
| Nintendo DS | `.nds` | melonDS DS |
| Super Nintendo | `.sfc`, `.smc` | bsnes |
| NES | `.nes` | FCEUmm |
| Game Boy Advance | `.gba` | mGBA |
| Game Boy / Game Boy Color | `.gb`, `.gbc` | Gambatte |
| Nintendo 64 | `.n64`, `.v64`, `.z64` | Mupen64Plus-Next |

Se requiere una sola instalación invitada elegible de RetroArch iOS y acceso
de lectura y escritura en ContainerGuard. No se filtra por número de versión;
la Nightly del 16 de diciembre sigue siendo la referencia probada. Si falta
el core, se muestra un error sin descargar ni cambiar de core automáticamente. Se
reutiliza el contenedor existente y no se migran partidas ni se activa JIT.
Las pruebas locales validan el índice y el destino de arranque, no que los
cores arranquen ni el rendimiento en un iPhone real.
