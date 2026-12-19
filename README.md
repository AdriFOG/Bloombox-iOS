# BloomSide Lab · prototipo iOS
Proyecto independiente. No instala BloomBox ni modifica su navegación Clásica.
Abre BloomSideLab.xcodeproj con Xcode, elige iPhone y pulsa Run. Para un iPhone
físico selecciona tu equipo en Signing & Capabilities. Requiere iOS 16 o superior.
No tiene dependencias ni permisos especiales.

## Qué probar en el iPhone
- Pantalla vertical: desliza hacia dentro desde el centro del lateral izquierdo,
  ligeramente separado del borde (12–40 pt respecto al área segura). Debe seguir
  moviéndose el punto de prueba y contar el toque, sin incrementar «Cancelados».
- Primer gesto: una vibración y una marca morada. Segundo gesto en menos de 1.6 s:
  aparecen Inicio, Recientes y Acciones rápidas. Un solo gesto nunca abre.
- Espera más de 1.6 s; el siguiente gesto solo prepara. Desliza hacia afuera o
  verticalmente: no activa. Toca fuera para cerrar; los tres botones imprimen la
  acción simulada. Hay un botón de acceso accesible de prueba.
- Gira al otro lado: prueba ambos horizontales. La ruta prefiere el lado con
  menos intrusión según el área segura; si son simétricos, usa la izquierda.
  Prueba también el Centro de notificaciones y el indicador de Inicio.
- Prueba Reducir movimiento, salir de la app con el panel abierto y regresar.
  Para integrar en un juego real hay que comprobar los gestos: una app invitada
  en otra escena puede no entregar sus toques a este mismo árbol de vistas.

## Qué reutilizar
Copia Sources/SideSwipeGate.swift (reglas puras) y
Sources/BloomSideNavigation.swift (UIKit), no LabApp.swift. Adjunta el componente
a una vista contenedora que también reciba los toques de juego. Llama layout()
desde viewDidLayoutSubviews, reset() al ocultar/cambiar el juego, y detach()
cuando desmontes el contenedor. Conecta onAction a las tres acciones reales.
El primer gesto solo observa, no crea una vista encima del juego ni pide anular
gestos del sistema. Validar primero en el contenedor real; conservar Clásico
como fallback. No integrado en BloomBox.

Pruebas de la máquina de estados (macOS):
```sh
swiftc Sources/SideSwipeGate.swift Tests/main.swift -o /tmp/bloom-side-tests
/tmp/bloom-side-tests
```
