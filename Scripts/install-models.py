#!/usr/bin/env python3
"""Provision pinned Core ML assets explicitly, outside the running app."""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from urllib.parse import quote

MANIFEST = Path(__file__).resolve().parents[1] / "Models/manifest.json"
DEFAULT_ROOT = Path.home() / "Library/Application Support/Open Whisper/Models"


def verify(path, entry):
    size, digest = entry["bytes"], entry["hash"]
    if path.is_symlink() or not path.is_file() or path.stat().st_size != size:
        return False
    hasher = hashlib.sha256()
    with path.open("rb") as file:
        for data in iter(lambda: file.read(2**20), b""):
            hasher.update(data)
    return hasher.hexdigest() == digest


def installed_bytes(root):
    return sum(p.stat().st_size for p in root.rglob("*") if not p.is_symlink() and p.is_file())


def install(root, name, model, available, cache):
    destination = root / name
    entries = model["files"]
    if destination.exists():
        ready = destination / ".revision"
        if (
            ready.is_file()
            and ready.read_text().strip() == model["revision"]
            and all(verify(destination / f["path"], f) for f in entries)
        ):
            print(f"{name}: verified installed files", flush=True)
            return
        raise RuntimeError(f"{name}: an alternate or incomplete install exists at {destination}")
    size = sum(f["bytes"] for f in entries)
    if size > available or size > shutil.disk_usage(root).free:
        raise RuntimeError(f"{name}: insufficient space within the app and model budget")
    with tempfile.TemporaryDirectory(prefix=f".{name}-", dir=root) as stage:
        staged = Path(stage) / name
        staged.mkdir(mode=0o700)
        for entry in entries:
            file = staged / entry["path"]
            file.parent.mkdir(parents=True, exist_ok=True)
            if cache is not None:
                shutil.copyfile(cache / name / entry["path"], file)
            else:
                url = f"https://huggingface.co/{model['repo']}/resolve/{model['revision']}/{quote(entry['source'])}"
                if entry["bytes"] >= 10_000_000:
                    print(f"{name}: {entry['path']} ({entry['bytes'] / 1e6:.1f} MB)", flush=True)
                subprocess.run([
                    "/usr/bin/curl", "--disable", "--fail", "--silent", "--show-error", "--location",
                    "--proto", "=https", "--proto-redir", "=https", "--retry", "2",
                    "--connect-timeout", "20", "--max-time", "600",
                    "--max-filesize", str(max(entry["bytes"], 1_000_000)),
                    "--output", str(file), url,
                ], check=True)
            if not verify(file, entry):
                raise RuntimeError(f"{name}: integrity check failed for {entry['path']}")
        (staged / ".revision").write_text(model["revision"] + "\n")
        staged.rename(destination)
    print(f"{name}: installed {size:,} bytes at {destination}", flush=True)


def main():
    manifest = json.loads(MANIFEST.read_text())
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("models", nargs="+", choices=list(manifest["models"]))
    parser.add_argument("--root", type=Path, default=DEFAULT_ROOT)
    parser.add_argument("--from-cache", type=Path, help="copy previously downloaded, verified assets without network")
    args = parser.parse_args()
    args.root.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (args.root / ".install-lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        for name in args.models:
            budget = manifest["storageBudgetBytes"] - manifest["applicationReserveBytes"]
            install(args.root, name, manifest["models"][name], budget - installed_bytes(args.root), args.from_cache)


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
