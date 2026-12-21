# BloomBox 5.1 · Fluidez de Minimal (#2)

**Implementado: 100 % del alcance descrito. Probado en iPhone: 0 %.** No se generó IPA.

- **6/10 · Primer cajón:** la preparación empieza en Inicio mientras está quieto y calienta el caché existente para los iconos iOS de las primeras dos filas (sin apps ocultas). Cede entre iconos y se cancela al arrastrar o al dejar de estar visible. No precarga todo el cajón.
- **5/10 · Barrido inicial:** una pasada corta en el arranque del proceso, con la entrada de iconos de iOS Home. No intercepta gestos ni espera a la red; respeta Reducir movimiento.
- **5/10 · Noticias al arrancar:** muestra la copia guardada para la fuente actual y su última selección, si existe. Comprueba novedades después de tres segundos sin quitar la tarjeta; sin copia o al pulsar Actualizar, consulta de inmediato. Si falla la red o no hay cambios, conserva lo guardado. La actualización diferida se aplica a Minimal, no a los demás launchers.

## Validación en el iPhone

Cerrar BloomBox por completo y abrirlo con y sin caché. Probar el cajón inmediatamente y tras el barrido, luego repetir sin reiniciar. Comparar con Reducir movimiento. Revisar que Noticias mantenga la copia en modo avión, que el botón Actualizar no espere y que cambiar de idioma no muestre la copia de otra fuente.
