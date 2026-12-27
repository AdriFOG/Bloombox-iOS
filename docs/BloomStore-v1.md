# BloomStore v1 · BloomBox 5.2

Propuesta implementada en la rama de desarrollo para revisión. [Guía de creación Legacy](BloomBox-Community-Stores.md).

## Para creadores

En **Tiendas → + Tienda → Crear tienda**, completa el diseño y las fichas de apps o ROMs. En **Vista previa** puedes consultar el tamaño estimado. Elige **Exportar tienda → BloomStore (.bstore)** para Archivos o selecciona el formato junto a **Compartir catálogo**. La app genera una copia local. El creador decide si la comparte y dónde la aloja. Solo incluye material propio o con autorización. Las fichas y el arte local se consultan sin conexión. Las descargas necesitan acceso a sus orígenes.

En **Añadir tienda externa** importa desde Archivos o pega una URL HTTPS pública terminada en `.bstore` o `.json`, sin parámetros ni fragmento. Para paquetes usa la URL final sin redirecciones. Revisa autor, origen y dominios antes de guardar y activar. Para actualizar una copia local vuelve a importar una revisión superior con el mismo identificador. Para retirar una fuente usa **Mis catálogos**. Si detectas contenido indebido, comunica al responsable del catálogo o del alojamiento la URL pública, la revisión y el identificador de ficha. Omite datos personales y secretos.

En **Borradores** abre una copia para convertirla. El editor mantiene sus límites de 100 fichas y 1 MiB por borrador. Si una tienda es mayor puedes consultarla desde Tiendas. Para 5.1 usa **JSON Legacy**. Lee esquemas 1 y 2 y exporta esquema 2 hasta 256 KiB. Es posible que necesites completar la descripción de la tienda o acortar textos a 300 caracteres al exportar. La copia JSON omite inventario y revisión. El original y las suscripciones se conservan. Un archivo importado directamente aparece sin verificar. **Verificado por BloomBox** depende de la decisión explícita del directorio firmado. Revisa cada descarga aunque la tienda tenga esa etiqueta.

**English** — Choose Export store → BloomStore or JSON Legacy. Use Files or Share. Open a copy in Drafts to convert, within 100 listings and 1 MiB. Legacy for 5.1 omits revision and inventory. Add an external store from Files or its final public HTTPS URL. Review source, domains and permissions. Links are public. Never include private credentials.

**Português (Brasil)** — Em Exportar loja, escolha BloomStore ou JSON Legacy. Use Arquivos ou Compartilhar. Para converter, abra uma cópia em Rascunhos, até 100 itens e 1 MiB. Legacy para 5.1 omite a revisão e o inventário. Adicione a loja por Arquivos ou pela URL HTTPS pública final. Confira a origem, os domínios e as permissões. Os links são públicos. Nunca inclua credenciais privadas.

## Contrato del archivo

La referencia ejecutable es `BBStoreDraft.export(archiveRevision:)` con `BBStoreArchive`, `BSZip`, `BSJSON` y `BSDatabase` en BloomBoxCommunityCatalog.swift. UTType exportado `com.bloombox.store`, extensión `bstore`. HTTP admite application/vnd.bloombox.store, application/octet-stream y application/zip. Se conserva el transporte público con TLS y comprobaciones de destino, tipo, límites, espacio y cancelación.

* ZIP clásico STORE de un disco. Máximo 16 MiB incluido el directorio y 1 027 archivos. Cabeceras canónicas, versiones 20, fecha DOS 1980-01-01, hora, atributos y flags a cero. Nombres ASCII únicos. Directorio central en el orden de las entradas, con CRC32, tamaños y offsets exactos. Sin compresión, extras, comentarios, cifrado, enlaces, rutas arbitrarias, ejecutables ni descriptores. Reempaquetar con un ZIP genérico puede invalidarlo. Solo se escribe el SQLite con nombre constante en un directorio temporal privado.
* JSON UTF-8 compacto, propiedades ordenadas por JSONEncoder con sortedKeys y withoutEscapingSlashes. Las claves opcionales ausentes se omiten. Se exige igualdad de bytes al recodificar. Cualquier campo adicional, duplicado o versión desconocida invalida la lectura.
* `manifest.json` hasta 256 KiB, con formatVersion y minimumReader iguales a 1, id, name, author, kind (apps o roms), revision entera de 1 a 9007199254740991, count de 1 a 10 000, bloomLinkVersion 0 e inventory. Cada elemento de inventory tiene path y sha256 hexadecimal minúsculo. La lista está ordenada por ruta ASCII, incluye todos los demás archivos una vez y excluye el manifiesto. El hash de todo el ZIP queda fuera del propio ZIP.
* `appearance.json` hasta 64 KiB. Forma BBStoreDraft schemaVersion 2, apps vacío, sin campos JPEG y con las categorías, paleta, icono, portada y enlaces públicos declarativos del editor. Se comprueba la concordancia con el manifiesto. Hasta 24 categorías. Las consolas reutilizan las categorías ROM. Los textos pertenecen al autor en un solo idioma por ficha.
* `catalog.sqlite` hasta 12 MiB, SQLite 3, páginas de 4096 bytes, sin WAL. DDL y orden exactos de BSDatabase.schema. Tabla listings(pos INTEGER PRIMARY KEY, id, category, name, body), con id único e índices de categoría y nombre por posición. Posiciones contiguas desde cero. body es un BLOB JSON de hasta 16 KiB que contiene app (BBStoreDraft.App sin iconJPEG) e image opcional. Se validan proyecciones, categorías, IDs y URLs. La lectura usa immutable, modo de solo lectura, trusted_schema desactivado, query_only, límites de sentencias y ejecución e integrity_check. Las consultas paginadas devuelven 50 IDs y enlazan sus parámetros. Las búsquedas conservan el texto validado en memoria para unificar las fuentes.
* Recursos opcionales `resources/icon.jpg`, `resources/cover.jpg` y `resources/<sha256>.jpg`. Los iconos admiten 256 × 256 y 24 KiB, la portada 960 × 540 y 64 KiB. Se valida cada JPEG distinto al importar. Se reutilizan recursos iguales, sin conservar bitmaps de cada ficha. Las imágenes de ficha se leen por rango cuando se solicitan.
* Los paquetes se guardan aparte del plist. Se escribe el archivo por UUID y hash y se sustituye atómicamente el puntero del registro. Un fallo de descarga, validación, cuota o escritura conserva la versión anterior. Se rechazan revisiones menores o de igual número con bytes distintos. Las preferencias siguen vinculadas al UUID y los favoritos al UUID y al ID de ficha. El editor usa milisegundos Unix o la revisión anterior más uno, el mayor. El límite de 12 suscripciones se mantiene. Se usa la comprobación de disco existente, con reserva de 128 MiB y margen para copias.

## Contrato opcional para el directorio

Se propone un arreglo adicional `packagesV1` en el payload firmado schemaVersion 1. Se mantienen `stores`, `storesV2`, las listas de bloqueo y los destacados Legacy. Un lector anterior puede ignorar el arreglo. No incluyas rutas .bstore en campos Legacy. Solo se ha ampliado el consumidor. La coordinación y publicación del productor se hacen por separado.

Cada registro añade al modelo Store los campos obligatorios del ejemplo generado en `directory-unsigned.json`. Usa manifestPath `bloombox-store.bstore` o la variante con sufijo Legacy, catalogFormat `bstore-v1`, catalogRevision igual a la interna, catalogSHA256 del ZIP completo y catalogOrigin exactamente `https://raw.githubusercontent.com/<propietario>/<repo>/<commit de 40 hex>/<manifestPath>`. El origen es inmutable. La URL numérica de Contents se conserva como identidad estable de la suscripción. Las revisiones se descargan del origen firmado por el transporte acotado, sin base64. Se verifica la identidad pública de repositorio y propietario antes y después, además del hash antes de abrir. El indicador verified sigue siendo explícito. El directorio exige firma P-256 y revisión creciente. La identidad autorizada para transferencias incluye revisión, hash y origen. Tras una retirada, la copia local puede conservarse aunque deje de estar autorizada. Un fallo de red mantiene la política previa de última instantánea firmada. Una retirada aún no recibida no se puede detectar sin conexión.

## Recuperar, convertir y buscar

**Tiendas** y **Mis catálogos** conservan el UUID de las copias que no pueden abrir. Libera espacio o recupera el archivo y pulsa **Reintentar**. Quitar la copia requiere confirmación y conserva aplicaciones, ROMs y borradores. Los registros pendientes cuentan para el máximo de 12. Si un registro ilegible impide comprobar la identidad, resuélvelo antes de añadir otra tienda. La reserva de lectura usa el tamaño real del SQLite.

Para migrar una suscripción JSON local, abre una copia del JSON en Borradores, expórtala como BloomStore e impórtala desde Archivos. Revisa autor y dominios antes de **Confirmar migración**. Deben coincidir identificador, autor, tipo, fichas y destinos, incluidos enlaces del creador. La operación conserva UUID, favoritos y visibilidad. Los cambios de contenido se publican después con una revisión superior. La conversión no vincula un origen HTTPS diferente ni concede la marca **Verificado por BloomBox**.

La búsqueda combina fuentes activas con la página indicada de hasta seis tiendas en vista previa. Usa los controles de página para consultar otras tiendas. El recuento indica resultados de las fuentes cargadas. Cada ampliación muestra hasta 48 resultados más en orden global dentro del conjunto actual. Las vistas previas comparten un máximo de 96 MiB de bytes de catálogo y la caché del directorio conserva hasta 32 MiB y 12 entradas. Estos límites excluyen texto decodificado, índices, descargas en curso y fichas abiertas. No son una garantía sobre la memoria total del proceso.

**English** — Retry unavailable copies from Stores or My catalogs. Confirm a local JSON migration only after reviewing its identity and links. Search covers active sources and the displayed page of preview stores.

**Português (Brasil)** — Tente abrir as cópias indisponíveis em Lojas ou Meus catálogos. Confirme a migração do JSON local depois de conferir a identidade e os links. A busca inclui as fontes ativas e a página de lojas em prévia exibida.

## Publicación futura del directorio

El productor externo deberá validar el paquete y mantener un historial por propietario numérico, repositorio numérico y nombre de archivo. Al firmar un nuevo directorio debe incrementar la revisión global, conservar los campos Legacy y aplicar los bloqueos a ambos formatos. El máximo conjunto es de seis tiendas por repositorio. Mantén los destacados en JSON mientras el selector de destacados solo admita esos nombres.

* Cada paquete nuevo usa una revisión mayor. Se permite una nueva ubicación firmada con igual revisión y SHA-256 idéntico. Un cambio de bytes requiere subir la revisión. Para retirar contenido, elimina su entrada o aplica el bloqueo y firma una revisión global superior. Una restauración de contenido previo también debe avanzar la revisión del paquete.
* La aplicación conserva los máximos aceptados aunque se retire una entrada. Omite una revisión inferior o un hash contradictorio sin impedir la retirada de otras tiendas. La instantánea firmada y el historial local se reemplazan juntos. El historial local solo puede restringir autorizaciones. Se conserva además la copia del sobre JSON para lectores antiguos.
* Se admiten hasta 10 000 identidades históricas de paquetes. Si se alcanza ese límite se omiten identidades nuevas. La primera instalación y la pérdida del almacenamiento local requieren que el productor mantenga su propia política de revisiones.
* Antes de publicar, comprueba con consumidores 5.1 y 5.2 la lectura Legacy, las credenciales públicas de repositorio y propietario, el hash del ZIP completo, el origen fijado, una retirada durante una descarga y la recuperación ante una instantánea no válida. La última instantánea firmada puede seguir vigente sin red.

## BloomLink Protect

Versión 0 significa enlaces públicos. Evita credenciales y parámetros temporales. Las páginas admiten anclas de sección simples (por ejemplo, #actualizar), conservadas literalmente; los enlaces de descarga directa de ROM y los orígenes del catálogo siguen sin fragmentos. Se rechazan usuario y contraseña en URL, fragmentos con parámetros, payloads codificados o campos de credenciales y parámetros de consulta fuera de id, v, usp, export, download, source y dl. El creador debe revisar que el texto y los valores permitidos sean públicos. Los hashes detectan corrupción y solo autentican procedencia si una fuente confiable los vincula al paquete. La importación directa no confiere autenticidad.

Para una versión futura se propone conservar públicamente dominio, origen, autor, licencia, identificador de enlace y consentimiento. La integridad debe vincular catálogo, revisión, ficha, dominio y destino exacto. Una revisión autorizada debe poder examinar el destino. Mantener validación HTTPS, tipos, archivo y permisos en cada descarga. Cualquier versión no admitida se rechaza sin conversión automática. Quedan pendientes la gestión de claves, licencias, modelo de amenazas y revisión independiente. Esta versión carece de cifrado, servidor y cuentas de pago.

## Pruebas reproducibles

Desde la raíz usa Python 3 y Swift en modo 5. En macOS utiliza el SDK con CryptoKit, ImageIO y SQLite3. En Linux el arnés usa OpenSSL, libsqlite3 y un módulo de sistema SQLite3. Si hace falta, crea en un directorio auxiliar un module.modulemap con `module SQLite3 [system] { header "/usr/include/sqlite3.h" link "sqlite3" export * }` y define SQLITE_FLAGS con `-I` seguido de su ruta. La prueba de firma usa Python cryptography y las de archivos necesitan libarchive. El directorio de ejemplos debe ser nuevo.

```sh
python3 Tests/bloomstore/run.py --fixtures /tmp/bloomstore-fixtures
python3 Tests/bloomstore/signed.py
python3 Tests/community-multi/run.py
bash Tests/community-directory/test-wire.sh LiveContainerSwiftUI/Views/BloomBox/BloomBoxCommunityCatalog.swift
python3 Tests/native-store/routes.py
python3 Tests/native-store/installation-ui.py
bash Tests/download-archives/run.sh
python3 Tests/bloom-download/run.py
python3 Tests/bloom-download/test_sheet.py
python3 Tests/drive-rom/run.py
```

Los ejemplos de prueba usan solo fichas ficticias. La respuesta HTTP, el almacenamiento y las aprobaciones se aíslan en el arnés. Linux reemplaza ImageIO con un JPEG conocido. El ensayo signed.py crea una clave P-256 efímera de prueba y verifica los sobres con Python. Swift usa una lista cerrada de esos bytes para ejercitar la persistencia y la coordinación de solicitudes. Aún hay que validar CryptoKit y el canal de distribución real en Apple. El ejemplo de contrato generado es un payload sin firmar y no se debe publicar. Antes de integrar prueba en iPhone los selectores, la hoja de compartir, VoiceOver, idiomas, archivos dañados, cancelación y espacio insuficiente. Comprueba también TLS, cambios de propietario, retirada mientras hay una descarga pendiente y apertura sin conexión.
