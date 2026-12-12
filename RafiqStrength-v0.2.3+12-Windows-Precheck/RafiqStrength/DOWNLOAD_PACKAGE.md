# DOWNLOAD_PACKAGE.md

- **Repository:** bottestprog-design/copilot
- **Branch:** main
- **Project folder:** RafiqStrength-v0.2.3+12-Windows-Precheck/RafiqStrength/

## Files modified

- tool/toolchain.ps1 — Flutter ZIP extraction now uses Win32 extended-length path APIs; ZIP path traversal validation and optional-directory handling remain.
- tool/test_flutter_archive_extraction.ps1 — regression fixture now tests a deeply nested entry beyond MAX_PATH plus ZIP-slip rejection.
- FAILURE_REPORT.md — records the confirmed long-path failure and targeted fix.
- COPILOT_HANDOFF.md — current next step and verification status.

## What to download

For a Git clone, run git pull origin main from the repository root.

For a ZIP/manual project copy, replace the four files above at their matching paths. Do not replace unrelated project files.

Then run on Windows PowerShell 5.1 from the project root:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\tool\test_flutter_archive_extraction.ps1

If it exits 0, run SETUP-AND-BUILD.bat again.
