$ErrorActionPreference = 'Stop'
$projectRoot = [System.IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
if (-not (Test-Path -LiteralPath (Join-Path $projectRoot 'pubspec.yaml') -PathType Leaf)) {
    throw "Project root is invalid; pubspec.yaml was not found: $projectRoot"
}
if ([regex]::IsMatch($projectRoot, '[^\x00-\x7F]')) {
    throw "The project path is not ASCII. Run SETUP-AND-BUILD.bat so it can create a temporary SUBST drive for this build. Current path: $projectRoot"
}
if ($projectRoot.Length -gt 110 -or $projectRoot -notmatch '^[A-Za-z]:\\') {
    throw "The project path is not a short mapped drive. Run SETUP-AND-BUILD.bat to use a temporary SUBST drive mapping. Current path: $projectRoot"
}
. (Join-Path $PSScriptRoot 'toolchain.ps1')
$toolPaths = Get-RafiqToolPaths
$logRoot = $toolPaths.LogsRoot
New-Item -ItemType Directory -Path $logRoot -Force | Out-Null
$logPath = Join-Path $logRoot ('build-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.log')
$transcriptStarted = $false
$originalCiValue = $env:CI
$changedCiValue = $false
$originalParentTranscript = $env:RAFIQ_PARENT_TRANSCRIPT
$setParentTranscript = $false

function Invoke-RafiqTool {
    param(
        [Parameter(Mandatory = $true)][string]$Executable,
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [Parameter(Mandatory = $true)][string]$Step
    )
    Write-Host "`n===== $Step ====="
    & $Executable @Arguments 2>&1 | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -ne 0) {
        throw "$Step failed with exit code $LASTEXITCODE. Full log: $logPath"
    }
}

function Invoke-RafiqPubGet {
    param([Parameter(Mandatory = $true)][string]$FlutterExe)
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        Write-Host "`n===== Resolve Dart/Flutter packages (attempt $attempt of 3) ====="
        & $FlutterExe pub get 2>&1 | ForEach-Object { Write-Host $_ }
        if ($LASTEXITCODE -eq 0) {
            if (-not (Test-Path -LiteralPath (Join-Path $projectRoot 'pubspec.lock') -PathType Leaf)) {
                throw 'flutter pub get returned success but pubspec.lock was not created; dependency resolution is incomplete.'
            }
            return
        }
        $exitCode = $LASTEXITCODE
        if ($attempt -eq 3) { throw "flutter pub get failed after 3 attempts (exit $exitCode). No cache was deleted; review the log for the package/network error." }
        Write-Warning "flutter pub get failed with exit $exitCode. Retrying without deleting the Pub cache..."
        Start-Sleep -Seconds (3 * $attempt)
    }
}

function Get-RafiqWindowsSdkInstallation {
    # KitsRoot10 is the authoritative Windows SDK install root. Do not assume
    # that the user installed the SDK under Program Files (x86).
    $candidateRoots = @()
    foreach ($registryPath in @(
        'HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows Kits\Installed Roots'
    )) {
        try {
            $registryValue = Get-ItemProperty -LiteralPath $registryPath -Name KitsRoot10 -ErrorAction Stop
            $root = [string]$registryValue.KitsRoot10
            if (-not [string]::IsNullOrWhiteSpace($root)) {
                $root = $root.TrimEnd('\')
                if ((Test-Path -LiteralPath (Join-Path $root 'Include') -PathType Container) -and
                    -not ($candidateRoots -contains $root)) {
                    $candidateRoots += $root
                }
            }
        } catch { }
    }

    # Retain the standard location as a fallback for images where the registry
    # key was removed or not exposed to this PowerShell registry view.
    $programFilesX86 = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::ProgramFilesX86)
    if (-not [string]::IsNullOrWhiteSpace($programFilesX86)) {
        $fallbackRoot = Join-Path $programFilesX86 'Windows Kits\10'
        if ((Test-Path -LiteralPath (Join-Path $fallbackRoot 'Include') -PathType Container) -and
            -not ($candidateRoots -contains $fallbackRoot)) {
            $candidateRoots += $fallbackRoot
        }
    }

    foreach ($kitsRoot in $candidateRoots) {
        $includeRoot = Join-Path $kitsRoot 'Include'
        $libRoot = Join-Path $kitsRoot 'Lib'
        $sdkVersions = @(Get-ChildItem -LiteralPath $includeRoot -Directory -ErrorAction SilentlyContinue | Where-Object {
            (Test-Path -LiteralPath (Join-Path $_.FullName 'um\Windows.h') -PathType Leaf) -and
            (Test-Path -LiteralPath (Join-Path $_.FullName 'shared\winapifamily.h') -PathType Leaf) -and
            (Test-Path -LiteralPath (Join-Path $_.FullName 'ucrt\stdio.h') -PathType Leaf) -and
            (Test-Path -LiteralPath (Join-Path $libRoot ($_.Name + '\um\x64\kernel32.lib')) -PathType Leaf) -and
            (Test-Path -LiteralPath (Join-Path $libRoot ($_.Name + '\ucrt\x64\ucrt.lib')) -PathType Leaf)
        } | Sort-Object { try { [version]$_.Name } catch { [version]'0.0' } })
        if ($sdkVersions.Count -eq 0) { continue }

        $sdkVersion = $sdkVersions[-1].Name
        $sdkBinRoot = Join-Path $kitsRoot 'bin'
        $sdkRc = Join-Path $sdkBinRoot ($sdkVersion + '\x64\rc.exe')
        $sdkMt = Join-Path $sdkBinRoot ($sdkVersion + '\x64\mt.exe')
        if ((Test-Path -LiteralPath $sdkRc -PathType Leaf) -and (Test-Path -LiteralPath $sdkMt -PathType Leaf)) {
            return [pscustomobject]@{
                Root = $kitsRoot
                Version = $sdkVersion
                IncludeRoot = $includeRoot
                LibraryRoot = $libRoot
                ResourceCompiler = $sdkRc
                ManifestTool = $sdkMt
            }
        }
    }
    return $null
}

function Get-RafiqWindowsBuildTools {
    $programFilesX86 = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::ProgramFilesX86)
    $vswhereCandidates = @()
    if (-not [string]::IsNullOrWhiteSpace($programFilesX86)) {
        $vswhereCandidates += (Join-Path $programFilesX86 'Microsoft Visual Studio\Installer\vswhere.exe')
    }
    $pathVswhere = Get-Command vswhere.exe -ErrorAction SilentlyContinue
    if ($pathVswhere -and $pathVswhere.Source) { $vswhereCandidates += $pathVswhere.Source }
    $vswhere = $vswhereCandidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
    if (-not $vswhere) {
        Write-Warning 'vswhere.exe was not found. Visual Studio Build Tools detection cannot continue.'
        return $null
    }

    # -all is intentional: a newer incomplete VS instance must not hide an
    # older instance that already has every component needed by Flutter.
    $installPaths = @(& $vswhere -all -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null |
        Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
    if ($LASTEXITCODE -ne 0 -or $installPaths.Count -eq 0) {
        Write-Warning 'vswhere found no Visual Studio instance containing the x86/x64 MSVC compiler component.'
        return $null
    }

    $sdk = Get-RafiqWindowsSdkInstallation
    if (-not $sdk) {
        Write-Warning 'A complete Windows 10/11 SDK (headers, x64 libraries, rc.exe and mt.exe) was not found in the registered SDK roots.'
        return $null
    }

    foreach ($installPathValue in $installPaths) {
        $installPath = ([string]$installPathValue).Trim()
        if (-not (Test-Path -LiteralPath $installPath -PathType Container)) { continue }

        $vcvars = Join-Path $installPath 'VC\Auxiliary\Build\vcvars64.bat'
        $msbuild = Join-Path $installPath 'MSBuild\Current\Bin\MSBuild.exe'
        $cmake = Join-Path $installPath 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe'
        if (-not (Test-Path -LiteralPath $vcvars -PathType Leaf) -or
            -not (Test-Path -LiteralPath $msbuild -PathType Leaf) -or
            -not (Test-Path -LiteralPath $cmake -PathType Leaf)) {
            Write-Warning "Skipping incomplete Visual Studio instance (MSVC/MSBuild/CMake layout check failed): $installPath"
            continue
        }

        $compilerRoot = Join-Path $installPath 'VC\Tools\MSVC'
        $compilerVersions = @()
        if (Test-Path -LiteralPath $compilerRoot) {
            $compilerVersions = @(Get-ChildItem -LiteralPath $compilerRoot -Directory -ErrorAction SilentlyContinue | Where-Object {
                $_.Name -match '^\d+(\.\d+){2,3}$'
            } | Sort-Object { [version]$_.Name })
        }
        if ($compilerVersions.Count -eq 0) {
            Write-Warning "Skipping Visual Studio instance because no MSVC toolset directory was found: $installPath"
            continue
        }
        $clExe = Join-Path $compilerVersions[-1].FullName 'bin\Hostx64\x64\cl.exe'
        if (-not (Test-Path -LiteralPath $clExe -PathType Leaf)) {
            Write-Warning "Skipping Visual Studio instance because the x64 host compiler is missing: $installPath"
            continue
        }

        # Find a matching x64 CRT payload to deploy beside the EXE.
        $redistRoot = Join-Path $installPath 'VC\Redist\MSVC'
        $runtimeDirectory = $null
        $runtimeCandidates = @()
        if (Test-Path -LiteralPath $redistRoot -PathType Container) {
            $runtimeCandidates = @(Get-ChildItem -LiteralPath $redistRoot -Directory -ErrorAction SilentlyContinue | Where-Object {
                $_.Name -match '^\d+(\.\d+){2,3}$'
            } | Sort-Object { [version]$_.Name })
        }
        foreach ($runtimeCandidate in $runtimeCandidates) {
            $crtPath = Join-Path $runtimeCandidate.FullName 'x64'
            if (-not (Test-Path -LiteralPath $crtPath -PathType Container)) { continue }
            $crtRoots = @(Get-ChildItem -LiteralPath $crtPath -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'Microsoft.VC*.CRT' })
            foreach ($crtRoot in $crtRoots) {
                $candidateRuntime = $crtRoot.FullName
                if ((Test-Path -LiteralPath (Join-Path $candidateRuntime 'msvcp140.dll') -PathType Leaf) -and
                    (Test-Path -LiteralPath (Join-Path $candidateRuntime 'vcruntime140.dll') -PathType Leaf) -and
                    (Test-Path -LiteralPath (Join-Path $candidateRuntime 'vcruntime140_1.dll') -PathType Leaf)) {
                    $runtimeDirectory = $candidateRuntime
                }
            }
        }
        if (-not $runtimeDirectory) {
            Write-Warning "Skipping Visual Studio instance because a complete x64 VC runtime payload is missing: $installPath"
            continue
        }

        $cmakeVersionLine = & $cmake --version 2>$null | Select-Object -First 1
        $cmakeExitCode = $LASTEXITCODE
        $cmakeMatch = [regex]::Match([string]$cmakeVersionLine, 'cmake version (\d+\.\d+\.\d+)')
        if ($cmakeExitCode -ne 0 -or -not $cmakeMatch.Success -or [version]$cmakeMatch.Groups[1].Value -lt [version]'3.14.0') {
            Write-Warning "Skipping Visual Studio instance because CMake is missing, unreadable or too old: $installPath"
            continue
        }

        return [pscustomobject]@{
            InstallPath = $installPath
            VsWhere = $vswhere
            WindowsSdkRoot = $sdk.Root
            WindowsSdkVersion = $sdk.Version
            CMakePath = $cmake
            CMakeVersion = $cmakeMatch.Groups[1].Value
            MSBuildPath = $msbuild
            CompilerPath = $clExe
            RuntimeDirectory = $runtimeDirectory
            WindowsSdkResourceCompiler = $sdk.ResourceCompiler
            WindowsSdkManifestTool = $sdk.ManifestTool
        }
    }

    Write-Warning 'No Visual Studio instance passed every compiler, runtime, CMake and Windows SDK check.'
    return $null
}

function Ensure-RafiqWindowsBuildTools {
    $found = Get-RafiqWindowsBuildTools
    if ($found) {
        Write-Host "[OK] Visual Studio C++: $($found.InstallPath)"
        Write-Host "[OK] Windows SDK: $($found.WindowsSdkVersion) ($($found.WindowsSdkRoot))"
        Write-Host "[OK] CMake: $($found.CMakeVersion)"
        Write-Host "[OK] MSBuild: $($found.MSBuildPath)"
        Write-Host "[OK] MSVC compiler: $($found.CompilerPath)"
        Write-Host "[OK] x64 app-local VC runtime: $($found.RuntimeDirectory)"
        Write-Host "[OK] Windows SDK resource compiler: $($found.WindowsSdkResourceCompiler)"
        Write-Host "[OK] Windows SDK manifest tool: $($found.WindowsSdkManifestTool)"
        return $found
    }

    Write-Host ''
    Write-Host 'This computer does not yet have the complete Windows C++ build toolchain.' -ForegroundColor Yellow
    Write-Host 'Flutter Windows builds require Microsoft Visual Studio Desktop development with C++ and a Windows SDK.'
    Write-Host 'Starting the official Microsoft installer. Windows may display a UAC administrator approval prompt.'
    & (Join-Path $PSScriptRoot 'install_windows_build_tools.ps1')
    $found = Get-RafiqWindowsBuildTools
    if (-not $found) {
        throw 'The Microsoft installer finished, but the C++ workload/Windows SDK could not yet be confirmed. Open Visual Studio Installer, finish or repair Desktop development with C++, then run this file again.'
    }
    Write-Host "[OK] Visual Studio C++: $($found.InstallPath)"
    Write-Host "[OK] Windows SDK: $($found.WindowsSdkVersion) ($($found.WindowsSdkRoot))"
    Write-Host "[OK] CMake: $($found.CMakeVersion)"
    Write-Host "[OK] MSBuild: $($found.MSBuildPath)"
    Write-Host "[OK] MSVC compiler: $($found.CompilerPath)"
    Write-Host "[OK] x64 app-local VC runtime: $($found.RuntimeDirectory)"
    Write-Host "[OK] Windows SDK resource compiler: $($found.WindowsSdkResourceCompiler)"
    Write-Host "[OK] Windows SDK manifest tool: $($found.WindowsSdkManifestTool)"
    return $found
}

try {
    Start-Transcript -Path $logPath -Append -Force | Out-Null
    $transcriptStarted = $true
    $env:RAFIQ_PARENT_TRANSCRIPT = $logPath
    $setParentTranscript = $true
    Set-Location -LiteralPath $projectRoot
    if ([string]::IsNullOrWhiteSpace([string]$env:CI)) { $env:CI = 'true'; $changedCiValue = $true }
    if (-not [Environment]::Is64BitOperatingSystem) { throw 'Rafiq Strength Windows release builds require a 64-bit Windows installation.' }
    $windowsVersion = [Environment]::OSVersion.Version
    if ($windowsVersion.Major -lt 10) { throw "Windows 10 or Windows 11 is required. Detected Windows version: $windowsVersion" }
    $runningApp = Get-Process -Name 'rafiq_strength' -ErrorAction SilentlyContinue
    if ($runningApp) { throw 'Close Rafiq Strength before starting an update. The installer never stops the app automatically.' }
    Write-Host '============================================================'
    Write-Host 'RAFIQ STRENGTH - SAFE WINDOWS BUILD + UPDATE'
    Write-Host 'No permanent PATH changes are made. Microsoft Installer manages its own Windows components.'
    Write-Host '============================================================'

    $tools = Initialize-RafiqToolchain -DownloadFlutterIfMissing
    $toolchain = Ensure-RafiqWindowsBuildTools

    $flutterVersionLines = & $tools.FlutterExe --version 2>&1
    $flutterVersionExit = $LASTEXITCODE
    $flutterVersionLines | ForEach-Object { Write-Host $_ }
    if ($flutterVersionExit -ne 0) { throw "Flutter failed its version check with exit code $flutterVersionExit." }
    $flutterVersionText = $flutterVersionLines -join "`n"
    $flutterVersionMatch = [regex]::Match($flutterVersionText, 'Flutter\s+(\d+\.\d+\.\d+)')
    if (-not $flutterVersionMatch.Success) { throw 'Could not read the Flutter SDK version; setup stopped before downloading packages.' }
    $flutterVersion = [version]$flutterVersionMatch.Groups[1].Value
    if ($flutterVersionText -notmatch '(?i)channel\s+stable') { throw 'A Flutter Stable SDK is required. Switch the existing SDK to Stable, then retry.' }
    if ($flutterVersion -lt [version]'3.50.3') {
        throw "Flutter $flutterVersion is too old. This project requires Flutter 3.50.3 or newer on Stable."
    }
    $dartVersionMatch = [regex]::Match($flutterVersionText, 'Dart\s+(\d+\.\d+\.\d+)')
    if (-not $dartVersionMatch.Success) { throw 'Could not read the Dart version bundled with Flutter; setup stopped before downloading packages.' }
    $dartVersion = [version]$dartVersionMatch.Groups[1].Value
    if ($dartVersion -lt [version]'3.14.3') {
        throw "Dart $dartVersion was detected. This project requires Dart 3.14.3 or later; install/use Flutter 3.50.3 Stable or newer."
    }
    Write-Host "[OK] Flutter SDK: $flutterVersion (minimum 3.50.3)"
    Write-Host "[OK] Dart SDK: $dartVersion (minimum 3.14.3)"
    Write-Host "`n===== Flutter diagnostics (other platforms may show warnings) ====="
    & $tools.FlutterExe doctor -v 2>&1 | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "flutter doctor returned $LASTEXITCODE. The Windows C++ workload and SDK were already checked separately; continuing to the Windows build."
    }

    $windowsRoot = Join-Path $projectRoot 'windows'
    $windowsCMake = Join-Path $windowsRoot 'CMakeLists.txt'
    if (-not (Test-Path -LiteralPath $windowsRoot -PathType Container)) {
        Write-Host '[Windows Runner] No Windows runner directory exists; generating the standard Flutter Windows runner...'
        Invoke-RafiqTool -Executable $tools.FlutterExe -Arguments @('create', '--platforms=windows', '--project-name=rafiq_strength', '--org=com.rafiqstrength', '--no-pub', '.') -Step 'Generate Windows runner'
    } elseif (-not (Test-Path -LiteralPath $windowsCMake -PathType Leaf)) {
        throw "A partial Windows runner folder exists but windows\CMakeLists.txt is missing: $windowsRoot. It was not overwritten automatically; preserve/inspect it, then regenerate the Windows platform runner and retry."
    }

    $requiredRunnerFiles = @(
        'CMakeLists.txt',
        'runner\CMakeLists.txt',
        'runner\main.cpp',
        'runner\flutter_window.cpp',
        'runner\win32_window.cpp',
        'runner\utils.cpp',
        'runner\Runner.rc'
    )
    $missingRunnerFiles = @($requiredRunnerFiles | Where-Object {
        -not (Test-Path -LiteralPath (Join-Path $windowsRoot $_) -PathType Leaf)
    })
    if ($missingRunnerFiles.Count -gt 0) {
        throw ('The Windows runner is incomplete. Missing files: ' + ($missingRunnerFiles -join ', ') + '. No existing runner files were overwritten.')
    }

    $assetsScript = Join-Path $PSScriptRoot 'restore_original_assets.ps1'
    $iconPath = Join-Path $projectRoot 'assets\reference\app-v03\rafiq.ico'
    Write-Host '[App icon] Checking/restoring the exact original GDD icon (Git blob SHA-1)...'
    & $assetsScript -IconOnly
    if (-not (Test-Path -LiteralPath $iconPath -PathType Leaf)) { throw 'Verified app icon is still missing.' }

    $runnerResources = Join-Path $projectRoot 'windows\runner\resources'
    New-Item -ItemType Directory -Path $runnerResources -Force | Out-Null
    $runnerIcon = Join-Path $runnerResources 'app_icon.ico'
    Copy-Item -LiteralPath $iconPath -Destination $runnerIcon -Force
    $resourceFile = Join-Path $projectRoot 'windows\runner\Runner.rc'
    if (-not (Test-Path -LiteralPath $resourceFile -PathType Leaf)) {
        throw 'Flutter generated no windows\runner\Runner.rc file; Windows runner generation is incomplete.'
    }
    $resourceText = Get-Content -LiteralPath $resourceFile -Raw
    if ($resourceText -notmatch 'app_icon\.ico') {
        throw 'The generated Windows resource file does not reference app_icon.ico; no custom icon was silently skipped.'
    }

    Invoke-RafiqTool -Executable $tools.FlutterExe -Arguments @('precache', '--windows') -Step 'Download Flutter Windows engine artifacts'
    Invoke-RafiqPubGet -FlutterExe $tools.FlutterExe
    Invoke-RafiqTool -Executable $tools.FlutterExe -Arguments @('analyze') -Step 'Dart static analysis'
    Invoke-RafiqTool -Executable $tools.FlutterExe -Arguments @('test') -Step 'Automated tests'
    Invoke-RafiqTool -Executable $tools.FlutterExe -Arguments @('build', 'windows', '--release') -Step 'Windows Release build'

    $releaseRoot = Join-Path $projectRoot 'build\windows\x64\runner\Release'
    $releaseExe = Join-Path $releaseRoot 'rafiq_strength.exe'
    if (-not (Test-Path -LiteralPath $releaseExe -PathType Leaf)) {
        throw 'Build reported success but rafiq_strength.exe was not created.'
    }
    if (-not (Test-Path -LiteralPath (Join-Path $releaseRoot 'flutter_windows.dll') -PathType Leaf) -or
        -not (Test-Path -LiteralPath (Join-Path $releaseRoot 'icudtl.dat') -PathType Leaf) -or
        -not (Test-Path -LiteralPath (Join-Path $releaseRoot 'data\flutter_assets') -PathType Container)) {
        throw 'The release folder is missing a required Flutter runtime file (flutter_windows.dll, icudtl.dat, or data\flutter_assets); deployment was stopped.'
    }

    # Flutter's Windows deployment guidance supports application-local VC++ runtime
    # DLLs. Bundle these beside the EXE so this app is not dependent on PATH or on
    # another application's runtime installation when it is launched locally.
    $runtimeSourceRoot = $toolchain.RuntimeDirectory
    if (-not (Test-Path -LiteralPath $runtimeSourceRoot -PathType Container)) { throw "Visual C++ x64 app-local runtime folder is missing: $runtimeSourceRoot" }
    Get-ChildItem -LiteralPath $runtimeSourceRoot -File | Copy-Item -Destination $releaseRoot -Force
    foreach ($runtimeDll in @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')) {
        if (-not (Test-Path -LiteralPath (Join-Path $releaseRoot $runtimeDll) -PathType Leaf)) {
            throw "Required Visual C++ app-local runtime DLL is missing after staging: $runtimeDll"
        }
    }

    $versionLine = Get-Content -LiteralPath (Join-Path $projectRoot 'pubspec.yaml') | Where-Object { $_ -match '^version:' } | Select-Object -First 1
    if (-not $versionLine) { throw 'pubspec.yaml does not declare an application version.' }
    $appVersion = ($versionLine -replace '^version:\s*', '').Trim().Trim([char]39).Trim([char]34)
    & (Join-Path $projectRoot 'scripts\install_update.ps1') -SourceRelease $releaseRoot -IconPath $iconPath -Version $appVersion

    $installedRoot = Join-Path $toolPaths.LocalRoot 'Programs\RafiqStrength'
    $installedExe = Join-Path $installedRoot 'rafiq_strength.exe'
    if (-not (Test-Path -LiteralPath $installedExe -PathType Leaf)) {
        throw 'The installation script returned success but the stable installed EXE is missing.'
    }

    Write-Host "`n[SUCCESS] Analysis, tests, Windows release build, transactional install, startup-window smoke test and shortcut update completed."
    Write-Host 'Rafiq Strength is installed. Open its desktop shortcut to start using it.'
    Write-Host "Build log: $logPath"
} catch {
    Write-Host "`n[BUILD FAILED] $($_.Exception.Message)" -ForegroundColor Red
    if ($_.ScriptStackTrace) { Write-Host $_.ScriptStackTrace -ForegroundColor DarkRed }
    Write-Host "Log: $logPath"
    exit 1
} finally {
    if ($transcriptStarted) { Stop-Transcript | Out-Null }
    if ($changedCiValue) { $env:CI = $originalCiValue }
    if ($setParentTranscript) {
        if ([string]::IsNullOrWhiteSpace([string]$originalParentTranscript)) {
            Remove-Item Env:\RAFIQ_PARENT_TRANSCRIPT -ErrorAction SilentlyContinue
        } else {
            $env:RAFIQ_PARENT_TRANSCRIPT = $originalParentTranscript
        }
    }
}
