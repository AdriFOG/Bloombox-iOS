# App Store nativa de BloomBox

## Entradas

En Minimal, Tiendas abre la tienda dentro del Dock. Las pestañas visitadas permanecen montadas. Inicio vuelve al feed. El botón + permite instalar una app o administrar los catálogos de BloomBox, actualizar sus datos y ajustar las sugerencias externas. Crear tienda abre el editor de borradores y exportación local descrito en [Tiendas externas](BloomBox-community-pilot.md). Home y GameBox conservan su presentación en hoja. Las colecciones originales, los ports de iPhone y el acceso existente a los repositorios siguen disponibles desde el final de la cuadrícula. La tienda no añade fuentes de SideStore.

## Contratos

- BloomBoxStorefront.swift mantiene el buscador, los filtros, el orden alfabético, las páginas de 48 y los favoritos locales por origen e identificador. Las tarjetas destacadas son exclusivamente de BloomBox. La consulta se normaliza y filtra fuera del hilo de UI.
- BloomBoxRemoteStores.swift conserva el parser curado de esquema 1, 120 entradas y 300 KB. Las fichas curadas conservan detección de instalación, advertencias, confirmación, validación del enlace y SHA-256.
- BloomBoxStoreIndex.swift exige el manifiesto administrado de esquema 1, la entrada Accretion activa, el origen exacto y la política externa sin revisar con confirmación. Conserva la primera ficha externa por bundle ID sin distinguir mayúsculas. Un bundle curado siempre prevalece. Sin identificador curado no hay inferencia por nombre.
- La caché del JSON externo se escribe atómicamente en Caches y puede ser purgada por iOS. Se valida de nuevo al abrir. Un manifiesto que desactive o retire la entrada invalida la copia. Sin conexión no se conoce una desactivación aún no recibida. Los favoritos guardan identificadores, no binarios. Las imágenes solo tienen caché en memoria.
- BloomBoxStoreTransport.swift solo solicita los dos JSON y recursos gráficos permitidos. Rechaza redirecciones, controla tamaño y tiempo y reduce las imágenes antes de presentarlas. Ver descarga abre el navegador bajo confirmación, con dominio visible. El navegador gestiona la respuesta final y sus redirecciones. No se sondea la disponibilidad de binarios. Un filtro de host no garantiza el destino DNS del navegador.

## Elegibilidad

Una URL con extensión IPA es solo una candidata. La autorización de la instalación curada procede del catálogo propio con modo guest, origen aprobado, nombre de archivo coincidente, GitHub Releases por HTTPS y SHA-256. El instalador de BloomBox vuelve a calcular la huella tras la descarga. Accretion por sí sola nunca autoriza una instalación. Para usar esa ruta curada se exige la misma URL exacta y huella de una entrada autorizada y coincidencia de identificador si está publicado. La huella debe proceder del mismo registro de versión que la URL. Se conserva la prioridad de fichas curadas y se exige confirmación de riesgo para cada acción externa. Si falta un requisito se indica en la ficha y se mantiene la opción de ver la descarga cuando hay enlace válido.

Inicio añade hasta tres sugerencias externas aleatorias con origen visible, mantiene los identificadores durante la visita y excluye coincidencias por bundle con la lista curada. Las fichas y los iconos reutilizan la tienda nativa.

## Verificación

La fase de pruebas del workflow fiable ejecuta Tests/native-store/routes.py y compila el índice de producción con Tests/native-store/Fixtures.swift. Usa 6.000 registros sintéticos, coincidencias con 35 registros locales, favoritos serializados, búsqueda con acentos, un archivo inválido, reapertura sin red y desactivación. No utiliza IPAs.

En dispositivo, abrir Tiendas desde Minimal, cambiar el tema, buscar un nombre y una palabra inexistente, alternar filtros y orden, cargar otra página y abrir ambas clases de ficha. Cancelar el enlace externo. Guardar una favorita, salir, bloquear la red y volver a entrar. Comprobar que se consultan los datos almacenados y se identifica su origen. Volver a Inicio y revisar el Dock. La verificación de código y la compilación no acreditan gestos ni rendimiento real en iPhone.

## Importación local desde una ficha externa

El usuario autoriza importar un archivo concreto mediante el deslizador de descarga directa o al tocar Descargar junto a la URL elegida. El lector de páginas admite HTML estático de hasta 1 MiB y muestra hasta veinte enlaces IPA del mismo dominio. No ejecuta scripts ni abre ventanas. Se interrumpe si cambia la URL seleccionada salvo un salto HTTPS directo desde un activo GitHub Releases al CDN de activos con ruta, firma en la URL y nombre coincidentes. Esta asociación depende de la respuesta TLS de GitHub y no acredita la autoría del binario. Para páginas incompatibles queda Ver descarga, que sale del flujo interno.

La IPA se escribe en bloques de hasta 64 KiB. Se reserva espacio para la descarga pendiente, dos veces el tamaño de la IPA para importar y 128 MiB de margen. Es una estimación, la extracción puede necesitar más. Sin longitud declarada se muestra el total desconocido y se exige el cierre de la transferencia o el bloque terminal, además de la inspección de la IPA. Se comprueba la estructura, la identidad de la app y la huella publicada si existe. La huella calculada localmente permite detectar cambios antes de la importación y no acredita procedencia ni seguridad. El importador habitual mantiene sus decisiones sobre conflictos y firma. Para verificar en iPhone, usar una IPA propia y probar también cancelar y volver a abrir la ficha.
