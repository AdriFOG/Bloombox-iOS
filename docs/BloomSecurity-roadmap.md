# Roadmap BloomSecurity

Estado inicial: 7d31cfbb137baf731bb8640e2b895a67a497dd74.
Rama de trabajo: integration/bloomsecurity-livecontainer-tools-20261209.
Referencia: [cotejo de los 19 hallazgos de Opus](BloomSecurity-Opus-crosscheck.md).

## Avance de fases 0 y 1

Iniciadas con [inventario e incremento inicial](BloomSecurity-phase-0-1.md). Código: 89052c1db586b0fe8b0622cb64bab435a69d0d42. Consentimiento de exportación de pairing, validación de rutas y protección local de backup implementados; cifrado, migración y pruebas de dispositivo pendientes. Ninguna de las dos fases está cerrada.

## Avance de fases 2 y 3

[Marcado conservador y protocolo de aceptación](BloomSecurity-acceptance-2-3.md): lanzamiento y ajustes registran casos pendientes sin acceder a secretos. No se reasignan grupos ambiguos. Tests nativos y aceptación física siguen pendientes.

Continuación: [staging implementado, pruebas y bloqueo de migración](BloomSecurity-staging.md). El loader entrega copias protegidas; limpieza al cancelar y caducidad en usos posteriores. Validación nativa y migración de llavero aún pendientes.

[Primer incremento y matriz de verificación](BloomSecurity-phase-2-3.md): cerrados los reintentos sin grupo, validación de contexto y atributos de claves; Share limitada a un enlace/archivo con validación; contrato v1 del universal y parches exactos. Pruebas portables ejecutadas; pruebas nativas incorporadas al próximo CI, aún sin ejecutar. Ambas fases siguen abiertas por asignación global/migración de grupos, staging y pruebas de dispositivo.

## Objetivo del roadmap

Reducir exposición de secretos y reforzar controles verificables sin romper los accesos restaurados, JIT, SideStore o datos existentes.
BloomSecurity debe distinguir con claridad entre controles implementados, limitaciones y trabajo pendiente. No presentar hooks dentro del mismo proceso como aislamiento completo frente a código invitado arbitrario.

## Punto de partida completado

- Integración de BloomSecurity, TweakStore, Administrador de tweaks y Ajustes de LiveContainer.
- Etiquetas accesibles de interruptores y comprobación de tipo de recurso en importaciones de tweaks.
- Selector de certificados tolerante a resultados vacíos.
- Eliminada la escritura de nuevas contraseñas en Documents/pass.txt; no se borraron copias anteriores.
- Workflow de integración, firmador con checksum y comprobación de entradas, caché Rust exacta y caché de compilación Xcode.
- Build exitoso 48350957385 del código 87d5ed5c; documentación posterior sin cambios de producto.
- Cotejo estático BB-01 a BB-19. No equivale a resolver los hallazgos.

## Orden de ejecución

| Fase | Prioridad | Entregable | Dependencia | Criterio para terminar |
| --- | --- | --- | --- | --- |
| 0. Fijar contratos | Inmediata | Inventario de secretos, capacidades, entradas y consumidores; plan de migración | Ninguna | Cada cambio tiene ruta afectada, compatibilidad esperada, verificación y recuperación definidas |
| 1. Credenciales y exportaciones | Alta | Almacenamiento privado y exportaciones cifradas con consentimiento | Fase 0 | Exportaciones nuevas no exponen credenciales; recuperación y cancelación verificadas |
| 2. Keychain | Alta | Operaciones limitadas al grupo asignado y errores sin reintento irrestricto | Fase 0 | Pruebas benignas entre dos apps/perfiles; ningún fallback usa argumentos originales sin autorización |
| 3. Entradas y scripts | Alta | Share Extension acotada y contrato explícito de scripts | Fase 0 | Entradas válidas funcionan y las no admitidas se rechazan antes de procesar |
| 4. XPC e intents | Alta, bloqueada por alcance | Identidad/sesión comprobada y lista cerrada de operaciones | Autorización para modificar componentes BloomSign + fase 0 | Conexiones no autorizadas rechazadas; ambos intents legítimos y firma funcionan |
| 5. Capacidades y políticas | Alta, con compatibilidad pendiente | Matriz mínima por modo, políticas de pairing/datos privados y red | Inventario de fase 0; resultados de fases 1–4 | Firma instalada y flujos JIT/SideStore/invitadas comprobados con capacidades reducidas |
| 6. Validación y entrega | Obligatoria | IPA del SHA final, evidencia de pruebas y riesgos residuales | Fases anteriores o exclusiones explícitas | Sin regresiones conocidas en flujos críticos; pendientes visibles y ninguna protección ficticia |

El orden no rebaja el riesgo de XPC: puede prepararse su diseño desde la fase 0; su implementación sigue bloqueada por la restricción vigente sobre BloomSign.
Las fases 1, 2 y 3 pueden prepararse de manera independiente después del inventario. No hay fechas ni estimaciones de duración comprometidas antes de cerrar ese inventario.

## Fase 0 — Contratos y compatibilidad

- [ ] Identificar ubicación, propietario, lectores, escritores, exportación y ciclo de vida de pairing, certificados, credenciales y backups.
- [ ] Trazar asignación invitada/perfil → carpeta → grupo keychain y comportamiento cuando faltan metadatos o entitlements.
- [ ] Inventariar URLs, bookmarks, inputs de extensiones, endpoint XPC y llamadores de intents.
- [ ] Relacionar entitlements, Bonjour, background modes y excepciones de red con funciones reales.
- [ ] Definir fixtures inocuos y copia de recuperación antes de cualquier migración.
- [ ] Mantener constantes los tres accesos restaurados y sus identificadores de accesibilidad.

Salida: decisiones concretas de compatibilidad por cambio. No retirar capacidades por su nombre sin comprobar sus consumidores.

## Fase 1 — Secretos y copias (BB-07, BB-11, BB-16)

- [ ] Separar secretos de Documents/exportaciones mediante almacenamiento privado con protección de archivos; revisar exclusión de copias de seguridad del sistema cuando corresponda.
- [ ] Migrar datos de forma recuperable: verificar la nueva copia antes de retirar la antigua, con política explícita para copias heredadas.
- [ ] Crear un formato versionado de exportación cifrada con biblioteca criptográfica mantenida, AEAD y derivación de clave adecuada; no diseñar criptografía propia.
- [ ] Pairing: confirmación clara, nombre que lo identifique como secreto y flujo de importación/restauración compatible.
- [ ] Backups: distinguir datos de aplicación y credenciales de keychain; advertir que los propios datos pueden contener secretos. Exigir cifrado cuando se incluyan credenciales.
- [ ] Evitar contraseñas en logs, preferencias de texto o archivos auxiliares exportables.
- [ ] Comprobar cancelación, contraseña incorrecta, archivo dañado, restauración y limpieza temporal con datos ficticios.

Aceptación: exportación y restauración completas; no perder pairing operativo ni datos previos. La protección de archivos local no se presenta como cifrado de una copia compartida.

## Fase 2 — Keychain (BB-18)

- [ ] Clasificar los errores de SecItem/SecKey y los casos legítimos que motivaron fallbacks.
- [x] Eliminar reintentos que abandonen el grupo permitido; devolver errores explícitos de operaciones no compatibles (pendiente validar compatibilidad nativa).
- [ ] Validar grupo asignado y ausencia de metadatos antes de instalar/iniciar el entorno invitado.
- [x] Definir comportamiento seguro si falta un entitlement: instalar hooks que deniegan, sin continuar con las llamadas originales.
- [ ] Evitar colisiones de grupo entre apps y migrar registros existentes de forma recuperable; la asignación actual solo evita colisiones dentro de una app.
- [ ] Probar lectura, alta, actualización y borrado de registros ficticios entre dos apps y dos perfiles.
- [ ] Verificar que el host y sus funciones autorizadas siguen operando y que los datos existentes siguen accesibles.

Aceptación: ninguna operación del broker amplía el grupo tras un error; documentar límites de cobertura de los hooks. No afirmar aislamiento de proceso completo.

## Fase 3 — Share Extension, importación y scripts (BB-08, BB-10, BB-14)

- [x] Sustituir TRUEPREDICATE por reglas de enlace web/archivo; ruta del helper conservada en código, pendiente verificar activación real en iOS.
- [ ] Separar validación y autorización de la petición JIT del tratamiento de contenido compartido.
- [ ] Acotar número de elementos, tamaño y tipos; validar URLs/bookmarks y copiar a staging protegido cuando proceda.
- [ ] Preservar originales de proveedores externos; comprobar Files/iCloud, cancelación y errores de acceso.
- [x] Versionar el contrato del script universal y exigir aplicación exacta de sus parches.
- [x] Mantener un contrato separado para scripts personalizados; no rechazarlos solo por carecer de anclas del universal.
- [ ] Verificar el bridge y el manejo de errores con fixtures benignos, sin ejecutar exploits ni reproducir vulnerabilidades.

Aceptación: enlaces y archivos legítimos siguen llegando al destino correcto; formatos/versiones no admitidos fallan con mensaje claro y sin efectos parciales.

## Fase 4 — XPC, AppIntents y respuestas de instalación (BB-05, BB-06, BB-15, BB-17)

Avance parcial en la interfaz del anfitrión. Consulta los [límites, rutas y pruebas de las fases 4 y 5](BloomSecurity-phase45.md). El receptor y el firmador esperan autorización específica.

- [ ] Definir identidad esperada del cliente y garantías disponibles en las versiones iOS soportadas.
- [ ] Autenticar la conexión/sesión antes de exportar operaciones sensibles; no usar posesión de UUID como prueba suficiente.
- [ ] Restringir métodos por operación y gestionar caducidad, desconexión y finalización una sola vez.
- [ ] Permitir los dos pares legítimos de intents encontrados y rechazar otros antes de resolver/ejecutar tipos.
- [ ] Revisar respuestas de instalación en app group: autenticidad, relación con sesión y cierre temporal.
- [ ] Si se propone secreto de sesión, demostrar que su canal de entrega no comparte la misma debilidad.
- [ ] Validar login, firma, renovación, widget, prompts y recuperación tras interrupción.

Aceptación: controles de identidad verificables y sin regresión del firmador. Si cambian entradas del firmador, producir/verificar un binario nuevo; no desactivar la comprobación de compatibilidad del workflow.

## Fase 5 — Capacidades, red y política por invitada (BB-01–04, BB-09, BB-12, BB-13, BB-19)

El pase actual conserva capacidades globales. Transporte, consentimiento y entregas tienen [alcance limitado](BloomSecurity-phase45.md) a falta de pruebas físicas.

- [ ] Diseñar capacidades por modo de uso y distinguir configuración de fuente de entitlements efectivos tras sideload.
- [ ] Evaluar get-task-allow con JIT antes de separar perfiles de distribución/desarrollo.
- [ ] Reducir HealthKit, Bonjour y background modes sin quitar funciones confirmadas a ciegas.
- [ ] Restringir rutas remotas sensibles a transportes seguros y documentar excepciones locales necesarias; comprobar todos los clientes de red.
- [ ] Mostrar servidor anisette activo y respetar configuración manual/offline; coordinar cambios con BloomSign.
- [ ] Pairing sync: origen y fingerprint visibles; consentimiento ante cambio de identidad y migración de preferencias existentes.
- [ ] Sustituir permiso global de datos privados por un alcance más limitado cuando la arquitectura lo permita, con revocación y duración claras.
- [ ] Diseñar autorización por invitada con enforcement real. Los toggles de UI no bastan.

Aceptación: matriz de capacidades probada en dispositivo; limitaciones de compatibilidad explícitas. No marcar una protección como activa antes de comprobar su implementación.

## Fase 6 — Gates de entrega

- [ ] Revisar diff y pruebas estáticas/de unidad correspondientes a cada cambio.
- [ ] Commits separados por corrección; documentación y resultados en commits separados.
- [ ] Ejecutar CI de la rama solo cuando haya una revisión coherente lista; evitar ejecuciones duplicadas.
- [ ] Verificar SHA dentro de IPA, integridad y entradas del firmador/Rust; registrar aciertos de caché y tiempos.
- [ ] En iPhone: instalación/actualización, VoiceOver, navegación de los tres accesos, Files/iCloud y cancelación.
- [ ] En iPhone: login/firma/renovación, extensiones, pairing, JIT y proveedor externo.
- [ ] En iPhone: migraciones, restauración cifrada, bloqueo/desbloqueo del dispositivo y separación de fixtures entre perfiles.
- [ ] Actualizar BB-01…BB-19 con evidencia, pendientes y riesgos residuales.

Una compilación exitosa no cierra hallazgos de seguridad. El cierre exige evidencia específica de cada control.

## Límites vigentes

- Trabajar en la rama de integración y conservar main y ramas originales.
- No modificar Nikaido ni código ajeno al objetivo.
- BloomSign permanece restringido hasta ampliar explícitamente el alcance.
- No pruebas ofensivas, exploits ni reproducción de vulnerabilidades.
- No borrar artefactos, modificar gasto, crear releases ni hacer merge a main.
- Este roadmap es documentación: [skip ci], sin nueva compilación.

## Siguiente entrega concreta

Ejecutar los gates nativos del incremento 2/3 y preparar asignación global/migración de grupos y staging de archivos. Continúan pendientes el inventario completo de fase 0 y el cifrado/migración de fase 1. Ver [límites y pruebas exactas](BloomSecurity-phase-2-3.md); no cerrar fases por una corrección parcial.
