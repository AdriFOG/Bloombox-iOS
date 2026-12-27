# ContainerGuard en BloomBox 5.0

Se activa por defecto para cada contenedor. Para cambiarlo, cierra la invitada, abre los ajustes de la app, elige el contenedor y cambia **ContainerGuard**. El cambio se aplica al siguiente arranque. Con la protección activa, el App Group también queda en modo privado. Al apagarla se recupera la preferencia previa de App Group.

## Compilación y descargas

Se copió `feature/bloombox-5.0` desde [3f3d6d4](https://github.com/AdriFOG/Bloombox-iOS/commit/3f3d6d45dd109314e70a5802a5dad0679bf880d9) en `feature/bloombox-5.0-container-guard`. La revisión compilada es [e6f0cf1](https://github.com/AdriFOG/Bloombox-iOS/tree/e6f0cf16320323836950100949171cf5faef8757). Este informe se añade después de compilar.

- [Fuentes completas en ZIP](https://github.com/AdriFOG/Bloombox-iOS/actions/runs/49963660222/artifacts/17074407623). Contiene los 21 archivos de implementación, pruebas, licencia y flujos de compilación con sus rutas originales. Se puede aplicar sobre la revisión base. La copia de la rama ya los incluye.
- [Compilación de GitHub Actions](https://github.com/AdriFOG/Bloombox-iOS/actions/runs/49963660270). Xcode 26.2 generó el archivo Release para iPhone arm64. El paso de verificación confirmó la arquitectura, el selector de filtrado y la marca de inicio de ContainerGuard en LiveContainerShared.
- [IPA de prueba con y sin SideStore](https://github.com/AdriFOG/Bloombox-iOS/actions/runs/49963660270/artifacts/17078210862). Ambos se empaquetaron y pasaron la comprobación SHA-256. Requieren firma para instalarlos. GitHub marca el vencimiento para el 23 de diciembre de 2026 a las 21:42, hora de Chihuahua.

| Archivo | SHA-256 |
| --- | --- |
| LiveContainer+SideStore.ipa | `6a774df2151269aeca00541d55b7fb6f2b1cd747cb8061cbea25ca531980f28b` |
| LiveContainer.ipa | `386c413766b36a974322004bf868233d75f811a982e4cb47309e695ba6a89f77` |
| BloomBox-5.0-ContainerGuard-source.zip | `e7a2d14cdf013fd19a419441d297d6cb46fd1a0157af659803e2e89672ac844d` |

## Compatibilidad y pruebas

| Área | Resultado | Alcance |
| --- | --- | --- |
| Módulo cargado con dlopen | [Pasó en macOS](https://github.com/AdriFOG/Bloombox-iOS/actions/runs/49963660222) | El constructor del módulo abrió su propio archivo y comprobó el rechazo del vecino antes de su función de entrada. Probó las diez funciones solicitadas a través de fishhook. |
| Rutas y directorios | Pasó | Perfiles A y AB, archivos nuevos, rutas relativas al descriptor, enlaces, metadatos, Tweaks, App Group, bundle propio y cuatro lectores simultáneos. |
| Foundation | Pasó en macOS | Existencia, error de archivo ausente, listados por ruta y URL, recorrido recursivo y lectura tras guardar una preferencia en una suite. |
| Llavero | Pasó con datos simulados | Dos perfiles en el mismo grupo, prefijos, consultas amplias, actualización, borrado, parámetros incorrectos y propagación de errores. No se accedió al llavero de un usuario. |
| Prueba portátil | Pasó en Linux | Se probó la política C con un módulo dinámico, AddressSanitizer y UndefinedBehaviorSanitizer. El trazado del entorno impidió la comprobación de fugas. |
| iPhone 14 Pro físico con iOS 27.0 | Aislamiento de archivos probado | Sin ContainerGuard, RetroArch podía explorar las carpetas de otras apps. Al activarlo, esas carpetas dejaron de aparecer. Las apps y los juegos probados abrieron y pudieron usar sus propios datos. |
| Otras pruebas en dispositivo | Pendientes | Sesiones reales, portapapeles, perfiles externos y compartidos, extensiones, WebKit, tweaks y rendimiento en juegos. |

## Integración por archivo

Las rutas parten de la raíz del repositorio. Xcode ya incorpora el grupo sincronizado `LiveContainer/Tweaks` a **LiveContainerShared** y los archivos de `LiveContainerSwiftUI` a su framework. No hace falta editar el proyecto para añadir los nuevos fuentes.

| Ruta | Función |
| --- | --- |
| `LiveContainer/LCBootstrap.m` | Lee el ajuste al resolver HOME. Prepara tmp privado y activa el módulo antes de dlopen para la invitada y su extensión. Marca `native.container.guard.ready` en el inspector del arranque normal. Excluye al launcher y a SideStore integrado. |
| `LiveContainer/LivePlugInSupport/NSExtension+GuestHooks.m` | Prepara el acceso de la extensión al App Group privado y transmite el identificador de protección del padre. |
| `LiveContainer/Tweaks/Tweaks.h` | Declara la inicialización del llavero con el identificador del perfil. |
| `LiveContainer/Tweaks/ContainerGuard/CGPaths.h` y `CGPaths.c` | Configuran las raíces y comprueban la ruta y el destino resuelto. Para crear archivos resuelven el antecesor existente. Conservan punteros originales y evitan recursión por hilo. |
| `LiveContainer/Tweaks/ContainerGuard/ContainerGuard.h` y `ContainerGuard.m` | Aplican el ajuste predeterminado, identificador estable, filtros de NSFileManager, suites y portapapeles. El cargador de tweaks del anfitrión conserva su listado de inicio. |
| `LiveContainer/Tweaks/ContainerGuard/fishhook/fishhook.h` y `fishhook.c` | Copia de [LiveContainer/fishhook](https://github.com/LiveContainer/fishhook/tree/c9e910db5a56dafc7e8e05798dfcb783f5329567) con exclusión de imágenes del sistema y ajuste de compilación sin autenticación de punteros. |
| `docs/licenses/ContainerGuard-fishhook.txt` | Licencia del código de fishhook. Conservar en las distribuciones. |
| `LiveContainer/Tweaks/NSFileManager+GuestHooks.m` | Redirige los grupos a LCAppGroup dentro del perfil. La extensión comparte esa carpeta con la app. |
| `LiveContainer/Tweaks/SecItem.m` | Usa litehook y los grupos autorizados del proyecto. Reserva una etiqueta por app y contenedor para limitar las consultas y añade un prefijo al servicio o servidor de cada contraseña. |
| `LiveContainerSwiftUI/Models/LCContainer.swift` | Guarda y recupera `containerGuardEnabled` en LCContainerInfo.plist mediante escritura atómica. |
| `LiveContainerSwiftUI/Views/AppList/AppSettings/LCContainerView.swift` | Interruptor, explicación y bloqueo del cambio mientras el perfil está en uso. |
| `Tests/container-guard/main.c`, `guest.c`, `foundation.m` y `run.sh` | Anfitrión de prueba, módulo dinámico y pruebas de Foundation. Ejecutar con `bash Tests/container-guard/run.sh`. |
| `Tests/security-phase23/keychain/main.m` | Pruebas del llavero con un servicio simulado. |
| `.github/workflows/container-guard.yml` | Ejecuta la prueba modular y entrega los archivos completos. |
| `.github/workflows/reliable-ipa.yml` | Habilita la rama de prueba, valida antes de archivar y comprueba los marcadores en el framework arm64. |

## Límites y prueba en dispositivo

El escape de sandbox del proceso anfitrión (`worse_query`, `bad_query`, `hotd0g`) se trata aparte en [GuestSandboxGuard](GuestSandboxGuard.md). Esa capa se instala en cada invitada aunque ContainerGuard esté apagado.

El filtro opera dentro del mismo proceso. Las llamadas directas al sistema mediante `svc`, otras API sin interceptar, descriptores abiertos y cambios de ruta entre la comprobación y el uso quedan fuera de su alcance. Los objetos y punteros originales del proceso tampoco quedan aislados. Desactivar el filtro recupera el comportamiento previo, incluido el posible acceso a datos compartidos.

Algunas apps pedirán iniciar sesión de nuevo. La protección conserva las credenciales antiguas sin copiarlas al nuevo espacio. El llavero reserva la etiqueta del elemento. Las apps que distinguen elementos por etiqueta o utilizan referencias persistentes pueden tener problemas. El portapapeles privado limita el intercambio habitual con otras apps. La protección de suites y portapapeles se limita a las llamadas interceptadas.

1. Abrir el perfil A y comprobar que se puede guardar, cerrar y volver a leer una partida y su caché.
2. Abrir el perfil B de la misma app. Comprobar que no aparecen la sesión, el texto copiado ni las preferencias de A. Repetir con una app diferente y volver a comprobar A.
3. Repetir con un contenedor compartido y uno externo. Probar una extensión que use el grupo privado y una app con WebKit.
4. Revisar el inspector y comprobar entrada al juego, controles, audio, guardado y reapertura desde GameBox. El mantenedor también confirmó en el iPhone la apertura de juegos con EasyRPG mediante RetroArch desde GameBox.
