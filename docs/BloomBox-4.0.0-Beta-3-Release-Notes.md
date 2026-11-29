# BloomBox 4.0 Beta 3 — Automatic Updates / Actualizaciones automáticas

**Experimental prerelease / Versión preliminar experimental.** Version 4.0.0 (40003). Stable 3.6.0 remains recommended / La 3.6.0 estable sigue siendo la recomendada.

## English

- New update center: Stable, Beta and Nightly channels, manual version history and optional automatic downloads with Wi-Fi-only mode.
- Stable updates are always announced; Beta and Nightly alerts are independent opt-ins, off by default. A single contextual card appears in News below Profiles only when an eligible newer version exists.
- Downloads are checked against the official GitHub release's SHA-256, size, bundle identity and required extensions. Verified local IPA files can be passed to embedded SideStore after explicit confirmation.
- Native notifications respect iOS permissions; background checking is opportunistic and large downloads take place while BloomBox is active.
- Includes Beta 2 GameBox Switch HOME, controller navigation and redesigned settings for both themes.

### Limitations

Automated development tests passed. End-to-end self-installation and notifications still need real-device validation. Nightly publication is paused while GitHub publishing permissions are resolved. Full automatic backup is not implemented; back up important data before updating, keep the same signing identity and extensions, and do not uninstall first.

## Español

- Nuevo centro de actualizaciones: canales Stable, Beta y Nightly, historial de versiones y descarga automática opcional, con modo solo Wi-Fi.
- Las versiones estables siempre se anuncian. Los avisos Beta y Nightly son independientes y están desactivados por defecto. Una sola tarjeta aparece en Novedades, debajo de Perfiles, cuando existe una versión nueva permitida.
- La descarga verifica SHA-256, tamaño, identidad y extensiones de la IPA oficial de GitHub. La IPA local verificada se entrega a SideStore integrado después de confirmar.
- Los avisos nativos respetan los permisos de iOS. Las comprobaciones en segundo plano dependen del sistema; las descargas grandes se realizan con BloomBox activo.
- Incluye las mejoras de Beta 2: HOME de GameBox Switch, navegación con mandos y ajustes rediseñados para ambos temas.

### Limitaciones

Las pruebas automáticas de desarrollo pasaron. Falta validar en un dispositivo la instalación completa desde el actualizador y las notificaciones. La publicación Nightly queda pausada mientras se resuelven los permisos de GitHub. El respaldo automático completo no está implementado; respalda tus datos, conserva la misma identidad de firma y extensiones, y no desinstales BloomBox primero.
