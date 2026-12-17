# BloomGuard Tester A / B

Proyecto SwiftUI independiente para probar ContainerGuard de BloomBox 5.0, sin integrar código del host ni modificarlo.

Referencia: AdriFOG/Bloombox-iOS, rama feature/bloombox-5.0-container-guard, commit 31710048b73039b66213e542fa789a9c8c8483df. Este proyecto se añade solo en la rama feature/bloomguard-tester, dentro de la carpeta BloomGuardTester.

## Descargar las dos IPAs

Ir a GitHub > Actions > BloomGuard Tester - IPAs A and B > último run > Artifacts.
Descargar BloomGuard-Tester-A-IPA y BloomGuard-Tester-B-IPA y extraer de cada ZIP el archivo .ipa.

Alternativa manual con Xcode y macOS:
    bash BloomGuardTester/scripts/build-ipa.sh

Se producen BloomGuardTester/dist/BloomGuard-Tester-A.ipa y BloomGuard-Tester-B.ipa.
Son IPAs **sin firmar** para que BloomBox o LiveContainer las importen y firmen mediante sus propios mecanismos. Si el instalador exige firma previa, firmar con un certificado válido antes de instalar. No necesitan JIT; mínimo iOS 16.

Tester A: bundle ID dev.bloomguard.tester.a
Tester B: bundle ID dev.bloomguard.tester.b

Ambas usan el mismo service/account de Keychain y los mismos nombres de claves de UserDefaults y suite nominal. Solo crean marcadores con prefijo BGT-SYNTHETIC-v1 y UUID generados localmente. No examinan credenciales reales, archivos de otras apps ni datos personales.

## Pasos para validar en iPhone 14 Pro, iOS 27.0

1. **No recompilar ni modificar BloomBox.** Importar Tester A y Tester B como apps invitadas. Activar ContainerGuard y elegir contenedores distintos.
2. En **A**, pulsar Keychain > Leer antes de guardar (OSStatus esperado: -25300, si no hay datos previos). Después Guardar > Leer; debería mostrar OSStatus 0 y el token propio A.
3. En **B**, pulsar Keychain > Leer antes de guardar; debe estar ausente. Guardar y Leer: crea su propio token B. Regresar a A: su token debe seguir siendo A, no B. Probar Modificar > Leer y Borrar > Leer en ambas.
4. Portapapeles: en A pulsar Copiar prueba; cambiar a B y pulsar Comprobar **antes** de copiar nada más. B no debe ver el marcador de A. Regresar a A, comprobar el suyo. Repetir de B a A. Si no aparece ninguno, el resultado es amarillo (no concluyente), no una prueba definitiva.
5. Preferencias: A Guardar > Comprobar; B primero Comprobar para detectar posible valor A y luego Guardar > Comprobar. Cerrar y reabrir ambas invitadas y comprobar persistencia. Hacer lo mismo con Archivos privados.
6. App Groups: intentar Crear y Comprobar. Si resulta amarillo no autorizado, se necesitan entitlements y aprovisionamiento que permitan acceder a group.dev.bloomguard.synthetic.shared. Una IPA sin ese permiso NO puede validar esta parte. Compartir un App Group habilitado entre dos apps también puede ser legítimo; interpretar el acceso cruzado según la política concreta de aislamiento del host.
7. Exportar el JSON desde cada instancia y comparar. Copiar JSON modifica el portapapeles: repetir esa prueba si se ha copiado un reporte.
8. Usar Limpiar mis datos de prueba en ambas variantes. Solo elimina su registro Keychain concreto, dos claves de preferencias, su archivo privado, su archivo del grupo si es accesible y su texto sintético del portapapeles si sigue presente.

**Prueba adicional de perfiles:** instalar la **misma variante A** en dos contenedores y repetir. A/B mide la separación entre distintas apps; A/A entre contenedores distintos verifica la separación de perfiles de la misma app.

## Tabla de resultados esperados

| Componente | Correcto | Alerta de cruce | No concluyente |
|---|---|---|---|
| Keychain | Guarda/lee propio con OSStatus 0; ausente en otro -25300 | B lee token A (o viceversa) | -34018, firma o acceso denegado |
| Portapapeles | Cada perfil ve solo su token | Aparece token de la otra instancia | Vacío sin origen confirmado |
| UserDefaults | Standard y suite persisten sin mezclar | Se lee token sintético ajeno | No se escribió primero |
| Archivos | Archivo propio persistente | Se ve token ajeno en ruta equivalente | Archivo ausente |
| App Groups | Separación conforme a política con permiso efectivo | Visibilidad fuera de política | containerURL devuelve nil |

## Limitaciones

Una lectura propia correcta no demuestra aislamiento de otro contenedor. La comprobación cruzada requiere comparaciones físicas de ambos reportes. La UI lee el portapapeles general solo al pulsar Comprobar; solo reconoce el prefijo ficticio y nunca registra otro texto. La IPA no tiene entitlements de App Groups preinstalados porque para eso hace falta un perfil de firma válido.
