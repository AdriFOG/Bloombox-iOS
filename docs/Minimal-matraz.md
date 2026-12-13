# Instalación en Minimal

El matraz usa el progreso del instalador de BloomBox. Hasta recibir avance se mantiene bajo y sin porcentaje. Al completar, la barra queda llena mientras siga visible. La etiqueta blanca tiene fondo negro al 62 % para proteger la legibilidad con acentos claros. La prueba de contraste calcula el peor caso sRGB sobre blanco, sin capturar píxeles del dispositivo.

El botón + usa interpolación de fotogramas en SwiftUI compatible con el destino mínimo. Se priorizaron los tiempos explícitos de 0,55 s para el rebote, 0,60 s para llenar, 0,38 s para vaciar y 2,6 s para el pulso, sin multiplicar la velocidad otra vez por 1,8.

En iPhone probar instalación de una invitada propia desde el botón + y desde la ficha, cancelación, error y éxito. Comprobar el acento con varios perfiles, VoiceOver, Reducir movimiento, retorno desde segundo plano, tamaños de Dock y toques rápidos. Confirmar que iOS Home y Nova conservan su aviso.
