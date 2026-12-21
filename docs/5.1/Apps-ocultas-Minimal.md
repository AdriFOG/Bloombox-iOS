# BloomBox 5.1 · Apps ocultas en Minimal

**Implementado: 100 % del alcance de este cambio.**  
**Probado en iPhone: 0 %.** Sin compilación de IPA, publicación ni validación física.

## Mejoras implementadas

- Se quitó «Acceso privado» del fondo del cajón de Minimal. Con el cajón cerrado, el (+) conserva su menú y comportamiento.
- El centro del Dock cambia de (+) a candado según el avance real del gesto, y regresa a (+) al cerrar.
- El candado cerrado tiene halo morado (#7C3AED) y sacudida: 3 ciclos de 1,8 s. Con Reducir movimiento se muestra estático.
- Se reutiliza la autenticación de propietario del dispositivo existente (Face ID o código). Al desbloquear, el cajón muestra la cuadrícula de apps ocultas con los iconos del launcher y un fundido corto, sin hoja de apps.
- El candado abierto vuelve a bloquear al tocarlo. Cerrar el cajón, cambiar de perfil o salir de BloomBox también bloquea y limpia la búsqueda privada.
- La búsqueda normal no usa el inventario oculto. La búsqueda privada solo opera dentro de la vista autenticada. No se cambia el desbloqueo global ni se omiten las comprobaciones particulares de la app al abrirla.
- El cohete, las demás pestañas, el menú de (+) y el acceso privado de los otros escritorios se conservan.

## Validación pendiente en iPhone

1. Arrastrar lento, hacer un gesto rápido y cancelar un arrastre. Comprobar que el icono sigue el cajón y que al estar arriba abre el menú de siempre.
2. Abrir con Face ID, cancelar, y probar el código de respaldo. Confirmar cuadrícula, icono real, menú contextual y apertura.
3. Buscar el nombre de una app oculta antes y después de bloquear. Cerrar, cambiar de perfil o ir a segundo plano durante y después de autenticar; no debe reaparecer al volver.
4. Medir las tres sacudidas; repetir con Reducir movimiento activado y confirmar que no haya halo animado ni sacudida.
