# Security policy

Report problems privately through GitHub's **Report a vulnerability** feature if it is enabled. If unavailable, ask the maintainer for a private channel without posting sensitive details. Include the build revision, platform, failing step and a minimal synthetic sample. Do not attach personal transcripts, credentials or model shards.

## Windows distribution

- Obtain the code and package from a trusted source. The portable ZIP is unsigned. A matching checksum detects accidental corruption, but cannot authenticate a compromised download site.
- The launcher checks a pinned manifest and downloads through Windows curl over HTTPS. It verifies each file against its SHA-256 before renaming the partial download. It rejects unexpected safetensors shards and checks the tensor layout on install or full verification.
- Subsequent starts reuse a local receipt keyed by folder, file size, timestamp and expected digest. A local writer can preserve timestamps. Run `Dogrula` after moving, restoring or sharing a checkpoint. Neither the receipt nor a directory lock protects against a malicious local writer. Use an account-owned directory and ordinary files.
- Keep `model-path.txt`, `.local`, model folders, partial downloads, transcripts and benchmark outputs private. Chats and reasoning can be stored in plaintext in `sohbet.jsonl`. Archived conversations remain on disk after a reset.
- The executable loads the NVIDIA driver from System32. The Windows package uses embedded PTX. Do not run the launcher as administrator. The batch entry point applies its script execution policy only to that PowerShell process.
- The launcher does not execute Python from the model repository. Treat generated text as untrusted. Check commands before running them.

## Scope

Issues in model parsing, memory management, file handling, checkpoint integrity and the native build are in scope. A correctly hashed checkpoint can still produce incorrect or harmful output. Model behavior and expected storage requirements are outside the code integrity checks.

The upstream shell downloader has its own size checks and does not use the Windows SHA-256 manifest. The native CLI also bypasses launcher checks when invoked directly. Review the original tooling before using it with external files.
