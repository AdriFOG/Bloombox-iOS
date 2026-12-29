# BloomBox Standalone

Base estable v5.2.1, commit ae4a5eb320a1145b18f13bce19a08e30c7294d04. Esta edición se instala, actualiza y vuelve a firmar desde fuera de la aplicación. No inicia sesión en Apple, no renueva certificados ni instala otras apps en iOS. La caducidad y las capacidades efectivas dependen del perfil que utilice el instalador.

## Qué cambia

* El asistente presenta las condiciones de instalación entre el perfil y las funciones. Se puede continuar sin introducir credenciales. Ajustes y los accesos de actualización muestran esa misma información.
* Se retiran SideStore, BloomSign, la interfaz de cuenta, las tareas y los avisos de renovación, los intents de actualización y sus widgets de caducidad. Se mantienen los widgets del escritorio, la biblioteca, las tiendas, los perfiles, las opciones de personalización, Minimal y GameBox. Se ignora la selección antigua del componente integrado al arrancar. El reconciliador habitual retira accesos ausentes, incluidos los que provienen de temas originales.
* Archivos, Compartir y las tiendas conservan la importación de apps invitadas compatibles. La instalación nativa, incluida MediaBloom, requiere un instalador externo. RAM+ permite comprobar el permiso efectivo. No lo concede. Los límites de iOS, la compatibilidad del dispositivo y los requisitos de JIT siguen vigentes.
* JITLess puede requerir un P12 autorizado del mismo equipo. Es opcional para el launcher. Si procede, se importa en Ajustes → Seguridad y se elimina desde allí. La nueva importación utiliza un elemento del llavero del grupo de apps, accesible con el dispositivo desbloqueado y sin sincronización. No uses un grupo compartido con apps ajenas. Una firma incompatible puede impedir el acceso. El código no importa credenciales del firmador anterior ni lee sus preferencias de contraseña. No elimina datos de la instalación anterior. Si reutilizas un perfil, revisa por separado las sesiones y los certificados de la edición anterior. Usa solo invitados y certificados de confianza.

## Conservación de datos

Antes de cambiar de edición, exporta tus datos con la versión que ya funciona y comprueba que puedes recuperarlos. Para las primeras pruebas, utiliza otra instalación con identificadores y grupo propios y datos sintéticos. No desinstales la app original. Cambiar el equipo, el identificador o el grupo puede dejar datos anteriores fuera del alcance de la nueva firma. No hay migración automática entre grupos. Los nombres de preferencias y formatos de guardado de perfiles y escritorio se conservan.

## Comprobación local y preparación posterior

1. Desde la raíz ejecuta `python3 Tests/standalone/check.py`. Las pruebas de dependencias son locales con `python3 -m unittest discover -s Tests/dependency-source-tests`. Para comprobar la migración del dock usa `swiftc LiveContainerSwiftUI/Views/BloomBox/BloomBoxHomeLayout.swift Tests/home-layout/main.swift -o "$TMPDIR/bb-layout" && "$TMPDIR/bb-layout"` en macOS.
2. Solo cuando se autorice una compilación, usa una copia limpia en macOS con Xcode compatible con el proyecto, Python 3, Git, Swift y Rust/rustup. El punto de entrada es `bash Scripts/build-standalone.sh`. Obtiene submódulos y las dos dependencias fijadas por SHA-256, prepara el emparejamiento local y los iconos y archiva el esquema LiveContainer sin firma. Las acciones históricas del repositorio están dirigidas a otras variantes y no sirven para esta rama.
3. El empaquetador local `.github/build_github.sh` conserva el archivo de Xcode, valida el contenido antes de crear la salida y rechaza sobrescribirla. El resultado previsto es `BloomBox-Standalone.ipa` sin firmar. El verificador comprueba las extensiones, el idioma, los temas y los esquemas y rechaza componentes del firmador antiguo.
4. Un instalador autorizado debe firmar la app, sus frameworks y todas las extensiones con sus identificadores y perfiles válidos. Configura un único grupo dedicado común a la app, LiveProcess, ShareExtension, JITHelper y LaunchAppExtension. Ajusta los grupos de llavero y las capacidades según lo que el perfil permita. No añadas permisos que el perfil no autorice. Comprueba la firma y las capacidades finales antes de instalar. Si el instalador descarta extensiones o grupos, la instalación puede resultar incompatible.

## Pruebas pendientes en dispositivo

* Abrir en frío y en modo avión, completar el asistente sin cuenta y reiniciar. Cambiar entre escritorio, Minimal y GameBox. Verificar perfiles, temas, widgets, carpetas, fondo y biblioteca privada después de cerrar y reabrir.
* Usar una invitada sintética propia desde Archivos, Compartir y una tienda de prueba. Cancelar y reintentar. Probar los accesos de lanzamiento, las extensiones y el regreso al launcher. Comprobar que una instalación nativa muestra el aviso externo.
* Comprobar RAM+ con y sin permiso, un P12 inválido, equipo distinto y credencial de prueba válida. Comprobar acceso tras bloquear/desbloquear, eliminación e inicio de invitada compatible. Revisar que no aparezcan datos de la credencial en registros ni preferencias.
* Actualizar una instalación de prueba con el mismo perfil, verificar los marcadores de escritorio y la ausencia de solicitudes de cuenta, renovación, accesos antiguos y notificaciones de caducidad. Probar de nuevo la actualización desde el instalador externo antes de considerar una instalación con datos reales.
