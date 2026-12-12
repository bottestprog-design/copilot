[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$SourceRelease,
    [Parameter(Mandatory = $true)][string]$IconPath,
    [Parameter(Mandatory = $true)][string]$Version
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\tool\toolchain.ps1')
$toolPaths = Get-RafiqToolPaths
$source = (Resolve-Path -LiteralPath $SourceRelease).Path
$iconSource = (Resolve-Path -LiteralPath $IconPath).Path
$exeName = 'rafiq_strength.exe'
if (-not (Test-Path -LiteralPath (Join-Path $source $exeName) -PathType Leaf)) { throw 'The release source does not contain rafiq_strength.exe.' }
if (-not (Test-Path -LiteralPath (Join-Path $source 'flutter_windows.dll') -PathType Leaf) -or
    -not (Test-Path -LiteralPath (Join-Path $source 'icudtl.dat') -PathType Leaf) -or
    -not (Test-Path -LiteralPath (Join-Path $source 'data\flutter_assets') -PathType Container) -or
    -not (Test-Path -LiteralPath (Join-Path $source 'msvcp140.dll') -PathType Leaf) -or
    -not (Test-Path -LiteralPath (Join-Path $source 'vcruntime140.dll') -PathType Leaf) -or
    -not (Test-Path -LiteralPath (Join-Path $source 'vcruntime140_1.dll') -PathType Leaf)) {
    throw 'The release source is incomplete (EXE, Flutter runtime, assets or VC++ runtime DLLs); installation was not started.'
}
if ([string]::IsNullOrWhiteSpace($Version)) { throw 'A non-empty application version is required.' }

$programsRoot = Join-Path $toolPaths.LocalRoot 'Programs'
$installRoot = Join-Path $programsRoot 'RafiqStrength'
$installRunId = [guid]::NewGuid().ToString('N')
$stageRoot = Join-Path $programsRoot ('RafiqStrength.__staging-' + $installRunId)
$markerName = '.rafiqstrength-managed.json'
$markerPath = Join-Path $installRoot $markerName
$desktop = [Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)
if ([string]::IsNullOrWhiteSpace($desktop) -or -not (Test-Path -LiteralPath $desktop -PathType Container)) {
    throw 'Windows could not resolve the physical Desktop folder for the Rafiq Strength shortcut. No existing shortcut was changed.'
}
$linkPath = Join-Path $desktop 'رفيق القوة.lnk'
$target = Join-Path $installRoot $exeName
$safeVersion = $Version -replace '[^0-9A-Za-z._-]', '_'
$iconHash = (Get-FileHash -LiteralPath $iconSource -Algorithm SHA256).Hash.ToLowerInvariant()
$iconFileName = "rafiq-$safeVersion-$($iconHash.Substring(0, 12)).ico"
$stagedLinkFolder = Join-Path $desktop ('.RafiqStrength-update-' + [guid]::NewGuid().ToString('N'))
$stagedLinkPath = Join-Path $stagedLinkFolder 'desktop-link.lnk'
$previousRoot = $null
$installedNew = $false
$smokeProcess = $null
$smokePassed = $false
$shortcutBackupPath = $null
$shortcutCreated = $false
$preserveShortcutBackup = $false
$smokeRoot = Join-Path $toolPaths.TempRoot ('startup-smoke-' + [guid]::NewGuid().ToString('N'))
$wsh = New-Object -ComObject WScript.Shell

# Never update binaries while the app is open; the process is not stopped automatically.
$running = Get-Process -Name 'rafiq_strength' -ErrorAction SilentlyContinue
if ($running) { throw 'أغلق رفيق القوة قبل التحديث. لم يتم إيقاف التطبيق أو تعديل ملفاته.' }

# Only inspect the one expected shortcut name. Never enumerate or touch other shortcuts.
if (Test-Path -LiteralPath $linkPath) {
    $existing = $wsh.CreateShortcut($linkPath)
    $existingTarget = [string]$existing.TargetPath
    $sameTarget = $false
    if (-not [string]::IsNullOrWhiteSpace($existingTarget)) {
        try {
            $existingShort = [RafiqStrength.PathTools]::ToShortPath([IO.Path]::GetFullPath($existingTarget))
            $targetShort = [RafiqStrength.PathTools]::ToShortPath([IO.Path]::GetFullPath($target))
            if ([string]::IsNullOrWhiteSpace($existingShort)) { $existingShort = [IO.Path]::GetFullPath($existingTarget) }
            if ([string]::IsNullOrWhiteSpace($targetShort)) { $targetShort = [IO.Path]::GetFullPath($target) }
            $sameTarget = $existingShort.TrimEnd('\') -ieq $targetShort.TrimEnd('\')
        } catch { $sameTarget = $false }
    }
    $knownOldApp = $false
    if (-not $sameTarget -and -not [string]::IsNullOrWhiteSpace($existingTarget)) {
        try {
            $oldFullPath = [IO.Path]::GetFullPath($existingTarget)
            $knownOldApp = ([IO.Path]::GetFileName($oldFullPath) -ieq $exeName) -and
                ($oldFullPath -match '(?i)\\build\\windows\\x64\\runner\\Release\\rafiq_strength\.exe$')
        } catch { $knownOldApp = $false }
    }
    if (-not $sameTarget -and -not $knownOldApp) {
        throw "يوجد عنصر سطح مكتب باسم 'رفيق القوة' يشير إلى ملف مختلف؛ لم يتم لمسه: $linkPath"
    }
}

if (Test-Path -LiteralPath $installRoot) {
    if (-not (Test-Path -LiteralPath $markerPath -PathType Leaf)) {
        throw "The install folder exists but is not marked as owned by this app. It was preserved: $installRoot"
    }
    try { $currentMarker = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json } catch {
        throw "The existing app marker is unreadable; its folder was preserved: $markerPath"
    }
    if ($currentMarker.product -ne 'RafiqStrength' -or $currentMarker.executable -ne $exeName) {
        throw "The existing folder marker does not identify this application. It was preserved: $installRoot"
    }
}
if (Test-Path -LiteralPath $stageRoot) {
    throw "A previous staging folder exists and was preserved for inspection: $stageRoot"
}

try {
    New-Item -ItemType Directory -Path $stageRoot -Force | Out-Null
    Get-ChildItem -LiteralPath $source -Force | Copy-Item -Destination $stageRoot -Recurse -Force
    Copy-Item -LiteralPath $iconSource -Destination (Join-Path $stageRoot $iconFileName) -Force
    $stageExe = Join-Path $stageRoot $exeName
    if (-not (Test-Path -LiteralPath $stageExe -PathType Leaf) -or
        -not (Test-Path -LiteralPath (Join-Path $stageRoot 'flutter_windows.dll') -PathType Leaf) -or
        -not (Test-Path -LiteralPath (Join-Path $stageRoot 'icudtl.dat') -PathType Leaf) -or
        -not (Test-Path -LiteralPath (Join-Path $stageRoot 'data\flutter_assets') -PathType Container) -or
        -not (Test-Path -LiteralPath (Join-Path $stageRoot 'msvcp140.dll') -PathType Leaf) -or
        -not (Test-Path -LiteralPath (Join-Path $stageRoot 'vcruntime140.dll') -PathType Leaf) -or
        -not (Test-Path -LiteralPath (Join-Path $stageRoot 'vcruntime140_1.dll') -PathType Leaf) -or
        -not (Test-Path -LiteralPath (Join-Path $stageRoot $iconFileName) -PathType Leaf)) {
        throw 'The staged installation failed its required-file checks.'
    }
    $marker = [pscustomobject]@{
        product = 'RafiqStrength'
        version = $Version
        icon_file = $iconFileName
        installed_at = (Get-Date).ToString('o')
        executable = $exeName
        data_policy = 'User data is stored outside the program installation folder.'
    }
    $marker | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $stageRoot $markerName) -Encoding UTF8

    if (Test-Path -LiteralPath $installRoot) {
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
        $previousRoot = Join-Path $programsRoot ("RafiqStrength.previous-$stamp")
        if (Test-Path -LiteralPath $previousRoot) { throw "Previous-version destination already exists: $previousRoot" }
        Move-Item -LiteralPath $installRoot -Destination $previousRoot
    }
    Move-Item -LiteralPath $stageRoot -Destination $installRoot
    $installedNew = $true

    # Verify the exact installed EXE before committing the desktop shortcut.
    # The process is started by this script, checked for a visible main window,
    # then closed cleanly; if it fails, the catch block restores the prior install.
    Write-Host '[Runtime smoke test] Starting the newly installed application on an isolated copy of local data...'
    New-Item -ItemType Directory -Path $smokeRoot -Force | Out-Null
    # Quote the data directory explicitly: a user's profile may not have an 8.3 alias.
    $smokeArgumentLine = '--smoke-test "' + $smokeRoot + '"'
    $smokeProcess = Start-Process -FilePath $target -ArgumentList $smokeArgumentLine -WorkingDirectory $installRoot -PassThru
    $windowFound = $false
    for ($probe = 0; $probe -lt 30; $probe++) {
        Start-Sleep -Seconds 1
        $smokeProcess.Refresh()
        if ($smokeProcess.HasExited) {
            throw "Installed application exited during startup (exit code $($smokeProcess.ExitCode)); desktop shortcut was not changed."
        }
        if ($smokeProcess.MainWindowHandle -ne [IntPtr]::Zero) {
            $windowFound = $true
            break
        }
    }
    if (-not $windowFound) {
        try { $smokeProcess.CloseMainWindow() | Out-Null } catch { }
        try { Stop-Process -Id $smokeProcess.Id -Force -ErrorAction SilentlyContinue } catch { }
        throw 'The newly installed process did not create a visible application window within 30 seconds; desktop shortcut was not changed.'
    }
    try { $smokeProcess.CloseMainWindow() | Out-Null } catch { }
    if (-not $smokeProcess.WaitForExit(5000)) {
        try { Stop-Process -Id $smokeProcess.Id -Force -ErrorAction SilentlyContinue } catch { }
    }
    $smokePassed = $true
    $smokeProcess = $null

    # The smoke copy is disposable and is always removed by this install script.
    # It never becomes the user's actual application data directory.
    if (Test-Path -LiteralPath $smokeRoot) {
        Remove-Item -LiteralPath $smokeRoot -Recurse -Force
    }

    # Prepare the staged link only after the versioned icon is physically present
    # at its final install path. This avoids Explorer caching a missing icon path.
    # The temporary folder is hidden and unique on the Desktop volume.
    New-Item -ItemType Directory -Path $stagedLinkFolder -Force | Out-Null
    (Get-Item -LiteralPath $stagedLinkFolder).Attributes = [IO.FileAttributes]::Hidden
    $stagedLink = $wsh.CreateShortcut($stagedLinkPath)
    $stagedLink.TargetPath = $target
    $stagedLink.WorkingDirectory = $installRoot
    $stagedLink.IconLocation = (Join-Path $installRoot $iconFileName) + ',0'
    $stagedLink.Description = 'رفيق القوة — جدول التدريب الشخصي'
    $stagedLink.WindowStyle = 1
    $stagedLink.Save()
    if (-not (Test-Path -LiteralPath $stagedLinkPath -PathType Leaf)) {
        throw 'Windows did not create the staged desktop shortcut; the previous installation will be restored.'
    }

    # Re-open the .lnk through the Shell COM API before replacing the user's link.
    $stagedCheck = $wsh.CreateShortcut($stagedLinkPath)
    if ([IO.Path]::GetFullPath([string]$stagedCheck.TargetPath) -ine [IO.Path]::GetFullPath($target) -or
        [IO.Path]::GetFullPath([string]$stagedCheck.WorkingDirectory).TrimEnd('\') -ine [IO.Path]::GetFullPath($installRoot).TrimEnd('\') -or
        [string]$stagedCheck.IconLocation -ine ((Join-Path $installRoot $iconFileName) + ',0')) {
        throw 'The staged desktop shortcut did not retain the expected EXE, working directory and versioned icon; the old shortcut was not changed.'
    }

    # Keep a same-volume backup of the previous app-owned link until the final
    # shortcut has been read back and verified. This also enables rollback.
    $shortcutBackupPath = Join-Path $stagedLinkFolder 'previous-shortcut.lnk'
    if (Test-Path -LiteralPath $linkPath) {
        [System.IO.File]::Replace($stagedLinkPath, $linkPath, $shortcutBackupPath)
    } else {
        [System.IO.File]::Move($stagedLinkPath, $linkPath)
        $shortcutCreated = $true
    }

    $committedLink = $wsh.CreateShortcut($linkPath)
    if ([IO.Path]::GetFullPath([string]$committedLink.TargetPath) -ine [IO.Path]::GetFullPath($target) -or
        [IO.Path]::GetFullPath([string]$committedLink.WorkingDirectory).TrimEnd('\') -ine [IO.Path]::GetFullPath($installRoot).TrimEnd('\') -or
        [string]$committedLink.IconLocation -ine ((Join-Path $installRoot $iconFileName) + ',0')) {
        throw 'The committed desktop shortcut failed read-back verification; rollback will restore the previous link.'
    }
    if (Test-Path -LiteralPath $shortcutBackupPath -PathType Leaf) {
        Remove-Item -LiteralPath $shortcutBackupPath -Force
    }
} catch {
    $failure = $_
    if ($shortcutBackupPath -and (Test-Path -LiteralPath $shortcutBackupPath -PathType Leaf)) {
        try {
            if (Test-Path -LiteralPath $linkPath -PathType Leaf) {
                [System.IO.File]::Replace($shortcutBackupPath, $linkPath, $null)
            } else {
                [System.IO.File]::Move($shortcutBackupPath, $linkPath)
            }
            Write-Warning 'The previous desktop shortcut was restored after a failed shortcut verification.'
        } catch {
            $preserveShortcutBackup = $true
            Write-Warning "Could not restore the previous desktop shortcut automatically. Backup is preserved at $shortcutBackupPath. Error: $($_.Exception.Message)"
        }
    } elseif ($shortcutCreated -and (Test-Path -LiteralPath $linkPath -PathType Leaf)) {
        try { Remove-Item -LiteralPath $linkPath -Force } catch { Write-Warning "Could not remove the newly-created invalid shortcut: $linkPath" }
    }
    if ($smokeProcess -and -not $smokePassed) {
        try {
            $smokeProcess.Refresh()
            if (-not $smokeProcess.HasExited) {
                $smokeProcess.CloseMainWindow() | Out-Null
                if (-not $smokeProcess.WaitForExit(3000)) {
                    Stop-Process -Id $smokeProcess.Id -Force -ErrorAction SilentlyContinue
                }
            }
        } catch { }
    }
    if ($installedNew -and (Test-Path -LiteralPath $installRoot)) {
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
        $failedRoot = Join-Path $programsRoot ("RafiqStrength.failed-$stamp")
        try {
            Move-Item -LiteralPath $installRoot -Destination $failedRoot
            if ($previousRoot -and (Test-Path -LiteralPath $previousRoot)) {
                Move-Item -LiteralPath $previousRoot -Destination $installRoot
                Write-Warning "The previous installation was restored. The failed new package was preserved at: $failedRoot"
            } else {
                Write-Warning "The new package was preserved at: $failedRoot. No previous installation existed to restore."
            }
        } catch {
            Write-Warning "Automatic rollback could not finish. Both package folders were preserved; inspect $installRoot and $previousRoot. Rollback error: $($_.Exception.Message)"
        }
    } elseif ($previousRoot -and (Test-Path -LiteralPath $previousRoot) -and -not (Test-Path -LiteralPath $installRoot)) {
        try { Move-Item -LiteralPath $previousRoot -Destination $installRoot } catch {
            Write-Warning "The previous version remains preserved at $previousRoot; restore it manually if necessary."
        }
    }
    throw $failure
} finally {
    # Remove only temporary artifacts created under our unique names in this run.
    if (Test-Path -LiteralPath $stageRoot) {
        Remove-Item -LiteralPath $stageRoot -Recurse -Force
    }
    if ((Test-Path -LiteralPath $stagedLinkFolder) -and -not $preserveShortcutBackup) {
        Remove-Item -LiteralPath $stagedLinkFolder -Recurse -Force
    } elseif ($preserveShortcutBackup) {
        Write-Warning "Temporary shortcut backup folder was preserved for manual recovery: $stagedLinkFolder"
    }
    if (Test-Path -LiteralPath $smokeRoot) {
        Remove-Item -LiteralPath $smokeRoot -Recurse -Force
    }
}

Write-Host "[OK] Installed app version $Version at: $target"
Write-Host '[OK] Installed executable passed the startup-window smoke test.'
Write-Host "[OK] Updated only this app's desktop shortcut: $linkPath"
Write-Host '[OK] Other desktop shortcuts and user data were not targeted.'
