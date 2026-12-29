# BloomRuntime Experimental · iOS 16 o posterior

Esta IPA usa una app de prueba independiente, `com.adrifog.bloomruntime.experimental`. Arranca directamente en la misma vista SwiftUI del prototipo. No enlaza el resto de BloomBox. El proyecto anfitrión mantiene la simulación explícita al entrar en Módulos → Experimental → BloomRuntime si se compila sin el adaptador.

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
