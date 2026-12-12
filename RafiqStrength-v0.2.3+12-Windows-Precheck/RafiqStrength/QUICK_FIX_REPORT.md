# QUICK FIX REPORT — Rafiq Strength v0.2.3+12

## Scope

This pass is limited to defects and checks that affect app startup, Windows build, EXE generation, or installation. No UI redesign or large Dart refactor was made.

## Errors / blockers found

1. **Installer smoke-test startup window timeout was too short.** `scripts/install_update.ps1` waited only 12 seconds for the newly installed EXE to expose its main window. A slow first launch, database copy, or first-run initialization could be falsely treated as a failed installation and trigger rollback.
2. **The source package does not contain a generated Windows runner.** `windows/` is created by the build pipeline with `flutter create --platforms=windows` when `windows/CMakeLists.txt` is absent. This is intentional in the current package, but it still needs real Windows execution verification.
3. **`pubspec.lock` is not included.** The setup pipeline runs `flutter pub get` and checks that the lock file was created. The first successful Windows build should retain that generated file to freeze the resolved dependency graph for later builds.
4. **No EXE/release output is included.** This environment has no Flutter/Dart SDK or Windows build toolchain, so it cannot produce or execute a Windows binary. The prior archive is a source/setup package, not a compiled release.
5. **Windows-only stages have not been executed here.** PowerShell 5.1, Flutter analyzer/test runner, Visual Studio C++ Build Tools, Windows SDK, and the Windows runner cannot be exercised in this Linux environment.

No definite Dart compiler error or dependency-resolution failure was established from the available checks. Dart source was therefore left unchanged rather than edited speculatively.

## Fixes performed

- Increased the installed-EXE startup-window smoke-test allowance from **12 seconds to 30 seconds**. The shortcut is still updated only after the new installed app passes the smoke test; failure continues to trigger the existing rollback path.
- Added a regression assertion to `tool/audit_project.py` to ensure the 30-second startup allowance and matching diagnostic are not accidentally reverted.
- Kept the existing Flutter, portable Git, Visual Studio C++/Windows SDK, path-shortening, dependency-resolution, logging, install rollback, and single-shortcut update pipeline intact.

## Files modified

- `scripts/install_update.ps1` — startup smoke-test timeout: 12s → 30s.
- `tool/audit_project.py` — regression check for the startup timeout.
- `QUICK_FIX_REPORT.md` — this report.
- `COPILOT_HANDOFF.md` — focused handoff for the next Windows build verification.

## Checks actually run in this environment

| Check | Result |
|---|---|
| `python -m py_compile tool/audit_project.py tool/schema_smoke_test.py` | PASS |
| `python tool/audit_project.py` | PASS — source tree, local imports, dependency declarations, toolchain/deployment guards and static source checks |
| `python tool/schema_smoke_test.py` | PASS — 34 SQL schema statements, 47 additive legacy columns, SQLite `integrity_check`, preserved session snapshot, and foreign-key check |
| ZIP integrity test | PASS on the final archive |
| SHA-256 calculation | PASS; recorded beside the archive |

## Checks not run — not claimed as successful

- `flutter pub get`
- `flutter analyze`
- `flutter test`
- `flutter create --platforms=windows`
- `flutter build windows --release`
- PowerShell 5.1 parser/runtime execution
- Visual Studio Build Tools / Windows SDK installation
- Running the produced EXE and confirming the desktop shortcut/icon on Windows

## Current result

**Static/source and SQLite checks: PASS. Windows Build Successful: NOT YET VERIFIED. EXE Generated: NO. Project Runs Correctly on Windows: NOT YET VERIFIED.**

Expected locations after a successful run of `SETUP-AND-BUILD.bat`:

- Build output: `build\\windows\\x64\\runner\\Release\\rafiq_strength.exe`
- Installed executable: `%LOCALAPPDATA%\\Programs\\RafiqStrength\\rafiq_strength.exe`
- Desktop shortcut: `%USERPROFILE%\\Desktop\\رفيق القوة.lnk` (actual Desktop folder is resolved by Windows)
- Logs: `%LOCALAPPDATA%\\RafiqStrength\\Tools\\logs`

## Next action

Run `SETUP-AND-BUILD.bat` on the target Windows 10/11 x64 machine. If Microsoft setup returns a restart-required code, restart Windows and run the same file again. Preserve the generated `pubspec.lock` and provide the first failing build log if any Flutter or CMake step fails.
