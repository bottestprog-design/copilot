# FAILURE_REPORT

- **Failing command:** Flutter SDK archive extraction inside Install-RafiqFlutterStable, tool/toolchain.ps1 line 346.
- **Error:** Flutter ZIP extraction failed: Could not find a part of the path while extracting a deeply nested Flutter ZIP entry ending with golden_platform_view_clippath_with_transform_multiple_clips_impeller_iPhone SE (3rd generation)_26.2_simulator.png.
- **Root cause:** The extractor used path-based .NET/PowerShell filesystem calls for each output file. Those calls do not reliably handle deep destination paths beyond the traditional Windows MAX_PATH limit under Windows PowerShell 5.1.
- **Exact fix:** Use Win32 CreateDirectoryW/CreateFileW with the extended-length \\?\ path prefix for Flutter ZIP output. Validate each ZIP path component before combining it with the extraction root; reject rooted paths, drive/ADS colons, empty components, . and ..; retain the optional-directory behavior. Keep MinGit extraction unchanged. The regression test now includes a deeply nested destination path longer than 260 characters and a ZIP-slip entry.
- **Current status:** Patch and regression test are committed to main. The new regression test has not yet been executed on Windows. Flutter extraction and flutter pub get are therefore not yet confirmed.
