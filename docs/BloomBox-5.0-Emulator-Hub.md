# Emulator Hub: validación modular de EasyRPG

Fecha: 2026-12-16. Base inspeccionada: `feature/bloombox-5.0`,
`c1387c1f0c0e39eeda723610e53f4845df261e22`.

## BloomBox 5.0 en iPhone

El mantenedor confirmó las pruebas de EasyRPG mediante RetroArch en un iPhone 14 Pro con iOS 27.0, incluida la apertura desde GameBox e Inicio. La investigación original sobre un motor independiente se conserva a continuación.

## Investigación inicial del 16 de diciembre

**No hay todavía un motor EasyRPG nativo descargable validado dentro de BloomBox.**
No se añadió catálogo, botón de instalación ficticio, juego comercial ni código
al launcher. No se modificó LiveContainer, JIT, firma, main o workflows.
No se lanzó Actions y no se generó IPA. El bloqueo no demuestra que iOS impida
la arquitectura; demuestra que falta un paquete/contrato nativo verificado.

Se completaron:
- Auditoría de los puntos de entrada públicos de instalación/ejecución y sus
  requisitos para un módulo opcional.
- Preflight offline para un futuro paquete firmado, con 12 pruebas sintéticas.
- Smoke **real, pero web en Chrome Linux**, del TestGame oficial: portada
  EasyRPG 0.8.1.1 → menú Start → mapa con personajes. Enter respondió.
  URL: https://easyrpg.org/play/ (enlazada por la guía oficial).

La prueba web inicial no cubrió estos puntos: iPhone, UIKit/WKWebView, IPA independiente, arranque desde
GameBox/Inicio, reanudación, audio táctil, firma del motor ni partidas tras
quitar/reinstalar el motor. Ninguna prueba sintética sustituye esos resultados.

## Procedencia investigada

[Descargas oficiales](https://easyrpg.org/player/downloads/) publican iOS como
plataforma del core libretro, no una IPA independiente. La
[release 0.8.1.1](https://github.com/EasyRPG/Player/releases/tag/0.8.1.1)
consultada devuelve `assets: []`.
El [equipo describe el estado iOS](https://community.easyrpg.org/t/update-on-ios-app/1700):
el player básico funciona, pero su interfaz táctil/ajustes no están terminados;
RetroArch aporta su propia interfaz. Esto no prueba incompatibilidad con BloomBox.
No se usaron IPAs de mirrors ni extracción de ejecutables App Store.

Fuente nativa candidata fijada:
`EasyRPG/Player@78328fa29f465315291e161130e6682f69410370` (tag 0.8.1.1).
El objeto tag es `409a0bff37f0049f93286ee2019d851301eb7506`; GitHub indica
`verification.verified=false`, `reason=unsigned`. La procedencia GitHub/HTTPS
no es una firma de distribución ni prueba que un binario sea inocuo.
[El CMake de esa revisión](https://github.com/EasyRPG/Player/blob/78328fa29f465315291e161130e6682f69410370/CMakeLists.txt)
soporta libretro y `BUILD_SHARED_LIBS`; un frontend independiente puede enlazar
un core estático. Requiere fijar también liblcf/dependencias, frontend, toolchain
y licencias. No basta cambiar una URL ni declarar un esquema inexistente.
EasyRPG interpreta RPG Maker 2000/2003: no equivale a soporte universal XP/VX/MV/MZ.
No se identificó necesidad de JIT en esta prueba; no se debe activar por defecto.

## Lo que ya permite BloomBox (lectura, sin alterar el núcleo)

En `LiveContainerSwiftUI/Views/AppList/LCAppListView.swift`:
- `installFromUrl(urlStr:expectedSHA256:)` acepta digest esperado y conserva el
  flujo de instalación existente; no demuestra por sí solo quién produjo el IPA.
- `installIpaFile` extrae a staging temporal propio, identifica el `.app`,
  maneja duplicados/reemplazo y usa la preparación/firma ya existente.
- **Hallazgo para el futuro gate:** el flujo puede continuar y establecer
  `installationActuallySucceeded = true` aunque falle la firma. Por eso el Hub
  no debe interpretar ese booleano ni la presencia de un bundle como motor listo.
  Esta revisión no modifica ese comportamiento global.
- Reemplazar una app conserva `containerInfo`/`dataUUID`; esto no acredita que
  una desinstalación y posterior reinstalación vuelva a asociarlos.
- `uninstallLauncherApp` elimina el bundle y `removeApp` quita filas de la lista.
  No extrapolar a todas las rutas de borrado/limpieza de datos de la app.

En `Models/LCAppModel.swift`, `runApp(...containerFolderName:urlStr:forceJIT:)`
es el punto existente de apertura: sigue selección de perfil, controles de
estado y política del invitado. El Hub debe reutilizarlo, no llamar funciones
internas para saltar controles. MeloNX/MeloCafe ya tienen contratos propios de
URL; **no se pueden asumir para EasyRPG**.

## Camino nativo viable propuesto (todavía no ejecutado)

1. Un target separado de frontend iOS, fuera de la IPA principal. Core estático
   EasyRPG/libretro y dependencias fijadas; sin carga de dylibs externas.
2. Controles táctiles, importación mediante selector de documentos y contrato
   de arranque que use IDs locales opacos, no rutas recibidas por URL.
3. Compilar en macOS/Xcode arm64. El workflow existente `reliable-ipa.yml` usa
   `macos-26-intel`, Xcode 26.2, y archiva el scheme LiveContainer. Hay
   infraestructura aprovechable, pero hoy NO construye este frontend.
4. Distinguir firma de procedencia de la release (digest autenticado contra
   clave fijada, si se adopta) y firma iOS válida del paquete. No reutilizar ni
   extraer secretos de otra app. Un archivo ad-hoc/unsigned sirve para inspección
   de build, no satisface por sí solo la identidad del distribuidor.
5. Sólo después del gate y una prueba en dispositivo publicar el paquete
   opcional y conectar GameBox/Inicio. Sin catálogo automático antes de eso.

Compilar un wrapper estático parece técnicamente razonable según el build
upstream; no está probado. La ruta SDL básica no entrega por arte de magia
interfaz táctil, deep links, backups ni compatibilidad con el invitado.
No se ha acreditado una identidad de firma utilizable para ese target. La nube
actual es Linux (`xcodebuild`/`codesign` ausentes) y no hay iPhone conectado.
No se deben pedir credenciales nuevas como solución automática.

## Partidas: contrato obligatorio antes de prometer conservación

Propiedad de datos separada por perfil/juego, persistida por BloomBox fuera del
bundle del motor. El motor debe exportar checkpoints de guardado a esa ubicación
mediante un protocolo explícito/autorizado, confirmado atómicamente; conservar
una generación anterior y detectar conflictos. No aceptar paths absolutos,
traversal o sinónimos de identidad por nombre del juego.
No sincronizar sólo al salir normalmente: un crash puede perder la última
partida. Tras muerte del invitado debe poder recuperarse el checkpoint confirmado.

La primera prueba de borrado será sólo del **motor**, nunca del juego/partida:
crear partida → confirmar checkpoint → cerrar motor → quitar motor → verificar
hash de partida conservada → reinstalar mismo motor → reasociar IDs → cargar
la misma partida. La limpieza de datos total deberá permanecer separada y pedir
confirmación. Actualmente esa prueba no existe ni se promete conservación.

## Preflight entregado

`Tests/emulator-hub/preflight.py` no descarga, ejecuta ni instala el IPA. Valida
SHA-256 esperado, ZIP limitado, rutas, unicidad de aplicación/bundle/ejecutable,
rechaza symlinks y archivos .dylib/.so sueltos. Esto no demuestra que un binario no tenga otras dependencias dinámicas; hace falta inspección Mach-O y de frameworks. En macOS exige `codesign`
estricto con ancla Apple e identidad de Team ID esperada; Linux devuelve
**BLOCKED, firma no verificada**, nunca éxito ficticio.

Valores esperados deben venir de una release confiable fijada aparte, nunca de
un JSON dentro del mismo paquete. No introducir un hash obtenido de un mirror
como prueba de procedencia. Este es un diagnóstico de preparación, no una
frontera de seguridad conectada a la app; tampoco audita permisos, malware,
provisioning del dispositivo o compatibilidad runtime. La validación real iOS
seguirá requiriendo pruebas de firma/permisos específicas de la distribución.

```sh
python3 -B -m unittest discover -s Tests/emulator-hub -v
# macOS, sólo cuando haya un paquete e identidad auténticos conocidos:
python3 Tests/emulator-hub/preflight.py engine.ipa \
  --sha256 "$TRUSTED_SHA256" --bundle-id "$EXPECTED_BUNDLE" --team-id "$EXPECTED_TEAM"
```

Resultado 2026-12-16: **12/12** pruebas de contenedor y negativos. Ningún fixture
es ejecutable. Cero verificaciones positivas de firma Apple, cero IPA compilada.

## Alternativa explícita y smoke realizado

[EasyRPG Web Player](https://easyrpg.org/player/guide/webplayer/) ofrece WASM/JS
cargados bajo demanda. El demo oficial pasó el smoke en navegador. Un futuro
adaptador WKWebView puede ser pequeño y no necesitar el JIT de BloomBox, pero
esto es una alternativa web, no el motor invitado nativo solicitado.
Requiere evaluar caché, modo offline, exportación fiable de partidas,
restricción de navegación, almacenamiento por origen y controles iPhone antes
de incorporarlo. Borrar datos web podría borrar partidas: no prometer lo contrario.
Sólo se abrió el TestGame alojado por upstream; no se redistribuyeron juegos.

## Resultados de la investigación y pruebas en iPhone

| Prueba | Estado |
|---|---|
| Fuente exacta EasyRPG identificada | Sí |
| IPA EasyRPG standalone upstream | No encontrada |
| RetroArch nightly oficial contiene EasyRPG | Sí, ZIP inspeccionado y ejecución probada en iPhone |
| Preflight de archivo + rechazos | 12 tests OK |
| Firma del motor independiente | Fuera de la prueba con RetroArch |
| Compilación de un motor independiente | Fuera del alcance de 5.0 |
| TestGame web en Chrome Linux | OK |
| Importación y apertura en iPhone | Probada por el mantenedor |
| Apertura desde GameBox/Inicio | Probada por el mantenedor |
| Persistencia de partidas al quitar el motor | Prueba de regresión para futuras versiones |
| JIT no innecesario / no regresión host | Sin cambios al host en la investigación inicial |

El siguiente hito nativo es el frontend empaquetado/firmado y un juego autorizado
con guardado; no una lista de consolas ni una compilación del host sin motor.


## Actualización: RetroArch es el camino A

Reutilizar RetroArch opcional es preferible a crear frontend propio **si el
paquete elegido contiene EasyRPG y pasa la prueba de apertura/partidas**.
[Documentación oficial iOS](https://docs.libretro.com/guides/install-ios/) ofrece
App Store y una IPA de sideload. La App Store debe instalarla el usuario por
su canal normal; no se extrae ni reempaqueta ese binario. La IPA enlazada es:
https://buildbot.libretro.com/stable/1.22.2/apple/ios-arm64/RetroArch.ipa

### Artefacto estable inspeccionado sin ejecutarlo

El 16 de diciembre se leyeron el directorio central ZIP completo mediante HTTP
Range y el Info.plist principal, no los ejecutables:

- Tamaño HTTP: 461036714 bytes (439.7 MiB); no aumenta la IPA principal pero sí
  el almacenamiento/descarga opcional del usuario.
- 1050 entradas ZIP; 175 directorios framework; el parser consumió los 137571
  bytes completos del directorio central, sin truncamiento.
- CFBundleIdentifier: com.libretro.RetroArchiOS11.
- Versión 1.22.2, build 1; URL scheme retroarch.
- **No hay entradas con easy, rpg o lcf en su nombre**, en particular no existe
  el framework/core EasyRPG esperado. No prometer que esta IPA ofrece EasyRPG.
- No se calculó digest completo ni se verificaron firmas. Los nombres de rutas
  no prueban ausencia de todo código imaginable; sí descartan el core esperado
  como recurso empaquetado visible.

Evidencia: `Tests/emulator-hub/retroarch-artifact-observation.json` y
`retroarch-1.22.2-zip-inventory.txt`. Son observaciones, no manifiestos confiables
para autorizar ejecución. No fijar ese ZIP parcial como hash de release.

### Contrato público, diferencia master/estable

Fuentes:
- [Receptor iOS v1.22.2](https://github.com/libretro/RetroArch/blob/v1.22.2/ui/drivers/ui_cocoatouch.m).
- [Resolver de juego v1.22.2](https://github.com/libretro/RetroArch/blob/v1.22.2/ui/drivers/cocoa/cocoa_common.m).
- [Gestor de playlists v1.22.2](https://github.com/libretro/RetroArch/blob/v1.22.2/ui/drivers/cocoa/RetroArchPlaylistManager.m).
- [Receptor master fijado](https://github.com/libretro/RetroArch/blob/085f445006df450f6e941209b8ef436613673707/ui/drivers/ui_cocoatouch.m).
- [Lista App Store master fijada](https://github.com/libretro/RetroArch/blob/085f445006df450f6e941209b8ef436613673707/pkg/apple/update-cores.sh).

v1.22.2 reconoce `retroarch://start` y `retroarch://game/<filename>`.
El segundo busca la primera coincidencia exacta de filename en playlists; si
no aparece, intenta resolverlo como ruta y seleccionar core automáticamente.
**No usar ese fallback de rutas para entradas recibidas de la red.**
Los proyectos EasyRPG comparten `RPG_RT.ldb`, por lo que basenames repetidos
pueden abrir el juego equivocado. Un ZIP único por juego y playlist con core
explícito es candidato, pero hay que verificar que el filename de playlist
siga siendo único y no termine resolviendo `RPG_RT.ldb` dentro del archivo.
No implementamos ese supuesto sin prueba. El soporte ZIP general del core
no acredita esa equivalencia de nombres en el frontend.

La consulta `retroarch://library?scheme=<caller>` y respuesta base64url
`<caller>://retroarch?games=...` sí existe en el master fijado, bajo
`HAVE_RETROARCH_PLAYLIST_MANAGER`, **pero no en v1.22.2**. No se añadió al
conector MeloNX/MeloCafe ni se llamó en la IPA estable.
La lista App Store de master contiene `easyrpg`, pero eso no prueba qué contiene
la versión instalada desde App Store ni el ZIP estable arriba.

### Guardados y decisión

La [ficha oficial del core](https://docs.libretro.com/library/easyrpg/) distingue
guardados normales compatibles de savestates no compatibles. No debe diseñarse
el respaldo como save-state genérico. Quitar un core no equivale a borrar la
app RetroArch: borrar la app puede borrar su contenedor. En modo App Store
BloomBox no debe leer ese contenedor directamente. Haría falta exportación
por documentos/compartir y restauración explícita. Como invitada, se requiere
probar las rutas autorizadas de backup ya existentes y la reasociación, no
asumir que quedan todas las partidas al borrar el bundle.

**Próximo paso concreto:** probar una instalación oficial que realmente liste
EasyRPG; importar un único proyecto libre con nombre inequívoco, añadirlo a
playlist explícita y abrirlo por el URL soportado; exportar guardado y comprobar
restauración. Sólo después construir el adaptador en BloomBox. Si no hay un
paquete disponible que cumpla, el wrapper estático es camino B. La demo web
validada queda como alternativa C, no reemplazo encubierto de la petición.

### Nightly y pasos para repetir la prueba en iPhone

La segunda URL oficial enlazada por la guía es
https://buildbot.libretro.com/nightly/apple/ios-arm64/RetroArch.ipa .
HEAD dio 200 y 643072203 bytes (~613 MiB). La petición parcial no funcionó; después se hizo una única descarga
completa acotada a 700 MiB / 150 segundos, sin ejecución. Terminó en 39 segundos.
Se inspeccionó ZIP/Info.plist y el IPA temporal se borró automáticamente.

**Resultado positivo de empaquetado:** la nightly contiene
`Payload/RetroArch.app/Frameworks/easyrpg.libretro.framework/easyrpg.libretro`,
su Info.plist y `_CodeSignature/CodeResources`. Core bundle ID `easyrpg.libretro`
(versión de framework 1.0.0, que NO identifica necesariamente versión EasyRPG).
App ID `com.libretro.RetroArchiOS11`, versión/build `1.20261216.1609`,
1301 entradas ZIP. SHA-256 de los bytes observados:
`a9e115cb85d90526cc8a81af21b91e5cda7780543a3b67e09f1a0cbf06fd9aa6`.

Ese hash es observación propia, no prueba de identidad publicada/firma confiable.
La existencia de CodeResources tampoco demuestra firma válida. No ejecutamos
código ni verificamos certificados/provisioning; falta macOS para esa comprobación
normal y un iPhone para importación/ejecución/guardados. No se identificó el
commit exacto del binario, por lo que no se garantiza que incluya el callback de
master. App Store sigue no verificada en dispositivo.

Evidencia en `Tests/emulator-hub/retroarch-nightly-observation.json`.
**La nightly oficial completa es ahora el candidato A**, no hace falta inventar
una IPA standalone EasyRPG ni añadir un core descargado por separado. Para
publicarlo hay que fijar una versión inmutable y una política de verificación;
la URL nightly es mutable y no debe ser el manifiesto de producción.

La comprobación mínima siguiente es abrir RetroArch oficial en iPhone y mirar
Load Core / Browse Cores por **RPG Maker 2000/2003 (EasyRPG)**, antes incluso de
importar juegos. Si está presente, se prueba un juego libre y sus guardados.
No hace falta activar servidores web, JIT ni cambiar ajustes de seguridad para
comprobar esa lista. No instalar cores dinámicos sueltos como sustitución de un
paquete preparado/firmado.
