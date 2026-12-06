param(
    [Parameter(Mandatory = $true)]
    [string]$PluginSource,
    [Parameter(Mandatory = $true)]
    [string]$OutputZip
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem

$source = (Resolve-Path -LiteralPath $PluginSource).Path
$outputDirectory = Split-Path -Parent $OutputZip
New-Item -ItemType Directory -Force -Path $outputDirectory | Out-Null
$outputDirectory = (Resolve-Path -LiteralPath $outputDirectory).Path
$outputZipPath = Join-Path $outputDirectory (Split-Path -Leaf $OutputZip)

$stagingRoot = Join-Path $outputDirectory ('.wordpress-package-' + [guid]::NewGuid().ToString('N'))
$pluginStage = Join-Path $stagingRoot 'lpco-commerce'
$temporaryZip = Join-Path $outputDirectory ('.wordpress-package-' + [guid]::NewGuid().ToString('N') + '.zip')

try {
    New-Item -ItemType Directory -Force -Path $pluginStage | Out-Null
    Get-ChildItem -LiteralPath $source -Force | Copy-Item -Destination $pluginStage -Recurse -Force

    [System.IO.Compression.ZipFile]::CreateFromDirectory(
        $stagingRoot,
        $temporaryZip,
        [System.IO.Compression.CompressionLevel]::Optimal,
        $false
    )

    $archive = [System.IO.Compression.ZipFile]::OpenRead($temporaryZip)
    try {
        $entries = @($archive.Entries)
        $roots = @(
            $entries |
                ForEach-Object { ($_.FullName -split '/|\\')[0] } |
                Sort-Object -Unique
        )
        $hasMain = $null -ne (
            $entries |
                Where-Object { ($_.FullName -replace '\\', '/') -eq 'lpco-commerce/dms-ecom.php' } |
                Select-Object -First 1
        )
        if ($roots.Count -ne 1 -or $roots[0] -ne 'lpco-commerce' -or -not $hasMain) {
            throw 'Release ZIP structure validation failed.'
        }
        Write-Output "ZIP_ENTRIES=$($entries.Count)"
        Write-Output "ZIP_ROOT=$($roots[0])"
        Write-Output "ZIP_MAIN_ENTRY=$hasMain"
    } finally {
        $archive.Dispose()
    }

    Move-Item -LiteralPath $temporaryZip -Destination $outputZipPath -Force
    $hash = Get-FileHash -LiteralPath $outputZipPath -Algorithm SHA256
    Write-Output "ZIP_PATH=$outputZipPath"
    Write-Output "ZIP_SHA256=$($hash.Hash)"
    Write-Output "ZIP_BYTES=$((Get-Item -LiteralPath $outputZipPath).Length)"
} finally {
    foreach ($cleanupPath in @($temporaryZip, $stagingRoot)) {
        if (-not (Test-Path -LiteralPath $cleanupPath)) {
            continue
        }
        $resolvedCleanup = (Resolve-Path -LiteralPath $cleanupPath).Path
        if (-not $resolvedCleanup.StartsWith($outputDirectory + [IO.Path]::DirectorySeparatorChar)) {
            throw "Unsafe package cleanup target: $resolvedCleanup"
        }
        Remove-Item -LiteralPath $resolvedCleanup -Recurse -Force
    }
}
