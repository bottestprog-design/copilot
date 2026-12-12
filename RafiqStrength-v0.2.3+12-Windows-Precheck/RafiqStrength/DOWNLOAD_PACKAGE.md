# DOWNLOAD_PACKAGE.md

- **Repository:** `bottestprog-design/copilot`
- **Branch:** `main`
- **Project folder:** `RafiqStrength-v0.2.3+12-Windows-Precheck/RafiqStrength/`

## Files modified

- [tool/toolchain.ps1](https://github.com/bottestprog-design/copilot/blob/main/RafiqStrength-v0.2.3+12-Windows-Precheck/RafiqStrength/tool/toolchain.ps1) — Flutter SDK extraction now tolerates absent optional directories. MinGit extraction is unchanged.
- [COPILOT_HANDOFF.md](https://github.com/bottestprog-design/copilot/blob/main/RafiqStrength-v0.2.3+12-Windows-Precheck/RafiqStrength/COPILOT_HANDOFF.md) — current concise handoff.

## Files added

- [tool/test_flutter_archive_extraction.ps1](https://github.com/bottestprog-design/copilot/blob/main/RafiqStrength-v0.2.3+12-Windows-Precheck/RafiqStrength/tool/test_flutter_archive_extraction.ps1) — regression test using a ZIP with no `.agents` directory.
- [FAILURE_REPORT.md](https://github.com/bottestprog-design/copilot/blob/main/RafiqStrength-v0.2.3+12-Windows-Precheck/RafiqStrength/FAILURE_REPORT.md) — record of the confirmed extraction failure and fix.

## What to download

Download/replace the files above in the matching paths under your existing `RafiqStrength` project folder. Also download this `DOWNLOAD_PACKAGE.md` for the file list.

## Pull, clone, or replace?

- If your folder is already a Git clone: run `git pull origin main` from the repository root. No separate file replacement is needed.
- If your folder came from a ZIP or manual download: replace the two modified files and add the two new project files at the exact paths above. Do not replace unrelated project files.

Then run the regression test command from the project root:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tool\test_flutter_archive_extraction.ps1
```

If it passes, run `SETUP-AND-BUILD.bat` again.
