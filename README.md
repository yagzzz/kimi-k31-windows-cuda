# Kimi K3.1 Pro for Windows and CUDA

[Windows downloads](https://github.com/yagzzz/kimi-k31-windows-cuda/releases) · [Türkçe kullanım](KULLANIM.md) · [Test guide](docs/WINDOWS.md) · [Security](SECURITY.md) · [Apache 2.0](LICENSE)

Try the CPU and CUDA paths on a Windows PC **before downloading 1.56 TB of weights**. The offline test runs the same small 93-layer decoder in four modes on a compatible NVIDIA card. It checks that switching to the GPU preserves the output.

**Preview status.** Tested with a Ryzen 9 7900X, 32 GB RAM and an RTX 3060 12 GB using synthetic weights. A separate check covered one real attention sample. Full K3.1 generation, peak memory and tokens per second remain unverified.

## What changed in this fork

[FareedKhan-dev/kimi-k3-in-c](https://github.com/FareedKhan-dev/kimi-k3-in-c/tree/b26ee8231bfa4390545ef2aec3576fd834b92ba7) supplied the C engine, CPU kernels, streaming infrastructure and Windows port. This fork adds a K3.1 sparse attention path and lets you choose how much work stays on the CPU.

| Project | Target | How it handles weights |
| --- | --- | --- |
| [Original C engine](https://github.com/FareedKhan-dev/kimi-k3-in-c/tree/b26ee8231bfa4390545ef2aec3576fd834b92ba7) | Kimi K3 on CPU | Streams weights under a system RAM budget |
| [lemoncrow-lab CUDA fork](https://github.com/lemoncrow-lab/local-llm-kimi3/tree/e3b3d59d9cc5b782d98728d56bd07b4e7fae84ee) | Kimi K3 on Linux, RTX 4090 24 GB | Packs shared weights on the first pass for GPU reuse |
| **This fork** | **K3.1 Pro OBLITERATED on Windows x64, optional CUDA** | Reads the original MXFP4/BF16 shards from SSD and caches selected layers in RAM and VRAM |

The launcher resumes interrupted downloads and verifies each file against a pinned SHA-256 manifest. Once you have the checkpoint, menu **6** runs the same prompt twice and compares token IDs and a hash of the first-step scores before reporting a speed ratio. Different checkpoints and hardware make the three projects' timings unsuitable for direct comparison.

## Start with the offline test

1. Download `kimi-k31-windows-x64.zip` and its `.sha256` file from [Releases](https://github.com/yagzzz/kimi-k31-windows-cuda/releases). Check the ZIP with `Get-FileHash .\kimi-k31-windows-x64.zip -Algorithm SHA256`. Extract the entire folder to a writable location.
2. Open **Start.cmd** and choose **1**. The test uses synthetic weights and makes no network requests.
3. Look for `PASS` on the last line. A CUDA test failure is reported separately. The CPU tests can still run.

The Windows package needs no Python, WSL or CUDA Toolkit. For a source checkout, install MinGW-w64 GCC with POSIX threads and OpenMP. Open the launcher with GCC on PATH or [build manually](#build-from-source).

| Menu | PowerShell action | What it does |
| --- | --- | --- |
| | `Status` | Show memory, disk space and file sizes without downloading anything (default) |
| | `Menu` | Open the interactive menu |
| 1 | `Test` | Test CPU, CUDA, attention, cache growth and streamed decoding |
| 2 | `Download` | Download or resume the pinned checkpoint |
| 3 | `Verify` | Recompute every SHA-256 and check tensor bindings |
| 4 | `Chat` | Open a text conversation |
| 5 | `Benchmark` | Time one three-token run |
| 6 | `Compare` | Compare CPU and hybrid runs with the same prompt |
| 0 | | Exit |

## Before downloading

The launcher targets [OBLITERATUS/Kimi-K3.1-Pro-OBLITERATED](https://huggingface.co/OBLITERATUS/Kimi-K3.1-Pro-OBLITERATED/tree/0cd69a6683b54efb224f75cc78f88d40a760f36e). Review the checkpoint license before use. The [manifest](model-files.json) lists 96 weight shards and six supporting files totaling **1,561,355,761,215 bytes**. Use a dedicated folder on an NTFS SSD with at least **1.6 TB free**. GGUF files and other revisions are unsupported by this launcher.

| Resource | Windows build |
| --- | --- |
| CPU | x86-64 with AVX2 and FMA. The launcher uses up to 12 physical cores by default. |
| Memory | The development PC has 32 GB. Available memory and context length determine the layer budget. |
| GPU | Optional. Embedded PTX targets compute capability 8.6. Hardware tests ran on a 12 GB RTX 3060. |
| Storage | Reads directly from the original contiguous weight ranges. No separate packed trunk is needed. |

Run these from the extracted folder. Replace the example drive with your own. Only `Download` downloads weights.

```powershell
.\Kimi.ps1 -Action Status
.\Kimi.ps1 -Action Test
.\Kimi.ps1 -Action Test -Cpu
.\Kimi.ps1 -Action Download -Model E:\Kimi31
.\Kimi.ps1 -Action Benchmark
.\Kimi.ps1 -Action Compare
.\Kimi.ps1 -Action Chat -Thinking none -Token 128
```

Already have the checkpoint? Run `.\Kimi.ps1 -Action Verify -Model E:\Kimi31` instead of downloading. Reuse the same directory to resume interrupted downloads. The launcher remembers the path after validation.

The launcher accepts `-Thinking none|low|high|max` (default `high`) and `-Token 1` through `-Token 4096` (default 768). Previous Turkish command names remain valid.

Use `-Threads 8` to override automatic thread selection or `-Cpu` to disable CUDA. In chat, `/exit` quits and `/reset` clears history. Start with `-NewChat` to archive the last transcript. History is plaintext in the model folder.

## What the GPU does

The reader keeps frequently reused layers in system RAM. Up to 9 GiB of available VRAM holds additional layers, leaving a 1.5 GiB reserve. The GPU handles BF16 matrix-vector products for those layers. The CPU handles MXFP4 experts. The cache can fall back to the CPU and SSD if the driver fails.

For the pinned layout, each decode step uses about 109 GB of shared layer data and 25.8 GB of routed experts before cache savings. A fast GPU cannot eliminate that storage traffic. The test fixture fits in megabytes, so its speed does not predict checkpoint throughput.

**Menu 6** checks GPU calls and cache restores, the RAM pin count, the generated IDs and a hash of all 163,840 first-step scores. It reports the first step separately and compares the following two tokens. A ratio over 1 means hybrid decoding won that short run. The two JSON reports in the model folder include timings, bytes read and peak resident memory.

## Build from source

```powershell
.\Build.ps1 -Gcc C:\mingw64\bin\gcc.exe -Tests
.\Kimi.ps1 -Action Test
.\bin\test_k31.exe --kv-stress
```

The default build targets AVX2 and FMA. Use `-Native` for a local build tuned to the compiling CPU. The checked-in PTX is generated from [k31.cu](src/core/k31.cu). Regenerate it only after editing the kernel with `.\tools\compile-ptx.ps1 -Nvrtc C:\cuda\bin` and NVRTC 12.9.

The CMake option `-DK31_CUDA=ON` enables the driver backend on 64-bit MinGW with OpenMP. The upstream Makefile and default CMake targets build CPU binaries. The source tree preserves the original documentation as `README.upstream.md`. See the [test guide](docs/WINDOWS.md) for release checks.
