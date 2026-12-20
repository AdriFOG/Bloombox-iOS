# BloomBox 5.0: probar la traza de una invitada

Este prototipo no instala un capturador dentro de la invitada. Lee un reporte
.ips guardado por iOS si el PID y la hora coinciden con el cierre observado.
No afirma que el código de la invitada causó el fallo solo porque esa invitada
estaba abierta. Muestra los primeros marcos del hilo indicado por iOS.
Las direcciones son desplazamientos relativos a la imagen; el UUID identifica
el binario para buscar sus símbolos. El portapapeles no incluye nombres
arbitrarios, símbolos, rutas ni texto libre del reporte.

## Prueba local, sin IPA

Ejecutar Tests/guest-crash/run.sh con Swift. La muestra sintética simula
dos hilos: solo el segundo tiene el marco probeCrashHere(), su UUID y su
desplazamiento. También verifica rechazos por PID distinto, hora lejana,
hilo contradictorio e informes de memoria sin traza.

## Recorrido probado en iPhone por el mantenedor

1. Abrir en una multiventana una invitada de prueba propia con un botón que
   invoque una función conocida que termine con fatalError.
2. Pulsarlo. Sin reiniciar la invitada, buscar el .ips del proceso invitado en
   Ajustes → Privacidad y seguridad → Análisis y mejoras → Datos del análisis.
   Guardar el reporte en Archivos. Si no aparece al momento, esperar o extraerlo
   con Xcode/Dispositivos. No confundirlo con el del proceso principal.
3. Volver a la tarjeta de Bloom e importar el archivo. Verificar la señal y los
   marcos con el reporte original; si no hay símbolos, cotejar UUID y offset
   con el binario/dSYM correspondiente. Verificar también «Copiar log».
4. Repetir con un reporte de otra invitada, de una sesión anterior y con un
   cierre intencional. Ninguno debe aparecer como fallo confirmado.
5. Repetir en ventana de iOS y flotante. Verificar que Reiniciar y Volver al
   inicio conserven su comportamiento.

La muestra sintética no valida el formato real de cada versión de iOS.
Sin reporte válido o si iOS termina el proceso por memoria sin guardar el
hilo de fallo, BloomBox no puede mostrar la función exacta. La recuperación
automática se probó en el iPhone del mantenedor.
