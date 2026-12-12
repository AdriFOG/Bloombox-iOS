# Verificación en iPhone tras c282aa7

Usar solo un perfil de prueba y archivos sintéticos. No se requieren sesiones, pairing nuevo ni credenciales. Mantener pendientes las fases 4 y 5 hasta la aceptación física.

1. Desde Minimal, comprobar Cambiar interfaz → iOS Home sin mando y el regreso. Probar el área superior con Dynamic Island, VoiceOver, reducir movimiento, el arrastre y la búsqueda. Abrir Ajustes, Privacidad, Apps especiales, Actualizaciones, Tiendas, Módulos, Archivos y cada opción de +. Cancelar la importación.
2. Importar BloomBoxReceiver.ipa como invitada de prueba en iOS 16 o posterior. Solo usa el TXT exacto adjunto, sin guardar su contenido. En Archivos compartir BloomBox.txt desde almacenamiento local y desde iCloud Drive tras descargarlo. Esperar «Copia TXT exacta» una vez por envío, en frío y con la invitada abierta. Comparar el original con el adjunto tras cada envío y tras cancelar desde el selector. La cancelación no debe lanzar ni incrementar el contador. Verificar los textos en ES y EN.
3. Compartir desde Safari el enlace exacto de prueba https://example.org/watch?v=BloomBox%2BTest&t=42#chapter y seleccionar la receptora. Esperar «HTTPS exacto · actividad web» una vez en frío y otra en caliente. Repetir el vídeo público con la invitada original y comprobar el destino, no solo la apertura.
4. Comprobar con la configuración de laboratorio existente el arranque normal y con JIT de una invitada propia compatible, sin cambiar el proveedor ni el firmado. La receptora de enlaces no acredita JIT.

Los tests de escritorio cubren políticas, copias, cancelación y codificación. No emulan el proveedor real de iCloud ni el ciclo de vida de UIKit.
