# Tiendas externas y editor local

Desde Tiendas → Tiendas externas se puede elegir un archivo JSON o confirmar la consulta de una URL HTTPS pública terminada en .json. Antes de guardar se muestran el origen, el autor declarado, el número de fichas y los dominios de destino. Desliza una tienda para quitarla o actualizar una fuente remota, que vuelve a pedir confirmación. Para reemplazar un catálogo de Archivos con el mismo identificador, quita antes la copia anterior.

## Crear y editar en Minimal

En **+ → Crear tienda**, completa la identidad, elige colores y usa un símbolo o una foto. En **Apps**, crea categorías y añade fichas. Toca una ficha para editarla. Usa **Reordenar o eliminar** para cambiar el orden. Si borras una categoría, sus apps se conservan. Las fichas de **Vista previa** no abren enlaces.

Los cambios, incluso incompletos, se guardan localmente en hasta 24 borradores independientes. **Borradores** permite continuar una tienda, eliminarla o editar una copia de un JSON v1 o v2 desde Archivos. Para actualizar un catálogo conserva su identificador. En v1 añade la descripción de la tienda antes de exportar.

Usa **Guardar en Archivos** o **Compartir JSON**. El creador sube manualmente `bloombox-store.json` a su repositorio público y añade el tema `bloombox-store`. Para importarlo desde Tiendas externas comparte la URL HTTPS del JSON sin procesar. La app no publica, no gestiona credenciales de GitHub y no consulta el tema.

## Formato v2 · bloombox-store.json

El manifiesto conserva los límites y campos de v1 y exige `schemaVersion` 2. Los identificadores son estables y no dependen de los nombres ni del orden. Ejemplo mínimo sin fotos:

```json
{
  "schemaVersion": 2,
  "id": "mi-tienda",
  "name": "Mi tienda",
  "author": "Eva",
  "description": "Herramientas para iPhone",
  "icon": "star.fill",
  "cover": "orbit",
  "primary": "blue",
  "secondary": "purple",
  "categories": [{"id": "util", "name": "Utilidades"}],
  "apps": [{
    "id": "ejemplo", "name": "Ejemplo", "version": "1.0", "description": "Una ficha de prueba",
    "pageURL": "https://example.org/app", "category": "util", "icon": "cube.fill"
  }]
}
```

- La descripción de tienda admite hasta 1200 bytes. Usa un solo párrafo en todas las descripciones.
- El icono de tienda y de cada app acepta `cube.fill`, `star.fill`, `gamecontroller.fill`, `music.note`, `book.fill`, `wand.and.stars`, `leaf.fill` o `heart.fill`.
- Las portadas son `orbit`, `stripes` o `gradient`. Cada color puede ser `blue`, `green`, `teal`, `purple`, `orange`, `pink` o `graphite`.
- Solo en la raíz son opcionales `iconJPEG` y `coverJPEG`. Son JPEG en Base64 de hasta 24 KiB y 256 × 256, o 64 KiB y 960 × 540 respectivamente. Las fotos se recortan y recodifican antes de exportar. No se descargan imágenes. El límite total del JSON de 256 KiB incluye las fotos codificadas.
- Hasta 24 categorías con identificadores únicos y nombres distintos de hasta 60 bytes. Cada ficha referencia una categoría por su id o usa una cadena vacía.
- Se rechazan campos desconocidos, incluidos los de verificación. Todas las tiendas importadas son externas. Las fichas conservan el flujo de confirmación de páginas originales sin acceso al instalador.

## Formato v1

JSON UTF-8 de hasta 256 KiB con exactamente los campos siguientes. Los límites de texto se cuentan en bytes UTF-8, sin espacios de borde, controles ni etiquetas. El ejemplo sintético está en Tests/native-store/PublicFixtures.swift, fuera del producto.

| Campo raíz | Valor |
| --- | --- |
| schemaVersion | Número 1 |
| id | Hasta 80 caracteres ASCII, inicial minúscula, minúsculas, dígitos, guion, punto y guion bajo |
| name, author | Texto de hasta 100 bytes cada uno |
| apps | Entre 1 y 100 fichas |

Cada ficha exige id único con las mismas reglas, name de hasta 100 bytes, version hasta 40, description hasta 1200 y pageURL hasta 1024. La página debe usar HTTPS con nombre público, sin credenciales, puerto explícito, parámetros ni fragmento. Se admiten rutas sin extensión o terminadas en html o htm. No se admiten descargas declaradas, HTML incrustado, scripts o configuración. El formato es independiente de AltStore. La fuente administrada y las recomendaciones no leen estas suscripciones.

## Límites

Máximo de 12 tiendas locales, sin sincronización ni copias de seguridad en iCloud. Solo se consulta una fuente a petición, con un minuto entre intentos por URL y hasta 12 intentos por minuto. El cambio de identificador o una respuesta inválida conserva la copia previa. La lista local se valida al abrirla. Abrir página original pide confirmación y delega la navegación en el navegador configurado por iOS. Una extensión de ruta no acredita el contenido final. El navegador controla su propia resolución, redirecciones y descargas posteriores.

El lector HTTPS de JSON y revisión de paquetes exige dirección IPv4 pública, TLS con verificación de nombre, HTTP/1.1 y hasta tres redirecciones del mismo dominio. No admite IPv6 exclusivo ni cambios de dominio. Acepta longitud declarada o fragmentos acotados y exige tipo de contenido compatible. Plazos por salto de 15 s para JSON y 120 s para revisión. Una sola transferencia simultánea. Las copias temporales privadas se eliminan al finalizar y los restos de una interrupción se retiran al iniciar la próxima transferencia.

La ruta independiente de descarga y revisión usa el inspector de IPA invitada sin extraerla. Comprueba SHA-256 y bundle si figuran en el registro. Una coincidencia no autoriza instalar. Solo las rutas previamente autorizadas pueden instalar con confirmación independiente. No se ha descargado ningún binario de terceros durante estas pruebas.

## Pruebas de tiendas externas

El mantenedor confirmó las pruebas en un iPhone 14 Pro con iOS 27.0. Estos pasos permiten repetirlas.

En iPhone 14 Pro comprobar reloj, isla, controles, cambio de tema, giro, reapertura de hojas y retorno desde otra app. Probar con un servidor propio público y archivos propios la cancelación, revisión y el consentimiento, importar el JSON por ambas vías y reabrir sin red. Confirmar que las fichas externas solo abren la página tras autorización.
