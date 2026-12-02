<!--
SPDX-FileCopyrightText: 2026 Evert Daniel Romero Garrido <tlaniapbx@gmail.com>
SPDX-License-Identifier: GPL-3.0-or-later
-->
# Copyright - tlania-prosody-auth

Este documento no constituye asesoría legal ni una certificación de cumplimiento legal. Los datos
provienen de las cabeceras de los archivos, de `NOTICE`, de `THIRD_PARTY.md` y del historial de git;
los valores desconocidos se escriben `NOASSERTION`.

Tlania PBX es un proyecto independiente de código abierto basado en Issabel 5. Los avisos de
copyright originales se conservan sin cambios en cada archivo (el origen de este repositorio está
descrito en `docs/legal/PROVENANCE.md`). El titular del crédito de Tlania es Evert Daniel Romero
Garrido <tlaniapbx@gmail.com>; se registra solo para modificaciones propias verificadas o para
archivos originales, nunca para código de origen externo (*upstream*).

## Titulares por componente

| Componente | Titulares | Original o modificado | Licencia |
|---|---|---|---|
| setup/usr/share/tlania/privileged/prosodygroup | 2017 Issabel Foundation; The Initial Developer of the Original Code is PaloSanto Solutions (cabecera) | Modificado por Tlania (modificaciones 2026 Evert Daniel Romero Garrido) | GPL-2.0-only (cabecera «(GPL) Version 2») |
| otros archivos (módulo y configuración de Prosody, pruebas, debian/, CI, documentación) | Issabel Foundation and contributors; PaloSanto Solutions S.A. (nombres colectivos de `NOTICE`); 2026 Evert Daniel Romero Garrido para los archivos nuevos | Heredados u originales de Tlania; no se afirma la autoría por archivo | Sin cabecera: licencia no determinada |

## Original y trabajo de Tlania

- **Original:** setup/usr/share/tlania/privileged/prosodygroup:13 dice «(GPL) Version 2» sin cláusula de versión posterior: GPL-2.0-only. Todos los demás archivos no llevan cabecera de licencia. `LICENSE` es la GPLv3 y `NOTICE` dice GPL-3.0-or-later. Licencia original por archivo de los archivos sin cabecera: NOASSERTION.
- **Modificaciones de Tlania:** prosodygroup fue modificado por Tlania (cabecera). El módulo y los archivos de configuración de Prosody, el complemento de systemd, las pruebas, el empaquetado de Debian, la CI y la documentación fueron confirmados por Evert Daniel Romero Garrido; de mod_auth_tlania.lua git muestra solo un cambio de nombre mecánico de issabel a tlania (2026-11-21), por lo que la autoría anterior es NOASSERTION.
- Los avisos de copyright, los autores, los titulares y los avisos de licencia originales se conservan sin cambios; no se quitó ni se reemplazó ninguno.
- El crédito de Tlania se añade solo para modificaciones verificadas o archivos originales, nunca para código heredado.
- El texto de la cabecera de cada archivo determina su licencia; las etiquetas de `LICENSE`, `NOTICE`, `README.md` y `debian/copyright` no la sustituyen.
- Los componentes de terceros conservan sus propios titulares y licencias (ver `THIRD_PARTY.md`).

## Archivos sin licencia determinada

Los archivos sin cabecera de licencia se asignan en `REUSE.toml` a `LicenseRef-Tlania-Unresolved`:
la licencia no está determinada y ese marcador no concede ninguna licencia. El registro de casos
pendientes está en `reports/license-audit/unresolved-licenses.csv`, en el repositorio
[tlania-distro](https://github.com/tlaniapbx/tlania-distro).

El logotipo y el arte de `docs/images/` no tienen licencia ni autor documentados: el titular
declarado es Evert Daniel Romero Garrido y la licencia no está determinada.

La distribución Tlania deriva de Issabel (Issabel Foundation and contributors), que a su vez deriva
de Elastix (PaloSanto Solutions S.A.); issabelPBX deriva de FreePBX 2.x. El linaje se conserva en
`NOTICE`. El nombre y el logotipo de Tlania, como marca, no están licenciados por la concesión de
derechos de autor.

## Excepción de licencia por archivo

`setup/usr/share/tlania/privileged/prosodygroup` es GPL-2.0-only según su propia cabecera (línea 27
«(GPL) Version 2»; etiqueta SPDX en la línea 15; sin cláusula de versión posterior). Es un script
auxiliar privilegiado independiente que se ejecuta como proceso propio (`tlania-helper prosodygroup`,
línea 45), no código enlazado con el resto del paquete, que se declara GPL-3.0-or-later. Aquí no se
decide si esa combinación es compatible: está señalada para revisión legal (tlania-distro,
`docs/legal/LEGAL-RISKS.md`).
