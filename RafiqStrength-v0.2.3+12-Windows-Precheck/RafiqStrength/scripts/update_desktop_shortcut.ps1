[CmdletBinding()]
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\tool\toolchain.ps1')
$toolPaths = Get-RafiqToolPaths
New-Item -ItemType Directory -Path $toolPaths.LogsRoot -Force | Out-Null
$logPath = Join-Path $toolPaths.LogsRoot ('shortcut-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.log')
Start-Transcript -Path $logPath -Append -Force | Out-Null
try {
$installRoot = Join-Path $toolPaths.LocalRoot 'Programs\RafiqStrength'
$target = Join-Path $installRoot 'rafiq_strength.exe'
$markerPath = Join-Path $installRoot '.rafiqstrength-managed.json'
if (-not (Test-Path -LiteralPath $markerPath -PathType Leaf) -or -not (Test-Path -LiteralPath $target -PathType Leaf)) {
    throw 'التطبيق غير مثبت في مجلد رفيق القوة المعتمد. شغّل SETUP-AND-BUILD.bat أولًا.'
}
$marker = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json
if ($marker.product -ne 'RafiqStrength' -or $marker.executable -ne 'rafiq_strength.exe') {
    throw 'ملف تعريف مجلد التثبيت لا يخص رفيق القوة؛ لم يتم تعديل الاختصار.'
}
$iconName = [string]$marker.icon_file
if ([string]::IsNullOrWhiteSpace($iconName) -or [IO.Path]::GetFileName($iconName) -cne $iconName) {
    throw 'ملف تعريف التطبيق لا يحتوي اسم أيقونة صالحًا؛ لم يتم تعديل الاختصار.'
}
$icon = Join-Path $installRoot $iconName
if (-not (Test-Path -LiteralPath $icon -PathType Leaf)) {
    throw "أيقونة الإصدار غير موجودة؛ لم يتم تعديل الاختصار: $icon"
}
$desktop = [Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)
if ([string]::IsNullOrWhiteSpace($desktop) -or -not (Test-Path -LiteralPath $desktop -PathType Container)) {
    throw 'تعذر تحديد مجلد سطح المكتب الفعلي؛ لم يتم تعديل أي اختصار.'
}
$linkPath = Join-Path $desktop 'رفيق القوة.lnk'
$stageFolder = Join-Path $desktop ('.RafiqStrength-shortcut-' + [guid]::NewGuid().ToString('N'))
$stageLinkPath = Join-Path $stageFolder 'desktop-link.lnk'
$wsh = New-Object -ComObject WScript.Shell
$shortcutBackupPath = Join-Path $stageFolder 'previous-shortcut.lnk'
$shortcutCreated = $false
$preserveShortcutBackup = $false

# Only inspect the exact shortcut name owned by this app. Never enumerate the Desktop.
if (Test-Path -LiteralPath $linkPath) {
    $existing = $wsh.CreateShortcut($linkPath)
    $oldTarget = [string]$existing.TargetPath
    $same = $false
    if (-not [string]::IsNullOrWhiteSpace($oldTarget)) {
        try {
            $oldShort = [RafiqStrength.PathTools]::ToShortPath([IO.Path]::GetFullPath($oldTarget))
            $newShort = [RafiqStrength.PathTools]::ToShortPath([IO.Path]::GetFullPath($target))
            if ([string]::IsNullOrWhiteSpace($oldShort)) { $oldShort = [IO.Path]::GetFullPath($oldTarget) }
            if ([string]::IsNullOrWhiteSpace($newShort)) { $newShort = [IO.Path]::GetFullPath($target) }
            $same = $oldShort.TrimEnd('\') -ieq $newShort.TrimEnd('\')
        } catch { $same = $false }
    }
    $knownOldApp = $false
    if (-not $same -and -not [string]::IsNullOrWhiteSpace($oldTarget)) {
        try {
            $full = [IO.Path]::GetFullPath($oldTarget)
            $knownOldApp = ([IO.Path]::GetFileName($full) -ieq 'rafiq_strength.exe') -and
                (($full -match '(?i)\\build\\windows\\x64\\runner\\Release\\rafiq_strength\.exe$') -or
                 ($full -match '(?i)\\Programs\\RafiqStrength\.previous-[^\\]+\\rafiq_strength\.exe$'))
        } catch { $knownOldApp = $false }
    }
    if (-not $same -and -not $knownOldApp) {
        throw "يوجد اختصار آخر بالاسم نفسه يشير إلى برنامج مختلف؛ لم يتم لمسه: $linkPath"
    }
}

    New-Item -ItemType Directory -Path $stageFolder -Force | Out-Null
    (Get-Item -LiteralPath $stageFolder).Attributes = [IO.FileAttributes]::Hidden
    $link = $wsh.CreateShortcut($stageLinkPath)
    $link.TargetPath = $target
    $link.WorkingDirectory = $installRoot
    $link.IconLocation = "$icon,0"
    $link.Description = 'رفيق القوة — جدول التدريب الشخصي'
    $link.WindowStyle = 1
    $link.Save()
    if (-not (Test-Path -LiteralPath $stageLinkPath -PathType Leaf)) {
        throw 'لم يتمكن Windows من تجهيز الاختصار الجديد؛ بقي الاختصار الحالي كما هو.'
    }

    $stagedCheck = $wsh.CreateShortcut($stageLinkPath)
    if ([IO.Path]::GetFullPath([string]$stagedCheck.TargetPath) -ine [IO.Path]::GetFullPath($target) -or
        [IO.Path]::GetFullPath([string]$stagedCheck.WorkingDirectory).TrimEnd('\') -ine [IO.Path]::GetFullPath($installRoot).TrimEnd('\') -or
        [string]$stagedCheck.IconLocation -ine ($icon + ',0')) {
        throw 'لم يجتز الاختصار المؤقت فحص EXE ومجلد العمل والأيقونة؛ بقي الاختصار الحالي كما هو.'
    }

    if (Test-Path -LiteralPath $linkPath) {
        [System.IO.File]::Replace($stageLinkPath, $linkPath, $shortcutBackupPath)
    } else {
        [System.IO.File]::Move($stageLinkPath, $linkPath)
        $shortcutCreated = $true
    }

    $committedCheck = $wsh.CreateShortcut($linkPath)
    if ([IO.Path]::GetFullPath([string]$committedCheck.TargetPath) -ine [IO.Path]::GetFullPath($target) -or
        [IO.Path]::GetFullPath([string]$committedCheck.WorkingDirectory).TrimEnd('\') -ine [IO.Path]::GetFullPath($installRoot).TrimEnd('\') -or
        [string]$committedCheck.IconLocation -ine ($icon + ',0')) {
        throw 'فشل التحقق من الاختصار بعد تثبيته؛ ستتم استعادة الاختصار السابق.'
    }
    if (Test-Path -LiteralPath $shortcutBackupPath -PathType Leaf) {
        Remove-Item -LiteralPath $shortcutBackupPath -Force
    }
    Write-Host "تم تحديث اختصار رفيق القوة وحده إلى الإصدار $($marker.version): $linkPath"
} catch {
    if (Test-Path -LiteralPath $shortcutBackupPath -PathType Leaf) {
        try {
            if (Test-Path -LiteralPath $linkPath -PathType Leaf) {
                [System.IO.File]::Replace($shortcutBackupPath, $linkPath, $null)
            } else {
                [System.IO.File]::Move($shortcutBackupPath, $linkPath)
            }
            Write-Warning 'تمت استعادة الاختصار السابق بعد فشل التحقق.'
        } catch {
            $preserveShortcutBackup = $true
            Write-Warning "تعذرت استعادة الاختصار تلقائيًا؛ سنحتفظ بالنسخة الاحتياطية والمجلد $stageFolder. $($_.Exception.Message)"
        }
    } elseif ($shortcutCreated -and (Test-Path -LiteralPath $linkPath -PathType Leaf)) {
        try { Remove-Item -LiteralPath $linkPath -Force } catch { Write-Warning "تعذر حذف الاختصار الجديد غير الصالح: $linkPath" }
    }
    Write-Host "[SHORTCUT UPDATE FAILED] $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "Log: $logPath"
    throw
} finally {
    # Delete only the unique temporary folder created by this invocation.
    if ((Test-Path -LiteralPath $stageFolder) -and -not $preserveShortcutBackup) {
        [System.IO.Directory]::Delete($stageFolder, $true)
    } elseif ($preserveShortcutBackup) {
        Write-Warning "تم الاحتفاظ بمجلد الاستعادة اليدوية: $stageFolder"
    }
    Stop-Transcript | Out-Null
}
