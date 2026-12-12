[CmdletBinding()]
param([switch]$IconOnly)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'toolchain.ps1')
$toolPaths = Get-RafiqToolPaths
New-Item -ItemType Directory -Path $toolPaths.Downloads -Force | Out-Null
$projectRoot = Split-Path -Parent $PSScriptRoot
$destinationRoot = Join-Path $projectRoot 'assets\reference\app-v03'
$encodedBase = 'https://raw.githubusercontent.com/bottestprog-design/import/main/%D8%B1%D9%81%D9%8A%D9%82_%D8%A7%D9%84%D9%82%D9%88%D8%A9_GDD_%D9%85%D8%AF%D9%82%D9%82_%D9%88%D9%85%D8%AD%D8%AF%D8%AB_v0.7/RafiqStrength_GDD_v0.7/assets/app-v03'

# Git blob SHA-1 values copied from the v0.7 repository tree.
# They are not plain-file SHA-1 values: Git hashes "blob <length>\0" + bytes.
$assets = @(
    @{ Name = 'wall_pushup.png';       Size = 280340; Sha = '1fb5b5ab03b1f15cc58cf26dc82f1a1e673c9a8b' },
    @{ Name = 'floor_pushup.png';      Size = 285523; Sha = '9ac0d83d54471dd82920d38a9f3b0cfa49e4f60b' },
    @{ Name = 'knee_pushup.png';       Size = 291250; Sha = '23786a20ab62e015bd95d33e3f269355cefc1f76' },
    @{ Name = 'bodyweight_squat.png';  Size = 256967; Sha = 'd76fa7f6471ac7e52d3f3a9600de262ef60288fa' },
    @{ Name = 'glute_bridge.png';      Size = 287290; Sha = 'da72878dbdf224dc93e69e5fe7b1eb16c3e7ea40' },
    @{ Name = 'dead_bug.png';          Size = 283270; Sha = 'a6ccef412925f0a7ff307db85150b7144ef113ae' },
    @{ Name = 'rafiq.ico';             Size = 9558;   Sha = '5cb8ce26841af65f774ed8c68ba248c96952710e' }
)

if ($IconOnly) {
    $assets = @($assets | Where-Object { $_.Name -eq 'rafiq.ico' })
}

function Get-GitBlobSha1([string]$Path) {
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $header = [System.Text.Encoding]::ASCII.GetBytes(('blob {0}' -f $bytes.Length) + [char]0)
    $payload = New-Object byte[] ($header.Length + $bytes.Length)
    [Array]::Copy($header, 0, $payload, 0, $header.Length)
    [Array]::Copy($bytes, 0, $payload, $header.Length, $bytes.Length)
    $sha = [System.Security.Cryptography.SHA1]::Create()
    try {
        return ([BitConverter]::ToString($sha.ComputeHash($payload))).Replace('-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

New-Item -ItemType Directory -Path $destinationRoot -Force | Out-Null
$downloaded = 0
$preserved = 0
try {
    foreach ($asset in $assets) {
        $target = Join-Path $destinationRoot $asset.Name
        if (Test-Path -LiteralPath $target -PathType Leaf) {
            $existingSha = Get-GitBlobSha1 -Path $target
            if ($existingSha -eq $asset.Sha) {
                Write-Host "[OK] Existing verified asset preserved: $($asset.Name)"
                $preserved++
                continue
            }
            throw "A file already exists but does not match the original hash. It was not changed: $target"
        }

        $temp = Join-Path $destinationRoot ($asset.Name + '.restore.tmp')
        $url = "$encodedBase/$($asset.Name)"
        try {
            Save-RafiqDownload -Uri $url -Destination $temp -DisplayName "Original GDD asset $($asset.Name)"
            $actualSize = (Get-Item -LiteralPath $temp).Length
            if ($actualSize -ne [long]$asset.Size) {
                throw "File size mismatch for $($asset.Name): expected $($asset.Size), got $actualSize."
            }
            $actualSha = Get-GitBlobSha1 -Path $temp
            if ($actualSha -ne $asset.Sha) {
                throw "Git blob SHA-1 mismatch for $($asset.Name). The downloaded file was rejected."
            }
            Move-Item -LiteralPath $temp -Destination $target
            Write-Host "[OK] Restored and verified: $($asset.Name)"
            $downloaded++
        } catch {
            if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force }
            throw
        }
    }
} finally {
    # Save-RafiqDownload disposes its own network client and temporary file.
}

Write-Host ''
Write-Host "Finished. Downloaded=$downloaded; already verified=$preserved"
Write-Host 'These source illustrations remain review-required assets; they are not automatically imported as approved exercises or anatomy instructions.'
