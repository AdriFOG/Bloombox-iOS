# RetroArch Metal · EasyRPG / BloomMetal

Parche experimental de código fuente para [RetroArch 95cdf26ee205](https://github.com/libretro/RetroArch/blob/95cdf26ee2051e2f49c7f9c5770f8938b453000e/gfx/drivers/metal.m). Se instala en una copia de desarrollo independiente. La IPA oficial, los datos de usuario y BloomBox quedan intactos. El indicador aparece dentro de RetroArch. El HUD propio de BloomBox sigue sin recibir telemetría de invitados.

| Variante | Activación | Salida |
| --- | --- | --- |
| Contador | Controlador Metal, OSD y Mostrar estadísticas | Nativos, repeticiones, generados, total, descartes, sin confirmar y tiempo de envío a presentación |
| Prueba VideoToolbox | Además, parche opcional, SDK y sistema iOS 26+, argumento de lanzamiento `-BloomMetalVT` | Dos interpolaciones experimentales fuera de pantalla si se admite la escena. Nunca se presentan |
| Presentación de intermedios en el juego | Pendiente | G permanece en cero en ambas variantes |

## Reproducción

Desde esta carpeta, con Git, Python 3 y compilador C11. La revisión es obligatoria. No aplicar a versiones anteriores de RetroArch.

```sh
PIN=95cdf26ee2051e2f49c7f9c5770f8938b453000e
RA="$(mktemp -d)/RetroArch"
git init -q "$RA"
git -C "$RA" fetch --depth=1 --no-tags https://github.com/libretro/RetroArch.git "$PIN"
git -C "$RA" checkout --detach FETCH_HEAD
python3 verify.py "$RA"
python3 verify.py --vt "$RA"
```

Las comprobaciones anteriores parchan un directorio temporal. En Mac, antes de aplicar, ejecutar también `python3 verify.py --apple "$RA"` y `python3 verify.py --apple --vt "$RA"`. Son comprobaciones de tipos de los encabezados contra el SDK de iPhone, sin construir una app. Elegir **una** instalación para cada copia limpia.

```sh
python3 verify.py --apply "$RA"       # solo contador
# o, en otra copia limpia
python3 verify.py --vt --apply "$RA"  # contador + diagnóstico de interpolación
```

El instalador requiere el directorio raíz de la revisión exacta, comprueba el árbol limpio, prueba los parches y copia las cabeceras a gfx/drivers. Para retirar la variante, volver a construir desde una copia nueva del commit sin parches. Para desactivar el contador basta con apagar Estadísticas. Quitar el argumento de lanzamiento desactiva la toma de muestras incluso con Estadísticas.

### Compilación local posterior en Mac

1. Conservar cada variante separada. La variante VT añade un campo interno a video_frame_info_t para transportar la opción VRR al hilo de vídeo. Hacer una compilación limpia de todas las unidades. No mezclar objetos de variantes.
2. Abrir `pkg/apple/RetroArch_iOS13.xcodeproj`, esquema **RetroArch iOS Debug**, destino iPhone y equipo propio. Usar identificador nuevo, revisar identificadores de extensiones, grupos y entitlements para que no compartan el contenedor de la app oficial. No usar credenciales ni configuración de firma del CI de terceros. [BaseConfig.xcconfig](https://github.com/libretro/RetroArch/blob/95cdf26ee2051e2f49c7f9c5770f8938b453000e/pkg/apple/BaseConfig.xcconfig) activa ARC, Metal, CoreMedia y VideoToolbox. [griffin_objc.m](https://github.com/libretro/RetroArch/blob/95cdf26ee2051e2f49c7f9c5770f8938b453000e/griffin/griffin_objc.m#L83) incluye el controlador. Las cabeceras se importan desde el parche.
3. Preparar un núcleo EasyRPG libretro arm64 para iOS de origen autorizado y revisión registrada. Verificar licencia y dependencias. El [script del proyecto](https://github.com/libretro/RetroArch/blob/95cdf26ee2051e2f49c7f9c5770f8938b453000e/pkg/apple/make-frameworks.sh#L129) busca archivos locales `*libretro*.dylib` en `pkg/apple/iOS/modules/` y prepara frameworks para la firma. No se incluye núcleo, juego, clave ni perfil. Usar una copia de prueba autorizada de Ib, guardados nuevos y sincronización externa desactivada.
4. En la variante opcional añadir `-BloomMetalVT` en **Run → Arguments Passed On Launch**. Ejecutar localmente con Xcode. Si se prueba desde una instalación sin ese argumento, solo se obtiene el contador. No hay control remoto desde BloomBox.
5. Elegir **Ajustes → Controladores → Vídeo → Metal** y reiniciar RetroArch. Activar las notificaciones en pantalla con fuente y, en su visibilidad, **Mostrar estadísticas**. [La opción](https://github.com/libretro/RetroArch/blob/95cdf26ee2051e2f49c7f9c5770f8938b453000e/settings/settings_def_notification_views.h#L32-L35) es `statistics_show`, apagada [de origen](https://github.com/libretro/RetroArch/blob/95cdf26ee2051e2f49c7f9c5770f8938b453000e/config.def.h#L1651). El contador tradicional de FPS es otro ajuste. Volver al contenido y esperar al menos dos segundos. Para pixel art usar escala entera, filtrado bilineal apagado, sin preset y sin cambiar la proporción original.
6. Para la prueba VT seleccionar SDR, sincronización vertical, intervalo 1, sin VRR, vídeo adaptativo, subframes, BFI, pausa, cámara lenta, avance rápido, capturas GPU, varias vistas ni presentación temporizada en otro hilo. El primer lote requiere tres entradas nativas consecutivas. Un salto, repetición o modo incompatible puede cancelar la toma hasta que se vuelva a entrar desde el menú.

## Cómo leer Estadísticas

[metal_frame](https://github.com/libretro/RetroArch/blob/95cdf26ee2051e2f49c7f9c5770f8938b453000e/gfx/drivers/metal.m#L10234-L10337) ya reenvía la imagen con NULL para subframes e intervalos múltiples. [renderFrame](https://github.com/libretro/RetroArch/blob/95cdf26ee2051e2f49c7f9c5770f8938b453000e/gfx/drivers/metal.m#L7276-L7350) conoce la procedencia antes de subir píxeles. Se identifica una repetición por ausencia de nueva fuente, indicador frame_repeat, subframe, mismo frameCount o identidad no nula frame_pixels_id repetida. Un búfer nuevo con píxeles visualmente iguales cuenta como nueva entrega. No se deduce el número de pasos internos de EasyRPG, ni se comparan imágenes para calcular FPS.

[Antes de programar la presentación](https://github.com/libretro/RetroArch/blob/95cdf26ee2051e2f49c7f9c5770f8938b453000e/gfx/drivers/metal.m#L4170-L4205) se asocia un número creciente al drawable. Un bloque adicional retiene solo la sesión y ese número. El bloque original de RetroArch mantiene su reloj. Los cambios de tamaño, menú, pausa, HDR, BFI, vistas incompatibles, fin del contexto o desactivación separan sesiones. Un callback tardío de la anterior no puede incrementar la siguiente. La sesión sincroniza el registro y las lecturas. No se lee el drawable ni se conserva el puntero del núcleo.

- **N** son originales confirmados, **R** son reenvíos confirmados, **G** se reserva para intermedios efectivamente presentados. **Total = N + R + G**. Mantener una imagen durante más de un refresco sin otro envío no suma.
- **D** indica [presentedTime](https://developer.apple.com/documentation/metal/mtldrawable/presentedtime) cero. **?** indica tiempo incoherente, sello duplicado o envío sin confirmación tras 1,5 s. Si falta el drawable no hay envío que contar. Los descartes previos al controlador no son observables aquí.
- Ventana de 1 s, margen de 100 ms y actualización del texto como máximo dos veces por segundo mientras se dibuja. Los callbacks muy tardíos pueden faltar en una ventana ya publicada. Sin muestras válidas o por desbordamiento se muestran guiones. El registro acotado tiene 512 entradas. La latencia media comienza al registrar el envío y termina al presentarse. No equivale a latencia táctil, tiempo de simulación ni Hz físicos del panel.

## Interpolación de color

[EasyRPG Player](https://github.com/EasyRPG/Player/blob/49822362ff4fa3c9cae17d52625fdd8096e83498/src/platform/libretro/ui.cpp#L105-L111) entrega píxeles y pitch. Esa revisión solicita [XRGB8888](https://github.com/EasyRPG/Player/blob/49822362ff4fa3c9cae17d52625fdd8096e83498/src/platform/libretro/ui.cpp#L440-L447). La versión del núcleo instalado en el iPhone no se ha identificado. El adaptador también acepta RGB565. Nunca toca el compuesto HDR final de las [líneas 7580 y siguientes](https://github.com/libretro/RetroArch/blob/95cdf26ee2051e2f49c7f9c5770f8938b453000e/gfx/drivers/metal.m#L7577-L7601).

La variante VT copia exclusivamente las filas útiles en la llamada de software, antes de la subida y del OSD. Máximo 1280 por eje y 921 600 píxeles, pitch de hasta 16 KiB, intervalos observados de 4 a 100 ms. Rechaza bajo consumo y estado térmico distinto de nominal. Los tiempos son de llegada al controlador. La copia tiene coste de CPU en esos tres envíos. No hay espera de GPU en el hilo de vídeo.

Un trabajador solicita [VTLowLatencyFrameInterpolationConfiguration](https://developer.apple.com/documentation/videotoolbox/vtlowlatencyframeinterpolationconfiguration) con un intermedio. Comprueba soporte, dimensiones máximas y número de píxeles cuando el SDK y sistema permiten la consulta de iOS 27, formato anunciado y atributos resueltos de ambos pools. Prueba BGRA, 420v y 420f SDR BT.709 con validación de planos, pasos y dimensiones. El submuestreo 4:2:0 puede suavizar bordes cromáticos. El tamaño nativo del juego puede no ser admitido. No se reescala para sortear el rechazo.

Cada operación usa [dos fuentes y fase 0,5](https://developer.apple.com/documentation/videotoolbox/vtlowlatencyframeinterpolationparameters), primero A/B y después B/C. Los wrappers conservan las fuentes y destinos hasta el callback. Hay un único lote en curso y una operación a la vez. Cancelar descarta la prueba y deja terminar la operación pendiente. No se recicla ni muestra un destino en vuelo. No se suministran vectores ficticios ni se mezclan imágenes manualmente. [Apple describe la API para vídeo de baja latencia](https://developer.apple.com/videos/play/wwdc2025/300/).

**VT offscreen** indica formato, preparación de sesión y tiempos de la primera y segunda solicitud en ms. Una segunda muestra no demuestra rendimiento sostenido. La confirmación del procesador tampoco prueba calidad visual ni presentación. Sin soporte, ante error o cancelación continúa el camino original. La variante no altera audio, entrada, reloj de emulación ni el orden de presentación.

### Antes de presentar intermedios

Se necesita un presentador independiente que preserve la vida de cada fuente, componga el OSD después del intermedio y conozca los plazos reales. Para mostrar A, A/B, B se debe esperar a B antes de calcular A/B. Medir el coste de retener A, la cola y el desfase audiovisual. Descartar candidatos tardíos, priorizar originales y marcar G solo al enviar un destino VT válido que después reciba confirmación. Reutilizar el bucle de duplicados o llamar otra vez al núcleo cambiaría la semántica. Ninguna de estas rutas se activa aquí. MetalFX Spatial queda fuera del controlador hasta validar formatos y usos de textura, dimensiones, sincronización y calidad frente a nearest entero. Se conserva el laboratorio estático de BloomBox.

## Verificación y distribución

Pruebas locales en Linux sobre la revisión fijada con las dos variantes aplicadas, comprobación de entradas en fuentes, pruebas C11 de callbacks, 30+30, 60+60, caídas, repeticiones, reconexión, límites y color. Pruebas C con ASan/UBSan, sin LeakSanitizer. Análisis sintáctico parcial de Objective-C con declaraciones de prueba. Pendientes los tipos del SDK de Apple, la compilación completa, Metal, VT y la interacción física.

En iPhone 14 Pro iOS 27.0 comparar tres sesiones por variante y una base limpia con el mismo núcleo y escena de Ib. Contrastar 30 s de actividad con Metal System Trace a ProMotion y límite de 60 Hz. Verificar la suma, G cero y aumento de R con reenvíos reales. Probar pausa, menú, cambio de orientación/tamaño, reinicio, ahorro de energía y retorno al juego. No aceptar corrupción de píxeles, texto, audio o controles. Evaluar memoria, tiempo de CPU de las tres copias, estado térmico y percentiles de presentación. Como umbral inicial, exigir menos de 1 % de sobrecoste con Estadísticas desactivadas. Para una futura salida a 120 exigir intervalos confirmados cercanos a 8,33 ms, menos del 1 % de plazos perdidos y medir latencia adicional y artefactos en texto, desplazamientos y cortes. Son criterios propuestos sin mediciones de dispositivo.

**Licencia y procedencia.** Modificación experimental de 2026-12-27. Este directorio independiente usa GPL-3.0-or-later, conforme al [encabezado original de Stuart Carnie y RetroArch](https://github.com/libretro/RetroArch/blob/95cdf26ee2051e2f49c7f9c5770f8938b453000e/gfx/drivers/metal.m#L1-L15). Se incluye [COPYING](COPYING) sin cambios. Conservar todos los avisos de RetroArch y colaboradores. No enlazar estos archivos con el ejecutable de BloomBox. Para distribuir una variante separada se necesita autorización adicional, identificación claramente diferenciada, firma y aprovisionamiento válidos, revisión de las licencias de cada núcleo, activo y biblioteca, y un canal compatible con GPL. Proporcionar a los destinatarios el código fuente correspondiente completo de la versión binaria, cambios fechados, instrucciones, scripts, licencias e información de instalación aplicable. No basta con este parche o un enlace a la rama actual. No empaquetar Ib ni partidas. No se ha creado un fork, IPA o publicación.
