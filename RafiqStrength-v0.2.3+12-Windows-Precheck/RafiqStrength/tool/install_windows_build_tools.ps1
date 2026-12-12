[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

. (Join-Path $PSScriptRoot 'toolchain.ps1')
$toolPaths = Get-RafiqToolPaths
New-Item -ItemType Directory -Path $toolPaths.Downloads -Force | Out-Null
New-Item -ItemType Directory -Path $toolPaths.TempRoot -Force | Out-Null
New-Item -ItemType Directory -Path $toolPaths.LogsRoot -Force | Out-Null
$env:TEMP = $toolPaths.TempRoot
$env:TMP = $toolPaths.TempRoot
$installerPath = Join-Path $toolPaths.Downloads 'vs_BuildTools.exe'
$installerUrl = 'https://aka.ms/vs/stable/vs_buildtools.exe'
$transcriptPath = Join-Path $toolPaths.LogsRoot ('visual-studio-setup-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '.log')
$ownsTranscript = [string]::IsNullOrWhiteSpace([string]$env:RAFIQ_PARENT_TRANSCRIPT)
if ($ownsTranscript) {
    Start-Transcript -Path $transcriptPath -Append -Force | Out-Null
} else {
    Write-Host "[LOG] Using the parent build transcript: $env:RAFIQ_PARENT_TRANSCRIPT"
}
try {

Write-Host 'Microsoft Visual Studio Build Tools are required for the Windows C++ runner.'
Write-Host 'The official Microsoft bootstrapper will install Desktop development with C++.'
Write-Host 'Windows may ask for administrator approval (UAC); this is required for machine-level compiler/SDK installation.'

$validInstaller = $false
if (Test-Path -LiteralPath $installerPath -PathType Leaf) {
    $signature = Get-AuthenticodeSignature -LiteralPath $installerPath
    $validInstaller = ($signature.Status -eq 'Valid' -and [string]$signature.SignerCertificate.Subject -match '(?i)O=Microsoft Corporation')
    if (-not $validInstaller) {
        $quarantine = $installerPath + '.rejected-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
        Move-Item -LiteralPath $installerPath -Destination $quarantine
        Write-Warning "An invalid Microsoft bootstrapper was preserved at: $quarantine"
    }
}
if (-not $validInstaller) {
    Save-RafiqDownload -Uri $installerUrl -Destination $installerPath -DisplayName 'Microsoft Visual Studio Build Tools'
    $signature = Get-AuthenticodeSignature -LiteralPath $installerPath
    $validInstaller = ($signature.Status -eq 'Valid' -and [string]$signature.SignerCertificate.Subject -match '(?i)O=Microsoft Corporation')
    if (-not $validInstaller) {
        $quarantine = $installerPath + '.rejected-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
        Move-Item -LiteralPath $installerPath -Destination $quarantine
        throw "The downloaded Microsoft bootstrapper failed Authenticode publisher verification; rejected file preserved at: $quarantine"
    }
}

# The C++ workload includes the MSBuild core and VC runtime. Required/recommended
# components needed by Flutter are listed explicitly so they are not silently omitted.
$arguments = @(
    '--add Microsoft.VisualStudio.Workload.VCTools',
    '--add Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
    '--add Microsoft.VisualStudio.Component.VC.CMake.Project',
    '--add Microsoft.VisualStudio.Component.VC.Redist.14.Latest',
    '--add Microsoft.VisualStudio.Component.Windows11SDK.26100',
    '--includeRecommended',
    '--quiet',
    '--wait',
    '--norestart'
)
$argumentLine = $arguments -join ' '
$process = Start-Process -FilePath $installerPath -ArgumentList $argumentLine -Wait -PassThru
if ($process.ExitCode -eq 3010 -or $process.ExitCode -eq 1641) {
    throw 'Microsoft Build Tools installed successfully but requested a Windows restart. Restart once, then run SETUP-AND-BUILD.bat again; the completed toolchain will be detected.'
}
if ($process.ExitCode -ne 0) {
    throw "Visual Studio Installer returned exit code $($process.ExitCode). Open Visual Studio Installer and review its status."
}
Write-Host 'Microsoft Build Tools installer finished. The build pipeline will verify MSVC, CMake, MSBuild, SDK headers and x64 libraries.'
} catch {
    Write-Host "[VISUAL STUDIO SETUP FAILED] $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "Log: $transcriptPath"
    throw
} finally {
    if ($ownsTranscript) { Stop-Transcript | Out-Null }
}
