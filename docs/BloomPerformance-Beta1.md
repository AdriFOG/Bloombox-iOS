# BloomBox 4.2 Beta 1 · BloomPerformance Engine

La base es Alpha 5 validada inicialmente en un iPhone 14 Pro con iOS 27.0. Se integran sus mejoras con los arreglos visuales de Home y Nova y con GameBox Música de `70eded7`. Alpha 6 / BloomMetal Lab queda pendiente, sin implementación y fuera de los requisitos de Beta 1.

## Ajustes → Personalización → BloomPerformance

La selección se guarda para este host y se aplica al instante. Una instalación nueva o un valor desconocido usan Inteligente. Los tres escritorios comparten la caché de imágenes. GameBox añade la precarga de portadas al dejar quieto el foco. El tope de caché es orientativo: la disponibilidad de memoria y las pausas por lanzamiento o aviso de memoria de Alpha 5 pueden reducirlo más.

| Perfil a temperatura nominal | Tope de caché con menos de 5 GiB / desde 5 GiB físicos | Máximo de vecinos | Espera tras el gesto |
|---|---|---|---|
| Inteligente | 32 / 64 MiB | 1 / 2 | 320 / 180 ms |
| Máximo rendimiento | 40 / 64 MiB | 2 | 120 ms |
| Equilibrado | 32 / 40 MiB | 1 | 320 ms |
| Ahorro energético | 16 / 16 MiB | 0 | Precarga suspendida |

A temperatura moderada (fair), los perfiles activos usan el presupuesto equilibrado. Ahorro energético conserva su límite inferior. El modo de bajo consumo de iOS y el estado térmico serio suspenden la precarga y limitan la caché a 16 MiB. En estado crítico el tope baja a 8 MiB. Al recuperarse el sistema vuelve a aplicar el perfil elegido. Se usan notificaciones públicas de Foundation. Se conservan los límites de memoria disponible, la pausa durante los gestos, el modo gráfico seguro y Reducir movimiento. Las portadas visibles siguen cargándose bajo demanda con la resolución anterior. Se mantienen el diagnóstico local de MetricKit y su opción existente para registrar métricas.

## Verificación reproducible

En macOS, desde el repositorio:

```sh
swiftc -parse-as-library LiveContainerSwiftUI/Views/BloomBox/BloomPerformanceEngine.swift Tests/bloom-performance-engine/main.swift -o /tmp/bloom-engine-tests
/tmp/bloom-engine-tests
python3 Tests/gamebox-media-bridge/test_snapshot.py
python3 Tests/bloom-scheduler/test_extraction.py
```

La primera prueba usa la misma selección de perfil y las mismas notificaciones que el host con entradas térmicas y de energía controladas. En el dispositivo, abrir Ajustes → Personalización, pasar por los cuatro perfiles y observar el tope y los vecinos. Activar y desactivar Bajo consumo con GameBox abierto, recorrer el carrusel, abrir Música y retomar el foco. Revisar Home y Nova con el mismo fondo, arrastre y Reducir movimiento. Reabrir BloomBox para comprobar persistencia. Probar Archivos/tienda, firma y renovación SideStore/BloomSign, apertura con JIT y retorno con RAM+. Registrar estado térmico únicamente si iOS lo comunica durante uso normal. Los resultados sintéticos y una IPA íntegra no miden FPS, RAM real ni autonomía.
