# FAILURE_REPORT

- **Failing command:** Flutter ZIP extraction in `Install-RafiqFlutterStable`, `tool/toolchain.ps1` line 346.
- **Error:** `Flutter ZIP extraction failed: Could not find a part of the path` while extracting the deep archive entry `golden_platform_view_clippath_with_transform_multiple_clips_impeller/iPhone SE (3rd generation)/.../26.2_simulator.png`.
- **Root cause:** The previous extractor wrote output using ordinary .NET/PowerShell path-based filesystem calls, which failed on this deeply nested destination path beyond the traditional Windows MAX_PATH limit.
- **Exact fix:** Flutter extraction now creates directories and files with Win32 `CreateDirectoryW` / `CreateFileW` using the extended-length `\\?\` path prefix. ZIP entries are still checked for rooted paths, drive/ADS colons, empty components, `.`, and `..`; path traversal remains blocked. Missing optional directories such as `.agents` remain optional. MinGit still uses its original `Expand-Archive` path. Regression test now covers a destination path longer than 260 characters and a ZIP-slip entry.
- **Current status:** Code and regression test are committed on `main`; repository read-back confirms their contents. The new long-path regression test has not yet been run on Windows. Flutter extraction and `flutter pub get` are not yet verified.
