# FAILURE_REPORT — Flutter ZIP extraction

**Project:** Rafiq Strength 0.2.3+12  
**Incident date:** 2026-12-12  
**Affected file:** tool/toolchain.ps1  
**Affected function:** Install-RafiqFlutterStable  
**Confirmed failing line:** original line 320 (Expand-Archive call)

## Exact failing command

    Expand-Archive -LiteralPath $archivePath -DestinationPath $stageRoot

## Exact Windows error

    Cannot find path 'C:\Users\USER\AppData\Local\RafiqStrength\Tools\flutter.extracting\flutter.agents\\' because it does not exist.

PowerShell stack from the supplied Windows log:

- Microsoft.PowerShell.Archive.psm1: line 421
- Expand-Archive
- Install-RafiqFlutterStable, tool\toolchain.ps1: line 320
- Initialize-RafiqToolchain, tool\toolchain.ps1: line 359
- tool\build_windows.ps1: line 281

## Confirmed state before failure

- Portable/system Git worked (git version 2.56.1.windows.2).
- Flutter release metadata downloaded successfully.
- Flutter 3.50.3 ZIP downloaded successfully.
- Setup failed during archive extraction.
- flutter pub get, flutter analyze, flutter test, and flutter build windows --release were not reached.

## Root cause

The Flutter installation step used Expand-Archive for the Flutter ZIP. In the reported Windows PowerShell 5.1 run, that extractor aborted while handling the optional .agents directory path, which was not present in the extraction tree. The failure occurred before the expected flutter\bin\flutter.bat validation.

The earlier BITS warning (RetryInterval 30, minimum 60) was non-fatal: the script fell back to HTTPS and downloaded both metadata and the SDK ZIP. It is intentionally unchanged in this focused fix.

## Required fix applied

- Replaced only the Flutter SDK Expand-Archive call with Expand-RafiqFlutterArchive.
- The replacement uses .NET ZipArchive/ZipFile APIs available on Windows PowerShell 5.1.
- It creates parent directories only when an archive entry requires them.
- Missing optional directories, including .agents, are not treated as extraction failures.
- It rejects rooted paths and ZIP path traversal outside the destination directory.
- The existing post-extraction check for flutter\bin\flutter.bat remains unchanged.
- The MinGit extraction path and unrelated build/deployment code were not changed.

## Regression protection added

tool/test_flutter_archive_extraction.ps1 creates a small ZIP fixture with nested Flutter-like file paths and deliberately omits flutter/.agents. It runs the same extraction function and verifies that the expected files are present and the missing optional directory does not cause failure.

Run on Windows PowerShell 5.1:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\tool\test_flutter_archive_extraction.ps1

## Result after patch

**Source patch committed. Windows execution of the regression test and full setup has not yet been reported.** The patch removes the confirmed Expand-Archive failure path; it does not claim that Flutter extraction or the later build has already succeeded.

## Next action

Run tool\test_flutter_archive_extraction.ps1. If it exits 0, run SETUP-AND-BUILD.bat again. The immediate next milestone is a successful flutter pub get. Stop at and report the first new failing command if the pipeline stops again.
