# Staging protegido de Share Extension

Base: c0a568d490ef3da6a00b92df6df281fe434bf2e4. Rama de integración únicamente.

## Implementado

El loader real conserva enlaces web y entrega una copia para archivos. La copia reside en `Library/Caches/BloomBoxShare-v1/<UUID>/<nombre>` del app group. Instalación, apertura de invitadas y SideStore reciben esa URL y su bookmark mediante las rutas existentes.

Carpeta 0700, archivo 0600 y `FileProtectionType.complete` antes de escribir contenido; exclusión de backup. Lectura coordinada con el proveedor, scope temporal, bloques de 64 KiB, máximo 8 GiB. El copiador C abre el origen solo para lectura, no sigue symlink final y comprueba archivo regular, un solo enlace, tamaño y cambios detectables durante copia. No promete detectar modificaciones que conserven tamaño y timestamps.

Errores o cancelación durante carga eliminan la copia parcial. Cancelar la pantalla elimina su snapshot no entregado. Peticiones duplicadas del mismo contexto no repiten la carga. Una entrega conserva la copia: queda elegible para limpieza a las 24 horas, ejecutada al preparar otra copia. No existe una tarea de borrado en segundo plano; si no se vuelve a compartir, puede permanecer hasta la limpieza del sistema. Solo se limpian directorios UUID del staging; no se borra el proveedor. Máximo 16 carpetas pendientes por comprobación (no constituye una cuota atómica entre procesos).

El app group es una superficie de confianza compartida, no almacenamiento aislado frente a código con acceso al mismo grupo. Si iOS purga el caché o el dispositivo está bloqueado, el acceso puede fallar; nunca se vuelve silenciosamente al original. NSItemProvider aún entrega el objeto antes de comprobar su tamaño. La protección de archivos no cifra una exportación fuera del dispositivo.

## Pruebas ejecutadas

- `python3 Tests/security-phase23/test_staging.py`: PASS. Compila y ejecuta el **copiador C de producción** localmente con fixtures inocuos: contenido, originales intactos, permisos, límite, vacío, directorio, FIFO, symlink y hardlink; verifica además conexión estática del loader y ciclo de vida.
- `python3 Tests/security-phase23/test_portable.py`: PASS.
- `python3 Tests/ipa-file-routing/test_routing.py`: PASS.
- `python3 Tests/jit-bridge-tests/test_bridge.py`: PASS.
- `git diff --check` y sintaxis del runner shell: PASS.

Añadido test nativo de copia, cancelación mediante discard, caducidad y conservación de rutas ajenas al runner macOS existente. **No ejecutado aquí**: no hay Swift/Xcode. Tampoco se ha probado la UI, NSFileCoordinator/File Protection reales, Files/iCloud, cancelación durante una copia grande ni consumo de bookmarks en iPhone. No se disparó CI remoto ni se produjo IPA. El gate del workflow queda preparado para una ejecución posterior.

## Bloqueo concreto de migración de llavero

El asignador actual puede reutilizar grupos entre apps. La etiqueta `alis` se añade en SecItemAdd, pero las rutas SecKey y antiguos fallbacks no garantizan esa etiqueta en todos los registros. Un grupo coincidente no prueba qué app/perfil es propietario. No se puede atribuir de forma segura un registro ambiguo a partir del índice.

El exportador de backup existente solo cubre contraseñas genéricas/internet y omite elementos con access-control; no es una migración íntegra de claves/certificados ni de claves no exportables/Secure Enclave. Reutilizarlo y luego cambiar el índice podría dejar datos inaccesibles. Tampoco sería correcto consultar grupos ajenos desde la invitada para recuperarlos.

No se ha implementado reasignación, lectura ampliada ni borrado de credenciales. Para desbloquearla hace falta un inventario **autorizado en el host**, limitado a grupo de origen y propietario demostrable; detección de ambigüedad/no exportables; reserva global persistente y transacción copiar→verificar→cambiar metadatos con recuperación tras interrupción. Los perfiles ambiguos deben conservar su grupo hasta tener una estrategia explícita de recuperación. La prueba de esas garantías exige macOS/iPhone con firma y registros ficticios. Las fases 2 y 3 siguen abiertas.
