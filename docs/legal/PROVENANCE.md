<!--
SPDX-FileCopyrightText: 2026 Evert Daniel Romero Garrido <tlaniapbx@gmail.com>
SPDX-License-Identifier: GPL-3.0-or-later
-->
# Procedencia - tlania-prosody-auth

Este documento no constituye asesoría legal. Registra de dónde proviene `tlania-prosody-auth` para poder
rastrear la cadena de licencias. Los valores desconocidos se escriben `NOASSERTION`; ninguno se
supone.

| Dato | Valor | Evidencia |
|---|---|---|
| Repositorio de Tlania | https://github.com/tlaniapbx/tlania-prosody-auth | `git remote -v`: remoto `official` |
| Proyecto original (upstream) | https://github.com/IssabelFoundation/prosody-auth | Convención de nombres y `docs/legal/PROVENANCE.md` de tlania-distro; aquí no hay ningún remoto upstream configurado, por lo que no se puede comprobar con los remotos locales |
| Rama del upstream | NOASSERTION | No se puede obtener sin conexión; no hay referencias `upstream/*` |
| Commit del punto de bifurcación | NOASSERTION | El historial de git se reescribió una vez con filter-repo; no se puede obtener sin conexión |
| Primer commit local | NOASSERTION | No se puede calcular sin conexión |
| Licencia original (por evidencia) | setup/usr/share/tlania/privileged/prosodygroup:13 dice «(GPL) Version 2» sin cláusula de versión posterior: GPL-2.0-only. Todos los demás archivos no llevan cabecera de licencia. `LICENSE` es GPLv3 y `NOTICE` dice GPL-3.0-or-later. Licencia original por archivo de los archivos sin cabecera: NOASSERTION. | Cabeceras de los archivos; `NOTICE`; `REUSE.toml` |

## Cambios de Tlania

prosodygroup fue modificado por Tlania (cabecera). El módulo y los archivos de configuración de Prosody, el complemento de systemd, las pruebas, el empaquetado de Debian, la CI y la documentación fueron confirmados por Evert Daniel Romero Garrido; de mod_auth_tlania.lua git muestra solo un cambio de nombre mecánico de issabel a tlania (2026-11-21), por lo que la autoría anterior es NOASSERTION.

## Notas

La cadena de origen es Elastix (PaloSanto Solutions S.A.), luego Issabel y luego Tlania PBX. Las
licencias sin determinar se registran en `reports/license-audit/unresolved-licenses.csv` del
repositorio [tlania-distro](https://github.com/tlaniapbx/tlania-distro); los archivos asignados a
`LicenseRef-Tlania-Unresolved` en `REUSE.toml` forman parte de ese registro. Evidencia y puntos
abiertos: `COPYRIGHT.md`, `REUSE.toml`, `NOTICE` y `THIRD_PARTY.md`.
