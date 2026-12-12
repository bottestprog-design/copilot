from __future__ import annotations

import re
import sys
from pathlib import Path

try:
    import yaml
except ImportError:
    yaml = None

ROOT = Path(__file__).resolve().parents[1]
REQUIRED = [
    "pubspec.yaml", "analysis_options.yaml", "README_AR.md", "README.md",
    "SETUP-AND-BUILD.bat", "TOOL-FLUTTER.bat", "BUILD-WINDOWS.bat", "RUN-APP.bat",
    "CREATE-DESKTOP-SHORTCUT.bat", "INSTALL-WINDOWS-BUILD-TOOLS.bat",
    "lib/main.dart", "lib/data/app_database.dart", "lib/data/workout_repository.dart",
    "lib/models/workout_models.dart", "lib/features/app_shell.dart",
    "lib/features/plan_editor_page.dart", "lib/features/session_page.dart",
    "test/workout_repository_test.dart", "docs/FEATURE_TRACEABILITY_AR.md", "docs/REMAINING_WORK_AR.md",
    "docs/QA_REPORT_AR.md", "tool/prepare_flutter.ps1", "tool/toolchain.ps1",
    "tool/build_windows.ps1", "tool/install_windows_build_tools.ps1",
    "tool/restore_original_assets.ps1", "scripts/install_update.ps1",
    "scripts/update_desktop_shortcut.ps1",
]
errors: list[str] = []

for rel in REQUIRED:
    if not (ROOT / rel).is_file():
        errors.append(f"Missing required project file: {rel}")

source_files = list((ROOT / "lib").rglob("*.dart"))
for source in source_files:
    text = source.read_text(encoding="utf-8")
    for match in re.finditer(r"^\s*import\s+'([^']+)'\s*;", text, re.M):
        target = match.group(1)
        if target.startswith("dart:"):
            continue
        if target.startswith("package:rafiq_strength/"):
            resolved = ROOT / "lib" / target.removeprefix("package:rafiq_strength/")
        elif target.startswith("package:"):
            continue
        else:
            resolved = (source.parent / target).resolve()
        if not resolved.is_file():
            errors.append(f"Broken import in {source.relative_to(ROOT)}: {target}")

pubspec_text = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")
for source in source_files:
    for package_name in re.findall(r"import\s+'package:([^/]+)/", source.read_text(encoding="utf-8")):
        if package_name in {"flutter", "flutter_test"}:
            continue
        if not re.search(rf"^\s{{2}}{re.escape(package_name)}\s*:", pubspec_text, re.M):
            errors.append(f"Imported package is not declared in pubspec.yaml: {package_name}")

for rel in ("lib/data/app_database.dart", "lib/data/workout_repository.dart"):
    text = (ROOT / rel).read_text(encoding="utf-8")
    if re.search(r"\bDROP\s+TABLE\b", text, re.I):
        errors.append(f"Destructive DROP TABLE found in {rel}")

database = (ROOT / "lib/data/app_database.dart").read_text(encoding="utf-8")
if "prepareSmokeTestCopy" not in database or "sourceDatabase.path}$suffix" not in database:
    errors.append("Database smoke-test copy must include database/WAL/SHM and must not write to original data")
for required in (
    "_backupBeforeUpgrade", "PRAGMA integrity_check", "PRAGMA wal_checkpoint(FULL)",
    "sha256.bind", "OpenDatabaseOptions(readOnly: true)",
):
    if required not in database:
        errors.append(f"Database safety preflight missing: {required}")

backup_ui = (ROOT / "lib/features/app_shell.dart").read_text(encoding="utf-8")
if "!result.every((row) => row.values.first.toString() == 'ok')" not in backup_ui:
    errors.append("Manual backup must validate every integrity_check result row")
if "version: 6" not in database or "if (currentVersion == 6) return;" not in database:
    errors.append("Database schema version 6 pre-upgrade check is missing")
for timer_column in ("rest_remaining_seconds", "rest_deadline_at", "rest_is_running"):
    if f"_ensureColumn(db, 'workout_sessions', '{timer_column}'" not in database:
        errors.append(f"Session rest-timer migration is missing: {timer_column}")
for required_column in ("plan_title_snapshot", "target_seconds_snapshot", "actual_seconds", "equipment_snapshot", "target_seconds"):
    if f"_ensureColumn(db, 'workout_sessions', '{required_column}'" in database:
        continue
    if required_column == "plan_title_snapshot" and "_ensureColumn(db, 'workout_sessions', 'plan_title_snapshot'" in database:
        continue
    if required_column == "target_seconds_snapshot" and "_ensureColumn(db, 'session_sets', 'target_seconds_snapshot'" in database:
        continue
    if required_column == "actual_seconds" and "_ensureColumn(db, 'session_sets', 'actual_seconds'" in database:
        continue
    if required_column == "equipment_snapshot" and "_ensureColumn(db, 'plan_exercises', 'equipment_snapshot'" in database:
        continue
    if required_column == "target_seconds" and "_ensureColumn(db, 'planned_sets', 'target_seconds'" in database:
        continue
    errors.append(f"Legacy database migration does not ensure required column: {required_column}")
column_repair_pos = database.find("_ensureColumn(db, 'workout_days', 'day_order'")
index_create_pos = database.find("final indexes = <String>[")
if column_repair_pos < 0 or index_create_pos < 0 or column_repair_pos > index_create_pos:
    errors.append("Legacy index columns must be repaired before indexes are created")


main_dart = (ROOT / "lib/main.dart").read_text(encoding="utf-8")
if "prepareSmokeTestCopy" not in main_dart or "--smoke-test" not in main_dart or "supportDirectoryOverride" not in main_dart:
    errors.append("Installation smoke test must open an isolated database copy and validate it before the UI starts")
if "package:flutter_localizations/flutter_localizations.dart" not in main_dart:
    errors.append("Flutter localization package is not imported by the app bootstrap")
for delegate in ("GlobalMaterialLocalizations.delegate", "GlobalWidgetsLocalizations.delegate", "GlobalCupertinoLocalizations.delegate"):
    if delegate not in main_dart:
        errors.append(f"Arabic localization delegate is missing from the app bootstrap: {delegate}")
if "supportedLocales: const [Locale('ar')]" not in main_dart:
    errors.append("The Arabic-only supported locale is not explicitly configured")

repository = (ROOT / "lib/data/workout_repository.dart").read_text(encoding="utf-8")
plan_editor = (ROOT / "lib/features/plan_editor_page.dart").read_text(encoding="utf-8")
if "if (target.isEmpty)" not in repository or "لم يتغير الجدول النشط" not in repository:
    errors.append("Plan activation must validate the target before clearing the current active plan")
if "int? targetSeconds" not in repository or "targetSeconds == null ? cleanReps : null" not in repository:
    errors.append("New planned sets must support timed holds without storing repetitions")
if "targetSeconds: template?.targetSeconds" not in plan_editor or "restSeconds: template?.restSeconds ?? 60" not in plan_editor:
    errors.append("The add-set action must carry over the previous set's type and rest interval")
if "targetSeconds == null && targetReps.trim().isEmpty" not in repository:
    errors.append("A planned set cannot be stored with neither repetitions nor timed duration")
for timer_token in ("saveRestTimerState", "clearRestTimerState", "rest_deadline_at"):
    if timer_token not in repository:
        errors.append(f"Rest timer persistence method missing from repository: {timer_token}")
session_page = (ROOT / "lib/features/session_page.dart").read_text(encoding="utf-8")
for timer_token in ("_restoreRestTimer", "_armRestClock", "localTimestamp(deadline)", "_activeRestDeadline"):
    if timer_token not in session_page:
        errors.append(f"Session page rest timer recovery is incomplete: {timer_token}")
if "rest timer state survives app-session reloads" not in (ROOT / "test/workout_repository_test.dart").read_text(encoding="utf-8"):
    errors.append("A rest-timer persistence regression test is missing")

models = (ROOT / "lib/models/workout_models.dart").read_text(encoding="utf-8")
if "(dateTime ?? DateTime.now()).toLocal()" not in models:
    errors.append("Timestamp creation must normalize UTC values to local time before appending a UTC offset")
if "DateTime.utc(2026, 12, 12, 12)" not in (ROOT / "test/workout_repository_test.dart").read_text(encoding="utf-8"):
    errors.append("A UTC-input timestamp regression test is missing")
if "Random.secure()" not in models or "substring(20, 32)" not in models:
    errors.append("Record IDs must use random UUID v4 rather than the system clock")

colors = (ROOT / "lib/app/theme/rafiq_colors.dart").read_text(encoding="utf-8").lower()
for token in ("0xffeef3fb", "0xff17243b", "0xff64718a", "0xffd9e3f0", "0xff246fda", "0xff12233d"):
    if token not in colors:
        errors.append(f"Design token changed or missing: {token}")

if yaml is not None:
    try:
        pubspec = yaml.safe_load(pubspec_text)
        if str(pubspec.get("version")) != "0.2.3+12":
            errors.append("pubspec version is not 0.2.3+12")
        declared = pubspec.get("dependencies", {})
        for dependency in ("path", "path_provider", "sqflite_common_ffi", "crypto", "flutter_localizations"):
            if dependency not in declared:
                errors.append(f"Missing dependency declaration: {dependency}")
        if declared.get("sqflite_common_ffi") != "^2.4.8":
            errors.append("sqflite_common_ffi must use the bundled-SQLite build-hook release ^2.4.8")
        if pubspec.get("environment", {}).get("sdk") != ">=3.14.3 <4.0.0":
            errors.append("The Dart SDK constraint must match the enforced Dart 3.14.3 minimum")
    except Exception as exc:
        errors.append(f"pubspec.yaml could not be parsed: {exc}")

# Toolchain paths use short ASCII paths and preserve the user's known Flutter SDK location.
toolchain = (ROOT / "tool/toolchain.ps1").read_text(encoding="utf-8-sig")
for token in (
    "Downloads\\RafiqStrength\\downloads\\flutter_windows_3.50.3-stable",
    "RafiqStrength\\Tools", "RafiqStrength\\Temp", "GitPortable", "pub-cache", "logs",
    "PUB_CACHE", "Test-RafiqFlutterSdk", "git version", "2.30.0", "MinGit-2.56.1.2-64-bit.zip", "e9a9cad9be796c049d2bf709aadb728d85615011675b8e0c67548bda66f30d28", "ucrt64\\bin", "RafiqTempRoot", "$env:TEMP", "$env:TMP", "GetShortPathName", "ConvertTo-RafiqSafePath",
):
    if token.lower() not in toolchain.lower():
        errors.append(f"Toolchain path/hash missing: {token}")
if re.search(r"(?i)setx\s+path|EnvironmentVariable\('Path'|HKCU.*Environment", toolchain):
    errors.append("Toolchain script appears to modify permanent PATH/registry settings")

build = (ROOT / "tool/build_windows.ps1").read_text(encoding="utf-8-sig")
if "dartVersionMatch" not in build or "3.14.3" not in build or "3.50.3" not in build:
    errors.append("Windows setup must verify Flutter 3.50.3 / Dart 3.14.3 before running pub get")
if "-all -products '*'" not in build or "Get-RafiqWindowsSdkInstallation" not in build or "HKLM:\\SOFTWARE\\Microsoft\\Windows Kits\\Installed Roots" not in build:
    errors.append("Windows toolchain discovery must scan all matching Visual Studio instances and read the registered Windows SDK root")
if "RAFIQ_PARENT_TRANSCRIPT" not in build:
    errors.append("The parent build transcript must be identified so nested setup scripts do not stop it")
if "requiredRunnerFiles" not in build or "runner\\CMakeLists.txt" not in build or "No existing runner files were overwritten" not in build:
    errors.append("Windows runner must be checked for required files and partial existing runners must be preserved")
if r"[regex]::IsMatch($projectRoot, '[^\x00-\x7F]')" not in build or "SUBST drive mapping" not in build:
    errors.append("Windows build must validate the ASCII mapped project path")
if r"shared\winapifamily.h" not in build or r"um\Windows.h" not in build or r"shared\Windows.h" in build:
    errors.append("Windows SDK detection must check actual SDK header locations")
for token in (
    "flutter", "doctor", "flutter", "'analyze'", "'test'", "'build'", "Windows 10 or Windows 11",
    "restore_original_assets.ps1", "-IconOnly", "Runner.rc", "icudtl.dat", "install_update.ps1",
    "msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll", "Microsoft.VC*.CRT", "Invoke-RafiqPubGet", "attempt = 1; $attempt -le 3", "$env:CI = 'true'", "Start-Transcript", "flutter_windows.dll", "precache", "pubspec.lock", "install_update.ps1", "Windows SDK resource compiler",
):
    if token.lower() not in build.lower():
        errors.append(f"Windows build pipeline missing required step: {token}")

for token in (r"MSBuild\Current\Bin\MSBuild.exe", r"CMake\CMake\bin\cmake.exe", "3.14.0", "KitsRoot10", r"Windows Kits\10", "Include", "Lib", r"um\Windows.h", r"shared\winapifamily.h", r"ucrt\stdio.h", r"ucrt\x64\ucrt.lib"):
    if token.lower() not in build.lower():
        errors.append(f"Windows C++ prerequisite validation missing: {token}")

installer = (ROOT / "scripts/install_update.ps1").read_text(encoding="utf-8-sig")
for token in (
    "Programs", "RafiqStrength", "RafiqStrength.__staging-", "RafiqStrength.previous-",
    "رفيق القوة.lnk", "DesktopDirectory", "rafiq-$safeVersion-$($iconHash.Substring(0, 12)).ico", "CreateShortcut", "stagedLinkPath", "stagedLinkFolder", "FileAttributes]::Hidden", "[System.IO.File]::Replace", "previous-shortcut.lnk", "stagedCheck", "committedLink", "RafiqStrength.failed-", ".rafiqstrength-managed.json",
    "msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll", "Start-Process", "MainWindowHandle", "WaitForExit(5000)", "--smoke-test", "$smokeArgumentLine", "smokeRoot", "startup-smoke-",
):
    if token.lower() not in installer.lower():
        errors.append(f"Safe installer missing required behavior: {token}")
if not re.search(r"\$smokeArgumentLine\s*=\s*'--smoke-test\s+\"'\s*\+\s*\$smokeRoot\s*\+\s*'\"'", installer):
    errors.append("Startup smoke test must pass the isolated support path as a quoted second command-line argument")
if re.search(r"\$smokeArgumentLine\s*=\s*'--smoke-test\s+\+", installer):
    errors.append("Startup smoke test command-line quoting is syntactically corrupted")
if "for ($probe = 0; $probe -lt 30; $probe++)" not in installer or "within 30 seconds" not in installer:
    errors.append("Startup smoke test must allow up to 30 seconds for slow first-run Windows startup")
if "Get-ChildItem.*Desktop" in installer or "Remove-Item.*Desktop" in installer:
    errors.append("Installer must not enumerate or delete desktop shortcuts")
smoke_install_pos = installer.find("[Runtime smoke test]")
shortcut_commit_pos = installer.find("[System.IO.File]::Replace($stagedLinkPath, $linkPath, $shortcutBackupPath)")
rollback_pos = installer.find("RafiqStrength.failed-")
if min(smoke_install_pos, shortcut_commit_pos, rollback_pos) < 0 or not (smoke_install_pos < shortcut_commit_pos and smoke_install_pos < rollback_pos):
    errors.append("Installed EXE smoke test must happen before desktop shortcut commit and inside rollback scope")

if installer.find("Move-Item -LiteralPath $stageRoot -Destination $installRoot") > installer.find("$stagedLink = $wsh.CreateShortcut($stagedLinkPath)"):
    errors.append("The new install and its versioned icon must exist before the staged desktop shortcut is created")

shortcut = (ROOT / "scripts/update_desktop_shortcut.ps1").read_text(encoding="utf-8-sig")
for token in (
    "Start-Transcript", "CreateShortcut", "icon_file", "marker.product -ne 'RafiqStrength'", "DesktopDirectory",
    "stageFolder", "File]::Replace", "File]::Move", "FileAttributes]::Hidden", "previous-shortcut.lnk", "stagedCheck", "committedCheck",
    "Directory]::Delete($stageFolder, $true)", "رفيق القوة.lnk",
):
    if token.lower() not in shortcut.lower():
        errors.append(f"Desktop shortcut updater is missing safe staged replacement behavior: {token}")
if "Get-ChildItem.*Desktop" in shortcut or "Remove-Item.*Desktop" in shortcut:
    errors.append("Desktop shortcut updater must not enumerate or delete other desktop shortcuts")
# PowerShell try statements must be paired with catch/finally. This targeted
# check prevents recurrence of the malformed nested try that blocked the script.
if len(re.findall(r"(?m)^try\s*\{", shortcut)) != 1 or len(re.findall(r"(?m)^\} catch\s*\{", shortcut)) != 1 or len(re.findall(r"(?m)^\} finally\s*\{", shortcut)) != 1:
    errors.append("Desktop shortcut updater must have one balanced top-level try/catch/finally transaction")
if re.search(r"(?m)^\s*try\s*\{\s*\n\s*New-Item -ItemType Directory -Path \$stageFolder", shortcut):
    errors.append("Desktop shortcut updater contains the previously-invalid nested try block")
if "[System.IO.File]::Move($shortcutBackupPath, $linkPath)" not in shortcut or "[System.IO.File]::Move($shortcutBackupPath, $linkPath)" not in installer:
    errors.append("Shortcut rollback must restore the backup even when the newly-written link is missing")

vs_installer = (ROOT / "tool/install_windows_build_tools.ps1").read_text(encoding="utf-8-sig")
if "Microsoft.VisualStudio.Workload.VCTools" not in vs_installer or "Microsoft.VisualStudio.Workload.NativeDesktop" in vs_installer or "Microsoft.VisualStudio.Component.Windows11SDK.26100" not in vs_installer or "Start-Transcript" not in vs_installer or "Get-AuthenticodeSignature" not in vs_installer:
    errors.append("Visual Studio Build Tools installer must request the VCTools workload and supported Windows 11 SDK")
if "RAFIQ_PARENT_TRANSCRIPT" not in vs_installer or "if ($ownsTranscript) { Stop-Transcript" not in vs_installer:
    errors.append("Visual Studio setup must not stop the parent build transcript when called from the main pipeline")
for component in (
    "Microsoft.VisualStudio.Component.VC.Tools.x86.x64",
    "Microsoft.VisualStudio.Component.VC.CMake.Project",
    "Microsoft.VisualStudio.Component.Windows11SDK.26100",
    "Microsoft.VisualStudio.Component.VC.Redist.14.Latest",
):
    if component not in vs_installer:
        errors.append(f"Visual Studio Build Tools installer does not explicitly request: {component}")

restore = (ROOT / "tool/restore_original_assets.ps1").read_text(encoding="utf-8-sig")
if "param([switch]$IconOnly)" not in restore or "5cb8ce26841af65f774ed8c68ba248c96952710e" not in restore or "Save-RafiqDownload" not in restore:
    errors.append("Original GDD icon-only restore/hash verification or retry-capable download is missing")

# Verify the obsolete shortcut target cannot remain in the package.
if (ROOT / "scripts/create_shortcut.ps1").exists():
    errors.append("Obsolete shortcut script still targets the temporary build folder")


setup_batch = (ROOT / "SETUP-AND-BUILD.bat").read_text(encoding="utf-8-sig")
if "tool\\build_windows.ps1" not in setup_batch or "subst %MAP_DRIVE%" not in setup_batch or "%systemroot%\\system32\\windowspowershell" not in setup_batch.lower():
    errors.append("SETUP-AND-BUILD.bat must call the unified build pipeline through a temporary SUBST path and explicit PowerShell path")
for ps1 in list((ROOT / "tool").glob("*.ps1")) + list((ROOT / "scripts").glob("*.ps1")):
    raw = ps1.read_bytes()
    decoded = raw.decode("utf-8-sig")
    if any(ord(ch) > 127 for ch in decoded) and not raw.startswith(b"\xef\xbb\xbf"):
        errors.append(f"PowerShell 5.1 Arabic text requires a UTF-8 BOM: {ps1.relative_to(ROOT)}")
def powershell_delimiter_error(source_text: str):
    """Lightweight PS delimiter scan; it is not a substitute for powershell.exe parsing."""
    stack = []
    pairs = {')': '(', ']': '[', '}': '{'}
    i = 0
    n = len(source_text)
    while i < n:
        # PowerShell comments.
        if source_text[i] == '#':
            j = source_text.find('\n', i + 1)
            i = n if j < 0 else j + 1
            continue
        # Here-strings: @' ... '@ and @" ... "@. Terminators must start a line.
        if source_text.startswith("@'", i) or source_text.startswith('@"', i):
            terminator = "'@" if source_text[i + 1] == "'" else '"@'
            line_end = source_text.find('\n', i + 2)
            if line_end < 0:
                return 'unterminated here-string opener'
            search = line_end + 1
            end = None
            while search < n:
                if (search == 0 or source_text[search - 1] == '\n') and source_text.startswith(terminator, search):
                    end = search + 2
                    break
                next_line = source_text.find('\n', search)
                if next_line < 0:
                    break
                search = next_line + 1
            if end is None:
                return 'unterminated here-string'
            i = end
            continue
        # Single- and double-quoted strings.
        if source_text[i] in "'\"":
            quote = source_text[i]
            i += 1
            while i < n:
                if quote == "'" and source_text.startswith("''", i):
                    i += 2
                    continue
                if quote == '"' and source_text[i] == '`':
                    i += 2
                    continue
                if source_text[i] == quote:
                    i += 1
                    break
                i += 1
            else:
                return 'unterminated quoted string'
            continue
        # Backtick line continuation / escaping outside strings.
        if source_text[i] == '`':
            i += 2
            continue
        ch = source_text[i]
        if ch in '([{':
            stack.append((ch, i))
        elif ch in pairs:
            if not stack or stack[-1][0] != pairs[ch]:
                return f'unmatched {ch} at offset {i}'
            stack.pop()
        i += 1
    if stack:
        ch, pos = stack[-1]
        return f'unclosed {ch} at offset {pos}'
    return None

for ps1 in list((ROOT / "tool").glob("*.ps1")) + list((ROOT / "scripts").glob("*.ps1")):
    issue = powershell_delimiter_error(ps1.read_text(encoding="utf-8-sig"))
    if issue:
        errors.append(f"PowerShell delimiter scan failed in {ps1.relative_to(ROOT)}: {issue}")

for batch in ROOT.glob("*.bat"):
    raw_batch = batch.read_bytes()
    if raw_batch.startswith(b"\xef\xbb\xbf"):
        errors.append(f"Batch files must remain BOM-free: {batch.name}")
    if b"\r\n" not in raw_batch or raw_batch.replace(b"\r\n", b"").find(b"\n") >= 0:
        errors.append(f"Batch files must use Windows CRLF line endings: {batch.name}")

# Lightweight delimiter scan: catches unmatched Dart block/call/index delimiters
# while deliberately ignoring comments and string literals. It is not a Dart analyzer.
def dart_delimiter_error(source_text: str):
    stack = []
    pairs = {')': '(', ']': '[', '}': '{'}
    i = 0
    n = len(source_text)
    while i < n:
        if source_text.startswith('//', i):
            j = source_text.find('\n', i + 2)
            i = n if j < 0 else j + 1
            continue
        if source_text.startswith('/*', i):
            j = source_text.find('*/', i + 2)
            if j < 0: return 'unterminated block comment'
            i = j + 2
            continue
        quote = None
        qstart = i
        if source_text[i] in "'\"":
            quote = source_text[i]
        elif source_text[i] in 'rR' and i + 1 < n and source_text[i + 1] in "'\"":
            quote = source_text[i + 1]
            qstart = i + 1
        if quote:
            triple = source_text.startswith(quote * 3, qstart)
            delim = quote * (3 if triple else 1)
            j = qstart + len(delim)
            while j < n:
                if not triple and source_text[j] == '\\':
                    j += 2
                    continue
                if source_text.startswith(delim, j):
                    j += len(delim)
                    break
                j += 1
            else:
                return 'unterminated string literal'
            i = j
            continue
        ch = source_text[i]
        if ch in '([{':
            stack.append((ch, i))
        elif ch in pairs:
            if not stack or stack[-1][0] != pairs[ch]:
                return f'unmatched {ch} at offset {i}'
            stack.pop()
        i += 1
    if stack:
        ch, pos = stack[-1]
        return f'unclosed {ch} at offset {pos}'
    return None

for dart_file in source_files + list((ROOT / "test").rglob("*.dart")):
    issue = dart_delimiter_error(dart_file.read_text(encoding="utf-8"))
    if issue:
        errors.append(f"Dart delimiter scan failed in {dart_file.relative_to(ROOT)}: {issue}")

print(f"Project root: {ROOT}")
print(f"Dart source files: {len(source_files)}")
print(f"Dart tests: {len(list((ROOT / 'test').rglob('*_test.dart')))}")
print(f"PowerShell scripts: {len(list((ROOT / 'tool').glob('*.ps1')) + list((ROOT / 'scripts').glob('*.ps1')))}")
if errors:
    print("AUDIT: FAIL")
    for error in errors:
        print(f" - {error}")
    sys.exit(1)
print("AUDIT: PASS (source tree, imports, dependency declarations, design locks, toolchain paths, deployment and data-protection guards)")
print("Note: static checks do not replace PowerShell execution, flutter analyze, flutter test, or a real Windows release build.")
