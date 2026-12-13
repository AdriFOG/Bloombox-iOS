# Tiendas externas · Piloto A/B

Desde Tiendas → Tiendas externas se puede elegir un archivo JSON o confirmar la consulta de una URL HTTPS pública terminada en .json. Antes de guardar se muestran el origen, el autor declarado, el número de fichas y los dominios de destino. Desliza una tienda para quitarla o actualizar una fuente remota, que vuelve a pedir confirmación. Para reemplazar un catálogo de Archivos con el mismo identificador, quita antes la copia anterior.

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

Descargar y revisar limita el paquete a 256 MiB y usa el inspector de IPA invitada sin extraerla. Comprueba SHA-256 y bundle si figuran en el registro. Una coincidencia no autoriza instalar. Solo las rutas previamente autorizadas pueden instalar con confirmación independiente. No se ha descargado ningún binario de terceros durante estas pruebas.

## Validación física pendiente

En iPhone 14 Pro comprobar reloj, isla, controles, cambio de tema, giro, reapertura de hojas y retorno desde otra app. Probar con un servidor propio público y archivos propios la cancelación, revisión y el consentimiento, importar el JSON por ambas vías y reabrir sin red. Confirmar que las fichas externas solo abren la página tras autorización.
