# BloomBox 4.2 Alpha 5 · BloomScheduler

Candidata para validación. Referencia: Alpha 4 Intel, commit a37a218. Véase [BloomMemory Alpha 4](BloomMemory-Alpha4.md).

- Concurrencia e instalación. La tienda y GetMoreRam calculan SHA-256 por bloques en una tarea cancelable de prioridad utility antes de entregar la IPA al instalador. La extracción de Archivos y tienda usa una cola de I/O de prioridad utility. El instalador espera a que el extractor cierre el archivo antes de retirar la carpeta temporal. Un error de escritura o una cancelación impiden registrar el contenido extraído.
- Interacción. La precarga de vecinos en GameBox se cancela al iniciar un arrastre, cubrir el carrusel, preparar un lanzamiento o desactivar la escena. Tras recuperar el foco espera otra vez 180 ms. La carga visible y la política de memoria de Alpha 4 se conservan.
- Animaciones. El bamboleo de edición de Home consulta la página seleccionada, la escena y las superposiciones de carpeta, búsqueda y gestión de páginas. El pulso del tema Switch consulta la visibilidad del carrusel y Reducir movimiento.
- Segundo plano. La instalación puede pedir autenticación y confirmación de reemplazo. iOS decide cuándo ejecuta BGProcessingTask y puede expirar el tiempo adicional de UIKit. La ruta actual no dispone de recuperación transaccional de un reemplazo interrumpido. Se mantiene la instalación interactiva sin solicitar nuevos modos de ejecución. [Estrategias de Apple](https://developer.apple.com/documentation/backgroundtasks/choosing-background-strategies-for-your-app).

## Reproducción

En macOS con Xcode, ejecutar `python3 Tests/bloom-scheduler/test_extraction.py`. Usa directorios desechables, una IPA sintética, una cancelación previa, un fallo de escritura y un archivo inválido. Los contratos existentes de entrada se ejecutan con `python3 Tests/ipa-file-routing/test_routing.py` y `python3 Tests/ipa-install-celebration/test_install_celebration.py`.

En el iPhone 14 Pro con iOS 27.0, comparar con Alpha 4 bajo las mismas condiciones. Instalar una app desechable desde Archivos y desde la tienda, cancelar una descarga, probar un hash erróneo con catálogo de prueba y una IPA dañada, y cancelar un reemplazo. Comprobar original, inventario, contenedor y temporales. Durante una instalación, navegar y arrastrar en Home, Nova y GameBox. Cubrir y descubrir Home y el foco Switch, cambiar de página y reanudar la escena. Verificar foco, apariencia y Reducir movimiento. Comprobar renovación con BloomSign/SideStore, JIT y RAM+. Registrar hilos y fotogramas tardíos con Instruments antes de atribuir diferencias de rendimiento. La validación de Alpha 5 en dispositivo queda abierta.
