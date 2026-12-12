# Copilot Handoff — Rafiq Strength Windows Deployment

**Project version:** `0.2.3+12`  
**Handoff date:** 2026-12-12  
**Focus:** Build/deployment reliability only. Do not redesign UI or rewrite unrelated Dart features.

## Current Status

- The project source and existing Windows setup/build pipeline have been reviewed.
- The user reports that Flutter 3.50.3 was prepared successfully on the target Windows machine and `flutter --version` works.
- The source pipeline detects Flutter, prepares portable Git if required, checks/installs Microsoft C++ Build Tools, checks Windows SDK components, generates the Windows runner if the whole runner folder is missing, resolves packages, analyzes/tests, builds Release, installs per-user, smoke-tests the installed app/database, and updates the desktop shortcut.
- This review fixed a PowerShell parse-structure defect in the standalone desktop shortcut updater and strengthened shortcut rollback.
- Static project audit and SQLite schema smoke test both pass.

## What Was Fixed

1. `scripts/update_desktop_shortcut.ps1`
   - Removed an invalid nested `try` block that was not paired with its own `catch` or `finally`.
   - Kept one balanced outer `try/catch/finally` transaction.
   - Added read-back verification for the staged and committed `.lnk` target, working directory, and icon.
   - Restores a saved shortcut backup by `File.Replace` if the new link exists, or `File.Move` if it does not.
   - Preserves the recovery folder if restoration fails.

2. `scripts/install_update.ps1`
   - Strengthened rollback to restore a prior shortcut even if the newly written `.lnk` has disappeared.
   - Keeps the existing install staging, EXE smoke test, rollback and shortcut commit order.

3. `tool/audit_project.py`
   - Added regression checks for the shortcut transaction structure and missing-link backup restoration.

Earlier deployment safeguards retained in the current source include Visual Studio `vswhere -all` scanning, Windows SDK `KitsRoot10` registry detection, MSVC/CMake/MSBuild/CRT checks, parent transcript handling, partial runner detection, Flutter/Git detection, dependency/analyze/test/build sequence, release file checks, installed-EXE/database/window smoke test, and transactional desktop shortcut replacement.

## Current Project Maturity

**Maturity:** Functional MVP source with a developed per-user Windows deployment pipeline; not yet a release-certified Windows package.

The app itself still has known feature-scope gaps recorded in the project roadmap (for example, the approved 400+ exercise library and some planned modules). They are outside this build-stability handoff unless they cause a compile, test, startup, database, or installer failure.

## Current Confidence Level

- **Static deployment/source confidence:** Medium. The pipeline has explicit prechecks, log/rollback behavior, and the source regression tests pass.
- **Windows execution confidence:** Unconfirmed. The latest PowerShell changes have not yet been parsed/executed on the user's Windows host in this review.
- **Flutter SDK confidence:** User-reported working Flutter 3.50.3; not independently verified in the target environment log.

## Build Status

**Not yet confirmed.** No new Windows Release build log from the target PC is included in this handoff. Do not mark Build Successful until all Setup steps exit 0 and the EXE is physically present.

Expected pipeline order:

1. Detect Flutter Stable and Git.
2. Verify/install Visual Studio C++ Build Tools and Windows SDK.
3. Generate Windows runner only if `windows/` is completely absent; stop safely if it is partial.
4. `flutter precache --windows`.
5. `flutter pub get` and verify `pubspec.lock` exists.
6. `flutter analyze`.
7. `flutter test`.
8. `flutter build windows --release`.
9. Verify EXE and Flutter/VC runtime payload.
10. Stage install, launch the installed EXE with isolated smoke-test support directory, verify SQLite `SELECT 1` and visible main window.
11. Commit and read back the desktop shortcut.

## EXE Verification

- Expected build output: `build\windows\x64\runner\Release\rafiq_strength.exe`.
- The source tree reviewed here does not contain a built EXE.
- Do not claim EXE generated until `Test-Path`/file listing confirms that exact output on Windows.
- The build pipeline verifies runtime files including `flutter_windows.dll`, `icudtl.dat`, `data\flutter_assets`, and x64 VC runtime DLLs before install.

## Runtime Verification

- The installer launches the newly-installed EXE with `--smoke-test "<isolated-temp-support-directory>"`.
- Dart startup prepares an isolated database copy, opens SQLite, runs `SELECT 1`, and then renders the main application.
- PowerShell waits up to 30 seconds for a non-zero `MainWindowHandle`; a process that exits or never creates a window fails the transaction.
- The test process is closed after the window appears. This does not replace an interactive/manual functional session, but it verifies the packaged app reached a visible window with database initialization.
- No real Windows runtime log was supplied; runtime is not yet verified.

## Remaining Problems / Top Risks

1. Run the updated PowerShell scripts on Windows PowerShell 5.1. This is the most important unverified item after the source fix.
2. `pubspec.lock` is absent from the reviewed source tree. The first successful `flutter pub get` must create it; keep it for deterministic subsequent dependency resolution.
3. `windows/` runner directory is absent from the reviewed source tree. The pipeline generates it via `flutter create`; first-run generation is unverified.
4. The user's Flutter executable may not be found if its custom installation path is outside the known candidate locations and not on the PowerShell process `PATH`. If it is not detected, add its exact `bin\flutter.bat` location to `Find-RafiqFlutter`; do not install a duplicate SDK unnecessarily.
5. Visual Studio component IDs/layout and the installed Windows SDK directory can vary by toolchain generation. The current script checks actual files and scans all eligible VS instances; any detection miss should be fixed from the first failing diagnostic, not by broad reinstall.
6. `GetShortPathName`/SUBST may fail where 8.3 short names are disabled, the project is on a UNC path, or all candidate drive letters are occupied.
7. WScript.Shell COM or desktop folder redirection may be restricted by policy; the installer must fail clearly and preserve the previous shortcut.
8. There is no setup-wide mutex. Do not launch two setup/build processes simultaneously.

## Build Instructions

On the user's Windows 10/11 x64 computer:

1. Extract this project to a local disk, preferably under a short path such as `%USERPROFILE%\Downloads\RafiqStrength\project`.
2. Close Rafiq Strength if it is already running.
3. Double-click `SETUP-AND-BUILD.bat` once and approve the Microsoft UAC prompt if the C++ toolchain needs installation.
4. If the Visual Studio installer requests a restart, restart Windows and run `SETUP-AND-BUILD.bat` again.
5. If a step fails, stop and collect the first failing step plus the newest `%LOCALAPPDATA%\RafiqStrength\Tools\logs\build-*.log`. Do not clear caches or remove previous install folders.

## Output Files

- Release EXE: `build\windows\x64\runner\Release\rafiq_strength.exe`
- Release folder: `build\windows\x64\runner\Release\`
- Installed app: `%LOCALAPPDATA%\Programs\RafiqStrength\rafiq_strength.exe`
- Desktop shortcut: Windows-resolved Desktop folder, file `رفيق القوة.lnk`
- Main logs: `%LOCALAPPDATA%\RafiqStrength\Tools\logs\build-*.log`
- Separate Visual Studio installer logs: same logs folder if the installer is run independently; otherwise output is included in the parent build transcript.
- Flutter/Pub/Git managed tools and cache: `%LOCALAPPDATA%\RafiqStrength\Tools\`

## Next Action

Run `SETUP-AND-BUILD.bat` once on the target Windows machine and provide the newest `build-*.log` if any step returns non-zero. Do not perform any additional refactor before reading the first failing step.

## Message For Copilot

Continue from this source tree. Do not redesign or change app features. First run the existing `SETUP-AND-BUILD.bat` on Windows 10/11 x64 with the user's Flutter 3.50.3 already prepared. Capture exit codes and the complete build transcript. Fix only the first confirmed failing deployment/build issue, rerun the same pipeline, and preserve the generated `pubspec.lock` and `windows/` runner. Verify the exact Release EXE exists, the installed EXE starts with the isolated SQLite smoke test and visible main window, and `رفيق القوة.lnk` reads back with the correct target, working directory and versioned icon. Never report success without that evidence.
