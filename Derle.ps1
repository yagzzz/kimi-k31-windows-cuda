# Compatibility entry point for existing build scripts.
param([string]$Gcc = "gcc", [switch]$Tests, [switch]$Native)
& "$PSScriptRoot/Build.ps1" @PSBoundParameters
