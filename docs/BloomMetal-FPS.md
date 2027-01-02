# BloomMetal 5.3 · FPS del laboratorio

## Uso

En Módulos → BloomMetal → FPS del laboratorio, activa el HUD del perfil, elige un objetivo y pulsa **Iniciar · 30 s**. También está en BloomMetal Lab → Prueba dinámica de FPS, accesible desde la previsualización del contenedor. La preferencia local viene apagada. Guardarla no inicia otra sesión. Las muestras estáticas siguen disponibles.

Solo se mide una escena propia de 320 × 192. El disco cruza una barra fija. La GPU genera color, profundidad y movimiento a partir de la posición de la escena. Los modos emparejados requieren SDK y sistema compatibles con MetalFX Frame Interpolation, soporte declarado por el dispositivo y creación correcta del interpolador. Si falla, prueba el modo nativo. La prueba no cambia el controlador de RetroArch. El aspecto de Ib con Metal no demuestra interpolación. Las apps sin adaptador indican «No disponible».

## Qué mide

| Lectura | Origen |
| --- | --- |
| Nativos, cian | Imágenes originales con presentación confirmada |
| Generados, naranja | Salidas de interpolación con presentación confirmada |
| Total, verde | Nativos + generados + repeticiones explícitamente presentadas |
| Simulación | Avances de la escena enviados a render |
| Renderizados e interpolados por GPU | Trabajo completado sin error. El calentamiento puede producir un original antes de mostrarlo |
| Descartados | Presentación con tiempo cero. Un error de GPU interrumpe la sesión |
| Intermedios omitidos | El siguiente original tuvo prioridad antes de enviar el intermedio |
| Sin confirmar | Tiempos inválidos, marcas duplicadas o envíos todavía pendientes al revisar tras 1,5 s |

Cada envío a pantalla recibe un número creciente en el adaptador y el UUID de sesión. [addPresentedHandler](https://developer.apple.com/documentation/metal/mtldrawable/addpresentedhandler(_:)) entrega el [presentedTime](https://developer.apple.com/documentation/metal/mtldrawable/presentedtime) del drawable. Al terminar se invalidan los envíos pendientes. Un callback antiguo o repetido no suma. La imagen mantenida sin otra presentación tampoco suma.

El HUD se renueva como máximo dos veces por segundo con una ventana móvil de un segundo retrasada 100 ms para absorber variaciones en la entrega. Los callbacks muy tardíos pueden quedar fuera de una ventana ya publicada. Sin confirmaciones se muestran guiones. La cadencia observada es el inverso del intervalo medio entre presentaciones distintas. No revela los refrescos físicos del panel. La latencia media nativa va del paso de simulación a la presentación de ese original, incluida la espera del siguiente paso en modo emparejado. No mide la respuesta táctil ni el tiempo hasta emitir luz.

El adaptador usa una cola, dos envíos GPU en vuelo como máximo y ninguna lectura de píxeles en vivo. La frecuencia solicitada a MTKView solo programa el trabajo. LiveContainer/Info.plist ya habilita CADisableMinimumFrameDurationOnPhone. iOS puede limitar la frecuencia efectiva. En modo emparejado se puede gastar GPU en intermedios que no llegan a presentarse.

## Pruebas

Ejecutar `python3 Tests/bloommetal/run.py` desde la raíz. Verifica sintaxis, enlaces de entrada por inspección de código, aislamiento, recuperación, escena, contabilidad y planificación en Swift. Casos deterministas tras el calentamiento, sin pérdidas adicionales:

| Objetivo | Oportunidades simuladas/s | Nativos | Generados | Repetidos | Total |
| --- | ---: | ---: | ---: | ---: | ---: |
| 30 → 60 | 60 | 30 | 30 | 0 | 60 |
| 60 → 120 | 120 | 60 | 60 | 0 | 120 |
| 60 → 120 limitado | 60 | 60 | 0 | 0 | 60 |
| 30 + 30 repetidos | 60 | 30 | 0 | 30 | 60 |

Son datos sintéticos. En un Mac Apple silicon con Xcode 26 o posterior, `python3 Tests/bloommetal/run.py --apple` añade la comprobación de tipos de los motores y adaptador para iOS, y una prueba de render fuera de pantalla para macOS. No valida SwiftUI completa ni presentaciones físicas.

### QA pendiente en iPhone 14 Pro, iOS 27.0

1. Con Instruments, comprobar que abrir el módulo con HUD apagado y navegar fuera no deja un bucle de render dinámico. Comprobar que el perfil B sigue apagado al activar A.
2. Entrar por ambas rutas. Probar 60 nativos y 30 + 30 repetidos. Exigir cero generados en ambos. En cada ventana comprobar la suma del total y que rotar no deforma el patrón.
3. Si MetalFX está disponible, comparar 30 → 60 y 60 → 120 con y sin Limitar frecuencia de fotogramas. Contrastar las marcas con Metal System Trace durante tres sesiones por modo. Registrar intervalos, latencia nativa, descartes, omisiones, estado térmico y energía. Aceptar 120 presentados únicamente si lo sustentan las marcas. Revisar contornos y oclusión del disco.
4. Detener, volver a iniciar y salir a segundo plano durante preparación y reproducción. No deben reaparecer cifras anteriores. Comprobar cierre a los 30 s, cambio de perfil, ahorro de energía, Reducir movimiento, aviso de memoria y estado térmico superior a normal. Ninguna reanudación automática. Tras aviso de memoria volver a abrir la vista. Tras cierre abrupto usar Rearmar laboratorio.
5. Verificar que las muestras estáticas siguen funcionando y RetroArch y demás invitados sin adaptador indican «No disponible». Ningún cambio de partida, reloj, audio ni configuración del invitado.
