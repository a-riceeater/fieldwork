# Third-party notices

Fieldwork's own code is licensed under the Apache License 2.0 (see `LICENSE`).

## Bundled components

| Component | Location | License |
|---|---|---|
| SQLite 3.46.1 amalgamation | `packages/DrillDocument/Sources/CSQLite/` | Public domain ([sqlite.org/copyright.html](https://www.sqlite.org/copyright.html)) |
| 3du-converter (Git submodule, built into `Contents/MacOS/3du-converter`) | `vendor/3du-converter/` | MIT or Apache-2.0. Its binary also contains SQLite (public domain, through `rusqlite`) and the MIT/Apache-2.0 Rust crates in its `Cargo.lock`. |

There is no other third-party source code in the repository. The converter's source is not copied here; the submodule only points at its repository. In particular:

- No OpenMarch (AGPL-3.0 / GPL-3.0) or Pyware code has been copied, translated or adapted. Future `.dots` interoperability will be written independently from documented behavior and real fixtures.
- The ZIP, SHA-256, CRC-32, WAV and PDF implementations are original code.
- Fonts: the Mac app uses the system font through the platform API. No Apple fonts, SF Symbols or other font files are redistributed. The Windows app bundles Inter 4.1 (SIL Open Font License 1.1, `apps/windows/resources/fonts/Inter-OFL.txt`), unmodified.

## Platform runtimes (not redistributed in this repository)

- Swift runtime and Foundation on Windows: they come with the Swift toolchain (Apache License 2.0 with Runtime Library Exception); `_FoundationICU.dll` contains ICU (Unicode License V3). The Windows install ships the DLLs the app reaches with `Swift-LICENSE.txt` and `ICU-LICENSE.txt`.
- .NET (MIT) for the C# interop smoke test (a development tool, not shipped).
- Qt 6 (Windows app): only LGPLv3 modules, dynamically linked and shipped unmodified with the LGPLv3 and GPLv3 texts and Qt's SPDX bills of materials (`licenses/qt/`) for its bundled third-party code. The corresponding source is Qt 6.12.1 from download.qt.io. The install step fails if a deployed Qt module is off the allowlist (`apps/windows/cmake/CheckDeployedLicenses.cmake`). See `docs/WINDOWS_PLAN.md`.
- Microsoft Visual C++ runtime (`msvcp140.dll`, `vcruntime140*.dll`): redistributed under the Visual Studio redistributable terms.
- Microsoft Visual C++ runtime: shipped app-local or through Microsoft's redistributable under its license terms.
