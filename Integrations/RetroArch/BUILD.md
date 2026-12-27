# BM RPG Lab · compilación de prueba, 27 de diciembre de 2026

Variante independiente modificada de RetroArch y EasyRPG Player, sin afiliación oficial. Licencia GPL v3 o posterior para el adaptador. Conservar los avisos de los autores y las licencias de cada biblioteca. Los textos se incluyen en Licenses dentro de la app y en los árboles fuente. Se distribuye con el código fuente correspondiente. No se incluyen juegos ni partidas. No instalar sobre otra app.

## Reproducción

En una carpeta nueva con Mac Apple Silicon, Xcode 27.1, herramientas de desarrollo y Python 3, descomprimir BM-sources.tar.gz. Desde su raíz ejecutar `bash kit/build.sh --snapshot`. Alternativamente, para descargar los orígenes verificados, ejecutar `bash /ruta/Integrations/RetroArch/build.sh` en un directorio vacío. Revisar manifest.txt para las versiones utilizadas. La receta genera out/BM-RPG-Lab.ipa sin firmar. No se promete identidad bit a bit entre instalaciones de Xcode.

La fuente incluye el árbol de RetroArch ya parcheado, EasyRPG con sus submódulos, archivos originales de dependencias con checksums, adaptador y scripts para recompilar o cambiar la integración. No se requiere código privativo adicional fuera de las herramientas y bibliotecas del sistema de Apple. Para reconstruir tras cambios a las dependencias, sustituir el archivo fuente respectivo y su SHA-256 en deps.lock. Se enlazan estáticamente las bibliotecas del núcleo. Sus fuentes y receta permiten volver a enlazarlas. La revisión de libretro aplicada es 53418cc07b91be86fe260beebabc4c688b7e77bc con liblcf 0.8.2. Usa ICU 78.3 con sus datos, libpng, Pixman, fmt, inih, nlohmann/json, SpeexDSP, mpg123, Ogg, Vorbis, dr_wav y sintetizador interno. No se activan LZH, fuentes externas ni plugins de audio opcionales. El renderizado se inicia en Metal, con recursos incluidos en la revisión de RetroArch y sin actualizador de compilación, iCloud, app groups, extensiones o MoltenVK.

## En el iPhone

1. Verifica el SHA-256. Para instalar la IPA usa tu método autorizado de firma incluyendo el framework anidado. Conserva una identidad de aplicación separada de RetroArch y BloomBox. No se necesitan grupos ni contenedores compartidos.
2. Abre BM RPG Lab y ciérrala. En Ajustes → Apps → BM RPG Lab, activa «Prueba VT fuera de pantalla» si quieres la prueba opcional. Está apagada de origen. Vuelve a abrir la app.
3. Copia tu carpeta completa del juego a Archivos → En mi iPhone → BM RPG Lab. Usa una copia de prueba sin tus guardados. Carga el núcleo EasyRPG y el archivo RPG_RT.ldb de la carpeta. Comprueba el controlador Metal y activa Mostrar estadísticas en la visibilidad de notificaciones. Para pixel art se recomienda escala entera sin filtrado bilineal.
4. Consulta README.md para los requisitos de la escena, qué mide cada indicador y los casos de exclusión. En esta variante el interruptor de Ajustes sustituye la necesidad de añadir el argumento de Xcode. Con una entrada compatible se intentan dos interpolaciones de diagnóstico en memoria local. No se muestran ni se contabilizan como presentadas. G debe permanecer en cero.

Las comprobaciones del paquete validan estructura, arquitectura, integridad, componentes y ausencia de firma. Faltan las pruebas de funcionamiento y rendimiento en un iPhone. El usuario debe disponer de los derechos sobre cualquier contenido que cargue.
