# BloomDownload: panel de descargas
El panel se presenta en `BloomDownloadOverlay` dentro del launcher. Es una hoja de cristal en la misma jerarquía, no una segunda presentación modal: usa APIs de SwiftUI de iOS 15 para material, arrastre y transición. La carpeta ROMs conserva su hoja de Archivos.

- `DownloadUI/DownloadSheet.swift`: filtros y resumen real por perfil, controles de minimizar y arrastrar, limpieza de completadas y estado vacío.
- `DownloadCard.swift`: conecta las acciones existentes de cancelar, elegir y revisar. «Abrir» un juego reutiliza la ruta del launcher y aparece solo si el juego pasa la comprobación existente; «Ver carpeta ROMs» no cambia.
- `StoreIconView.swift`: toma la carátula **de la ficha del catálogo** por `BBMiniDownloadRequest.artwork` o desde el botón de ROM; Accretion usa `item.icon`, BloomBox Store `current.catalogIcon`, y las tiendas externas sus JPEG embebidos. El gestor solo conserva estos metadatos; `BBStoreImages` aplica los límites y la caché existentes. No se inspecciona el archivo descargado para crear el icono.
- `ProgressBarShine.swift`, `SegmentedFilter.swift` y `Color+BloomboxDownload.swift`: vistas y colores. La velocidad se estima a partir de los bytes que ya reporta el gestor, nunca se simula. Si no hay un total válido, no se muestra un porcentaje.
- `DownloadPreviews.swift`: seis ejemplos de Xcode, incluyendo pausa como diseño solamente. El gestor actual no admite suspensión/reanudación y no se añadió esa operación; las tarjetas reales no muestran un botón que no funcione.

Prueba en iPhone: iniciar varias descargas desde dos catálogos, verificar que se mantienen al minimizar; alternar los filtros, cancelar una, completar una ROM y un IPA, comprobar Archivos e instalador, y limpiar completadas sin alterar los archivos. Repetir con una carátula ausente, tamaño desconocido, texto grande, Reducir movimiento y Reducir transparencia.
