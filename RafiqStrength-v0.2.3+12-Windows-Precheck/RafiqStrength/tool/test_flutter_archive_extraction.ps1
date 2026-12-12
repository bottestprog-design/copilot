#requires -Version 5.1
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace([string]$env:LOCALAPPDATA)) {
    throw 'LOCALAPPDATA is not defined; cannot run the Flutter ZIP extraction regression test.'
}

. (Join-Path $PSScriptRoot 'toolchain.ps1')

$toolchainSourcePath = Join-Path $PSScriptRoot 'toolchain.ps1'
$toolchainSource = Get-Content -LiteralPath $toolchainSourcePath -Raw
$flutterInstallerBlock = [regex]::Match(
    $toolchainSource,
    '(?s)function Install-RafiqFlutterStable\s*\{.*?(?=\r?\nfunction Initialize-RafiqToolchain)'
)
if (-not $flutterInstallerBlock.Success -or
    -not $flutterInstallerBlock.Value.Contains('Expand-RafiqFlutterArchive') -or
    $flutterInstallerBlock.Value.Contains('Expand-Archive -LiteralPath $archivePath')) {
    throw 'Regression test failed: the Flutter installer must use Expand-RafiqFlutterArchive, not Expand-Archive.'
}

$gitInstallerBlock = [regex]::Match(
    $toolchainSource,
    '(?s)function Ensure-RafiqGit\s*\{.*?(?=\r?\nfunction Find-RafiqFlutter)'
)
if (-not $gitInstallerBlock.Success -or
    -not $gitInstallerBlock.Value.Contains('Expand-Archive -LiteralPath $archivePath')) {
    throw 'Regression test failed: MinGit extraction must remain unchanged by this Flutter-only fix.'
}

if (-not $toolchainSource.Contains('CreateFileW') -or
    -not $toolchainSource.Contains('\\\\?\UNC\')) {
    throw 'Regression test failed: Flutter extractor must use Win32 extended-length path support.'
}

$testRoot = Join-Path $env:LOCALAPPDATA ('RafiqStrength\Temp\flutter-zip-regression-' + [Guid]::NewGuid().ToString('N'))
$archivePath = Join-Path $testRoot 'fixture.zip'
$extractPath = Join-Path $testRoot 'extract'
$traversalArchivePath = Join-Path $testRoot 'traversal.zip'
$traversalExtractPath = Join-Path $testRoot 'traversal-extract'
$archive = $null
$traversalArchive = $null
$longNativeFile = $null
$longNativeDirectories = @()

try {
    New-Item -ItemType Directory -Path $testRoot -Force | Out-Null
    Add-Type -AssemblyName System.IO.Compression -ErrorAction Stop
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop

    # The fixture deliberately has no flutter/.agents entry.
    # It includes a deeply nested file whose absolute destination path exceeds MAX_PATH.
    $longDirectorySegments = @(
        'flutter', 'packages', 'flutter_tools', 'test', 'goldens',
        'golden_platform_view_clippath_with_transform_multiple_clips_impeller',
        'iPhone SE (3rd generation)',
        'golden_platform_view_clippath_with_transform_multiple_clips_impeller',
        'iPhone SE (3rd generation)',
        'golden_platform_view_clippath_with_transform_multiple_clips_impeller',
        'iPhone SE (3rd generation)',
        'golden_platform_view_clippath_with_transform_multiple_clips_impeller',
        'iPhone SE (3rd generation)'
    )
    $longFileName = 'golden_platform_view_clippath_with_transform_multiple_clips_impeller_iPhone SE (3rd generation)_26.2_simulator.png'
    $longEntryName = ($longDirectorySegments -join '/') + '/' + $longFileName

    $archive = [System.IO.Compression.ZipFile]::Open(
        $archivePath,
        [System.IO.Compression.ZipArchiveMode]::Create
    )

    $fixtureEntries = @(
        @{ Name = 'flutter/bin/flutter.bat'; Content = '@echo off' },
        @{ Name = 'flutter/packages/flutter_tools/README.txt'; Content = 'nested file extraction fixture' },
        @{ Name = $longEntryName; Content = 'long path extraction fixture' }
    )

    foreach ($fixture in $fixtureEntries) {
        $entry = $archive.CreateEntry($fixture.Name)
        $stream = $entry.Open()
        try {
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($fixture.Content)
            $stream.Write($bytes, 0, $bytes.Length)
        } finally {
            $stream.Dispose()
        }
    }
    $archive.Dispose()
    $archive = $null

    $longRoot = [System.IO.Path]::GetFullPath($extractPath).TrimEnd([char[]]@('\', '/'))
    $longRoot = '\\?\' + $longRoot
    $longNativeFile = $longRoot + '\' + $longEntryName.Replace('/', '\')
    if ($longNativeFile.Length -le 260) {
        throw 'Regression fixture error: long destination path does not exceed the traditional MAX_PATH limit.'
    }
    $currentLongDirectory = $longRoot
    foreach ($segment in $longDirectorySegments) {
        $currentLongDirectory += '\' + $segment
        $longNativeDirectories += $currentLongDirectory
    }

    $extractedCount = Expand-RafiqFlutterArchive -ArchivePath $archivePath -DestinationPath $extractPath
    if ($extractedCount -lt 3) {
        throw "Regression test failed: expected at least 3 extracted files, got $extractedCount."
    }

    $flutterBat = Join-Path $extractPath 'flutter\bin\flutter.bat'
    $nestedReadme = Join-Path $extractPath 'flutter\packages\flutter_tools\README.txt'
    $optionalAgents = Join-Path $extractPath 'flutter\.agents'

    if (-not (Test-Path -LiteralPath $flutterBat -PathType Leaf)) {
        throw 'Regression test failed: flutter\bin\flutter.bat was not extracted.'
    }
    if (-not (Test-Path -LiteralPath $nestedReadme -PathType Leaf)) {
        throw 'Regression test failed: nested Flutter file was not extracted.'
    }
    if (Test-Path -LiteralPath $optionalAgents) {
        throw 'Regression fixture unexpectedly contains .agents; this directory must remain optional.'
    }
    if (-not [RafiqStrength.LongPathZipNative]::FileExists($longNativeFile)) {
        throw 'Regression test failed: the file with an absolute path greater than MAX_PATH was not created.'
    }

    Write-Host '[PASS] Flutter ZIP extraction tolerates a missing optional .agents directory.'
    Write-Host '[PASS] Nested parent directories are created when required by file entries.'
    Write-Host "[PASS] Deep Flutter ZIP entry extracted through extended-length path APIs ($($longNativeFile.Length) characters)."

    # Preserve ZIP-slip protection while testing the same production extractor.
    $traversalArchive = [System.IO.Compression.ZipFile]::Open(
        $traversalArchivePath,
        [System.IO.Compression.ZipArchiveMode]::Create
    )
    $traversalEntry = $traversalArchive.CreateEntry('flutter/../../escaped.txt')
    $traversalStream = $traversalEntry.Open()
    try {
        $traversalBytes = [System.Text.Encoding]::UTF8.GetBytes('must not escape extraction root')
        $traversalStream.Write($traversalBytes, 0, $traversalBytes.Length)
    } finally {
        $traversalStream.Dispose()
        $traversalArchive.Dispose()
        $traversalArchive = $null
    }

    $traversalRejected = $false
    try {
        Expand-RafiqFlutterArchive -ArchivePath $traversalArchivePath -DestinationPath $traversalExtractPath | Out-Null
    } catch {
        if ($_.Exception.Message -match 'Unsafe path component') {
            $traversalRejected = $true
        } else {
            throw
        }
    }
    if (-not $traversalRejected) {
        throw 'Regression test failed: ZIP path traversal entry was not rejected.'
    }
    if (Test-Path -LiteralPath (Join-Path $testRoot 'escaped.txt')) {
        throw 'Regression test failed: ZIP path traversal created a file outside the extraction root.'
    }

    Write-Host '[PASS] ZIP path traversal remains blocked.'
    exit 0
} catch {
    Write-Error "[FAIL] Flutter ZIP extraction regression test: $($_.Exception.Message)"
    exit 1
} finally {
    if ($archive) { $archive.Dispose() }
    if ($traversalArchive) { $traversalArchive.Dispose() }

    if ($longNativeFile -and ('RafiqStrength.LongPathZipNative' -as [type])) {
        try { [RafiqStrength.LongPathZipNative]::DeleteFileIfExists($longNativeFile) } catch { }
    }
    if ('RafiqStrength.LongPathZipNative' -as [type]) {
        for ($index = $longNativeDirectories.Count - 1; $index -ge 0; $index--) {
            try { [RafiqStrength.LongPathZipNative]::RemoveDirectoryIfEmpty($longNativeDirectories[$index]) } catch { }
        }
    }

    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
