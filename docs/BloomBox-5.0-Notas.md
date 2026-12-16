# BloomBox 5.0 · Notas de desarrollo

## Tiendas: ficha de instalación

**Estado: integrado en código.** Pasaron las pruebas locales de lógica y rutas. Pendiente compilar con Xcode y probar en iPhone; no es una versión publicada.

- Hoja oscura con fondo que toma el color del icono o la portada de la app. El tono se guarda en caché; si la imagen es casi neutra, se usa `#1f1314`. La transición respeta Reducir movimiento.
- Portada con icono grande, tarjeta que abre el catálogo de origen, datos de versión, categoría y estado, dominio de descarga, descripción e identificador de paquete cuando esté disponible.
- Aviso ámbar obligatorio para orígenes externos sin verificar. Que una tienda aparezca en BloomBox no significa que su código haya sido revisado.
- Se rediseñan el deslizador **Instalar** y las acciones **Guardar**, **Ver descarga** y **Solo revisar sin instalar**, conservando sus rutas y verificaciones actuales. Si no se completa el deslizamiento, la perilla regresa al inicio.

## Catálogo por tienda

La tarjeta de origen abre solo ese catálogo. La búsqueda y los filtros por categorías reales actualizan el contador. Al volver desde una app del catálogo se conservan la búsqueda, los filtros y la posición de la lista. El fondo conserva el tono de la ficha de origen.

**Prueba pendiente en iPhone:** abrir una app externa, entrar al catálogo de origen, guardar y desguardar, abrir la descarga, revisar sin instalar y probar el deslizador antes y después del umbral. Confirmar el cierre por gesto y por X, y revisar el contraste con iconos claros, oscuros y neutros.

La compilación independiente del fix de enlaces HTTPS no incluye este rediseño.

## Launcher iPhone: apariencia de Nova

Nova se retiró del selector de launchers. El Dock, el cajón de apps y la barra superior con reloj y batería son opciones independientes en Apariencia del iPhone. Los perfiles que usaban Nova pasan a iPhone con esos estilos activados; se conserva su configuración de la barra superior. Minimal, GameBox y el IPA independiente del fix HTTPS no cambian.

En Apariencia del iPhone se puede activar por separado la barra blanca bajo el Dock. Está apagada por defecto. La lupa reutiliza la búsqueda de Inicio; la estrella permite elegir un acceso rápido por perfil y cambiarlo al mantenerla pulsada. No se cambia el indicador de inicio de iOS.


### Vista previa en Ajustes

**Ajustes → Apariencia del iPhone** abre una sola pantalla para ver los estilos de Inicio y Cajón antes de volver al launcher. La maqueta usa iconos de ejemplo: no abre apps ni cambia el orden del Dock. Cada cambio se guarda al momento en el perfil activo. La pantalla sigue disponible desde Personalización. La configuración detallada de hora y batería conserva su pantalla.

**Prueba pendiente en iPhone:** entrar desde Ajustes y desde Personalización; alternar las cuatro opciones y comparar Inicio/Cajón con el launcher. Confirmar que el perfil A conserve sus cambios sin copiarlos al perfil B, que mantener pulsada la estrella siga abriendo las opciones de acceso rápido en el launcher real y que Minimal/GameBox no cambien. Repetir con Reducir movimiento y texto grande.
