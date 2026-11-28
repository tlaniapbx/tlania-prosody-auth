<!--
SPDX-FileCopyrightText: 2026 Evert Daniel Romero Garrido <tlaniapbx@gmail.com>
SPDX-License-Identifier: GPL-3.0-or-later
-->
# Provenance - tlania-prosody-auth

Not legal advice. Unknown values are `NOASSERTION`; none is guessed.

| Item | Value |
|---|---|
| Tlania repository | https://github.com/tlaniapbx/tlania-prosody-auth (git remote `official`) |
| Upstream project | https://github.com/IssabelFoundation/prosody-auth (naming convention and `tlania-distro/docs/legal/PROVENANCE.md`; no upstream remote is configured here, so it is not verifiable from the local remotes) |
| Upstream branch | NOASSERTION (not derivable offline; no `upstream/*` refs) |
| Fork-point commit | NOASSERTION (git history was rewritten once with filter-repo; not derivable offline) |
| Original license (by evidence) | setup/usr/share/tlania/privileged/prosodygroup:13 says "(GPL) Version 2" with no later-version clause: GPL-2.0-only (S19). All other files carry no license header. LICENSE is GPLv3 and NOTICE says GPL-3.0-or-later; README said GPLv2 or later. Per-file original license of header-less files: NOASSERTION. |
| Current branch | `chore/license-compliance` (from `debian13`) |

## Tlania changes

prosodygroup was modified by Tlania (header). The Prosody module and configuration files, systemd drop-in, tests, Debian packaging, CI and documentation were committed by Evert Daniel Romero Garrido; for mod_auth_tlania.lua git shows only a mechanical issabel-to-tlania rename (2026-11-21), so earlier authorship is NOASSERTION.

## Notes

The upstream chain is Elastix (PaloSanto Solutions S.A.) to Issabel to Tlania PBX. The incident for this
repository is UL-008 in `tlania-distro/reports/license-audit/unresolved-licenses.csv`.
