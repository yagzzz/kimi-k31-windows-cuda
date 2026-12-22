param([string]$Gcc = "gcc", [switch]$Tests, [switch]$Native)
$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
$previousPath = $env:Path
try {
    $compiler = (Get-Command $Gcc -CommandType Application | Select-Object -First 1).Source
    if ((& $compiler -dumpmachine) -notlike 'x86_64-w64-mingw32*') {
        throw 'Use a 64-bit MinGW-w64 GCC compiler with POSIX threads.'
    }
    $env:Path = (Split-Path $compiler) + ';' + $env:Path
    $target = if ($Native) { '-march=native' } else { '-march=x86-64' }
    $flags = @('-std=gnu99','-O3',$target,'-mavx2','-mfma','-ffp-contract=off','-fopenmp','-pthread',
               '-fstack-protector-strong','-D_FORTIFY_SOURCE=2','-Wformat=2','-Werror=format-security',
               '-DK31_CUDA','-D_FILE_OFFSET_BITS=64','-Wall','-Wno-unused-function','-Iinclude',
               '-Iinclude/k3','-Ithird_party','-Isrc/io','-Isrc/core','-Isrc/cache',
               '-Isrc/model','-Isrc/tokenizer','-Isrc/chat','-Isrc/cli')
    $libs = @('-static','-fopenmp','-pthread','-lpsapi','-lm','-Wl,--dynamicbase,--high-entropy-va,--nxcompat,--no-insert-timestamp')
    $build = Join-Path ([IO.Path]::GetTempPath()) ("kimi-"+[guid]::NewGuid())
    New-Item -ItemType Directory -Path $build -Force | Out-Null
    New-Item -ItemType Directory -Path bin -Force | Out-Null
    $objects = foreach ($file in Get-ChildItem src -Recurse -Filter '*.c' -File | Sort-Object FullName) {
        $obj = Join-Path $build ($file.BaseName+'.o')
        & $compiler @flags -c $file.FullName -o $obj
        if ($LASTEXITCODE) { throw "Compile $file" }
        $obj
    }
    & $compiler @objects @libs -o bin/kimi.exe
    if ($LASTEXITCODE) { throw 'Link failed' }
    $engine = $objects | Where-Object { (Split-Path $_ -Leaf) -ne 'k3_run.o' }
    foreach ($test in 'test_k31','k3_model') {
        & $compiler @flags "tests/unit/$test.c" @engine @libs -o "bin/$test.exe"
        if ($LASTEXITCODE) { throw "Test build $test" }
    }
    if ($Tests) {
        # A separate executable controls the sampler only in the conversation regression.
        & $compiler @flags "tests/unit/test_turns.c" @objects '-Wl,--wrap=k3_sampler_next' @libs -o bin/test_turns.exe
        if ($LASTEXITCODE) { throw "Test build test_turns" }
        foreach ($test in 'test_ops','test_cache','test_st','test_model_stream','test_cfg','test_tok',
                           'test_chat','test_sampler','scale_test','test_trunk','test_state','test_prefix') {
            & $compiler @flags "tests/unit/$test.c" @engine @libs -o "bin/$test.exe"
            if ($LASTEXITCODE) { throw "Test build $test" }
        }
    }
} finally {
    $env:Path = $previousPath
    if ($build -and (Test-Path -LiteralPath $build)) {
        Get-ChildItem -LiteralPath $build -Filter '*.o' -File | Remove-Item
        Remove-Item -LiteralPath $build
    }
    Pop-Location
}
