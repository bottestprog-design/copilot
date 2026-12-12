# Shared, project-scoped toolchain setup. Compatible with Windows PowerShell 5.1.
$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace([string]$env:LOCALAPPDATA)) { throw 'LOCALAPPDATA is not defined; cannot safely resolve per-user tool paths.' }
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

if (-not ('RafiqStrength.PathTools' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
namespace RafiqStrength {
  public static class PathTools {
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    private static extern uint GetShortPathName(string longPath, StringBuilder shortPath, uint bufferLength);
    public static string ToShortPath(string path) {
      var buffer = new StringBuilder(1024);
      uint length = GetShortPathName(path, buffer, (uint)buffer.Capacity);
      if (length == 0 || length >= buffer.Capacity) return null;
      return buffer.ToString();
    }
  }
}
'@ | Out-Null
}
function ConvertTo-RafiqSafePath {
    param([Parameter(Mandatory = $true)][string]$Path, [int]$MaxLength = 150)
    $candidate = [RafiqStrength.PathTools]::ToShortPath($Path)
    if ([string]::IsNullOrWhiteSpace($candidate)) { $candidate = $Path }
    if ([regex]::IsMatch($candidate, '[^\x00-\x7F]') -or $candidate.Length -gt $MaxLength) {
        throw "Windows could not provide a short ASCII path for: $Path. Enable 8.3 short names on the volume or move the Windows profile/project to a shorter ASCII-only location. No files were deleted."
    }
    return $candidate
}
$script:RafiqLocalRoot = ConvertTo-RafiqSafePath -Path $env:LOCALAPPDATA -MaxLength 100
$script:RafiqToolRoot = Join-Path $script:RafiqLocalRoot 'RafiqStrength\Tools'
$script:RafiqDownloads = Join-Path $script:RafiqToolRoot 'downloads'
$script:RafiqGitRoot = Join-Path $script:RafiqToolRoot 'GitPortable'
$script:RafiqPubCache = Join-Path $script:RafiqToolRoot 'pub-cache'
$script:RafiqTempRoot = Join-Path $script:RafiqLocalRoot 'RafiqStrength\Temp'
$script:RafiqLogsRoot = Join-Path $script:RafiqToolRoot 'logs'


function Get-RafiqToolPaths {
    return [pscustomobject]@{
        LocalRoot = $script:RafiqLocalRoot; ToolRoot = $script:RafiqToolRoot; Downloads = $script:RafiqDownloads;
        GitRoot = $script:RafiqGitRoot; PubCache = $script:RafiqPubCache; TempRoot = $script:RafiqTempRoot; LogsRoot = $script:RafiqLogsRoot
    }
}

function Save-RafiqDownload {
    param(
        [Parameter(Mandatory = $true)][string]$Uri,
        [Parameter(Mandatory = $true)][string]$Destination,
        [Parameter(Mandatory = $true)][string]$DisplayName
    )
    $temporary = "$Destination.download.tmp"
    if (Test-Path -LiteralPath $temporary) {
        Remove-Item -LiteralPath $temporary -Force
    }
    $downloaded = $false

    # BITS retries network interruptions and is available on supported Windows 10/11.
    $bits = Get-Command Start-BitsTransfer -ErrorAction SilentlyContinue
    if ($bits) {
        try {
            Write-Host "[$DisplayName] Downloading with Windows BITS (retry enabled)..."
            Start-BitsTransfer -Source $Uri -Destination $temporary -TransferType Download `
                -RetryInterval 30 -RetryTimeout 7200 -DisplayName "Rafiq Strength: $DisplayName" -ErrorAction Stop
            $downloaded = $true
        } catch {
            Write-Warning "BITS download did not complete: $($_.Exception.Message). Retrying with HTTPS WebClient."
            if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force }
        }
    }

    if (-not $downloaded) {
        for ($attempt = 1; $attempt -le 3; $attempt++) {
            $client = New-Object System.Net.WebClient
            $client.Headers['User-Agent'] = 'RafiqStrength-Setup/1.0'
            try {
                Write-Host "[$DisplayName] Download attempt $attempt of 3..."
                $client.DownloadFile($Uri, $temporary)
                $downloaded = $true
                break
            } catch {
                if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force }
                if ($attempt -eq 3) { throw }
                Start-Sleep -Seconds (2 * $attempt)
            } finally {
                $client.Dispose()
            }
        }
    }

    if (-not $downloaded -or -not (Test-Path -LiteralPath $temporary -PathType Leaf) -or
        (Get-Item -LiteralPath $temporary).Length -le 0) {
        throw "Download of $DisplayName produced no usable file."
    }
    Move-Item -LiteralPath $temporary -Destination $Destination -Force | Out-Null
    Write-Host "[$DisplayName] Download completed: $Destination"
}

function Add-RafiqProcessPath {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        throw "Required tool folder does not exist: $Path"
    }
    $parts = @($env:PATH -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if (-not ($parts | Where-Object { [string]::Equals($_.TrimEnd('\'), $Path.TrimEnd('\'), [StringComparison]::OrdinalIgnoreCase) })) {
        $env:PATH = $Path + ';' + $env:PATH
    }
}

function Ensure-RafiqGit {
    # Prefer the official system Git if the user already has it. No system PATH is changed.
    $systemGit = Get-Command git.exe -ErrorAction SilentlyContinue
    if ($systemGit) {
        try {
            $gitPath = ConvertTo-RafiqSafePath -Path $systemGit.Source -MaxLength 180
            $gitOutput = & $gitPath --version 2>&1
            $gitExitCode = $LASTEXITCODE
            $gitText = $gitOutput -join "`n"
            $gitMatch = [regex]::Match($gitText, 'git version (\d+\.\d+\.\d+)')
            if ($gitExitCode -eq 0 -and $gitMatch.Success -and [version]$gitMatch.Groups[1].Value -ge [version]'2.30.0') {
                Write-Host "[OK] Existing Git: $gitText"
                return $gitPath
            }
            Write-Warning 'An installed Git was found but is too old or failed validation; the verified portable MinGit will be used instead.'
        } catch {
            Write-Warning "The installed Git cannot be used safely; portable MinGit will be prepared. $($_.Exception.Message)"
        }
    }

    $gitExe = Join-Path $script:RafiqGitRoot 'cmd\git.exe'
    if (-not (Test-Path -LiteralPath $gitExe -PathType Leaf)) {
        if (Test-Path -LiteralPath $script:RafiqGitRoot) {
            $quarantine = $script:RafiqGitRoot + '.incomplete-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
            Move-Item -LiteralPath $script:RafiqGitRoot -Destination $quarantine
            Write-Warning "An incomplete project-managed MinGit folder was preserved at: $quarantine"
        }

        New-Item -ItemType Directory -Path $script:RafiqDownloads -Force | Out-Null
        $archiveName = 'MinGit-2.56.1.2-64-bit.zip'
        $archivePath = Join-Path $script:RafiqDownloads $archiveName
        $downloadUrl = 'https://github.com/git-for-windows/git/releases/download/v2.56.1.windows.2/MinGit-2.56.1.2-64-bit.zip'
        $expectedSha256 = 'e9a9cad9be796c049d2bf709aadb728d85615011675b8e0c67548bda66f30d28'

        if (Test-Path -LiteralPath $archivePath -PathType Leaf) {
            $existingHash = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($existingHash -ne $expectedSha256) {
                $quarantine = $archivePath + '.rejected-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
                Move-Item -LiteralPath $archivePath -Destination $quarantine
                Write-Warning "A corrupt MinGit archive was preserved for diagnosis at: $quarantine"
            }
        }
        if (-not (Test-Path -LiteralPath $archivePath -PathType Leaf)) {
            Write-Host '[Git] Downloading the official portable MinGit package (no system installation)...'
            Save-RafiqDownload -Uri $downloadUrl -Destination $archivePath -DisplayName 'MinGit'
            $downloadHash = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($downloadHash -ne $expectedSha256) {
                $quarantine = $archivePath + '.rejected-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
                Move-Item -LiteralPath $archivePath -Destination $quarantine
                throw "MinGit SHA-256 verification failed; rejected file preserved at $quarantine"
            }
        }

        $stageRoot = Join-Path $script:RafiqToolRoot 'GitPortable.extracting'
        if (Test-Path -LiteralPath $stageRoot) {
            throw "A previous MinGit extraction folder exists and was preserved: $stageRoot"
        }
        try {
            Expand-Archive -LiteralPath $archivePath -DestinationPath $stageRoot
            if (-not (Test-Path -LiteralPath (Join-Path $stageRoot 'cmd\git.exe') -PathType Leaf)) {
                throw 'The verified MinGit archive did not contain cmd\git.exe.'
            }
            Move-Item -LiteralPath $stageRoot -Destination $script:RafiqGitRoot | Out-Null
        } finally {
            # Only remove the staging directory created by this operation when it is still present.
            if (Test-Path -LiteralPath $stageRoot) {
                Remove-Item -LiteralPath $stageRoot -Recurse -Force
            }
        }
    }

    Add-RafiqProcessPath -Path (Join-Path $script:RafiqGitRoot 'cmd')
    $ucrtBin = Join-Path $script:RafiqGitRoot 'ucrt64\bin'
    $mingwBin = Join-Path $script:RafiqGitRoot 'mingw64\bin' # compatibility with older MinGit layouts
    $usrBin = Join-Path $script:RafiqGitRoot 'usr\bin'
    if (Test-Path -LiteralPath $ucrtBin) { Add-RafiqProcessPath -Path $ucrtBin }
    if (Test-Path -LiteralPath $mingwBin) { Add-RafiqProcessPath -Path $mingwBin }
    if (Test-Path -LiteralPath $usrBin) { Add-RafiqProcessPath -Path $usrBin }

    $portableGit = Join-Path $script:RafiqGitRoot 'cmd\git.exe'
    & $portableGit --version | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'The local MinGit executable failed its version check.' }
    return $portableGit
}

function Find-RafiqFlutter {
    $candidateRoots = @(
        (Join-Path $env:USERPROFILE 'Downloads\RafiqStrength\downloads\flutter_windows_3.50.3-stable'),
        (Join-Path $PSScriptRoot '..\downloads\flutter_windows_3.50.3-stable'),
        (Join-Path $script:RafiqDownloads 'flutter_windows_3.50.3-stable'),
        (Join-Path $env:USERPROFILE 'Downloads\RafiqStrength\downloads'),
        (Join-Path $script:RafiqDownloads 'flutter'),
        (Join-Path $script:RafiqToolRoot 'flutter')
    )
    foreach ($candidateRoot in $candidateRoots) {
        if ([string]::IsNullOrWhiteSpace([string]$candidateRoot)) { continue }
        $candidateExecutables = @(
            (Join-Path $candidateRoot 'bin\flutter.bat'),
            (Join-Path $candidateRoot 'flutter\bin\flutter.bat')
        )
        foreach ($candidateExe in $candidateExecutables) {
            if (Test-Path -LiteralPath $candidateExe -PathType Leaf) {
                try {
                    return (ConvertTo-RafiqSafePath -Path $candidateExe -MaxLength 180)
                } catch {
                    Write-Warning "Skipping this Flutter SDK path because Windows could not provide a short ASCII alias; it is preserved and a managed SDK may be downloaded: $candidateExe"
                }
            }
        }
    }

    $pathFlutter = Get-Command flutter.bat -ErrorAction SilentlyContinue
    if ($pathFlutter) {
        try { return (ConvertTo-RafiqSafePath -Path $pathFlutter.Source -MaxLength 180) }
        catch { Write-Warning 'The Flutter found on PATH has no safe short ASCII path; the SDK will be installed in the managed tools folder.' }
    }
    $pathFlutter = Get-Command flutter -ErrorAction SilentlyContinue
    if ($pathFlutter -and $pathFlutter.Source -match '\.bat$') {
        try { return (ConvertTo-RafiqSafePath -Path $pathFlutter.Source -MaxLength 180) }
        catch { Write-Warning 'The Flutter found on PATH has no safe short ASCII path; the SDK will be installed in the managed tools folder.' }
    }
    return $null
}

function Test-RafiqFlutterSdk {
    param([Parameter(Mandatory = $true)][string]$FlutterExe)
    try {
        $versionOutput = & $FlutterExe --version 2>&1
        $exitCode = $LASTEXITCODE
        if ($exitCode -ne 0) {
            Write-Warning "Flutter executable failed --version (exit $exitCode): $FlutterExe"
            return $false
        }
        $versionText = $versionOutput -join "`n"
        $flutterMatch = [regex]::Match($versionText, 'Flutter\s+(\d+\.\d+\.\d+)')
        $dartMatch = [regex]::Match($versionText, 'Dart\s+(\d+\.\d+\.\d+)')
        if (-not $flutterMatch.Success -or -not $dartMatch.Success -or $versionText -notmatch '(?i)channel\s+stable') {
            Write-Warning "Flutter SDK is not a readable Stable installation: $FlutterExe"
            return $false
        }
        if ([version]$flutterMatch.Groups[1].Value -lt [version]'3.50.3' -or
            [version]$dartMatch.Groups[1].Value -lt [version]'3.14.3') {
            Write-Warning "Flutter/Dart is older than the supported pair (Flutter 3.50.3 / Dart 3.14.3): $FlutterExe"
            return $false
        }
        Write-Host "[OK] Verified Flutter $($flutterMatch.Groups[1].Value), Dart $($dartMatch.Groups[1].Value), Stable channel."
        return $true
    } catch {
        Write-Warning "Could not execute Flutter SDK candidate $FlutterExe : $($_.Exception.Message)"
        return $false
    }
}


function Expand-RafiqFlutterArchive {
    <#
      Extract Flutter archives through Win32 extended-length path APIs.
      This supports deep paths beyond MAX_PATH while retaining strict ZIP path
      validation. Optional directory records (including .agents) are not required.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$ArchivePath,
        [Parameter(Mandatory = $true)][string]$DestinationPath
    )

    if (-not (Test-Path -LiteralPath $ArchivePath -PathType Leaf)) {
        throw "Flutter ZIP archive was not found: $ArchivePath"
    }

    try {
        Add-Type -AssemblyName System.IO.Compression -ErrorAction Stop
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop

        if (-not ('RafiqStrength.LongPathZipNative' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace RafiqStrength {
    public static class LongPathZipNative {
        private const uint GenericWrite = 0x40000000;
        private const uint CreateNew = 1;
        private const uint FileAttributeNormal = 0x00000080;
        private const uint DirectoryAttribute = 0x00000010;
        private const uint InvalidFileAttributes = 0xFFFFFFFF;

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true, EntryPoint = "CreateDirectoryW")]
        private static extern bool CreateDirectoryNative(string path, IntPtr securityAttributes);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true, EntryPoint = "GetFileAttributesW")]
        private static extern uint GetFileAttributesNative(string path);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true, EntryPoint = "CreateFileW")]
        private static extern SafeFileHandle CreateFileNative(
            string fileName, uint desiredAccess, uint shareMode, IntPtr securityAttributes,
            uint creationDisposition, uint flagsAndAttributes, IntPtr templateFile);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true, EntryPoint = "DeleteFileW")]
        private static extern bool DeleteFileNative(string fileName);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true, EntryPoint = "RemoveDirectoryW")]
        private static extern bool RemoveDirectoryNative(string path);

        public static void EnsureDirectory(string path) {
            if (CreateDirectoryNative(path, IntPtr.Zero)) return;
            int error = Marshal.GetLastWin32Error();
            if (error == 183) {
                uint attributes = GetFileAttributesNative(path);
                if (attributes != InvalidFileAttributes && (attributes & DirectoryAttribute) != 0) return;
            }
            throw new Win32Exception(error, "CreateDirectoryW failed for: " + path);
        }

        public static FileStream CreateNewFileStream(string path) {
            SafeFileHandle handle = CreateFileNative(
                path, GenericWrite, 0, IntPtr.Zero, CreateNew, FileAttributeNormal, IntPtr.Zero);
            if (handle == null || handle.IsInvalid) {
                int error = Marshal.GetLastWin32Error();
                if (handle != null) handle.Dispose();
                throw new Win32Exception(error, "CreateFileW failed for: " + path);
            }
            try {
                return new FileStream(handle, FileAccess.Write, 1024 * 1024, false);
            } catch {
                handle.Dispose();
                throw;
            }
        }

        public static bool FileExists(string path) {
            uint attributes = GetFileAttributesNative(path);
            return attributes != InvalidFileAttributes && (attributes & DirectoryAttribute) == 0;
        }

        public static void DeleteFileIfExists(string path) {
            if (DeleteFileNative(path)) return;
            int error = Marshal.GetLastWin32Error();
            if (error == 2 || error == 3) return;
            throw new Win32Exception(error, "DeleteFileW failed for: " + path);
        }

        public static void RemoveDirectoryIfEmpty(string path) {
            if (RemoveDirectoryNative(path)) return;
            int error = Marshal.GetLastWin32Error();
            if (error == 2 || error == 3 || error == 145) return;
            throw new Win32Exception(error, "RemoveDirectoryW failed for: " + path);
        }
    }
}
'@ -ErrorAction Stop | Out-Null
        }
    } catch {
        throw "Windows long-path ZIP support could not be initialized: $($_.Exception.Message)"
    }

    $rootPath = [System.IO.Path]::GetFullPath($DestinationPath).TrimEnd([char[]]@('\', '/'))
    if ([string]::IsNullOrWhiteSpace($rootPath)) {
        throw 'Flutter extraction destination resolved to an empty path.'
    }

    if ($rootPath.StartsWith('\\')) {
        $longRootPath = '\\?\UNC\' + $rootPath.Substring(2)
    } else {
        $longRootPath = '\\?\' + $rootPath
    }

    [RafiqStrength.LongPathZipNative]::EnsureDirectory($longRootPath)
    $archive = $null
    $extractedFiles = 0
    $invalidNameChars = [System.IO.Path]::GetInvalidFileNameChars()

    try {
        $archive = [System.IO.Compression.ZipFile]::OpenRead($ArchivePath)
        foreach ($entry in $archive.Entries) {
            $entryName = [string]$entry.FullName
            if ([string]::IsNullOrWhiteSpace($entryName)) { continue }

            $isDirectory = $entryName.EndsWith('/') -or $entryName.EndsWith('\')
            $relativePath = $entryName.Replace('/', '\').TrimEnd([char]'\')
            if ([string]::IsNullOrWhiteSpace($relativePath)) { continue }

            if ($relativePath.StartsWith('\') -or $relativePath.Contains(':')) {
                throw "Unsafe absolute or drive-qualified path in Flutter ZIP entry: $entryName"
            }

            $segments = @($relativePath.Split([char]'\'))
            foreach ($segment in $segments) {
                if ([string]::IsNullOrEmpty($segment) -or $segment -eq '.' -or $segment -eq '..') {
                    throw "Unsafe path component in Flutter ZIP entry: $entryName"
                }
                if ($segment.IndexOfAny($invalidNameChars) -ge 0) {
                    throw "Invalid Windows filename component in Flutter ZIP entry: $entryName"
                }
            }

            $targetPath = $longRootPath + '\' + ($segments -join '\')
            if ($targetPath.Length -gt 32760) {
                throw "Flutter ZIP entry exceeds the Windows extended-path limit: $entryName"
            }

            $currentPath = $longRootPath
            if ($isDirectory) {
                foreach ($segment in $segments) {
                    $currentPath += '\' + $segment
                    [RafiqStrength.LongPathZipNative]::EnsureDirectory($currentPath)
                }
                continue
            }

            for ($index = 0; $index -lt ($segments.Count - 1); $index++) {
                $currentPath += '\' + $segments[$index]
                [RafiqStrength.LongPathZipNative]::EnsureDirectory($currentPath)
            }

            $inputStream = $null
            $outputStream = $null
            try {
                $inputStream = $entry.Open()
                $outputStream = [RafiqStrength.LongPathZipNative]::CreateNewFileStream($targetPath)
                $inputStream.CopyTo($outputStream, 1048576)
                $extractedFiles++
            } catch {
                throw "Could not extract Flutter ZIP entry '$entryName': $($_.Exception.Message)"
            } finally {
                if ($outputStream) { $outputStream.Dispose() }
                if ($inputStream) { $inputStream.Dispose() }
            }
        }
    } catch {
        throw "Flutter ZIP extraction failed: $($_.Exception.Message)"
    } finally {
        if ($archive) { $archive.Dispose() }
    }

    Write-Host "[Flutter ZIP] Extracted $extractedFiles files using extended-length paths. Optional directories are not required unless present in the archive."
    return $extractedFiles
}

function Install-RafiqFlutterStable {
    New-Item -ItemType Directory -Path $script:RafiqDownloads -Force | Out-Null
    $metadataUrl = 'https://storage.googleapis.com/flutter_infra_release/releases/releases_windows.json'
    Write-Host '[Flutter] Reading official Flutter Stable release metadata with retry-capable Windows download...'
    $metadataPath = Join-Path $script:RafiqDownloads 'releases_windows.json'
    Save-RafiqDownload -Uri $metadataUrl -Destination $metadataPath -DisplayName 'Flutter release metadata'
    $metadata = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json
    $stableHash = [string]$metadata.current_release.stable
    $release = $metadata.releases | Where-Object {
        $_.hash -eq $stableHash -and $_.channel -eq 'stable' -and $_.archive -match 'windows/flutter_windows_.*-stable\.zip$'
    } | Select-Object -First 1
    if (-not $release -or [string]::IsNullOrWhiteSpace([string]$release.sha256)) {
        throw 'Official Flutter metadata did not provide a verifiable Windows Stable archive.'
    }
    if ([version]$release.version -lt [version]'3.50.3') {
        throw "Official Flutter Stable $($release.version) is older than the project's tested minimum 3.50.3."
    }

    $archiveName = Split-Path -Leaf ([string]$release.archive)
    $archivePath = Join-Path $script:RafiqDownloads $archiveName
    $archiveUrl = 'https://storage.googleapis.com/flutter_infra_release/releases/' + [string]$release.archive
    $expectedSha = ([string]$release.sha256).ToLowerInvariant()

    if (Test-Path -LiteralPath $archivePath -PathType Leaf) {
        $existingHash = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($existingHash -ne $expectedSha) {
            $quarantine = $archivePath + '.rejected-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
            Move-Item -LiteralPath $archivePath -Destination $quarantine
            Write-Warning "A corrupt Flutter archive was preserved for diagnosis at: $quarantine"
        }
    }
    if (-not (Test-Path -LiteralPath $archivePath -PathType Leaf)) {
        Write-Host (('[Flutter] Downloading Stable {0}...' -f $release.version))
        Save-RafiqDownload -Uri $archiveUrl -Destination $archivePath -DisplayName "Flutter Stable $($release.version)"
        $downloadHash = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($downloadHash -ne $expectedSha) {
            $quarantine = $archivePath + '.rejected-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
            Move-Item -LiteralPath $archivePath -Destination $quarantine
            throw "Flutter archive SHA-256 verification failed; rejected file preserved at $quarantine"
        }
    }

    $flutterRoot = Join-Path $script:RafiqToolRoot 'flutter'
    if (Test-Path -LiteralPath $flutterRoot) {
        $quarantine = $flutterRoot + '.invalid-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
        Move-Item -LiteralPath $flutterRoot -Destination $quarantine
        Write-Warning "An invalid project-managed Flutter folder was preserved at: $quarantine"
    }
    $stageRoot = Join-Path $script:RafiqToolRoot 'flutter.extracting'
    if (Test-Path -LiteralPath $stageRoot) {
        throw "A previous Flutter extraction folder exists and was preserved: $stageRoot"
    }
    try {
        Expand-RafiqFlutterArchive -ArchivePath $archivePath -DestinationPath $stageRoot | Out-Null
        $stagedFlutter = Join-Path $stageRoot 'flutter'
        if (-not (Test-Path -LiteralPath (Join-Path $stagedFlutter 'bin\flutter.bat') -PathType Leaf)) {
            throw 'The Flutter archive did not contain the expected bin\flutter.bat file.'
        }
        Move-Item -LiteralPath $stagedFlutter -Destination $flutterRoot | Out-Null
    } finally {
        if (Test-Path -LiteralPath $stageRoot) {
            Remove-Item -LiteralPath $stageRoot -Recurse -Force
        }
    }
    return (Join-Path $flutterRoot 'bin\flutter.bat')
}

function Initialize-RafiqToolchain {
    param([switch]$DownloadFlutterIfMissing)
    if ([string]::IsNullOrWhiteSpace([string]$env:LOCALAPPDATA)) {
        throw 'Windows did not provide LOCALAPPDATA; the tools folder cannot be resolved safely.'
    }
    foreach ($managedFolder in @($script:RafiqToolRoot, $script:RafiqDownloads, $script:RafiqPubCache, $script:RafiqTempRoot, $script:RafiqLogsRoot)) {
        New-Item -ItemType Directory -Path $managedFolder -Force | Out-Null
        if ($managedFolder.Length -gt 150 -or [regex]::IsMatch($managedFolder, '[^\x00-\x7F]')) {
            throw "Managed tool/cache path must be short and ASCII. Move the Windows user profile to an ASCII path or contact support: $managedFolder"
        }
    }
    $env:PUB_CACHE = $script:RafiqPubCache
    # Temporary installer/package files stay inside the user's short ASCII LOCALAPPDATA area.
    # These environment changes exist only in this PowerShell process and its children.
    $env:TEMP = $script:RafiqTempRoot
    $env:TMP = $script:RafiqTempRoot

    # Git must be ready before Flutter starts: Flutter itself invokes Git on Windows.
    $gitExe = Ensure-RafiqGit
    $flutterExe = Find-RafiqFlutter
    if ($flutterExe -and -not (Test-RafiqFlutterSdk -FlutterExe $flutterExe)) {
        Write-Warning 'The discovered Flutter SDK is invalid or too old. It will be preserved; Setup will prepare a supported Stable SDK in the project-managed tools folder.'
        $flutterExe = $null
    }
    if (-not $flutterExe -and $DownloadFlutterIfMissing) {
        $flutterExe = Install-RafiqFlutterStable
        if (-not (Test-RafiqFlutterSdk -FlutterExe $flutterExe)) {
            throw 'The newly downloaded Flutter SDK did not pass the Stable/version check.'
        }
    }
    if (-not $flutterExe) {
        throw 'Flutter SDK was not found. Keep it at Downloads\RafiqStrength\downloads\flutter_windows_3.50.3-stable or run TOOL-FLUTTER.bat.'
    }
    $flutterBin = Split-Path -Parent $flutterExe
    Add-RafiqProcessPath -Path $flutterBin

    Write-Host "[OK] Git: $gitExe"
    Write-Host "[OK] Flutter: $flutterExe"
    Write-Host "[OK] PUB_CACHE: $env:PUB_CACHE"
    Write-Host "[OK] Logs: $script:RafiqLogsRoot"
    return [pscustomobject]@{ GitExe = $gitExe; FlutterExe = $flutterExe; FlutterBin = $flutterBin; PubCache = $env:PUB_CACHE; ToolRoot = $script:RafiqToolRoot; TempRoot = $script:RafiqTempRoot; LogsRoot = $script:RafiqLogsRoot }
}
