# BloomBox 4.2 Alpha 6 · BloomMetal Lab (pendiente)

Adri decidió pasar de Alpha 5 a Beta 1. La implementación de Alpha 6 no se ha iniciado y no condiciona Beta 1. Se conserva esta revisión preliminar para una evaluación futura.

Adri confirmó la validación de Alpha 5 en el iPhone 14 Pro con iOS 27.0. La referencia es la candidata pública del commit `a8dfce2790149f2089cd7abb09ddba59fbf78d4d`. El informe de uso no incluye una traza de GPU. [Compilación de referencia](https://github.com/AdriFOG/Bloombox-iOS/actions/runs/47059670583).

## Qué se ha comprobado

- El A16 admite Metal 4, familia Apple8. Antes de probar una ruta experimental hay que comprobar el SO y las capacidades del dispositivo y conservar el comportamiento en el mínimo soportado de iOS 15. [Tabla de Apple](https://developer.apple.com/metal/Metal-Feature-Set-Tables.pdf).
- El fondo derivado del icono de una app ya reutiliza un `CIContext`, aplica `CIGaussianBlur` y conserva resultados en BloomMemory. Un retraso al cargar el primer fondo podría proceder de lectura, decodificación, generación de la imagen o composición. [BloomBoxIconStore.swift](../LiveContainerSwiftUI/Views/BloomBox/BloomBoxIconStore.swift).
- El vídeo del fondo usa `AVPlayerLayer` y los GIF tienen su propia preparación y reproducción. Conviene capturar cada tipo de contenido por separado. [BloomBoxAnimatedWallpaper.swift](../LiveContainerSwiftUI/Views/BloomBox/BloomBoxAnimatedWallpaper.swift).
- Las mediciones de miniaturas de Alpha 4 corresponden a un JPEG sintético en Intel. Las ventanas de CPU y memoria de MetricKit y los tiempos de arranque tampoco permiten atribuir un fotograma tardío a la GPU del iPhone.

## Primera captura con la Alpha 5 instalada

1. Conectar el iPhone a una Mac con Instruments y seleccionar el proceso de BloomBox. La firma de desarrollo debe permitir adjuntar el perfilador. Usar **Animation Hitches** para identificar el gesto y la etapa que pierde el plazo. [Guía de Apple](https://developer.apple.com/videos/play/tech-talks/10855/).
2. Mantener el mismo perfil, biblioteca, tema, modo de bajo consumo y ajuste de Reducir movimiento. Anotar el estado térmico. En cada escritorio registrar un gesto por captura: cambiar de página en Home, arrastrar el mismo icono en Nova y recorrer las mismas portadas en GameBox. Hacer tres pasadas y distinguir la primera de las repeticiones con imágenes ya cargadas. Si un fondo animado reproduce el problema, repetir con ese fondo y después con uno estático.
3. Para cada intervalo, anotar duración, número de tirones y tiempo acumulado que superó el plazo de presentación. Instruments adapta el análisis al plazo real de los fotogramas. Con ProMotion no conviene suponer un intervalo constante. Separar trabajo del proceso de la app, preparación en el servidor de renderizado y ejecución de GPU. Si el evento coincide con una carga, usar Time Profiler y los intervalos existentes `BloomMemoryDecode` para comprobar el coste de CPU.
4. Si el problema se repite en la fase gráfica, capturar ese intervalo con las herramientas de GPU disponibles. Registrar launcher, gesto, contenido y etapa concreta. Para compartir el diagnóstico basta inicialmente una captura de las pistas y su intervalo; se pueden ocultar los nombres de apps.

## Decisión de implementación

La primera comparación usa la ruta que ya está instalada. Si se identifica un cuello gráfico reproducible, aislar una sola operación en un prototipo y alternarla con esa referencia en el mismo dispositivo, con las mismas imágenes, resolución y condiciones térmicas. Comparar tirones, tiempo de GPU, memoria y fidelidad visual. Mantener la ruta actual si el beneficio no se distingue de la variación entre pasadas. Una traza dominada por CPU o por I/O orienta el diagnóstico a esa etapa. La siguiente decisión de BloomMetal Lab queda abierta hasta disponer de la captura de dispositivo.
