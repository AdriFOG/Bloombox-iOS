# Cotejo de auditoría Opus — BloomSecurity

Actualización posterior: [incremento de fases 2 y 3](BloomSecurity-phase-2-3.md). Mitiga BB-08 y BB-14 y cierra fallbacks de BB-18; esos hallazgos no se dan por cerrados. La tabla siguiente conserva la evidencia del código originalmente cotejado.

Código revisado: `87d5ed5c8e393b48cad9236300f38795fe45d4b6`, rama `integration/bloomsecurity-livecontainer-tools-20261209`.
Informe aportado por el usuario sobre `4c9e45677767e4838a9d027cc5b8d45b7d363b5a`.
Revisión estática; no explotación, reproducción de vulnerabilidades ni prueba de aislamiento dinámico.
“Confirmado” describe la evidencia en código, no una escalada demostrada ni los permisos de una instalación firmada.

## Matriz

| ID | Resultado del cotejo | Evidencia actual y siguiente paso |
| --- | --- | --- |
| BB-01 | Declaración confirmada; efecto en firma instalada pendiente | `entitlements.xml` y `LiveProcess/LiveProcess.entitlements` declaran get-task-allow. Separar modos exige verificar JIT y firmas reales; no imponer false indiscriminadamente. Comprobar entitlements efectivos de cada ejecutable, no solo archivos de configuración. |
| BB-02 | Declaración confirmada | Ambos archivos incluyen HealthKit, clinical records y background delivery. Inventariar compatibilidad de invitadas antes de retirar capacidades. La declaración por sí sola no demuestra acceso a datos concedido. |
| BB-03 | Superficie compartida confirmada; abuso no demostrado | Info.plist de host/LiveProcess contienen descripciones genéricas y modos de fondo amplios. No equivalen a permisos ya otorgados. Una UI por invitada no constituye un broker: requiere enforcement comprobable por API/proceso. |
| BB-04 | Configuración confirmada | Ambos Info.plist permiten arbitrary loads y red local. Inventariar rutas locales, invitadas y endpoints sensibles antes de limitar ATS; revisar transportes que no dependan de ATS. |
| BB-05 | Ausencia de autenticación explícita confirmada | `SideStoreSupport/XPCServer.m` exporta el reporter y acepta la conexión sin comprobar identidad. Listener anónimo reduce descubrimiento, pero no autentica a quien posea el endpoint. Alcanzabilidad por terceros no demostrada. Corrección coordinada con cliente y sesiones; BloomSign permanece fuera de cambios. |
| BB-06 | Entrada genérica confirmada; control externo no demostrado | `SideStoreClient.swift` y `PrivateIntentRunner.m` aceptan nombres sin allowlist local. `SideStore.swift` contiene DOS pares legítimos (widget y RefreshAllIntent), no solo el ejemplo del informe. Trazar todos los llamadores antes de definir allowlist. |
| BB-07 | Exportación sin cifrado confirmada; mitigaciones presentes | `BloomBoxJITSetup.swift` exporta plist y advierte explícitamente que contiene claves privadas y que no se comparta. No hay confirmación específica de riesgo en exportPairing. `BloomBoxJITPairingStorage.save` YA usa atomic + completeFileProtection. Cifrado de exportación y consentimiento siguen pendientes. |
| BB-08 | Activación amplia confirmada | TRUEPREDICATE permanece. Handler completo llama primero al worker JIT y después a SharePayload. `ShareModels.swift` procesa UTType.url, incluidos enlaces web: no limitar solo a archivos sin preservar esa función. No se ven límites de número/tamaño en ese loader. El worker tiene comprobaciones propias, pero UUID y formato no acreditan identidad del emisor. |
| BB-09 | Lista amplia confirmada | Bonjour contiene servicios de pairing y múltiples servicios de compatibilidad. Inventariar usos antes de reducir; declarar un servicio no prueba que se esté escaneando ni que exista autorización del usuario. |
| BB-10 | Registro amplio confirmado; daño al origen no demostrado | public.item y opening-in-place siguen presentes. El administrador de tweaks copia el original y valida tipo de recurso desde 0f0446bc. Esto no cierra todas las rutas de importación/documentos; revisar staging y bookmarks por ruta. |
| BB-11 | Exposición potencial concretada | File Sharing sigue activo. PairingStorage sitúa pairingFile.plist bajo Documents/BloomBoxJIT y conserva ruta heredada; la protección completa no equivale a cifrado de exportación. Export Cert ya NO escribe pass.txt desde e1351e4c; aún exporta cert.p12. Archivos antiguos no fueron eliminados. |
| BB-12 | Dependencia externa confirmada; mitigaciones presentes | `BloomBoxAnisettePolicy.h` fija HTTPS, filtra metadata pública y respeta indicadores offline/configuración manual en su decisión de auto-sync. Revisar también reparación del instalador en PairingStorage; no atribuir a esta cabecera garantías sobre todo el login. Sin cambios en BloomSign. |
| BB-13 | Default-on confirmado | UI y `BloomBoxJITPairingSync.enabled` habilitan sincronización cuando no existe preferencia. Hay validación de claves, comparación de bytes, timestamp y rechazo de fuentes más antiguas; falta aprobación explícita de una nueva identidad. Cambiar solo el toggle no modifica todos los puntos de entrada. |
| BB-14 | Parche condicional confirmado; matiz de alcance | harden devuelve source para scripts no reconocidos y omite reemplazos si no halla anclas. `ScriptRunner.swift` instala el bridge por separado: no desaparece toda validación. Hay scripts personalizados legítimos. Fallo cerrado debe distinguir versión universal soportada de scripts personalizados, y comprobar cantidad de coincidencias. |
| BB-15 | API privada y token vacío confirmados | PrivateIntentRunner usa audit_token_t vacío; comprueba disponibilidad de clases. No prueba por sí mismo un bypass. Coordinar allowlist, callbacks y pruebas por iOS; fuera de cambios BloomSign actuales. |
| BB-16 | Credenciales en backup confirmadas | `BloomBoxAppBackup.swift` exporta contraseñas genéricas/internet, escribe credentials.plist con atomic y llama al empaquetador sin cifrado en esta ruta. Filtra claves con access-control y limita volumen, pero eso no cifra la copia. Diseñar formato cifrado/restauración y consentimiento; file protection sola no protege una copia compartida. |
| BB-17 | Mitigaciones y límite de confianza confirmados | InstallHandler valida tamaño, archivo regular/no symlink, IDs y respuesta permitida; prompt con completeFileProtection, plazo 120 s. No hay autenticación criptográfica de answer en esta ruta. Un secreto de sesión solo serviría si el canal de entrega conserva una frontera de confianza real. Sin modificar BloomSign. |
| BB-18 | Broker parcial encontrado; debilidad concreta | `LiveContainer/Tweaks/SecItem.m` fuerza accessGroup en los cuatro SecItem, pero ante errSecParam reintenta con argumentos originales. SecKey también tiene reintentos sin restricción; si falta entitlement, la inicialización retorna sin instalar hooks. No se ha demostrado lectura entre perfiles. Priorizar revisión de fallback, asignación de grupos y alcance de hooks antes de declarar aislamiento. |
| BB-19 | Opción global confirmada, con mitigación visible | Toggle default false y explicación explícita de alcance global; menciona proveedor externo como alternativa. No se activa automáticamente en el fragmento revisado. Pendiente política por sesión/perfil y análisis de consumidores; preservar compatibilidad JIT. |

## Diferencias que cambian la planificación

- La advertencia de pairing y completeFileProtection ya existían; faltan cifrado y consentimiento específico, no todos los controles.
- El informe no había leído SecItem completo. Ahora hay evidencia directa de fallbacks que abandonan la restricción de grupo.
- Share Extension admite enlaces web a invitadas. Una regla de archivos solamente sería una regresión.
- Existen dos intents legítimos en SideStore.swift. Una allowlist de un único ejemplo rompería el otro.
- La comprobación de permisos efectivos exige revisar la firma después del sideload; la IPA anterior es unsigned.
- El éxito del build 48350957385 acredita compilación y validaciones de paquete, no resuelve estos hallazgos.

## Orden propuesto de trabajo defensivo

1. Revisar rutas de secretos bajo Documents y exportaciones de pairing/backup, con formato de restauración y migración compatibles.
2. Cerrar fallbacks de keychain tras comprobar clases soportadas y recuperación de errores; validar aislamiento con datos de prueba inocuos.
3. Restringir entradas de Share Extension preservando URL/file/JIT y validando su procedencia.
4. Coordinar XPC e intents con el responsable de BloomSign; requiere levantar la restricción de no modificar ese módulo.
5. Preparar matriz de capacidades por modo y comprobar JIT/SideStore antes de cambiar get-task-allow, ATS, HealthKit o Bonjour.
6. Hacer explícitas las versiones de scripts admitidas, sin romper scripts personalizados.

## Estado y límites

Este commit añade documentación: no modifica código, permisos ni workflows y usa [skip ci].
No se ejecutaron builds ni pruebas ofensivas para este cotejo.
Quedan pendientes: implementación de las correcciones abiertas; trazado completo de URL schemes, identidad XPC, asignación perfil/grupo, firma instalada y pruebas en iPhone.
No se afirma que el host pueda aislar de forma completa código invitado que ejecuta dentro de su propio proceso.
