# Revisión defensiva de la integración — 2026-12-09

Base: cd894fb7a3ee6f0b460f22c01cc589236e5ac009.
Referencia de auditoría indicada: 4c9e45677767e4838a9d027cc5b8d45b7d363b5a.
El mensaje privado de Opus no estuvo disponible; esta matriz refleja revisión propia, no un cotejo completo de esa auditoría.

| Área | Evidencia | Resultado |
| --- | --- | --- |
| Accesibilidad | Toggle vacío en LCTweaksView | Nombre del elemento como etiqueta, conservando labelsHidden |
| Importación de tweaks | Solo extensión antes de copiar/parsear | Validar archivo regular para dylib y directorio para framework; rechazar enlace simbólico raíz |
| Selector de certificado | Acceso fileUrls[0] | Usar first para selección vacía |
| Exportación de credenciales | export() escribía contraseña en Documents/pass.txt | Eliminada escritura de contraseña. No elimina archivos antiguos del usuario |
| Navegación | TweakStore usa onSelect(.tweaks), administrador usa LCTweakFolderView y ajustes startInAdvanced | Rutas conservadas; comprobar presentación/cierre y retorno en iPhone |
| BloomSecurity | Controles pendientes son filas informativas, sin toggles de protección | Conservado; no representa aislamiento efectivo |
| Permisos | entitlements.xml contiene get-task-allow, grupos compartidos y HealthKit | Sin retirar permisos: falta verificar uso y compatibilidad de invitados/JIT/SideStore |
| Almacenamiento de credenciales | LCCertificatePassword en preferencias compartidas | Pendiente: migración requiere análisis de consumidores; BloomSign sin cambios |
| Controles de acceso | Selección de pestaña limita procesamiento de deep links de ajustes | Revisión parcial; no se realizaron pruebas ofensivas ni se certifica aislamiento |
| Opus | Mensaje Sentinel indicado temporalmente no disponible | Pendiente recibir informe y cotejar cada hallazgo |

## Verificación y límites

Revisión estática de diff, inicializador startInAdvanced y callbacks de cierre.
Comprobaciones de texto: toggle etiquetado, validación anterior a copia, ausencia de escritura pass.txt y ausencia de índice directo del selector.
Los cambios no validan toda la estructura Mach-O ni enlaces internos de frameworks.
No compilación, ejecución de Swift, pruebas ofensivas, Actions, PR ni release.
Workflows de main y base: mismos seis blobs; filtros de push excluyen esta rama. Commits con [skip ci].

## Pendiente en iPhone

VoiceOver: identificar cada interruptor y su estado; navegación de carpetas.
Abrir/cerrar repetidamente los tres accesos y volver a BloomSecurity.
Importar dylib regular y framework válido desde Files/iCloud; cancelar selector.
Comprobar errores de tipo, conflictos de nombre y permisos del proveedor con datos inocuos.
Export Cert: certificado conservado y ninguna contraseña nueva en Documents.
Compatibilidad de firma, JIT y SideStore tras el futuro build autorizado.
