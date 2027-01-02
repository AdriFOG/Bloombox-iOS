# BloomBox 5.1 · Fluidez de Minimal (#2)

**Implementado: 100 % del alcance descrito. Probado en iPhone: 0 %.** No se generó IPA.

- **6/10 · Primer cajón:** los iconos en memoria salen enseguida. La lectura o generación de iconos que falten se difiere hasta que cese el movimiento y se escalona en las celdas cargadas. Se retiró el precalentamiento especulativo en el hilo principal.
- **5/10 · Barrido inicial:** una pasada corta en el arranque del proceso, con la entrada de iconos de iOS Home. Cede al arrastrar o abrir el cajón, no espera a la red y respeta Reducir movimiento.
- **5/10 · Noticias al arrancar:** muestra la copia guardada de la fuente actual y comprueba novedades después de tres segundos. Sin copia o al pulsar Actualizar, consulta de inmediato. Una respuesta vacía o un fallo no borra la copia ni impide reintentar al volver a Inicio. Al salir de Inicio o poner la app en segundo plano se cancela la carga; las portadas ya preparadas se conservan. No cambia el flujo de los otros escritorios.

## Validación en el iPhone

Cerrar BloomBox por completo y abrirlo con y sin caché. Probar el cajón inmediatamente y tras el barrido, luego repetir sin reiniciar. Comparar con Reducir movimiento. Revisar que Noticias mantenga la copia en modo avión, que el botón Actualizar no espere y que cambiar de idioma no muestre la copia de otra fuente.
