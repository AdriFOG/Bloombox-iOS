# App Store nativa de BloomBox

## Entradas

En Minimal, Tiendas y la opción Tiendas del botón + abren la tienda dentro del Dock. Inicio vuelve al feed. Home y GameBox conservan su presentación en hoja. Las colecciones originales, los ports de iPhone y el acceso existente a los repositorios siguen disponibles desde el final de la cuadrícula. La tienda no añade fuentes de SideStore.

## Contratos

- BloomBoxStorefront.swift mantiene el buscador, los filtros, el orden alfabético, las páginas de 48 y los favoritos locales por origen e identificador. Las tarjetas destacadas son exclusivamente de BloomBox. La consulta se normaliza y filtra fuera del hilo de UI.
- BloomBoxRemoteStores.swift conserva el parser curado de esquema 1, 120 entradas y 300 KB. Las fichas curadas conservan detección de instalación, advertencias, confirmación, validación del enlace y SHA-256.
- BloomBoxStoreIndex.swift exige el manifiesto administrado de esquema 1, la entrada Accretion activa, el origen exacto y la política externa sin revisar con confirmación. Conserva la primera ficha externa por bundle ID sin distinguir mayúsculas. Un bundle curado siempre prevalece. Sin identificador curado no hay inferencia por nombre.
- La caché del JSON externo se escribe atómicamente en Caches y puede ser purgada por iOS. Se valida de nuevo al abrir. Un manifiesto que desactive o retire la entrada invalida la copia. Sin conexión no se conoce una desactivación aún no recibida. Los favoritos guardan identificadores, no binarios. Las imágenes solo tienen caché en memoria.
- BloomBoxStoreTransport.swift solo solicita los dos JSON y recursos gráficos permitidos. Rechaza redirecciones, controla tamaño y tiempo y reduce las imágenes antes de presentarlas. Enlaces de terceros se abren fuera de la tienda bajo confirmación, con dominio visible. El navegador gestiona la respuesta final y sus redirecciones. La tienda no descarga ni instala esos binarios, ni verifica que sigan disponibles. Un filtro de host no garantiza el destino DNS del navegador.

## Verificación

La fase de pruebas del workflow fiable ejecuta Tests/native-store/routes.py y compila el índice de producción con Tests/native-store/Fixtures.swift. Usa 6.000 registros sintéticos, coincidencias con 35 registros locales, favoritos serializados, búsqueda con acentos, un archivo inválido, reapertura sin red y desactivación. No utiliza IPAs.

En dispositivo, abrir Tiendas desde Minimal, cambiar el tema, buscar un nombre y una palabra inexistente, alternar filtros y orden, cargar otra página y abrir ambas clases de ficha. Cancelar el enlace externo. Guardar una favorita, salir, bloquear la red y volver a entrar. Comprobar que se consultan los datos almacenados y se identifica su origen. Volver a Inicio y revisar el Dock. La verificación de código y la compilación no acreditan gestos ni rendimiento real en iPhone.
