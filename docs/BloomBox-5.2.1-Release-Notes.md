## Login hotfix / Corrección de inicio de sesión
- BloomSign now identifies BloomBox in its own Apple authentication requests, addressing the reported -20970 error.
- If sign-in is still rejected, the message clarifies that the error does not necessarily mean the password is wrong. No automatic retry or account reset occurs for this error.
- Previous 5.2.0 features, security checks, certificates and two-factor authentication remain intact. No experimental BloomMetal code is included.

BloomSign identifica BloomBox durante el inicio de sesión para corregir el error -20970. No borra sesiones, certificados ni perfiles. Si persiste el rechazo, verifica el correo de la cuenta y evita múltiples intentos.

Research credit: [SideInstaller 2.7.1](https://github.com/FrizzleM/SideInstaller/releases/tag/v2.7.1). Offline regression tests and the IPA build are checked; affected users should confirm the real login.