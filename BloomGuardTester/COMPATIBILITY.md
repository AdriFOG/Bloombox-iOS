# Reporte de compatibilidad (estado inicial)

- Fuente ContainerGuard: commit 31710048b73039b66213e542fa789a9c8c8483df.
- Plataforma objetivo: iOS 16+; prueba principal iPhone 14 Pro con iOS 27.0.
- APIs: SwiftUI, Security.framework, UIKit UIPasteboard, Foundation UserDefaults/FileManager.
- JIT: no requerido.
- BloomBox original: ningún archivo modificado y ninguna build disparada deliberadamente.
- Firma: IPA sin firmar, para importación/re-firma por el host.
- Keychain: verificación pendiente en hardware físico (con OSStatus).
- Portapapeles: comparación A/B pendiente en hardware físico.
- UserDefaults standard/suite: persistencia y aislamiento pendientes en hardware físico.
- Archivos sintéticos: persistencia y aislamiento pendientes en hardware físico.
- App Groups: depende de permisos/provisión; si containerURL es nil, amarillo.
- Build de Xcode en Actions: consultar último run. Compilar no demuestra aislamiento.

Para cerrar validación: adjuntar JSON de ambos contenedores e indicar si ContainerGuard estaba activado. No incluir datos reales de terceros.
