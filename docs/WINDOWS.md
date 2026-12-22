# Windows release checks

Run from a fresh checkout. Keep all model files and personal configuration outside the source tree. The PowerShell build uses MinGW-w64, UCRT, POSIX threads and OpenMP. The developer build used GCC 16.2.

## No checkpoint required

```powershell
.\Build.ps1 -Tests
.\Kimi.ps1 -Action Test -Cpu
.\tests\check-launcher.ps1
cmake -S . -B build -G Ninja -DK31_CUDA=ON
cmake --build build --parallel 4
ctest --test-dir build --output-on-failure
```

The CMake test registration depends on the Python interpreter. Pass its absolute path with `-DK3_PYTHON:FILEPATH=...` if discovery selects a Windows Store alias. Some upstream Python tests are POSIX-only. CTest can report a successful Python process even when the Python suite skips individual cases. The chat template and tokenizer tests require `K3_TOK_FILES` to point at a directory with the pinned tokenizer.

On a compatible NVIDIA machine, run `.\Kimi.ps1 -Action Test` and `.\bin\test_k31.exe --kv-stress`. The first command must exercise real CUDA kernels. The second checks all 24 attention layers at 768 and 896 positions. It temporarily commits about 2.13 GB. The Windows cache test checks both preservation and decommit.

## With the tokenizer

```powershell
$env:K3_TOK_FILES = 'E:\Kimi31'
py tests\check_windows_chat.py $env:K3_TOK_FILES
ctest --test-dir build --output-on-failure
```

The chat regression uses the real tokenizer, a synthetic 93-layer model and a separate test executable with a scripted XTML suffix. It compares 3,932,160 scores before sampling per mode. This checks prefix reuse and reset without relying on random weights to close a conversation.

## With the full checkpoint

Run `Verify`, then `Compare`. Keep the two benchmark JSON files and note the SSD, driver, free memory, build revision and thread count. Report the first step and steady decode separately. Repeat in both orders using `Benchmark` with and without `-Cpu` before drawing performance conclusions. Review a fresh and a resumed conversation manually. A partial tensor sample cannot establish end-to-end quality.

## Package

```powershell
.\tools\package-windows.ps1 -OutputDirectory dist
Get-FileHash .\dist\kimi-k31-windows-x64.zip -Algorithm SHA256
```

The script rebuilds the portable binaries. It packages only the runtime, guides, license, manifest and explicitly listed test fixtures. Extract into an empty folder, repeat the launcher test there and compare the ZIP hash with the accompanying checksum. The ZIP is unsigned. Source files and build tools are available in the repository.
