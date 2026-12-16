# BloomBox 5.0 · Notas de desarrollo

## Tiendas: ficha de instalación

**Estado: en implementación.** Estas notas describen el rediseño acordado, no una versión publicada.

- Hoja oscura con fondo que toma el color del icono o la portada de la app. El tono se guarda en caché; si la imagen es casi neutra, se usa `#1f1314`. La transición respeta Reducir movimiento.
- Portada con icono grande, tarjeta que abre el catálogo de origen, datos de versión, categoría y estado, dominio de descarga, descripción e identificador de paquete cuando esté disponible.
- Aviso ámbar obligatorio para orígenes externos sin verificar. Que una tienda aparezca en BloomBox no significa que su código haya sido revisado.
- Se rediseñan el deslizador **Instalar** y las acciones **Guardar**, **Ver descarga** y **Solo revisar sin instalar**, conservando sus rutas y verificaciones actuales. Si no se completa el deslizamiento, la perilla regresa al inicio.

**Prueba pendiente en iPhone:** abrir una app externa, entrar al catálogo de origen, guardar y desguardar, abrir la descarga, revisar sin instalar y probar el deslizador antes y después del umbral. Confirmar el cierre por gesto y por X, y revisar el contraste con iconos claros, oscuros y neutros.

La compilación independiente del fix de enlaces HTTPS no incluye este rediseño.
