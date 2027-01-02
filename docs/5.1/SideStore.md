# BloomBox 5.1 · Emparejamiento de iLoader

## Alcance

[SideStore #1799](https://github.com/SideStore/SideStore/pull/1799) agrega una migración durante el arranque, antes de leer el emparejamiento. Separa ALTPairingFile.mobiledevicepairing por protocolo, cambia el protocolo activo y elimina el original. La escritura usa try? y el borrado no está condicionado a una relectura correcta. Copiar el cambio tal cual puede sobrescribir un registro vigente o perder la única copia.

[SideStore #1810](https://github.com/SideStore/SideStore/pull/1810) corrige solo el submódulo Dependencies/minimuxer de fef9914c a [f7799c48](https://github.com/SideStore/minimuxer/commit/f7799c48a95a09ec4c94a8df58b0a55e0d8bb2bb). Esa revisión filtra los campos según el protocolo. No incorpora por sí misma la migración de arranque.

## Dónde aplica

- [build.yml](../../.github/workflows/build.yml) fija LiveContainer/SideStore en [044bd72a](https://github.com/LiveContainer/SideStore/tree/044bd72ad4eb270c3900bd04dc6f508d0ac474db) con submódulos. La comparación con el merge de #1810 diverge en tres commits del fork y dos de SideStore. Los tres del fork no modifican el puntero de minimuxer. El cambio pertenece al motor integrado y su dependencia, no a Vendor/HuskRPPairing.
- En ese fork, [AppBootManager.swift](https://github.com/LiveContainer/SideStore/blob/044bd72ad4eb270c3900bd04dc6f508d0ac474db/SideStore/AppBootManager.swift#L129) lee directamente. [PairingFileManager.swift](https://github.com/LiveContainer/SideStore/blob/044bd72ad4eb270c3900bd04dc6f508d0ac474db/SideStore/Core/Pairing/PairingFileManager.swift#L139) intenta el archivo heredado cuando no hay protocolo preferido y faltan los archivos específicos. Con una preferencia definida se puede omitir ese intento. Revisar también la condición repetida de rppairing en sanitizePairingFileFor antes de adaptar el filtrado para lockdown.
- [BloomSignEngineV1.swift](../../Vendor/BloomSign/BloomSignEngineV1.swift) importa explícitamente el modo remoto. [reliable-ipa.yml](../../.github/workflows/reliable-ipa.yml) reutiliza el motor verificado de v4.2.5. Se verificaron las referencias y fuentes, sin inspeccionar el ejecutable de ese artefacto. No se sustituyó por una Nightly.

## Propuesta pendiente de autorización

Probar en el fork fijado ambos cambios juntos, con archivos ficticios de cada protocolo y uno combinado. Ante un archivo heredado válido, ofrecer una importación explícita con la revisión existente. Mantener los registros activos, conservar el original, verificar la copia antes de cambiar preferencias y permitir cancelar. Evitar regeneración, registros de contenido privado y cambios silenciosos al arrancar. Probar cancelación, datos inválidos, falta de espacio, preferencia previa y dos arranques consecutivos.

Antes de adoptar el cambio, confirmar que el motor de ambas rutas de distribución usa la misma revisión probada y verificar en dispositivo la renovación con el emparejamiento ya existente. No se modificaron los archivos de emparejamiento ni el flujo de renovación.
