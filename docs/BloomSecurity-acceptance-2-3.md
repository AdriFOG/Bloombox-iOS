# Fases 2/3: marcado conservador y aceptación pendiente

Base: 95709ca2e988466891acf7d685a7a277e44be0cf. Solo rama de integración.

## Código entregado

Se implementó la alternativa conservadora autorizada: **marcar pendiente sin leer ni modificar credenciales**. El lanzamiento real de invitadas registra una revisión después de resolver el perfil y antes de entregarle ejecución. Ajustes de la app → «Revisión del llavero» → «Registrar revisión pendiente» permite hacerlo explícitamente y muestra éxito/error. SideStore queda excluido.

Cada reporte contiene versión, bundle ID, ámbito privado/compartido, carpeta, grupo y motivos. No contiene datos de llavero, contraseñas, claves ni tokens. Se guarda en Application Support/BloomBoxKeychainReview-v1, con nombre hash de ámbito/ruta de app/bundle; JSON ordenado, escritura atómica, protección completa y permisos 0600. Repetir el mismo inventario no reescribe el archivo. Si no puede persistirse durante lanzamiento, se propaga el error antes de ejecutar la invitada; no se simula éxito.

Todos los contenedores conservan `pending-human-review`, `global-ownership-unverified` e `item-exportability-unverified`. Según metadatos se añaden propietario inválido, grupo inválido, grupo repetido dentro de la app o carpeta duplicada. No se afirma unicidad global por observar una sola app. La UI muestra estado de revisión, nunca «migrado».

No se encontró una ruta actual que pruebe simultáneamente propietario único y migrabilidad de **todos** los registros del grupo por APIs públicas. Las claves no exportables y registros antiguos sin marcador no pueden atribuirse/cambiarse automáticamente con seguridad. No se reutilizó el exportador parcial de contraseñas para cambiar grupos. Los índices, credenciales originales y restricciones de ejecución quedan intactos. El reporte es informativo, no una nueva autorización ni barrera frente a código con acceso al host.

Revisión humana: correlacionar carpeta/bundle/grupo del reporte con el inventario autorizado de todas las instalaciones privadas/compartidas, identificar colisiones y claves no exportables con fixtures en un dispositivo de prueba. No proporcionar secretos en un chat ni modificar índices manualmente. Hasta resolver cada caso, mantenerlo pendiente; no copiar ni borrar credenciales ambiguas.

## Evidencia automatizada

- PASS local: `test_keychain_review.py` (contrato estático de puntos de entrada, razones y ausencia de llamadas a Security/mutaciones de grupos).
- PASS local: `test_staging.py` (copiador C de producción ejecutado con archivos ficticios y controles estáticos de ciclo de vida).
- PASS local: `test_portable.py`, `test_bridge.py` y `test_routing.py` existentes, diff sin errores y sintaxis shell.
- Añadidos tests Swift de revisión determinista, persistencia idempotente, separación de ámbitos y resolución/lectura de bookmark de staging. **No ejecutados**: entorno Linux sin Swift/Xcode. Los tests de UI, NSFileCoordinator y File Protection tampoco se ejecutaron.

El workflow conocido conserva los gates de fase y la comprobación de entradas del firmador. Commits de trabajo con `[skip ci]`. No se lanzó build: no hay macOS local y no se ha podido confirmar capacidad de almacenamiento/facturación sin gasto adicional; hubo un aviso previo de almacenamiento. No hay IPA nueva que acredite estos cambios.

## Protocolo exacto para Adri, cuando exista IPA del SHA final

Usar solo apps/perfiles y archivos ficticios. Registrar SHA instalado, versión iOS y resultado por paso.

1. Instalar la IPA correspondiente; abrir dos apps de prueba con dos perfiles cada una. En ajustes de cada app pulsar «Registrar revisión pendiente»: debe mostrar pendiente, sin cambiar grupo ni cerrar sesiones existentes. Repetir: mismo reporte/metadatos, ninguna migración anunciada.
2. Conservar fixtures de llavero conocidos en cada perfil, reiniciar y comprobar que siguen accesibles. No probar acceso a credenciales reales de otra app. Si aparece error, detener la aceptación y conservar estado para revisión.
3. En Safari compartir un enlace HTTPS y uno HTTP hacia una invitada: debe recibir el enlace original, sin copiarlo como archivo.
4. En Archivos crear `fixture.txt` con texto conocido y compartirlo a una invitada. Debe abrir la copia con esos bytes. Editar luego el original: la copia entregada no debe cambiar. Verificar que el original conserva sus datos y ubicación.
5. Repetir con un archivo iCloud descargado y otro solo en la nube. Esperar coordinación o error explícito recuperable; nunca apertura silenciosa de una ruta inválida. Comprobar que el original no se mueve ni borra.
6. Compartir el fixture y cancelar antes de abrir: la copia no entregada debe eliminarse. Repetir cancelando durante una copia grande; verificar limpieza al terminar la operación. No esperar cancelación instantánea del copiador síncrono.
7. Compartir una IPA de prueba autorizada mediante «instalar» y un archivo mediante SideStore/invitada. Confirmar resolución del bookmark y lectura después de cerrar la extensión; el destino debe estar bajo BloomBoxShare-v1, no en el proveedor.
8. Mantener una copia entregada menos de 24 h: debe seguir disponible si iOS no ha purgado el caché. Tras 24 h iniciar otra compartición: debe limpiarse la copia antigua, sin borrar originales ni carpetas ajenas. No se promete borrado automático si no se vuelve a compartir.
9. Bloquear/desbloquear el iPhone y comprobar error/reintento de acceso protegido; no debe recurrir al original como fallback. Probar archivos no admitidos/directorios con fixtures inocuos.
10. Confirmar que JIT universal y custom legítimo, TweakStore y Ajustes siguen funcionando. Estos cambios no alteran el worker ni las reglas JIT.

Las fases **no están aceptadas como completas** hasta ejecutar tests nativos/IPA y este protocolo. La alternativa de marcado está implementada; la migración efectiva de casos no verificables permanece pendiente de revisión humana y diseño transaccional.
