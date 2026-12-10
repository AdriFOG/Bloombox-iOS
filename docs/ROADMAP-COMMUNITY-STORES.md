# BloomBox · Próxima actualización — Tiendas de la comunidad

**Estado:** roadmap propuesto · **sin implementar**  
**Versión y fecha:** por definir; no promete lanzamiento  
**Lugar previsto:** BloomBox AppStore → **Tiendas alternas**  
**Objetivo:** que cualquier persona cree y comparta una tienda de apps o ports *sin saber programar*, sin alojar sus catálogos ni IPAs en servidores de BloomBox.

> Este documento describe una propuesta. No habilita nuevas fuentes ni modifica instaladores, seguridad, compilaciones o la tienda actual.

## 1. Experiencia: sencilla y dentro de la AppStore

- [ ] Añadir **Tiendas alternas** como sección de la AppStore existente, sin crear otra aplicación.
- [ ] Mostrar tres accesos: **Explorar tiendas**, **Mis tiendas** y **Crear mi tienda**.
- [ ] Buscar por nombre, autor o descripción; distinguir claramente las tiendas independientes de las fuentes oficiales de BloomBox.
- [ ] Agregar una tienda por **enlace HTTPS**, **QR** o resultado de búsqueda, siempre con confirmación.
- [ ] Guardar las tiendas seguidas **localmente en el iPhone**; permitir quitarlas, reordenarlas y actualizarlas.
- [ ] Respetar el idioma, el tema y el rendimiento de la interfaz de BloomBox.

## 2. Creador de tiendas sin código

- [ ] Asistente visual para nombre, descripción, icono, portada, colores y datos del creador.
- [ ] Editor de fichas: nombre de la app, descripción, categoría, versión, capturas, compatibilidad, crédito del autor y enlace **externo** de descarga.
- [ ] Vista previa antes de publicar, verificación de campos y opción de guardar borradores locales.
- [ ] **Exportar catálogo** como archivo compatible para alojarlo donde prefiera el creador.
- [ ] Opción guiada **Publicar en GitHub** con autorización explícita; nunca pedir ni almacenar contraseñas o tokens de larga duración.
- [ ] Generar **enlace compartible** y **QR** de la tienda publicada.
- [ ] Permitir editar y publicar nuevas versiones del catálogo sin lanzar otra IPA de BloomBox.
- [ ] Explorar compatibilidad de lectura de fuentes **AltStore**; documentar diferencias antes de prometer importación total.

## 3. Descubrimiento sin infraestructura propia

- [ ] Para tiendas públicas de GitHub, estudiar búsqueda de **repositorios** identificados con un tema acordado (por ejemplo, `bloombox-store`); verificar que contienen un catálogo válido.
- [ ] Consultar GitHub directamente desde el dispositivo, respetando límites de su API y mostrando errores de búsqueda de forma clara.
- [ ] Permitir **agregar por URL/QR** cualquier tienda externa válida, incluso si no aparece en el buscador.
- [ ] Mantener las suscripciones y el último catálogo válido en caché local para funcionar temporalmente sin conexión.
- [ ] No mantener un índice central de terceros en servidores de BloomBox, ni actuar como intermediario de sus descargas.
- [ ] Aclarar que una tienda no está verificada por Bloombox solo por aparecer en resultados públicos.

## 4. Protección frente a DDoS, abusos y catálogos maliciosos

- [ ] **No descargar ni consultar todas las tiendas a la vez**: cargar únicamente al abrir la sección o actualizar una fuente concreta, con límites de concurrencia.
- [ ] Usar caché, intervalos mínimos de actualización, solicitudes condicionales cuando la fuente lo permita y reintentos con espera creciente.
- [ ] Si la fuente no responde, mostrar el último catálogo válido y un aviso de **temporalmente fuera de servicio**, sin congelar la AppStore.
- [ ] Imponer límites de tamaño del JSON, número de fichas, imágenes, redirecciones, tiempos de espera y descargas simultáneas.
- [ ] Aceptar solo **HTTPS** y bloquear accesos a direcciones locales/privadas o rutas peligrosas mediante URLs y redirecciones; evitar usar el iPhone para atacar terceros.
- [ ] Interpretar catálogos como **datos**, jamás ejecutar HTML, JavaScript ni código remoto recibido de una tienda.
- [ ] Revisar identificadores, formatos y campos; bloquear contenido engañoso y esquemas de URL inesperados.
- [ ] Reutilizar los controles de instalación que ya existan en BloomBox: confirmación, verificación de integridad cuando se disponga de huella confiable y validación antes de instalar.
- [ ] Mostrar el dominio real de origen y pedir consentimiento antes de enviar al usuario a un enlace de terceros.
- [ ] Ofrecer **Bloquear tienda** y **Reportar enlace** sin necesitar un servidor central. Documentar que el reporte debe tener un destino explícito (por ejemplo, repositorio/autor), sin prometer moderación automática.

**Límite importante:** alojar el catálogo en GitHub u otro proveedor puede mejorar la disponibilidad, pero **no garantiza inmunidad ante DDoS**. Que BloomBox no aloje las IPAs tampoco elimina toda posible responsabilidad legal por contenido ilícito.

## 5. Reglas para contenido y confianza

- [ ] Catálogos y archivos pertenecen y se alojan en infraestructura del **creador o terceros**, no en servidores de BloomBox.
- [ ] Identificar autor, fuente, permisos solicitados si se conocen y si el archivo está verificado o no.
- [ ] Prohibir suplantación, malware, enlaces fraudulentos y contenido que infrinja derechos sin autorización.
- [ ] No incluir ni recomendar por defecto repositorios de copias piratas de videojuegos.
- [ ] Mantener el aviso de que **el usuario decide instalar contenido externo bajo su responsabilidad**, sin presentar esa advertencia como sustituto de controles técnicos.
- [ ] Las tiendas no pueden modificar ajustes, perfiles, sistema de firma ni permisos de Bloombox.

## 6. Orden de desarrollo propuesto (cuando se autorice)

- [ ] **Fase A — Especificación:** formato del catálogo, reglas de validación, compatibilidad con fuentes existentes y diseño de pantallas.
- [ ] **Fase B — Lectura:** añadir tienda por URL, caché local, pantalla de tienda y fallos de red seguros.
- [ ] **Fase C — Creador:** editor visual, exportación, vista previa y publicación opcional en GitHub.
- [ ] **Fase D — Descubrimiento:** búsqueda pública, favoritos, enlaces y QR.
- [ ] **Fase E — Seguridad y pruebas:** límites de tráfico, fuentes hostiles, errores de red, bloqueo, compatibilidad y UX.

## 7. Criterios para considerar lista la actualización

- [ ] Crear y exportar una tienda desde un iPhone **sin escribir código**.
- [ ] Publicarla en alojamiento externo y permitir que otro usuario la agregue sin pasar por servidores de BloomBox.
- [ ] Buscar tiendas públicas cuando el proveedor permita la consulta; URL/QR funcionan como alternativa.
- [ ] Una tienda caída o malformada **no afecta las demás ni bloquea la AppStore**.
- [ ] Ningún catálogo remoto puede ejecutar código, acceder a la red local ni provocar consultas masivas.
- [ ] Instalaciones y descargas conservan controles de seguridad y consentimiento.
- [ ] No se modifican SideStore, JIT, RAM+, tweaks ni otros módulos sin aprobación.
- [ ] Pasan las pruebas automatizadas de límites, caché, URLs y aislamiento, más pruebas reales en iPhone.

---

**Alcance de esta rama:** **únicamente este documento de roadmap**. Sin cambios de Swift, sin workflow nuevo, sin compilación, sin merge a `main` y sin publicación de la función.