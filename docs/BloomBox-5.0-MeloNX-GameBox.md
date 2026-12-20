# BloomBox 5.0: juegos de MeloNX en GameBox

En GameBox, abre Ajustes → Herramientas → Biblioteca de MeloNX (o la opción
Biblioteca de MeloNX en el menú rápido). Conecta una copia compatible instalada
dentro de BloomBox y revisa los juegos cuando vuelva. Al confirmar, cada juego
aparece como una ficha independiente. La ficha pide a MeloNX abrir su juego,
no la biblioteca general. Los juegos y partidas siguen en el emulador.

Se usa la interfaz gameInfo / game por ID del código de MeloNX
([implementación revisada](https://github.com/Mi-Yomi/MeloNX/blob/bce7c22c62916cbba6f6a4407f4b94245773a70c/src/MeloNX/MeloNX/Common/AppEnvironment.swift)).
La lista guarda nombres e IDs por perfil y contenedor. No copia ROMs,
partidas, iconos ni credenciales. No cambia el proveedor de JIT, los permisos
ni la configuración del emulador. Una respuesta vacía o inválida no borra
la lista previa. Los enlaces entrantes no abren juegos ni se guardan solos.

Falta probar en iPhone:
- Conectar MeloNX invitado con dos juegos locales y verificar que el enlace
  regrese a GameBox, que se pueda revisar la lista y que salgan dos fichas.
- Probar el mismo juego en frío y con MeloNX abierto. Repetir con el modo JIT
  actualmente permitido y revisar que no se salte su flujo normal.
- Cambiar de perfil o de contenedor y comprobar que no aparecen juegos del
  otro perfil. Validar una versión que no responda sin borrar la lista.
- La versión independiente instalada fuera de BloomBox y las fichas en
  Inicio o Minimal no se incluyen en esta integración.


## MeloCafe (Wii U)

GameBox ofrece una biblioteca independiente para MeloCafe invitado. Ambos
emuladores pueden estar conectados en el mismo perfil. MeloCafe responde con
IDs numéricos de 64 bits; se conservan íntegros para abrir el título directo.
BloomBox no guarda las rutas de archivos, iconos ni otros campos que pueda
traer la respuesta. Se valida que la respuesta corresponda al emulador
solicitado y se requiere confirmar la lista antes de guardarla.

[Implementación de MeloCafe revisada](https://github.com/stossy11/MeloCafe/blob/37ef752d78127ebd67f2ca1c89db9e2f79fac485/MeloCafe/MeloCafe/Core/GamesManager.swift#L153).
La prueba en iPhone debe incluir MeloCafe en frío y tras cargar su biblioteca:
si responde antes de terminar de escanear, BloomBox conserva el catálogo
anterior; volver a intentar una vez que MeloCafe muestre los juegos.
