# BloomMetal 5.3 · Laboratorio experimental

Base estable [v5.2.0](https://github.com/AdriFOG/Bloombox-iOS/commit/1a74caf3c4835cbd2bde9883b0360007faf1294b). Código y pruebas de este inventario en [6e09651e4b4767d7e0af1ec1af5b08ed8f41c240](https://github.com/AdriFOG/Bloombox-iOS/commit/6e09651e4b4767d7e0af1ec1af5b08ed8f41c240). Rama aislada `feature/bloombox-5.3-bloommetal`. No se cambia la versión comercial ni la configuración de compilación.

Este documento describe las muestras estáticas originales. La [prueba dinámica de FPS](BloomMetal-FPS.md) tiene controles y validación independientes.

## Qué se puede probar

1. Abrir Módulos → BloomMetal → BloomMetal Lab. El estado inicial es Desactivado. Al entrar se consultan las capacidades de la GPU. Solo «Generar muestra» envía trabajo al motor.
2. Elegir la orientación del patrón y un filtro. Comparar la salida con la referencia. El laboratorio usa imágenes fijas, sin animaciones, temporizadores, lectura de pantalla ni acceso a apps invitadas.
3. En los ajustes de una app visible y desbloqueada, abrir BloomMetal → contenedor. La preferencia preselecciona la próxima vista previa en ese contexto. No activa efectos al lanzar. Restablecer borra el valor local. La identidad incluye perfil, ámbito compartido o privado, instalación, versión, fecha disponible y carpeta. No se crea ningún contenedor.
4. Para RetroArch, el ID y esquema conocidos habilitan una guía específica. No acreditan el driver, núcleo o versión real. Módulos también ofrece instrucciones generales. La selección de guía es local y manual. BloomBox no lee ni escribe el archivo de configuración del invitado.

## Alcance técnico

| Componente | Estado |
|---|---|
| Política, perfil local, exclusión entre ventanas y rearme | Implementados y probados con Swift/Foundation |
| Escena de prueba y error RGB | Implementados y probados en CPU en ambas orientaciones |
| Módulos clásico y BloomControl, ajustes de app | Conectados. Análisis sintáctico y pruebas de rutas. Falta compilar y navegar en iOS |
| Filtros Metal nearest, bilineal y nitidez | Kernel propio bajo demanda. Pendiente de validación del compilador Metal y GPU |
| MetalFX Spatial, Temporal y Frame Interpolation | Rutas experimentales aisladas. Solo análisis sintáctico en Linux. Pendientes de verificación SDK/GPU |
| RetroArch | Guía de Metal, escalado y presets Slang. Sin escritura, automatización del driver ni acceso al framebuffer |
| Procesamiento de juegos, ProMotion continuo, latencia, temperatura y batería | Pendientes de un adaptador gráfico autorizado y medidas físicas |

La carpeta `LiveContainerSwiftUI/BloomMetal` pertenece al grupo sincronizado de Xcode. El target SwiftUI de la base usa iOS 16. La interpolación se condiciona a compilador Swift 6.2 o posterior, SDK compatible e iOS 26 o posterior. Cada efecto consulta su propia API de soporte. La familia de GPU por sí sola no garantiza que los formatos, la escala o la memoria sean válidos.

- `BloomMetalPolicy.swift` solo admite `ownScene` para renderizar. `retroArchGuide` se limita a documentación y el resto de invitados siguen la ruta original. El núcleo de lanzamiento, los launchers, el reloj de emulación y el audio quedan intactos.
- `BloomMetalScene.swift` genera planos a Z 8, 3 y 2, cámara fija, proyección de perspectiva con FOV vertical de 60°, near 0,1 y far 20. Un disco avanza ocho píxeles por paso detrás de un poste. El vector del disco apunta al píxel anterior (−8, 0) y los otros planos permanecen quietos. El movimiento excluye jitter.
- `BloomMetalRenderer.swift` limita la entrada a 320 × 192 o 192 × 320 y la salida a 2× por eje como máximo. La ruta espacial recibe color perceptual antialiasado. La temporal usa cuatro muestras con jitter, color lineal cuantizado, exposición unitaria, profundidad R32Float y movimiento RG16Float. Se reinicia el historial por prueba. La interpolación usa dos entradas reales, un paso de simulación de 1/60 s y una salida intermedia. El primer envío reinicia historia y se descarta. No hay HUD en las entradas.
- `BloomMetalLab.swift` muestra cantidades por prueba, no FPS. La referencia se calcula fuera del recuento de entradas. Para interpolación se compara contra un render independiente en t = 0,5. El error absoluto medio excluye alfa y se expresa en niveles RGB de 0 a 255. No demuestra por sí solo calidad en bordes u oclusiones. Las esperas y la lectura CPU se hacen fuera del hilo de interfaz y son exclusivas de la prueba estática. No reutilizar este diseño de lectura para juego continuo.

### Recuperación

Solo se admite una prueba local simultánea por proceso. El marcador pendiente impide repetir automáticamente una prueba interrumpida. Tras un fallo, abrir el laboratorio, rearmarlo y empezar por bilineal. El rearme nunca cancela el propietario de otra prueba. UserDefaults es persistencia de mejor esfuerzo ante un cierre abrupto. No existe un arranque automático de GPU. Con estado térmico grave o crítico se omiten las pruebas. En estado fair o con ahorro de energía solo se permiten nearest y bilineal. Se comprueba también el uso de memoria de GPU respecto al presupuesto recomendado, si está disponible. Al salir, perder actividad o recibir un aviso de memoria se cancela el trabajo pendiente y se descarta la imagen. Un comando enviado puede terminar antes de la cancelación. No hay garantía contra un error fatal del controlador o falta de memoria.

## Validación reproducible sin CI

Desde la raíz, con Swift instalado y un directorio temporal escribible, ejecutar

```sh
python3 Tests/bloommetal/run.py
python3 Tests/bloom-control/run.py
python3 Tests/special-apps/test_contract.py
```

En Linux x86_64 con Swift 6.1.2 se ejecutaron esas pruebas y las suites de Foundation de `Tests/orientation-tests`, `Tests/emulator-hub/retroarch-library` (42 comprobaciones) y `Tests/emulator-hub/rpg-legacy`. La prueba de BloomControl sigue el conteo real de ContainerGuard en LiveContainerHomeAdapter. La comprobación sintáctica incluye la rama de interpolación aunque el compilador local sea anterior a 6.2.

En un Mac Apple silicon con Xcode 26 actualizado se puede ejecutar `python3 Tests/bloommetal/run.py --apple`. Añade comprobación de tipos de las APIs del motor para iOS y una prueba de consola macOS con la GPU local. Indica efectos omitidos y comprueba dimensiones, recuentos y correspondencia exacta de nearest. No genera IPA. Esta ruta queda pendiente. Tampoco cubre por sí sola la integración SwiftUI completa.

## QA en iPhone 14 Pro, A16, iOS 27.0

Antes de distribuir, verificar con una compilación autorizada del target y Metal API Validation. Registrar versión de SO, SDK, dispositivo, alimentación, brillo, orientación y estado térmico.

- [ ] Abrir las dos rutas de Módulos y ajustes de app. Comprobar idioma, VoiceOver, texto grande, Reducir movimiento y rotación. Fuera del laboratorio no debe haber timers, comandos Metal ni buffers adicionales de BloomMetal.
- [ ] Cambiar perfil, contenedor, copia y versión. Comprobar que no se cruzan valores y que ocultar o bloquear la app impide editar. Verificar que una visita a ajustes no crea carpetas y que restablecer no cambia datos del juego.
- [ ] Repetir cada prueba en las dos orientaciones. Nearest debe duplicar cada píxel en un bloque 2 × 2. Comprobar cambio de detalle, halos y nitidez al alternar filtros. Spatial y Temporal deben duplicar dimensiones. Temporal debe indicar cuatro entradas y ninguna imagen generada.
- [ ] Interpolación debe mostrar dos entradas, una imagen generada y dimensiones originales. El disco debe estar centrado, el poste inmóvil y el fondo estable. Comparar el error con el de usar directamente cada extremo. Inspeccionar contornos y desoclusiones. No promover el efecto si hay salida negra, repetida, pérdida de geometría o errores de validación.
- [ ] Alternar primer plano, avisos de memoria y dos ventanas. Interrumpir una prueba y verificar que no se repita al volver. Repetir veinte veces y revisar con Instruments que no haya crecimiento sostenido de memoria. Confirmar que una condición de bajo consumo omite los efectos costosos.
- [ ] En RetroArch registrar el controlador inicial, cambiarlo solo en su menú si ofrece Metal y reiniciar. Probar mGBA y Gambatte con contenido autorizado y un preset local. Comprobar el driver tras abrir cada núcleo. Respetar los cambios a GL/Vulkan, conservar la cadencia, las partidas y el audio. Probar apertura fría y caliente, revocación de permisos y vuelta al controlador anterior.

### Antes de considerar renderizado continuo

Exigir una interfaz explícita del motor que declare propiedad y vida útil de texturas, sincronización, tamaño efectivo, espacio de color y datos temporales. Sin esos datos se mantiene la salida original. No usar la mera presencia de CAMetalLayer como prueba. El contrato actual de lanzamiento de RetroArch solo transmite contenido y núcleo. No añadir parámetros inventados.

En una integración propia futura, medir tres pasadas A/B de 20–30 minutos con la misma escena y temperatura inicial. Contabilizar por separado pasos de simulación, renders reales, generados, repetidos, descartados y presentaciones efectivas con presentedTime. Para 60 → 120 exigir 60 reales sostenidos, menos de 1 % de plazos perdidos a frecuencia efectiva compatible y latencia añadida objetivo ≤ 16,7 ms. Comparar energía con un límite experimental de +15 %. Exigir sobrecoste inactivo inferior al 1 % y ahorro GPU neto ≥ 15 % antes de recomendar el reescalado para rendimiento. Son umbrales propuestos, sin medidas físicas todavía.

### Fuentes

- [Tablas de Metal](https://developer.apple.com/metal/Metal-Feature-Set-Tables.pdf) y [reescalado MetalFX](https://developer.apple.com/videos/play/wwdc2022/10103/).
- [Interpolación MetalFX](https://developer.apple.com/documentation/metalfx/interpolating-frames-with-metalfx) y [presentación y HUD](https://developer.apple.com/videos/play/wwdc2025/211/).
- [Shaders RetroArch](https://docs.libretro.com/guides/shaders/), [URL de iOS](https://github.com/libretro/RetroArch/blob/95cdf26ee2051e2f49c7f9c5770f8938b453000e/ui/drivers/ui_cocoatouch.m#L1452-L1478) e [interfaz de núcleos Metal](https://github.com/libretro/RetroArch/blob/95cdf26ee2051e2f49c7f9c5770f8938b453000e/libretro-common/include/libretro_metal.h#L37-L115).
