# Instalador de BloomBox y MediaBloom

La carpeta [web](../web/) conserva los archivos y la licencia de [la versión original](https://github.com/AdriFOG/Bloombox-iOS-Installer/commit/d1e1d3b69fe352affda7a456c8c092c61513e96b). Para mantener el historial de ambos proyectos, integrar la rama con un merge normal, sin squash ni rebase.

Para probar la página, ejecutar `python3 -m http.server 8080 --directory web` y abrir http://localhost:8080/. Comprobar las dos apps, las guías, los videos y los enlaces a las versiones estables.

## Cambio de dirección

1. Mantener el instalador anterior activo. Revisar si el repositorio de iOS ya tiene un sitio en Pages antes de cambiar la configuración.
2. Una vez integrada la rama, elegir GitHub Actions como origen de Pages en el repositorio de iOS, establecer la variable de repositorio `INSTALLER_PAGES` en `enabled` y ejecutar Installer website desde main. Después, los cambios en web se publican automáticamente.
3. Confirmar la URL devuelta por Pages y probar la instalación en iPhone. La dirección prevista es https://adrifog.github.io/Bloombox-iOS/. Actualizar enlaces de documentación y referencias al código del instalador, incluidos TERMS.md y PRIVACY.md.
4. Solo después de validar, colocar la plantilla de abajo en las páginas HTML del sitio anterior. Mantener los archivos enlazados directamente y conservar una copia del sitio previo para poder revertir el cambio.

```html
<!doctype html>
<html lang="es"><meta charset="utf-8"><title>BloomBox</title>
<a href="https://adrifog.github.io/Bloombox-iOS/">Abrir instalador</a>
<script>
const target = new URL(location.href)
target.pathname = target.pathname.replace(/^\/Bloombox-iOS-Installer(\/|$)/, '/Bloombox-iOS/')
if (target.href !== location.href) location.replace(target.href)
</script></html>
```

Para volver atrás, restaurar las páginas anteriores y desactivar la variable. Desactivar la variable frena futuros despliegues y deja la última publicación disponible.
