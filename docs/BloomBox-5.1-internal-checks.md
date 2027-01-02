# BloomBox 5.1.0 · revisión interna

## Versión y contador

La app y el widget de caducidad usan 5.1.0 (51000). Para cambiar la versión comercial se editan `CFBundleShortVersionString` en `LiveContainer/Info.plist` y `ManzanaExpiryWidget/Info.plist` y la línea de `BLOOMBOX_VERSION` con el prefijo v. El contador `CFBundleVersion` debe coincidir en ambos plist. El primer contador de esta serie sigue la progresión de 50000 a 51000. Para otra compilación de la misma versión se incrementan ambos contadores a la vez.

`Scripts/brand-bloombox-final-ipa.py` añade el commit y la fecha durante el empaquetado. Para `BloomBoxReleaseTag` tiene prioridad la variable de entorno del proceso, seguida por una versión explícita en el asunto de un commit de release y por último `BLOOMBOX_VERSION`. En Ajustes se muestra ese valor o, si falta, la versión comercial del plist. Verificar que la compilación interna de Bloom no reciba una variable anterior. Estos cambios no crean una etiqueta en Git, una publicación ni una actualización del catálogo. No modificar los identificadores, SDK, firma ni las versiones propias de las bibliotecas.

## Comprobaciones locales

Desde la raíz, con Swift y Python 3. En Linux el lector Debian enlaza con la biblioteca de archivos ya disponible en el sistema. Las pruebas de temas sustituyen los códecs UIKit y las de MediaBloom simulan al receptor. No acreditan que se haya ejecutado la app en iPhone.

```sh
python3 Tests/branding-tests/test_versions.py
python3 Tests/iphone-appearance/test_preview.py
python3 Tests/home-themes/test_package.py
python3 Tests/gamebox-media-bridge/test_snapshot.py
python3 Tests/deb-inspector/test_deb.py
python3 Tests/english-localization/test_english.py
```

## Lista para el iPhone

1. En Ajustes → Apariencia del iPhone y en Personalizar, comprobar Inicio y Cajón. Alternar Buscar, MediaBloom y Nada arriba y abajo. Cambiar de perfil y reiniciar. Revisar el acceso rápido, búsqueda del cajón, desplazamiento, edición, fondos estáticos y animados, Dock y pantalla pequeña con iconos grandes. Confirmar que Minimal y GameBox conservan sus preferencias y el acceso privado sigue pidiendo autenticación.
2. Activar por separado fecha, mensaje y clima. Sin ciudad no hay consulta ni permiso de ubicación. Guardar una ciudad con país, cambiar a otra y después borrarla. Probar modo avión con y sin datos previos y recuperar la conexión. Apple resuelve el texto de la ciudad. [MET Norway](https://api.met.no/weatherapi/locationforecast/2.0/documentation) recibe coordenadas de ciudad redondeadas y devuelve la previsión de la hora. La temperatura se redondea para mostrarla según [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Hay una entrada local por perfil con caducidad y un máximo de seis horas para datos previos. Verificar [las condiciones del servicio](https://api.met.no/doc/TermsOfService) antes de una distribución amplia.
3. En la misma pantalla, guardar en Mis temas y exportar desde el selector de compartir. Importar desde Tienda de temas → Importar .bbtheme en otro perfil. Comprobar el fondo, Dock, cajón, posición, barra, widgets y la copia de recuperación. Confirmar que el mensaje solo viaja al activar la casilla para esa operación y que la ciudad, las búsquedas y los accesos privados son locales. Intentar exportar una foto con GPS y un MOV con ubicación. La detección de etiquetas GPS, IPTC o QuickTime debe bloquear el envío y conservar el original. La copia automática de recuperación se queda en el teléfono y conserva el fondo original. Probar un nombre que empiece por Recovery y aplicar un tema anterior.
4. En GameBox → Música activar el puente y comparar pausa, reanudar y cambio de pista con el audio real y las confirmaciones. Repetir desde Inicio. Verificar el aviso cuando solo haya metadatos. Seguir [el protocolo de MediaBloom](gamebox-mediabloom-bridge-v1.md). No asumir compatibilidad de cola por ver progreso.
5. En Ajustes → Apariencia → Barrita clásica probar color, opacidad y pulsación larga. Restablecer a blanco, 58 % y 380 ms. En una ventana maximizada probar los cuatro bordes, rotación, toque, arrastre, los tres botones y gestos del sistema. BloomNotch sigue deshabilitado.
6. Desde Ajustes y TweakStore → Mis tweaks → Importar .deb probar selección, cancelar, revisar un paquete de confianza y guardar un componente inactivo. Comprobar que ninguna app recibe el tweak y que no se reemplazan archivos. Se admiten Debian 2.0 con tar de nombres cortos, sin compresión o con gzip, XZ o Zstd nativos si están disponibles. Máximos de 24 MiB de entrada, 1 MiB de control, 32 MiB de datos, 16 MiB por archivo y 256 entradas por tar. Solo se conservan dylibs arm64 de iOS en MobileSubstrate/DynamicLibraries y frameworks simples en Library/Frameworks, también bajo var/jb. Los filtros no se aplican. Se rechazan scripts, enlaces, formatos incompatibles y rutas no admitidas. La inspección estructural no certifica el origen ni la seguridad de una biblioteca.
7. Verificar en Ajustes la versión y el contador del paquete de Bloom, las noticias en pt-BR, la interfaz en inglés y español, la ficha de la tienda y el retorno a EasyRPG 2000/2003. XP, VX y VX Ace solo figuran en [el roadmap](BloomBox-5.1-BloomRPG-Roadmap.md).
