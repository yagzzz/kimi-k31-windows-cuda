# Build the distribution from an allowlist. Never archive a working directory.
[CmdletBinding()]
param([string]$OutputDirectory, [string]$Gcc = 'gcc')
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
if (!$OutputDirectory) { $OutputDirectory = Join-Path $root 'dist' }
$dest = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
[void][IO.Directory]::CreateDirectory($dest)
$zip = Join-Path $dest 'kimi-k31-windows-x64.zip'
if ((Test-Path -LiteralPath $zip) -or (Test-Path -LiteralPath "$zip.sha256")) {
    throw "Choose an empty output directory. A package already exists at $zip"
}
& "$root/Build.ps1" -Gcc $Gcc
$files = @(
    'Start.cmd','Baslat.cmd','Kimi.ps1','model-files.json','KULLANIM.md','README.md','LICENSE','NOTICE','SECURITY.md',
    'bin/kimi.exe','bin/k3_model.exe','bin/test_k31.exe','docs/WINDOWS.md','src/core/k31.cu',
    'tests/fixtures/tiny_k3.bin','tests/fixtures/tiny_k3.json','tests/fixtures/ref_k3.json',
    'tests/fixtures/win93/config.json'
)
foreach ($id in 1..94) { $files += ('tests/fixtures/win93/model-{0:D5}-of-000094.safetensors' -f $id) }
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$partial = Join-Path $dest ("package-" + [guid]::NewGuid() + '.tmp')
try {
    $archive = [IO.Compression.ZipFile]::Open($partial, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($name in $files) {
            $entry = Get-Item -LiteralPath (Join-Path $root $name) -Force
            if (($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $entry.Length -gt 12MB) {
                throw "Unexpected package entry $name"
            }
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $entry.FullName,
                "Kimi/$name", [IO.Compression.CompressionLevel]::Optimal)
        }
    } finally { $archive.Dispose() }
    $digest = (Get-FileHash -LiteralPath $partial -Algorithm SHA256).Hash.ToLowerInvariant()
    [IO.File]::Move($partial, $zip)
    Set-Content -LiteralPath "$zip.sha256" -Value "$digest  $([IO.Path]::GetFileName($zip))" -Encoding ascii
    Write-Host "$zip  SHA256 $digest"
} finally {
    if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial }
}
