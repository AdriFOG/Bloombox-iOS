# BloomBox 4.2 Alpha 4 · BloomMemory

Candidata para pruebas en iPhone. El roadmap sigue abierto. La referencia es la IPA Intel de Alpha 3, ejecución 47011826451.

## Qué cambia

- Los iconos iOS, personalizados y Android, los fondos desenfocados y las portadas de GameBox comparten una caché. Las imágenes que una vista aún muestra se pueden recuperar por una referencia débil. La caché distingue tamaño, estilo y ruta. En Android incluye el archivo, su fecha de modificación y su tamaño para reconocer reinstalaciones.
- El inventario de GameBox guarda cómo obtener cada icono. Abrir la lista ya no exige decodificarlos todos. Al mantener el foco 180 ms se prepara en segundo plano, en serie, como máximo una imagen local por vecino. Se respeta la prioridad de fondos y portadas. La precarga se omite con poca memoria, calor elevado, ahorro de batería o modo gráfico seguro.
- El límite sugerido se ajusta al insertar o precargar, como máximo cada cinco segundos. Usa aproximadamente 1/16 de la memoria disponible, con mínimo de 8 MiB y máximo de 40 o 64 MiB según la RAM física. El costo se calcula con el tamaño real de las filas de píxeles. Son objetivos de NSCache. Las vistas, los juegos y los buffers temporales pueden usar memoria adicional.
- Al recibir un aviso de iOS o antes de pedir el arranque normal, multitarea o con JIT, se descartan las referencias fuertes de la caché. Se suspende la precarga durante 60 s por aviso y 10 s por apertura. Un trabajo ya iniciado pierde permiso para llenar la caché después del vaciado. El modo gráfico seguro existente de GameBox sigue respondiendo al aviso.
- La limpieza automática revisa una sola vez los archivos del primer nivel de la carpeta temporal. Solo admite exportaciones de diagnóstico y copias de GetMoreRAM con nombres UUID y más de siete días desde creación y modificación. Excluye enlaces y carpetas. Se conserva la rotación de informes al compartir.
- **Recuperación y registros** muestra y exporta la RAM del proceso en ese momento, el objetivo de caché, reusos, búsquedas sin resultado, precargas, avisos, aperturas y temporales retirados. Instruments puede registrar los intervalos BloomMemoryDecode y BloomMemoryTrim. Los contadores se reinician con el proceso.

## Imágenes y calidad

ImageIO genera directamente la miniatura y aplica la orientación. GameBox conserva los tamaños anteriores de 720 px para portadas y 1440 px para fondos. Android usa hasta 1024 px en los tres escritorios. Nova deja de crear una copia cuadrada de 192 px. Los originales siguen intactos. Core Image conserva el desenfoque. Una primera carga visible puede seguir siendo síncrona. Si coincide con una precarga pueden existir dos buffers transitorios, pero se conserva un único resultado.

## Verificación en BloomBuild

[Compilación y registros](https://github.com/AdriFOG/BloomBuild/actions/runs/47016307877) · [Prueba de imágenes](https://github.com/AdriFOG/BloomBuild/actions/runs/47015671926)

La IPA corresponde al commit `a37a21842d7eb165c5173faa080c3103c2dd569b`. El SHA-256 es `cf76982454f1b218d47a1cb7c3e01e14e67a38b9d20189f29898a38ecae6f5d6`.

| Comprobación | Resultado |
|---|---|
| IPA de Alpha 3 / Alpha 4 | 70,269,891 / 70,285,099 bytes. Diferencia de 15,208 bytes. |
| Contenido | 288 archivos en ambas, 282 idénticos byte por byte. Se mantienen iOS 15 como mínimo y las seis extensiones arm64. |
| Firma y JIT | Motor embebido SideStore con BloomSign nativo idéntico al de Alpha 3. Permisos XML del host y extensiones iguales a los de referencia, incluidos get-task-allow y la solicitud de RAM+ del host y LiveProcess. Scripts JIT sin cambios. |
| Recursos | Las nueve imágenes reutilizadas pasaron SHA-256 y dimensiones. El catálogo compilado está presente. No se verificó en pantalla. |
| Entorno Intel | Checkout y submódulos aislados, dependencias por SHA-256, herramienta x86_64 reconstruida desde el commit fijado, ldid de MacPorts. Se conservaron los registros por etapa. |
| Limpieza | En un directorio de prueba se eliminaron dos temporales elegibles. Se conservaron archivos recientes, una partida de prueba, una carpeta, un enlace simbólico y un enlace duro. |
| Caché | En un ejecutable macOS con envoltorio de imagen y aviso simulados, 100 consultas consecutivas reutilizaron la misma instancia. Se comprobó la conservación de la imagen visible, el bloqueo de precarga y el vaciado manual. |
| ImageIO y Accelerate/vImage | Mediana de 21 muestras alternadas en Intel con un JPEG sintético de 1800 × 1800 reducido a 720 × 720. ImageIO directo tardó 16.28 ms. La ruta con decodificación RGBA completa y escalado vImage de alta calidad tardó 23.76 ms. Se eligió ImageIO para estas miniaturas. No se midió la calidad perceptual ni se compararon todas las rutas de Accelerate. |

Dos intentos previos corrigieron el orden de argumentos de lipo y la ubicación del código BloomMemory en el verificador. El trabajo final terminó correctamente.

## Efecto esperado y pruebas pendientes

Se espera menos retención al abrir juegos y menos trabajo al cambiar de escritorio. El peso de la IPA y los tiempos en Mac no miden el ahorro de RAM, los FPS ni la estabilidad en iOS.

1. En el mismo iPhone, alternar Alpha 3 y Alpha 4 con el mismo perfil. Registrar RAM al abrir, tras recorrer los tres escritorios y al volver de un juego. Repetir con la misma biblioteca y temperatura.
2. Revisar arrastre, carrusel rápido, portadas verticales, fondos, iconos claros y oscuros, cambios de perfil y reinstalación de APK. Buscar tirones, imágenes viejas o parpadeos.
3. Probar instalación y renovación con BloomSign y SideStore, apertura con JIT, estado de RAM+ y retorno del juego. Confirmar cuenta, pairing, partidas y ajustes.
4. Probar una advertencia de memoria en una sesión de depuración. Revisar el contador, la pausa de precarga y la recuperación del modo gráfico seguro. Comparar el pico de memoria y los fotogramas tardíos con Instruments.

La confirmación en dispositivo es requisito para cerrar Alpha 4.
