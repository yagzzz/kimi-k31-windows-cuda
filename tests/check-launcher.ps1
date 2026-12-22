# Offline regression suite. A fresh directory keeps the user's settings untouched.
param([string]$Root = (Split-Path $PSScriptRoot -Parent))
$ErrorActionPreference = 'Stop'
$base = Join-Path ([IO.Path]::GetTempPath()) ("kimi test-" + [guid]::NewGuid())
[void][IO.Directory]::CreateDirectory($base)
$launcher = Join-Path $base 'Kimi.ps1'
$manifest = Join-Path $base 'model-files.json'
$model = Join-Path $base 'absent'
$hostExe = (Get-Process -Id $PID).Path
function Test-LauncherCommand([string]$Action, [int]$Expected, [string]$Message) {
    $lines = & $hostExe -NoProfile -ExecutionPolicy Bypass -File $launcher -Action $Action -Model $model -Threads 3 2>&1
    if ($LASTEXITCODE -ne $Expected -or ($lines -join ' ') -notmatch $Message) {
        throw "Unexpected $Action result $LASTEXITCODE / $lines"
    }
    Write-Host "PASS $Action ($Message)"
}
try {
    Copy-Item -LiteralPath (Join-Path $Root 'Kimi.ps1') -Destination $launcher
    Copy-Item -LiteralPath (Join-Path $Root 'model-files.json') -Destination $manifest
    Test-LauncherCommand Status 0 '3 CPU threads'
    $legacy = & $hostExe -NoProfile -ExecutionPolicy Bypass -File $launcher -Islem Durum -Model $model -Dusunme none -Yeni
    if ($LASTEXITCODE -ne 0 -or ($legacy -join ' ') -notmatch 'Available RAM') {
        throw 'Legacy launcher flags failed'
    }
    Write-Host 'PASS legacy launcher flags'
    Test-LauncherCommand Verify 1 'Model incomplete'
    Test-LauncherCommand Chat 1 'Model incomplete'
    Test-LauncherCommand Benchmark 1 'Model incomplete'
    Test-LauncherCommand Compare 1 'Model incomplete'
    Test-LauncherCommand Test 1 'kimi.exe'
    if (Test-Path -LiteralPath $model) { throw 'A read-only check created a model directory' }
    Add-Content -LiteralPath $manifest -Value ' '
    Test-LauncherCommand Status 1 'Cannot verify model-files.json'
} finally {
    foreach ($file in $launcher,$manifest) {
        if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file }
    }
    [IO.Directory]::Delete($base, $false)
}
exit 0
