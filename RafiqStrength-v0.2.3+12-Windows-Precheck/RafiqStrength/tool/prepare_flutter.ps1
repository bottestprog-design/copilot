$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'toolchain.ps1')

$toolPaths = Get-RafiqToolPaths
New-Item -ItemType Directory -Path $toolPaths.LogsRoot -Force | Out-Null
$transcriptPath = Join-Path $toolPaths.LogsRoot ('toolchain-prepare-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.log')
Start-Transcript -Path $transcriptPath -Append -Force | Out-Null
try {
Write-Host '============================================================'
Write-Host 'RAFIQ STRENGTH - PREPARE LOCAL FLUTTER + GIT'
Write-Host 'Git is kept portable inside the project tools folder.'
Write-Host 'No system PATH, registry, or existing app settings are changed.'
Write-Host '============================================================'

$tools = Initialize-RafiqToolchain -DownloadFlutterIfMissing
Write-Host '[1/2] Checking Flutter...'
& $tools.FlutterExe --version
if ($LASTEXITCODE -ne 0) { throw 'Flutter failed to start. The existing SDK was not changed.' }
Write-Host '[2/2] Checking Git...'
& $tools.GitExe --version
if ($LASTEXITCODE -ne 0) { throw 'Git failed its local verification check.' }
Write-Host ''
Write-Host '[OK] Flutter and Git are ready for this project.'
Write-Host "All project-managed tools and caches are under: $($tools.ToolRoot)"
Write-Host "Temporary files for this setup process are under: $($tools.TempRoot)"
Write-Host 'Visual Studio C++ Build Tools are a separate Windows prerequisite.'

} catch {
    Write-Host "[TOOLCHAIN PREP FAILED] $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "Log: $transcriptPath"
    throw
} finally {
    Stop-Transcript | Out-Null
}
