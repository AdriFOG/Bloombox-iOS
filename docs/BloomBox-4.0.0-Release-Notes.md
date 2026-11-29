# BloomBox 4.0 — A new generation

**Stable release / Versión estable · v4.0.0 · build 40009**

## Español

BloomBox 4.0 reúne las mejoras de las betas desde 3.6.0 en una versión estable.

### Escritorios y personalización
- Selector visual de interfaces renovado: iOS Home, Nova Launcher y GameBox, con capturas reales más nítidas, tarjetas translúcidas y símbolos animados.
- El escritorio Híbrido se migra a iOS Home con apertura automática de GameBox para juegos compatibles; la preferencia es opcional y se guarda por perfil.
- Novedades incluye accesos directos a Instalar, Apariencia, Actualizaciones e Interfaz.
- Nova recibe una pantalla de instalación consistente con iOS Home y protección contra pulsaciones accidentales durante la animación del cajón.

### GameBox
- Nuevo escritorio Switch HOME inspirado en consolas, con modos claro y oscuro; se conserva el escritorio V2 Liquid Glass.
- Navegación por mando, repetición de dirección, foco de juegos y menús, información de control conectado y accesos a biblioteca, álbum, noticias, tienda y herramientas.
- Ajustes de GameBox por categorías y opciones por juego, con controles táctiles y por mando. Menús más legibles y protección de interacciones detrás de ellos.
- Nueva galería visual de temas con los iconos de los juegos instalados, vista previa ampliable, aplicación explícita, opciones y favoritos persistentes.
- Estilos Clásico, V2 Liquid Glass, Switch Color, Minimal, Arcade, Noche y Switch HOME claro. Se conserva la importación y descarga de Switch-ish de Playnite; Personalizados muestra el tema importado.
- Se conservan SAFE, carátulas, fondos, perfiles, controles Nikaido y rutas de lanzamiento/JIT existentes.

### Actualizaciones
- Centro de actualizaciones con canales Stable, Beta y Nightly, historial, descarga automática opcional y preferencia de solo Wi-Fi.
- Las versiones estables siempre se anuncian; Beta y Nightly son opcionales e independientes. Novedades muestra una tarjeta contextual solo cuando existe una actualización elegible.
- Verificación del tamaño, SHA-256, identidad y extensiones de la IPA oficial antes de la instalación mediante SideStore integrado.
- Descarga e instalación separadas; almacenamiento persistente de la IPA verificada, lectura de atributos actuales, copia independiente para el instalador y limpieza fuera de la instalación.
- Registro de etapas y errores del actualizador exportable desde Ajustes > Actualizaciones.
- Avisos nativos sujetos a permisos de iOS; comprobaciones en segundo plano oportunistas.

### Ajustes, perfiles y créditos
- Ajustes reorganizados por categorías: Personalización, Actualizaciones, Seguridad, Configuración avanzada, Diagnóstico, Centro de aprendizaje y Acerca de BloomBox.
- Tarjetas translúcidas, bordes discretos y cabecera con foto y nombre del perfil activo; acceso a Cuenta Apple cuando está disponible, o a Seguridad como alternativa.
- Créditos bilingües con acceso destacado y borde RGB animado que respeta Reducir movimiento; se conservan atribuciones, licencias y referencias históricas.

### Aprendizaje, diagnóstico y estabilidad
- Inicio rápido interactivo después del asistente, adaptado al escritorio elegido, con controles destacados, acciones guiadas y progreso persistente.
- Centro de aprendizaje con temas opcionales y acceso desde Ajustes.
- BloomBox Inspector: diagnóstico optativo por app, sesiones de lanzamiento, análisis del paquete, muestras de memoria, historial JIT y exportación de registros; conserva hasta 40 sesiones.
- BloomBox Lab: herramientas de diagnóstico y reinicio experimental, accesibles mediante siete toques en la versión. Los reinicios destructivos requieren confirmación y protegen almacenamiento compartido, firma y emparejamiento.
- Correcciones de navegación del asistente, manejo de toques, estado de perfiles y modularización de vistas SwiftUI.

### Alcance y recomendaciones
La Beta 8 pasó la compilación y el empaquetado automatizados; el mantenedor confirmó los arreglos anteriores y aprobó visualmente los nuevos Ajustes en su dispositivo. La galería de temas y el flujo completo de actualización en diferentes configuraciones todavía requieren pruebas de uso adicionales. Esta release se recompila y valida por separado antes de publicarse. No se incluye un editor de temas personalizados nuevo, BloomTunnel, instalación remota multidispositivo ni la integración completa de las funciones de SideStore en la interfaz de BloomBox. Los permisos y límites de firma siguen dependiendo de Apple y de la configuración del usuario; la publicación automática de nightlies sigue pausada. Antes de actualizar, respalda tus datos y conserva la identidad de firma, identificador y extensiones; no desinstales primero. Consulta las [notas de seguridad del instalador](BloomBox-3.5.0-Release-Notes.md).

## English

BloomBox 4.0 brings together the beta improvements since 3.6.0 in one stable release.

### Launchers and customization
- Redesigned visual interface picker: iOS Home, Nova Launcher and GameBox, with sharper real previews, translucent cards and animated ambient symbols.
- Hybrid migrates to iOS Home with automatic GameBox routing for compatible games; the preference is optional and profile-specific.
- News shortcuts for Install, Appearance, Updates and Interface.
- Nova receives the consistent iOS Home installation screen and accidental tap protection during drawer animations.

### GameBox
- Console-inspired Switch HOME in dark and light modes; the original V2 Liquid Glass desktop remains available.
- Controller navigation, directional repeat, game/menu focus, connected controller status and access to library, artwork album, news, store and tools.
- Categorized settings and per-game options, with touch and controller input, more readable menus and protected background interactions.
- Visual theme gallery using installed game icons, expandable previews, explicit application, options and persistent favorites.
- Classic, V2 Liquid Glass, Switch Color, Minimal, Arcade, Night and light Switch HOME styles. Existing Playnite Switch-ish import/download is retained; Custom lists the imported theme.
- SAFE mode, artwork, backgrounds, profiles, Nikaido controls and existing launch/JIT routes are retained.

### Updates
- Update center with Stable, Beta and Nightly channels, version history, optional automatic downloads and Wi-Fi-only preference.
- Stable releases are always announced; Beta and Nightly alerts are independent opt-ins. News displays one contextual card only for eligible updates.
- Official IPA size, SHA-256, identity and extension verification before installation through bundled SideStore.
- Separate download/install steps, persistent verified IPA storage, live file attribute checks, independent installer handoff copy and cleanup outside installation.
- Exportable updater stage/error logs in Settings > Updates.
- Native notifications depend on iOS permissions; background checks are opportunistic.

### Settings, profiles and credits
- Categorized Settings: Personalization, Updates, Security, Advanced, Diagnostics, Learning Center and About BloomBox.
- Translucent cards, subtle borders and active-profile photo/name; Apple Account access when available, otherwise Security.
- Bilingual credits with a dedicated animated RGB-accented entry that respects Reduce Motion; attribution, licenses and historical references retained.

### Learning, diagnostics and stability
- Interactive post-wizard quick start, adapted to the chosen launcher, with highlighted real controls, guided actions and persistent progress.
- Optional Learning Center topics accessible from Settings.
- BloomBox Inspector: opt-in per-app diagnostics, launch sessions, package analysis, memory samples, JIT history and log export; retains up to 40 sessions.
- BloomBox Lab: diagnostic and experimental reset tools accessed by tapping the version seven times; destructive resets require confirmation and protect shared storage, signing and pairing.
- Wizard navigation, touch handling, profile state and SwiftUI view modularization improvements.

### Scope and recommendations
Beta 8 passed automated compilation and packaging; the maintainer reported earlier bugs fixed and approved the new Settings appearance on-device. Additional real-device coverage of the theme gallery and end-to-end updates across configurations is still recommended. This stable release is rebuilt and validated separately before publication. A new custom theme editor, BloomTunnel, multi-device remote installation and fully native SideStore UI integration are not included. Apple signing limits and permissions still depend on the account and setup; automatic nightly publishing remains paused. Back up important data, preserve signing identity, bundle identifier and extensions, and do not uninstall first. See the [installer security notes](BloomBox-3.5.0-Release-Notes.md).
