# BloomRuntime Experimental · iOS 16 o posterior

Esta IPA usa una app de prueba independiente, `com.adrifog.bloomruntime.experimental`. Arranca directamente en la misma vista SwiftUI del prototipo. No enlaza el resto de BloomBox. El proyecto anfitrión mantiene la simulación explícita al entrar en Módulos → Experimental → BloomRuntime si se compila sin el adaptador.

## Pruebas de presentación y apertura externa

**Pruebas** está en la barra de navegación de BloomRuntime. La lectura de la pantalla principal indica la última respuesta validada de CPython o el modo Swift. **Probar WebKit** usa solo las tres fichas ficticias que ya incluye Swift. Es independiente de la lectura del intérprete. Toca una ficha y luego «Volver al catálogo». La prueba espera `didFinish` de cada documento y descarta eventos de pantallas anteriores. No comprueba por sí sola la legibilidad ni VoiceOver.

### Compatibilidad de interfaz

| Función del entorno externo | Alcance en BloomRuntime |
| --- | --- |
| Ventana web, ajuste de tamaño, apariencia y navegación | SwiftUI y WKWebView local con estilo claro y oscuro, lista, detalle y regreso. Probar rotación y texto grande en el dispositivo. |
| Estado, preguntas y cancelación | Estados nativos de carga, error, pausa y confirmación. Sin sondeo de un servicio, teclado de terminal, servidor local ni ejecución de JavaScript. |
| Presentación tras volver de otra app | Al perder actividad se retira la vista de prueba y se descarta la confirmación pendiente. La lectura se reanuda solo a petición. Volver al primer plano no acredita un resultado externo. |
| Varias ventanas, automatizaciones, comandos, archivos compartidos y módulos | Fuera de alcance. La app no necesita a-Shell para leer datos ni mostrar la prueba. |
| Identidad, disponibilidad y estado de BariStore | No se encontró una consulta pública de preparación ni un acuse de BariStore para esta apertura. Solo se muestra la respuesta de iOS o la falta de respuesta. |

**Elegir a-Shell** o **Elegir a-Shell mini** muestra la confirmación antes de salir. Cada anfitrión tiene un único destino de inicio documentado en [BariStore Shortcuts](https://github.com/barismd/BariStore/blob/068828d45fb95052b9afba6e83bc3da55b6a2e5e/docs/shortcut.md#L35-L42). No se usa el esquema compartido, que puede resolver a otra variante. El esquema personalizado no autentica al receptor. Elige solo un entorno de confianza que ya hayas configurado. No se envían parámetros, fichas, archivos, credenciales ni enlaces de retorno. No hay segundo intento automático.

`OpenURLAction` devuelve si el sistema aceptó la petición. Un rechazo puede tener varias causas. Tras 15 segundos sin respuesta se muestra «Sin respuesta» y se ignoran respuestas tardías. No hay sondeo mediante `canOpenURL` ni ampliación del plist. La app externa conserva sus propios permisos y consentimiento. No se observa su actividad. Si cambia el contrato documentado, revisar las dos constantes y los tests antes de otra compilación.

Fuentes revisadas junto con el contrato de apertura

- [Página y ciclo de vida de BariStore](https://github.com/barismd/BariStore/blob/068828d45fb95052b9afba6e83bc3da55b6a2e5e/docs/how-it-works.md#the-store-page). Su interfaz interna no es un protocolo público entre apps.
- [a-Shell](https://github.com/holzschu/a-shell/blob/f3ccaa5023adf8e9c8a24350a565deed5acb9988/README.md) documenta ventanas, VoiceOver, archivos y Atajos. No se incorpora su código ni el de BariStore.

### Pruebas físicas pendientes para estas fases

Con una futura compilación autorizada, repite la comprobación de lectura de abajo. Abre Pruebas, recorre la muestra, reiníciala a mitad de carga y verifica que al volver del fondo quede en pausa. Comprueba con VoiceOver y texto grande que los dos botones de elección y la confirmación se distingan. Cancelar o salir durante la confirmación no debe abrir nada. Sin anfitrión comprueba el rechazo. Con el entorno de confianza de tu elección confirma solo la apertura y vuelve. Comprueba que no se muestre éxito interno. No es necesario realizar ninguna otra operación externa.

## Prueba en el iPhone

1. Abre **BR Experimental** sin conexión. Busca «CPython 3.13.18 · Lectura 1» en verde. «Adaptador incluido» por sí solo no acredita una lectura. Esta IPA exige la versión exacta y muestra un error si falla. Una biblioteca dinámica ausente impide el arranque.
2. Comprueba las fichas de Madeira, LinuxRunner y Stremio, sus versiones y fechas. Vuelve al catálogo y compara las tres fichas ficticias de Laboratorio. Nunca se ofrecen descargas.
3. Pulsa **Volver a leer**. La función Python vuelve a abrir el JSON local y aumenta el contador en memoria. Al dejar la app y regresar, vuelve a abrir el catálogo. El contador se reinicia al terminar el proceso. Puede saltar números si se descarta una operación en curso.
4. Comprueba texto en modo oscuro, tamaño pequeño, rotación y navegación atrás. Anota iOS, modelo y número de compilación si falla. La prueba de simulador cubre el arranque y el primer documento, no estos gestos ni un iPhone real.

## Qué se entrega

- El flujo `.github/workflows/bloomruntime-ios.yml` se limita a esta rama y a mensajes que empiezan por `Build BloomRuntime`. Usa Xcode, macOS y un Python 3.13 de compilación. Con esas herramientas se puede ejecutar `GITHUB_SHA=$(git rev-parse HEAD) bash Experimental/BloomRuntime/build.sh iphoneos` o cambiar el destino a `iphonesimulator`. El destino físico produce una IPA arm64 sin firmar. El otro compila para la arquitectura del Mac y espera el marcador del delegado de WebKit si hay un simulador disponible.
- El framework se construye desde el [código oficial de CPython 3.13.18](https://www.python.org/downloads/release/python-31318/). El script comprueba el SHA-256 del tar.xz antes de extraerlo. Lleva la licencia original completa, la atribución y una selección de módulos estándar sin pip ni paquetes de terceros. El arranque de CPython en iOS requiere también `_apple_support.py` para sus flujos estándar. El lector no imprime las fichas. El verificador compara el contenido con el código de origen y exige los dos Mach-O iOS, su enlace y los metadatos previstos.
- Los tres registros contienen solo hechos del [catálogo de barismd](https://github.com/barismd/BariStore/blob/27cceacd103bdd779b7e64994a66ed8623bd712d/apps.json). Se asignaron identificadores locales. Se omiten logos, enlaces, descripciones y software. Para contrastar una copia local del archivo original, usa `python3.13 -IB Experimental/BloomRuntime/package.py snapshot /ruta/apps.json`. Se comprueba la huella completa antes de comparar los campos. La compilación usa el recorte revisado y fijado por SHA-256, sin consultar la tienda.
- El código queda fijado al artefacto. Una actualización requiere revisión y una nueva compilación. No hay actualización remota ni operaciones de cuenta o instalación. El contador y la versión vienen de CPython. El adaptador C solo acepta un búfer de salida y llama a `catalog_v1()`. El módulo lee como máximo 2049 bytes para rechazar entradas de más de 2 KiB.
- El mensaje UTF-8 de hasta 8192 bytes contiene `schema`, `items` y, en modo real, `python` y `reading`. Swift exige seis identificadores en orden, versiones numéricas y campos acotados. El HTML escapa los datos.

* WebKit carga un documento en memoria, sin JavaScript, sin almacenamiento persistente y con política de contenido sin conexiones ni recursos externos. `BRNavigation` solo permite la carga inicial local y traduce los toques del marco principal en peticiones de navegación. `BRSession` comprueba la ruta actual, la generación y el ID visible. Los enlaces se cancelan en WebKit. No se registra ningún esquema en iOS ni se llama a otras apps.
* La tarea empieza al abrir la pantalla. Al cancelar, salir o perder actividad se descartan las fichas y se invalida la generación. Al volver se puede reabrir manualmente. Se detiene la carga web. Una llamada C ya iniciada puede terminar, pero el resultado tardío se descarta. El intérprete es único por proceso, se inicializa una vez y conserva el módulo hasta el fin del proceso. Si otro componente ya inicializó Python, el adaptador rechaza la operación. Un fallo permanente de inicialización requiere corregir el paquete y reiniciar.
* La configuración aislada excluye el directorio actual, variables Python, sitio del usuario y escritura de bytecode. **CPython comparte proceso y permisos con la app**. Este diseño solo admite código propio revisado y empaquetado. No constituye un entorno para programas de terceros. No hay consola, servidor local, acceso a datos de invitados, cuentas, instalación, firma ni renovación.


## Verificación local

En Linux con Swift, Clang y CPython 3.13 de desarrollo, ejecuta `bash Tests/BloomRuntime/test.sh`. Para probar también el diseño offline con Playwright y Chromium locales, antepón `BR_BROWSER=1`. La variable BR_TEST_STDLIB permite probar la misma selección de módulos de la IPA. Compara tamaño comprimido y sin comprimir con `unzip -l`, tiempo hasta la primera lectura con Instruments y memoria al repetir lecturas en dispositivo.

## Registro de compilación de prueba

- 29 de diciembre de 2026: compilación autorizada para validar el diagnóstico y la apertura externa de las fases 2 y 3 (base `e6482acf`).
