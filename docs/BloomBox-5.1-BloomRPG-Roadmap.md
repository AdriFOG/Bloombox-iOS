# BloomBox 5.1 — Roadmap: BloomRPG

**Estado: pendiente para 5.1.** No implementar en 5.0 ni iniciar compilaciones por este documento.

## Objetivo
Ampliar GameBox → RPG Legacy con soporte para RPG Maker XP, VX y VX Ace mediante MKXP-Z para iOS, manteniendo EasyRPG para RPG Maker 2000/2003. Conservar la interfaz de BloomBox y evitar aumentar innecesariamente el peso de la IPA principal.

## Fase 1 — Prueba de viabilidad (prioridad alta)
- [ ] Probar la IPA oficial de Empo como invitada en BloomBox, sin modificar el motor.
- [ ] Validar en iPhone físico (iPhone 14 Pro, iOS 27.0): arranque, gráficos, audio, controles, guardado y cierre.
- [ ] Mantener ContainerGuard activo; comprobar aislamiento entre juegos y limitar los permisos a las carpetas autorizadas.
- [ ] Verificar si funciona sin JIT ni RAM+; no activarlos por defecto sin evidencia.

## Fase 2 — Biblioteca unificada
- [ ] Reutilizar BloomBoxRPGGameLibrary y la interfaz RPG Legacy de la rama 5.0.
- [ ] Detectar 2000/2003 mediante RPG_RT.ldb + RPG_RT.lmt; XP/VX/VX Ace mediante Game.ini, archivos Scripts y extensiones RGSS (.rxdata, .rvdata, .rvdata2, .rgssad, .rgss2a, .rgss3a).
- [ ] Identificar el motor correcto, mostrarlo en la ficha y ofrecer instalación del módulo si falta.
- [ ] Integrar biblioteca, tiendas y juegos locales con rutas canónicas dentro de Documents/ROMs; mantener límites del escáner y rechazar enlaces simbólicos y rutas fuera de los directorios autorizados.
- [ ] Abrir el juego seleccionado y no solo el menú del reproductor. Preservar guardados por juego; no sustituir archivos existentes sin confirmación.

## Fase 3 — Módulo opcional
- [ ] Evaluar un reproductor invitado dedicado que use MkxpCore.framework y el puente GameCore.h, aprovechando dependencias precompiladas y versiones fijadas.
- [ ] Probar lanzamiento directo, retorno a GameBox, controles táctiles, orientación y manejo de errores.
- [ ] Usar el flujo de instalación y firma existente; nunca cargar código remoto sin validar su procedencia, integridad y firma. No desactivar ContainerGuard ni ampliar permisos para resolver incompatibilidades.
- [ ] Medir tamaño real de la IPA del módulo, memoria, tiempos de arranque y estabilidad. El motor, Ruby y ANGLE deben quedarse fuera de la IPA base si el enfoque invitado resulta viable.
- [ ] Conectar el catálogo de módulos y BloomDownload para instalación opcional y actualizaciones, con versiones y hashes verificados.

## Fase 4 — BloomPerformance y compatibilidad
- [ ] Evaluar gamecore_getAverageFPS() y gamecore_getTargetFPS() para mostrar FPS reales si el puente está disponible.
- [ ] Probar al menos un juego autorizado de XP, VX y VX Ace; comprobar guardados, scripts Ruby, RTP requeridos y cambios de juego.
- [ ] Documentar incompatibilidades con scripts personalizados, DLL de Windows y recursos faltantes.
- [ ] MV/MZ (WebKit) y PSDK quedan como ampliaciones posteriores, fuera del alcance inicial.

## Licencias y referencias
- [Empo](https://github.com/mateo-m/empo-app) — GPL-3.0, revisar términos adicionales y créditos.
- [MKXP-Z Apple Mobile](https://github.com/mateo-m/mkxp-z-apple-mobile) — motor iOS; conservar licencias y atribuciones de cada dependencia.
- BloomBox usa AGPL-3.0. Revisar obligaciones de distribución de fuentes y avisos antes de publicar cualquier integración. No reutilizar nombre, icono ni identidad de Empo en un fork.
- En la auditoría de diciembre de 2026, Empo v0.14.0 pesaba 102.3 MB y el paquete de desarrollo MKXP-Z v39, 81 MB (varias plataformas). No equivalen al tamaño final de un módulo iOS.

## Criterio para considerar terminado
Soporte XP/VX/VX Ace validado en dispositivo real, lanzamiento desde GameBox, guardados independientes, protección activa, descarga opcional, ausencia de regresiones en EasyRPG y documentación de licencias. Sin fusionar a main, compilar o publicar hasta autorización explícita.

**Complejidad estimada:** media-alta; el riesgo principal es la integración del motor invitado, firma, ciclo de vida y aislamiento. La compatibilidad real aún no está confirmada.
