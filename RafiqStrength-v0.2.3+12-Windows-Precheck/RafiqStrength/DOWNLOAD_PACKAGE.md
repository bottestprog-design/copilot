# DOWNLOAD_PACKAGE.md

- **Repository:** `bottestprog-design/copilot`
- **Branch:** `main`
- **Project folder:** `RafiqStrength-v0.2.3+12-Windows-Precheck/RafiqStrength/`

## Files to update

- `tool/toolchain.ps1` — Win32 extended-length Flutter extraction; optional directories and ZIP traversal validation retained. Git extraction unchanged.
- `tool/test_flutter_archive_extraction.ps1` — adds a deep-path fixture over 260 characters and verifies ZIP traversal is rejected.
- `FAILURE_REPORT.md` — records the confirmed path-length failure and exact fix.
- `COPILOT_HANDOFF.md` — current status and next step.

## Download / update

- Existing Git clone: run `git pull origin main` from the repository root.
- ZIP/manual copy: replace the files listed above in their matching paths. Do not replace unrelated files.

Then run on Windows PowerShell 5.1 from the project root:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tool\test_flutter_archive_extraction.ps1
```

If it passes, run `SETUP-AND-BUILD.bat` and continue until `flutter pub get` completes.
