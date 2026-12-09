# BloomSecurity: fases 2 y 3, primer incremento

Base: `3d2a58498381e43f4a8205845d6c1494e32bef86`.
Rama: `integration/bloomsecurity-livecontainer-tools-20261209`.
Commits de código: keychain `c29e98f1fba4d6e6c07979f0ff8946c11d6d54c6`; entradas/scripts/gates `699fbcb3091b767eec17726883ed394892980989`.
Las fases siguen abiertas hasta completar las verificaciones nativas, la asignación global de grupos y el traspaso de archivos mediante staging. No se afirma aislamiento completo entre procesos/invitadas.

## Contratos y cambios

| Área | Implementado | Compatibilidad y pendiente |
| --- | --- | --- |
| BB-18, SecItem | Los cuatro wrappers conservan el grupo asignado y propagan el primer error; no reintentan con argumentos originales. Update no intenta modificar el grupo del registro. | Operaciones antes aceptadas por fallback pueden devolver error. Probar claves genéricas/internet, certificados, referencias persistentes y acceso bloqueado/desbloqueado. |
| BB-18, SecKey | Los tres wrappers conservan el grupo, también dentro de atributos privados/públicos anidados; errores sin reintento. | Probar claves efímeras, permanentes y Secure Enclave con registros ficticios. No se crean claves reales en los mocks. |
| BB-18, contexto | Exige índice numérico entero 0–127 y team/container presentes. Metadatos ausentes ya no equivalen a grupo 0. Si falta entitlement se instalan hooks que deniegan, en lugar de dejar llamadas originales. | El grupo 0 explícito se conserva para migraciones antiguas. No se migran ni borran registros. Recuperación de metadatos dañados pendiente. Host y SideStore conservan su exclusión previa de los hooks. |
| BB-08, activación | Reglas de un enlace web o archivo, máximo un attachment. Loader exige un elemento y un proveedor. | Conserva enlaces HTTP/HTTPS y archivos para apps invitadas; no restringe archivos únicamente a IPA/plist. No admite esquemas arbitrarios ni URLs con usuario/contraseña. Verificar Safari/Files/iCloud. |
| BB-08/10, archivos | URL ≤8 KiB; archivo regular ≤8 GiB; rechazo de directorios, paquetes, symlinks y hardlinks. Apertura sin seguir el enlace final, fstat y revalidación antes del bookmark. | No copia ni modifica el original. El bookmark aún apunta al proveedor: falta staging protegido y garantizar identidad entre validación y consumo. No se promete eliminar todas las carreras por cambio de ruta. Los 8 GiB son una política nueva, no un límite previo de la app. |
| BB-14, universal | Contrato v1 con SHA-256 del cuerpo (solo se normaliza el comentario de cabecera) para `.universal`; los dos bloques de parche deben coincidir exactamente una vez. Error antes de crear JSContext si no coinciden. | Cualquier actualización del universal empaquetado exige revisar digest y fixtures. Copias universales aportadas como custom se reconocen por marcadores y exigen bloques exactos, pero no se obliga a scripts custom independientes a tener el hash del universal. |
| BB-14, custom/legacy | Scripts sin marcadores universales conservados; universales parcialmente reconocidos rechazados. Bridge permanece independiente. | No es un sandbox de JavaScript. Autorización/origen y límites de lectura de scripts personalizados aún requieren revisión. |

La ruta del helper JIT sigue separada en `ShareExtensionHandler`, antes del loader de contenido. Su UUID y validación de formato no equivalen a autenticación del emisor; no se cambia ni se da por cerrado ese contrato.

## Hallazgo adicional de asignación

`LCAppModel.ensurePrimaryContainer` elige un grupo aleatorio entre 128. El adaptador de perfiles y ajustes excluyen grupos usados por otros contenedores **de esa app**, no por todas las apps. Dos apps pueden compartir grupo. La migración antigua puede asignar explícitamente el 0.

Este incremento elimina ampliaciones tras error, pero no corrige colisiones existentes ni garantiza unicidad global. Hace falta inventario global y migración recuperable: reasignar un índice sin copiar/verificar registros dejaría credenciales existentes inaccesibles. El marcador `alis` se conserva para exportación/limpieza, pero no se presenta como frontera completa de autorización. Los tests de cuatro contextos prueban enrutamiento con mocks, no separación real de cuatro keychains instalados.

## Verificación realizada

- `python3 Tests/security-phase23/test_portable.py`: PASS. Hashes de ambos scripts empaquetados, coincidencia de bloques, plist y ejecución del bridge JavaScript real mediante Node con transporte simulado inocuo.
- `python3 Tests/jit-bridge-tests/test_bridge.py`: PASS. Contrato existente del helper y rutas de configuración.
- `python3 Tests/ipa-file-routing/test_routing.py`: PASS. Contratos existentes de instalación y enlaces.
- `git diff --check`: PASS.
- Diff de entradas del firmador contra `4c9e45677767e4838a9d027cc5b8d45b7d363b5a`: vacío en Vendor/BloomSign, SideStoreSupport, .github/sidelc, Scripts/build-intel-dylibify.sh y build.yml.

Este entorno no tiene Swift, clang ni Xcode. **No se ejecutaron** los tests nativos de `Tests/security-phase23/run-macos.sh`, ni la suite Swift/JavaScriptCore ampliada, ni una compilación/IPA nueva. Los tests nativos usan las funciones reales con backend keychain simulado y archivos temporales inocuos. Se incorporaron como gate al workflow de integración para su próxima ejecución; añadir el gate no constituye evidencia de que haya pasado.

Publicación con `[skip ci]`; sin dispatch, PR, merge, release ni cambios en main/ramas originales. El último IPA conocido sigue siendo anterior a estos cambios.

## Para cerrar ambas fases

1. Ejecutar los tests nativos y compilar el SHA publicado; comprobar errores y compatibilidad antes de distribución.
2. Diseñar/implementar asignación global y migración recuperable de grupos; probar CRUD benigno entre dos apps y dos perfiles con la firma realmente instalada.
3. Pasar documentos a staging protegido con vida útil/limpieza y consumo coordinados, antes de retirar el bookmark del proveedor. Acotar también la carga inicial del NSItemProvider; el límite se valida después de que entregue el objeto.
4. Verificar Files/iCloud, cancelación, originales intactos y error por archivo no descargado; helper JIT normal y scripts universal/custom/legacy en iPhone.
5. Verificar login, firma, renovación y claves de invitadas en dispositivo bloqueado/desbloqueado; no retirar capacidades JIT/SideStore a ciegas.

## Referencias de API

- [Apple: atributos de generación de claves](https://developer.apple.com/documentation/security/key-generation-attributes): atributos anidados pueden sobrescribir los superiores.
- [Apple: claves de extensiones](https://developer.apple.com/library/archive/documentation/General/Reference/InfoPlistKeyReference/Articles/AppExtensionKeys.html): límites de adjuntos, enlaces y archivos.
