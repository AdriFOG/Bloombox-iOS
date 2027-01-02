# Tiendas de BloomBox · BloomBox stores

[Español](#español) · [English](#english) · [Guía web / Web guide](https://adrifog.github.io/Bloombox-iOS-Installer/tiendas.html)

> **5.2 · BloomStore** — [Guía, límites y compatibilidad de .bstore / Guide / Guia](BloomStore-v1.md). Las instrucciones JSON de esta página siguen siendo válidas para Legacy.

## Español

Crea y comparte catálogos de apps o ROMs. BloomBox genera el JSON; cada creador aloja y publica su propio catálogo.

> Algunos nombres de botones corresponden a la versión de prueba. Esta guía no anuncia una nueva versión ni cambia los requisitos del instalador.

### Crea tu tienda

1. En Tiendas, toca **+ Tienda → Crear tienda**. En versiones anteriores, usa **+ → Crear tienda** desde Minimal.
2. Elige **Aplicaciones** o **ROMs**. Completa el nombre, autor y descripción de la tienda. Puedes añadir icono, portada y botones con tus enlaces.
3. Añade una ficha por título. Escribe su nombre y su propia descripción. En una tienda de ROMs elige la consola, por ejemplo NES o NDS.

<img src="https://raw.githubusercontent.com/AdriFOG/Bloombox-iOS-Installer/main/assets/tiendas/vista-tiendas.png" width="240" alt="Maqueta de Tiendas con el botón + Tienda a la derecha del contador de apps">
<img src="https://raw.githubusercontent.com/AdriFOG/Bloombox-iOS-Installer/main/assets/tiendas/menu-mas-tienda.png" width="240" alt="Maqueta de la hoja inferior: Añadir tienda externa y Crear tienda">

*Maquetas de la interfaz de prueba: ubicación de **+ Tienda** y sus dos opciones.*

### Pon cada enlace en su campo

1. **Página original HTTPS:** una página pública del proyecto o repositorio, sin parámetros. Se usa para conocer el proyecto y es obligatoria.
2. **Descarga directa HTTPS (solo ROMs):** el enlace opcional al archivo compatible con la consola. En GitHub, copia el enlace **Raw** del archivo para este campo; no uses el enlace Raw de una carpeta.
3. Cuando la descarga directa recibe un archivo compatible, BloomBox lo guarda en **Archivos → ROMs → consola** sin instalar ni abrir el emulador. Si no incluyes el enlace directo, se abre la página original.

### Exporta y publica

1. Toca **Exportar tienda** o **Guardar en Archivos** para obtener `bloombox-store.json`. Si el editor señala una ficha, revisa su propia descripción y sus enlaces.
2. Sube el JSON a la raíz de tu repositorio público de GitHub, manteniendo el nombre exacto. Puedes guardar tus ROMs autorizadas en subcarpetas como `roms/nes/`; el JSON va fuera de ellas.
3. Comparte el enlace **Raw** del JSON, por ejemplo `https://raw.githubusercontent.com/tu-usuario/tu-tienda/main/bloombox-store.json`. BloomBox no sube archivos ni publica en tu nombre.

### Importa o administra una tienda

1. En **Tiendas → + Tienda → Añadir tienda externa**, acepta el aviso si aún no lo has hecho. Pega el enlace HTTPS al JSON o importa el archivo desde Archivos. Confirma el catálogo y sus dominios antes de guardarlo.
2. Al confirmar **Guardar y activar**, el nuevo catálogo aparece en Inicio y Tiendas. Puedes desactivarlo en **Mis catálogos** (solo se oculta); actualizarlo no cambia tu elección. **Quitar tienda** elimina la copia local, no lo que ya instalaste o descargaste.

### Haz que BloomBox pueda encontrar tu tienda

1. En GitHub, abre **About / Acerca de → ⚙ → Topics / Temas** y añade `bloombox-store`. La etiqueta facilita que BloomBox encuentre el repositorio; no aprueba ni añade la tienda automáticamente.
2. BloomBox muestra las tiendas aprobadas a partir de un directorio firmado. Las actualizaciones de ese directorio no requieren reinstalar la app.
3. Puedes importar un catálogo directo sin esperar a que se incluya en el directorio. Estar listado no certifica que sus archivos sean seguros, compatibles o estén libres de errores.

### Distribuye solo contenido autorizado

1. Publica únicamente apps, imágenes y ROMs propias o con permiso de distribución. Revisa el origen antes de descargar. Para una prueba rápida usa una ROM homebrew creada por ti.

---

## English

Create and share app or ROM catalogs. BloomBox generates the JSON; creators host and publish their own catalogs.

> Some button names refer to the test build. This guide does not announce a new release or change the installer requirements.

### Create your store

1. In Stores, tap **+ Store → Create store**. On earlier builds, use **+ → Create store** from Minimal.
2. Choose **Apps** or **ROMs**. Add your store name, author and description. You can add an icon, banner and buttons for your links.
3. Add one listing per title, with its own name and description. For a ROM store select the console, such as NES or NDS.

<img src="https://raw.githubusercontent.com/AdriFOG/Bloombox-iOS-Installer/main/assets/tiendas/vista-tiendas.png" width="240" alt="Stores mockup showing the + Store button next to the app count">
<img src="https://raw.githubusercontent.com/AdriFOG/Bloombox-iOS-Installer/main/assets/tiendas/menu-mas-tienda.png" width="240" alt="Bottom sheet mockup showing Add external store and Create store">

*Test interface mockups: the **+ Store** button and its two options.*

### Use the right link in each field

1. **Original HTTPS page:** a public project or repository page without query parameters. It tells readers about the project and is required.
2. **Direct HTTPS download (ROMs only):** an optional link to a file compatible with the console. On GitHub, copy the file’s **Raw** link for this field; do not use a raw folder link.
3. A compatible direct download is saved in **Files → ROMs → console** without installing anything or launching an emulator. Without a direct link, BloomBox opens the original page.

### Export and publish

1. Tap **Export store** or **Save to Files** to get `bloombox-store.json`. If the editor flags a listing, check that listing’s own description and URLs.
2. Upload the JSON to the root of your public GitHub repository and keep the exact filename. You can keep authorized ROMs in folders such as `roms/nes/`; the JSON goes outside that folder.
3. Share the **Raw** link, for example `https://raw.githubusercontent.com/your-user/your-store/main/bloombox-store.json`. BloomBox does not upload files or publish on your behalf.

### Import or manage a store

1. In **Stores → + Store → Add external store**, accept the notice if you haven't already. Paste the HTTPS JSON link or import the file from Files. Confirm the catalog and its domains before saving.
2. Confirm **Save and enable** to show the new catalog in Home and Stores. You can turn it off in **My catalogs** (this only hides it); refreshing it preserves your choice. **Remove store** removes the local catalog without deleting installed apps or downloads.

### Help BloomBox discover your store

1. In GitHub, open **About → ⚙ → Topics** and add `bloombox-store`. The topic helps BloomBox discover your repository; it does not automatically approve or add your store.
2. BloomBox shows approved stores from a signed directory. Updating the directory does not require reinstalling the app.
3. You can import a direct catalog without waiting for it to be listed. A listing is not a guarantee of file safety, compatibility or quality.

### Only distribute authorized content

1. Publish apps, images and ROMs you own or have permission to distribute. Check the source before downloading. For a quick test, use a homebrew ROM you made yourself.
