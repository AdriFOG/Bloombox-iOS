# BloomBox 4.0 Beta 1 — Guided Setup & Diagnostics

**Experimental pre-release.** Version 4.0.0 (build 40001). The stable 3.6.0 release remains the recommended default.

## English

- **Interactive quick start:** seven essential steps after the setup wizard, with real control highlights, guided actions and saved progress. The selected iOS Home, Nova, Hybrid or GameBox interface is respected. No installation is required to finish.
- **Learning center:** 27 optional topics, available again in Settings; improved dismissal and touch handling.
- **GameBox:** guided library, installation and controller setup, with Modules and JIT in its menu.
- **BloomBox Inspector:** opt-in per-app launch logs, installed-package analysis, memory samples, JIT history, available system diagnostics and exportable .log files. Up to 40 sessions are retained.
- **BloomBox Lab:** tap the version seven times in Settings to access onboarding reset and experimental reset tools. Destructive actions require confirmation; shared storage, signing and pairing are protected.
- **Credits and acknowledgments:** bilingual recognition of original work, upstream projects, contributors, references and licenses.
- **Stability:** more reliable transition from the wizard, and smaller SwiftUI compilation units.

### Validation and limitations

The development build passed the complete automated pipeline. This beta is rebuilt from main and its IPA is checked for integrity, version, bundled SideStore, extensions and SHA-256 before publication. Real-device verification of all launcher walkthroughs and native diagnostic paths is still needed. An interrupted log is a clue, not necessarily the confirmed reason for a crash; iOS restricts access to system crash reports. The reset tool intentionally does not erase shared data, signing or pairing. This is not the final 4.0 feature set.

Back up important data before updating; retain your signing identity, app identifier and extensions. Do not uninstall first. See [installer requirements and security notes](BloomBox-3.5.0-Release-Notes.md).

## Español

- **Inicio rápido interactivo:** siete pasos esenciales después del asistente, con círculos sobre controles reales, acciones guiadas y progreso guardado. Respeta la interfaz elegida: iOS Home, Nova, Híbrido o GameBox. No exige instalar nada para finalizar.
- **Centro de aprendizaje:** 27 temas opcionales que puedes volver a consultar en Ajustes; mejoras en el cierre y la respuesta táctil.
- **GameBox:** recorrido por biblioteca, instalación y mandos, con Módulos y JIT accesibles desde su menú.
- **BloomBox Inspector:** análisis del paquete instalado, registro de arranque opcional por app, muestras de memoria, historial JIT, diagnósticos disponibles y exportación de archivos .log. Conserva hasta 40 sesiones.
- **BloomBox Lab:** toca siete veces la versión en Ajustes para acceder al reinicio de bienvenida y herramientas experimentales de restablecimiento. El borrado requiere confirmación; se protegen los datos compartidos, la firma y el emparejamiento.
- **Créditos y agradecimientos:** reconocimiento bilingüe del trabajo original, proyectos base, colaboradores, referencias y licencias.
- **Estabilidad:** transición más fiable entre asistente y tutorial, y división del código SwiftUI para facilitar la compilación.

### Pruebas y limitaciones

La build de desarrollo superó todas las comprobaciones automáticas. Esta beta se recompila desde main y verifica la integridad de la IPA, versión, SideStore integrado, extensiones y SHA-256 antes de publicarse. Falta validar en dispositivos reales todos los recorridos y rutas nativas de diagnóstico. Un registro interrumpido es una pista, no una causa confirmada de crash; iOS limita el acceso a sus informes. El restablecimiento no elimina intencionalmente los datos compartidos, firma o emparejamiento. No incluye todavía todas las funciones planeadas para la versión final 4.0.

Respalda tus datos antes de actualizar, conserva la identidad de firma, el identificador y las extensiones. No desinstales primero. Consulta los [requisitos y notas de seguridad](BloomBox-3.5.0-Release-Notes.md).

**Version / Versión:** 4.0.0 (40001).
