"""Exercise Windows chat with real tokenization, synthetic layers and scripted XTML."""
from pathlib import Path
import argparse
import json
import os
import re
import shutil
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def prepare(folder, tokenizer):
    # Grow the last synthetic embedding and output matrices for real XTML ids.
    shutil.copytree(ROOT / "tests/fixtures/win93", folder)
    cfg = json.loads((folder / "config.json").read_text())
    cfg["text_config"]["vocab_size"] = 163840
    (folder / "config.json").write_text(json.dumps(cfg))
    for name in ("tiktoken.model", "tokenizer_config.json"):
        shutil.copyfile(tokenizer / name, folder / name)
    shard = folder / "model-00094-of-000094.safetensors"
    with shard.open("rb") as f:
        header = json.loads(f.read(struct.unpack("<Q", f.read(8))[0]))
        payload = f.read()
    tables = bytearray()
    for spec in header.values():
        a, b = spec["data_offsets"]
        start = len(tables)
        repeats = 1
        if spec["shape"][0] == 256:
            spec["shape"][0] = 163840
            repeats = 640
        tables.extend(payload[a:b] * repeats)
        spec["data_offsets"] = [start, len(tables)]
    h = json.dumps(header).encode()
    h += b" " * (-len(h) % 8)
    with shard.open("wb") as f:
        f.write(struct.pack("<Q", len(h)))
        f.write(h)
        f.write(tables)


def exercise(folder, mode, flags):
    first = "Merhaba İstanbul!"
    text = "\n".join([first, "Önceki konuşmada nereden bahsettim?", "/reset", first, "/exit", ""])
    run_dir = folder / mode
    run_dir.mkdir()
    cmd = [ROOT / "bin/test_turns.exe", "../model", "--tok", "../model", "--threads", "4",
           "--cache-gb", "0.001", "--no-think", "--gen", "9", "--greedy", "--chat",
           "--history", "log.jsonl", *flags]
    env = dict(os.environ, K31_LIVE="1", K31_GPU=str(int(mode == "cuda")), K31_AUTOFIT="0",
               OMP_NUM_THREADS="4", OMP_WAIT_POLICY="PASSIVE")
    run = subprocess.run(cmd, env=env, input=text.encode(), stdout=subprocess.PIPE,
                         stderr=subprocess.STDOUT, cwd=run_dir, timeout=240)
    log = run.stdout.decode("utf-8", "replace")
    if run.returncode or log.count("Kimi> OK") != 3:
        raise RuntimeError(log)
    if mode == "cuda":
        saved = [int(v) for v in re.findall(r"chat: (\d+) of", log)]
        if len(saved) != 3 or saved[0] or saved[1] <= 0 or saved[2]:
            raise RuntimeError("Unexpected prefix reuse\n" + log)
        if not re.search(r"[1-9]\d* layer restores, [1-9]\d* GEMV", log):
            raise RuntimeError("CUDA path inactive\n" + log)
    messages = [json.loads(s) for s in (run_dir / "log.jsonl").read_text("utf8").splitlines()]
    if [m["content"] for m in messages] != [first, "OK"]:
        raise RuntimeError("Unexpected history after reset")
    scores = (run_dir / "turns.bin").read_bytes()
    if len(scores) != 3 * 8 * 163840 * 4 or scores[:len(scores)//3] != scores[-(len(scores)//3):]:
        raise RuntimeError("Reset changed the result")
    print("PASS", mode, "three turns and reset", flush=True)
    return scores


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tokenizer", type=Path, help="K3.1 tokenizer directory")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="kimi-chat-test-") as scratch:
        folder = Path(scratch)
        prepare(folder / "model", args.tokenizer)
        reference = exercise(folder, "resident", [])
        stream = ["--stream-shards", "--trunk-gb", "0.0005"]
        for name, extra in (("cuda", "--incremental"), ("cpu-ultra", "--ultra-low-memory")):
            if exercise(folder, name, [*stream, extra]) != reference:
                raise RuntimeError("Scores differ in " + name)
        print("PASS 3,932,160 pre-sampling logits match in each mode")


if __name__ == "__main__":
    main()
