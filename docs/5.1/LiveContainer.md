# BloomBox 5.1 · Apertura y firma de apps

Base de revisión [v5.0.0](https://github.com/AdriFOG/Bloombox-iOS/commit/ca6897e9a14c4de22dc5572bfe0e538ea6a85b03). Sin cambios de versión ni de motor.

## Apertura de apps ocultas

[8db91242](https://github.com/LiveContainer/LiveContainer/commit/8db91242) corrige [#1797](https://github.com/LiveContainer/LiveContainer/issues/1797). En [LCAppListView.swift](../../LiveContainerSwiftUI/Views/AppList/LCAppListView.swift), el gesto de autenticación ahora pertenece a la fila oculta mientras está bloqueada. Al desbloquearla, el botón de la app recibe el toque sin competir con el gesto del grupo. Se conservan el tamaño de la fila, la ocultación estricta y las validaciones al lanzar. Se omitieron los cambios ajenos de versión y ShareExtension.

## Firma pendiente de evidencia local

[213be7e8](https://github.com/LiveContainer/LiveContainer/commit/213be7e8) reúne tres reportes de la versión experimental de LiveContainer.

- [YouTube #1802](https://github.com/LiveContainer/LiveContainer/issues/1802) describe un fallo al instalar o firmar. El cambio no incluye una condición especial para YouTube. El reporte por sí solo no confirma el fallo con ZSign.
- [Apps mixtas #1803](https://github.com/LiveContainer/LiveContainer/issues/1803) motivó ajustar el tipo de las arquitecturas secundarias para el firmador de Security. BloomBox usa [LCAppInfo.m](../../LiveContainerSwiftUI/Models/LCAppInfo.m) y [LCUtils.m](../../LiveContainerSwiftUI/Utilities/LCUtils.m) con ZSign. Se mantienen las comprobaciones de cifrado, arquitectura y errores de firma. No se cambió el tratamiento de ejecutables de 32 bits.
- [Frameworks #1805](https://github.com/LiveContainer/LiveContainer/issues/1805) afecta a fixMachO de CodeSigner.m. [LCMachOUtils.m](../../LiveContainer/LCMachOUtils.m) pasa cuatro argumentos al callback. No le pasa arch->size. Tampoco se usa aquí la ruta de certificados de CodeSigner.m. Esto descarta un traslado literal del parche, pero queda por probar la compatibilidad real.

Antes de considerar otro motor, reproducir con paquetes propios de prueba en un Mac. Probar una app ARM64 y otra con framework propio ARM y ARM64. Incluir una muestra inválida que deba rechazarse sin cierre inesperado. Comparar con 5.0 y conservar los controles de certificado, cifrado, arquitectura y notificación de errores. Si se confirma una diferencia, aislar primero la causa en ZSign. Una migración podría romper la firma de extensiones y la compatibilidad de apps antiguas. Requiere evaluación independiente.

## Pruebas

En Linux se compararon las líneas modificadas con el parche de la vista y se revisaron los controles de bloqueo. Pasó `bash Tests/container-guard/run.sh` con -Os y -O2. Estas pruebas cubren rutas, permisos de ROM y escritura de partidas. No ejecutan SwiftUI, Face ID, firma ni la parte de Foundation y Keychain de macOS.

### En iPhone con una futura compilación autorizada

- Abrir una app visible. Ocultar otra, cancelar Face ID y comprobar que siga bloqueada. Autenticarse y abrir con un toque. Repetir con ocultación estricta y tras volver a bloquear.
- Abrir YouTube ya instalado y comprobar que inicia y reproduce video. Validar la firma por separado con los paquetes propios.
- Con ContainerGuard activo, comprobar que otra app no vea el contenedor vecino. En RetroArch lanzar una ROM de prueba permitida, guardar y volver a cargar.
- Renovar una app de prueba con el emparejamiento existente. Verificar nueva caducidad y reapertura. Consultar la [revisión de SideStore](SideStore.md).
