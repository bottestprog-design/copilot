# Rafiq Strength — Windows Deployment Precheck Report

**Date:** 2026-12-12  
**Project version:** `0.2.3+12`  
**Scope:** Windows 10/11 x64 setup, Flutter SDK discovery, Git, Visual Studio C++ toolchain, Windows SDK, Windows runner generation, release build, per-user installation, startup smoke test, and desktop shortcut update.

## Executive assessment

The project has a defined one-entry-point Windows pipeline (`SETUP-AND-BUILD.bat`). The current pipeline is designed to prepare or detect Flutter and Git, verify or install the Microsoft C++ build toolchain, generate a missing Windows runner, resolve packages, analyze and test Dart, build a Windows release, stage the release into a per-user install folder, launch the installed application with an isolated database smoke-test directory, and only then commit the desktop shortcut.

The user reports that Flutter 3.50.3 was prepared successfully on the target Windows machine and that `flutter --version` works. This is accepted as user-provided environment information; this review did not directly execute commands on that machine.

**Readiness:** The source-level deployment design is improved and static checks pass. The project is **not yet release-verified** because no target-machine PowerShell execution transcript, Flutter analyze/test output, Windows build log, installed EXE, or runtime smoke-test result was supplied with this review.

## Defects found and corrected in this review

### 1. Desktop shortcut PowerShell structure was invalid

**File:** `scripts/update_desktop_shortcut.ps1`

The script contained an inner `try { ... }` block without an immediately following `catch` or `finally`, while the `catch/finally` at the end was intended to close the outer transaction. This is an actual PowerShell parse blocker for standalone shortcut updates.

**Correction:** Removed the unnecessary nested `try` wrapper so that the script has one outer transaction with a matching `catch` and `finally`. Added a static audit guard that checks this exact structure and prevents reintroducing the invalid nested block.

### 2. Shortcut rollback could discard its backup if the new link disappeared

**Files:** `scripts/update_desktop_shortcut.ps1`, `scripts/install_update.ps1`

The rollback path only attempted `File.Replace` when the newly-written shortcut still existed. If it disappeared after commit but before read-back verification or recovery, the backup could remain in the staging directory and then be removed during cleanup.

**Correction:** If a previous shortcut backup exists, rollback now uses `File.Replace` when the current link exists, or `File.Move` when the current link is absent. A failed restore preserves the backup folder for manual recovery rather than silently deleting it.

## Reliability safeguards present in the pipeline

### Flutter

- Searches the previously supplied Flutter 3.50.3 location, the project-local downloads folder, the managed tools directory, and `PATH`.
- Executes `flutter --version` and validates Stable channel plus the minimum Flutter/Dart versions before package resolution.
- If no valid SDK is found, it can read official Stable release metadata, download the Windows archive, verify the published SHA-256, extract to a staging folder, and validate the resulting executable.
- Runs `flutter precache --windows` before dependency resolution and build.

**Potential failure:** If the user's working Flutter installation is outside all known candidate paths and not visible as `flutter.bat` through the PowerShell process `PATH`, the script may not detect it and may prepare another SDK. The exact installation path should be added as a candidate only if the current search misses it.

### Git

- Prefers a usable system Git found through the process `PATH`.
- Validates its version and command result.
- Falls back to project-managed portable MinGit when system Git is missing, too old, or unusable.
- Verifies the downloaded archive against a pinned SHA-256 and extracts it through a staging directory.
- Only changes the current setup process `PATH`; no permanent PATH or registry modification is performed.

**Potential failure:** Network filtering can block GitHub release downloads. In that case the existing user Git should be made visible in the setup process `PATH`, or the pinned MinGit archive should be placed in the managed downloads folder and hash-verified.

### Visual Studio Build Tools and Windows SDK

- Locates `vswhere.exe` using the standard Visual Studio Installer location and `PATH`.
- Queries all matching Visual Studio instances (`vswhere -all`) rather than trusting only the latest one.
- Checks for the x64 MSVC compiler, `vcvars64.bat`, MSBuild, CMake, and app-local x64 VC runtime files.
- Reads the Windows SDK root from the `KitsRoot10` registry value, with the conventional Program Files (x86) path as a fallback.
- Checks real SDK headers, x64 import libraries, `rc.exe`, and `mt.exe` before allowing the build.
- If the toolchain is incomplete, it downloads the official Visual Studio Build Tools bootstrapper, verifies the Microsoft Authenticode publisher, requests the C++ workload and explicit required components, and waits for the installer process.
- The parent build transcript is passed through `RAFIQ_PARENT_TRANSCRIPT`; the nested Visual Studio installer avoids starting/stopping a second transcript when invoked by the main pipeline.

**Potential failure:** Visual Studio component IDs and on-disk layouts can change with future Visual Studio releases. The current explicit component IDs and path checks must be revalidated when upgrading the supported toolchain. A reboot-required exit code stops the pipeline with a clear instruction; rerun Setup after reboot.

### Windows runner generation

- If the entire `windows` runner directory is absent, the build script runs `flutter create --platforms=windows ... --no-pub .`.
- If a partial `windows` directory exists, required runner files are checked and missing files are reported; the script does not overwrite an existing partial runner.

**Current source-tree state:** The reviewed source folder does not currently contain a `windows/` runner directory. The setup pipeline is expected to generate it on the Windows target. The source folder also does not currently include `pubspec.lock`; the first successful `flutter pub get` is expected to create it.

### Package resolution, tests, and build

The order is:

1. Flutter Windows precache.
2. `flutter pub get` (up to three attempts; no cache deletion).
3. Confirm that `pubspec.lock` exists.
4. `flutter analyze`.
5. `flutter test`.
6. `flutter build windows --release`.
7. Verify `rafiq_strength.exe`, Flutter runtime DLL/data, and required x64 VC runtime files.

**Potential failure:** Without a checked-in `pubspec.lock`, dependency versions can resolve differently on a later date or clean machine. After the first successful target-machine `flutter pub get`, retain and distribute the generated lock file so subsequent builds use the same resolved versions.

### Installation and startup verification

- The installer stages the release under the per-user LocalAppData Programs folder.
- It verifies the EXE, Flutter DLL/data, app-local VC runtime DLLs, and version-specific icon.
- It marks the managed installation with `.rafiqstrength-managed.json` and refuses to overwrite an unrelated unmarked folder.
- Previous versions are renamed and preserved until the new installation passes checks.
- The newly-installed EXE is launched using a separate temporary support-data directory. The app opens SQLite, runs `SELECT 1`, and proceeds to render its main window.
- The PowerShell installer waits up to 30 seconds for a visible main-window handle. The shortcut is not changed until this smoke test passes.
- On failure, the new install is moved aside and the previous version is restored where possible.

**Potential failure:** Endpoint protection, Windows SmartScreen, missing permissions, a locked install folder, or a first-launch window delay can prevent or delay the smoke test. These must be diagnosed from the build log; do not bypass Windows security controls blindly.

### Desktop shortcut

- Uses Windows' resolved `DesktopDirectory`, including redirected desktop locations.
- Touches only the exact `رفيق القوة.lnk` name and refuses to overwrite a same-named link targeting an unrelated program.
- Builds a hidden, unique temporary shortcut, then reads it back to verify target EXE, working directory, and version-specific icon.
- Replaces the previous shortcut atomically on the same volume, then reads back the committed shortcut.
- Keeps/restores a backup on verification failure; if automatic recovery itself fails, preserves the recovery folder.

**Potential failure:** `WScript.Shell` COM may be blocked or unavailable under hardened Windows policies. In this case the install remains diagnosable in its per-user folder; the shortcut step fails explicitly and must not be treated as successful.

## Additional possible failure points / missing safeguards

1. **No Windows execution evidence yet.** The changed PowerShell scripts have not been parsed or executed by Windows PowerShell 5.1 in this review. Source inspection and Python checks are not a substitute for `powershell.exe` parsing, Visual Studio installation, Flutter analysis, tests, or CMake build.
2. **No dependency lock file in the source tree.** Generate `pubspec.lock` from the first successful `flutter pub get` on Windows and retain it for repeatable builds.
3. **No Windows runner in the source tree.** The pipeline generates it. The first run therefore depends on Flutter create completing successfully.
4. **8.3 short-name availability.** The toolchain uses `GetShortPathName` to convert `%LOCALAPPDATA%` into short ASCII paths. If short names are disabled on the relevant volume and the profile path contains non-ASCII characters or exceeds the permitted length, setup stops safely. Moving the managed tools folder to a shorter ASCII path or enabling short names through an administrator is then required.
5. **SUBST mapping.** The batch entry points require an unused drive letter and a local directory path. They may fail if all tested drive letters are occupied or the project is located on a UNC/network path that `subst` cannot map. Move the project to a local disk and rerun.
6. **Concurrent setup runs.** There is no cross-process mutex covering the complete setup/install pipeline. Do not run two setup/build instances simultaneously; concurrent runs can contend for the same managed tool downloads and installation directory.
7. **Visual Studio bootstrapper download.** Corporate proxy, TLS inspection, or Microsoft download restrictions can block the bootstrapper. The installer verifies Authenticode and fails closed if the signer is not Microsoft.
8. **VC runtime deployment.** The pipeline copies x64 runtime DLLs alongside the EXE and verifies three core files. If the app later links additional VC runtime components, the deployment check and copied payload should be reviewed against the final EXE dependencies.
9. **No code signing.** The application EXE/package is not code-signed by this project. SmartScreen/Defender reputation warnings may appear on first distribution; this does not by itself indicate a build failure.
10. **Install type.** This is a per-user folder deployment with a desktop shortcut, not a signed MSI/MSIX installer. Do not describe it as an enterprise installer.

## Reliability improvements made in this pass

- Fixed the invalid nested PowerShell `try` in `scripts/update_desktop_shortcut.ps1`.
- Added rollback behavior that restores the prior shortcut even if the newly committed link is missing.
- Added a static audit guard for the shortcut transaction's top-level `try/catch/finally` structure and backup restoration path.
- Re-ran project source audit and SQLite schema smoke test after the changes.

## Commands/tests executed in this review

From the project root:

```text
python tool/audit_project.py
python tool/schema_smoke_test.py
```

Observed results:

- `tool/audit_project.py`: exit code 0, `AUDIT: PASS`.
- `tool/schema_smoke_test.py`: exit code 0, `SCHEMA SMOKE TEST: PASS`, SQLite `integrity_check: ok`, foreign-key check clean, session snapshot preserved after plan deletion.
- Targeted structure scan of `scripts/update_desktop_shortcut.ps1`: exactly one top-level `try`, one matching top-level `catch`, and one top-level `finally`; the previously malformed nested block is absent.

These tests were run against source files only. They do not execute Windows PowerShell or compile Dart.

## Recommended immediate fixes / next checks

1. Run `SETUP-AND-BUILD.bat` once on the target Windows 10/11 x64 machine with Flutter 3.50.3 already available.
2. Capture the main log from `%LOCALAPPDATA%\RafiqStrength\Tools\logs\build-*.log`.
3. If dependency resolution succeeds, retain the generated `pubspec.lock`.
4. If Setup fails, fix only the first failing step shown in that log; do not run broad cleanup or delete Pub/Flutter caches.
5. Confirm the exact output `build\windows\x64\runner\Release\rafiq_strength.exe`, installed EXE startup, SQLite smoke marker/window, and `رفيق القوة.lnk` target after the run.

## Final disposition

**Precheck status: PASS for static source and database checks; NOT YET VERIFIED on Windows.** The pipeline has clear detection and rollback paths, but release readiness is contingent on the first real Windows execution and its generated logs.

## Files changed in this precheck pass

- `scripts/update_desktop_shortcut.ps1` — fixed invalid PowerShell transaction structure and hardened rollback when the new shortcut disappears.
- `scripts/install_update.ps1` — hardened shortcut rollback for the same missing-link failure case.
- `tool/audit_project.py` — added targeted PowerShell transaction and delimiter regression checks.
- `PRECHECK_REPORT.md` — this deployment-risk review.
- `COPILOT_HANDOFF.md` — current technical handoff.
