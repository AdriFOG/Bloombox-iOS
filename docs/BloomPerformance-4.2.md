# BloomBox 4.2 · Auditoría de rendimiento

La 4.1 Beta 14 es la referencia. Adri confirmó instalación, renovación y persistencia en iPhone. Esa confirmación corresponde a la 4.1. Las alphas necesitan la misma prueba. Usar siempre la variante con BloomSign nativo. Comparar contra la IPA de main mezclaría dos motores distintos.

## Qué se examinó

Búsqueda transversal de operaciones síncronas, retenciones, tareas, temporizadores, reconstrucciones de vistas y cachés. Lectura de las rutas críticas del host SwiftUI, UIKit, extensiones, firma, procesos alojados y empaquetado. Los hallazgos describen trabajo visible en el código. La gravedad indica prioridad de investigación. No se ejecutó Instruments aquí y no hay fugas, bloqueos, consumo ni ganancias de FPS demostrados en iPhone.

## Hallazgos de Alpha 1

Las ubicaciones usan el archivo y el símbolo, que se mantienen identificables al cambiar las líneas.

| Prioridad | Ubicación | Evidencia y decisión |
|---|---|---|
| Crítica para distribuir | .github/workflows/build.yml · bloomsign_source / BloomSignNativeHost.m | Solo la rama de integración compilaba el motor nativo. El host exige API 1. Exigir motor y verificar marcador y binario en las alphas. Corregir por separado la política de main antes de una futura publicación. |
| Alta | BloomBoxGameBoxV2Screen · visibleApps, selectedApp | Decodifica ocultos por fila y favoritos dos veces por comparación. Si falta el foco recalcula toda la lista. Preparar conjuntos una vez, conservar desempate por posición y orden localizado. |
| Alta | BloomBoxHomeScreen · unopenedGiftKeys / BloomBoxNovaV2View · giftKeys, valid, stableHome, stableDrawer | Dos firmas de vista filtran todo el inventario con decodificación por icono. Repite la deduplicación de claves ya únicas. Compartir los valores vigentes por render y usar el índice de nombres. |
| Alta | BloomBoxRAMPlusView · prepareIPA | Copia y SHA-256 de una IPA completa en MainActor. Separar lectura y hash del estado y mantener exclusión, permisos temporales y comprobación de identidad y extensiones. |
| Alta | BloomBoxRemoteStores · importVerified | Lee el archivo entero en MainActor antes de validar el límite de 10 MB. Limitar la lectura local y moverla a una tarea de trabajo. No cambiar la firma ni el catálogo. |
| Media | LiveContainerSwiftUIApp.init | Enumera y construye modelos privados y compartidos antes de presentar la raíz. Reescribe esquemas de URL aunque sean iguales. Evitar escrituras iguales. Medir antes de diferir modelos que alimentan enlaces y perfiles. |
| Media | BloomBoxProfiles · profiles, mapping, photo, rememberContainer | Decodificación repetida y lectura de fotos durante presentación. Evitar guardar asignaciones idénticas. Probar caché con invalidación antes de retener fotos o datos entre perfiles. |
| Media | BloomBoxUpdater · installedDate, announcements / BloomBoxNewsPage · visible | Analiza fecha y metadatos inmutables por consulta. Noticias decodifica ocultos por acceso. Reutilizar metadatos y conjuntos. El hash del actualizador ya corre fuera del hilo principal. |
| Media | BloomBoxIconStore · image/background / BloomBoxArtworkLibrary.init / BloomBoxHomeScreen · iconos APK | Primer icono, blur Core Image, carga PNG y limpieza inicial de JPG pueden competir con un gesto. Existen cachés de 32, 8 y 40 MiB y otra de 24 MiB para personalización. Son límites orientativos, no RAM medida. Perfilar fallos de caché y picos sin reducir resolución. |
| Media | LiveBoardEditWobble / BloomBoxLivingMotion / wizard / RAM+ / créditos | Timelines de 20–30 Hz según efecto. No prueban un límite de FPS del gesto. Pausar al pasar a segundo plano. Conservar ritmo y fase visible. Medir también páginas vecinas y hojas superpuestas. |
| Media | BloomBoxLauncherRoot / LCTabView / BloomBoxGameBoxV2Screen.nativeControllerLoop | Los cambios publicados pueden invalidar la raíz. Actualización y limpieza periódicas, monitoreo de red y mando con esperas de 33/300 ms. El mando ya exige escena activa y admite cancelación. Separar host y extensión por PID antes de atribuir consumo a una app alojada. |
| Media | LCWebView.init / WebViewLoadObserver / MultitaskSupport | WKWebView se construye al crear el valor de la vista. KVO, delegado y cierres merecen revisión con Memory Graph al cerrar. El dock elimina sus observadores. Evitar cambios en ventanas, navegación y procesos alojados sin trazas. |
| Baja a media | BloomBoxNikaidoController / BloomBoxRAMPlusView.statusTimer | Luz con captura débil e invalidación. RAM+ programa ticks incluso sin activación pendiente. Acotar la espera al estado pendiente y activo. |
| Baja | BloomBoxCrashJournal / AppDelegate | Registro y recorte síncronos. Hay un suscriptor MetricKit de diagnósticos y Alpha 1 añade otro opcional para métricas. Reutilizar el existente sin alterar la recuperación tras cierre. |
| En observación | SideStoreSupport, Vendor/BloomSign, JIT, LiveProcess, ShareExtension, LaunchAppExtension, TweakLoader, widget | Hay esperas por respuesta, notificaciones de ciclo de vida y lectura de archivos. Su presencia no implica trabajo continuo ni fuga. Mantener tiempos y comportamiento. Probar cancelación y retorno con dos procesos visibles. |
| Distribución | Scripts/brand-bloombox-final-ipa.py | El empaquetado conserva entradas sin comprimir y puede añadir tablas sin compresión. Evaluar Deflate sin tocar recursos, permisos ni contenido. No retirar dependencias por su tamaño. |

## Captura en iPhone

1. Firmar sobre la instalación de prueba con la misma identidad, grupos, extensiones y permisos. Guardar respaldo. Usar el mismo perfil, biblioteca y ajustes para ambas alphas.
2. Para el resumen local, crear una carpeta vacía llamada **BloomPerformance.enabled** en Documentos de BloomBox, fuera de los contenedores de apps. Cerrar y abrir el host. Copiar **BloomPerformance-start.json** tras cada inicio porque se reemplaza. Quitar la carpeta y reiniciar para desactivar. No se suben datos.
3. hostInitMs cubre el inicializador del host. initToRootAppearMs termina en el primer onAppear. Excluye pre-main y no equivale al primer fotograma ni al momento interactivo. thermalState va de 0 a 3. Usar App Launch para el recorrido completo.
4. Con Mac y firma de desarrollo que permita adjuntar Instruments, elegir proceso del host, Points of Interest y subsistema org.bloombox.performance. Intervalos HostInit, AndroidInventory, SignerSnapshot, UpdateVerify y NovaDrop. HostRootAppeared es un evento. NovaDrop mide solo la confirmación del movimiento. Para el gesto entero usar Animation Hitches, SwiftUI y Time Profiler.
5. Con la opción local activa, Consola muestra ventanas MetricKit con CPU acumulada en segundos y pico de memoria en bytes. -1 indica dato ausente. iOS decide cuándo entrega los datos. Una ventana puede mezclar versiones o sesiones. No atribuirla a un solo gesto ni a un solo proceso alojado.
6. Alternar alphas con temperatura nominal, mismo brillo, carga, red, modo de energía y ProMotion. Hacer 10 aperturas por variante, separar arranque frío y retorno. Repetir 5 recorridos de 30 s por launcher. Registrar mediana, peor tiempo, fotogramas tardíos, RAM y temperatura. Repetir sin la instrumentación para estimar su coste.
7. Comparar capturas y video de transparencias, iconos, fondos, edición, reducción de movimiento y mandos. Medir con Allocations, Leaks, Memory Graph, File Activity, Core Animation y GPU Counters si el equipo lo admite. Alternar host, app y segundo plano durante cinco minutos por escenario. Distinguir objetos retenidos de cachés recuperables.

## Compatibilidad y Alpha 3

Xcode 27 admite despliegue desde iOS 15 y requiere macOS Tahoe 26.6 o posterior. State pasa a macro y puede inicializar clases de forma diferida. Hay cambios de compatibilidad de código en State y ContentBuilder. El proyecto usa Xcode 26.2 para el host y 26.6 para firma. Mantener esa pareja permite comparar versiones. No se atribuyen ventajas de Xcode 27 a estas IPAs. Probar la migración en paralelo con los mismos tests y el iOS mínimo. MetricKit conserva la ruta compatible anterior a iOS 27.

Antes de Alpha 3, probar instalación y renovación, cancelación de RAM+, JIT, actualización, APK/IPA/TIPA, perfiles, tutorial, mando y retorno desde apps. Priorizar trazas de arrastre, inventario grande, pestañas cubiertas, imágenes y memoria al cerrar el navegador. No introducir Metal ni bajar calidad para corregir un cuello de botella sin identificarlo.

### Referencias de Apple

- [Requisitos de Xcode](https://developer.apple.com/xcode/system-requirements)
- [SwiftUI en WWDC26](https://developer.apple.com/videos/play/wwdc2026/269/)
- [State y ContentBuilder](https://developer.apple.com/documentation/technotes/tn3211-resolving-swiftui-source-incompatibilities-for-state-and-contentbuilder)
- [MetricKit](https://developer.apple.com/documentation/metrickit)
