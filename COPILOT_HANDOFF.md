# COPILOT_HANDOFF — Rafiq Strength

**Project version:** 0.2.3+12  
**Incident:** Flutter 3.50.3 ZIP extraction failure  
**Scope:** Fix only the first confirmed Windows setup blocker. No redesign or unrelated refactoring.

## Current Status

- Windows execution confirmed that Git 2.56.1.windows.2 works.
- Flutter release metadata and the Flutter 3.50.3 ZIP downloaded successfully.
- Setup stopped during Flutter ZIP extraction, before flutter pub get.
- The failing Expand-Archive call in tool/toolchain.ps1 has been replaced with a focused .NET ZIP extractor.
- A PowerShell 5.1 regression test has been added for an archive that deliberately has no flutter/.agents directory.

## What Was Fixed

1. tool/toolchain.ps1
   - Added Expand-RafiqFlutterArchive.
   - The helper creates destination and parent directories only when needed by actual archive entries.
   - An absent optional directory such as .agents is ignored naturally; it is not checked as a required path.
   - Rooted paths and archive entries that resolve outside the extraction destination are rejected.
   - Changed only the Flutter SDK extraction call. The existing flutter\bin\flutter.bat validation and installation/move logic remain.

2. tool/test_flutter_archive_extraction.ps1
   - Creates a small ZIP fixture with nested paths and no .agents entry.
   - Calls the same production extractor.
   - Verifies the Flutter batch file and nested file are extracted successfully.
   - Exits non-zero with a readable message on failure.

3. FAILURE_REPORT.md
   - Records the supplied Windows error, failing command, stack, confirmed pre-failure state, root cause, and focused fix.

## Build Status

**Not yet confirmed.** The supplied run failed before dependency resolution. No new Windows execution result has been provided after this source patch.

## EXE Verification

- No EXE generation is claimed.
- Expected path remains build\windows\x64\runner\Release\rafiq_strength.exe.
- Do not claim success until the EXE exists physically and is launched on Windows.

## Runtime Verification

- No post-patch application startup, SQLite, installer, or desktop shortcut verification has been performed.
- These remain downstream checks and are not to be attempted until the pipeline reaches a successful Release build.

## Remaining Problems

- The focused extraction regression test must be run on Windows PowerShell 5.1.
- Flutter extraction must be rerun against the downloaded Flutter 3.50.3 archive.
- After extraction, the pipeline must reach and complete flutter pub get.
- All later steps remain unverified.

The BITS warning in the supplied log (RetryInterval 30 below the minimum of 60) remains a non-fatal warning because the HTTPS fallback completed both downloads. It was intentionally not changed in this narrowly scoped fix.

## Build Instructions

From the project root on Windows 10/11 x64:

1. Run the focused regression test:
   powershell -NoProfile -ExecutionPolicy Bypass -File .\tool\test_flutter_archive_extraction.ps1
2. Expected result: exit code 0 and two PASS messages.
3. Run SETUP-AND-BUILD.bat.
4. Confirm the log reaches flutter pub get.
5. If another step fails, stop and capture the exact command, exit code, and newest build log under:
   %LOCALAPPDATA%\RafiqStrength\Tools\logs\build-*.log

Do not delete the downloaded Flutter ZIP; the existing installer should reuse the verified archive.

## Output Files

- Regression test: tool\test_flutter_archive_extraction.ps1
- Flutter extractor: tool\toolchain.ps1
- Build log: %LOCALAPPDATA%\RafiqStrength\Tools\logs\build-*.log
- Expected later Release EXE: build\windows\x64\runner\Release\rafiq_strength.exe

## Next Action

Run tool\test_flutter_archive_extraction.ps1 on the target Windows machine, then rerun SETUP-AND-BUILD.bat to reach flutter pub get.

## Full Technical Handoff

The previous failure was not a Flutter/Dart compile error or dependency-resolution error. It occurred while Install-RafiqFlutterStable extracted the already-downloaded SDK ZIP. Do not modify Dart files, dependency versions, Visual Studio detection, Git setup, PATH logic, installer, or shortcut code for this incident.

The production extractor now uses .NET ZIP entries rather than Expand-Archive. For every entry it normalizes the relative path, rejects absolute/drive-qualified paths, resolves the final path, verifies that it remains under the extraction root, and creates parent directories only for entries that exist. This avoids requiring any optional directory to exist when the ZIP does not contain it.

The regression fixture intentionally includes:
- flutter/bin/flutter.bat
- flutter/packages/flutter_tools/README.txt
- no flutter/.agents directory

If the regression test passes but the real archive extraction fails, capture the new exception and full build log. Fix only that first new error. After the SDK extraction succeeds, the immediate target is flutter pub get; do not jump ahead or report build success before subsequent commands actually pass.


This is the current incident handoff. The detailed record is in the root FAILURE_REPORT.md and in the project-local FAILURE_REPORT.md.
