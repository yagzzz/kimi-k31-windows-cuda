param([Parameter(Mandatory)][string]$Nvrtc)
$ErrorActionPreference = 'Stop'
$env:Path = (Resolve-Path $Nvrtc).Path + ';' + $env:Path
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class KimiNvrtc {
    const string Lib = "nvrtc64_120_0.dll";
    [DllImport(Lib)] public static extern int nvrtcCreateProgram(out IntPtr p, string source, string file, int n, IntPtr headers, IntPtr names);
    [DllImport(Lib)] public static extern int nvrtcCompileProgram(IntPtr p, int n, string[] options);
    [DllImport(Lib)] public static extern int nvrtcGetPTXSize(IntPtr p, out UIntPtr size);
    [DllImport(Lib)] public static extern int nvrtcGetPTX(IntPtr p, [Out] byte[] output);
    [DllImport(Lib)] public static extern int nvrtcGetProgramLog(IntPtr p, [Out] byte[] output);
    [DllImport(Lib)] public static extern int nvrtcGetProgramLogSize(IntPtr p, out UIntPtr size);
    [DllImport(Lib)] public static extern int nvrtcDestroyProgram(ref IntPtr p);
}
'@
$program = [IntPtr]::Zero
$size = [UIntPtr]::Zero
$source = Get-Content "$PSScriptRoot/../src/core/k31.cu" -Raw
if ([KimiNvrtc]::nvrtcCreateProgram([ref]$program,$source,'k31.cu',0,0,0)) { throw 'nvrtcCreateProgram' }
try {
    if ([KimiNvrtc]::nvrtcCompileProgram($program,1,@('--gpu-architecture=compute_86'))) {
        [void][KimiNvrtc]::nvrtcGetProgramLogSize($program,[ref]$size)
        $log = [byte[]]::new($size.ToUInt64())
        [void][KimiNvrtc]::nvrtcGetProgramLog($program,$log)
        throw [Text.Encoding]::ASCII.GetString($log)
    }
    if ([KimiNvrtc]::nvrtcGetPTXSize($program,[ref]$size)) { throw 'PTX size' }
    $ptx = [byte[]]::new($size.ToUInt64())
    if ([KimiNvrtc]::nvrtcGetPTX($program,$ptx)) { throw 'PTX generation' }
    $lines = for ($i=0; $i -lt $ptx.Length; $i+=32) {
        ($ptx[$i..([Math]::Min($ptx.Length-1,$i+31))] -join ',') + ','
    }
    Set-Content "$PSScriptRoot/../src/core/k31_ptx.inc" $lines -Encoding ascii
} finally {
    [void][KimiNvrtc]::nvrtcDestroyProgram([ref]$program)
}
