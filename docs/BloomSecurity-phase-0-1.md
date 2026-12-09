# Fases 0 y 1 — inventario e incremento inicial

Base revisada: 2a97856080e5ca7ac445d727b30a0386e6c6e91a.
Código de este incremento: 89052c1db586b0fe8b0622cb64bab435a69d0d42.
Estado: ambas fases iniciadas, NO terminadas.

## Inventario trazado en esta pasada

| Material | Ubicación / productor | Consumidores y salida | Contrato de compatibilidad |
| --- | --- | --- | --- |
| Pairing JIT | Documents/BloomBoxJIT/pairingFile.plist; PairingStorage.save | load, readCurrentPairing, UI JIT, sincronización; exportación plist | Mantener formato y ruta hasta completar inventario de consumidores y migración |
| Pairing heredado | Documents/StrataJIT/pairingFile.plist | load migra mediante save; lectura para exportación | Conservar recuperación de instalaciones previas; rechazar rutas no locales/enlaces |
| Semilla del instalador | Library/Application Support/rp_pairing_file.plist | readInstallerSeed, handOffInstallerPairing, load y diagnóstico | No sobrescribir identidades discrepantes; no borrar copias en este incremento |
| Pairing SideStore | Documents/SideStore/Documents/PairingFile_RemoteRP.plist | readSideStoreRemote, handoff, exportación; firmador | No cambiar rutas/formatos del firmador ni métodos de staging BloomSign |
| Certificado | LCCertificateData en preferencias; LCUtils.certificateData | validación y ZSigner; exportación cert.p12 existente | Migración requiere cubrir consumidores y firmas; fuera de este incremento |
| Contraseña de certificado | LCCertificatePassword; LCUtils.setCertificatePassword escribe preferencias estándar y app group | LCSharedUtils.certificatePassword, validación y firma | No sustituir almacenamiento sin migración y lectura compatible; pass.txt ya no se genera |
| Credenciales de invitadas | Keychain; exportCredentials consulta genéricas/internet con alias de carpeta | credentials.plist en backup; restoreCredentials asigna nuevo grupo y ThisDeviceOnly | Preservar formato v1 y restore; cifrado requiere envoltorio versionado |
| Datos de backup | workspace temporal BloomBoxBackup-UUID, perfiles y grupos | pack, share sheet, prepare/unpack, restore a perfiles nuevos | No alterar datos originales ni restaurar encima de perfiles actuales |
| Datos anisette / staging de firma | Preferencias privadas SideStore; métodos de staging en PairingStorage | lectores del firmador y reparación del instalador | Inventario aún parcial; no mover ni modificar código BloomSign |

Lecturas: BloomBoxAppBackup.swift, BloomBoxBackupView.swift, BloomBoxJITSetup.swift, BloomBoxRemotePairingRecord.swift, LCUtils.m y LCSharedUtils.m.
El cotejo anterior documenta XPC, hooks de keychain, Share Extension e intents. Aún falta cerrar inventario global de consumidores, URL schemes y capacidades para dar por terminada la fase 0.

## Decisiones y código entregado

1. Consentimiento previo para las tres exportaciones de pairing. Se guarda únicamente la selección de origen antes de confirmar; la lectura del secreto ocurre después. Cancelar descarta la selección.
2. Nombres de pairing exportado incluyen SECRET-DoNotShare y la confirmación ES/EN informa expresamente que la copia no está cifrada.
3. PairingStorage.load usa el lector acotado readLocal ya existente: tipo regular, límite de tamaño y validación de ruta. save valida que la ruta sea local y que un destino existente sea archivo regular sin enlace.
4. credentials.plist se escribe con atomic + completeFileProtection.
5. El backup local final recibe completeFileProtection antes de devolverse a la UI. Si falla aplicar protección, la operación falla y su defer limpia el workspace.
6. El aviso de backup explica que el archivo no está cifrado y que cualquiera que lo posea puede leerlo.

No se modifican permisos, rutas persistentes, formato v1 de backup, modo de sincronización ni código de BloomSign.
Las validaciones de ruta son comprobaciones previas; no se afirma eliminar carreras TOCTOU frente a modificaciones concurrentes del filesystem.
La protección completa en el dispositivo NO cifra una copia exportada a otro proveedor y no se presenta como tal.

## Revisión realizada

- Diff remoto revisado: cuatro archivos Swift, cambios acotados a consentimiento, protección y acceso a pairing.
- Los tres botones de pairing pasan por requestPairingExport; el único llamador de exportPairing es la confirmación.
- No se leen los bytes de exportación al mostrar la confirmación.
- Aplicación de protección del backup situada antes de finished=true / return; se conserva cleanup de error.
- save conserva validación criptográfica existente del par de claves y escritura atómica protegida.
- Formato y restauración v1 permanecen intactos.
- No compilación ni pruebas Swift ejecutadas: el equipo conectado pasó a estado unavailable. No se declara validación de runtime.
- Commits con [skip ci]. Sin nuevas Actions ni artefactos en este incremento.

## Contrato de migración y cifrado pendiente

Antes de mover pairing:
- Trazar todos los lectores, incluidos extensiones y handoffs.
- Definir ubicación privada y acceso durante JIT/bloqueo.
- Validar copia nueva antes de cambiar el lector; recuperación si falta espacio o se interrumpe.
- Retirar copias antiguas solo con política explícita y recuperación verificada; no borrar credenciales del usuario a ciegas.

Antes de cambiar exportaciones:
- Definir envoltorio versionado con AEAD y KDF de biblioteca mantenida, salt/nonce aleatorios y límites de tamaño/coste.
- Restauración del nuevo formato y lectura compatible de backups anteriores, con aviso de legado sin cifrar.
- No materializar credenciales fuera de staging protegido durante descifrado.
- UI de contraseña/confirmación, cancelación y errores sin persistir contraseñas.
- Validar contraseña incorrecta, corrupción, truncamiento y roundtrip con fixtures inocuos antes de habilitar por defecto.
- No llamar “datos sin credenciales” a un backup cuyos archivos de app todavía pueden contener tokens.

## Pruebas pendientes

| Caso | Resultado requerido |
| --- | --- |
| Cancelar cada exportación de pairing | Sin lectura para exportar ni apertura de selector |
| Confirmar cada origen válido | Archivo con nombre de secreto y mismos bytes; JIT existente conservado |
| Origen ausente/no regular o ruta con enlace | Error sin escribir fuera de la ubicación esperada |
| Backup y restauración v1 con datos ficticios | Perfiles previos intactos; credenciales accesibles según contrato existente |
| Fallo de protección/disco lleno | No compartir archivo; limpiar workspace parcial |
| Bloquear/desbloquear iPhone durante backup | Error recuperable o reintento; no archivo parcial expuesto |
| VoiceOver y tamaños de texto | Confirmación y cancelación accesibles |
| Futuro formato cifrado | Roundtrip, contraseña incorrecta y corrupción antes de publicar como protección activa |

## Siguiente bloque

Completar el inventario de consumidores y preparar formato cifrado + restauración probada. La falta de entorno ejecutable bloquea esa verificación, no requiere levantar restricciones sobre BloomSign. No marcar fases 0/1 completas ni BB-07/BB-11/BB-16 cerrados por este incremento.
