# BloomBox reliable IPA — handoff para Astra / seguridad

## Estado confirmado
- Workflow: `.github/workflows/reliable-ipa.yml`
- Empaquetador: `Scripts/package-reused-signer.sh`
- Prueba real sobre `main` `4c9e45677767e4838a9d027cc5b8d45b7d363b5a`: [GitHub Actions 48285162504](https://github.com/AdriFOG/Bloombox-iOS/actions/runs/48285162504), **success**.
- Artefacto generado: `BloomBox-Reliable-IPAs` (2 IPAs sin firmar y archivo SHA-256).
- Duración de esa ejecución: ~30 minutos; NO prometer 7 minutos ni rendimiento fijo.
- La prueba exitosa verifica archivo e integridad, **no sustituye pruebas en un iPhone real**.

## Regla de trabajo del usuario
- Astra está reparando seguridad en su propia rama. **No lanzar builds sobre esa rama hasta que el workflow final esté integrado, revisado y expresamente autorizado**.
- Nikaido Studio se rehace desde cero; no mezclar cambios de Nikaido con seguridad o con CI.
- No modificar `main` directamente desde una rama de trabajo. Integrar CI mediante PR revisado.

## Cómo funciona
1. Bloquear el SHA exacto de la rama solicitada.
2. Compilar **el código de esa rama** como archivo Release arm64 con Xcode.
3. Reutilizar SideStore/BloomSign **ya convertido** desde `v4.2.3`; no ejecutar `make build` del firmador en cada corrida.
4. Descargar el asset oficial `BloomBox-SideStore-unsigned.ipa` y **verificar obligatoriamente** SHA-256:
   `c09d07d9a496e57f578ffec03362e532265b65bc3fc9f730dc69981471d3a02a`.
5. Reutilizar iconos generados en el job de archivo; comprobar firmas básicas, RAM+, localización, estructura IPA y SHA del commit.
6. Subir `BloomBox-Reliable-IPAs` solo cuando todas las verificaciones pasen.

## Cómo ejecutar **después** de integrar este workflow en main
GitHub > Actions > **BloomBox - Reliable IPA (verified signer)** > **Run workflow** (solo por acción manual autorizada):
- Branch del workflow: `main`.
- `source_ref`: nombre exacto de la rama autorizada (por ejemplo, la rama de seguridad que Astra haya terminado).

La función manual `workflow_dispatch` se habilita cuando el archivo de workflow está en la rama predeterminada. Antes de integrar el PR, no anunciar que Astra puede dispararlo manualmente desde GitHub Actions.

## Limitaciones y seguridad
- Las cachés de Rust/Xcode son **aceleradores opcionales**: un fallo de caché puede alargar la compilación; no debe alterar la IPA ni la verificación del firmador.
- Si SideStore/BloomSign cambia su API o las modificaciones de seguridad afectan su puente, **revisar compatibilidad y crear un nuevo firmador confiable**. No reutilizar un binario antiguo a ciegas.
- Solo ejecutar ramas de confianza en los runners con acceso a compiladores y herramientas.
- No generar una publicación/releases desde este workflow.
- La IPA es sin firmar. Validar instalación real, login, renovación, pairing, JIT, firmas, extensiones y manejo de errores antes de distribución.

### Bloqueo de compilación de Astra
- Solo se ejecuta con `workflow_dispatch`; no responde a `push` ni `pull_request` en ninguna rama.
- La rama de seguridad permanece sin compilar hasta que el usuario autorice el primer build con el workflow integrado.
- No iniciar una construcción de la rama experimental de Nikaido; su implementación anterior se descarta y se replantea desde cero.
