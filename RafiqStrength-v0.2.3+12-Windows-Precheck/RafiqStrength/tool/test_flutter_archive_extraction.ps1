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

$testRoot = Join-Path $env:LOCALAPPDATA ('RafiqStrength\Temp\flutter-zip-regression-' + [Guid]::NewGuid().ToString('N'))
$archivePath = Join-Path $testRoot 'fixture.zip'
$extractPath = Join-Path $testRoot 'extract'
$archive = $null

try {
    New-Item -ItemType Directory -Path $testRoot -Force | Out-Null
    Add-Type -AssemblyName System.IO.Compression -ErrorAction Stop
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop

    # The fixture intentionally contains nested file paths but NO flutter/.agents
    # directory entry. The extractor must create file parents and ignore that absence.
    $archive = [System.IO.Compression.ZipFile]::Open(
        $archivePath,
        [System.IO.Compression.ZipArchiveMode]::Create
    )

    $fixtureEntries = @(
        @{ Name = 'flutter/bin/flutter.bat'; Content = '@echo off' },
        @{ Name = 'flutter/packages/flutter_tools/README.txt'; Content = 'nested file extraction fixture' }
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

    Expand-RafiqFlutterArchive -ArchivePath $archivePath -DestinationPath $extractPath | Out-Null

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
        throw 'Regression fixture unexpectedly contains .agents; the test must keep this optional directory absent.'
    }

    Write-Host '[PASS] Flutter ZIP extraction tolerates a missing optional .agents directory.'
    Write-Host '[PASS] Nested parent directories are created when required by file entries.'
    exit 0
} catch {
    Write-Error "[FAIL] Flutter ZIP extraction regression test: $($_.Exception.Message)"
    exit 1
} finally {
    if ($archive) { $archive.Dispose() }
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
