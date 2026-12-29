# BloomRuntime · experimento local de solo lectura

Base de referencia [Standalone 71d7e474](https://github.com/AdriFOG/Bloombox-iOS/commit/71d7e474c0efa08abe094cc604b03819f6195cfd). La rama experimental no necesita Python para arrancar. Desde **Módulos → Experimental → BloomRuntime · Catálogo de prueba**, abre una de las tres fichas y usa «Volver al catálogo». Todo el contenido es ficticio y está en español.

## Dos variantes y un contrato

* Por defecto `BRPythonIncluded()` devuelve 0. El encabezado de la vista dice «Simulación local · Python no incluido». El proyecto no incorpora binarios ni dependencias de Python. Swift lee el ejemplo local.
* El adaptador opcional emplea la API C de CPython 3.13 con GIL. `BRPythonCatalog` solo acepta un búfer de salida y su capacidad. Llama a una única función sin argumentos del paquete local. Si la dependencia está activada pero no inicializa, el paquete falta o la respuesta es inválida, se muestra un error. No hay cambio silencioso al ejemplo.
* `BRCatalog` admite hasta 8192 bytes UTF-8. El objeto contiene exactamente `schema` ("1") e `items`. Cada fila exige cinco cadenas, ID único de la lista cerrada, título, categoría, versión numérica de dos componentes y descripción. No admite enlaces, instrucciones ni campos adicionales. `BRPage` escapa el texto y genera enlaces a partir del enum local.
* WebKit carga un documento en memoria, sin JavaScript, sin almacenamiento persistente y con política de contenido sin conexiones ni recursos externos. `BRNavigation` solo permite la carga inicial local y traduce los toques del marco principal en peticiones de navegación. `BRSession` comprueba la ruta actual, la generación y el ID visible. Los enlaces se cancelan en WebKit. No se registra ningún esquema en iOS ni se llama a otras apps.
* La tarea empieza al abrir la pantalla. Al cancelar, salir o perder actividad se descartan las fichas y se invalida la generación. Al volver se puede reabrir manualmente. Se detiene la carga web. Una llamada C ya iniciada puede terminar, pero el resultado tardío se descarta. El intérprete es único por proceso, se inicializa una vez y conserva el módulo hasta el fin del proceso. Si otro componente ya inicializó Python, el adaptador rechaza la operación. Un fallo permanente de inicialización requiere corregir el paquete y reiniciar.
* La configuración aislada excluye el directorio actual, variables Python, sitio del usuario y escritura de bytecode. **CPython comparte proceso y permisos con la app**. Este diseño solo admite código propio revisado y empaquetado. No constituye un entorno para programas de terceros. No hay consola, servidor local, acceso a datos de invitados, cuentas, instalación, firma ni renovación.

## Evaluación de un paquete incluido en una compilación firmada

No se incluye ni se descarga un XCFramework. La siguiente configuración es para una evaluación posterior autorizada en una copia de desarrollo, sin afectar a la variante predeterminada.

1. Seleccionar una revisión mantenida de la serie 3.13 para iOS, fijar procedencia y digest de la distribución de desarrollo, revisar avisos de seguridad y documentar el inventario completo. Comprobar compatibilidad entre cabeceras, biblioteca estándar, ABI y cortes de dispositivo y simulador. El target principal de esta base indica iOS 16.
2. En la configuración experimental, enlazar el framework de Python con LiveContainerSwiftUI. La importación C prevista es `<Python/Python.h>`. El host debe incluir el framework dinámico en Frameworks y firmarlo junto a los demás componentes. La macro de preprocesador C `BLOOMRUNTIME_PY313=1` se habilita exclusivamente en el target de UI de esa configuración. No habilitarla sin la dependencia. El target recoge los archivos nuevos mediante su grupo sincronizado.
3. Preparar recursos fijos en el bundle de la app, antes de la firma. Bajo `BloomRuntime/lib/python3.13/` debe ir la biblioteca estándar iOS revisada, con encodings, json y sus dependencias. Bajo `BloomRuntime/bloomruntime_catalog/` copiar solo el `__init__.py` de esta carpeta. Los dos directorios de importación son la biblioteca estándar y la raíz BloomRuntime. Excluir enlaces simbólicos, cachés, site-packages, módulos ajenos y duplicados del paquete. No incluir binarios sueltos ni depender de módulos binarios descargados.
4. Hacer fallar la preparación si los archivos difieren del inventario revisado. `Tests/BloomRuntime/check.py` fija el SHA-256 del paquete Python propio. Comprobar también los bytes de la copia empaquetada y la firma de la app y de sus frameworks tras la distribución autorizada. Los recursos Python quedan cubiertos por el sello del bundle. El hash de un recurso, por sí solo, no autentica una versión. Esta rama no produce ni acredita una firma.
5. Mantener las actualizaciones ejecutables en releases revisadas y firmadas del binario. Si en el futuro existe catálogo remoto, admitir únicamente metadatos como datos acotados tras consentimiento, comprobación de origen, autenticidad y versión, validación estricta y escritura atómica de la caché. Preservar la última copia válida, distinguir datos antiguos y permitir revocación y borrado. Nunca actualizar HTML, módulos o scripts desde la caché. El prototipo actual no realiza solicitudes ni guarda una caché.

Consultar [Python en iOS](https://docs.python.org/3.13/using/ios.html), [inicialización aislada](https://docs.python.org/3.13/c-api/init_config.html) y [licencias de CPython](https://docs.python.org/3.13/license.html). Conservar el LICENSE completo de la revisión elegida, los avisos de copyright de PSF y demás titulares, el resumen de cambios si se modifica Python y los avisos independientes de bibliotecas o componentes redistribuidos. Mantener las obligaciones de [BloomBox](../../LICENSE) y [atribución](../../LICENSE-ADDITIONAL-TERMS.md). Revisar el canal de distribución y sus requisitos antes de distribuir.

## Pruebas locales

Desde la raíz, en Linux con Swift 6, un compilador C, Python 3 y el paquete de desarrollo de CPython 3.13 con GIL:

```sh
bash Tests/BloomRuntime/test.sh
python3 Tests/standalone/check.py
```

El primer comando compila ejecutables temporales locales. Usa `python3.13-config` o, para cabeceras fuera del sistema, `BR_PY_CFLAGS`, `BR_PY_LIBS` y `BR_TEST_STDLIB`. `BR_STUB_ONLY=1` omite el intérprete. `BR_BROWSER=1` añade 12 casos de presentación offline con Playwright y Chromium locales. `BR_CHROMIUM` permite indicar la ubicación del navegador. Ningún comando construye una IPA. La ruta de prueba de Linux queda excluida del destino Apple.

El contrato de entrada comprueba el enlace real del panel. El ejecutable usa el lector, sesión, política y generador de HTML de producción. Comprueba ambos modos, ausencia del paquete, conflicto de intérprete, datos inválidos, cancelación, errores, resultados tardíos, lecturas concurrentes y la equivalencia de las cuatro páginas. La prueba en Chromium no verifica WKWebView en iOS.

## Comprobaciones pendientes en iOS

* En una compilación autorizada de cada variante, entrar por el panel real en frío y tras relanzar. Confirmar que Python no se inicializa al arrancar. Revisar el indicador, las tres fichas, el regreso, VoiceOver, texto grande, modo oscuro, giro, iPad y ausencia de tráfico. Probar cancelación, cambio de app, regreso y terminación del proceso web.
* Comparar dos archivos Release para el mismo dispositivo, Xcode y arquitectura. Registrar por separado bytes comprimidos del paquete, tamaño sin comprimir de la app, framework, biblioteca estándar y recursos. No extrapolar tamaños del intérprete Linux.
* Con Instruments, medir arranque sin abrir el experimento, primera apertura hasta primer contenido visible, aperturas posteriores y retorno al escritorio. Registrar mediana y p95 de al menos 20 repeticiones, pico y memoria retenida por la app y WebContent, bloqueos del hilo principal y actividad de red. La persistencia del intérprete después de cerrar la vista forma parte del coste.
